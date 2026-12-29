(() => {
  'use strict';

  const popup = document.getElementById('roulette-popup');
  const closeButton = document.getElementById('roulette-popup-close');

  if (!popup.open) popup.showModal();

  closeButton.addEventListener('click', () => popup.close());
  popup.addEventListener('click', event => {
    if (event.target === popup) popup.close();
  });
  popup.addEventListener('close', () => {
    window.location.replace('perfil.html');
  });
})();
