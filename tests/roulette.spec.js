const { test, expect } = require('@playwright/test');

test('Ruleta abre el popup visual adjunto y Escape regresa al perfil', async ({ page }) => {
  await page.goto('/ruleta.html');
  const popup = page.getByRole('dialog', { name: 'Aviso: ruleta en construcción' });
  await expect(popup).toBeVisible();
  await expect(popup.locator('img')).toHaveAttribute('src', 'assets/ruleta/aviso-construccion.png');
  await page.keyboard.press('Escape');
  await expect(page).toHaveURL(/\/perfil\.html$/);
});

test('el botón de cerrar el popup regresa al perfil', async ({ page }) => {
  await page.goto('/ruleta.html');
  await page.getByRole('button', { name: 'Cerrar aviso' }).click();
  await expect(page).toHaveURL(/\/perfil\.html$/);
});
