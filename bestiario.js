import { getBestiary } from './bestiary.js';
import { readRemoteGameState, subscribeToGameState } from './supabase-client.js';

(() => {
  const status = document.getElementById('bestiary-status');
  const retry = document.getElementById('bestiary-retry');
  const empty = document.getElementById('bestiary-empty');
  const grid = document.getElementById('bestiary-grid');
  const count = document.getElementById('bestiary-count');
  const scroll = document.querySelector('.bestiary-scroll');
  const dialog = document.getElementById('bestiary-dialog');
  const dialogClose = document.getElementById('bestiary-dialog-close');
  const dialogStatus = document.getElementById('bestiary-dialog-status');
  const dialogFields = Object.fromEntries(
    ['image', 'name', 'hp', 'atk', 'ability', 'reward', 'wins', 'losses']
      .map(field => [field, document.getElementById(`bestiary-dialog-${field}`)])
  );
  let loading = false;
  let refreshPending = false;
  let renderedRevision = -1;
  let entries = new Map();
  let selectedEnemyId = null;
  let savedScrollTop = 0;
  let pendingScrollTop = null;
  let closing = false;
  let closeTimer;
  const cageTimers = new WeakMap();

  function formatReward(entry) {
    if (entry.reward?.type === 'extra_life') {
      const amount = entry.reward.amount;
      return amount == null ? 'Vida extra' : `${amount} ${amount === 1 ? 'vida extra' : 'vidas extra'}`;
    }
    if (entry.reward && entry.reward.type !== 'xp') return entry.reward.description || 'No definida';
    return entry.xp == null ? 'No definida' : `${entry.xp} XP`;
  }

  function renderDialog(entry) {
    dialogFields.image.src = entry.image;
    dialogFields.name.textContent = entry.name;
    dialogFields.hp.textContent = entry.hp ?? 'No definido';
    dialogFields.atk.textContent = entry.atk ?? 'No definido';
    dialogFields.ability.textContent = entry.ability || 'Sin habilidad descrita.';
    dialogFields.reward.textContent = formatReward(entry);
    dialogFields.wins.textContent = entry.wins;
    dialogFields.losses.textContent = entry.losses;
  }

  function openDialog(enemyId) {
    const entry = entries.get(enemyId);
    if (!entry?.unlocked || dialog.open || closing) return;
    selectedEnemyId = enemyId;
    savedScrollTop = scroll.scrollTop;
    renderDialog(entry);
    dialogStatus.hidden = true;
    document.body.classList.add('is-bestiary-modal-open');
    dialog.showModal();
  }

  function closeDialog() {
    if (!dialog.open || closing) return;
    closing = true;
    if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) {
      dialog.close();
      return;
    }
    dialog.classList.add('is-closing');
    closeTimer = window.setTimeout(() => dialog.close(), 180);
  }

  function makeCard(entry) {
    const card = document.createElement('article');
    card.className = 'bestiary-card';
    if (!entry.unlocked) {
      card.setAttribute('aria-label', 'Bestia bloqueada');
      const locked = document.createElement('div');
      locked.className = 'bestiary-locked';
      locked.setAttribute('aria-hidden', 'true');
      const cage = document.createElement('img');
      cage.className = 'bestiary-cage';
      cage.src = 'assets/bestiario/jaula.png';
      cage.alt = '';
      locked.append(cage);
      card.append(locked);
      return card;
    }

    const image = document.createElement('img');
    image.className = 'bestiary-sprite';
    image.src = entry.image;
    image.alt = '';
    const name = document.createElement('p');
    name.className = 'bestiary-name';
    name.textContent = entry.name;
    const button = document.createElement('button');
    button.className = 'bestiary-details';
    button.type = 'button';
    button.dataset.enemyId = entry.id;
    button.setAttribute('aria-label', `Ver ficha de ${entry.name}`);
    button.addEventListener('click', () => openDialog(entry.id));
    const icon = document.createElement('img');
    icon.src = 'assets/bestiario/lupa.png';
    icon.alt = '';
    button.append(icon, 'Ver ficha');
    card.append(image, name, button);
    return card;
  }

  function render(data) {
    const summary = getBestiary(data);
    entries = new Map(summary.entries.map(entry => [entry.id, entry]));
    if (data.revision !== renderedRevision || grid.hidden) {
      const scrollTop = scroll.scrollTop;
      grid.replaceChildren(...summary.entries.map(makeCard));
      scroll.scrollTop = scrollTop;
      count.textContent = `Bestias descubiertas: ${summary.discovered}/${summary.total}`;
      empty.hidden = Object.keys(data.battles).length !== 0;
      renderedRevision = data.revision;
    }
    if (dialog.open) {
      const selected = entries.get(selectedEnemyId);
      if (selected?.unlocked) {
        renderDialog(selected);
        dialogStatus.hidden = true;
      } else {
        closing = true;
        dialog.close();
      }
    }
    status.hidden = true;
    status.classList.remove('is-error');
    retry.hidden = true;
    grid.hidden = false;
    count.hidden = false;
    if (pendingScrollTop !== null) {
      scroll.scrollTop = pendingScrollTop;
      pendingScrollTop = null;
    }
  }

  function showError(error) {
    status.textContent = `No se pudo cargar el bestiario: ${error.message || 'error de lectura.'}`;
    status.classList.add('is-error');
    status.hidden = false;
    retry.hidden = false;
    empty.hidden = true;
    grid.hidden = true;
    count.hidden = true;
    if (dialog.open) {
      dialogStatus.textContent = 'No se pudieron actualizar los contadores. Cierra la ficha y pulsa Reintentar.';
      dialogStatus.hidden = false;
    }
  }

  async function refresh() {
    if (document.visibilityState === 'hidden') return;
    if (loading) {
      refreshPending = true;
      return;
    }
    loading = true;
    try {
      const remote = await readRemoteGameState();
      if (remote.data.revision >= renderedRevision) render(remote.data);
    } catch (error) {
      showError(error);
    } finally {
      loading = false;
      if (refreshPending) {
        refreshPending = false;
        void refresh();
      }
    }
  }

  function start() {
    retry.addEventListener('click', refresh);
    dialogClose.addEventListener('click', closeDialog);
    dialog.addEventListener('cancel', event => {
      event.preventDefault();
      closeDialog();
    });
    dialog.addEventListener('click', event => {
      if (event.target !== dialog) return;
      const bounds = dialog.getBoundingClientRect();
      if (event.clientX < bounds.left || event.clientX > bounds.right
        || event.clientY < bounds.top || event.clientY > bounds.bottom) closeDialog();
    });
    dialog.addEventListener('close', () => {
      window.clearTimeout(closeTimer);
      dialog.classList.remove('is-closing');
      document.body.classList.remove('is-bestiary-modal-open');
      closing = false;
      if (grid.hidden) pendingScrollTop = savedScrollTop;
      else scroll.scrollTop = savedScrollTop;
      const button = [...grid.querySelectorAll('.bestiary-details')]
        .find(candidate => candidate.dataset.enemyId === selectedEnemyId);
      (button && !grid.hidden ? button : !retry.hidden ? retry : document.querySelector('.bestiary-back'))
        .focus({ preventScroll: true });
      selectedEnemyId = null;
    });
    grid.addEventListener('pointerup', event => {
      if (event.pointerType !== 'touch' || window.matchMedia('(prefers-reduced-motion: reduce)').matches) return;
      const locked = event.target.closest('.bestiary-locked');
      if (!locked) return;
      clearTimeout(cageTimers.get(locked));
      // Reinicia la animación si se toca de nuevo antes de terminar.
      locked.classList.remove('is-shaking');
      void locked.offsetWidth;
      locked.classList.add('is-shaking');
      cageTimers.set(locked, window.setTimeout(() => {
        locked.classList.remove('is-shaking');
        cageTimers.delete(locked);
      }, 400));
    });
    window.addEventListener('focus', refresh);
    document.addEventListener('visibilitychange', refresh);
    subscribeToGameState(refresh);
    window.setInterval(refresh, 10000);
    void refresh();
  }

  function startWhenAuthorized() {
    if (document.body.dataset.authReady !== 'true') return false;
    if (document.body.dataset.authBlocked !== 'true') start();
    return true;
  }

  if (!startWhenAuthorized()) {
    const observer = new MutationObserver(() => {
      if (startWhenAuthorized()) observer.disconnect();
    });
    observer.observe(document.body, { attributes: true, attributeFilter: ['data-auth-ready'] });
  }
})();
