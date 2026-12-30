import { activatePush, deactivatePush, getPushStatus, pushActivationAvailable } from './push-subscriptions.js';

(() => {
  const toggle = document.getElementById('push-toggle');
  const status = document.getElementById('push-status');
  const retryRemove = document.getElementById('push-retry-remove');
  const neoDialog = document.getElementById('neo-notifications-dialog');
  const dialog = neoDialog || document.getElementById('dm-notifications-dialog');
  const openButton = document.getElementById(neoDialog ? 'neo-notification-open' : 'dm-notification-open');
  let authorized = false;
  let requesting = false;
  let refreshId = 0;

  function supported() {
    return typeof window.Notification === 'function'
      && typeof Notification.requestPermission === 'function'
      && 'serviceWorker' in navigator
      && typeof window.PushManager === 'function';
  }

  async function refresh() {
    if (!authorized || requesting) return;
    const currentRefresh = ++refreshId;
    toggle.disabled = true;
    retryRemove.disabled = true;
    retryRemove.hidden = true;

    if (!supported()) {
      toggle.checked = false;
      status.textContent = 'Este navegador no es compatible con las notificaciones push.';
      return;
    }

    const permission = Notification.permission;
    if (permission === 'denied') {
      toggle.checked = false;
      status.textContent = 'El permiso está bloqueado. Habilita las notificaciones para este sitio en la configuración del navegador.';
      return;
    }
    if (permission !== 'default' && permission !== 'granted') {
      toggle.checked = false;
      status.textContent = 'No se pudo determinar el permiso de notificaciones.';
      return;
    }

    try {
      const state = permission === 'granted'
        ? await getPushStatus()
        : { subscribed: false, registered: false };
      if (currentRefresh !== refreshId) return;
      toggle.checked = state.registered;
      retryRemove.hidden = !state.subscribed || state.registered;
      retryRemove.disabled = false;
      if (!state.registered) pushActivationAvailable();
      toggle.disabled = false;
      status.textContent = state.registered
        ? 'Suscripción registrada. El envío de notificaciones aún no está disponible.'
        : state.subscribed
          ? 'La suscripción de este navegador aún no está registrada. Activa el interruptor para reintentar.'
          : permission === 'granted'
            ? 'Permiso concedido. Activa el interruptor para registrar este dispositivo.'
            : 'Activa el interruptor para solicitar permiso al navegador.';
    } catch (error) {
      if (currentRefresh !== refreshId) return;
      toggle.checked = false;
      status.textContent = error.message || 'No se pudo comprobar la suscripción push. Inténtalo de nuevo.';
      console.error('No se pudo comprobar la suscripción push.', error);
    }
  }

  toggle.addEventListener('change', () => {
    const activate = toggle.checked;
    toggle.checked = !activate;
    updateSubscription(activate);
  });

  retryRemove.addEventListener('click', () => updateSubscription(false));

  function updateSubscription(activate) {
    if (!authorized || !supported() || requesting) return;

    requesting = true;
    ++refreshId;
    toggle.disabled = true;
    retryRemove.disabled = true;
    status.textContent = activate ? 'Activando notificaciones...' : 'Desactivando notificaciones...';

    const update = async () => {
      let failure;
      try {
        if (activate) {
          pushActivationAvailable();
          const permission = Notification.permission === 'default'
            ? await Notification.requestPermission()
            : Notification.permission;
          if (permission === 'granted') await activatePush();
        } else {
          await deactivatePush();
        }
      } catch (error) {
        failure = error;
        console.error('No se pudo actualizar la suscripción push.', error);
      } finally {
        requesting = false;
        await refresh();
        if (failure && Notification.permission !== 'denied') {
          status.textContent = failure.message || 'No se pudo actualizar la suscripción push. Inténtalo de nuevo.';
        }
      }
    };
    void update();
  }

  openButton.addEventListener('click', () => {
    if (neoDialog && !dialog.open) dialog.showModal();
    void refresh();
  });
  if (neoDialog) {
    document.getElementById('neo-notifications-close').addEventListener('click', () => dialog.close());
    dialog.addEventListener('click', event => {
      if (event.target === dialog) dialog.close();
    });
  }
  window.addEventListener('focus', () => {
    if (dialog.open) void refresh();
  });

  function checkAuth() {
    if (document.body.dataset.authBlocked === 'true') return true;
    if (document.body.dataset.authReady !== 'true') return false;
    authorized = true;
    void refresh();
    return true;
  }

  if (!checkAuth()) {
    const observer = new MutationObserver(() => {
      if (checkAuth()) observer.disconnect();
    });
    observer.observe(document.body, {
      attributes: true,
      attributeFilter: ['data-auth-ready', 'data-auth-blocked']
    });
  }
})();
