const SUPABASE_SDK_URL = 'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.119.2/+esm';
let clientPromise;
const gameStateChannel = typeof BroadcastChannel === 'function'
  ? new BroadcastChannel('muscules:game_state:neo_main')
  : null;

export function subscribeToGameState(onChange) {
  if (!gameStateChannel || typeof onChange !== 'function') return () => {};
  const listener = event => {
    if (event.data?.gameId === 'neo_main') void onChange();
  };
  gameStateChannel.addEventListener('message', listener);
  return () => gameStateChannel.removeEventListener('message', listener);
}

export async function getSupabaseClient() {
  const testAdapter = window.MUSCULES_SUPABASE_TEST_ADAPTER;
  if (testAdapter && ['localhost', '127.0.0.1'].includes(location.hostname)) {
    return testAdapter.createClient();
  }

  const config = window.MUSCULES_SUPABASE_CONFIG;
  if (!config || typeof config.url !== 'string' || typeof config.publishableKey !== 'string'
    || !config.url || !config.publishableKey) {
    throw new Error('Falta la configuración pública de Supabase. Revisa SUPABASE_URL y SUPABASE_PUBLISHABLE_KEY.');
  }

  clientPromise ??= import(SUPABASE_SDK_URL).then(({ createClient }) => createClient(
    config.url,
    config.publishableKey,
    {
      auth: {
        autoRefreshToken: true,
        detectSessionInUrl: true,
        persistSession: true
      }
    }
  ));
  return clientPromise;
}

export async function getCurrentSession() {
  const client = await getSupabaseClient();
  const { data, error } = await client.auth.getSession();
  if (error) throw new Error(`No se pudo obtener la sesión: ${error.message}`);
  return data.session;
}

export async function getUserRole(userId) {
  if (typeof userId !== 'string' || !userId) {
    throw new Error('La sesión no contiene un identificador de usuario válido.');
  }

  const client = await getSupabaseClient();
  const { data, error } = await client
    .from('game_members')
    .select('role')
    .eq('user_id', userId)
    .maybeSingle();
  if (error) throw new Error(`No se pudo consultar el rol del usuario: ${error.message}`);
  if (!data || !['dm', 'player'].includes(data.role)) {
    throw new Error('El usuario autenticado no tiene un rol válido en esta partida.');
  }
  return data.role;
}

export async function readRemoteGameState() {
  const client = await getSupabaseClient();
  const { data, error } = await client
    .from('game_state')
    .select('id, data, updated_at')
    .eq('id', 'neo_main')
    .single();
  if (error) throw new Error(`No se pudo leer el estado remoto de neo_main: ${error.message}`);
  if (data?.id !== 'neo_main') throw new Error('Supabase devolvió una partida distinta de neo_main.');
  validateGameData(data?.data);
  return data;
}

export function validateGameData(gameData) {
  if (!gameData || typeof gameData !== 'object' || Array.isArray(gameData)
    || !Number.isSafeInteger(gameData.revision) || gameData.revision < 0
    || gameData.schemaVersion !== 1) {
    throw new Error('El estado remoto de neo_main tiene una versión o revisión inválida.');
  }
  const hero = gameData.hero;
  if (!hero || typeof hero !== 'object' || Array.isArray(hero)
    || !Number.isSafeInteger(hero.hp) || !Number.isSafeInteger(hero.maxHp)
    || !Number.isSafeInteger(hero.atk) || !Number.isSafeInteger(hero.xp)
    || hero.hp < 0 || hero.maxHp < 1 || hero.hp > hero.maxHp
    || hero.atk < 0 || hero.xp < 0) {
    throw new Error('Las estadísticas remotas de Neo no tienen un formato válido.');
  }
  if (!Array.isArray(gameData.inventory) || gameData.inventory.length > 15
    || gameData.inventory.some(item => typeof item !== 'string')) {
    throw new Error('El inventario remoto de Neo no tiene un formato válido.');
  }
  if (!gameData.battles || typeof gameData.battles !== 'object' || Array.isArray(gameData.battles)) {
    throw new Error('El historial remoto de batallas no tiene un formato válido.');
  }
  if (gameData.currentEncounter !== null
    && (!gameData.currentEncounter || typeof gameData.currentEncounter !== 'object'
      || typeof gameData.currentEncounter.encounterId !== 'string'
      || typeof gameData.currentEncounter.enemyId !== 'string')) {
    throw new Error('El encuentro remoto actual no tiene un formato válido.');
  }
  if (gameData.challenges !== undefined) {
    const challengeState = gameData.challenges;
    if (!challengeState || typeof challengeState !== 'object' || Array.isArray(challengeState)
      || !Array.isArray(challengeState.history)
      || !Object.hasOwn(challengeState, 'current')) {
      throw new Error('El historial remoto de challenges no tiene un formato válido.');
    }

    const seenInstances = new Set();
    const validateChallengeRecord = (record, allowedStatuses, requireResolution) => {
      if (!record || typeof record !== 'object' || Array.isArray(record)
        || typeof record.instanceId !== 'string'
        || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(record.instanceId)
        || typeof record.challengeId !== 'string' || !record.challengeId
        || typeof record.dmMessage !== 'string' || record.dmMessage.length > 200
        || !Number.isSafeInteger(record.sentAt) || record.sentAt < 0
        || !allowedStatuses.includes(record.status)
        || seenInstances.has(record.instanceId)) {
        throw new Error('Un registro del historial remoto de challenges tiene un formato inválido.');
      }
      seenInstances.add(record.instanceId);
      if (record.status === 'sent') {
        if (record.respondedAt !== null || requireResolution) {
          throw new Error('El challenge remoto enviado tiene una respuesta inválida.');
        }
      } else if (!Number.isSafeInteger(record.respondedAt) || record.respondedAt < 0) {
        throw new Error('La respuesta del challenge remoto tiene un formato inválido.');
      }
      if (requireResolution
        && (!Number.isSafeInteger(record.resolvedAt) || record.resolvedAt < 0
          || !Number.isSafeInteger(record.xpAwarded) || record.xpAwarded < 0)) {
        throw new Error('La resolución del challenge remoto tiene un formato inválido.');
      }
    };

    if (challengeState.current !== null) {
      validateChallengeRecord(challengeState.current, ['sent', 'accepted'], false);
    }
    for (const record of challengeState.history) {
      validateChallengeRecord(record, ['rejected', 'completed', 'cancelled'], true);
    }
  }
  return gameData;
}

export async function callGameRpc(name, args) {
  const allowed = new Set([
    'dm_update_hero',
    'dm_grant_item',
    'dm_remove_item',
    'dm_activate_encounter',
    'dm_send_challenge',
    'dm_complete_challenge',
    'dm_cancel_challenge',
    'player_combat_turn',
    'player_respond_challenge',
    'player_use_item',
    'player_claim_reward'
  ]);
  if (!allowed.has(name)) throw new Error('La operación solicitada no está disponible.');

  const client = await getSupabaseClient();
  const { data, error } = await client.rpc(name, args);
  if (error) {
    if (error.code === '40001') {
      const conflict = new Error('La partida cambió en otro dispositivo. Se actualizará el estado; revisa y vuelve a intentar.');
      conflict.code = error.code;
      throw conflict;
    }
    if (error.code === '42501') {
      throw new Error('Tu rol no tiene permiso para realizar esta acción.');
    }
    throw new Error(error.message || 'No se pudo guardar la acción en la partida.');
  }
  if (!data || typeof data !== 'object' || Array.isArray(data)
    || !Number.isSafeInteger(data.revision) || !data.data) {
    throw new Error('El servidor devolvió una respuesta de juego inválida.');
  }
  validateGameData(data.data);
  gameStateChannel?.postMessage({ gameId: 'neo_main', revision: data.revision });
  return data;
}

export async function callNotificationRpc(name, args = {}) {
  const allowed = new Set([
    'dm_list_notifications',
    'dm_mark_notification_read',
    'dm_mark_all_notifications'
  ]);
  if (!allowed.has(name)) throw new Error('La operación de notificaciones no está disponible.');

  const client = await getSupabaseClient();
  const { data, error } = await client.rpc(name, args);
  if (error) {
    if (error.code === '42501') {
      throw new Error('Tu rol no tiene permiso para consultar o actualizar las notificaciones.');
    }
    throw new Error(error.message || 'No se pudo completar la operación de notificaciones.');
  }
  if (!data || typeof data !== 'object' || Array.isArray(data)) {
    throw new Error('El servidor devolvió una respuesta de notificaciones inválida.');
  }

  if (name === 'dm_list_notifications') {
    if (!Array.isArray(data.notifications)
      || !Number.isSafeInteger(data.unreadCount) || data.unreadCount < 0) {
      throw new Error('El servidor devolvió una lista de notificaciones inválida.');
    }
    for (const notification of data.notifications) {
      const validDate = value => typeof value === 'string' && Number.isFinite(Date.parse(value));
      if (!notification || typeof notification !== 'object' || Array.isArray(notification)
        || typeof notification.id !== 'string'
        || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(notification.id)
        || typeof notification.eventType !== 'string'
        || typeof notification.recipientId !== 'string'
        || typeof notification.title !== 'string' || !notification.title
        || typeof notification.message !== 'string'
        || !validDate(notification.createdAt)
        || typeof notification.isRead !== 'boolean'
        || (notification.readAt !== null && !validDate(notification.readAt))
        || typeof notification.relatedEventType !== 'string'
        || typeof notification.relatedEventId !== 'string'
        || !notification.relatedEventData || typeof notification.relatedEventData !== 'object'
        || Array.isArray(notification.relatedEventData)) {
        throw new Error('Una notificación remota tiene un formato inválido.');
      }
    }
  } else if (name === 'dm_mark_notification_read') {
    if (data.isRead !== true || typeof data.id !== 'string'
      || typeof data.readAt !== 'string' || !Number.isFinite(Date.parse(data.readAt))) {
      throw new Error('El servidor no confirmó que la notificación quedó leída.');
    }
  } else if (!Number.isSafeInteger(data.updatedCount) || data.updatedCount < 0) {
    throw new Error('El servidor devolvió un contador de notificaciones inválido.');
  }

  if (name !== 'dm_list_notifications') {
    gameStateChannel?.postMessage({ gameId: 'neo_main', notificationsChanged: true });
  }
  return data;
}

export async function callPushRpc(name, args) {
  const allowed = new Set([
    'register_push_subscription',
    'get_push_subscription_status',
    'remove_push_subscription'
  ]);
  if (!allowed.has(name)) throw new Error('La operación push no está disponible.');
  const client = await getSupabaseClient();
  const { data, error } = await client.rpc(name, args);
  if (error) {
    if (error.code === '42501') {
      throw new Error('La cuenta no tiene permiso para esta suscripción o pertenece a otra cuenta.');
    }
    throw new Error('No se pudo actualizar o consultar la suscripción push. Inténtalo de nuevo.');
  }
  const field = name === 'remove_push_subscription' ? 'removed' : 'registered';
  if (!data || typeof data !== 'object' || Array.isArray(data) || typeof data[field] !== 'boolean'
    || (name !== 'get_push_subscription_status' && data[field] !== true)) {
    throw new Error('El servidor devolvió una respuesta push inválida.');
  }
  return data;
}

export function createRequestId() {
  if (!globalThis.crypto?.randomUUID) {
    throw new Error('Este navegador no permite crear un identificador seguro para guardar la acción.');
  }
  return globalThis.crypto.randomUUID();
}
