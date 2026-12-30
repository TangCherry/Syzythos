const { test, expect } = require('@playwright/test');

const pages = [
  'index.html', 'login.html', 'diagnostico.html', 'dm.html', 'dm-perfil.html',
  'dm-inventario.html', 'dm-encuentro.html', 'dm-challenge.html', 'perfil.html',
  'inventario.html', 'combate.html', 'bestiario.html', 'challenge.html', 'ruleta.html'
];

test('el manifest y los iconos funcionan bajo el prefijo de GitHub Pages', async ({ page }) => {
  await page.goto('/Syzythos/login.html');

  const cdp = await page.context().newCDPSession(page);
  const browserManifest = await cdp.send('Page.getAppManifest');
  expect(browserManifest.errors).toEqual([]);
  expect(new URL(browserManifest.url).pathname).toBe('/Syzythos/manifest.webmanifest');

  const details = await page.evaluate(async () => {
    const manifestUrl = document.querySelector('link[rel="manifest"]').href;
    const response = await fetch(manifestUrl);
    const manifest = await response.json();
    const images = await Promise.all([
      ...manifest.icons.map(icon => icon.src),
      'assets/pwa/notification-badge-96.png'
    ].map(src => new Promise((resolve, reject) => {
      const image = new Image();
      image.onload = () => resolve({
        path: new URL(image.src).pathname,
        width: image.naturalWidth,
        height: image.naturalHeight
      });
      image.onerror = () => reject(new Error(`No se pudo cargar ${src}`));
      image.src = new URL(src, manifestUrl);
    })));
    return {
      contentType: response.headers.get('content-type'),
      manifest,
      id: new URL(manifest.id, manifestUrl).pathname,
      startUrl: new URL(manifest.start_url, manifestUrl).pathname,
      scope: new URL(manifest.scope, manifestUrl).pathname,
      images
    };
  });

  expect(details.contentType).toContain('application/manifest+json');
  expect(details.manifest).toMatchObject({
    name: 'Syzythos',
    short_name: 'Syzythos',
    display: 'standalone',
    orientation: 'portrait',
    background_color: '#17151F',
    theme_color: '#17151F'
  });
  expect(details.id).toBe('/Syzythos/');
  expect(details.startUrl).toBe('/Syzythos/index.html');
  expect(details.scope).toBe('/Syzythos/');
  expect(details.manifest.icons.map(icon => [icon.sizes, icon.type, icon.purpose])).toEqual([
    ['192x192', 'image/png', 'any'],
    ['512x512', 'image/png', 'any'],
    ['512x512', 'image/png', 'maskable']
  ]);
  expect(details.images).toEqual([
    { path: '/Syzythos/assets/pwa/icon-192.png', width: 192, height: 192 },
    { path: '/Syzythos/assets/pwa/icon-512.png', width: 512, height: 512 },
    { path: '/Syzythos/assets/pwa/icon-maskable-512.png', width: 512, height: 512 },
    { path: '/Syzythos/assets/pwa/notification-badge-96.png', width: 96, height: 96 }
  ]);
});

test('todas las pantallas publicadas comparten el manifest y el registro', async ({ page }) => {
  await page.goto('/Syzythos/login.html');
  const references = await page.evaluate(async pageNames => Promise.all(pageNames.map(async name => {
    const response = await fetch(name);
    if (!response.ok) throw new Error(`No se pudo cargar ${name}`);
    const document = new DOMParser().parseFromString(await response.text(), 'text/html');
    return {
      name,
      manifest: document.querySelector('link[rel="manifest"]')?.getAttribute('href'),
      registration: document.querySelector('script[src="pwa.js"]')?.hasAttribute('defer'),
      theme: document.querySelector('meta[name="theme-color"]')?.getAttribute('content')
    };
  })), pages);
  for (const reference of references) {
    expect(reference).toEqual({
      name: reference.name,
      manifest: 'manifest.webmanifest',
      registration: true,
      theme: '#17151F'
    });
  }
});

test('Neo y Cherry navegan normalmente bajo el prefijo de Pages', async ({ page }) => {
  await page.goto('/Syzythos/index.html?__mock_role=player');
  await page.getByRole('button', { name: 'Perfil' }).click();
  await expect(page).toHaveURL(/\/Syzythos\/perfil\.html$/);
  await expect(page.locator('main')).toBeVisible();

  await page.goto('/Syzythos/dm.html?__mock_role=dm');
  await page.getByRole('link', { name: 'Challenge' }).click();
  await expect(page).toHaveURL(/\/Syzythos\/dm-challenge\.html$/);
  await expect(page.getByRole('heading', { name: 'Neo' })).toBeVisible();
});

test('registra el service worker sin interceptar ni guardar solicitudes', async ({ page }) => {
  await page.goto('/Syzythos/login.html');
  const registration = await page.evaluate(async () => {
    const worker = await navigator.serviceWorker.ready;
    return { scope: worker.scope, scriptURL: worker.active.scriptURL };
  });
  expect(new URL(registration.scope).pathname).toBe('/Syzythos/');
  expect(new URL(registration.scriptURL).pathname).toBe('/Syzythos/service-worker.js');

  await page.reload();
  await expect.poll(() => page.evaluate(() => Boolean(navigator.serviceWorker.controller))).toBe(true);
  const before = await page.evaluate(() => caches.keys());
  const responsePromise = page.waitForResponse(response => response.url().endsWith('/Syzythos/assets/pwa/icon-192.png'));
  await page.evaluate(() => fetch('assets/pwa/icon-192.png', { cache: 'no-store' }));
  const response = await responsePromise;
  expect(response.ok()).toBe(true);
  expect(response.fromServiceWorker()).toBe(false);
  expect(await page.evaluate(() => caches.keys())).toEqual(before);
});
