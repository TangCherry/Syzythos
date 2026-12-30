const PUSH_PAGES = new Set([
  'index.html', 'dm.html', 'perfil.html', 'dm-perfil.html', 'inventario.html',
  'dm-inventario.html', 'combate.html', 'dm-encuentro.html', 'challenge.html',
  'dm-challenge.html', 'bestiario.html', 'ruleta.html'
]);

function notificationDestination(value) {
  const page = typeof value === 'string' && PUSH_PAGES.has(value) ? value : 'index.html';
  return new URL(page, self.registration.scope).href;
}

self.addEventListener('push', event => {
  let payload = {};
  if (event.data) {
    try {
      payload = event.data.json() || {};
    } catch {
      console.warn('Push: el contenido recibido no es válido.');
    }
  }
  const title = typeof payload.title === 'string' && payload.title.trim()
    ? payload.title.slice(0, 100) : 'Syzythos';
  const body = typeof payload.body === 'string' && payload.body.trim()
    ? payload.body.slice(0, 300) : 'Tienes noticias de tu aventura.';
  event.waitUntil(self.registration.showNotification(title, {
    body,
    icon: new URL('assets/pwa/icon-192.png', self.registration.scope).href,
    badge: new URL('assets/pwa/notification-badge-96.png', self.registration.scope).href,
    data: { url: notificationDestination(payload.url) }
  }));
});

self.addEventListener('notificationclick', event => {
  event.notification.close();
  event.waitUntil((async () => {
    const raw = event.notification.data?.url;
    const scope = self.registration.scope;
    const page = typeof raw === 'string' && raw.startsWith(scope) ? raw.slice(scope.length) : '';
    const destination = notificationDestination(page);
    const windows = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    const exact = windows.find(client => client.url === destination);
    if (exact) {
      await exact.focus();
      return;
    }
    const existing = windows.find(client => client.url.startsWith(scope));
    if (existing) {
      try {
        const navigated = await existing.navigate(destination);
        if (navigated) {
          await navigated.focus();
          return;
        }
      } catch {
        console.warn('Push: no se pudo reutilizar la ventana abierta.');
      }
    }
    await self.clients.openWindow(destination);
  })());
});
