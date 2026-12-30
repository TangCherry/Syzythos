const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');

const root = path.resolve(__dirname, '..');
const port = Number(process.env.PORT) || 4173;
const mockPreview = process.env.MUSCULES_MOCK === '1';
const bestiaryPreview = process.env.MUSCULES_BESTIARY_PREVIEW === '1';
if (bestiaryPreview && !mockPreview) {
  throw new Error('La vista del bestiario requiere MUSCULES_MOCK=1.');
}
const contentTypes = {
  '.css': 'text/css; charset=utf-8',
  '.html': 'text/html; charset=utf-8',
  '.jpeg': 'image/jpeg',
  '.jpg': 'image/jpeg',
  '.js': 'text/javascript; charset=utf-8',
  '.png': 'image/png',
  '.webmanifest': 'application/manifest+json'
};

const server = http.createServer((request, response) => {
  const useMock = mockPreview || request.headers['x-muscules-playwright'] === '1';
  let pathname;
  try {
    pathname = decodeURIComponent(new URL(request.url, 'http://127.0.0.1').pathname);
  } catch {
    response.writeHead(400).end();
    return;
  }
  if (pathname.startsWith('/Syzythos/')) pathname = pathname.slice('/Syzythos'.length);
  const relativePath = pathname === '/' ? 'index.html' : pathname.slice(1);
  if (pathname === '/supabase-config.js' && useMock) {
    response.writeHead(200, {
      'Cache-Control': 'no-store',
      'Content-Type': 'text/javascript; charset=utf-8'
    });
    response.end('window.MUSCULES_SUPABASE_CONFIG = Object.freeze({});');
    return;
  }
  if (useMock && (pathname === '/__tests__/supabase-mock.js' || pathname === '/__tests__/push-mock.js')) {
    const mockFile = pathname === '/__tests__/supabase-mock.js' ? 'supabase-mock.js' : 'push-mock.js';
    fs.readFile(path.join(__dirname, mockFile), (error, content) => {
      if (error) {
        response.writeHead(500).end();
        return;
      }
      response.writeHead(200, {
        'Cache-Control': 'no-store',
        'Content-Type': 'text/javascript; charset=utf-8'
      });
      response.end(content);
    });
    return;
  }
  const filePath = path.resolve(root, relativePath);
  if (!filePath.startsWith(`${root}${path.sep}`)) {
    response.writeHead(403).end();
    return;
  }

  fs.readFile(filePath, (error, content) => {
    if (error) {
      response.writeHead(error.code === 'ENOENT' ? 404 : 500).end();
      return;
    }
    let responseContent = content;
    if (path.extname(filePath) === '.html'
      && useMock
      && pathname !== '/combate-qa.html') {
      const previewScript = [
        '<script>window.MUSCULES_MOCK = true;</script>',
        bestiaryPreview ? '<script>window.MUSCULES_BESTIARY_PREVIEW = true;</script>' : '',
        new URL(request.url, 'http://127.0.0.1').searchParams.has('__mock_push')
          ? '<script src="/__tests__/push-mock.js"></script>'
          : ''
      ].join('');
      responseContent = content.toString('utf8').replace(
        '</head>',
        `${previewScript}<script src="/__tests__/supabase-mock.js"></script></head>`
      );
    }
    response.writeHead(200, {
      'Cache-Control': 'no-store',
      'Content-Type': contentTypes[path.extname(filePath)] || 'application/octet-stream'
    });
    response.end(responseContent);
  });
});

server.listen(port, '127.0.0.1');
