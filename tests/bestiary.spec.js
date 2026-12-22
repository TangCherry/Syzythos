const { test, expect } = require('@playwright/test');

const encounterId = number => `a0000000-0000-4000-8000-${String(number).padStart(12, '0')}`;
const battle = (number, enemyId, status, reason = null, claimed = false) => ({
  encounterId: encounterId(number), enemyId, status, reason, claimed
});

test.beforeEach(async ({ page }, testInfo) => {
  const origin = new URL(testInfo.project.use.baseURL).origin;
  await page.route('**/*', route => {
    if (new URL(route.request().url()).origin === origin) return route.continue();
    return route.abort();
  });
  await page.goto('/combate-qa.html');
});

async function bestiary(page, battles) {
  return page.evaluate(async history => {
    const { getBestiary } = await import('/bestiary.js');
    return getBestiary({ battles: history });
  }, battles);
}

test('historial vacío usa el catálogo completo, incluidos enemigos deshabilitados', async ({ page }) => {
  const result = await page.evaluate(async () => {
    const { getBestiary } = await import('/bestiary.js');
    const originalCount = window.MUSCULES_ENEMIES.length;
    window.MUSCULES_ENEMIES.push({ id: 'synthetic-disabled', hp: null, atk: null });
    const summary = getBestiary({ battles: {} });
    return { originalCount, summary };
  });

  expect(result.summary.total).toBe(result.originalCount + 1);
  expect(result.summary.entries).toHaveLength(result.summary.total);
  expect(result.summary.discovered).toBe(0);
  expect(result.summary.entries.every(entry => !entry.unlocked && entry.wins === 0 && entry.losses === 0)).toBe(true);
  expect(result.summary.entries.find(entry => entry.id === 'robapache')).toMatchObject({
    hp: null, atk: null, xp: null, unlocked: false
  });
  expect(result.summary.entries.find(entry => entry.id === 'synthetic-disabled')).toMatchObject({
    hp: null, atk: null, unlocked: false
  });
});

test('victorias y derrotas válidas se agregan por enemigo sin depender de la recompensa', async ({ page }) => {
  const history = {
    one: battle(1, 'carrotnero', 'won', null, false),
    two: battle(2, 'carrotnero', 'won', null, true),
    three: battle(3, 'carrotnero', 'lost', 'hp'),
    four: battle(4, 'lapida', 'lost', 'lapida'),
    five: battle(5, 'ojo', 'won'),
    six: battle(6, 'petunia', 'won'),
    seven: battle(7, 'buho', 'lost', 'hp')
  };
  const result = await bestiary(page, history);

  expect(result.discovered).toBe(3);
  expect(result.entries.find(entry => entry.id === 'carrotnero')).toMatchObject({
    unlocked: true, wins: 2, losses: 1
  });
  expect(result.entries.find(entry => entry.id === 'lapida')).toMatchObject({
    unlocked: false, wins: 0, losses: 1, xp: 0, reward: { type: 'extra_life', amount: 1 }
  });
  expect(result.entries.find(entry => entry.id === 'buho')).toMatchObject({
    unlocked: false, wins: 0, losses: 1
  });
  expect(result.entries.find(entry => entry.id === 'ojo')).toMatchObject({ unlocked: true, wins: 1, losses: 0 });
  expect(result.entries.find(entry => entry.id === 'petunia')).toMatchObject({ unlocked: true, wins: 1, losses: 0 });
});

test('expiraciones, huidas, reemplazos y enemigos desconocidos no cuentan', async ({ page }) => {
  const result = await bestiary(page, {
    one: battle(1, 'ojo', 'lost', 'time'),
    two: battle(2, 'ojo', 'lost', 'escape'),
    three: battle(3, 'ojo', 'lost', 'replaced'),
    four: battle(4, 'ojo', 'active'),
    five: battle(5, 'ojo', 'won', 'time'),
    six: battle(6, 'unknown-enemy', 'won'),
    seven: battle(7, 'ojo', 'won', 'escape'),
    eight: battle(8, 'ojo', 'won', 'replaced')
  });

  expect(result.discovered).toBe(0);
  expect(result.entries.find(entry => entry.id === 'ojo')).toMatchObject({
    unlocked: false, wins: 0, losses: 0
  });
  expect(result.entries.every(entry => entry.wins === 0 && entry.losses === 0)).toBe(true);
});

test('cada UUID se cuenta una vez y los resultados contradictorios fallan explícitamente', async ({ page }) => {
  const first = battle(10, 'ojo', 'won');
  const duplicate = { ...first, encounterId: first.encounterId.toUpperCase(), claimed: true };
  const result = await bestiary(page, { first, duplicate });
  expect(result.entries.find(entry => entry.id === 'ojo')).toMatchObject({ unlocked: true, wins: 1, losses: 0 });

  const message = await page.evaluate(async history => {
    const { getBestiary } = await import('/bestiary.js');
    try {
      getBestiary({ battles: history });
    } catch (error) {
      return error.message;
    }
    return null;
  }, { first, duplicate: { ...duplicate, status: 'lost', reason: 'hp' } });
  expect(message).toContain('resultados contradictorios');
});

test('cambiar la vida del héroe no reinicia el bestiario', async ({ page }) => {
  const result = await page.evaluate(async history => {
    const { getBestiary } = await import('/bestiary.js');
    return [
      getBestiary({ hero: { hp: 0 }, battles: history }),
      getBestiary({ hero: { hp: 1 }, battles: history })
    ];
  }, { win: battle(1, 'ojo', 'won'), loss: battle(2, 'ojo', 'lost', 'hp') });

  expect(result[0]).toEqual(result[1]);
  expect(result[1].entries.find(entry => entry.id === 'ojo')).toMatchObject({
    unlocked: true, wins: 1, losses: 1
  });
});

test('usa los datos actuales del catálogo sin modificarlo ni alterar el historial', async ({ page }) => {
  const history = { first: battle(1, 'pescado', 'won') };
  const result = await page.evaluate(async battles => {
    const { getBestiary } = await import('/bestiary.js');
    const before = JSON.stringify(battles);
    const catalogEntry = window.MUSCULES_ENEMIES.find(enemy => enemy.id === 'pescado');
    const originalReward = catalogEntry.reward.description;
    const summary = getBestiary({ battles });
    const entry = summary.entries.find(enemy => enemy.id === 'pescado');
    const expected = structuredClone(catalogEntry);
    entry.reward.description = 'changed';
    return { before, after: JSON.stringify(battles), expected, entry, originalReward, catalogReward: catalogEntry.reward.description };
  }, history);

  expect(result.after).toBe(result.before);
  expect(result.catalogReward).toBe(result.originalReward);
  expect(result.entry).toMatchObject({
    ...result.expected,
    reward: { ...result.expected.reward, description: 'changed' },
    unlocked: true, wins: 1, losses: 0
  });
  expect(result.entry.xp).toBeNull();
});

test('rechaza historiales inválidos en vez de presentar contadores vacíos', async ({ page }) => {
  const errors = await page.evaluate(async () => {
    const { getBestiary } = await import('/bestiary.js');
    return [
      {},
      { battles: [] },
      { battles: { invalid: { enemyId: 'ojo', encounterId: 'not-a-uuid', status: 'won' } } }
    ].map(data => {
      try {
        getBestiary(data);
      } catch (error) {
        return error.message;
      }
      return null;
    });
  });

  expect(errors.every(Boolean)).toBe(true);
});
