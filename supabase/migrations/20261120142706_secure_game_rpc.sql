CREATE SCHEMA IF NOT EXISTS private;
REVOKE ALL ON SCHEMA private FROM PUBLIC, anon, authenticated;

CREATE TABLE private.game_rpc_receipts (
  game_state_id text NOT NULL,
  user_id uuid NOT NULL,
  operation text NOT NULL,
  request_id uuid NOT NULL,
  request_payload jsonb NOT NULL,
  response jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  PRIMARY KEY (game_state_id, user_id, operation, request_id)
);

ALTER TABLE private.game_rpc_receipts ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE private.game_rpc_receipts FROM PUBLIC, anon, authenticated;

CREATE FUNCTION private._enemy_catalog()
RETURNS jsonb
LANGUAGE sql
IMMUTABLE
SET search_path = pg_catalog
AS $$
  SELECT '[
    {"id":"duendecillo","name":"Duendecillo roba XP","hp":40,"atk":4,"xp":30,"armor":0,"effect":{"type":"steal_xp","amount":5}},
    {"id":"ojo","name":"Ojo piojo","hp":50,"atk":5,"xp":10,"armor":0,"effect":{"type":"roll_immunity","threshold":9}},
    {"id":"petunia","name":"Petunia la Devoradora","hp":35,"atk":6,"xp":45,"armor":0,"effect":{"type":"root_trap","chance":0.25}},
    {"id":"slime","name":"Lazy Slime","hp":35,"atk":8,"xp":50,"armor":0,"effect":{"type":"opening_sloth","chance":0.30,"amount":3,"attacks":2}},
    {"id":"kitty","name":"Kitty hongo","hp":40,"atk":8,"xp":10,"armor":0,"effect":{"type":"confusion","chance":0.20}},
    {"id":"buho","name":"Búho musgo","hp":45,"atk":4,"xp":10,"armor":0,"effect":{"type":"owl_foresight","chance":0.25,"amount":4}},
    {"id":"bola","name":"Bola vampiro","hp":50,"atk":6,"xp":15,"armor":0,"effect":{"type":"opening_damage","amount":2}},
    {"id":"rama","name":"Rama-miro","hp":55,"atk":5,"xp":15,"armor":0,"effect":{"type":"thorns","chance":0.20,"amount":2}},
    {"id":"carrotnero","name":"Carrotñero","hp":45,"atk":8,"xp":30,"armor":3,"effect":null},
    {"id":"lapida","name":"Lápida Llorona","hp":40,"atk":6,"xp":0,"armor":0,"effect":{"type":"half_hp"},"reward":{"type":"extra_life","amount":1}},
    {"id":"diablillos","name":"Diablillos","hp":60,"atk":5,"xp":25,"armor":0,"effect":{"type":"extra_hit","chance":0.25,"amount":2}},
    {"id":"pescado","name":"Pescado a la hoja de ajo","hp":35,"atk":12,"xp":null,"armor":0,"effect":{"type":"underwater_atk","amount":5},"reward":{"type":"item","description":"Poción (por definir identificador)"}},
    {"id":"triangulon","name":"Triangulón","hp":30,"atk":15,"xp":null,"armor":0,"effect":{"type":"first_turn_block"},"reward":{"type":"random_item","description":"Botín aleatorio"}},
    {"id":"fantasma","name":"Fantasma chupador","hp":35,"atk":5,"xp":null,"armor":0,"effect":{"type":"life_drain","amount":2},"reward":{"type":"random_item","description":"Botín aleatorio"}},
    {"id":"mimic","name":"Mimic","hp":65,"atk":7,"xp":25,"armor":0,"effect":{"type":"extra_hit","chance":0.20,"amount":3}},
    {"id":"mini","name":"Mini demonio","hp":80,"atk":15,"xp":50,"armor":0,"effect":{"type":"poison","chance":0.25,"amount":2,"turns":2}},
    {"id":"apostol","name":"Apóstol","hp":84,"atk":18,"xp":null,"armor":0,"effect":{"type":"divine_judgment","chance":0.20,"amount":4},"reward":{"type":"random_item","description":"Botín aleatorio"}},
    {"id":"void","name":"Void","hp":60,"atk":18,"xp":10,"armor":0,"effect":{"type":"fists_only","atk":12}},
    {"id":"nega","name":"Nega Neo","hp":100,"atk":20,"xp":80,"armor":0,"effect":{"type":"damage_reflect","chance":0.20,"ratio":0.25}}
  ]'::jsonb
$$;

CREATE FUNCTION private._item_catalog()
RETURNS jsonb
LANGUAGE sql
IMMUTABLE
SET search_path = pg_catalog
AS $$
  SELECT '{
    "bola":{"name":"Bola de cristal","kind":"roll_bonus","amount":1},
    "llave":{"name":"Llave de fuga","kind":"escape"},
    "totem":{"name":"Tótem maldito","kind":"atk_battle","amount":2},
    "encendedor":{"name":"Encendedor arcoíris","kind":"damage","amount":3},
    "ojo":{"name":"Ojo cósmico","kind":"hp_bonus","amount":5},
    "maaaake":{"name":"Maaaake-up","kind":"atk_override","amount":50},
    "fuego":{"name":"Fuego en la espada","kind":"damage_bonus","amount":2},
    "gatito":{"name":"Gatito fantasma","kind":"revive","amount":10},
    "stirfry":{"name":"Stirfry","kind":"heal","amount":15},
    "miau":{"name":"¿Miau?","kind":"revive_half","amount":0.5},
    "morision":{"name":"Pócima de la morisión","kind":"instant_kill"},
    "cumbia":{"name":"Poción de la cumbia","kind":"heal_full"},
    "galleta":{"name":"Galleta de conejito","kind":"heal_full"},
    "sherma":{"name":"Sherma","kind":"atk_first","amount":5},
    "gusanito":{"name":"Gusanito","kind":"atk_battle","amount":3},
    "vida_extra":{"name":"Vida extra","kind":"revive_full"}
  }'::jsonb
$$;

CREATE FUNCTION private._enemy(p_enemy_id text)
RETURNS jsonb
LANGUAGE sql
STABLE
SET search_path = pg_catalog
AS $$
  SELECT e.value
  FROM pg_catalog.jsonb_array_elements(private._enemy_catalog()) AS e(value)
  WHERE e.value->>'id' = p_enemy_id
$$;

CREATE FUNCTION private._battle_enemy(p_battle jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SET search_path = pg_catalog
AS $$
DECLARE
  v_enemy jsonb;
  v_enemy_id text := p_battle->>'enemyId';
BEGIN
  v_enemy := nullif(p_battle->'enemySnapshot', 'null'::jsonb);
  IF v_enemy IS NULL THEN
    v_enemy := private._enemy(v_enemy_id);
  END IF;
  IF v_enemy IS NULL OR v_enemy->>'id' IS DISTINCT FROM v_enemy_id
     OR pg_catalog.jsonb_typeof(v_enemy->'hp') IS DISTINCT FROM 'number'
     OR pg_catalog.jsonb_typeof(v_enemy->'atk') IS DISTINCT FROM 'number' THEN
    RAISE EXCEPTION 'El enemigo guardado para esta batalla no es válido.' USING ERRCODE = '22023';
  END IF;
  RETURN v_enemy;
END
$$;

CREATE FUNCTION private._assert_role(p_required_role text)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_role text;
  v_memberships bigint;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Se requiere una sesión autenticada.' USING ERRCODE = '42501';
  END IF;

  SELECT pg_catalog.count(*), pg_catalog.min(gm.role::text)
  INTO v_memberships, v_role
  FROM public.game_members AS gm
  WHERE gm.user_id = v_user_id;

  IF v_memberships <> 1 OR v_role IS DISTINCT FROM p_required_role THEN
    RAISE EXCEPTION 'El usuario no tiene el rol requerido.' USING ERRCODE = '42501';
  END IF;

  RETURN v_user_id;
END
$$;

CREATE FUNCTION private._normalize_state(p_data jsonb)
RETURNS jsonb
LANGUAGE plpgsql
IMMUTABLE
SET search_path = pg_catalog
AS $$
DECLARE
  v_data jsonb := p_data;
  v_hero jsonb;
  v_inventory jsonb;
  v_item jsonb;
  v_revision numeric;
  v_schema_version numeric;
BEGIN
  IF pg_catalog.jsonb_typeof(v_data) IS DISTINCT FROM 'object' THEN
    RAISE EXCEPTION 'game_state.data debe ser un objeto JSON.' USING ERRCODE = '22023';
  END IF;

  v_hero := v_data->'hero';
  IF pg_catalog.jsonb_typeof(v_hero) IS DISTINCT FROM 'object'
     OR NOT (v_hero ?& ARRAY['hp', 'maxHp', 'atk', 'xp']) THEN
    RAISE EXCEPTION 'Faltan estadísticas oficiales del héroe; no se aplicaron valores predeterminados.' USING ERRCODE = '22023';
  END IF;

  IF pg_catalog.jsonb_typeof(v_hero->'hp') IS DISTINCT FROM 'number'
     OR pg_catalog.jsonb_typeof(v_hero->'maxHp') IS DISTINCT FROM 'number'
     OR pg_catalog.jsonb_typeof(v_hero->'atk') IS DISTINCT FROM 'number'
     OR pg_catalog.jsonb_typeof(v_hero->'xp') IS DISTINCT FROM 'number' THEN
    RAISE EXCEPTION 'Las estadísticas oficiales deben ser números.' USING ERRCODE = '22023';
  END IF;

  IF (v_hero->>'hp')::numeric <> pg_catalog.trunc((v_hero->>'hp')::numeric)
     OR (v_hero->>'maxHp')::numeric <> pg_catalog.trunc((v_hero->>'maxHp')::numeric)
     OR (v_hero->>'atk')::numeric <> pg_catalog.trunc((v_hero->>'atk')::numeric)
     OR (v_hero->>'xp')::numeric <> pg_catalog.trunc((v_hero->>'xp')::numeric)
     OR (v_hero->>'hp')::numeric < 0
     OR (v_hero->>'maxHp')::numeric < 1
     OR (v_hero->>'hp')::numeric > (v_hero->>'maxHp')::numeric
     OR (v_hero->>'maxHp')::numeric > 10000
     OR (v_hero->>'atk')::numeric < 0
     OR (v_hero->>'atk')::numeric > 10000
     OR (v_hero->>'xp')::numeric < 0
     OR (v_hero->>'xp')::numeric > 2147483647 THEN
    RAISE EXCEPTION 'Las estadísticas oficiales tienen valores inválidos.' USING ERRCODE = '22023';
  END IF;

  IF NOT (v_data ? 'inventory') THEN
    v_data := pg_catalog.jsonb_set(v_data, '{inventory}', '[]'::jsonb, true);
  END IF;
  v_inventory := v_data->'inventory';
  IF pg_catalog.jsonb_typeof(v_inventory) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'El inventario debe ser una lista de hasta 15 objetos.' USING ERRCODE = '22023';
  END IF;
  IF pg_catalog.jsonb_array_length(v_inventory) > 15 THEN
    RAISE EXCEPTION 'El inventario debe ser una lista de hasta 15 objetos.' USING ERRCODE = '22023';
  END IF;
  FOR v_item IN SELECT value FROM pg_catalog.jsonb_array_elements(v_inventory)
  LOOP
    IF pg_catalog.jsonb_typeof(v_item) IS DISTINCT FROM 'string'
       OR NOT (private._item_catalog() ? (v_item #>> '{}')) THEN
      RAISE EXCEPTION 'El inventario contiene un objeto inválido.' USING ERRCODE = '22023';
    END IF;
  END LOOP;

  IF NOT (v_data ? 'battles') THEN
    v_data := pg_catalog.jsonb_set(v_data, '{battles}', '{}'::jsonb, true);
  ELSIF pg_catalog.jsonb_typeof(v_data->'battles') IS DISTINCT FROM 'object' THEN
    RAISE EXCEPTION 'El historial de batallas tiene un formato inválido.' USING ERRCODE = '22023';
  END IF;

  IF NOT (v_data ? 'currentEncounter') THEN
    v_data := pg_catalog.jsonb_set(v_data, '{currentEncounter}', 'null'::jsonb, true);
  ELSIF v_data->'currentEncounter' <> 'null'::jsonb THEN
    IF pg_catalog.jsonb_typeof(v_data->'currentEncounter') IS DISTINCT FROM 'object'
       OR nullif(v_data->'currentEncounter'->>'enemyId', '') IS NULL
       OR nullif(v_data->'currentEncounter'->>'encounterId', '') IS NULL THEN
      RAISE EXCEPTION 'El encuentro actual tiene un formato inválido.' USING ERRCODE = '22023';
    END IF;
    PERFORM (v_data->'currentEncounter'->>'encounterId')::uuid;
  END IF;

  IF NOT (v_data ? 'schemaVersion') THEN
    v_data := pg_catalog.jsonb_set(v_data, '{schemaVersion}', '1'::jsonb, true);
  END IF;
  IF pg_catalog.jsonb_typeof(v_data->'schemaVersion') IS DISTINCT FROM 'number' THEN
    RAISE EXCEPTION 'schemaVersion tiene un formato inválido.' USING ERRCODE = '22023';
  END IF;
  v_schema_version := (v_data->>'schemaVersion')::numeric;
  IF v_schema_version <> 1 THEN
    RAISE EXCEPTION 'Versión de estado no compatible: %.', v_schema_version USING ERRCODE = '22023';
  END IF;

  IF NOT (v_data ? 'revision') THEN
    v_data := pg_catalog.jsonb_set(v_data, '{revision}', '0'::jsonb, true);
  END IF;
  IF pg_catalog.jsonb_typeof(v_data->'revision') IS DISTINCT FROM 'number' THEN
    RAISE EXCEPTION 'revision tiene un formato inválido.' USING ERRCODE = '22023';
  END IF;
  v_revision := (v_data->>'revision')::numeric;
  IF v_revision < 0 OR v_revision <> pg_catalog.trunc(v_revision) THEN
    RAISE EXCEPTION 'revision tiene un valor inválido.' USING ERRCODE = '22023';
  END IF;

  RETURN v_data;
END
$$;

CREATE FUNCTION private._lock_state(p_game_state_id text, p_required_role text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
  v_data jsonb;
BEGIN
  PERFORM private._assert_role(p_required_role);
  SELECT gs.data INTO v_data
  FROM public.game_state AS gs
  WHERE gs.id = p_game_state_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'No existe el estado de juego solicitado.' USING ERRCODE = 'P0002';
  END IF;

  RETURN private._normalize_state(v_data);
END
$$;

CREATE FUNCTION private._check_revision(p_data jsonb, p_expected_revision integer)
RETURNS void
LANGUAGE plpgsql
IMMUTABLE
SET search_path = pg_catalog
AS $$
BEGIN
  IF p_expected_revision IS NULL OR p_expected_revision < 0 THEN
    RAISE EXCEPTION 'La revisión esperada no es válida.' USING ERRCODE = '22023';
  END IF;
  IF (p_data->>'revision')::integer <> p_expected_revision THEN
    RAISE EXCEPTION 'El estado cambió en otro dispositivo; vuelve a cargarlo.' USING ERRCODE = '40001';
  END IF;
END
$$;

CREATE FUNCTION private._prior_response(
  p_game_state_id text,
  p_operation text,
  p_request_id uuid,
  p_request_payload jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
  v_payload jsonb;
  v_response jsonb;
BEGIN
  IF p_request_id IS NULL THEN
    RAISE EXCEPTION 'request_id es obligatorio.' USING ERRCODE = '22023';
  END IF;

  SELECT r.request_payload, r.response
  INTO v_payload, v_response
  FROM private.game_rpc_receipts AS r
  WHERE r.game_state_id = p_game_state_id
    AND r.user_id = auth.uid()
    AND r.operation = p_operation
    AND r.request_id = p_request_id;

  IF FOUND THEN
    IF v_payload IS DISTINCT FROM p_request_payload THEN
      RAISE EXCEPTION 'request_id ya fue utilizado con parámetros diferentes.' USING ERRCODE = '22023';
    END IF;
    RETURN v_response;
  END IF;

  RETURN NULL;
END
$$;

CREATE FUNCTION private._store_response(
  p_game_state_id text,
  p_operation text,
  p_request_id uuid,
  p_request_payload jsonb,
  p_response jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
BEGIN
  INSERT INTO private.game_rpc_receipts (
    game_state_id, user_id, operation, request_id, request_payload, response
  )
  VALUES (
    p_game_state_id, auth.uid(), p_operation, p_request_id, p_request_payload, p_response
  );
  RETURN p_response;
END
$$;

CREATE FUNCTION private._write_state(p_game_state_id text, p_data jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
  v_data jsonb := p_data;
  v_revision integer;
BEGIN
  v_revision := (p_data->>'revision')::integer + 1;
  v_data := pg_catalog.jsonb_set(v_data, '{schemaVersion}', '1'::jsonb, true);
  v_data := pg_catalog.jsonb_set(v_data, '{revision}', pg_catalog.to_jsonb(v_revision), true);

  UPDATE public.game_state AS gs
  SET data = v_data, updated_at = pg_catalog.clock_timestamp()
  WHERE gs.id = p_game_state_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'No existe el estado de juego solicitado.' USING ERRCODE = 'P0002';
  END IF;

  RETURN v_data;
END
$$;

CREATE FUNCTION private._response(p_data jsonb, p_result jsonb)
RETURNS jsonb
LANGUAGE sql
IMMUTABLE
SET search_path = pg_catalog
AS $$
  SELECT pg_catalog.jsonb_build_object(
    'revision', (p_data->>'revision')::integer,
    'data', p_data,
    'result', p_result
  )
$$;

CREATE FUNCTION private._put_battle(p_data jsonb, p_encounter_id text, p_battle jsonb)
RETURNS jsonb
LANGUAGE sql
IMMUTABLE
SET search_path = pg_catalog
AS $$
  SELECT pg_catalog.jsonb_set(
    p_data,
    '{battles}',
    (p_data->'battles') || pg_catalog.jsonb_build_object(p_encounter_id, p_battle),
    true
  )
$$;

CREATE FUNCTION private._start_battle(
  p_data jsonb,
  p_enemy jsonb,
  p_encounter_id uuid,
  p_started_at bigint,
  p_expires_at bigint,
  p_initial_message text
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SET search_path = pg_catalog
AS $$
DECLARE
  v_data jsonb := p_data;
  v_hero jsonb := p_data->'hero';
  v_battle jsonb;
  v_hp integer := (v_hero->>'hp')::integer;
  v_enemy_id text := p_enemy->>'id';
  v_effect_type text := p_enemy->'effect'->>'type';
  v_opening_damage integer;
  v_lapida_hp integer;
BEGIN
  v_battle := pg_catalog.jsonb_build_object(
    'id', 'battle-' || p_encounter_id::text,
    'encounterId', p_encounter_id::text,
    'enemyId', v_enemy_id,
    'enemySnapshot', p_enemy,
    'catalogVersion', 1,
    'startedAt', p_started_at,
    'expiresAt', p_expires_at,
    'enemyHp', (p_enemy->>'hp')::integer,
    'heroHp', v_hp,
    'status', CASE WHEN v_hp > 0 THEN 'active' ELSE 'lost' END,
    'reason', CASE WHEN v_hp > 0 THEN NULL ELSE 'hp' END,
    'round', 0,
    'claimed', false,
    'openingApplied', false,
    'xpStolen', 0,
    'rooted', false,
    'slothAttacks', 0,
    'owlPenalty', false,
    'itemUsed', false,
    'itemBuff', NULL,
    'lapidaMaxHp', NULL,
    'lapidaHp', NULL,
    'poisonTurns', 0,
    'message', p_initial_message
  );

  IF v_battle->>'status' = 'active' THEN
    IF v_effect_type = 'opening_damage' THEN
      v_opening_damage := greatest(0, (p_enemy->'effect'->>'amount')::integer);
      v_hp := greatest(0, v_hp - v_opening_damage);
      v_hero := pg_catalog.jsonb_set(v_hero, '{hp}', pg_catalog.to_jsonb(v_hp), true);
      v_battle := pg_catalog.jsonb_set(v_battle, '{heroHp}', pg_catalog.to_jsonb(v_hp), true);
      v_battle := pg_catalog.jsonb_set(v_battle, '{message}',
        pg_catalog.to_jsonb((p_enemy->>'name') || ' te quita ' || v_opening_damage || ' HP al comenzar. ¡Neo ataca primero!'), true);
      IF v_hp = 0 THEN
        v_battle := pg_catalog.jsonb_set(v_battle, '{status}', '"lost"'::jsonb, true);
        v_battle := pg_catalog.jsonb_set(v_battle, '{reason}', '"hp"'::jsonb, true);
      END IF;
    ELSIF v_effect_type = 'opening_sloth'
      AND pg_catalog.random() < (p_enemy->'effect'->>'chance')::double precision THEN
      v_battle := pg_catalog.jsonb_set(v_battle, '{slothAttacks}', p_enemy->'effect'->'attacks', true);
      v_battle := pg_catalog.jsonb_set(v_battle, '{message}',
        pg_catalog.to_jsonb('¡' || (p_enemy->>'name') || ' contagia su pereza! Tus próximos '
          || (p_enemy->'effect'->>'attacks') || ' ataques hacen '
          || (p_enemy->'effect'->>'amount') || ' puntos menos de daño.'), true);
    ELSIF v_effect_type = 'half_hp' THEN
      v_lapida_hp := pg_catalog.floor(v_hp::numeric / 2)::integer;
      v_battle := pg_catalog.jsonb_set(v_battle, '{lapidaMaxHp}', pg_catalog.to_jsonb(v_lapida_hp), true);
      v_battle := pg_catalog.jsonb_set(v_battle, '{lapidaHp}', pg_catalog.to_jsonb(v_lapida_hp), true);
      v_battle := pg_catalog.jsonb_set(v_battle, '{message}',
        pg_catalog.to_jsonb('¡Lápida Llorona sella tu energía! Peleas con ' || v_lapida_hp || ' HP disponibles; el resto queda protegido.'), true);
      IF v_lapida_hp = 0 THEN
        v_battle := pg_catalog.jsonb_set(v_battle, '{status}', '"lost"'::jsonb, true);
        v_battle := pg_catalog.jsonb_set(v_battle, '{reason}',
          CASE WHEN v_hp > 0 THEN '"lapida"'::jsonb ELSE '"hp"'::jsonb END, true);
      END IF;
    END IF;
  END IF;

  v_battle := pg_catalog.jsonb_set(v_battle, '{openingApplied}', 'true'::jsonb, true);
  v_data := pg_catalog.jsonb_set(v_data, '{hero}', v_hero, true);
  RETURN pg_catalog.jsonb_build_object('data', v_data, 'battle', v_battle);
END
$$;

CREATE FUNCTION private._dm_update_hero(
  p_game_state_id text,
  p_hp integer,
  p_max_hp integer,
  p_atk integer,
  p_xp integer,
  p_expected_revision integer,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
  v_data jsonb;
  v_hero jsonb;
  v_pointer jsonb;
  v_battle jsonb;
  v_enemy jsonb;
  v_payload jsonb;
  v_response jsonb;
  v_encounter_id text;
  v_expires_at bigint;
BEGIN
  IF p_hp IS NULL OR p_max_hp IS NULL OR p_atk IS NULL OR p_xp IS NULL
     OR p_hp < 0 OR p_max_hp < 1 OR p_hp > p_max_hp
     OR p_max_hp > 10000 OR p_atk < 0 OR p_atk > 10000 OR p_xp < 0 THEN
    RAISE EXCEPTION 'Las estadísticas solicitadas no son válidas.' USING ERRCODE = '22023';
  END IF;

  v_data := private._lock_state(p_game_state_id, 'dm');
  v_payload := pg_catalog.jsonb_build_object(
    'hp', p_hp, 'maxHp', p_max_hp, 'atk', p_atk, 'xp', p_xp,
    'expectedRevision', p_expected_revision
  );
  v_response := private._prior_response(p_game_state_id, 'dm_update_hero', p_request_id, v_payload);
  IF v_response IS NOT NULL THEN RETURN v_response; END IF;
  PERFORM private._check_revision(v_data, p_expected_revision);

  v_hero := v_data->'hero';
  v_hero := pg_catalog.jsonb_set(v_hero, '{hp}', pg_catalog.to_jsonb(p_hp), true);
  v_hero := pg_catalog.jsonb_set(v_hero, '{maxHp}', pg_catalog.to_jsonb(p_max_hp), true);
  v_hero := pg_catalog.jsonb_set(v_hero, '{atk}', pg_catalog.to_jsonb(p_atk), true);
  v_hero := pg_catalog.jsonb_set(v_hero, '{xp}', pg_catalog.to_jsonb(p_xp), true);
  v_data := pg_catalog.jsonb_set(v_data, '{hero}', v_hero, true);

  v_pointer := v_data->'currentEncounter';
  IF pg_catalog.jsonb_typeof(v_pointer) = 'object' THEN
    v_encounter_id := v_pointer->>'encounterId';
    v_battle := v_data->'battles'->v_encounter_id;
    v_enemy := private._battle_enemy(v_battle);
    IF pg_catalog.jsonb_typeof(v_battle) = 'object'
       AND v_battle->>'encounterId' = v_encounter_id
       AND v_enemy IS NOT NULL THEN
      v_expires_at := (v_battle->>'expiresAt')::bigint;
      IF v_battle->>'status' = 'active' AND v_expires_at <=
          pg_catalog.floor(extract(epoch FROM pg_catalog.clock_timestamp()) * 1000)::bigint THEN
        v_battle := pg_catalog.jsonb_set(v_battle, '{status}', '"lost"'::jsonb, true);
        v_battle := pg_catalog.jsonb_set(v_battle, '{reason}', '"time"'::jsonb, true);
        v_battle := pg_catalog.jsonb_set(v_battle, '{message}', pg_catalog.to_jsonb('El encuentro venció.'::text), true);
      ELSIF v_battle->>'status' = 'active' THEN
        v_battle := pg_catalog.jsonb_set(v_battle, '{heroHp}', pg_catalog.to_jsonb(p_hp), true);
        IF p_hp = 0 THEN
          v_battle := pg_catalog.jsonb_set(v_battle, '{status}', '"lost"'::jsonb, true);
          v_battle := pg_catalog.jsonb_set(v_battle, '{reason}', '"hp"'::jsonb, true);
          v_battle := pg_catalog.jsonb_set(v_battle, '{message}', pg_catalog.to_jsonb('Neo ha caído. Esperando a Cherry.'::text), true);
        END IF;
      END IF;

      v_data := private._put_battle(v_data, v_encounter_id, v_battle);
    END IF;
  END IF;

  v_data := private._write_state(p_game_state_id, v_data);
  v_response := private._response(v_data, pg_catalog.jsonb_build_object('updated', true));
  RETURN private._store_response(p_game_state_id, 'dm_update_hero', p_request_id, v_payload, v_response);
END
$$;

CREATE FUNCTION private._dm_grant_item(
  p_game_state_id text,
  p_item_id text,
  p_expected_revision integer,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
  v_data jsonb;
  v_inventory jsonb;
  v_payload jsonb;
  v_response jsonb;
BEGIN
  v_data := private._lock_state(p_game_state_id, 'dm');
  v_payload := pg_catalog.jsonb_build_object('itemId', p_item_id, 'expectedRevision', p_expected_revision);
  v_response := private._prior_response(p_game_state_id, 'dm_grant_item', p_request_id, v_payload);
  IF v_response IS NOT NULL THEN RETURN v_response; END IF;
  PERFORM private._check_revision(v_data, p_expected_revision);

  IF p_item_id IS NULL OR NOT (private._item_catalog() ? p_item_id) THEN
    RAISE EXCEPTION 'El objeto solicitado no existe.' USING ERRCODE = '22023';
  END IF;
  v_inventory := v_data->'inventory';
  IF pg_catalog.jsonb_array_length(v_inventory) >= 15 THEN
    RAISE EXCEPTION 'El inventario ya tiene 15 objetos.' USING ERRCODE = '22023';
  END IF;

  v_data := pg_catalog.jsonb_set(v_data, '{inventory}', v_inventory || pg_catalog.jsonb_build_array(p_item_id), true);
  v_data := private._write_state(p_game_state_id, v_data);
  v_response := private._response(v_data, pg_catalog.jsonb_build_object('granted', p_item_id));
  RETURN private._store_response(p_game_state_id, 'dm_grant_item', p_request_id, v_payload, v_response);
END
$$;

CREATE FUNCTION private._dm_remove_item(
  p_game_state_id text,
  p_slot integer,
  p_expected_revision integer,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
  v_data jsonb;
  v_inventory jsonb;
  v_item_id text;
  v_payload jsonb;
  v_response jsonb;
BEGIN
  v_data := private._lock_state(p_game_state_id, 'dm');
  v_payload := pg_catalog.jsonb_build_object('slot', p_slot, 'expectedRevision', p_expected_revision);
  v_response := private._prior_response(p_game_state_id, 'dm_remove_item', p_request_id, v_payload);
  IF v_response IS NOT NULL THEN RETURN v_response; END IF;
  PERFORM private._check_revision(v_data, p_expected_revision);

  v_inventory := v_data->'inventory';
  IF p_slot IS NULL OR p_slot < 0 OR p_slot >= pg_catalog.jsonb_array_length(v_inventory) THEN
    RAISE EXCEPTION 'La posición del objeto no existe.' USING ERRCODE = '22023';
  END IF;
  v_item_id := v_inventory->>p_slot;
  SELECT coalesce(pg_catalog.jsonb_agg(x.value ORDER BY x.ordinality), '[]'::jsonb)
  INTO v_inventory
  FROM pg_catalog.jsonb_array_elements(v_data->'inventory') WITH ORDINALITY AS x(value, ordinality)
  WHERE x.ordinality <> p_slot + 1;

  v_data := pg_catalog.jsonb_set(v_data, '{inventory}', v_inventory, true);
  v_data := private._write_state(p_game_state_id, v_data);
  v_response := private._response(v_data, pg_catalog.jsonb_build_object('removed', v_item_id, 'slot', p_slot));
  RETURN private._store_response(p_game_state_id, 'dm_remove_item', p_request_id, v_payload, v_response);
END
$$;

CREATE FUNCTION private._dm_activate_encounter(
  p_game_state_id text,
  p_enemy_id text,
  p_dm_message text,
  p_expected_revision integer,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
  v_data jsonb;
  v_battles jsonb;
  v_pointer jsonb;
  v_old_battle jsonb;
  v_enemy jsonb;
  v_started jsonb;
  v_encounter_id uuid := pg_catalog.gen_random_uuid();
  v_now bigint := pg_catalog.floor(extract(epoch FROM pg_catalog.clock_timestamp()) * 1000)::bigint;
  v_message text := coalesce(p_dm_message, '');
  v_payload jsonb;
  v_response jsonb;
  v_new_expires bigint;
BEGIN
  v_data := private._lock_state(p_game_state_id, 'dm');
  v_payload := pg_catalog.jsonb_build_object(
    'enemyId', p_enemy_id, 'dmMessage', v_message, 'expectedRevision', p_expected_revision
  );
  v_response := private._prior_response(p_game_state_id, 'dm_activate_encounter', p_request_id, v_payload);
  IF v_response IS NOT NULL THEN RETURN v_response; END IF;
  PERFORM private._check_revision(v_data, p_expected_revision);

  IF pg_catalog.length(v_message) > 500 THEN
    RAISE EXCEPTION 'El mensaje del encuentro supera 500 caracteres.' USING ERRCODE = '22023';
  END IF;
  v_enemy := private._enemy(p_enemy_id);
  IF v_enemy IS NULL OR pg_catalog.jsonb_typeof(v_enemy->'hp') IS DISTINCT FROM 'number'
     OR pg_catalog.jsonb_typeof(v_enemy->'atk') IS DISTINCT FROM 'number'
     OR (v_enemy->>'hp')::integer <= 0 OR (v_enemy->>'atk')::integer < 0 THEN
    RAISE EXCEPTION 'Este enemigo no está disponible para combate.' USING ERRCODE = '22023';
  END IF;

  v_pointer := v_data->'currentEncounter';
  v_battles := v_data->'battles';
  IF pg_catalog.jsonb_typeof(v_pointer) = 'object' THEN
    v_old_battle := v_battles->(v_pointer->>'encounterId');
    IF pg_catalog.jsonb_typeof(v_old_battle) = 'object'
       AND v_old_battle->>'status' = 'active' THEN
      v_old_battle := pg_catalog.jsonb_set(v_old_battle, '{status}', '"lost"'::jsonb, true);
      v_old_battle := pg_catalog.jsonb_set(v_old_battle, '{reason}', '"replaced"'::jsonb, true);
      v_old_battle := pg_catalog.jsonb_set(v_old_battle, '{message}', pg_catalog.to_jsonb('Cherry reemplazó este encuentro.'::text), true);
      v_data := private._put_battle(v_data, v_pointer->>'encounterId', v_old_battle);
    END IF;
  END IF;

  v_new_expires := v_now + 86400000;
  v_started := private._start_battle(
    v_data, v_enemy, v_encounter_id, v_now, v_new_expires,
    '¡' || (v_enemy->>'name') || ' te desafía! Neo ataca primero.'
  );
  v_data := v_started->'data';
  v_data := private._put_battle(v_data, v_encounter_id::text, v_started->'battle');
  v_data := pg_catalog.jsonb_set(v_data, '{currentEncounter}', pg_catalog.jsonb_build_object(
    'enemyId', p_enemy_id,
    'encounterId', v_encounter_id::text,
    'startedAt', v_now,
    'expiresAt', v_new_expires,
    'dmMessage', v_message
  ), true);
  v_data := private._write_state(p_game_state_id, v_data);
  v_response := private._response(v_data, pg_catalog.jsonb_build_object('activated', true, 'encounterId', v_encounter_id));
  RETURN private._store_response(p_game_state_id, 'dm_activate_encounter', p_request_id, v_payload, v_response);
END
$$;

CREATE FUNCTION private._player_combat_turn(
  p_game_state_id text,
  p_encounter_id uuid,
  p_expected_revision integer,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
  v_data jsonb;
  v_pointer jsonb;
  v_battle jsonb;
  v_enemy jsonb;
  v_effect jsonb;
  v_hero jsonb;
  v_item_buff jsonb;
  v_payload jsonb;
  v_response jsonb;
  v_encounter_id text := p_encounter_id::text;
  v_now bigint := pg_catalog.floor(extract(epoch FROM pg_catalog.clock_timestamp()) * 1000)::bigint;
  v_hero_hp integer;
  v_hero_xp integer;
  v_enemy_hp integer;
  v_enemy_max_hp integer;
  v_lapida_hp integer;
  v_round integer;
  v_neo_roll integer;
  v_base_neo_roll integer;
  v_roll_bonus integer := 0;
  v_item_bonus integer := 0;
  v_base_atk integer;
  v_effective_atk integer;
  v_base_damage integer := 0;
  v_confused_damage integer := 0;
  v_neo_damage integer := 0;
  v_sloth_penalty integer := 0;
  v_owl_penalty integer := 0;
  v_damage_bonus integer := 0;
  v_enemy_roll integer;
  v_enemy_damage integer := 0;
  v_applied_damage integer;
  v_thorn_damage integer := 0;
  v_reflect_damage integer := 0;
  v_extra_damage integer := 0;
  v_judgment_damage integer := 0;
  v_poison_amount integer := 0;
  v_poison_turns integer := 0;
  v_drain integer := 0;
  v_xp_theft integer := 0;
  v_armor integer;
  v_blocked boolean := false;
  v_confused boolean := false;
  v_was_rooted boolean := false;
  v_triangle_blocked boolean := false;
  v_cannot_attack boolean := false;
  v_defeated boolean := false;
  v_message text;
  v_status text;
BEGIN
  v_data := private._lock_state(p_game_state_id, 'player');
  v_payload := pg_catalog.jsonb_build_object(
    'encounterId', v_encounter_id, 'expectedRevision', p_expected_revision
  );
  v_response := private._prior_response(p_game_state_id, 'player_combat_turn', p_request_id, v_payload);
  IF v_response IS NOT NULL THEN RETURN v_response; END IF;
  PERFORM private._check_revision(v_data, p_expected_revision);

  v_pointer := v_data->'currentEncounter';
  IF pg_catalog.jsonb_typeof(v_pointer) IS DISTINCT FROM 'object'
     OR v_pointer->>'encounterId' IS DISTINCT FROM v_encounter_id THEN
    RAISE EXCEPTION 'Este encuentro ya no está activo.' USING ERRCODE = '22023';
  END IF;
  v_battle := v_data->'battles'->v_encounter_id;
  IF pg_catalog.jsonb_typeof(v_battle) IS DISTINCT FROM 'object'
     OR v_battle->>'encounterId' IS DISTINCT FROM v_encounter_id
     OR v_battle->>'enemyId' IS DISTINCT FROM v_pointer->>'enemyId' THEN
    RAISE EXCEPTION 'No se encontró el estado íntegro de esta batalla.' USING ERRCODE = '22023';
  END IF;
  v_enemy := private._battle_enemy(v_battle);
  IF v_enemy IS NULL THEN
    RAISE EXCEPTION 'El enemigo de esta batalla no está disponible.' USING ERRCODE = '22023';
  END IF;

  IF v_battle->>'status' = 'active' AND (v_battle->>'expiresAt')::bigint <= v_now THEN
    v_battle := pg_catalog.jsonb_set(v_battle, '{status}', '"lost"'::jsonb, true);
    v_battle := pg_catalog.jsonb_set(v_battle, '{reason}', '"time"'::jsonb, true);
    v_battle := pg_catalog.jsonb_set(v_battle, '{message}', pg_catalog.to_jsonb('Se acabaron las 24 horas; el enemigo escapó.'::text), true);
    v_data := private._put_battle(v_data, v_encounter_id, v_battle);
    v_data := private._write_state(p_game_state_id, v_data);
    v_response := private._response(v_data, pg_catalog.jsonb_build_object('expired', true, 'status', 'lost'));
    RETURN private._store_response(p_game_state_id, 'player_combat_turn', p_request_id, v_payload, v_response);
  END IF;
  IF v_battle->>'status' IS DISTINCT FROM 'active' THEN
    RAISE EXCEPTION 'La batalla no está activa.' USING ERRCODE = '22023';
  END IF;

  v_hero := v_data->'hero';
  v_hero_hp := (v_hero->>'hp')::integer;
  v_hero_xp := (v_hero->>'xp')::integer;
  v_enemy_hp := (v_battle->>'enemyHp')::integer;
  v_enemy_max_hp := (v_enemy->>'hp')::integer;
  v_round := (v_battle->>'round')::integer;
  v_effect := coalesce(v_enemy->'effect', '{}'::jsonb);
  v_item_buff := v_battle->'itemBuff';
  v_lapida_hp := CASE WHEN v_effect->>'type' = 'half_hp'
    THEN coalesce((v_battle->>'lapidaHp')::integer, 0) ELSE 0 END;
  v_armor := coalesce((v_enemy->>'armor')::integer, 0);

  IF v_hero_hp <= 0 OR (v_effect->>'type' = 'half_hp' AND v_lapida_hp <= 0) THEN
    v_battle := pg_catalog.jsonb_set(v_battle, '{status}', '"lost"'::jsonb, true);
    v_battle := pg_catalog.jsonb_set(v_battle, '{reason}',
      CASE WHEN v_effect->>'type' = 'half_hp' AND v_hero_hp > 0 THEN '"lapida"'::jsonb ELSE '"hp"'::jsonb END, true);
    v_battle := pg_catalog.jsonb_set(v_battle, '{heroHp}', pg_catalog.to_jsonb(v_hero_hp), true);
    v_battle := pg_catalog.jsonb_set(v_battle, '{message}', pg_catalog.to_jsonb('Neo ha caído.'::text), true);
    v_data := private._put_battle(v_data, v_encounter_id, v_battle);
    v_data := private._write_state(p_game_state_id, v_data);
    v_response := private._response(v_data, pg_catalog.jsonb_build_object('status', 'lost'));
    RETURN private._store_response(p_game_state_id, 'player_combat_turn', p_request_id, v_payload, v_response);
  END IF;

  v_poison_turns := coalesce((v_battle->>'poisonTurns')::integer, 0);
  IF v_effect->>'type' = 'poison' AND v_poison_turns > 0 THEN
    v_poison_amount := greatest(0, (v_effect->>'amount')::integer);
    v_applied_damage := CASE WHEN v_effect->>'type' = 'half_hp'
      THEN least(v_poison_amount, greatest(0, v_lapida_hp)) ELSE v_poison_amount END;
    v_hero_hp := greatest(0, v_hero_hp - v_applied_damage);
    IF v_effect->>'type' = 'half_hp' THEN v_lapida_hp := greatest(0, v_lapida_hp - v_applied_damage); END IF;
    v_poison_turns := v_poison_turns - 1;
    v_battle := pg_catalog.jsonb_set(v_battle, '{poisonTurns}', pg_catalog.to_jsonb(v_poison_turns), true);
    v_defeated := coalesce(
      v_hero_hp <= 0 OR (v_effect->>'type' = 'half_hp' AND v_lapida_hp <= 0),
      false
    );
    IF v_defeated THEN
      v_battle := pg_catalog.jsonb_set(v_battle, '{status}', '"lost"'::jsonb, true);
      v_battle := pg_catalog.jsonb_set(v_battle, '{reason}',
        CASE WHEN v_effect->>'type' = 'half_hp' AND v_hero_hp > 0 THEN '"lapida"'::jsonb ELSE '"hp"'::jsonb END, true);
      v_battle := pg_catalog.jsonb_set(v_battle, '{heroHp}', pg_catalog.to_jsonb(v_hero_hp), true);
      IF v_effect->>'type' = 'half_hp' THEN v_battle := pg_catalog.jsonb_set(v_battle, '{lapidaHp}', pg_catalog.to_jsonb(v_lapida_hp), true); END IF;
      v_battle := pg_catalog.jsonb_set(v_battle, '{message}', pg_catalog.to_jsonb('El veneno derrota a Neo antes de su ataque.'::text), true);
      v_hero := pg_catalog.jsonb_set(v_hero, '{hp}', pg_catalog.to_jsonb(v_hero_hp), true);
      v_data := pg_catalog.jsonb_set(v_data, '{hero}', v_hero, true);
      v_data := private._put_battle(v_data, v_encounter_id, v_battle);
      v_data := private._write_state(p_game_state_id, v_data);
      v_response := private._response(v_data, pg_catalog.jsonb_build_object('status', 'lost', 'poisonDamage', v_applied_damage));
      RETURN private._store_response(p_game_state_id, 'player_combat_turn', p_request_id, v_payload, v_response);
    END IF;
  END IF;

  v_was_rooted := coalesce((v_battle->>'rooted')::boolean, false);
  v_battle := pg_catalog.jsonb_set(v_battle, '{rooted}', 'false'::jsonb, true);
  v_triangle_blocked := coalesce(v_effect->>'type' = 'first_turn_block' AND v_round = 0, false);
  v_cannot_attack := v_was_rooted OR v_triangle_blocked;
  IF NOT v_cannot_attack THEN
    v_base_neo_roll := pg_catalog.floor(pg_catalog.random() * 20)::integer + 1;
    IF v_item_buff->>'kind' = 'roll_bonus' THEN
      v_roll_bonus := greatest(0, (v_item_buff->>'amount')::integer);
    END IF;
    v_neo_roll := least(20, v_base_neo_roll + v_roll_bonus);
    IF v_roll_bonus > 0 THEN
      v_battle := pg_catalog.jsonb_set(v_battle, '{itemBuff}', 'null'::jsonb, true);
      v_item_buff := 'null'::jsonb;
    END IF;
    v_blocked := coalesce(v_effect->>'type' = 'roll_immunity'
      AND v_neo_roll <= (v_effect->>'threshold')::integer, false);
    v_confused := coalesce(NOT v_blocked
      AND v_effect->>'type' = 'confusion'
      AND pg_catalog.random() < (v_effect->>'chance')::double precision, false);
  END IF;

  IF v_item_buff->>'kind' = 'atk_override' THEN
    v_base_atk := (v_item_buff->>'amount')::integer;
  ELSE
    v_base_atk := (v_hero->>'atk')::integer;
  END IF;
  IF v_item_buff->>'kind' = 'atk_battle'
     OR (v_item_buff->>'kind' = 'atk_first' AND v_round = 0) THEN
    v_item_bonus := coalesce((v_item_buff->>'amount')::integer, 0);
  END IF;
  IF v_effect->>'type' = 'fists_only' THEN
    v_effective_atk := (v_effect->>'atk')::integer;
  ELSE
    v_effective_atk := greatest(0, v_base_atk + v_item_bonus
      - CASE WHEN v_effect->>'type' = 'underwater_atk' THEN (v_effect->>'amount')::integer ELSE 0 END);
  END IF;
  IF NOT v_cannot_attack AND NOT v_blocked THEN
    v_base_damage := greatest(1,
      pg_catalog.floor(v_neo_roll::numeric / 2)::integer
      + pg_catalog.floor(v_effective_atk::numeric / 5)::integer - v_armor);
  END IF;

  IF NOT v_cannot_attack AND coalesce((v_battle->>'slothAttacks')::integer, 0) > 0
     AND v_effect->>'type' = 'opening_sloth' THEN
    v_sloth_penalty := greatest(0, (v_effect->>'amount')::integer);
    v_battle := pg_catalog.jsonb_set(v_battle, '{slothAttacks}',
      pg_catalog.to_jsonb(greatest(0, (v_battle->>'slothAttacks')::integer - 1)), true);
  END IF;
  IF NOT v_cannot_attack AND coalesce((v_battle->>'owlPenalty')::boolean, false)
     AND v_effect->>'type' = 'owl_foresight' THEN
    v_owl_penalty := greatest(0, (v_effect->>'amount')::integer);
  END IF;
  IF NOT v_cannot_attack THEN
    v_battle := pg_catalog.jsonb_set(v_battle, '{owlPenalty}', 'false'::jsonb, true);
  END IF;
  v_confused_damage := CASE WHEN v_confused
    THEN greatest(1, pg_catalog.floor(v_base_damage::numeric / 2)::integer)
    ELSE v_base_damage END;
  IF v_item_buff->>'kind' = 'damage_bonus' THEN
    v_damage_bonus := greatest(0, (v_item_buff->>'amount')::integer);
  END IF;
  IF NOT v_cannot_attack AND NOT v_blocked THEN
    v_neo_damage := greatest(0, v_confused_damage - v_sloth_penalty - v_owl_penalty) + v_damage_bonus;
  END IF;

  v_enemy_hp := greatest(0, v_enemy_hp - v_neo_damage);
  v_round := v_round + 1;
  IF v_neo_damage > 0 AND v_effect->>'type' = 'thorns'
     AND pg_catalog.random() < (v_effect->>'chance')::double precision THEN
    v_thorn_damage := greatest(0, (v_effect->>'amount')::integer);
    v_applied_damage := CASE WHEN v_effect->>'type' = 'half_hp'
      THEN least(v_thorn_damage, greatest(0, v_lapida_hp)) ELSE v_thorn_damage END;
    v_hero_hp := greatest(0, v_hero_hp - v_applied_damage);
    IF v_effect->>'type' = 'half_hp' THEN v_lapida_hp := greatest(0, v_lapida_hp - v_applied_damage); END IF;
  END IF;
  IF v_neo_damage > 0 AND v_effect->>'type' = 'damage_reflect'
     AND pg_catalog.random() < (v_effect->>'chance')::double precision THEN
    v_reflect_damage := pg_catalog.ceil(v_neo_damage * (v_effect->>'ratio')::numeric)::integer;
    v_applied_damage := CASE WHEN v_effect->>'type' = 'half_hp'
      THEN least(v_reflect_damage, greatest(0, v_lapida_hp)) ELSE v_reflect_damage END;
    v_hero_hp := greatest(0, v_hero_hp - v_applied_damage);
    IF v_effect->>'type' = 'half_hp' THEN v_lapida_hp := greatest(0, v_lapida_hp - v_applied_damage); END IF;
  END IF;

  v_defeated := coalesce(
    v_hero_hp <= 0 OR (v_effect->>'type' = 'half_hp' AND v_lapida_hp <= 0),
    false
  );
  IF v_defeated THEN
    v_battle := pg_catalog.jsonb_set(v_battle, '{status}', '"lost"'::jsonb, true);
    v_battle := pg_catalog.jsonb_set(v_battle, '{reason}',
      CASE WHEN v_effect->>'type' = 'half_hp' AND v_hero_hp > 0 THEN '"lapida"'::jsonb ELSE '"hp"'::jsonb END, true);
  ELSIF v_enemy_hp = 0 THEN
    v_battle := pg_catalog.jsonb_set(v_battle, '{status}', '"won"'::jsonb, true);
  ELSE
    v_enemy_roll := pg_catalog.floor(pg_catalog.random() * 20)::integer + 1;
    v_enemy_damage := greatest(1,
      pg_catalog.floor(v_enemy_roll::numeric / 4)::integer
      + greatest(1, pg_catalog.floor(((v_enemy->>'atk')::numeric * 3) / 8)::integer));
    v_applied_damage := CASE WHEN v_effect->>'type' = 'half_hp'
      THEN least(v_enemy_damage, greatest(0, v_lapida_hp)) ELSE v_enemy_damage END;
    v_hero_hp := greatest(0, v_hero_hp - v_applied_damage);
    IF v_effect->>'type' = 'half_hp' THEN v_lapida_hp := greatest(0, v_lapida_hp - v_applied_damage); END IF;

    IF v_effect->>'type' = 'extra_hit'
       AND pg_catalog.random() < (v_effect->>'chance')::double precision THEN
      v_extra_damage := greatest(0, (v_effect->>'amount')::integer);
      v_applied_damage := CASE WHEN v_effect->>'type' = 'half_hp'
        THEN least(v_extra_damage, greatest(0, v_lapida_hp)) ELSE v_extra_damage END;
      v_hero_hp := greatest(0, v_hero_hp - v_applied_damage);
      IF v_effect->>'type' = 'half_hp' THEN v_lapida_hp := greatest(0, v_lapida_hp - v_applied_damage); END IF;
    END IF;
    IF v_effect->>'type' = 'divine_judgment'
       AND pg_catalog.random() < (v_effect->>'chance')::double precision THEN
      v_judgment_damage := greatest(0, (v_effect->>'amount')::integer);
      v_applied_damage := CASE WHEN v_effect->>'type' = 'half_hp'
        THEN least(v_judgment_damage, greatest(0, v_lapida_hp)) ELSE v_judgment_damage END;
      v_hero_hp := greatest(0, v_hero_hp - v_applied_damage);
      IF v_effect->>'type' = 'half_hp' THEN v_lapida_hp := greatest(0, v_lapida_hp - v_applied_damage); END IF;
    END IF;

    v_defeated := coalesce(
      v_hero_hp <= 0 OR (v_effect->>'type' = 'half_hp' AND v_lapida_hp <= 0),
      false
    );
    IF NOT v_defeated AND v_effect->>'type' = 'poison'
       AND pg_catalog.random() < (v_effect->>'chance')::double precision THEN
      v_poison_turns := (v_effect->>'turns')::integer;
    END IF;
    IF v_effect->>'type' = 'life_drain' THEN
      v_drain := least(v_hero_hp, greatest(0, (v_effect->>'amount')::integer));
      v_applied_damage := CASE WHEN v_effect->>'type' = 'half_hp'
        THEN least(v_drain, greatest(0, v_lapida_hp)) ELSE v_drain END;
      v_hero_hp := greatest(0, v_hero_hp - v_applied_damage);
      IF v_effect->>'type' = 'half_hp' THEN v_lapida_hp := greatest(0, v_lapida_hp - v_applied_damage); END IF;
      v_enemy_hp := least(v_enemy_max_hp, v_enemy_hp + v_drain);
    END IF;
    IF v_effect->>'type' = 'steal_xp' THEN
      v_xp_theft := least(greatest(0, v_hero_xp), greatest(0, (v_effect->>'amount')::integer));
      v_hero_xp := v_hero_xp - v_xp_theft;
      v_battle := pg_catalog.jsonb_set(v_battle, '{xpStolen}',
        pg_catalog.to_jsonb(coalesce((v_battle->>'xpStolen')::integer, 0) + v_xp_theft), true);
    END IF;
    IF v_hero_hp > 0 AND NOT v_was_rooted
       AND v_effect->>'type' = 'root_trap'
       AND pg_catalog.random() < (v_effect->>'chance')::double precision THEN
      v_battle := pg_catalog.jsonb_set(v_battle, '{rooted}', 'true'::jsonb, true);
    END IF;
    IF v_hero_hp > 0 AND v_effect->>'type' = 'owl_foresight'
       AND pg_catalog.random() < (v_effect->>'chance')::double precision THEN
      v_battle := pg_catalog.jsonb_set(v_battle, '{owlPenalty}', 'true'::jsonb, true);
    END IF;

    v_defeated := coalesce(
      v_hero_hp <= 0 OR (v_effect->>'type' = 'half_hp' AND v_lapida_hp <= 0),
      false
    );
    IF v_defeated THEN
      v_battle := pg_catalog.jsonb_set(v_battle, '{status}', '"lost"'::jsonb, true);
      v_battle := pg_catalog.jsonb_set(v_battle, '{reason}',
        CASE WHEN v_effect->>'type' = 'half_hp' AND v_hero_hp > 0 THEN '"lapida"'::jsonb ELSE '"hp"'::jsonb END, true);
    END IF;
  END IF;

  v_status := v_battle->>'status';
  v_message := 'Ronda ' || v_round || ': Neo causa ' || v_neo_damage || ' de daño.';
  IF v_was_rooted THEN
    v_message := 'Ronda ' || v_round || ': Neo está atrapado y pierde su ataque.';
  ELSIF v_triangle_blocked THEN
    v_message := 'Ronda ' || v_round || ': Triangulón bloquea el primer ataque de Neo.';
  ELSIF v_blocked THEN
    v_message := 'Ronda ' || v_round || ': el ataque de Neo fue bloqueado.';
  END IF;
  IF v_status = 'won' THEN v_message := v_message || ' ¡Victoria!'; END IF;
  IF v_status = 'lost' THEN v_message := v_message || ' Neo ha caído.'; END IF;

  v_hero := pg_catalog.jsonb_set(v_hero, '{hp}', pg_catalog.to_jsonb(v_hero_hp), true);
  v_hero := pg_catalog.jsonb_set(v_hero, '{xp}', pg_catalog.to_jsonb(v_hero_xp), true);
  v_data := pg_catalog.jsonb_set(v_data, '{hero}', v_hero, true);
  v_battle := pg_catalog.jsonb_set(v_battle, '{enemyHp}', pg_catalog.to_jsonb(v_enemy_hp), true);
  v_battle := pg_catalog.jsonb_set(v_battle, '{heroHp}', pg_catalog.to_jsonb(v_hero_hp), true);
  v_battle := pg_catalog.jsonb_set(v_battle, '{round}', pg_catalog.to_jsonb(v_round), true);
  v_battle := pg_catalog.jsonb_set(v_battle, '{message}', pg_catalog.to_jsonb(v_message), true);
  IF v_effect->>'type' = 'half_hp' THEN
    v_battle := pg_catalog.jsonb_set(v_battle, '{lapidaHp}', pg_catalog.to_jsonb(v_lapida_hp), true);
  END IF;
  IF v_effect->>'type' = 'poison' THEN
    v_battle := pg_catalog.jsonb_set(v_battle, '{poisonTurns}', pg_catalog.to_jsonb(v_poison_turns), true);
  END IF;
  v_data := private._put_battle(v_data, v_encounter_id, v_battle);
  v_data := private._write_state(p_game_state_id, v_data);
  v_response := private._response(v_data, pg_catalog.jsonb_build_object(
    'round', v_round,
    'status', v_status,
    'neoRoll', CASE WHEN v_cannot_attack THEN NULL ELSE v_neo_roll END,
    'enemyRoll', CASE WHEN v_enemy_roll IS NULL THEN NULL ELSE v_enemy_roll END,
    'neoDamage', v_neo_damage,
    'enemyDamage', v_enemy_damage + v_extra_damage + v_judgment_damage,
    'thornsDamage', v_thorn_damage,
    'reflectedDamage', v_reflect_damage,
    'xpStolen', v_xp_theft
  ));
  RETURN private._store_response(p_game_state_id, 'player_combat_turn', p_request_id, v_payload, v_response);
END
$$;

CREATE FUNCTION private._player_use_item(
  p_game_state_id text,
  p_encounter_id uuid,
  p_slot integer,
  p_expected_revision integer,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
  v_data jsonb;
  v_pointer jsonb;
  v_battle jsonb;
  v_enemy jsonb;
  v_hero jsonb;
  v_inventory jsonb;
  v_item jsonb;
  v_item_id text;
  v_kind text;
  v_amount numeric;
  v_hp integer;
  v_max_hp integer;
  v_enemy_hp integer;
  v_encounter_id text := p_encounter_id::text;
  v_now bigint := pg_catalog.floor(extract(epoch FROM pg_catalog.clock_timestamp()) * 1000)::bigint;
  v_payload jsonb;
  v_response jsonb;
  v_message text;
  v_revive_hp integer;
  v_item_used boolean;
BEGIN
  v_data := private._lock_state(p_game_state_id, 'player');
  v_payload := pg_catalog.jsonb_build_object(
    'encounterId', v_encounter_id, 'slot', p_slot, 'expectedRevision', p_expected_revision
  );
  v_response := private._prior_response(p_game_state_id, 'player_use_item', p_request_id, v_payload);
  IF v_response IS NOT NULL THEN RETURN v_response; END IF;
  PERFORM private._check_revision(v_data, p_expected_revision);

  v_pointer := v_data->'currentEncounter';
  IF pg_catalog.jsonb_typeof(v_pointer) IS DISTINCT FROM 'object'
     OR v_pointer->>'encounterId' IS DISTINCT FROM v_encounter_id THEN
    RAISE EXCEPTION 'Este encuentro ya no está activo.' USING ERRCODE = '22023';
  END IF;
  v_battle := v_data->'battles'->v_encounter_id;
  IF pg_catalog.jsonb_typeof(v_battle) IS DISTINCT FROM 'object'
     OR v_battle->>'encounterId' IS DISTINCT FROM v_encounter_id
     OR v_battle->>'enemyId' IS DISTINCT FROM v_pointer->>'enemyId' THEN
    RAISE EXCEPTION 'No se encontró el estado íntegro de esta batalla.' USING ERRCODE = '22023';
  END IF;
  v_enemy := private._battle_enemy(v_battle);
  IF v_enemy IS NULL THEN RAISE EXCEPTION 'El enemigo de esta batalla no está disponible.' USING ERRCODE = '22023'; END IF;

  IF v_battle->>'status' = 'active' AND (v_battle->>'expiresAt')::bigint <= v_now THEN
    v_battle := pg_catalog.jsonb_set(v_battle, '{status}', '"lost"'::jsonb, true);
    v_battle := pg_catalog.jsonb_set(v_battle, '{reason}', '"time"'::jsonb, true);
    v_battle := pg_catalog.jsonb_set(v_battle, '{message}', pg_catalog.to_jsonb('Se acabaron las 24 horas; el enemigo escapó.'::text), true);
    v_data := private._put_battle(v_data, v_encounter_id, v_battle);
    v_data := private._write_state(p_game_state_id, v_data);
    v_response := private._response(v_data, pg_catalog.jsonb_build_object('expired', true, 'status', 'lost'));
    RETURN private._store_response(p_game_state_id, 'player_use_item', p_request_id, v_payload, v_response);
  END IF;
  IF v_battle->>'status' = 'lost' AND v_battle->>'reason' = 'hp'
     AND (v_battle->>'expiresAt')::bigint <= v_now THEN
    v_battle := pg_catalog.jsonb_set(v_battle, '{reason}', '"time"'::jsonb, true);
    v_battle := pg_catalog.jsonb_set(v_battle, '{message}', pg_catalog.to_jsonb('El encuentro venció; no se puede revivir.'::text), true);
    v_data := private._put_battle(v_data, v_encounter_id, v_battle);
    v_data := private._write_state(p_game_state_id, v_data);
    v_response := private._response(v_data, pg_catalog.jsonb_build_object('expired', true, 'status', 'lost'));
    RETURN private._store_response(p_game_state_id, 'player_use_item', p_request_id, v_payload, v_response);
  END IF;

  v_inventory := v_data->'inventory';
  IF p_slot IS NULL OR p_slot < 0 OR p_slot >= pg_catalog.jsonb_array_length(v_inventory) THEN
    RAISE EXCEPTION 'La posición del objeto no existe.' USING ERRCODE = '22023';
  END IF;
  v_item_id := v_inventory->>p_slot;
  v_item := private._item_catalog()->v_item_id;
  IF v_item IS NULL THEN RAISE EXCEPTION 'El objeto no es válido.' USING ERRCODE = '22023'; END IF;
  v_kind := v_item->>'kind';
  v_amount := coalesce((v_item->>'amount')::numeric, 0);
  v_hero := v_data->'hero';
  v_hp := (v_hero->>'hp')::integer;
  v_max_hp := (v_hero->>'maxHp')::integer;
  v_enemy_hp := (v_battle->>'enemyHp')::integer;
  v_item_used := coalesce((v_battle->>'itemUsed')::boolean, false);

  IF v_kind IN ('revive', 'revive_half', 'revive_full') THEN
    IF v_battle->>'status' IS DISTINCT FROM 'lost'
       OR v_battle->>'reason' IS DISTINCT FROM 'hp'
       OR v_hp <> 0 THEN
      RAISE EXCEPTION 'Este objeto solo puede revivir a Neo tras una derrota por 0 HP, mientras Neo permanece en 0 HP.' USING ERRCODE = '22023';
    END IF;
    v_revive_hp := CASE
      WHEN v_kind = 'revive_full' THEN v_max_hp
      WHEN v_kind = 'revive_half' THEN pg_catalog.floor(v_max_hp * v_amount)::integer
      ELSE v_amount::integer
    END;
    v_hp := least(v_max_hp, v_revive_hp);
    v_hero := pg_catalog.jsonb_set(v_hero, '{hp}', pg_catalog.to_jsonb(v_hp), true);
    SELECT coalesce(pg_catalog.jsonb_agg(x.value ORDER BY x.ordinality), '[]'::jsonb)
    INTO v_inventory
    FROM pg_catalog.jsonb_array_elements(v_data->'inventory') WITH ORDINALITY AS x(value, ordinality)
    WHERE x.ordinality <> p_slot + 1;
    v_data := pg_catalog.jsonb_set(v_data, '{hero}', v_hero, true);
    v_data := pg_catalog.jsonb_set(v_data, '{inventory}', v_inventory, true);
    v_data := private._write_state(p_game_state_id, v_data);
    v_response := private._response(v_data, pg_catalog.jsonb_build_object(
      'revived', true, 'itemId', v_item_id, 'hp', v_hp, 'encounterId', v_encounter_id
    ));
    RETURN private._store_response(p_game_state_id, 'player_use_item', p_request_id, v_payload, v_response);
  END IF;

  IF v_battle->>'status' IS DISTINCT FROM 'active' OR v_hp <= 0 OR v_item_used THEN
    RAISE EXCEPTION 'Este objeto no se puede utilizar en este momento.' USING ERRCODE = '22023';
  END IF;
  IF v_kind = 'atk_first' AND (v_battle->>'round')::integer <> 0 THEN
    RAISE EXCEPTION 'Sherma solo puede utilizarse antes del primer turno.' USING ERRCODE = '22023';
  END IF;
  IF v_kind IN ('heal', 'heal_full', 'hp_bonus') AND v_hp >= v_max_hp THEN
    RAISE EXCEPTION 'Neo ya tiene el máximo HP.' USING ERRCODE = '22023';
  END IF;

  v_message := 'Neo utiliza ' || (v_item->>'name') || '.';
  IF v_kind = 'heal' OR v_kind = 'heal_full' OR v_kind = 'hp_bonus' THEN
    v_hp := least(v_max_hp, v_hp + CASE WHEN v_kind = 'heal_full' THEN v_max_hp ELSE v_amount::integer END);
    v_hero := pg_catalog.jsonb_set(v_hero, '{hp}', pg_catalog.to_jsonb(v_hp), true);
    v_data := pg_catalog.jsonb_set(v_data, '{hero}', v_hero, true);
  ELSIF v_kind IN ('atk_battle', 'atk_first', 'atk_override', 'damage_bonus', 'roll_bonus') THEN
    v_battle := pg_catalog.jsonb_set(v_battle, '{itemBuff}', pg_catalog.jsonb_build_object(
      'kind', v_kind, 'amount', v_amount
    ), true);
  ELSIF v_kind = 'damage' OR v_kind = 'instant_kill' THEN
    v_enemy_hp := greatest(0, v_enemy_hp - CASE WHEN v_kind = 'instant_kill' THEN v_enemy_hp ELSE v_amount::integer END);
    v_battle := pg_catalog.jsonb_set(v_battle, '{enemyHp}', pg_catalog.to_jsonb(v_enemy_hp), true);
    IF v_enemy_hp = 0 THEN
      v_battle := pg_catalog.jsonb_set(v_battle, '{status}', '"won"'::jsonb, true);
      v_message := v_message || ' ¡Victoria!';
    END IF;
  ELSIF v_kind = 'escape' THEN
    v_battle := pg_catalog.jsonb_set(v_battle, '{status}', '"lost"'::jsonb, true);
    v_battle := pg_catalog.jsonb_set(v_battle, '{reason}', '"escape"'::jsonb, true);
    v_message := v_message || ' Neo escapó del combate.';
  ELSE
    RAISE EXCEPTION 'El efecto de este objeto no está disponible.' USING ERRCODE = '22023';
  END IF;

  v_battle := pg_catalog.jsonb_set(v_battle, '{itemUsed}', 'true'::jsonb, true);
  v_battle := pg_catalog.jsonb_set(v_battle, '{heroHp}', pg_catalog.to_jsonb(v_hp), true);
  v_battle := pg_catalog.jsonb_set(v_battle, '{message}', pg_catalog.to_jsonb(v_message), true);
  SELECT coalesce(pg_catalog.jsonb_agg(x.value ORDER BY x.ordinality), '[]'::jsonb)
  INTO v_inventory
  FROM pg_catalog.jsonb_array_elements(v_data->'inventory') WITH ORDINALITY AS x(value, ordinality)
  WHERE x.ordinality <> p_slot + 1;
  v_data := pg_catalog.jsonb_set(v_data, '{inventory}', v_inventory, true);
  v_data := private._put_battle(v_data, v_encounter_id, v_battle);
  v_data := private._write_state(p_game_state_id, v_data);
  v_response := private._response(v_data, pg_catalog.jsonb_build_object(
    'used', v_item_id, 'enemyHp', v_enemy_hp, 'heroHp', v_hp, 'status', v_battle->>'status'
  ));
  RETURN private._store_response(p_game_state_id, 'player_use_item', p_request_id, v_payload, v_response);
END
$$;

CREATE FUNCTION private._player_claim_reward(
  p_game_state_id text,
  p_encounter_id uuid,
  p_expected_revision integer,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
  v_data jsonb;
  v_battle jsonb;
  v_enemy jsonb;
  v_hero jsonb;
  v_inventory jsonb;
  v_reward jsonb;
  v_reward_type text;
  v_reward_item text;
  v_xp integer;
  v_encounter_id text := p_encounter_id::text;
  v_payload jsonb;
  v_response jsonb;
  v_item_pool text[] := ARRAY[
    'bola', 'llave', 'totem', 'encendedor', 'ojo', 'maaaake', 'fuego',
    'gatito', 'stirfry', 'miau', 'morision', 'cumbia', 'galleta', 'sherma', 'gusanito'
  ];
BEGIN
  v_data := private._lock_state(p_game_state_id, 'player');
  v_payload := pg_catalog.jsonb_build_object(
    'encounterId', v_encounter_id, 'expectedRevision', p_expected_revision
  );
  v_response := private._prior_response(p_game_state_id, 'player_claim_reward', p_request_id, v_payload);
  IF v_response IS NOT NULL THEN RETURN v_response; END IF;
  PERFORM private._check_revision(v_data, p_expected_revision);

  v_battle := v_data->'battles'->v_encounter_id;
  IF pg_catalog.jsonb_typeof(v_battle) IS DISTINCT FROM 'object'
     OR v_battle->>'encounterId' IS DISTINCT FROM v_encounter_id THEN
    RAISE EXCEPTION 'No se encontró la batalla de la recompensa.' USING ERRCODE = '22023';
  END IF;
  IF coalesce((v_battle->>'claimed')::boolean, false) THEN
    v_response := private._response(v_data, pg_catalog.jsonb_build_object('claimed', true, 'alreadyClaimed', true));
    RETURN private._store_response(p_game_state_id, 'player_claim_reward', p_request_id, v_payload, v_response);
  END IF;
  IF v_battle->>'status' IS DISTINCT FROM 'won' THEN
    RAISE EXCEPTION 'La batalla aún no tiene una recompensa reclamable.' USING ERRCODE = '22023';
  END IF;

  v_enemy := private._battle_enemy(v_battle);
  IF v_enemy IS NULL THEN RAISE EXCEPTION 'No se encontró el enemigo de la recompensa.' USING ERRCODE = '22023'; END IF;
  v_reward := v_enemy->'reward';
  v_reward_type := coalesce(v_reward->>'type', 'xp');
  v_hero := v_data->'hero';
  v_inventory := v_data->'inventory';
  IF v_reward_type = 'xp' THEN
    v_xp := coalesce((v_enemy->>'xp')::integer, 0);
    IF (v_hero->>'xp')::bigint + v_xp > 2147483647 THEN
      RAISE EXCEPTION 'La recompensa excede el límite de XP admitido.' USING ERRCODE = '22023';
    END IF;
    v_hero := pg_catalog.jsonb_set(v_hero, '{xp}', pg_catalog.to_jsonb((v_hero->>'xp')::integer + v_xp), true);
    v_data := pg_catalog.jsonb_set(v_data, '{hero}', v_hero, true);
  ELSIF v_reward_type IN ('extra_life', 'item', 'random_item') THEN
    IF pg_catalog.jsonb_array_length(v_inventory) >= 15 THEN
      RAISE EXCEPTION 'Inventario lleno; libera un espacio para reclamar la recompensa.' USING ERRCODE = '22023';
    END IF;
    v_reward_item := CASE v_reward_type
      WHEN 'extra_life' THEN 'vida_extra'
      WHEN 'item' THEN 'cumbia'
      ELSE v_item_pool[pg_catalog.floor(pg_catalog.random() * pg_catalog.array_length(v_item_pool, 1))::integer + 1]
    END;
    v_inventory := v_inventory || pg_catalog.jsonb_build_array(v_reward_item);
    v_data := pg_catalog.jsonb_set(v_data, '{inventory}', v_inventory, true);
  ELSE
    RAISE EXCEPTION 'La recompensa especial todavía no está implementada.' USING ERRCODE = '22023';
  END IF;

  v_battle := pg_catalog.jsonb_set(v_battle, '{claimed}', 'true'::jsonb, true);
  v_battle := pg_catalog.jsonb_set(v_battle, '{rewardMessage}',
    CASE WHEN v_reward_type = 'xp'
      THEN pg_catalog.to_jsonb('XP total: ' || ((v_hero->>'xp')::integer))
      ELSE pg_catalog.to_jsonb('Obtuviste: ' || (private._item_catalog()->v_reward_item->>'name'))
    END, true);
  v_data := private._put_battle(v_data, v_encounter_id, v_battle);
  v_data := private._write_state(p_game_state_id, v_data);
  v_response := private._response(v_data, pg_catalog.jsonb_build_object(
    'claimed', true, 'rewardType', v_reward_type,
    'itemId', v_reward_item, 'xp', CASE WHEN v_reward_type = 'xp' THEN v_xp ELSE NULL END
  ));
  RETURN private._store_response(p_game_state_id, 'player_claim_reward', p_request_id, v_payload, v_response);
END
$$;

CREATE FUNCTION public.dm_update_hero(
  p_hp integer,
  p_max_hp integer,
  p_atk integer,
  p_xp integer,
  p_expected_revision integer,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
  SELECT private._dm_update_hero('neo_main', $1, $2, $3, $4, $5, $6)
$$;

CREATE FUNCTION public.dm_grant_item(
  p_item_id text,
  p_expected_revision integer,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
  SELECT private._dm_grant_item('neo_main', $1, $2, $3)
$$;

CREATE FUNCTION public.dm_remove_item(
  p_slot integer,
  p_expected_revision integer,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
  SELECT private._dm_remove_item('neo_main', $1, $2, $3)
$$;

CREATE FUNCTION public.dm_activate_encounter(
  p_enemy_id text,
  p_dm_message text,
  p_expected_revision integer,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
  SELECT private._dm_activate_encounter('neo_main', $1, $2, $3, $4)
$$;

CREATE FUNCTION public.player_combat_turn(
  p_encounter_id uuid,
  p_expected_revision integer,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
  SELECT private._player_combat_turn('neo_main', $1, $2, $3)
$$;

CREATE FUNCTION public.player_use_item(
  p_encounter_id uuid,
  p_slot integer,
  p_expected_revision integer,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
  SELECT private._player_use_item('neo_main', $1, $2, $3, $4)
$$;

CREATE FUNCTION public.player_claim_reward(
  p_encounter_id uuid,
  p_expected_revision integer,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
  SELECT private._player_claim_reward('neo_main', $1, $2, $3)
$$;

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA private FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.dm_update_hero(integer, integer, integer, integer, integer, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.dm_grant_item(text, integer, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.dm_remove_item(integer, integer, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.dm_activate_encounter(text, text, integer, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.player_combat_turn(uuid, integer, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.player_use_item(uuid, integer, integer, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.player_claim_reward(uuid, integer, uuid) FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.dm_update_hero(integer, integer, integer, integer, integer, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.dm_grant_item(text, integer, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.dm_remove_item(integer, integer, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.dm_activate_encounter(text, text, integer, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.player_combat_turn(uuid, integer, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.player_use_item(uuid, integer, integer, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.player_claim_reward(uuid, integer, uuid) TO authenticated;

REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER
ON TABLE public.game_state FROM PUBLIC, anon, authenticated;
