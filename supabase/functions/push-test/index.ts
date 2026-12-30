import { createClient } from 'npm:@supabase/supabase-js@2.119.2';
import { timingSafeEqual } from 'node:crypto';
// @deno-types="npm:@types/web-push@3.6.4"
import webPush from 'npm:web-push@3.6.7';

type Subscription = {
  endpoint: string;
  p256dh: string;
  auth: string;
  updated_at: string;
};
type SubscriptionsResult =
  | { status: 'forbidden' | 'rate_limited' }
  | { status: 'ok'; role: 'dm' | 'player'; subscriptions: Subscription[] };
type Dependencies = {
  authenticate: (token: string) => Promise<string | null>;
  subscriptions: (actor: string) => Promise<SubscriptionsResult>;
  send: (subscription: Subscription, path: string) => Promise<number>;
  removeExpired: (actor: string, subscription: Subscription) => Promise<boolean>;
};
type Delivery = {
  delivery_id: string;
  recipient_id: string;
  title: string;
  body: string;
  url: string;
  subscription: Subscription | null;
};
type QueueDependencies = {
  claim: () => Promise<Delivery[]>;
  send: (subscription: Subscription, payload: { title: string; body: string; url: string }) => Promise<number>;
  removeExpired: (actor: string, subscription: Subscription) => Promise<boolean>;
  finish: (id: string, state: 'sent' | 'expired' | 'failed' | 'skipped') => Promise<boolean>;
};

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Cache-Control': 'no-store'
};

function response(status: number, body: Record<string, unknown>) {
  return Response.json(body, { status, headers: cors });
}

export function allowedEndpoint(endpoint: string): boolean {
  return typeof endpoint === 'string' && endpoint.length <= 2048
    && /^https:\/\/(?:fcm\.googleapis\.com\/fcm\/send|updates\.push\.services\.mozilla\.com\/wpush\/v2)\/[A-Za-z0-9._~:=-]+$/.test(endpoint);
}

export function createHandler(deps: Dependencies) {
  return async (req: Request): Promise<Response> => {
    if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: cors });
    if (req.method !== 'POST') return response(405, { error: 'method_not_allowed' });
    const bearer = /^Bearer ([^\s]+)$/i.exec(req.headers.get('authorization') || '');
    if (!bearer) return response(401, { error: 'unauthorized' });

    try {
      const actor = await deps.authenticate(bearer[1]);
      if (!actor) return response(401, { error: 'unauthorized' });
      const result = await deps.subscriptions(actor);
      if (result.status === 'forbidden') return response(403, { error: 'forbidden' });
      if (result.status === 'rate_limited') return response(429, { error: 'rate_limited' });
      if (result.status !== 'ok' || !['dm', 'player'].includes(result.role)
        || !Array.isArray(result.subscriptions)) {
        throw new Error('Invalid subscription response');
      }

      const counts = { sent: 0, expired: 0, failed: 0 };
      const path = result.role === 'dm' ? 'dm.html' : 'index.html';
      for (let i = 0; i < result.subscriptions.length; i += 5) {
        await Promise.all(result.subscriptions.slice(i, i + 5).map(async subscription => {
          if (!allowedEndpoint(subscription.endpoint)) {
            counts.failed++;
            console.error('Push: se rechazó un destino no permitido.');
            return;
          }
          try {
            const status = await deps.send(subscription, path);
            if (status >= 200 && status < 300) {
              counts.sent++;
            } else if (status === 404 || status === 410) {
              if (await deps.removeExpired(actor, subscription)) counts.expired++;
              else counts.failed++;
            } else {
              counts.failed++;
              console.error('Push: el proveedor rechazó un envío.');
            }
          } catch {
            counts.failed++;
            console.error('Push: falló un envío o la limpieza de una suscripción.');
          }
        }));
      }
      return response(200, counts);
    } catch {
      console.error('Push: no se pudo completar la solicitud de prueba.');
      return response(500, { error: 'push_test_failed' });
    }
  };
}

export function createQueueHandler(deps: QueueDependencies, secret: string) {
  if (secret.length < 32) throw new Error('Invalid worker configuration');
  const expected = new TextEncoder().encode(secret);
  return async (req: Request): Promise<Response> => {
    if (req.method !== 'POST') return response(405, { error: 'method_not_allowed' });
    const supplied = new TextEncoder().encode(req.headers.get('x-push-worker-secret') || '');
    if (supplied.length !== expected.length || !timingSafeEqual(supplied, expected)) {
      return response(401, { error: 'unauthorized' });
    }

    try {
      const deliveries = await deps.claim();
      if (!Array.isArray(deliveries)) throw new Error('Invalid queue response');
      const counts = { sent: 0, expired: 0, failed: 0, skipped: 0 };
      for (let i = 0; i < deliveries.length; i += 5) {
        await Promise.all(deliveries.slice(i, i + 5).map(async delivery => {
          let state: 'sent' | 'expired' | 'failed' | 'skipped' = 'failed';
          try {
            const subscription = delivery.subscription;
            if (!subscription) {
              state = 'skipped';
            } else if (!allowedEndpoint(subscription.endpoint)) {
              console.error('Push: se rechazó un destino no permitido.');
            } else {
              const status = await deps.send(subscription, {
                title: delivery.title, body: delivery.body, url: delivery.url
              });
              if (status >= 200 && status < 300) state = 'sent';
              else if (status === 404 || status === 410) {
                await deps.removeExpired(delivery.recipient_id, subscription);
                state = 'expired';
              } else {
                console.error('Push: el proveedor rechazó un envío de la cola.');
              }
            }
          } catch {
            console.error('Push: falló un envío o la limpieza de una suscripción.');
          }
          try {
            if (!await deps.finish(delivery.delivery_id, state)) {
              throw new Error('Delivery was not finalized');
            }
            counts[state]++;
          } catch {
            counts.failed++;
            console.error('Push: no se pudo finalizar un intento de la cola.');
          }
        }));
      }
      return response(200, counts);
    } catch {
      console.error('Push: no se pudo procesar la cola.');
      return response(500, { error: 'push_queue_failed' });
    }
  };
}

function environment(name: string): string {
  const value = Deno.env.get(name);
  if (!value) throw new Error('Missing function configuration');
  return value;
}

async function sendWebPush(
  subscription: Subscription, payload: { title: string; body: string; url: string }, ttl = 86400
) {
  const details = webPush.generateRequestDetails({
    endpoint: subscription.endpoint,
    keys: { p256dh: subscription.p256dh, auth: subscription.auth }
  }, JSON.stringify(payload), {
    TTL: ttl,
    vapidDetails: {
      subject: environment('VAPID_SUBJECT'),
      publicKey: environment('VAPID_PUBLIC_KEY'),
      privateKey: environment('VAPID_PRIVATE_KEY')
    }
  });
  const headers = new Headers();
  for (const [name, value] of Object.entries(details.headers)) {
    if (name.toLowerCase() !== 'content-length') headers.set(name, String(value));
  }
  const result = await fetch(subscription.endpoint, {
    method: 'POST',
    headers,
    body: Uint8Array.from(details.body).buffer,
    redirect: 'error',
    signal: AbortSignal.timeout(10000)
  });
  return result.status;
}

function serviceClient() {
  return createClient(environment('SUPABASE_URL'), environment('SUPABASE_SERVICE_ROLE_KEY'), {
    auth: { persistSession: false, autoRefreshToken: false }
  });
}

export function productionDependencies(): Dependencies {
  const client = serviceClient();
  return {
    async authenticate(token) {
      const { data, error } = await client.auth.getUser(token);
      if (error) {
        if ([400, 401, 403].includes(error.status || 0)) return null;
        throw new Error('Authentication service unavailable');
      }
      return data.user?.id || null;
    },
    async subscriptions(actor) {
      const { data, error } = await client.rpc('_push_test_subscriptions', { p_actor: actor });
      if (error || !data) throw new Error('Subscription lookup failed');
      return data as SubscriptionsResult;
    },
    async send(subscription, path) {
      return sendWebPush(subscription, {
        title: 'Syzythos',
        body: 'Esta es una notificación de prueba de tu aventura.',
        url: path
      }, 300);
    },
    async removeExpired(actor, subscription) {
      const { data, error } = await client.rpc('_remove_expired_push_subscription', {
        p_actor: actor,
        p_endpoint: subscription.endpoint,
        p_updated_at: subscription.updated_at
      });
      if (error) throw new Error('Subscription cleanup failed');
      return data === true;
    }
  };
}

export function productionQueueDependencies(): QueueDependencies {
  const client = serviceClient();
  return {
    async claim() {
      const { data, error } = await client.rpc('_claim_push_deliveries');
      if (error || !Array.isArray(data)) throw new Error('Queue claim failed');
      return data as Delivery[];
    },
    send: sendWebPush,
    async removeExpired(actor, subscription) {
      const { data, error } = await client.rpc('_remove_expired_push_subscription', {
        p_actor: actor,
        p_endpoint: subscription.endpoint,
        p_updated_at: subscription.updated_at
      });
      if (error) throw new Error('Subscription cleanup failed');
      return data === true;
    },
    async finish(id, state) {
      const { data, error } = await client.rpc('_finish_push_delivery', { p_id: id, p_state: state });
      if (error) throw new Error('Queue finalization failed');
      return data === true;
    }
  };
}

Deno.serve(req => {
  try {
    if (new URL(req.url).pathname.endsWith('/push-test/queue')) {
      return createQueueHandler(productionQueueDependencies(), environment('PUSH_QUEUE_WORKER_SECRET'))(req);
    }
    return createHandler(productionDependencies())(req);
  } catch {
    console.error('Push: falta configuración para el envío.');
    return response(500, { error: 'push_test_unavailable' });
  }
});
