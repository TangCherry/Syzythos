const { test, expect } = require('@playwright/test');

function challengeUrl(state, id) {
  const params = new URLSearchParams({
    __mock_role: 'dm',
    __mock_challenge_state: state,
    __mock_challenge_id: id
  });
  return `/dm-challenge.html?${params}`;
}

test('el panel muestra los 45 challenges y los datos del seleccionado', async ({ page }) => {
  await page.goto('/dm-challenge.html?__mock_role=dm');

  const selector = page.getByLabel('Seleccionar challenge');
  await expect(selector.locator('option')).toHaveCount(45);
  await selector.selectOption('maquillaje');
  await expect(page.locator('#dm-challenge-objective')).toContainText('¿Me dejas maquillarte?');
  await expect(page.locator('#dm-challenge-reward-summary')).toContainText('100 xp por pestañas enchinadas');
});

test('Guardar bloquea los campos activos y permite simular la respuesta de Neo', async ({ page }) => {
  await page.goto('/dm-challenge.html?__mock_role=dm');
  await page.getByLabel('Mensaje para Neo').fill('Cuando estés listo, inténtalo.');
  await page.getByRole('button', { name: 'Guardar' }).click();

  await expect(page.locator('#dm-challenge-select')).toBeDisabled();
  await expect(page.getByLabel('Mensaje para Neo')).toBeDisabled();
  await expect(page.getByRole('button', { name: 'Guardar' })).toBeDisabled();
  await expect(page.getByRole('button', { name: 'Completado' })).toBeDisabled();
  await expect(page.getByRole('region', { name: 'Simulación de respuesta de Neo' })).toBeVisible();

  await page.getByRole('button', { name: 'Neo acepta' }).click();
  await expect(page.locator('#dm-challenge-status')).toContainText('Neo aceptó');
  await expect(page.getByRole('button', { name: 'Completado' })).toBeEnabled();
  await expect(page.getByRole('button', { name: 'Cancelar' })).toBeEnabled();
  await expect(page.locator('#dm-challenge-select')).toBeDisabled();
});

test('rechazar libera el formulario y cancelar cierra sin recompensa', async ({ page }) => {
  await page.goto('/dm-challenge.html?__mock_role=dm');
  await page.getByRole('button', { name: 'Guardar' }).click();
  await page.getByRole('button', { name: 'Neo rechaza' }).click();
  await expect(page.locator('#dm-challenge-status')).toContainText('Puedes enviar otro');
  await expect(page.locator('#dm-challenge-select')).toBeEnabled();
  await expect(page.getByRole('button', { name: 'Guardar' })).toBeEnabled();

  await page.getByRole('button', { name: 'Guardar' }).click();
  await page.getByRole('button', { name: 'Neo acepta' }).click();
  await page.getByRole('button', { name: 'Cancelar' }).click();
  await expect(page.locator('#dm-challenge-status')).toContainText('sin recompensa');
  await expect(page.locator('#dm-challenge-status')).toContainText('XP real');
});

test('al completar un XP fijo, solo muestra un resultado mock y preserva el XP real', async ({ page }) => {
  await page.goto(challengeUrl('accepted', 'abrazo'));
  await expect(page.locator('#dm-challenge-completion-info')).toContainText('100 XP');
  await page.getByRole('button', { name: 'Completado' }).click();

  await expect(page.locator('#dm-challenge-status')).toContainText('XP simulado: 100');
  await expect(page.locator('#dm-challenge-status')).toContainText('el XP real no cambió');
});

test('XP por rango valida sus límites y XP variable permite ingresar una cantidad', async ({ page }) => {
  await page.goto(challengeUrl('accepted', 'selfie'));
  const range = page.getByLabel('Cantidad de XP');
  await expect(range).toHaveAttribute('min', '100');
  await expect(range).toHaveAttribute('max', '300');
  await range.fill('99');
  await expect(page.getByRole('button', { name: 'Completado' })).toBeDisabled();
  await range.fill('250');
  await page.getByRole('button', { name: 'Completado' }).click();
  await expect(page.locator('#dm-challenge-status')).toContainText('XP simulado: 250');

  await page.goto(challengeUrl('accepted', 'chiste-malo'));
  await expect(page.getByLabel('Cantidad de XP')).toHaveAttribute('min', '0');
  await expect(page.getByLabel('Cantidad de XP')).not.toHaveAttribute('max', /.+/);
  await page.getByLabel('Cantidad de XP').fill('75');
  await page.getByRole('button', { name: 'Completado' }).click();
  await expect(page.locator('#dm-challenge-status')).toContainText('XP simulado: 75');
});

test('XP con opciones restringe la elección y recompensas no XP se pueden completar sin XP', async ({ page }) => {
  await page.goto(challengeUrl('accepted', 'maquillaje'));
  const amount = page.getByLabel('Cantidad de XP');
  await expect(amount.locator('option')).toHaveText(['100 XP', '300 XP']);
  await amount.selectOption('300');
  await page.getByRole('button', { name: 'Completado' }).click();
  await expect(page.locator('#dm-challenge-status')).toContainText('XP simulado: 300');

  await page.goto(challengeUrl('accepted', 'miau'));
  await expect(page.locator('#dm-challenge-completion-info')).toContainText('No se asignará XP');
  await page.getByRole('button', { name: 'Completado' }).click();
  await expect(page.locator('#dm-challenge-status')).toContainText('Completado sin asignar XP');
  await expect(page.locator('#dm-challenge-status')).toContainText('Te maullaré al oído');
});
