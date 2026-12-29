import {
  callGameRpc,
  createRequestId,
  readRemoteGameState,
  subscribeToGameState
} from './supabase-client.js';

(() => {
  const challenges = window.MUSCULES_CHALLENGES;
  const params = new URLSearchParams(window.location.search);
  const localMock = window.MUSCULES_MOCK === true && !params.has('__mock_backend');
  const validStates = new Set(['idle', 'pending', 'accepted', 'rejected', 'completed', 'cancelled']);
  const challengeById = new Map((Array.isArray(challenges) ? challenges : []).map(challenge => [challenge.id, challenge]));
  const statusMessages = {
    idle: 'Selecciona un challenge para Neo.',
    pending: 'Challenge enviado. Esperando respuesta de Neo.',
    accepted: 'Neo aceptó el challenge.',
    rejected: 'Neo rechazó el challenge. Puedes enviar otro.',
    completed: '',
    cancelled: 'Challenge cancelado sin recompensa.'
  };
  const elements = {
    form: document.querySelector('#dm-challenge-form'),
    select: document.querySelector('#dm-challenge-select'),
    name: document.querySelector('#dm-challenge-name'),
    objective: document.querySelector('#dm-challenge-objective'),
    rewardSummary: document.querySelector('#dm-challenge-reward-summary'),
    message: document.querySelector('#dm-challenge-message'),
    completion: document.querySelector('#dm-challenge-completion'),
    completionInfo: document.querySelector('#dm-challenge-completion-info'),
    rewardInput: document.querySelector('#dm-challenge-reward-input'),
    status: document.querySelector('#dm-challenge-status'),
    save: document.querySelector('#dm-challenge-save'),
    complete: document.querySelector('#dm-challenge-complete'),
    cancel: document.querySelector('#dm-challenge-cancel'),
    mockResponse: document.querySelector('#dm-challenge-mock-response'),
    accept: document.querySelector('#dm-challenge-accept'),
    reject: document.querySelector('#dm-challenge-reject')
  };

  if (!Array.isArray(challenges) || challenges.length !== 45) {
    throw new Error('El catálogo de challenges no está disponible o no contiene los 45 registros esperados.');
  }

  for (const challenge of challenges) {
    const option = document.createElement('option');
    option.value = challenge.id;
    option.textContent = challenge.name;
    elements.select.append(option);
  }

  const requestedState = params.get('__mock_challenge_state');
  const requestedChallengeId = params.get('__mock_challenge_id');
  let selectedChallengeId = challengeById.has(requestedChallengeId)
    ? requestedChallengeId
    : challenges[0].id;
  let draftMessage = '';
  let flow = {
    status: localMock && validStates.has(requestedState) ? requestedState : 'idle',
    challengeId: selectedChallengeId,
    message: params.get('__mock_challenge_message')
      || (localMock && requestedState && requestedState !== 'idle' ? 'Deléitame con tu voz' : ''),
    result: ''
  };
  let gameState = null;
  let remoteInitialized = false;
  let loading = false;
  let busy = false;
  let appliedStateVersion = 0;
  let errorMessage = '';
  let rewardControlsToken = null;

  function getCurrentRecord() {
    return gameState?.challenges?.current || null;
  }

  function getLatestHistoryRecord() {
    const history = gameState?.challenges?.history;
    return Array.isArray(history) && history.length > 0 ? history[history.length - 1] : null;
  }

  function getStatus() {
    if (localMock) return flow.status;
    return getCurrentRecord()?.status || getLatestHistoryRecord()?.status || 'idle';
  }

  function getChallengeId() {
    if (localMock) return flow.challengeId;
    return getCurrentRecord()?.challengeId || selectedChallengeId;
  }

  function getCurrentChallenge() {
    return challengeById.get(getChallengeId()) || null;
  }

  function getXpAmount(challenge) {
    if (!challenge || challenge.rewardType !== 'xp') return 0;
    if (typeof challenge.xp === 'number') return challenge.xp;
    if (Array.isArray(challenge.xp)) {
      const option = elements.rewardInput.querySelector('[data-reward-value]');
      const amount = option ? Number(option.value) : Number.NaN;
      return challenge.xp.includes(amount) ? amount : null;
    }

    const input = elements.rewardInput.querySelector('[data-reward-value]');
    if (!input || input.value.trim() === '') return null;
    const amount = Number(input.value);
    if (!Number.isInteger(amount) || amount < 0) return null;
    if (challenge.xpRange && (amount < challenge.xpRange.min || amount > challenge.xpRange.max)) return null;
    return amount;
  }

  function addRewardField(challenge, type, labelText, values = {}) {
    const wrapper = document.createElement('div');
    wrapper.className = 'dm-challenge-reward-input';
    const label = document.createElement('label');
    label.htmlFor = 'dm-challenge-reward-value';
    label.textContent = labelText;
    const input = document.createElement(type);
    input.id = 'dm-challenge-reward-value';
    input.dataset.rewardValue = 'true';
    Object.assign(input, values);
    wrapper.append(label, input);
    elements.rewardInput.replaceChildren(wrapper);
    input.addEventListener('input', updateControls);
    input.addEventListener('change', updateControls);
  }

  function renderRewardControls(challenge) {
    elements.rewardInput.replaceChildren();
    if (challenge.rewardType !== 'xp') {
      elements.completionInfo.textContent = `No se asignará XP. ${challenge.rewardDescription}`;
      return;
    }

    if (typeof challenge.xp === 'number') {
      elements.completionInfo.textContent = `Se asignarán automáticamente ${challenge.xp} XP al completar. ${challenge.rewardDescription}`;
      return;
    }

    if (Array.isArray(challenge.xp)) {
      elements.completionInfo.textContent = `Elige una cantidad válida del catálogo. ${challenge.rewardDescription}`;
      const select = document.createElement('select');
      select.id = 'dm-challenge-reward-value';
      select.dataset.rewardValue = 'true';
      for (const amount of challenge.xp) {
        const option = document.createElement('option');
        option.value = String(amount);
        option.textContent = `${amount} XP`;
        select.append(option);
      }
      const wrapper = document.createElement('div');
      wrapper.className = 'dm-challenge-reward-input';
      const label = document.createElement('label');
      label.htmlFor = select.id;
      label.textContent = 'Cantidad de XP';
      wrapper.append(label, select);
      elements.rewardInput.replaceChildren(wrapper);
      select.addEventListener('change', updateControls);
      return;
    }

    if (challenge.xpRange) {
      elements.completionInfo.textContent = `Introduce una cantidad entre ${challenge.xpRange.min} y ${challenge.xpRange.max} XP. ${challenge.rewardDescription}`;
      addRewardField(challenge, 'input', 'Cantidad de XP', {
        type: 'number',
        min: challenge.xpRange.min,
        max: challenge.xpRange.max,
        step: 1
      });
      return;
    }

    elements.completionInfo.textContent = `Introduce la cantidad de XP que decidas. ${challenge.rewardDescription}`;
    addRewardField(challenge, 'input', 'Cantidad de XP', { type: 'number', min: 0, step: 1 });
  }

  function updateDescription() {
    const challenge = getCurrentChallenge();
    elements.name.textContent = challenge?.description || 'Selecciona un challenge.';
    elements.objective.textContent = challenge ? `Objetivo: ${challenge.objective}` : '';
    elements.rewardSummary.textContent = challenge ? `Recompensa: ${challenge.rewardDescription}` : '';
  }

  function getStatusMessage(status) {
    if (localMock) return flow.result || statusMessages[status];
    if (status === 'completed') {
      const record = getLatestHistoryRecord();
      return `Challenge completado. XP asignado: ${record?.xpAwarded ?? 0}.`;
    }
    if (status === 'cancelled') return 'Challenge cancelado sin recompensa.';
    if (status === 'rejected') return 'Neo rechazó el challenge. Puedes enviar otro.';
    return statusMessages[status] || statusMessages.idle;
  }

  function updateControls() {
    const status = getStatus();
    const active = status === 'pending' || status === 'accepted';
    const challenge = getCurrentChallenge();
    const initialized = localMock || gameState !== null;
    elements.select.disabled = !initialized || busy || active;
    elements.message.disabled = !initialized || busy || active;
    elements.save.disabled = !initialized || busy || active || !challenge;
    elements.complete.disabled = !initialized || busy || status !== 'accepted'
      || getXpAmount(challenge) === null;
    elements.cancel.disabled = !initialized || busy || status !== 'accepted';
    elements.mockResponse.hidden = !localMock || status !== 'pending';
    elements.save.textContent = busy ? 'Guardando…' : 'Guardar';
  }

  function render() {
    const status = getStatus();
    const challengeId = getChallengeId();
    if (challengeById.has(challengeId)) {
      elements.select.value = challengeId;
      if (!localMock && getCurrentRecord()) selectedChallengeId = challengeId;
    }
    const currentRecord = getCurrentRecord();
    elements.message.value = localMock ? flow.message : currentRecord?.dmMessage ?? draftMessage;
    updateDescription();

    const challenge = getCurrentChallenge();
    const nextRewardToken = status === 'accepted' && challenge ? `${status}:${challenge.id}` : null;
    if (nextRewardToken !== rewardControlsToken) {
      rewardControlsToken = nextRewardToken;
      if (nextRewardToken) renderRewardControls(challenge);
      else elements.rewardInput.replaceChildren();
    }
    elements.completion.hidden = status !== 'accepted';
    elements.status.textContent = errorMessage
      || (!localMock && !gameState ? 'Cargando challenges desde Supabase…' : getStatusMessage(status));
    elements.status.classList.toggle('is-error', Boolean(errorMessage));
    updateControls();
  }

  function initializeDraftFromState(data) {
    const current = data.challenges?.current;
    const history = data.challenges?.history;
    const latest = Array.isArray(history) && history.length > 0 ? history[history.length - 1] : null;
    const record = current || latest;
    if (!record) return;
    if (challengeById.has(record.challengeId)) selectedChallengeId = record.challengeId;
    draftMessage = record.dmMessage || '';
  }

  async function refresh({ quiet = false, force = false } = {}) {
    if (localMock || loading || (busy && !force) || document.visibilityState === 'hidden') return;
    const stateVersionAtStart = appliedStateVersion;
    loading = true;
    try {
      const remote = await readRemoteGameState();
      if (gameState && (remote.data.revision < gameState.revision
        || (appliedStateVersion !== stateVersionAtStart
          && remote.data.revision <= gameState.revision))) return;
      const changed = !gameState || remote.data.revision !== gameState.revision;
      gameState = remote.data;
      if (!remoteInitialized) {
        initializeDraftFromState(gameState);
        remoteInitialized = true;
      }
      if (changed) errorMessage = '';
    } catch (error) {
      if (appliedStateVersion === stateVersionAtStart) {
        errorMessage = error.message || 'No se pudo cargar el estado remoto de challenges.';
      }
    } finally {
      loading = false;
      if (!quiet || errorMessage || gameState) render();
    }
  }

  async function callRemote(operation, args) {
    if (localMock || busy || !gameState) return;
    busy = true;
    errorMessage = '';
    render();
    try {
      const response = await callGameRpc(operation, {
        ...args,
        p_expected_revision: gameState.revision,
        p_request_id: createRequestId()
      });
      appliedStateVersion++;
      gameState = response.data;
      remoteInitialized = true;
      errorMessage = '';
      render();
    } catch (error) {
      errorMessage = error.message || 'No se pudo guardar el challenge.';
      if (error.code === '40001') {
        await refresh({ quiet: true, force: true });
        errorMessage = `${error.message} Revisa el estado actualizado antes de volver a intentarlo.`;
      }
    } finally {
      busy = false;
      render();
    }
  }

  async function sendRemoteChallenge() {
    await callRemote('dm_send_challenge', {
      p_challenge_id: selectedChallengeId,
      p_dm_message: elements.message.value.trim()
    });
  }

  async function completeRemoteChallenge() {
    const current = getCurrentRecord();
    const challenge = getCurrentChallenge();
    if (!current || !challenge) return;
    const amount = getXpAmount(challenge);
    if (amount === null) return;
    const rewardXp = challenge.rewardType === 'xp' && typeof challenge.xp !== 'number'
      ? amount
      : null;
    await callRemote('dm_complete_challenge', {
      p_instance_id: current.instanceId,
      p_reward_xp: rewardXp
    });
  }

  async function cancelRemoteChallenge() {
    const current = getCurrentRecord();
    if (!current) return;
    await callRemote('dm_cancel_challenge', { p_instance_id: current.instanceId });
  }

  elements.select.addEventListener('change', () => {
    selectedChallengeId = elements.select.value;
    if (localMock) flow.challengeId = selectedChallengeId;
    render();
  });
  elements.message.addEventListener('input', () => {
    draftMessage = elements.message.value;
    if (localMock) flow.message = draftMessage;
  });
  elements.form.addEventListener('submit', event => {
    event.preventDefault();
    if (localMock) {
      if (flow.status === 'pending' || flow.status === 'accepted') return;
      flow = {
        status: 'pending',
        challengeId: elements.select.value,
        message: elements.message.value.trim(),
        result: ''
      };
      render();
      return;
    }
    void sendRemoteChallenge();
  });
  elements.accept.addEventListener('click', () => {
    if (!localMock || flow.status !== 'pending') return;
    flow.status = 'accepted';
    render();
  });
  elements.reject.addEventListener('click', () => {
    if (!localMock || flow.status !== 'pending') return;
    flow.status = 'rejected';
    render();
  });
  elements.complete.addEventListener('click', () => {
    if (localMock) {
      if (flow.status !== 'accepted') return;
      const challenge = getCurrentChallenge();
      const amount = getXpAmount(challenge);
      if (amount === null) return;
      const rewardResult = amount > 0
        ? `XP simulado: ${amount}; el XP real no cambió.`
        : 'Completado sin asignar XP.';
      flow.status = 'completed';
      flow.result = `Challenge completado en el mock. ${rewardResult} Recompensa del catálogo: ${challenge.rewardDescription}`;
      render();
      return;
    }
    void completeRemoteChallenge();
  });
  elements.cancel.addEventListener('click', () => {
    if (localMock) {
      if (flow.status !== 'accepted') return;
      flow.status = 'cancelled';
      flow.result = 'Challenge cancelado en el mock, sin recompensa ni cambios en el XP real.';
      render();
      return;
    }
    void cancelRemoteChallenge();
  });

  elements.select.value = selectedChallengeId;
  render();
  if (!localMock) {
    window.addEventListener('focus', () => refresh({ quiet: true }));
    document.addEventListener('visibilitychange', () => refresh({ quiet: true }));
    subscribeToGameState(() => refresh({ quiet: true }));
    window.setInterval(() => refresh({ quiet: true }), 10000);
    void refresh();
  }
})();
