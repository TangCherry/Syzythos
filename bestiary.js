import './enemies.js';

const UUID_PATTERN = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const EXCLUDED_REASONS = new Set(['time', 'escape', 'replaced']);

export function getBestiary(gameData) {
  const catalog = window.MUSCULES_ENEMIES;
  if (!Array.isArray(catalog)) {
    throw new Error('El catálogo de enemigos no está disponible.');
  }
  if (!gameData || typeof gameData !== 'object' || Array.isArray(gameData)
    || !gameData.battles || typeof gameData.battles !== 'object'
    || Array.isArray(gameData.battles)) {
    throw new Error('El historial de batallas no tiene un formato válido.');
  }

  const entries = [];
  const byEnemy = new Map();
  for (const enemy of catalog) {
    if (!enemy || typeof enemy !== 'object' || typeof enemy.id !== 'string'
      || !enemy.id || byEnemy.has(enemy.id)) {
      throw new Error('El catálogo contiene un enemigo o identificador inválido.');
    }
    const entry = { ...structuredClone(enemy), unlocked: false, wins: 0, losses: 0 };
    entries.push(entry);
    byEnemy.set(enemy.id, entry);
  }

  const encounters = new Map();
  for (const battle of Object.values(gameData.battles)) {
    if (!battle || typeof battle !== 'object' || Array.isArray(battle)
      || typeof battle.enemyId !== 'string' || !battle.enemyId) {
      throw new Error('El historial contiene una batalla inválida.');
    }
    const entry = byEnemy.get(battle.enemyId);
    if (!entry) continue;

    if (typeof battle.encounterId !== 'string' || !UUID_PATTERN.test(battle.encounterId)
      || !['active', 'won', 'lost'].includes(battle.status)
      || (battle.reason != null && typeof battle.reason !== 'string')) {
      throw new Error('El historial contiene un encuentro o resultado inválido.');
    }
    const encounterId = battle.encounterId.toLowerCase();
    const reason = battle.reason ?? null;
    const previous = encounters.get(encounterId);
    if (previous) {
      if (previous.enemyId !== battle.enemyId || previous.status !== battle.status
        || previous.reason !== reason) {
        throw new Error('El historial contiene resultados contradictorios para un encuentro.');
      }
      continue;
    }
    encounters.set(encounterId, { enemyId: battle.enemyId, status: battle.status, reason });

    if (EXCLUDED_REASONS.has(reason)) continue;
    if (battle.status === 'won') {
      entry.wins += 1;
      entry.unlocked = true;
    } else if (battle.status === 'lost' && (reason === 'hp' || reason === 'lapida')) {
      entry.losses += 1;
    }
  }

  return {
    entries,
    discovered: entries.filter(entry => entry.unlocked).length,
    total: entries.length
  };
}
