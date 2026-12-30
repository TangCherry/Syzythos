const { test, expect } = require('@playwright/test');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { createECDH } = require('node:crypto');

test('genera un par de prueba en un archivo privado temporal sin imprimir la clave privada', () => {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'syzythos-vapid-test-'));
  try {
    const result = spawnSync(process.execPath, [
      path.resolve('scripts/configure-vapid.mjs'), '--confirm-new-pair'
    ], {
      encoding: 'utf8',
      env: { ...process.env, TMPDIR: directory }
    });
    expect(result.status, result.stderr).toBe(0);
    const publicKey = /^VAPID_PUBLIC_KEY=([A-Za-z0-9_-]{87})$/m.exec(result.stdout)?.[1];
    const privateFile = /^Archivo temporal privado: (.+)$/m.exec(result.stdout)?.[1];
    expect(privateFile).toBeTruthy();
    expect(path.dirname(path.dirname(privateFile)).toString()).toBe(fs.realpathSync(directory));
    const privateKey = fs.readFileSync(privateFile, 'utf8');
    expect(/^[A-Za-z0-9_-]{43}$/.test(privateKey)).toBe(true);
    expect(`${result.stdout}\n${result.stderr}`.includes(privateKey)).toBe(false);
    expect(fs.statSync(privateFile).mode & 0o777).toBe(0o600);
    expect(fs.statSync(path.dirname(privateFile)).mode & 0o777).toBe(0o700);
    const key = createECDH('prime256v1');
    key.setPrivateKey(Buffer.from(privateKey, 'base64url'));
    expect(key.getPublicKey().toString('base64url')).toBe(publicKey);
  } finally {
    fs.rmSync(directory, { recursive: true, force: true });
  }
});

test('rechaza un directorio temporal dentro del repositorio', () => {
  const result = spawnSync(process.execPath, [
    path.resolve('scripts/configure-vapid.mjs'), '--confirm-new-pair'
  ], {
    encoding: 'utf8',
    env: { ...process.env, TMPDIR: fs.realpathSync('tests') }
  });
  expect(result.status).not.toBe(0);
  expect(result.stderr).toContain('El directorio temporal debe estar fuera del repositorio');
});

test('la configuración pública acepta solo la clave VAPID con el formato esperado', () => {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'syzythos-config-test-'));
  try {
    fs.mkdirSync(path.join(directory, 'scripts'));
    fs.copyFileSync('scripts/generate-supabase-config.js', path.join(directory, 'scripts/generate-supabase-config.js'));
    const env = {
      ...process.env,
      SUPABASE_URL: 'https://example.invalid',
      SUPABASE_PUBLISHABLE_KEY: 'sb_publishable_test_only',
      VAPID_PUBLIC_KEY: `B${'A'.repeat(86)}`
    };
    const run = variables => spawnSync(process.execPath, [path.join(directory, 'scripts/generate-supabase-config.js')], {
      encoding: 'utf8', env: { ...env, ...variables }
    });
    expect(run({}).status).toBe(0);
    const config = fs.readFileSync(path.join(directory, 'supabase-config.js'), 'utf8');
    expect(config).toContain(env.VAPID_PUBLIC_KEY);
    expect(run({ VAPID_PUBLIC_KEY: 'invalid' }).status).not.toBe(0);
  } finally {
    fs.rmSync(directory, { recursive: true, force: true });
  }
});
