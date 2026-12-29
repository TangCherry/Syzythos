import {
  callGameRpc,
  createRequestId,
  readRemoteGameState,
  subscribeToGameState
} from './supabase-client.js';

(() => {
  'use strict';

  const screen = document.getElementById('challenge-screen');
  const empty = document.getElementById('challenge-empty');
  const active = document.getElementById('challenge-active');
  const inspectButton = document.getElementById('challenge-inspect');
  const grass = document.getElementById('challenge-grass');
  const escapedGrass = document.getElementById('escaped-grass');
  const cardFrame = document.getElementById('challenge-card-frame');
  const card = document.getElementById('challenge-card');
  const controls = document.getElementById('challenge-controls');
  const cherryMessage = document.getElementById('challenge-cherry-message');
  const inspection = document.getElementById('challenge-inspection');
  const reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)');
  const params = new URLSearchParams(window.location.search);
  const localMock = window.MUSCULES_MOCK === true && !params.has('__mock_backend');
  const allowedStates = new Set(['escaped', 'sent', 'revealed', 'accepted']);
  const requestedState = localMock ? params.get('__mock_challenge_state') : null;
  const mockState = allowedStates.has(requestedState) ? requestedState : 'escaped';
  const catalog = Array.isArray(window.MUSCULES_CHALLENGES) ? window.MUSCULES_CHALLENGES : [];
  let gameState = null;
  let activeRecord = null;
  let revealedInstanceId = null;
  let revealRunning = false;
  let loading = false;
  let busy = false;
  let appliedStateVersion = 0;
  let errorMessage = '';

  if (localMock) {
    const requestedId = params.get('__mock_challenge_id');
    const mockChallenge = catalog.find(entry => entry.id === requestedId) || catalog[0];

    function showCard(challenge) {
      if (!challenge) {
        screen.dataset.state = 'escaped';
        empty.hidden = false;
        active.hidden = true;
        return;
      }
      card.src = challenge.image;
      card.alt = `Tarjeta del challenge ${challenge.name}`;
      cardFrame.hidden = false;
    }

    function finishReveal() {
      if (!revealRunning) return;
      revealRunning = false;
      screen.classList.remove('is-revealing', 'is-inspecting');
      controls.hidden = false;
      inspectButton.disabled = false;
    }

    function reveal() {
      if (revealRunning) return;
      revealRunning = true;
      screen.dataset.state = 'revealed';
      screen.classList.add('is-revealing', 'is-inspecting');
      inspectButton.disabled = true;
      controls.hidden = true;
      showCard(mockChallenge);
      if (reducedMotion.matches) finishReveal();
    }

    function renderMockState() {
      screen.dataset.state = mockState;
      empty.hidden = mockState !== 'escaped';
      active.hidden = mockState === 'escaped';
      if (mockState === 'sent') {
        controls.hidden = true;
        cardFrame.hidden = true;
        cherryMessage.hidden = true;
        return;
      }
      if (mockState === 'revealed') {
        showCard(mockChallenge);
        controls.hidden = true;
        reveal();
        return;
      }
      if (mockState === 'accepted') {
        showCard(mockChallenge);
        controls.hidden = true;
        cherryMessage.textContent = 'Cherry: «¡Sabía que podías hacerlo, Neo!»';
        cherryMessage.hidden = false;
        return;
      }
      controls.hidden = true;
      cardFrame.hidden = true;
      cherryMessage.hidden = true;
    }

    cardFrame.addEventListener('animationend', event => {
      if (event.target === cardFrame && event.animationName === 'card-reveal') finishReveal();
    });
    grass.addEventListener('animationend', event => {
      if (event.target === grass && event.animationName === 'grass-inspect') {
        screen.classList.remove('is-inspecting');
      }
    });
    escapedGrass.addEventListener('click', () => {
      if (reducedMotion.matches) return;
      escapedGrass.classList.remove('is-shaking');
      void escapedGrass.offsetWidth;
      escapedGrass.classList.add('is-shaking');
    });
    escapedGrass.addEventListener('animationend', event => {
      if (event.target === escapedGrass && event.animationName === 'escaped-grass-shake') {
        escapedGrass.classList.remove('is-shaking');
      }
    });
    inspectButton.addEventListener('click', () => {
      if (screen.dataset.state !== 'sent') return;
      reveal();
    });
    document.getElementById('challenge-accept').addEventListener('click', () => {
      if (screen.dataset.state !== 'revealed' || revealRunning) return;
      screen.dataset.state = 'accepted';
      controls.hidden = true;
      cherryMessage.textContent = 'Cherry: «¡Sabía que podías hacerlo, Neo!»';
      cherryMessage.hidden = false;
    });
    document.getElementById('challenge-reject').addEventListener('click', () => {
      if (screen.dataset.state !== 'revealed' || revealRunning) return;
      screen.dataset.state = 'escaped';
      active.hidden = true;
      empty.hidden = false;
      cardFrame.hidden = true;
      controls.hidden = true;
    });
    renderMockState();
    return;
  }

  function showEscaped(message = 'Inténtalo luego de nuevo') {
    screen.dataset.state = 'escaped';
    empty.hidden = false;
    active.hidden = true;
    cardFrame.hidden = true;
    controls.hidden = true;
    cherryMessage.hidden = true;
    const messageElement = document.getElementById('challenge-escaped-message');
    messageElement.textContent = message;
    messageElement.classList.toggle('is-error', Boolean(errorMessage));
  }

  function showCard(challenge) {
    if (!challenge) {
      showEscaped('No se encontró el challenge en el catálogo.');
      return;
    }
    card.src = challenge.image;
    card.alt = `Tarjeta del challenge ${challenge.name}`;
    cardFrame.hidden = false;
  }

  function showSent(record) {
    if (screen.dataset.state === 'revealed' && revealedInstanceId === record.instanceId) return;
    screen.dataset.state = 'sent';
    empty.hidden = true;
    active.hidden = false;
    cardFrame.hidden = true;
    controls.hidden = true;
    cherryMessage.hidden = true;
    inspection.textContent = 'Algo se mueve entre la maleza...';
    inspection.classList.remove('is-error');
    inspectButton.disabled = false;
  }

  function showAccepted(record, challenge) {
    screen.dataset.state = 'accepted';
    empty.hidden = true;
    active.hidden = false;
    controls.hidden = true;
    inspection.classList.remove('is-error');
    inspection.textContent = 'Algo se mueve entre la maleza...';
    showCard(challenge);
    cherryMessage.textContent = record.dmMessage
      ? `Cherry: «${record.dmMessage}»`
      : '';
    cherryMessage.hidden = !record.dmMessage;
  }

  function renderRemoteState() {
    const record = gameState?.challenges?.current || null;
    activeRecord = record;
    errorMessage = '';
    if (!record) {
      revealedInstanceId = null;
      showEscaped();
      return;
    }

    const challenge = catalog.find(entry => entry.id === record.challengeId);
    if (!challenge) {
      showEscaped('No se encontró este challenge en el catálogo.');
      return;
    }
    if (record.status === 'sent') {
      showSent(record);
      return;
    }
    if (record.status === 'accepted') {
      revealedInstanceId = record.instanceId;
      showAccepted(record, challenge);
      return;
    }
    showEscaped();
  }

  function finishReveal() {
    if (!revealRunning) return;
    revealRunning = false;
    screen.classList.remove('is-revealing', 'is-inspecting');
    controls.hidden = false;
    inspectButton.disabled = false;
  }

  function reveal() {
    if (revealRunning || !activeRecord) return;
    revealRunning = true;
    revealedInstanceId = activeRecord.instanceId;
    screen.dataset.state = 'revealed';
    screen.classList.add('is-revealing', 'is-inspecting');
    inspectButton.disabled = true;
    document.getElementById('challenge-accept').disabled = false;
    document.getElementById('challenge-reject').disabled = false;
    controls.hidden = true;
    const challenge = catalog.find(entry => entry.id === activeRecord.challengeId);
    showCard(challenge);
    if (reducedMotion.matches) finishReveal();
  }

  async function refresh({ force = false } = {}) {
    if (loading || (busy && !force) || document.visibilityState === 'hidden') return;
    const stateVersionAtStart = appliedStateVersion;
    loading = true;
    try {
      const remote = await readRemoteGameState();
      if (gameState && (remote.data.revision < gameState.revision
        || (appliedStateVersion !== stateVersionAtStart
          && remote.data.revision <= gameState.revision))) return;
      gameState = remote.data;
      renderRemoteState();
    } catch (error) {
      if (appliedStateVersion === stateVersionAtStart) {
        errorMessage = error.message || 'No se pudo cargar el challenge desde Supabase.';
        showEscaped(`No se pudo cargar el challenge: ${errorMessage}`);
      }
    } finally {
      loading = false;
    }
  }

  async function respond(response) {
    if (busy || !gameState || activeRecord?.status !== 'sent') return;
    busy = true;
    document.getElementById('challenge-accept').disabled = true;
    document.getElementById('challenge-reject').disabled = true;
    inspection.textContent = 'Guardando tu respuesta…';
    inspection.classList.remove('is-error');
    try {
      const result = await callGameRpc('player_respond_challenge', {
        p_instance_id: activeRecord.instanceId,
        p_response: response,
        p_expected_revision: gameState.revision,
        p_request_id: createRequestId()
      });
      appliedStateVersion++;
      gameState = result.data;
      renderRemoteState();
    } catch (error) {
      errorMessage = error.message || 'No se pudo guardar tu respuesta.';
      inspection.textContent = errorMessage;
      inspection.classList.add('is-error');
      document.getElementById('challenge-accept').disabled = false;
      document.getElementById('challenge-reject').disabled = false;
      if (error.code === '40001') {
        await refresh({ force: true });
        inspection.textContent = errorMessage;
        inspection.classList.add('is-error');
      }
    } finally {
      busy = false;
    }
  }

  cardFrame.addEventListener('animationend', event => {
    if (event.target === cardFrame && event.animationName === 'card-reveal') finishReveal();
  });
  grass.addEventListener('animationend', event => {
    if (event.target === grass && event.animationName === 'grass-inspect') {
      screen.classList.remove('is-inspecting');
    }
  });
  escapedGrass.addEventListener('click', () => {
    if (reducedMotion.matches) return;
    escapedGrass.classList.remove('is-shaking');
    void escapedGrass.offsetWidth;
    escapedGrass.classList.add('is-shaking');
  });
  escapedGrass.addEventListener('animationend', event => {
    if (event.target === escapedGrass && event.animationName === 'escaped-grass-shake') {
      escapedGrass.classList.remove('is-shaking');
    }
  });
  inspectButton.addEventListener('click', () => {
    if (screen.dataset.state === 'sent') reveal();
  });
  document.getElementById('challenge-accept').addEventListener('click', () => {
    if (!busy && screen.dataset.state === 'revealed' && !revealRunning) void respond('accepted');
  });
  document.getElementById('challenge-reject').addEventListener('click', () => {
    if (!busy && screen.dataset.state === 'revealed' && !revealRunning) void respond('rejected');
  });
  window.addEventListener('focus', () => refresh());
  document.addEventListener('visibilitychange', () => refresh());
  subscribeToGameState(() => refresh());
  window.setInterval(() => refresh(), 10000);
  showEscaped('Cargando tu challenge…');
  void refresh();
})();
