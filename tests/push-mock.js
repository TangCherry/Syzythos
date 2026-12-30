(() => {
  const state = new URLSearchParams(location.search).get('__mock_push');
  const allowed = ['default', 'default-denied', 'granted', 'denied', 'active', 'unsupported', 'error'];
  if (!allowed.includes(state)) throw new Error(`Estado push simulado desconocido: ${state}`);

  const browserKey = 'muscules_playwright_browser_push';
  const endpoint = 'https://example.invalid/mock-push';
  const keys = { p256dh: `B${'A'.repeat(86)}`, auth: 'A'.repeat(22) };
  let permission = state === 'denied'
    ? 'denied'
    : state === 'default' || state === 'default-denied' ? 'default' : 'granted';
  window.MUSCULES_MOCK_PUSH_REQUESTS = 0;
  window.MUSCULES_MOCK_PUSH_STATE = state;
  window.MUSCULES_SUPABASE_CONFIG = Object.freeze({
    ...window.MUSCULES_SUPABASE_CONFIG,
    vapidPublicKey: `B${'A'.repeat(86)}`
  });
  if (state === 'active') localStorage.setItem(browserKey, 'active');

  class MockNotification {
    static get permission() { return permission; }
    static async requestPermission() {
      window.MUSCULES_MOCK_PUSH_REQUESTS += 1;
      permission = state === 'default-denied' ? 'denied' : 'granted';
      return permission;
    }
  }

  function makeSubscription() {
    return {
      endpoint,
      toJSON: () => ({ endpoint, keys }),
      async unsubscribe() {
        if (new URLSearchParams(location.search).has('__mock_unsubscribe_fail_once')
          && !sessionStorage.getItem('muscules_mock_unsubscribe_failed')) {
          sessionStorage.setItem('muscules_mock_unsubscribe_failed', '1');
          throw new Error('Error simulado al eliminar la suscripción del navegador.');
        }
        localStorage.removeItem(browserKey);
        return true;
      }
    };
  }

  Object.defineProperty(window, 'Notification', { configurable: true, value: MockNotification });
  Object.defineProperty(window, 'PushManager', {
    configurable: true,
    value: state === 'unsupported' ? undefined : function MockPushManager() {}
  });
  if ('serviceWorker' in navigator) {
    Object.defineProperty(navigator.serviceWorker, 'getRegistration', {
      configurable: true,
      value: async () => ({
        pushManager: {
          async getSubscription() {
            if (state === 'error') throw new Error('Error simulado al consultar la suscripción.');
            return localStorage.getItem(browserKey) ? makeSubscription() : null;
          },
          async subscribe(options) {
            if (!options.userVisibleOnly || !(options.applicationServerKey instanceof Uint8Array)) {
              throw new Error('Opciones de suscripción simulada inválidas.');
            }
            localStorage.setItem(browserKey, 'active');
            return makeSubscription();
          }
        }
      })
    });
  }

  document.addEventListener('DOMContentLoaded', () => {
    const settings = document.querySelector('.push-settings');
    if (!settings) return;
    const label = document.createElement('p');
    label.className = 'push-preview-label';
    label.textContent = `Vista simulada: ${state}. No modifica permisos ni suscripciones reales.`;
    settings.append(label);
  });
})();
