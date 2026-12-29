const { test, expect } = require('@playwright/test');

const pages = [
  '/index.html',
  '/perfil.html',
  '/challenge.html',
  '/ruleta.html',
  '/inventario.html',
  '/combate.html',
  '/bestiario.html',
  '/combate-qa.html',
  '/dm.html',
  '/dm-perfil.html',
  '/dm-inventario.html',
  '/dm-encuentro.html',
  '/dm-challenge.html',
  '/login.html',
  '/diagnostico.html'
];

test.beforeEach(async ({ page }) => {
  await page.route('**/*', route => {
    const url = new URL(route.request().url());
    return url.hostname === '127.0.0.1' ? route.continue() : route.abort();
  });
});

test('las páginas principales cargan sin errores JavaScript', async ({ page }) => {
  const pageErrors = [];
  page.on('pageerror', error => pageErrors.push(error.message));

  for (const route of pages) {
    await page.goto(route);
    await expect(page.locator('body')).toBeVisible();
  }

  expect(pageErrors).toEqual([]);
});

test('el home organiza cuatro accesos en dos filas sin desbordamientos', async ({ page }) => {
  for (const viewport of [
    { width: 320, height: 480 },
    { width: 320, height: 568 },
    { width: 393, height: 852 },
    { width: 768, height: 900 }
  ]) {
    await page.setViewportSize(viewport);
    await page.goto('/index.html');
    const menu = page.getByRole('navigation', { name: 'Menú principal' });
    const buttons = menu.getByRole('button');
    await expect(buttons).toHaveText(['Perfil', 'Encuentro', 'Inventario', 'Bestiario']);
    const layout = await page.evaluate(() => {
      const rect = element => {
        const { top, bottom, left, right } = element.getBoundingClientRect();
        return { top, bottom, left, right };
      };
      return {
        buttons: [...document.querySelectorAll('.menu .nav-btn')].map(rect),
        hero: rect(document.querySelector('.hero')),
        frame: rect(document.querySelector('.frame')),
        pageWidth: document.documentElement.scrollWidth,
        viewportWidth: document.documentElement.clientWidth
      };
    });
    const [profile, encounter, inventory, bestiary] = layout.buttons;
    expect(profile.top).toBe(encounter.top);
    expect(inventory.top).toBe(bestiary.top);
    expect(profile.bottom).toBeLessThanOrEqual(inventory.top);
    expect(profile.right).toBeLessThanOrEqual(encounter.left);
    expect(inventory.right).toBeLessThanOrEqual(bestiary.left);
    expect(layout.hero.bottom).toBeLessThanOrEqual(profile.top);
    for (const button of layout.buttons) {
      expect(button.left).toBeGreaterThanOrEqual(layout.frame.left);
      expect(button.right).toBeLessThanOrEqual(layout.frame.right);
      expect(button.bottom).toBeLessThanOrEqual(layout.frame.bottom);
    }
    expect(layout.pageWidth).toBeLessThanOrEqual(layout.viewportWidth);
  }
});

test('Bestiario abre la pantalla y Atrás regresa al home', async ({ page }) => {
  await page.goto('/index.html');
  await page.getByRole('button', { name: 'Bestiario' }).click();
  await expect(page).toHaveURL(/\/bestiario\.html$/);
  await expect(page.getByRole('heading', { name: 'Bestiario' })).toBeVisible();
  await expect(page.locator('#bestiary-count')).toHaveText('Bestias descubiertas: 0/20');
  await page.getByRole('link', { name: 'Regresar al inicio' }).click();
  await expect(page).toHaveURL(/\/index\.html$/);
  await expect(page.getByRole('button', { name: 'Bestiario' })).toBeVisible();
});

test('los demás accesos del home conservan sus destinos', async ({ page }) => {
  for (const [label, destination] of [
    ['Perfil', 'perfil.html'],
    ['Encuentro', 'combate.html'],
    ['Inventario', 'inventario.html']
  ]) {
    await page.goto('/index.html');
    await page.getByRole('button', { name: label }).click();
    await expect(page).toHaveURL(new RegExp(`/${destination.replace('.', '\\.')}$`));
  }
});

test('Home Cherry conserva sus accesos e incluye Challenge y la campanita', async ({ page }) => {
  await page.goto('/dm.html?__mock_role=dm');

  const menu = page.getByRole('navigation', { name: 'Administración' });
  await expect(menu.getByRole('link')).toHaveCount(4);
  await expect(menu.getByRole('link', { name: 'Challenge' })).toHaveAttribute('href', 'dm-challenge.html');
  await expect(page.locator('.dm-notification-bell')).toHaveAttribute('src', 'assets/notificaciones/bell.png');
  await expect(page.locator('.dm-neo')).toHaveAttribute('src', 'assets/neo.png');
  await menu.getByRole('link', { name: 'Challenge' }).click();
  await expect(page).toHaveURL(/\/dm-challenge\.html$/);
  await expect(page.getByRole('heading', { name: 'Neo' })).toBeVisible();
});

test('el bestiario requiere una sesión del jugador', async ({ page }) => {
  await page.goto('/bestiario.html?__mock_no_session=1');
  await expect(page).toHaveURL(/\/login\.html\?next=/);
  await page.goto('/bestiario.html?__mock_role=dm');
  await expect(page).toHaveURL(/\/login\.html\?next=.*reason=role/);
});

test('Challenge y Ruleta requieren sesión del jugador', async ({ page }) => {
  for (const route of ['/challenge.html', '/ruleta.html']) {
    await page.goto(`${route}?__mock_no_session=1`);
    await expect(page).toHaveURL(/\/login\.html\?next=/);
    await page.goto(`${route}?__mock_role=dm`);
    await expect(page).toHaveURL(/\/login\.html\?next=.*reason=role/);
  }
});

test('Perfil enlaza Challenge y Ruleta con sus pantallas provisionales', async ({ page }) => {
  await page.goto('/perfil.html');
  await page.getByRole('link', { name: 'Challenge' }).click();
  await expect(page).toHaveURL(/\/challenge\.html$/);
  await expect(page.getByRole('heading', { name: 'Uy, se escapó' })).toBeVisible();
  await page.getByRole('link', { name: 'Perfil' }).click();
  await expect(page).toHaveURL(/\/perfil\.html$/);
  await page.getByRole('link', { name: 'Ruleta' }).click();
  await expect(page).toHaveURL(/\/ruleta\.html$/);
  const popup = page.getByRole('dialog', { name: 'Aviso: ruleta en construcción' });
  await expect(popup).toBeVisible();
  await expect(popup.locator('img')).toHaveAttribute('src', 'assets/ruleta/aviso-construccion.png');
  await popup.getByRole('button', { name: 'Cerrar aviso' }).click();
  await expect(page).toHaveURL(/\/perfil\.html$/);
});
