import { createServer } from 'node:http';
import { readFile, realpath, stat } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { isIsolatedProjectRef } from '../target.mjs';

const TEST_PROJECT_REF = process.env.MUSCULES_ISOLATED_PROJECT_REF;
if (!isIsolatedProjectRef(TEST_PROJECT_REF)) {
  throw new Error('MUSCULES_ISOLATED_PROJECT_REF debe identificar un proyecto aislado permitido.');
}
const TEST_PROJECT_URL = `https://${TEST_PROJECT_REF}.supabase.co`;
const TEST_KEY_ENV = 'MUSCULES_TEST_SUPABASE_PUBLISHABLE_KEY';
const PORT = Number(process.env.MUSCULES_TEST_FRONTEND_PORT || 4173);
const REPO_ROOT = await realpath(fileURLToPath(new URL('../../..', import.meta.url)));
const TEST_CLIENT_PATH = path.join(REPO_ROOT, 'supabase/test-support/browser/client.js');
const PRODUCTION_CLIENT_PATH = path.join(REPO_ROOT, 'supabase-client.js');
const ALLOWED_EXTENSIONS = new Set([
  '.css', '.gif', '.html', '.ico', '.jpeg', '.jpg', '.js', '.png',
  '.svg', '.ttf', '.webp', '.woff', '.woff2'
]);
const CONTENT_TYPES = new Map([
  ['.css', 'text/css; charset=utf-8'],
  ['.gif', 'image/gif'],
  ['.html', 'text/html; charset=utf-8'],
  ['.ico', 'image/x-icon'],
  ['.jpeg', 'image/jpeg'],
  ['.jpg', 'image/jpeg'],
  ['.js', 'text/javascript; charset=utf-8'],
  ['.png', 'image/png'],
  ['.svg', 'image/svg+xml'],
  ['.ttf', 'font/ttf'],
  ['.webp', 'image/webp'],
  ['.woff', 'font/woff'],
  ['.woff2', 'font/woff2']
]);

function fail(message) {
  throw new Error(message);
}

function readTestPublishableKey() {
  const key = process.env[TEST_KEY_ENV]?.trim();
  if (!key) fail(`Falta la variable ${TEST_KEY_ENV}.`);
  if (key.startsWith('sb_secret_')) {
    fail('Se rechazó una clave secreta; se requiere una clave publishable del proyecto aislado.');
  }
  if (key.startsWith('sb_publishable_')) return key;
  if (!key.startsWith('eyJ')) {
    fail('La clave debe ser publishable o una clave anon JWT del proyecto aislado.');
  }

  let payload;
  try {
    payload = JSON.parse(Buffer.from(key.split('.')[1], 'base64url').toString('utf8'));
  } catch (error) {
    throw new Error('La clave JWT de Supabase no es válida.', { cause: error });
  }
  if (payload.role !== 'anon' || payload.ref !== TEST_PROJECT_REF) {
    fail('La clave JWT no pertenece al rol anon del proyecto aislado.');
  }
  return key;
}

const publishableKey = readTestPublishableKey();

function send(response, status, contentType, body) {
  response.writeHead(status, {
    'Content-Type': contentType,
    'Cache-Control': 'no-store',
    'X-Content-Type-Options': 'nosniff',
    'Referrer-Policy': 'no-referrer'
  });
  response.end(body);
}

async function serveFile(response, filePath, requestMethod) {
  const resolvedPath = await realpath(filePath);
  if (!resolvedPath.startsWith(`${REPO_ROOT}${path.sep}`)) {
    send(response, 404, 'text/plain; charset=utf-8', 'Not found');
    return;
  }
  const fileInfo = await stat(resolvedPath);
  if (!fileInfo.isFile()) {
    send(response, 404, 'text/plain; charset=utf-8', 'Not found');
    return;
  }
  const extension = path.extname(resolvedPath).toLowerCase();
  if (!ALLOWED_EXTENSIONS.has(extension)) {
    send(response, 404, 'text/plain; charset=utf-8', 'Not found');
    return;
  }
  const contents = await readFile(resolvedPath);
  send(response, 200, CONTENT_TYPES.get(extension), requestMethod === 'HEAD' ? '' : contents);
}

const server = createServer(async (request, response) => {
  if (request.method !== 'GET' && request.method !== 'HEAD') {
    send(response, 405, 'text/plain; charset=utf-8', 'Method not allowed');
    return;
  }

  let pathname;
  try {
    pathname = decodeURIComponent(new URL(request.url, 'http://localhost').pathname);
  } catch {
    send(response, 400, 'text/plain; charset=utf-8', 'Bad request');
    return;
  }

  if (pathname === '/supabase-config.js') {
    const config = JSON.stringify({ url: TEST_PROJECT_URL, publishableKey });
    const script = [
      'window.MUSCULES_SUPABASE_TEST_ADAPTER = null;',
      `window.MUSCULES_SUPABASE_CONFIG = Object.freeze(${config});`,
      ''
    ].join('\n');
    send(response, 200, 'text/javascript; charset=utf-8', request.method === 'HEAD' ? '' : script);
    return;
  }
  if (pathname === '/supabase-client.js') {
    await serveFile(response, TEST_CLIENT_PATH, request.method);
    return;
  }
  if (pathname === '/supabase-client-base.js') {
    await serveFile(response, PRODUCTION_CLIENT_PATH, request.method);
    return;
  }

  let relativePath = pathname === '/' ? 'index.html' : pathname.replace(/^\/+/, '');
  const segments = relativePath.split(/[\\/]/);
  if (segments.some(segment => !segment || segment.startsWith('.') || segment === 'supabase')) {
    send(response, 404, 'text/plain; charset=utf-8', 'Not found');
    return;
  }

  const filePath = path.resolve(REPO_ROOT, relativePath);
  if (!filePath.startsWith(`${REPO_ROOT}${path.sep}`)) {
    send(response, 404, 'text/plain; charset=utf-8', 'Not found');
    return;
  }

  try {
    await serveFile(response, filePath, request.method);
  } catch (error) {
    if (error.code === 'ENOENT' || error.code === 'ENOTDIR') {
      send(response, 404, 'text/plain; charset=utf-8', 'Not found');
      return;
    }
    console.error('No se pudo servir el recurso de prueba:', error.message);
    send(response, 500, 'text/plain; charset=utf-8', 'Server error');
  }
});

server.on('error', error => {
  console.error('No se pudo iniciar el frontend aislado de Test:', error.message);
  process.exitCode = 1;
});

server.listen(PORT, '127.0.0.1', () => {
  console.log(`Frontend aislado disponible en http://127.0.0.1:${PORT}/`);
  console.log(`Destino Supabase fijado a ${TEST_PROJECT_URL}. No se muestra la clave.`);
});
