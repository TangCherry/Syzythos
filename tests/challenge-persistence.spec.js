const { test, expect } = require('@playwright/test');

async function openChallengePair(page) {
  const playerPage = await page.context().newPage();
  await page.goto('/dm-challenge.html?__mock_role=dm&__mock_backend=1');
  await expect(page.locator('#dm-challenge-status')).toContainText('Selecciona un challenge');
  await playerPage.emulateMedia({ reducedMotion: 'reduce' });
  await playerPage.goto('/challenge.html?__mock_role=player&__mock_backend=1');
  await expect(playerPage.locator('#challenge-screen')).toHaveAttribute('data-state', 'escaped');
  return playerPage;
}

async function sendAndAccept(dmPage, playerPage, challengeId) {
  await dmPage.getByLabel('Seleccionar challenge').selectOption(challengeId);
  await dmPage.getByLabel('Mensaje para Neo').fill(`Mensaje para ${challengeId}`);
  await dmPage.getByRole('button', { name: 'Guardar' }).click();
  await expect.poll(() => dmPage.evaluate(() =>
    window.MUSCULES_SUPABASE_TEST_ADAPTER.getGameData().challenges?.current?.status
  )).toBe('sent');
  const current = await dmPage.evaluate(() =>
    window.MUSCULES_SUPABASE_TEST_ADAPTER.getGameData().challenges.current
  );
  await expect(playerPage.locator('#challenge-screen')).toHaveAttribute('data-state', 'sent');
  await expect(playerPage.locator('#challenge-card')).toBeHidden();
  await playerPage.getByRole('button', { name: 'Inspeccionar la maleza' }).click();
  await playerPage.getByRole('button', { name: 'Aceptar' }).click();
  await expect.poll(() => playerPage.evaluate(() =>
    window.MUSCULES_SUPABASE_TEST_ADAPTER.getGameData().challenges?.current?.status
  )).toBe('accepted');
  return current;
}

test('Cherry y Neo sincronizan la instancia, completan una vez y solo actualizan XP', async ({ page }) => {
  const playerPage = await openChallengePair(page);
  const before = await page.evaluate(() => {
    const data = window.MUSCULES_SUPABASE_TEST_ADAPTER.getGameData();
    return { hero: data.hero, inventory: data.inventory, battles: data.battles };
  });
  const instance = await sendAndAccept(page, playerPage, 'cancion');

  await expect(playerPage.locator('#challenge-screen')).toHaveAttribute('data-state', 'accepted');
  await expect(playerPage.locator('#challenge-card')).toHaveAttribute('src', 'assets/challenges/tarjetas/cancion.png');
  await expect(playerPage.locator('#challenge-cherry-message')).toContainText('Mensaje para cancion');
  await page.getByRole('button', { name: 'Completado' }).click();

  await expect.poll(() => page.evaluate(() => {
    const data = window.MUSCULES_SUPABASE_TEST_ADAPTER.getGameData();
    return {
      revision: data.revision,
      xp: data.hero.xp,
      current: data.challenges.current,
      last: data.challenges.history.at(-1)
    };
  })).toMatchObject({
    revision: 3,
    xp: before.hero.xp + 100,
    current: null,
    last: { instanceId: instance.instanceId, challengeId: 'cancion', status: 'completed', xpAwarded: 100 }
  });
  await expect(playerPage.locator('#challenge-screen')).toHaveAttribute('data-state', 'escaped');

  const duplicate = await page.evaluate(async instanceId => {
    const client = window.MUSCULES_SUPABASE_TEST_ADAPTER.createClient();
    const current = window.MUSCULES_SUPABASE_TEST_ADAPTER.getGameData();
    return client.rpc('dm_complete_challenge', {
      p_instance_id: instanceId,
      p_reward_xp: null,
      p_expected_revision: current.revision,
      p_request_id: crypto.randomUUID()
    });
  }, instance.instanceId);
  expect(duplicate.error.code).toBe('22023');
  await expect.poll(() => page.evaluate(() =>
    window.MUSCULES_SUPABASE_TEST_ADAPTER.getGameData().hero.xp
  )).toBe(before.hero.xp + 100);
  const after = await page.evaluate(() => window.MUSCULES_SUPABASE_TEST_ADAPTER.getGameData());
  expect(after.hero.hp).toBe(before.hero.hp);
  expect(after.hero.atk).toBe(before.hero.atk);
  expect(after.inventory).toEqual(before.inventory);
  expect(after.battles).toEqual(before.battles);
});

test('el servidor simulado valida opciones, rango, XP variable y recompensas sin XP', async ({ page }) => {
  const playerPage = await openChallengePair(page);
  const initialXp = await page.evaluate(() =>
    window.MUSCULES_SUPABASE_TEST_ADAPTER.getGameData().hero.xp
  );

  await sendAndAccept(page, playerPage, 'maquillaje');
  const options = page.getByLabel('Cantidad de XP');
  await expect(options.locator('option')).toHaveText(['100 XP', '300 XP']);
  const invalidOption = await page.evaluate(async () => {
    const current = window.MUSCULES_SUPABASE_TEST_ADAPTER.getGameData();
    return window.MUSCULES_SUPABASE_TEST_ADAPTER.createClient().rpc('dm_complete_challenge', {
      p_instance_id: current.challenges.current.instanceId,
      p_reward_xp: 999,
      p_expected_revision: current.revision,
      p_request_id: crypto.randomUUID()
    });
  });
  expect(invalidOption.error.code).toBe('22023');
  await options.selectOption('300');
  await page.getByRole('button', { name: 'Completado' }).click();
  await expect.poll(() => page.evaluate(() =>
    window.MUSCULES_SUPABASE_TEST_ADAPTER.getGameData().hero.xp
  )).toBe(initialXp + 300);

  await sendAndAccept(page, playerPage, 'selfie');
  const range = page.getByLabel('Cantidad de XP');
  await expect(range).toHaveAttribute('min', '100');
  await expect(range).toHaveAttribute('max', '300');
  await range.fill('99');
  await expect(page.getByRole('button', { name: 'Completado' })).toBeDisabled();
  await range.fill('250');
  await page.getByRole('button', { name: 'Completado' }).click();
  await expect.poll(() => page.evaluate(() =>
    window.MUSCULES_SUPABASE_TEST_ADAPTER.getGameData().hero.xp
  )).toBe(initialXp + 550);

  await sendAndAccept(page, playerPage, 'chiste-malo');
  await page.getByLabel('Cantidad de XP').fill('75');
  await page.getByRole('button', { name: 'Completado' }).click();
  await expect.poll(() => page.evaluate(() =>
    window.MUSCULES_SUPABASE_TEST_ADAPTER.getGameData().hero.xp
  )).toBe(initialXp + 625);

  await sendAndAccept(page, playerPage, 'miau');
  await expect(page.locator('#dm-challenge-completion-info')).toContainText('No se asignará XP');
  await page.getByRole('button', { name: 'Completado' }).click();
  await expect.poll(() => page.evaluate(() =>
    window.MUSCULES_SUPABASE_TEST_ADAPTER.getGameData().hero.xp
  )).toBe(initialXp + 625);
});

test('rechazar conserva el historial y un jugador no puede enviar challenges', async ({ page }) => {
  await page.goto('/dm-challenge.html?__mock_role=dm&__mock_backend=1');
  await expect(page.locator('#dm-challenge-status')).toContainText('Selecciona un challenge');
  await page.getByLabel('Seleccionar challenge').selectOption('baile');
  await page.getByRole('button', { name: 'Guardar' }).click();
  await expect.poll(() => page.evaluate(() =>
    window.MUSCULES_SUPABASE_TEST_ADAPTER.getGameData().challenges?.current?.status
  )).toBe('sent');

  const playerPage = await page.context().newPage();
  await playerPage.goto('/challenge.html?__mock_role=player&__mock_backend=1');
  await playerPage.getByRole('button', { name: 'Inspeccionar la maleza' }).click();
  await playerPage.getByRole('button', { name: 'Rechazar' }).click();
  await expect.poll(() => page.evaluate(() => {
    const data = window.MUSCULES_SUPABASE_TEST_ADAPTER.getGameData();
    return { current: data.challenges.current, last: data.challenges.history.at(-1)?.status };
  })).toEqual({ current: null, last: 'rejected' });
  await expect(page.locator('#dm-challenge-select')).toBeEnabled();

  const playerSend = await playerPage.evaluate(async () => {
    const current = window.MUSCULES_SUPABASE_TEST_ADAPTER.getGameData();
    return window.MUSCULES_SUPABASE_TEST_ADAPTER.createClient().rpc('dm_send_challenge', {
      p_challenge_id: 'abrazo',
      p_dm_message: '',
      p_expected_revision: current.revision,
      p_request_id: crypto.randomUUID()
    });
  });
  expect(playerSend.error.code).toBe('42501');
});
