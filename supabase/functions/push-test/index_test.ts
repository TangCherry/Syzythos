import { strict as assert } from 'node:assert';
import { createECDH, randomBytes } from 'node:crypto';
import webPush from 'npm:web-push@3.6.7';

const serveDescriptor = Object.getOwnPropertyDescriptor(Deno, 'serve')!;
Object.defineProperty(Deno, 'serve', { configurable: true, value: () => undefined });
const { allowedEndpoint, createHandler, createQueueHandler, productionDependencies } = await import('./index.ts');
Object.defineProperty(Deno, 'serve', serveDescriptor);

const actor = '00000000-0000-4000-8000-000000000001';
const validEndpoint = 'https://fcm.googleapis.com/fcm/send/test-token';
const subscription = {
  endpoint: validEndpoint,
  p256dh: 'unused',
  auth: 'unused',
  updated_at: '2026-01-01T00:00:00.123456+00:00'
};

Deno.test('solo admite destinos push explícitos y sin redirecciones encubiertas', () => {
  assert.equal(allowedEndpoint(validEndpoint), true);
  assert.equal(allowedEndpoint('https://updates.push.services.mozilla.com/wpush/v2/example-token'), true);
  for (const endpoint of [
    'https://fcm.googleapis.com.evil.example/fcm/send/token',
    'https://fcm.googleapis.com@127.0.0.1/fcm/send/token',
    'https://127.0.0.1/fcm/send/token',
    'http://fcm.googleapis.com/fcm/send/token',
    'https://fcm.googleapis.com:443/fcm/send/token',
    'https://fcm.googleapis.com/fcm/send/token?redirect=internal',
    'https://fcm.googleapis.com/fcm/send/token/../../secret',
    'https://fcm.googleapis.com/fcm/send/token%2fother'
  ]) assert.equal(allowedEndpoint(endpoint), false);
});

Deno.test('la prueba utiliza solo la identidad autenticada y maneja resultados por dispositivo', async () => {
  const removed: string[] = [];
  const sent: string[] = [];
  const handler = createHandler({
    authenticate: async token => token === 'user-token' ? actor : null,
    subscriptions: async user => {
      assert.equal(user, actor);
      return {
        status: 'ok', role: 'dm', subscriptions: [
          subscription,
          { ...subscription, endpoint: 'https://fcm.googleapis.com/fcm/send/expired' },
          { ...subscription, endpoint: 'https://fcm.googleapis.com/fcm/send/gone' },
          { ...subscription, endpoint: 'https://fcm.googleapis.com/fcm/send/error' },
          { ...subscription, endpoint: 'https://127.0.0.1/private' }
        ]
      };
    },
    send: async (item, path) => {
      assert.equal(path, 'dm.html');
      sent.push(item.endpoint);
      if (item.endpoint.endsWith('/expired')) return 404;
      if (item.endpoint.endsWith('/gone')) return 410;
      if (item.endpoint.endsWith('/error')) return 503;
      return 201;
    },
    removeExpired: async (user, item) => {
      assert.equal(user, actor);
      assert.equal(item.updated_at, subscription.updated_at);
      removed.push(item.endpoint);
      return true;
    }
  });
  const request = new Request('https://example.invalid/push-test', {
    method: 'POST',
    headers: { Authorization: 'Bearer user-token' },
    body: JSON.stringify({ recipient: 'different-user', url: 'https://evil.example' })
  });
  const result = await handler(request);
  assert.equal(result.status, 200);
  assert.deepEqual(await result.json(), { sent: 1, expired: 2, failed: 2 });
  assert.equal(sent.length, 4);
  assert.equal(removed.length, 2);
  assert.equal((await handler(new Request(request.url, { method: 'POST' }))).status, 401);
});

Deno.test('rechaza usuarios no autorizados y limita las pruebas', async () => {
  for (const [status, code] of [['forbidden', 403], ['rate_limited', 429]] as const) {
    const handler = createHandler({
      authenticate: async () => actor,
      subscriptions: async () => ({ status }),
      send: () => { throw new Error('No debe enviar'); },
      removeExpired: () => { throw new Error('No debe eliminar'); }
    });
    const result = await handler(new Request('https://example.invalid/', {
      method: 'POST', headers: { Authorization: 'Bearer test-token' }
    }));
    assert.equal(result.status, code);
  }
});

Deno.test('la cola exige su secreto y procesa cada dispositivo sin volver a reclamarlo', async () => {
  const secret = 'synthetic-worker-secret-with-40-characters';
  const finished: string[] = [];
  let claims = 0;
  const item = (id: string, endpoint: string | null) => ({
    delivery_id: id,
    recipient_id: actor,
    title: '¡Victoria!',
    body: 'Prueba',
    url: 'dm-encuentro.html',
    subscription: endpoint ? { ...subscription, endpoint } : null
  });
  const handler = createQueueHandler({
    claim: async () => {
      claims++;
      return [
        item('one', validEndpoint),
        item('two', 'https://fcm.googleapis.com/fcm/send/expired'),
        item('three', 'https://127.0.0.1/private'),
        item('four', null)
      ];
    },
    send: async (target, payload) => {
      assert.equal(payload.title, '¡Victoria!');
      return target.endpoint.endsWith('/expired') ? 410 : 201;
    },
    removeExpired: async (user, target) => {
      assert.equal(user, actor);
      assert.equal(target.updated_at, subscription.updated_at);
      return true;
    },
    finish: async (id, state) => {
      finished.push(`${id}:${state}`);
      return true;
    }
  }, secret);
  const request = (value: string) => new Request('https://example.invalid/push-test/queue', {
    method: 'POST', headers: { 'x-push-worker-secret': value }
  });
  assert.equal((await handler(request('wrong-secret'))).status, 401);
  assert.equal((await handler(request('x'.repeat(secret.length)))).status, 401);
  assert.equal(claims, 0);
  const result = await handler(request(secret));
  assert.equal(result.status, 200);
  assert.deepEqual(await result.json(), { sent: 1, expired: 1, failed: 1, skipped: 1 });
  assert.deepEqual(finished.sort(), ['four:skipped', 'one:sent', 'three:failed', 'two:expired']);
  assert.equal(claims, 1);
});

Deno.test('un fallo de red queda registrado y no se reenvía desde el procesador', async () => {
  const secret = 'synthetic-worker-secret-with-40-characters';
  const states: string[] = [];
  let attempts = 0;
  const handler = createQueueHandler({
    claim: async () => [{
      delivery_id: 'one', recipient_id: actor, title: 'Prueba', body: 'Prueba',
      url: 'combate.html', subscription
    }],
    send: () => { attempts++; throw new Error('synthetic network failure'); },
    removeExpired: () => { throw new Error('unexpected cleanup'); },
    finish: async (_id, state) => { states.push(state); return true; }
  }, secret);
  const result = await handler(new Request('https://example.invalid/push-test/queue', {
    method: 'POST', headers: { 'x-push-worker-secret': secret }
  }));
  assert.deepEqual(await result.json(), { sent: 0, expired: 0, failed: 1, skipped: 0 });
  assert.deepEqual(states, ['failed']);
  assert.equal(attempts, 1);
});

Deno.test('el adaptador real cifra localmente y no sigue redirecciones ni expone secretos', async () => {
  const previousFetch = globalThis.fetch;
  const names = ['SUPABASE_URL', 'SUPABASE_SERVICE_ROLE_KEY', 'VAPID_PUBLIC_KEY', 'VAPID_PRIVATE_KEY', 'VAPID_SUBJECT'];
  const vapid = webPush.generateVAPIDKeys();
  const browserKey = createECDH('prime256v1');
  browserKey.generateKeys();
  const testSubscription = {
    ...subscription,
    p256dh: browserKey.getPublicKey().toString('base64url'),
    auth: randomBytes(16).toString('base64url')
  };
  const testSubscriptions = [
    testSubscription,
    { ...testSubscription, endpoint: 'https://fcm.googleapis.com/fcm/send/expired' },
    { ...testSubscription, endpoint: 'https://fcm.googleapis.com/fcm/send/gone' }
  ];
  let pushCalls = 0;
  const removed: string[] = [];
  try {
    Deno.env.set('SUPABASE_URL', 'https://example.invalid');
    Deno.env.set('SUPABASE_SERVICE_ROLE_KEY', 'synthetic-service-key');
    Deno.env.set('VAPID_PUBLIC_KEY', vapid.publicKey);
    Deno.env.set('VAPID_PRIVATE_KEY', vapid.privateKey);
    Deno.env.set('VAPID_SUBJECT', 'mailto:test@example.invalid');
    globalThis.fetch = async (input, init) => {
      const request = new Request(input, init);
      const url = new URL(request.url);
      if (url.hostname === 'example.invalid' && url.pathname === '/auth/v1/user') {
        assert.equal(request.headers.get('authorization'), 'Bearer synthetic-user-token');
        return Response.json({ id: actor });
      }
      if (url.hostname === 'example.invalid' && url.pathname.endsWith('/rpc/_push_test_subscriptions')) {
        assert.deepEqual(await request.json(), { p_actor: actor });
        return Response.json({ status: 'ok', role: 'player', subscriptions: testSubscriptions });
      }
      if (url.hostname === 'example.invalid' && url.pathname.endsWith('/rpc/_remove_expired_push_subscription')) {
        const args = await request.json();
        assert.equal(args.p_actor, actor);
        assert.equal(args.p_updated_at, subscription.updated_at);
        removed.push(args.p_endpoint);
        return Response.json(true);
      }
      if (testSubscriptions.some(item => item.endpoint === request.url)) {
        pushCalls++;
        assert.equal(init?.redirect, 'error');
        assert.equal(request.headers.get('content-encoding'), 'aes128gcm');
        assert.equal(request.headers.get('authorization')?.startsWith('vapid '), true);
        assert.equal((await request.arrayBuffer()).byteLength > 0, true);
        const status = request.url.endsWith('/expired') ? 404 : request.url.endsWith('/gone') ? 410 : 201;
        return new Response(null, { status });
      }
      throw new Error('Unexpected request');
    };
    const handler = createHandler(productionDependencies());
    const result = await handler(new Request('https://example.invalid/push-test', {
      method: 'POST', headers: { Authorization: 'Bearer synthetic-user-token' }
    }));
    const body = await result.text();
    assert.equal(result.status, 200);
    assert.deepEqual(JSON.parse(body), { sent: 1, expired: 2, failed: 0 });
    assert.equal(body.includes(vapid.privateKey), false);
    assert.equal(body.includes(validEndpoint), false);
    assert.equal(pushCalls, 3);
    assert.equal(removed.length, 2);
  } finally {
    globalThis.fetch = previousFetch;
    names.forEach(name => Deno.env.delete(name));
  }
});
