if ('serviceWorker' in navigator) {
  navigator.serviceWorker.register('./service-worker.js', { scope: './' })
    .catch(error => console.error('No se pudo registrar el service worker.', error));
}
