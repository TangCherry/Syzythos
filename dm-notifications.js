import { callNotificationRpc, subscribeToGameState } from './supabase-client.js';

(() => {
  const button = document.getElementById('dm-notification-open');
  const count = document.getElementById('dm-notification-count');
  const dialog = document.getElementById('dm-notifications-dialog');
  const closeButton = document.getElementById('dm-notifications-close');
  const markAllButton = document.getElementById('dm-notifications-read-all');
  const list = document.getElementById('dm-notifications-list');
  const status = document.getElementById('dm-notifications-status');
  const catalog = new Map((window.MUSCULES_CHALLENGES || []).map(challenge => [challenge.id, challenge]));
  const params = new URLSearchParams(location.search);
  const mockPreview = window.MUSCULES_MOCK === true && !params.has('__mock_backend');
  let notifications = [];
  let unreadCount = 0;
  let loading = false;
  let busy = false;

  if (mockPreview && params.has('__mock_notifications')) {
    const adapter = window.MUSCULES_SUPABASE_TEST_ADAPTER;
    if (adapter && adapter.getNotifications().length === 0) {
      const now = Date.now();
      adapter.setNotifications([
        {
          id: 'a1000000-0000-4000-8000-000000000001',
          eventType: 'challenge.accepted',
          recipientId: 'mock-dm',
          title: 'Neo aceptó un challenge',
          message: 'Neo aceptó el challenge.',
          createdAt: new Date(now - 8 * 60 * 1000).toISOString(),
          isRead: false,
          readAt: null,
          relatedEventType: 'challenge',
          relatedEventId: 'b1000000-0000-4000-8000-000000000001',
          relatedEventData: { challengeId: 'cancion' }
        },
        {
          id: 'a1000000-0000-4000-8000-000000000002',
          eventType: 'challenge.rejected',
          recipientId: 'mock-dm',
          title: 'Neo rechazó un challenge',
          message: 'Neo rechazó el challenge.',
          createdAt: new Date(now - 45 * 60 * 1000).toISOString(),
          isRead: false,
          readAt: null,
          relatedEventType: 'challenge',
          relatedEventId: 'b1000000-0000-4000-8000-000000000002',
          relatedEventData: { challengeId: 'baile' }
        },
        {
          id: 'a1000000-0000-4000-8000-000000000003',
          eventType: 'challenge.accepted',
          recipientId: 'mock-dm',
          title: 'Neo aceptó un challenge',
          message: 'Neo aceptó el challenge.',
          createdAt: new Date(now - 2 * 60 * 60 * 1000).toISOString(),
          isRead: true,
          readAt: new Date(now - 90 * 60 * 1000).toISOString(),
          relatedEventType: 'challenge',
          relatedEventId: 'b1000000-0000-4000-8000-000000000003',
          relatedEventData: { challengeId: 'abrazo' }
        }
      ]);
    }
  }

  function waitForAuthReady() {
    if (document.body.dataset.authBlocked === 'true') return Promise.resolve(false);
    if (document.body.dataset.authReady === 'true') return Promise.resolve(true);
    return new Promise(resolve => {
      const observer = new MutationObserver(() => {
        if (document.body.dataset.authBlocked === 'true') {
          observer.disconnect();
          resolve(false);
        } else if (document.body.dataset.authReady === 'true') {
          observer.disconnect();
          resolve(true);
        }
      });
      observer.observe(document.body, {
        attributes: true,
        attributeFilter: ['data-auth-ready', 'data-auth-blocked']
      });
    });
  }

  function render() {
    count.textContent = unreadCount > 99 ? '99+' : String(unreadCount);
    count.hidden = unreadCount === 0;
    button.setAttribute(
      'aria-label',
      unreadCount > 0
        ? `Notificaciones, ${unreadCount} sin leer`
        : 'Notificaciones, ninguna sin leer'
    );
    markAllButton.disabled = busy || unreadCount === 0;
    list.replaceChildren();

    if (notifications.length === 0) {
      const empty = document.createElement('li');
      empty.className = 'dm-notifications-empty';
      empty.textContent = 'No tienes notificaciones.';
      list.append(empty);
      return;
    }

    for (const notification of notifications) {
      const item = document.createElement('li');
      item.className = `dm-notification-item ${notification.isRead ? 'is-read' : 'is-unread'}`;
      const openButton = document.createElement('button');
      openButton.className = 'dm-notification-open';
      openButton.type = 'button';
      openButton.disabled = notification.relatedEventType !== 'challenge';
      openButton.addEventListener('click', () => void openNotification(notification));

      const title = document.createElement('span');
      title.className = 'dm-notification-title';
      title.textContent = notification.title;
      const challenge = document.createElement('span');
      challenge.className = 'dm-notification-challenge';
      const challengeId = notification.relatedEventData.challengeId;
      challenge.textContent = notification.relatedEventType === 'challenge'
        ? `Challenge: ${catalog.get(challengeId)?.name || 'Challenge'}`
        : notification.relatedEventType;
      const message = document.createElement('span');
      message.className = 'dm-notification-message';
      message.textContent = notification.message;
      const date = document.createElement('time');
      date.className = 'dm-notification-date';
      date.dateTime = notification.createdAt;
      date.textContent = new Date(notification.createdAt).toLocaleString('es-MX', {
        dateStyle: 'short',
        timeStyle: 'short'
      });
      openButton.append(title, challenge, message, date);
      item.append(openButton);

      if (!notification.isRead) {
        const readButton = document.createElement('button');
        readButton.className = 'dm-notification-read';
        readButton.type = 'button';
        readButton.textContent = 'Marcar leída';
        readButton.setAttribute('aria-label', `Marcar como leída: ${notification.title}`);
        readButton.disabled = busy;
        readButton.addEventListener('click', () => void markRead(notification));
        item.append(readButton);
      }
      list.append(item);
    }
  }

  async function refresh() {
    if (loading || document.visibilityState === 'hidden') return;
    loading = true;
    try {
      const result = await callNotificationRpc('dm_list_notifications', { p_limit: 50 });
      notifications = result.notifications;
      unreadCount = result.unreadCount;
      status.textContent = '';
      render();
    } catch (error) {
      status.textContent = error.message || 'No se pudieron cargar las notificaciones.';
    } finally {
      loading = false;
    }
  }

  async function markRead(notification) {
    if (busy) return false;
    if (notification.isRead) return true;
    busy = true;
    status.textContent = '';
    render();
    try {
      const result = await callNotificationRpc('dm_mark_notification_read', {
        p_notification_id: notification.id
      });
      notifications = notifications.map(entry => entry.id === notification.id
        ? { ...entry, isRead: true, readAt: result.readAt }
        : entry);
      if (!notification.isRead) unreadCount = Math.max(0, unreadCount - 1);
      render();
      return true;
    } catch (error) {
      status.textContent = error.message || 'No se pudo marcar la notificación como leída.';
      return false;
    } finally {
      busy = false;
      render();
    }
  }

  async function markAllRead() {
    if (busy || unreadCount === 0) return;
    busy = true;
    status.textContent = '';
    render();
    try {
      await callNotificationRpc('dm_mark_all_notifications');
      const readAt = new Date().toISOString();
      notifications = notifications.map(notification => ({
        ...notification,
        isRead: true,
        readAt: notification.readAt || readAt
      }));
      unreadCount = 0;
      render();
    } catch (error) {
      status.textContent = error.message || 'No se pudieron marcar todas como leídas.';
    } finally {
      busy = false;
      render();
    }
  }

  async function openNotification(notification) {
    if (notification.relatedEventType !== 'challenge') return;
    if (await markRead(notification)) location.assign('dm-challenge.html');
  }

  button.addEventListener('click', () => {
    if (!dialog.open) dialog.showModal();
    void refresh();
  });
  closeButton.addEventListener('click', () => dialog.close());
  markAllButton.addEventListener('click', () => void markAllRead());
  dialog.addEventListener('click', event => {
    if (event.target === dialog) dialog.close();
  });
  window.addEventListener('focus', () => void refresh());
  document.addEventListener('visibilitychange', () => void refresh());

  void waitForAuthReady().then(ready => {
    if (!ready) return;
    subscribeToGameState(() => refresh());
    window.setInterval(() => void refresh(), 10000);
    void refresh();
  });
})();
