const { test, expect } = require('@playwright/test');
const { REMOTE_STATE_KEY } = require('./support');

const encounterId = number => `b0000000-0000-4000-8000-${String(number).padStart(12, '0')}`;
const battle = (number, enemyId, status = 'won', reason = null) => ({
  encounterId: encounterId(number), enemyId, status, reason, claimed: false
});
const state = battles => ({
  schemaVersion: 1,
  revision: 0,
  hero: { hp: 10, maxHp: 20, atk: 10, xp: 0 },
  inventory: [],
  currentEncounter: null,
  battles
});

async function seedState(page, data) {
  await page.addInitScript(({ key, gameData }) => {
    localStorage.setItem(key, JSON.stringify({
      id: 'neo_main', updated_at: '2026-01-01T00:00:00.000Z', data: gameData
    }));
  }, { key: REMOTE_STATE_KEY, gameData: data });
}

test.beforeEach(async ({ page }, testInfo) => {
  const origin = new URL(testInfo.project.use.baseURL).origin;
  await page.route('**/*', route =>
    new URL(route.request().url()).origin === origin ? route.continue() : route.abort()
  );
});

test('historial vacío muestra el catálogo bloqueado y contador cero', async ({ page }) => {
  await seedState(page, state({}));
  await page.goto('/bestiario.html');
  const total = await page.evaluate(() => window.MUSCULES_ENEMIES.length);
  await expect(page.locator('#bestiary-count')).toHaveText(`Bestias descubiertas: 0/${total}`);
  await expect(page.locator('#bestiary-empty')).toBeVisible();
  await expect(page.locator('#bestiary-grid article')).toHaveCount(total);
  await expect(page.getByLabel('Bestia bloqueada')).toHaveCount(total);
  await expect(page.locator('#bestiary-grid .bestiary-cage')).toHaveCount(total);
  await expect(page.locator('#bestiary-grid .bestiary-sprite, #bestiary-grid button')).toHaveCount(0);
});

test('muestra tres descubrimientos en orden, sin revelar bestias bloqueadas', async ({ page }) => {
  const battles = {
    [encounterId(1)]: battle(1, 'carrotnero'),
    [encounterId(2)]: battle(2, 'ojo'),
    [encounterId(3)]: battle(3, 'petunia'),
    [encounterId(4)]: battle(4, 'lapida', 'lost', 'lapida')
  };
  await seedState(page, state(battles));
  await page.setViewportSize({ width: 393, height: 852 });
  await page.goto('/bestiario.html');
  const expected = await page.evaluate(() => window.MUSCULES_ENEMIES.map(enemy =>
    ['carrotnero', 'ojo', 'petunia'].includes(enemy.id) ? enemy.name : 'Bestia bloqueada'
  ));
  await expect(page.locator('#bestiary-count')).toHaveText(`Bestias descubiertas: 3/${expected.length}`);
  await expect(page.locator('#bestiary-empty')).toBeHidden();
  const cards = page.locator('#bestiary-grid article');
  await expect(cards).toHaveCount(expected.length);
  expect(await cards.evaluateAll(elements =>
    elements.map(element => element.getAttribute('aria-label') || element.querySelector('.bestiary-name').textContent)
  )).toEqual(expected);
  await expect(page.getByLabel('Bestia bloqueada')).toHaveCount(expected.length - 3);
  await expect(page.locator('#bestiary-grid .bestiary-sprite')).toHaveCount(3);
  await expect(page.locator('#bestiary-grid button')).toHaveCount(3);
  for (const name of ['Carrotñero', 'Ojo piojo', 'Petunia la Devoradora']) {
    const button = page.getByRole('button', { name: `Ver ficha de ${name}` });
    await expect(button).toBeEnabled();
    const icon = button.locator('img');
    await expect(icon).toHaveAttribute('src', 'assets/bestiario/lupa.png');
    await expect.poll(() => icon.evaluate(image =>
      image.complete && image.naturalWidth > image.getBoundingClientRect().width
    )).toBe(true);
    await expect(icon).toHaveCSS('image-rendering', 'auto');
    expect(await icon.evaluate(image => {
      const { width, height } = image.getBoundingClientRect();
      return { width, height };
    })).toEqual({ width: 20, height: 20 });
  }
  const locked = page.getByLabel('Bestia bloqueada');
  expect(await locked.evaluateAll(elements => elements.every(element =>
    !element.textContent.trim() && !element.querySelector('button, .bestiary-sprite')
    && element.querySelectorAll('img').length === 1
    && element.querySelector('img').getAttribute('src') === 'assets/bestiario/jaula.png'
    && element.querySelector('img').getAttribute('alt') === ''
  ))).toBe(true);
  const cage = locked.first().locator('.bestiary-cage');
  await expect.poll(() => cage.evaluate(image => image.complete && image.naturalWidth > 0)).toBe(true);
  expect(await cage.evaluate(element => {
    const { width, height } = element.getBoundingClientRect();
    return { width, height };
  })).toEqual(await page.locator('.bestiary-sprite').first().evaluate(element => {
    const { width, height } = element.getBoundingClientRect();
    return { width, height };
  }));

  const dimensions = await page.evaluate(() => {
    const scroll = document.querySelector('.bestiary-scroll');
    const heading = document.querySelector('.bestiary-frame h1');
    const count = document.querySelector('#bestiary-count');
    const top = heading.getBoundingClientRect().top;
    const bottom = count.getBoundingClientRect().bottom;
    scroll.scrollTop = scroll.scrollHeight;
    return {
      moved: scroll.scrollTop > 0,
      top, newTop: heading.getBoundingClientRect().top,
      bottom, newBottom: count.getBoundingClientRect().bottom,
      scrollWidth: document.documentElement.scrollWidth,
      viewportWidth: document.documentElement.clientWidth
    };
  });
  expect(dimensions.moved).toBe(true);
  expect(dimensions.newTop).toBe(dimensions.top);
  expect(dimensions.newBottom).toBe(dimensions.bottom);
  expect(dimensions.scrollWidth).toBeLessThanOrEqual(dimensions.viewportWidth);
});

test('el halo dorado y el hover corresponden a bestias desbloqueadas', async ({ page }) => {
  await seedState(page, state({ [encounterId(1)]: battle(1, 'ojo') }));
  await page.goto('/bestiario.html');
  const card = page.locator('.bestiary-card').filter({ hasText: 'Ojo piojo' });
  const sprite = card.locator('.bestiary-sprite');
  const button = card.locator('.bestiary-details');
  await expect(sprite).toBeVisible();
  await page.mouse.move(0, 0);
  const initial = await card.evaluate(element => {
    const bounds = element.getBoundingClientRect();
    const halo = getComputedStyle(element, '::before');
    return {
      bounds: { x: bounds.x, y: bounds.y, width: bounds.width, height: bounds.height },
      background: getComputedStyle(element.querySelector('.bestiary-sprite')).backgroundColor,
      halo: halo.backgroundImage,
      opacity: Number(halo.opacity)
    };
  });
  expect(initial.background).toBe('rgba(0, 0, 0, 0)');
  expect(initial.halo).toContain('radial-gradient');
  await card.hover();
  await expect.poll(() => sprite.evaluate(element => {
    const value = getComputedStyle(element).transform;
    const transform = new DOMMatrix(value === 'none' ? undefined : value);
    return { scale: Number(transform.a.toFixed(2)), y: Number(transform.f.toFixed(1)) };
  })).toEqual({ scale: 1.08, y: -5 });
  await expect(button).toHaveCSS('color', 'rgb(255, 212, 125)');
  await expect.poll(() => card.evaluate(element => Number(getComputedStyle(element, '::before').opacity))).toBe(1);
  expect(initial.opacity).toBeLessThan(1);
  expect(await card.evaluate(element => {
    const { x, y, width, height } = element.getBoundingClientRect();
    return { x, y, width, height };
  })).toEqual(initial.bounds);

  const locked = page.getByLabel('Bestia bloqueada').first();
  const before = await locked.evaluate(element => ({
    halo: getComputedStyle(element, '::before').content,
    background: getComputedStyle(element.querySelector('.bestiary-locked')).backgroundColor
  }));
  await locked.hover();
  expect(await locked.evaluate(element => ({
    halo: getComputedStyle(element, '::before').content,
    background: getComputedStyle(element.querySelector('.bestiary-locked')).backgroundColor
  }))).toEqual(before);
  expect(before.halo).toBe('none');
});

test('la jaula intensifica su halo y se sacude una vez por cada entrada del cursor', async ({ page }) => {
  await seedState(page, state({}));
  await page.goto('/bestiario.html');
  const locked = page.getByLabel('Bestia bloqueada').first().locator('.bestiary-locked');
  const cage = locked.locator('.bestiary-cage');
  await expect(cage).toBeVisible();
  await page.mouse.move(0, 0);
  const original = await locked.evaluate(element => {
    const { x, y, width, height } = element.getBoundingClientRect();
    const halo = getComputedStyle(element, '::before');
    return { bounds: { x, y, width, height }, background: halo.backgroundImage, opacity: Number(halo.opacity) };
  });
  expect(original.background).toContain('radial-gradient');
  await locked.hover();
  await expect.poll(() => cage.evaluate(element =>
    element.getAnimations().some(animation => animation.animationName === 'bestiary-cage-shake')
  )).toBe(true);
  expect(await cage.evaluate(element => {
    const animation = element.getAnimations().find(item => item.animationName === 'bestiary-cage-shake');
    const { duration, iterations } = animation.effect.getTiming();
    return { duration, iterations };
  })).toEqual({ duration: 400, iterations: 1 });
  await expect.poll(() => locked.evaluate(element => Number(getComputedStyle(element, '::before').opacity))).toBe(1);
  await expect.poll(() => cage.evaluate(element => element.getAnimations().length)).toBe(0);
  expect(original.opacity).toBeLessThan(1);
  expect(await locked.evaluate(element => {
    const { x, y, width, height } = element.getBoundingClientRect();
    return { x, y, width, height };
  })).toEqual(original.bounds);
  await page.mouse.move(0, 0);
  await locked.hover();
  await expect.poll(() => cage.evaluate(element => element.getAnimations().length)).toBe(1);
  await page.mouse.move(0, 0);
  await expect.poll(() => cage.evaluate(element => element.getAnimations().length)).toBe(0);
  await expect.poll(() => locked.evaluate(element =>
    Number(Number(getComputedStyle(element, '::before').opacity).toFixed(1))
  )).toBe(original.opacity);
  await expect(page.locator('#bestiary-count')).toContainText('0/');
});

test('respeta la preferencia de movimiento reducido', async ({ page }) => {
  await page.emulateMedia({ reducedMotion: 'reduce' });
  await seedState(page, state({ [encounterId(1)]: battle(1, 'ojo') }));
  await page.goto('/bestiario.html');
  const card = page.locator('.bestiary-card').filter({ hasText: 'Ojo piojo' });
  const sprite = card.locator('.bestiary-sprite');
  await card.hover();
  await expect(sprite).toHaveCSS('transform', 'none');
  await expect(sprite).toHaveCSS('transition-duration', '0s');
  await expect(card.locator('.bestiary-details')).toHaveCSS('color', 'rgb(255, 212, 125)');
  const locked = page.getByLabel('Bestia bloqueada').first().locator('.bestiary-locked');
  await locked.hover();
  await expect(locked.locator('.bestiary-cage')).toHaveCSS('animation-name', 'none');
  await expect.poll(() => locked.evaluate(element =>
    getComputedStyle(element, '::before').transitionDuration
  )).toBe('0s');
});

test.describe('interacción táctil', () => {
  test.use({ hasTouch: true, isMobile: true, viewport: { width: 393, height: 852 } });

  test('da una respuesta breve al tocar y vuelve al estado inicial', async ({ page, context }) => {
    await seedState(page, state({ [encounterId(1)]: battle(1, 'ojo') }));
    await page.goto('/bestiario.html');
    const sprite = page.locator('.bestiary-card').filter({ hasText: 'Ojo piojo' }).locator('.bestiary-sprite');
    await expect(sprite).toBeVisible();
    const bounds = await sprite.boundingBox();
    const touch = await context.newCDPSession(page);
    await touch.send('Input.dispatchTouchEvent', {
      type: 'touchStart', touchPoints: [{ x: bounds.x + bounds.width / 2, y: bounds.y + bounds.height / 2 }]
    });
    await touch.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] });
    await expect.poll(() => sprite.evaluate(element => {
      const value = getComputedStyle(element).transform;
      const transform = new DOMMatrix(value === 'none' ? undefined : value);
      return transform.a > 1 && transform.f < 0;
    })).toBe(true);
    await expect.poll(() => sprite.evaluate(element => getComputedStyle(element).transform)).toBe('none');
    await touch.detach();
  });

  test('cada toque reinicia la sacudida de la jaula sin modificar la partida', async ({ page }) => {
    await seedState(page, state({}));
    await page.goto('/bestiario.html');
    const locked = page.getByLabel('Bestia bloqueada').first().locator('.bestiary-locked');
    const cage = locked.locator('.bestiary-cage');
    await expect(cage).toBeVisible();
    const before = await page.evaluate(() => window.MUSCULES_SUPABASE_TEST_ADAPTER.getGameData());
    const bounds = await locked.boundingBox();
    const x = bounds.x + bounds.width / 2;
    const y = bounds.y + bounds.height / 2;
    await page.touchscreen.tap(x, y);
    await expect(locked).toHaveClass(/is-shaking/);
    await expect.poll(() => cage.evaluate(element => element.getAnimations().length)).toBe(1);
    await cage.evaluate(element => { window.__firstCageAnimation = element.getAnimations()[0]; });
    await page.touchscreen.tap(x, y);
    await expect.poll(() => cage.evaluate(element =>
      element.getAnimations()[0] !== window.__firstCageAnimation
      && element.getAnimations()[0]?.playState === 'running'
      && window.__firstCageAnimation.playState === 'idle'
    )).toBe(true);
    await expect.poll(() => locked.evaluate(element =>
      Number(getComputedStyle(element, '::before').opacity)
    )).toBeGreaterThan(.7);
    await expect(locked).not.toHaveClass(/is-shaking/);
    await expect(page.locator('dialog')).not.toHaveAttribute('open');
    expect(await page.evaluate(() => window.MUSCULES_SUPABASE_TEST_ADAPTER.getGameData())).toEqual(before);
    expect(await page.evaluate(() =>
      window.MUSCULES_SUPABASE_TEST_QUERIES.filter(query => query.rpc).length
    )).toBe(0);
  });

  test('un toque con movimiento reducido no anima la jaula', async ({ page }) => {
    await page.emulateMedia({ reducedMotion: 'reduce' });
    await seedState(page, state({}));
    await page.goto('/bestiario.html');
    const locked = page.getByLabel('Bestia bloqueada').first().locator('.bestiary-locked');
    await locked.locator('.bestiary-cage').tap();
    await expect(locked).not.toHaveClass(/is-shaking/);
    await expect(locked.locator('.bestiary-cage')).toHaveCSS('animation-name', 'none');
  });

  test('un toque fuera de la ficha la cierra sin navegar', async ({ page }) => {
    await seedState(page, state({ [encounterId(1)]: battle(1, 'ojo') }));
    await page.goto('/bestiario.html');
    await page.getByRole('button', { name: 'Ver ficha de Ojo piojo' }).tap();
    const dialog = page.getByRole('dialog', { name: 'Enemigo Ojo piojo' });
    await expect(dialog).toBeVisible();
    await page.touchscreen.tap(2, 2);
    await expect(dialog).toBeHidden();
    await expect(page).toHaveURL(/bestiario\.html$/);
  });
});

test('abre la ficha con datos del catálogo y cierra restaurando foco y desplazamiento', async ({ page }) => {
  await seedState(page, state({
    [encounterId(1)]: battle(1, 'carrotnero'),
    [encounterId(2)]: battle(2, 'carrotnero'),
    [encounterId(3)]: battle(3, 'carrotnero', 'lost', 'hp')
  }));
  await page.setViewportSize({ width: 393, height: 600 });
  await page.goto('/bestiario.html');
  const button = page.getByRole('button', { name: 'Ver ficha de Carrotñero' });
  await button.scrollIntoViewIfNeeded();
  const scrollTop = await page.locator('.bestiary-scroll').evaluate(element => element.scrollTop);
  expect(scrollTop).toBeGreaterThan(0);
  await button.click();
  const dialog = page.getByRole('dialog', { name: 'Enemigo' });
  const enemy = await page.evaluate(() => window.MUSCULES_ENEMIES.find(entry => entry.id === 'carrotnero'));
  await expect(dialog).toBeVisible();
  await expect(dialog.locator('#bestiary-dialog-image')).toHaveAttribute('src', enemy.image);
  await expect(dialog.locator('#bestiary-dialog-name')).toHaveText(enemy.name);
  await expect(dialog.locator('#bestiary-dialog-hp')).toHaveText(String(enemy.hp));
  await expect(dialog.locator('#bestiary-dialog-atk')).toHaveText(String(enemy.atk));
  await expect(dialog.locator('#bestiary-dialog-ability')).toHaveText(enemy.ability);
  await expect(dialog.locator('#bestiary-dialog-reward')).toHaveText(`${enemy.xp} XP`);
  await expect(dialog.locator('#bestiary-dialog-wins')).toHaveText('2');
  await expect(dialog.locator('#bestiary-dialog-losses')).toHaveText('1');
  await expect(dialog.locator('.bestiary-personal-stats img').nth(0)).toHaveAttribute('src', 'assets/bestiario/victorias.png');
  await expect(dialog.locator('.bestiary-personal-stats img').nth(1)).toHaveAttribute('src', 'assets/bestiario/derrotas.png');
  await expect(page.getByRole('button', { name: 'Cerrar ficha' })).toBeFocused();
  await page.getByRole('button', { name: 'Cerrar ficha' }).click();
  await expect(dialog).toBeHidden();
  await expect(button).toBeFocused();
  expect(await page.locator('.bestiary-scroll').evaluate(element => element.scrollTop)).toBe(scrollTop);
  expect(await page.evaluate(() =>
    window.MUSCULES_SUPABASE_TEST_QUERIES.filter(query => query.rpc).length
  )).toBe(0);
});

test('cierra con Escape o al tocar fuera y mantiene el fondo inaccesible', async ({ page }) => {
  await seedState(page, state({ [encounterId(1)]: battle(1, 'ojo') }));
  await page.goto('/bestiario.html');
  const button = page.getByRole('button', { name: 'Ver ficha de Ojo piojo' });
  const dialog = page.getByRole('dialog', { name: 'Enemigo' });
  await button.click();
  await expect(dialog).toBeVisible();
  await page.locator('.bestiary-back').evaluate(element => element.focus());
  await expect(page.getByRole('button', { name: 'Cerrar ficha' })).toBeFocused();
  await page.keyboard.press('Tab');
  expect(await page.evaluate(() =>
    document.activeElement === document.body || document.querySelector('#bestiary-dialog').contains(document.activeElement)
  )).toBe(true);
  await page.keyboard.press('Escape');
  await expect(dialog).toBeHidden();
  await expect(button).toBeFocused();
  await button.click();
  await expect(dialog).toBeVisible();
  await page.mouse.click(2, 2);
  await expect(dialog).toBeHidden();
  await expect(button).toBeFocused();
  await expect(page).toHaveURL(/bestiario\.html$/);
});

test('muestra recompensas especiales y atributos no definidos sin convertirlos en cero', async ({ page }) => {
  await seedState(page, state({
    [encounterId(1)]: battle(1, 'lapida'),
    [encounterId(2)]: battle(2, 'robapache'),
    [encounterId(3)]: battle(3, 'pescado')
  }));
  await page.goto('/bestiario.html');
  const dialog = page.getByRole('dialog', { name: 'Enemigo' });
  await page.getByRole('button', { name: 'Ver ficha de Lápida Llorona' }).click();
  await expect(dialog.locator('#bestiary-dialog-reward')).toHaveText('1 vida extra');
  await page.keyboard.press('Escape');
  await expect(dialog).toBeHidden();
  await page.getByRole('button', { name: 'Ver ficha de Robapache' }).click();
  await expect(dialog.locator('#bestiary-dialog-hp')).toHaveText('No definido');
  await expect(dialog.locator('#bestiary-dialog-atk')).toHaveText('No definido');
  await expect(dialog.locator('#bestiary-dialog-reward')).toHaveText('Ahuyentarlo; roba objeto aleatorio');
  await page.keyboard.press('Escape');
  await expect(dialog).toBeHidden();
  await page.getByRole('button', { name: 'Ver ficha de Pescado a la hoja de ajo' }).click();
  await expect(dialog.locator('#bestiary-dialog-reward')).toHaveText('Poción (por definir identificador)');
});

test('actualiza los contadores de la ficha abierta y restaura el foco tras redibujar', async ({ page }) => {
  await seedState(page, state({ [encounterId(1)]: battle(1, 'ojo') }));
  await page.goto('/bestiario.html');
  const button = page.getByRole('button', { name: 'Ver ficha de Ojo piojo' });
  await button.click();
  const dialog = page.getByRole('dialog', { name: 'Enemigo' });
  await page.evaluate(({ lossId, loss, winId, win }) => {
    const adapter = window.MUSCULES_SUPABASE_TEST_ADAPTER;
    const data = adapter.getGameData();
    data.battles[lossId] = loss;
    data.battles[winId] = win;
    data.revision++;
    adapter.setGameData(data);
    const channel = new BroadcastChannel('muscules:game_state:neo_main');
    channel.postMessage({ gameId: 'neo_main', revision: data.revision });
    channel.close();
  }, {
    lossId: encounterId(2), loss: battle(2, 'ojo', 'lost', 'hp'),
    winId: encounterId(3), win: battle(3, 'ojo')
  });
  await expect(dialog).toBeVisible();
  await expect(dialog.locator('#bestiary-dialog-wins')).toHaveText('2');
  await expect(dialog.locator('#bestiary-dialog-losses')).toHaveText('1');
  await page.keyboard.press('Escape');
  await expect(dialog).toBeHidden();
  await expect(button).toBeFocused();
});

test('avisa de un error al actualizar la ficha y restaura el desplazamiento al reintentar', async ({ page }) => {
  await seedState(page, state({ [encounterId(1)]: battle(1, 'carrotnero') }));
  await page.setViewportSize({ width: 393, height: 600 });
  await page.goto('/bestiario.html');
  const button = page.getByRole('button', { name: 'Ver ficha de Carrotñero' });
  await button.scrollIntoViewIfNeeded();
  const scrollTop = await page.locator('.bestiary-scroll').evaluate(element => element.scrollTop);
  expect(scrollTop).toBeGreaterThan(0);
  await button.click();
  const dialog = page.getByRole('dialog', { name: 'Enemigo' });
  const readId = await page.evaluate(() => window.MUSCULES_SUPABASE_TEST_ADAPTER.deferNextGameStateRead());
  await page.evaluate(() => window.dispatchEvent(new Event('focus')));
  await expect.poll(() => page.evaluate(id =>
    window.MUSCULES_SUPABASE_TEST_ADAPTER.isDeferredGameStateReadStarted(id), readId
  )).toBe(true);
  await page.evaluate(id =>
    window.MUSCULES_SUPABASE_TEST_ADAPTER.rejectDeferredGameStateRead(id, 'Lectura fallida'), readId
  );
  await expect(dialog.locator('#bestiary-dialog-status')).toContainText('No se pudieron actualizar');
  await expect(dialog.locator('#bestiary-dialog-wins')).toHaveText('1');
  await page.keyboard.press('Escape');
  await expect(dialog).toBeHidden();
  const retry = page.getByRole('button', { name: 'Reintentar' });
  await expect(retry).toBeFocused();
  await retry.click();
  await expect(button).toBeVisible();
  expect(await page.locator('.bestiary-scroll').evaluate(element => element.scrollTop)).toBe(scrollTop);
});

test('una bestia bloqueada no abre una ficha', async ({ page }) => {
  await seedState(page, state({}));
  await page.goto('/bestiario.html');
  const locked = page.getByLabel('Bestia bloqueada').first();
  await expect(locked.locator('button')).toHaveCount(0);
  await locked.click();
  await expect(page.locator('#bestiary-dialog')).not.toHaveAttribute('open');
  await expect(page).toHaveURL(/bestiario\.html$/);
});

test('la ficha es desplazable en pantallas pequeñas y respeta movimiento reducido', async ({ page }) => {
  await page.emulateMedia({ reducedMotion: 'reduce' });
  await page.setViewportSize({ width: 320, height: 400 });
  await seedState(page, state({ [encounterId(1)]: battle(1, 'carrotnero') }));
  await page.goto('/bestiario.html');
  await page.getByRole('button', { name: 'Ver ficha de Carrotñero' }).click();
  const dialog = page.getByRole('dialog', { name: 'Enemigo' });
  await expect(dialog).toHaveCSS('animation-name', 'none');
  expect(await dialog.evaluate(element => element.scrollHeight > element.clientHeight)).toBe(true);
  await dialog.locator('#bestiary-dialog-losses').scrollIntoViewIfNeeded();
  await expect(dialog.locator('#bestiary-dialog-losses')).toBeInViewport();
  await page.keyboard.press('Escape');
  await expect(dialog).toBeHidden();
});

test('sincroniza una victoria recibida durante otra lectura', async ({ page }) => {
  await seedState(page, state({}));
  await page.goto('/bestiario.html');
  await expect(page.locator('#bestiary-count')).toContainText('0/');
  const readId = await page.evaluate(() => window.MUSCULES_SUPABASE_TEST_ADAPTER.deferNextGameStateRead());
  await page.evaluate(() => window.dispatchEvent(new Event('focus')));
  await expect.poll(() => page.evaluate(id =>
    window.MUSCULES_SUPABASE_TEST_ADAPTER.isDeferredGameStateReadStarted(id), readId
  )).toBe(true);
  await page.evaluate(({ id, result }) => {
    const adapter = window.MUSCULES_SUPABASE_TEST_ADAPTER;
    const data = adapter.getGameData();
    data.battles[id] = result;
    data.revision++;
    adapter.setGameData(data);
    const channel = new BroadcastChannel('muscules:game_state:neo_main');
    channel.postMessage({ gameId: 'neo_main', revision: data.revision });
    channel.close();
  }, { id: encounterId(1), result: battle(1, 'ojo') });
  await page.evaluate(id => window.MUSCULES_SUPABASE_TEST_ADAPTER.resolveDeferredGameStateRead(id), readId);
  await expect(page.locator('#bestiary-count')).toContainText('1/');
  await expect(page.getByText('Ojo piojo')).toBeVisible();
  await expect(page.locator('#bestiary-empty')).toBeHidden();
});

test('registra una sola suscripción de actualización', async ({ page }) => {
  await page.addInitScript(() => {
    window.__bestiarySubscriptions = 0;
    const addListener = BroadcastChannel.prototype.addEventListener;
    BroadcastChannel.prototype.addEventListener = function (type, ...args) {
      if (this.name === 'muscules:game_state:neo_main' && type === 'message') {
        window.__bestiarySubscriptions++;
      }
      return addListener.call(this, type, ...args);
    };
  });
  await page.goto('/bestiario.html');
  await expect(page.locator('#bestiary-count')).toBeVisible();
  await page.evaluate(() => window.dispatchEvent(new Event('focus')));
  await expect.poll(() => page.evaluate(() => window.__bestiarySubscriptions)).toBe(1);
});

test('un error de lectura no se presenta como cero y permite reintentar', async ({ page }) => {
  await page.addInitScript(key => localStorage.setItem(key, '{invalid'), REMOTE_STATE_KEY);
  await page.goto('/bestiario.html');
  await expect(page.locator('#bestiary-status')).toContainText('No se pudo cargar el bestiario');
  await expect(page.locator('#bestiary-grid')).toBeHidden();
  await expect(page.locator('#bestiary-count')).toBeHidden();
  await page.evaluate(key => localStorage.removeItem(key), REMOTE_STATE_KEY);
  await page.getByRole('button', { name: 'Reintentar' }).click();
  await expect(page.locator('#bestiary-count')).toContainText('0/');
  await expect(page.locator('#bestiary-status')).toBeHidden();
});

test('recupera la vista después de un error al actualizar', async ({ page }) => {
  await seedState(page, state({ [encounterId(1)]: battle(1, 'ojo') }));
  await page.goto('/bestiario.html');
  await expect(page.locator('#bestiary-count')).toContainText('1/');
  const readId = await page.evaluate(() => window.MUSCULES_SUPABASE_TEST_ADAPTER.deferNextGameStateRead());
  await page.evaluate(() => window.dispatchEvent(new Event('focus')));
  await expect.poll(() => page.evaluate(id =>
    window.MUSCULES_SUPABASE_TEST_ADAPTER.isDeferredGameStateReadStarted(id), readId
  )).toBe(true);
  await page.evaluate(id =>
    window.MUSCULES_SUPABASE_TEST_ADAPTER.rejectDeferredGameStateRead(id, 'Lectura fallida'), readId
  );
  await expect(page.locator('#bestiary-status')).toContainText('Lectura fallida');
  await expect(page.locator('#bestiary-count')).toBeHidden();
  await page.getByRole('button', { name: 'Reintentar' }).click();
  await expect(page.locator('#bestiary-count')).toContainText('1/');
  await expect(page.getByText('Ojo piojo')).toBeVisible();
});

test('la vista sintética muestra tres victorias sin alterar el estado guardado', async ({ page }) => {
  const storedState = state({});
  await seedState(page, storedState);
  await page.addInitScript(() => { window.MUSCULES_BESTIARY_PREVIEW = true; });
  await page.goto('/bestiario.html');
  await expect(page.locator('#bestiary-count')).toContainText('3/');
  expect(await page.evaluate(key => JSON.parse(localStorage.getItem(key)).data, REMOTE_STATE_KEY))
    .toEqual(storedState);
});

test('no consulta la partida antes de confirmar el rol de jugador', async ({ page }) => {
  await page.goto('/bestiario.html?__mock_role=dm');
  await expect(page).toHaveURL(/\/login\.html\?next=.*reason=role/);
  const queries = await page.evaluate(() => window.MUSCULES_SUPABASE_TEST_QUERIES);
  expect(queries.filter(query => query.table === 'game_state')).toHaveLength(0);
});
