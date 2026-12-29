const { test, expect } = require('@playwright/test');

test('Cherry ve avisos no leídos, puede marcar uno y todos como leídos y persiste al recargar', async ({ page }) => {
  await page.goto('/dm.html?__mock_role=dm&__mock_notifications=1');

  const bell = page.getByRole('button', { name: 'Notificaciones, 2 sin leer' });
  await expect(bell).toBeVisible();
  await expect(page.locator('#dm-notification-count')).toHaveText('2');
  await bell.click();

  const dialog = page.getByRole('dialog', { name: 'Notificaciones' });
  await expect(dialog).toBeVisible();
  await expect(dialog.locator('.dm-notification-item.is-unread')).toHaveCount(2);
  await expect(dialog.locator('.dm-notification-item.is-read')).toHaveCount(1);
  await expect(dialog.getByText('Challenge: Canción')).toBeVisible();
  await expect(dialog.locator('time')).toHaveCount(3);

  await dialog.getByRole('button', { name: 'Marcar como leída: Neo aceptó un challenge' }).first().click();
  await expect(page.locator('#dm-notification-count')).toHaveText('1');
  await expect(dialog.locator('.dm-notification-item.is-unread')).toHaveCount(1);
  await dialog.getByRole('button', { name: 'Marcar todas como leídas' }).click();
  await expect(page.locator('#dm-notification-count')).toBeHidden();
  await expect(dialog.locator('.dm-notification-item.is-unread')).toHaveCount(0);

  await page.reload();
  await expect(page.getByRole('button', { name: 'Notificaciones, ninguna sin leer' })).toBeVisible();
  await page.locator('#dm-notification-open').click();
  await expect(page.getByRole('dialog', { name: 'Notificaciones' })
    .locator('.dm-notification-item.is-unread')).toHaveCount(0);
});

test('marca todas las notificaciones de Cherry aunque las pendientes estén fuera de las 50 visibles', async ({ page }) => {
  await page.goto('/dm.html?__mock_role=dm');
  await page.evaluate(() => {
    const now = Date.now();
    const notifications = Array.from({ length: 115 }, (_, index) => {
      const isRead = index < 50;
      return {
        id: crypto.randomUUID(),
        eventType: 'challenge.accepted',
        recipientId: 'mock-dm',
        title: 'Neo aceptó un challenge',
        message: 'Neo aceptó el challenge.',
        createdAt: new Date(now - index * 1000).toISOString(),
        isRead,
        readAt: isRead ? new Date(now).toISOString() : null,
        relatedEventType: 'challenge',
        relatedEventId: crypto.randomUUID(),
        relatedEventData: { challengeId: 'cancion' }
      };
    });
    notifications.push({
      ...notifications[50],
      id: crypto.randomUUID(),
      recipientId: 'other-dm'
    });
    window.MUSCULES_SUPABASE_TEST_ADAPTER.setNotifications(notifications);
  });
  await page.reload();

  const bell = page.getByRole('button', { name: 'Notificaciones, 65 sin leer' });
  await expect(bell).toBeVisible();
  await expect(page.locator('#dm-notification-count')).toHaveText('65');
  await bell.click();
  const dialog = page.getByRole('dialog', { name: 'Notificaciones' });
  await expect(dialog.locator('.dm-notification-item.is-read')).toHaveCount(50);
  await expect(dialog.locator('.dm-notification-item.is-unread')).toHaveCount(0);
  await dialog.getByRole('button', { name: 'Marcar todas como leídas' }).click();
  await expect(page.getByRole('button', { name: 'Notificaciones, ninguna sin leer' })).toBeVisible();
  await expect(page.locator('#dm-notification-count')).toBeHidden();
  const stored = await page.evaluate(() => window.MUSCULES_SUPABASE_TEST_ADAPTER.getNotifications());
  expect(stored.filter(notification => notification.recipientId === 'mock-dm' && !notification.isRead)).toHaveLength(0);
  expect(stored.find(notification => notification.recipientId === 'other-dm').isRead).toBe(false);

  await page.reload();
  await expect(page.getByRole('button', { name: 'Notificaciones, ninguna sin leer' })).toBeVisible();
});

test('seleccionar una notificación de challenge abre el panel DM', async ({ page }) => {
  await page.goto('/dm.html?__mock_role=dm&__mock_notifications=1');
  await page.locator('#dm-notification-open').click();
  const dialog = page.getByRole('dialog', { name: 'Notificaciones' });
  await dialog.getByRole('button', { name: /Challenge: Canción/ }).click();
  await expect(page).toHaveURL(/\/dm-challenge\.html$/);
  await expect(page.getByRole('heading', { name: 'Neo' })).toBeVisible();
});

test('una respuesta de Neo genera una sola notificación persistente para Cherry', async ({ page }) => {
  const playerPage = await page.context().newPage();
  await page.goto('/dm-challenge.html?__mock_role=dm&__mock_backend=1');
  await page.getByLabel('Seleccionar challenge').selectOption('baile');
  await page.getByRole('button', { name: 'Guardar' }).click();
  await expect.poll(() => page.evaluate(() =>
    window.MUSCULES_SUPABASE_TEST_ADAPTER.getGameData().challenges?.current?.status
  )).toBe('sent');

  await playerPage.emulateMedia({ reducedMotion: 'reduce' });
  await playerPage.goto('/challenge.html?__mock_role=player&__mock_backend=1');
  await expect(playerPage.locator('#challenge-screen')).toHaveAttribute('data-state', 'sent');
  await playerPage.getByRole('button', { name: 'Inspeccionar la maleza' }).click();
  await playerPage.getByRole('button', { name: 'Aceptar' }).click();
  await expect.poll(() => playerPage.evaluate(() =>
    window.MUSCULES_SUPABASE_TEST_ADAPTER.getNotifications().length
  )).toBe(1);

  await page.getByRole('button', { name: 'Completado' }).click();
  await expect.poll(() => page.evaluate(() =>
    window.MUSCULES_SUPABASE_TEST_ADAPTER.getGameData().challenges?.current
  )).toBeNull();
  await page.getByLabel('Seleccionar challenge').selectOption('miau');
  await page.getByRole('button', { name: 'Guardar' }).click();
  await expect.poll(() => page.evaluate(() =>
    window.MUSCULES_SUPABASE_TEST_ADAPTER.getGameData().challenges?.current?.status
  )).toBe('sent');
  await playerPage.reload();
  await playerPage.getByRole('button', { name: 'Inspeccionar la maleza' }).click();
  await playerPage.getByRole('button', { name: 'Rechazar' }).click();
  await expect.poll(() => playerPage.evaluate(() =>
    window.MUSCULES_SUPABASE_TEST_ADAPTER.getNotifications().length
  )).toBe(2);

  const unauthorized = await playerPage.evaluate(() =>
    window.MUSCULES_SUPABASE_TEST_ADAPTER.createClient().rpc('dm_list_notifications', { p_limit: 50 })
  );
  expect(unauthorized.error.code).toBe('42501');

  await page.goto('/dm.html?__mock_role=dm');
  await expect(page.getByRole('button', { name: 'Notificaciones, 2 sin leer' })).toBeVisible();
  await page.locator('#dm-notification-open').click();
  const dialog = page.getByRole('dialog', { name: 'Notificaciones' });
  await expect(dialog.getByText('Neo aceptó un challenge')).toBeVisible();
  await expect(dialog.getByText('Challenge: Baile')).toBeVisible();
  await expect(dialog.getByText('Neo rechazó un challenge')).toBeVisible();
  await expect(dialog.getByText('Challenge: ¿Miau?')).toBeVisible();
});
