import {
  createRequestId,
  getCurrentSession,
  getSupabaseClient,
  getUserRole,
  validateGameData
} from './supabase-client-base.js';

const GAME_STATE_ID = 'neo_test';
const RPC_PREFIX = 'test_';
const gameStateChannel = typeof BroadcastChannel === 'function'
  ? new BroadcastChannel('muscules:game_state:neo_test')
  : null;
const allowedOperations = new Set([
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
const allowedNotificationOperations = new Set([
  'dm_list_notifications',
  'dm_mark_notification_read',
  'dm_mark_all_notifications'
]);

export { createRequestId, getCurrentSession, getSupabaseClient, getUserRole };

export function subscribeToGameState(onChange) {
  if (!gameStateChannel || typeof onChange !== 'function') return () => {};
  const listener = event => {
    if (event.data?.gameId === GAME_STATE_ID) void onChange();
  };
  gameStateChannel.addEventListener('message', listener);
  return () => gameStateChannel.removeEventListener('message', listener);
}

function validateTestGameData(data) {
  try {
    return validateGameData(data);
  } catch (error) {
    if (error instanceof Error) {
      error.message = error.message.replaceAll('neo_main', GAME_STATE_ID);
    }
    throw error;
  }
}

export async function readRemoteGameState() {
  const client = await getSupabaseClient();
  const { data, error } = await client
    .from('game_state')
    .select('id, data, updated_at')
    .eq('id', GAME_STATE_ID)
    .single();
  if (error) throw new Error(`No se pudo leer el estado remoto de ${GAME_STATE_ID}: ${error.message}`);
  if (data?.id !== GAME_STATE_ID) {
    throw new Error(`Supabase devolvió una partida distinta de ${GAME_STATE_ID}.`);
  }
  validateTestGameData(data.data);
  return data;
}

export async function callGameRpc(name, args) {
  if (!allowedOperations.has(name)) {
    throw new Error('La operación solicitada no está disponible.');
  }

  const client = await getSupabaseClient();
  const { data, error } = await client.rpc(`${RPC_PREFIX}${name}`, args);
  if (error) {
    if (error.code === '40001') {
      const conflict = new Error(
        'La partida de prueba cambió en otro dispositivo. Se actualizará el estado; revisa y vuelve a intentar.'
      );
      conflict.code = error.code;
      throw conflict;
    }
    if (error.code === '42501') {
      throw new Error('Tu rol de prueba no tiene permiso para realizar esta acción.');
    }
    throw new Error(error.message || 'No se pudo guardar la acción en la partida de prueba.');
  }
  if (!data || typeof data !== 'object' || Array.isArray(data)
    || !Number.isSafeInteger(data.revision) || !data.data) {
    throw new Error('El servidor devolvió una respuesta de juego inválida.');
  }
  validateTestGameData(data.data);
  gameStateChannel?.postMessage({ gameId: GAME_STATE_ID, revision: data.revision });
  return data;
}

export async function callNotificationRpc(name, args = {}) {
  if (!allowedNotificationOperations.has(name)) {
    throw new Error('La operación de notificaciones de prueba no está disponible.');
  }

  const client = await getSupabaseClient();
  const { data, error } = await client.rpc(`${RPC_PREFIX}${name}`, args);
  if (error) {
    if (error.code === '42501') throw new Error('Tu rol de prueba no puede actualizar notificaciones.');
    throw new Error(error.message || 'No se pudo completar la operación de notificaciones de prueba.');
  }
  if (!data || typeof data !== 'object' || Array.isArray(data)) {
    throw new Error('El servidor devolvió una respuesta de notificaciones de prueba inválida.');
  }
  if (name === 'dm_list_notifications'
    && (!Array.isArray(data.notifications) || !Number.isSafeInteger(data.unreadCount))) {
    throw new Error('El servidor devolvió una lista de notificaciones de prueba inválida.');
  }
  if (name === 'dm_mark_all_notifications' && !Number.isSafeInteger(data.updatedCount)) {
    throw new Error('El servidor devolvió un contador de notificaciones de prueba inválido.');
  }
  if (name !== 'dm_list_notifications') {
    gameStateChannel?.postMessage({ gameId: GAME_STATE_ID, notificationsChanged: true });
  }
  return data;
}
