const { test, expect } = require('@playwright/test');

const homes = [
  { name: 'Neo', path: '/Syzythos/index.html?__mock_role=player' },
  { name: 'Cherry', path: '/Syzythos/dm.html?__mock_role=dm&__mock_notifications=1' }
];

for (const home of homes) {
  test(`${home.name}: solicita permiso solo al activar y registra y elimina la suscripción`, async ({ page }) => {
    await page.goto(`${home.path}&__mock_push=default`);
    await page.getByRole('button', { name: /Notificaciones/ }).click();
    const dialog = page.getByRole('dialog', { name: 'Notificaciones' });
    const toggle = dialog.getByRole('switch', { name: 'Notificaciones push' });

    await expect(dialog.getByText('Recibe noticias de tu aventura incluso cuando no estés jugando.')).toBeVisible();
    await expect(toggle).toBeEnabled();
    await expect(toggle).not.toBeChecked();
    expect(await page.evaluate(() => window.MUSCULES_MOCK_PUSH_REQUESTS)).toBe(0);
    await toggle.click();
    await expect(dialog.getByText(/Suscripción registrada/)).toBeVisible();
    await expect(toggle).toBeChecked();
    expect(await page.evaluate(() => window.MUSCULES_MOCK_PUSH_REQUESTS)).toBe(1);
    await toggle.click();
    await expect(toggle).not.toBeChecked();
    await expect(dialog.getByText(/Permiso concedido/)).toBeVisible();
    expect(await page.evaluate(() => window.MUSCULES_MOCK_PUSH_REQUESTS)).toBe(1);

    await page.keyboard.press('Escape');
    await expect(dialog).toBeHidden();
  });

  test(`${home.name}: muestra permisos bloqueados y navegadores incompatibles`, async ({ page }) => {
    await page.goto(`${home.path}&__mock_push=denied`);
    await page.getByRole('button', { name: /Notificaciones/ }).click();
    let dialog = page.getByRole('dialog', { name: 'Notificaciones' });
    await expect(dialog.getByRole('switch', { name: 'Notificaciones push' })).toBeDisabled();
    await expect(dialog.getByText(/Habilita las notificaciones para este sitio/)).toBeVisible();
    expect(await page.evaluate(() => window.MUSCULES_MOCK_PUSH_REQUESTS)).toBe(0);

    await page.goto(`${home.path}&__mock_push=unsupported`);
    await page.getByRole('button', { name: /Notificaciones/ }).click();
    dialog = page.getByRole('dialog', { name: 'Notificaciones' });
    await expect(dialog.getByRole('switch', { name: 'Notificaciones push' })).toBeDisabled();
    await expect(dialog.getByText(/Este navegador no es compatible/)).toBeVisible();
  });
}

test('una suscripción existente se desactiva en el servidor y en el navegador', async ({ page }) => {
  await page.goto('/Syzythos/index.html?__mock_push=active');
  await page.getByRole('button', { name: 'Notificaciones' }).click();
  const dialog = page.getByRole('dialog', { name: 'Notificaciones' });
  const toggle = dialog.getByRole('switch', { name: 'Notificaciones push' });
  await expect(toggle).toBeChecked();
  await expect(dialog.getByText(/El envío de notificaciones aún no está disponible/)).toBeVisible();
  await expect(dialog.getByText(/Vista simulada: active/)).toBeVisible();
  await expect(dialog.locator('.push-switch-track')).toHaveCSS('background-color', 'rgb(128, 82, 165)');
  await toggle.click();
  await expect(toggle).not.toBeChecked();
  await expect.poll(() => page.evaluate(() =>
    Object.keys(window.MUSCULES_SUPABASE_TEST_ADAPTER.getPushSubscriptions()).length)).toBe(0);
  expect(await page.evaluate(() => localStorage.getItem('muscules_playwright_browser_push'))).toBeNull();
  await dialog.getByRole('button', { name: 'Cerrar' }).click();
  await expect(dialog).toBeHidden();
});

test('un fallo al consultar la suscripción no se presenta como desactivación exitosa', async ({ page }) => {
  await page.goto('/Syzythos/index.html?__mock_push=error');
  await page.getByRole('button', { name: 'Notificaciones' }).click();
  const dialog = page.getByRole('dialog', { name: 'Notificaciones' });
  await expect(dialog.getByRole('switch', { name: 'Notificaciones push' })).toBeDisabled();
  await expect(dialog.getByText('Error simulado al consultar la suscripción.')).toBeVisible();
});

test('Cherry conserva el historial y el contador en pantallas pequeñas', async ({ page }) => {
  await page.setViewportSize({ width: 320, height: 480 });
  await page.goto('/dm.html?__mock_role=dm&__mock_notifications=1&__mock_push=granted');
  await page.getByRole('button', { name: 'Notificaciones, 2 sin leer' }).click();
  const dialog = page.getByRole('dialog', { name: 'Notificaciones' });
  await expect(dialog.getByText(/Permiso concedido/)).toBeVisible();
  await expect(dialog.locator('.push-switch-track')).toHaveCSS('background-color', 'rgb(150, 145, 153)');
  await expect(dialog.locator('.dm-notification-item')).toHaveCount(3);
  await dialog.getByRole('button', { name: 'Marcar todas como leídas' }).click();
  await expect(page.locator('#dm-notification-count')).toBeHidden();
  await expect(dialog.locator('.dm-notification-item.is-unread')).toHaveCount(0);
});

test('un fallo de registro deja el interruptor apagado y permite reintentar sin duplicar', async ({ page }) => {
  await page.goto('/index.html?__mock_push=granted');
  await page.getByRole('button', { name: 'Notificaciones' }).click();
  const dialog = page.getByRole('dialog', { name: 'Notificaciones' });
  const toggle = dialog.getByRole('switch', { name: 'Notificaciones push' });
  await expect(toggle).toBeEnabled();
  await page.evaluate(() => window.MUSCULES_SUPABASE_TEST_ADAPTER.failNextRpc(
    'register_push_subscription', 'P0001', 'Error simulado'
  ));
  await toggle.click();
  await expect(dialog.getByText(/No se pudo actualizar o consultar la suscripción/)).toBeVisible();
  await expect(toggle).not.toBeChecked();
  expect(await page.evaluate(() => localStorage.getItem('muscules_playwright_browser_push'))).toBe('active');
  await toggle.click();
  await expect(toggle).toBeChecked();
  await expect.poll(() => page.evaluate(() =>
    Object.keys(window.MUSCULES_SUPABASE_TEST_ADAPTER.getPushSubscriptions()).length)).toBe(1);
});

test('si se rechaza el permiso nativo no se crea ni registra una suscripción', async ({ page }) => {
  await page.goto('/index.html?__mock_push=default-denied');
  await page.getByRole('button', { name: 'Notificaciones' }).click();
  const dialog = page.getByRole('dialog', { name: 'Notificaciones' });
  const toggle = dialog.getByRole('switch', { name: 'Notificaciones push' });
  await toggle.click();
  await expect(toggle).not.toBeChecked();
  await expect(toggle).toBeDisabled();
  await expect(dialog.getByText(/Habilita las notificaciones para este sitio/)).toBeVisible();
  expect(await page.evaluate(() => localStorage.getItem('muscules_playwright_browser_push'))).toBeNull();
  expect(await page.evaluate(() =>
    Object.keys(window.MUSCULES_SUPABASE_TEST_ADAPTER.getPushSubscriptions())
  )).toEqual([]);
});

test('si falla la eliminación en el navegador, permite reintentar sin registrar de nuevo', async ({ page }) => {
  await page.goto('/index.html?__mock_push=active&__mock_unsubscribe_fail_once=1');
  await page.getByRole('button', { name: 'Notificaciones' }).click();
  const dialog = page.getByRole('dialog', { name: 'Notificaciones' });
  const toggle = dialog.getByRole('switch', { name: 'Notificaciones push' });
  await expect(toggle).toBeChecked();
  await toggle.click();
  await expect(dialog.getByText('Error simulado al eliminar la suscripción del navegador.')).toBeVisible();
  await expect(toggle).not.toBeChecked();
  await dialog.getByRole('button', { name: 'Eliminar suscripción de este dispositivo' }).click();
  await expect(dialog.getByRole('button', { name: 'Eliminar suscripción de este dispositivo' })).toBeHidden();
  expect(await page.evaluate(() => localStorage.getItem('muscules_playwright_browser_push'))).toBeNull();
});

test('una cuenta no puede apropiarse de una suscripción de otra cuenta', async ({ page }) => {
  await page.goto('/index.html?__mock_push=active');
  await page.getByRole('button', { name: 'Notificaciones' }).click();
  const dialog = page.getByRole('dialog', { name: 'Notificaciones' });
  const toggle = dialog.getByRole('switch', { name: 'Notificaciones push' });
  await expect(toggle).toBeChecked();
  await page.evaluate(() => {
    const adapter = window.MUSCULES_SUPABASE_TEST_ADAPTER;
    const records = adapter.getPushSubscriptions();
    records['https://example.invalid/mock-push'].userId = 'otra-cuenta';
    adapter.setPushSubscriptions(records);
  });
  await dialog.getByRole('button', { name: 'Cerrar' }).click();
  await page.getByRole('button', { name: 'Notificaciones' }).click();
  await expect(toggle).not.toBeChecked();
  await toggle.click();
  await expect(dialog.getByText(/pertenece a otra cuenta/)).toBeVisible();
  await expect(toggle).not.toBeChecked();
  expect(await page.evaluate(() =>
    window.MUSCULES_SUPABASE_TEST_ADAPTER.getPushSubscriptions()['https://example.invalid/mock-push'].userId
  )).toBe('otra-cuenta');
});

for (const home of homes) {
  test(`${home.name}: cerrar sesión elimina solo la suscripción del dispositivo`, async ({ page }) => {
    await page.goto(`${home.path}&__mock_push=active`);
    await page.getByRole('button', { name: /Notificaciones/ }).click();
    await expect(page.getByRole('switch', { name: 'Notificaciones push' })).toBeChecked();
    await page.evaluate(() => {
      const adapter = window.MUSCULES_SUPABASE_TEST_ADAPTER;
      const records = adapter.getPushSubscriptions();
      records['https://example.invalid/another-device'] = {
        userId: Object.values(records)[0].userId,
        p256dh: `B${'A'.repeat(86)}`,
        auth: 'A'.repeat(22)
      };
      adapter.setPushSubscriptions(records);
    });
    await page.getByRole('dialog', { name: 'Notificaciones' }).getByRole('button', { name: 'Cerrar' }).click();
    await page.getByRole('button', { name: 'Cerrar sesión' }).click();
    await expect(page).toHaveURL(/\/login\.html$/);
    const stored = await page.evaluate(() => ({
      browser: localStorage.getItem('muscules_playwright_browser_push'),
      records: Object.keys(JSON.parse(localStorage.getItem('muscules_playwright_push_subscriptions')))
    }));
    expect(stored).toEqual({ browser: null, records: ['https://example.invalid/another-device'] });
  });
}

test('si falla la desasociación, no cierra sesión y permite reintentar', async ({ page }) => {
  await page.goto('/index.html?__mock_push=active');
  await page.getByRole('button', { name: 'Notificaciones' }).click();
  await expect(page.getByRole('switch', { name: 'Notificaciones push' })).toBeChecked();
  await page.getByRole('dialog', { name: 'Notificaciones' }).getByRole('button', { name: 'Cerrar' }).click();
  await page.evaluate(() => window.MUSCULES_SUPABASE_TEST_ADAPTER.failNextRpc(
    'remove_push_subscription', 'P0001', 'Error simulado'
  ));
  await page.getByRole('button', { name: 'Cerrar sesión' }).click();
  await expect(page.locator('#home-signout-error')).toContainText('No se pudo actualizar o consultar');
  await expect(page.getByRole('button', { name: 'Cerrar sesión' })).toBeEnabled();
  await page.getByRole('button', { name: 'Cerrar sesión' }).click();
  await expect(page).toHaveURL(/\/login\.html$/);
});

test('el cierre desde login también desasocia el dispositivo', async ({ page }) => {
  await page.goto('/index.html?__mock_push=active');
  await page.getByRole('button', { name: 'Notificaciones' }).click();
  await expect(page.getByRole('switch', { name: 'Notificaciones push' })).toBeChecked();
  await page.goto('/login.html?__mock_push=active');
  await expect(page.locator('#active-session')).toBeVisible();
  await page.locator('#logout-button').click();
  await expect(page.locator('#login-form')).toBeVisible();
  expect(await page.evaluate(() => localStorage.getItem('muscules_playwright_browser_push'))).toBeNull();
  expect(await page.evaluate(() =>
    Object.keys(window.MUSCULES_SUPABASE_TEST_ADAPTER.getPushSubscriptions())
  )).toEqual([]);
});
