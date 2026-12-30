const { test, expect } = require('@playwright/test');
const fs = require('node:fs');
const vm = require('node:vm');

function worker(windows = []) {
  const handlers = {};
  const notifications = [];
  const opened = [];
  const scope = 'https://example.test/Syzythos/';
  const self = {
    registration: {
      scope,
      showNotification: async (title, options) => notifications.push({ title, options })
    },
    clients: {
      matchAll: async () => windows,
      openWindow: async url => opened.push(url)
    },
    addEventListener: (name, handler) => { handlers[name] = handler; }
  };
  vm.runInNewContext(fs.readFileSync('service-worker.js', 'utf8'), { self, URL, console });
  return {
    notifications,
    opened,
    async push(payload) {
      let pending;
      handlers.push({ data: payload && { json: () => payload }, waitUntil: promise => { pending = promise; } });
      await pending;
    },
    async click(url) {
      let pending;
      let closed = false;
      handlers.notificationclick({
        notification: { data: { url }, close: () => { closed = true; } },
        waitUntil: promise => { pending = promise; }
      });
      await pending;
      return closed;
    }
  };
}

test('muestra la notificación con assets del scope y abre el destino sin ventanas', async () => {
  const sw = worker();
  await sw.push({ title: 'Prueba', body: 'Hola', url: 'dm.html' });
  const notification = sw.notifications[0];
  expect(notification.title).toBe('Prueba');
  expect(notification.options.body).toBe('Hola');
  expect(notification.options.icon).toBe('https://example.test/Syzythos/assets/pwa/icon-192.png');
  expect(notification.options.badge).toBe('https://example.test/Syzythos/assets/pwa/notification-badge-96.png');
  expect(await sw.click(notification.options.data.url)).toBe(true);
  expect(sw.opened).toEqual(['https://example.test/Syzythos/dm.html']);
});

test('rechaza destinos externos o fuera de las pantallas permitidas', async () => {
  for (const url of ['https://evil.test/', '../other', '//evil.test/', 'dm.html?next=https://evil.test/', 'login.html']) {
    const sw = worker();
    await sw.push({ url });
    expect(sw.notifications[0].options.data.url).toBe('https://example.test/Syzythos/index.html');
    await sw.click(url);
    expect(sw.opened).toEqual(['https://example.test/Syzythos/index.html']);
  }
});

test('enfoca la pantalla abierta o navega una ventana existente del juego', async () => {
  const actions = [];
  const existing = {
    url: 'https://example.test/Syzythos/perfil.html',
    focus: async () => actions.push('focus'),
    navigate: async url => { actions.push(url); return existing; }
  };
  const sw = worker([existing]);
  await sw.click('https://example.test/Syzythos/perfil.html');
  expect(actions).toEqual(['focus']);
  await sw.click('https://example.test/Syzythos/dm.html');
  expect(actions).toEqual(['focus', 'https://example.test/Syzythos/dm.html', 'focus']);
  expect(sw.opened).toEqual([]);
});
