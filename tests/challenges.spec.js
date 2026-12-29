const { test, expect } = require('@playwright/test');

async function openPreview(page, state, challenge = 'abrazo') {
  await page.goto(`/challenge.html?__mock_challenge_state=${state}&__mock_challenge_id=${challenge}`);
}

test('muestra la vista vacía cuando no hay un challenge activo', async ({ page }) => {
  await openPreview(page, 'escaped');
  await expect(page.getByRole('heading', { name: 'Uy, se escapó.' })).toBeVisible();
  await expect(page.getByText('Inténtalo luego de nuevo')).toBeVisible();
  await expect(page.locator('#escaped-grass')).toBeVisible();
  await expect(page.getByRole('button', { name: 'Aceptar' })).toBeHidden();
});

test('tocar el pasto reproduce la sacudida de la maleza sin cambiar el estado', async ({ page }) => {
  await openPreview(page, 'escaped');
  await page.getByRole('button', { name: 'Tocar el pasto' }).click();
  await expect(page.locator('#escaped-grass')).toHaveClass(/is-shaking/);
  await expect(page.getByText('Uy, se escapó.')).toBeVisible();
  await expect(page.getByText('Inténtalo luego de nuevo')).toBeVisible();
  await expect(page.locator('#challenge-screen')).toHaveAttribute('data-state', 'escaped');
  await expect(page.locator('#escaped-grass')).not.toHaveClass(/is-shaking/, { timeout: 1200 });
  await page.getByRole('button', { name: 'Tocar el pasto' }).click();
  await expect(page.locator('#escaped-grass')).toHaveClass(/is-shaking/);
});

test('el toque del pasto respeta movimiento reducido', async ({ page }) => {
  await page.emulateMedia({ reducedMotion: 'reduce' });
  await openPreview(page, 'escaped');
  await page.getByRole('button', { name: 'Tocar el pasto' }).click();
  await expect(page.locator('#escaped-grass')).not.toHaveClass(/is-shaking/);
  await expect(page.getByText('Uy, se escapó.')).toBeVisible();
});

test('challenge enviado muestra la maleza tocable y la indicación de inspección', async ({ page }) => {
  await openPreview(page, 'sent');
  await expect(page.locator('#challenge-screen')).toHaveAttribute('data-state', 'sent');
  await expect(page.locator('#challenge-grass')).toBeVisible();
  await expect(page.getByRole('button', { name: 'Inspeccionar la maleza' })).toBeVisible();
  await expect(page.getByText('Da click para inspeccionar')).toBeVisible();
  await expect(page.locator('#challenge-inspect')).toHaveCSS('border-top-width', '0px');
  await expect(page.getByRole('button', { name: 'Aceptar' })).toBeHidden();
});

test('inspeccionar revela la tarjeta y presenta los controles al terminar', async ({ page }) => {
  await openPreview(page, 'sent', 'baile');
  await page.getByRole('button', { name: 'Inspeccionar la maleza' }).click();
  await expect(page.locator('#challenge-screen')).toHaveAttribute('data-state', 'revealed');
  await expect(page.locator('#challenge-card')).toHaveAttribute('src', 'assets/challenges/tarjetas/baile.png');
  await expect(page.getByRole('button', { name: 'Aceptar' })).toBeHidden();
  await expect(page.getByRole('button', { name: 'Rechazar' })).toBeHidden();
  await expect(page.getByRole('button', { name: 'Aceptar' })).toBeVisible({ timeout: 2500 });
  await expect(page.locator('#challenge-accept')).toHaveCSS('border-top-width', '0px');
  await expect(page.locator('#challenge-reject')).toHaveCSS('border-top-width', '0px');
});

test('un challenge revelado directamente reproduce una sola secuencia', async ({ page }) => {
  await openPreview(page, 'revealed');
  await expect(page.locator('#challenge-screen')).toHaveClass(/is-revealing/);
  await expect(page.getByRole('button', { name: 'Inspeccionar la maleza' })).toBeHidden();
  await expect(page.getByRole('button', { name: 'Aceptar' })).toBeVisible({ timeout: 2500 });
  await expect(page.locator('#challenge-screen')).not.toHaveClass(/is-revealing/);
});

test('aceptar deja la tarjeta y el mensaje de Cherry sin controles', async ({ page }) => {
  await page.emulateMedia({ reducedMotion: 'reduce' });
  await openPreview(page, 'revealed');
  await page.getByRole('button', { name: 'Aceptar' }).click();
  await expect(page.locator('#challenge-screen')).toHaveAttribute('data-state', 'accepted');
  await expect(page.locator('#challenge-card')).toBeVisible();
  await expect(page.getByText('Cherry: «¡Sabía que podías hacerlo, Neo!»')).toBeVisible();
  await expect(page.getByRole('button', { name: 'Aceptar' })).toBeHidden();
  await expect(page.getByRole('button', { name: 'Rechazar' })).toBeHidden();
});

test('challenge aceptado desde el inicio omite la animación', async ({ page }) => {
  await openPreview(page, 'accepted', 'baile');
  await expect(page.locator('#challenge-card')).toHaveAttribute('src', 'assets/challenges/tarjetas/baile.png');
  await expect(page.locator('#challenge-screen')).toHaveAttribute('data-state', 'accepted');
  await expect(page.locator('#challenge-screen')).not.toHaveClass(/is-revealing/);
  await expect(page.getByText('Cherry: «¡Sabía que podías hacerlo, Neo!»')).toBeVisible();
  await expect(page.getByRole('button', { name: 'Aceptar' })).toBeHidden();
});

test('rechazar vuelve a la vista sin challenge activo', async ({ page }) => {
  await page.emulateMedia({ reducedMotion: 'reduce' });
  await openPreview(page, 'revealed');
  await page.getByRole('button', { name: 'Rechazar' }).click();
  await expect(page.getByRole('heading', { name: 'Uy, se escapó' })).toBeVisible();
  await expect(page.locator('#challenge-card')).toBeHidden();
});
