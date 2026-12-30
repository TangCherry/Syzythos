import { callPushRpc, getCurrentSession, getSupabaseClient } from './supabase-client.js';

const LOCK_NAME = 'syzythos:push-subscription';

function requireLock() {
  if (!navigator.locks?.request) {
    throw new Error('Este navegador no permite administrar la suscripción de forma segura entre pestañas.');
  }
}

async function getRegistration() {
  if (!('serviceWorker' in navigator)) return null;
  return navigator.serviceWorker.getRegistration(new URL('.', location.href).href);
}

async function getBrowserSubscription() {
  const registration = await getRegistration();
  if (!registration?.pushManager) return null;
  return registration.pushManager.getSubscription();
}

function subscriptionArguments(subscription) {
  const data = subscription.toJSON();
  if (typeof data?.endpoint !== 'string'
    || typeof data.keys?.p256dh !== 'string' || typeof data.keys?.auth !== 'string') {
    throw new Error('El navegador devolvió una suscripción push incompleta.');
  }
  return {
    p_endpoint: data.endpoint,
    p_p256dh: data.keys.p256dh,
    p_auth: data.keys.auth
  };
}

function publicKeyBytes() {
  const key = window.MUSCULES_SUPABASE_CONFIG?.vapidPublicKey;
  if (typeof key !== 'string' || !/^[A-Za-z0-9_-]{87}$/.test(key)) {
    throw new Error('Falta configurar la clave pública VAPID para activar las notificaciones.');
  }
  let bytes;
  try {
    const binary = atob(key.replace(/-/g, '+').replace(/_/g, '/') + '=');
    bytes = Uint8Array.from(binary, character => character.charCodeAt(0));
  } catch {
    throw new Error('La clave pública VAPID no tiene un formato válido.');
  }
  if (bytes.length !== 65 || bytes[0] !== 4) {
    throw new Error('La clave pública VAPID no tiene un formato válido.');
  }
  return bytes;
}

export function pushActivationAvailable() {
  requireLock();
  publicKeyBytes();
}

export async function getPushStatus() {
  const subscription = await getBrowserSubscription();
  if (!subscription) return { subscribed: false, registered: false };
  const result = await callPushRpc('get_push_subscription_status', subscriptionArguments(subscription));
  return { subscribed: true, registered: result.registered };
}

export async function activatePush() {
  requireLock();
  const applicationServerKey = publicKeyBytes();
  return navigator.locks.request(LOCK_NAME, async () => {
    if (!(await getCurrentSession())?.user?.id) {
      throw new Error('La sesión terminó. Inicia sesión e inténtalo de nuevo.');
    }
    const registration = await getRegistration();
    if (!registration?.pushManager) {
      throw new Error('No está disponible el service worker para notificaciones. Recarga e inténtalo de nuevo.');
    }
    const subscription = await registration.pushManager.getSubscription()
      || await registration.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey });
    const existingKey = subscription.options?.applicationServerKey;
    if (existingKey) {
      const actual = new Uint8Array(existingKey);
      if (actual.length !== applicationServerKey.length
        || actual.some((byte, index) => byte !== applicationServerKey[index])) {
        throw new Error('La suscripción usa otra clave VAPID. Cierra sesión para desasociar este dispositivo y vuelve a entrar.');
      }
    }
    await callPushRpc('register_push_subscription', subscriptionArguments(subscription));
  });
}

async function removeCurrentSubscription() {
  const subscription = await getBrowserSubscription();
  if (!subscription) return;
  await callPushRpc('remove_push_subscription', { p_endpoint: subscription.endpoint });
  const removed = await subscription.unsubscribe();
  if (!removed && await getBrowserSubscription()) {
    throw new Error('El navegador no pudo eliminar la suscripción push. Inténtalo de nuevo.');
  }
}

export async function deactivatePush() {
  requireLock();
  await navigator.locks.request(LOCK_NAME, removeCurrentSubscription);
}

export async function signOutWithPushCleanup() {
  const client = await getSupabaseClient();
  const signOut = async () => {
    await removeCurrentSubscription();
    const { error } = await client.auth.signOut();
    if (error) throw new Error(`No se pudo cerrar sesión: ${error.message}`);
  };
  if (navigator.locks?.request) {
    await navigator.locks.request(LOCK_NAME, signOut);
  } else {
    if (await getBrowserSubscription()) {
      throw new Error('No se puede desasociar la suscripción de forma segura en este navegador.');
    }
    const { error } = await client.auth.signOut();
    if (error) throw new Error(`No se pudo cerrar sesión: ${error.message}`);
  }
}
