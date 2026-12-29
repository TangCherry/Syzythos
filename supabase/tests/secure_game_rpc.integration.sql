-- En Syzythos Test, ejecutar únicamente mediante run-authorized-test.mjs.
-- Para otros proyectos aislados, confirmar el destino en el Dashboard.
-- Todo el trabajo, incluido el schema de wrappers, se revierte al final.
BEGIN;

DO $preflight$
DECLARE
  v_ref text := pg_catalog.current_setting('muscules.isolated_project_ref', true);
BEGIN
  IF v_ref IS NULL OR v_ref !~ '^[a-z]{20}$'
     OR v_ref = 'kooaebewhqljmqzkqrgr' THEN
    RAISE EXCEPTION 'Prueba detenida: identidad aislada invalida.';
  END IF;
  IF pg_catalog.current_database() <> 'postgres' THEN
    RAISE EXCEPTION 'Prueba detenida: base de datos inesperada.';
  END IF;
  IF pg_catalog.to_regclass('muscules_test_meta.project_identity') IS NULL THEN
    RAISE EXCEPTION 'Prueba detenida: falta el marcador de proyecto aislado.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM muscules_test_meta.project_identity
    WHERE singleton IS TRUE AND project_ref = v_ref AND environment = 'test'
  ) THEN
    RAISE EXCEPTION 'Prueba detenida: el marcador no coincide con la identidad confirmada.';
  END IF;
  IF EXISTS (SELECT 1 FROM public.game_state WHERE id = 'neo_main') THEN
    RAISE EXCEPTION 'Prueba detenida: esta base contiene neo_main; use una base de pruebas aislada.';
  END IF;
  IF (SELECT count(*) FROM public.game_state) <> 1
     OR NOT EXISTS (
       SELECT 1 FROM public.game_state
       WHERE id = 'neo_test'
         AND data = '{"schemaVersion":1,"revision":0,"hero":{"hp":9,"maxHp":18,"atk":12,"xp":123,"weapon":"Synthetic Weapon","sign":"Test","levelName":"Test Hero"},"inventory":[],"currentEncounter":null,"battles":{}}'::jsonb
     ) THEN
    RAISE EXCEPTION 'Prueba detenida: no existe exactamente el fixture sintetico inicial.';
  END IF;
END
$preflight$;

CREATE SCHEMA muscules_rpc_test;

CREATE FUNCTION muscules_rpc_test.dm_update_hero(
  p_hp integer, p_max_hp integer, p_atk integer, p_xp integer,
  p_expected_revision integer, p_request_id uuid
)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog
AS $$ SELECT private._dm_update_hero('neo_test', $1, $2, $3, $4, $5, $6) $$;

CREATE FUNCTION muscules_rpc_test.dm_grant_item(
  p_item_id text, p_expected_revision integer, p_request_id uuid
)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog
AS $$ SELECT private._dm_grant_item('neo_test', $1, $2, $3) $$;

CREATE FUNCTION muscules_rpc_test.dm_remove_item(
  p_slot integer, p_expected_revision integer, p_request_id uuid
)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog
AS $$ SELECT private._dm_remove_item('neo_test', $1, $2, $3) $$;

CREATE FUNCTION muscules_rpc_test.dm_activate_encounter(
  p_enemy_id text, p_dm_message text,
  p_expected_revision integer, p_request_id uuid
)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog
AS $$ SELECT private._dm_activate_encounter('neo_test', $1, $2, $3, $4) $$;

CREATE FUNCTION muscules_rpc_test.player_combat_turn(
  p_encounter_id uuid, p_expected_revision integer, p_request_id uuid
)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog
AS $$ SELECT private._player_combat_turn('neo_test', $1, $2, $3) $$;

CREATE FUNCTION muscules_rpc_test.player_use_item(
  p_encounter_id uuid, p_slot integer,
  p_expected_revision integer, p_request_id uuid
)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog
AS $$ SELECT private._player_use_item('neo_test', $1, $2, $3, $4) $$;

CREATE FUNCTION muscules_rpc_test.player_claim_reward(
  p_encounter_id uuid, p_expected_revision integer, p_request_id uuid
)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog
AS $$ SELECT private._player_claim_reward('neo_test', $1, $2, $3) $$;

CREATE FUNCTION muscules_rpc_test.dm_send_challenge(
  p_challenge_id text, p_dm_message text,
  p_expected_revision integer, p_request_id uuid
)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog
AS $$ SELECT private._dm_send_challenge('neo_test', $1, $2, $3, $4) $$;

CREATE FUNCTION muscules_rpc_test.player_respond_challenge(
  p_instance_id uuid, p_response text,
  p_expected_revision integer, p_request_id uuid
)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog
AS $$ SELECT private._player_respond_challenge('neo_test', $1, $2, $3, $4) $$;

CREATE FUNCTION muscules_rpc_test.dm_complete_challenge(
  p_instance_id uuid, p_reward_xp integer,
  p_expected_revision integer, p_request_id uuid
)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog
AS $$ SELECT private._dm_complete_challenge('neo_test', $1, $2, $3, $4) $$;

CREATE FUNCTION muscules_rpc_test.dm_cancel_challenge(
  p_instance_id uuid, p_expected_revision integer, p_request_id uuid
)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog
AS $$ SELECT private._dm_cancel_challenge('neo_test', $1, $2, $3) $$;

CREATE FUNCTION muscules_rpc_test.seed_revive(p_item_id text, p_enemy_id text)
RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
  v_id uuid := pg_catalog.gen_random_uuid();
  v_now bigint := pg_catalog.floor(extract(epoch FROM pg_catalog.clock_timestamp()) * 1000)::bigint;
  v_enemy jsonb := private._enemy(p_enemy_id);
  v_battle jsonb;
  v_data jsonb;
BEGIN
  IF v_enemy IS NULL THEN RAISE EXCEPTION 'Unknown synthetic enemy'; END IF;
  v_battle := pg_catalog.jsonb_build_object(
    'id', 'battle-' || v_id::text, 'encounterId', v_id::text, 'enemyId', p_enemy_id,
    'startedAt', v_now - 3600000, 'expiresAt', v_now + 3600000,
    'enemyHp', (v_enemy->>'hp')::integer, 'heroHp', 0,
    'status', 'lost', 'reason', 'hp', 'round', 3,
    'claimed', false, 'openingApplied', true, 'xpStolen', 0,
    'rooted', false, 'slothAttacks', 0, 'owlPenalty', false,
    'itemUsed', false, 'itemBuff', NULL,
    'lapidaMaxHp', NULL, 'lapidaHp', NULL, 'poisonTurns', 0
  );
  v_data := pg_catalog.jsonb_build_object(
    'schemaVersion', 1, 'revision', 0,
    'hero', pg_catalog.jsonb_build_object(
      'hp', 0, 'maxHp', 30, 'atk', 17, 'xp', 100,
      'weapon', 'Synthetic', 'sign', 'Test', 'levelName', 'Test Hero'
    ),
    'inventory', pg_catalog.jsonb_build_array(p_item_id),
    'currentEncounter', pg_catalog.jsonb_build_object(
      'enemyId', p_enemy_id, 'encounterId', v_id::text,
      'startedAt', v_now - 3600000, 'expiresAt', v_now + 3600000, 'dmMessage', ''
    ),
    'battles', pg_catalog.jsonb_build_object(v_id::text, v_battle)
  );
  UPDATE public.game_state
  SET data = v_data, updated_at = pg_catalog.clock_timestamp()
  WHERE id = 'neo_test';
  IF NOT FOUND THEN RAISE EXCEPTION 'Missing isolated test row neo_test'; END IF;
  RETURN v_id;
END
$$;

CREATE FUNCTION muscules_rpc_test.seed_active_low_hp(p_item_id text)
RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
  v_id uuid := pg_catalog.gen_random_uuid();
  v_now bigint := pg_catalog.floor(extract(epoch FROM pg_catalog.clock_timestamp()) * 1000)::bigint;
  v_enemy jsonb := private._enemy('carrotnero');
  v_battle jsonb;
  v_data jsonb;
BEGIN
  IF v_enemy IS NULL OR NOT (private._item_catalog() ? p_item_id) THEN
    RAISE EXCEPTION 'Unknown synthetic enemy or item';
  END IF;
  v_battle := pg_catalog.jsonb_build_object(
    'id', 'battle-' || v_id::text, 'encounterId', v_id::text,
    'enemyId', 'carrotnero', 'enemySnapshot', v_enemy, 'catalogVersion', 1,
    'startedAt', v_now - 1000, 'expiresAt', v_now + 3600000,
    'enemyHp', (v_enemy->>'hp')::integer, 'heroHp', 1,
    'status', 'active', 'reason', NULL, 'round', 0,
    'claimed', false, 'openingApplied', true, 'xpStolen', 0,
    'rooted', false, 'slothAttacks', 0, 'owlPenalty', false,
    'itemUsed', false, 'itemBuff', NULL,
    'lapidaMaxHp', NULL, 'lapidaHp', NULL, 'poisonTurns', 0
  );
  v_data := pg_catalog.jsonb_build_object(
    'schemaVersion', 1, 'revision', 0,
    'hero', pg_catalog.jsonb_build_object(
      'hp', 1, 'maxHp', 30, 'atk', 0, 'xp', 100,
      'weapon', 'Synthetic', 'sign', 'Test', 'levelName', 'Test Hero'
    ),
    'inventory', pg_catalog.jsonb_build_array(p_item_id),
    'currentEncounter', pg_catalog.jsonb_build_object(
      'enemyId', 'carrotnero', 'encounterId', v_id::text,
      'startedAt', v_now - 1000, 'expiresAt', v_now + 3600000, 'dmMessage', ''
    ),
    'battles', pg_catalog.jsonb_build_object(v_id::text, v_battle)
  );
  UPDATE public.game_state
  SET data = v_data, updated_at = pg_catalog.clock_timestamp()
  WHERE id = 'neo_test';
  IF NOT FOUND THEN RAISE EXCEPTION 'Missing isolated test row neo_test'; END IF;
  RETURN v_id;
END
$$;

CREATE FUNCTION muscules_rpc_test.seed_won(p_enemy_id text)
RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
  v_id uuid := pg_catalog.gen_random_uuid();
  v_now bigint := pg_catalog.floor(extract(epoch FROM pg_catalog.clock_timestamp()) * 1000)::bigint;
  v_enemy jsonb := private._enemy(p_enemy_id);
  v_battle jsonb;
  v_data jsonb;
BEGIN
  IF v_enemy IS NULL THEN RAISE EXCEPTION 'Unknown synthetic enemy'; END IF;
  v_battle := pg_catalog.jsonb_build_object(
    'id', 'battle-' || v_id::text, 'encounterId', v_id::text, 'enemyId', p_enemy_id,
    'startedAt', v_now - 1000, 'expiresAt', v_now + 3600000,
    'enemyHp', 0, 'heroHp', 20, 'status', 'won', 'reason', NULL, 'round', 2,
    'claimed', false, 'openingApplied', true, 'xpStolen', 0,
    'rooted', false, 'slothAttacks', 0, 'owlPenalty', false,
    'itemUsed', false, 'itemBuff', NULL,
    'lapidaMaxHp', NULL, 'lapidaHp', NULL, 'poisonTurns', 0
  );
  v_data := pg_catalog.jsonb_build_object(
    'schemaVersion', 1, 'revision', 0,
    'hero', pg_catalog.jsonb_build_object(
      'hp', 20, 'maxHp', 30, 'atk', 17, 'xp', 100,
      'weapon', 'Synthetic', 'sign', 'Test', 'levelName', 'Test Hero'
    ),
    'inventory', '[]'::jsonb,
    'currentEncounter', pg_catalog.jsonb_build_object(
      'enemyId', p_enemy_id, 'encounterId', v_id::text,
      'startedAt', v_now - 1000, 'expiresAt', v_now + 3600000, 'dmMessage', ''
    ),
    'battles', pg_catalog.jsonb_build_object(v_id::text, v_battle)
  );
  UPDATE public.game_state
  SET data = v_data, updated_at = pg_catalog.clock_timestamp()
  WHERE id = 'neo_test';
  IF NOT FOUND THEN RAISE EXCEPTION 'Missing isolated test row neo_test'; END IF;
  RETURN v_id;
END
$$;

DO $tests$
DECLARE
  v_dm uuid;
  v_player uuid;
  v_dm_count bigint;
  v_player_count bigint;
  v_result jsonb;
  v_first_use jsonb;
  v_first_claim jsonb;
  v_encounter uuid;
  v_replaced_encounter uuid;
  v_request uuid;
  v_revision integer;
  v_hp integer;
  v_expected_hp integer;
  v_item text;
  v_item_index integer;
  v_items text[] := ARRAY['gatito', 'miau', 'vida_extra'];
  v_expected integer[] := ARRAY[10, 15, 30];
  v_battle jsonb;
  v_battle_before jsonb;
  v_pointer_before jsonb;
  v_state jsonb;
  v_modified jsonb;
  v_field text;
  v_case record;
  v_challenge_id uuid;
  v_challenge_before jsonb;
  v_challenge_result jsonb;
  v_challenge_xp integer;
  v_notification_id uuid;
  v_notifications jsonb;
  v_unread_count integer;
BEGIN
  SELECT pg_catalog.count(*) INTO v_dm_count FROM public.game_members WHERE role = 'dm';
  SELECT gm.user_id INTO v_dm
  FROM public.game_members AS gm WHERE gm.role = 'dm' ORDER BY gm.user_id LIMIT 1;
  SELECT pg_catalog.count(*) INTO v_player_count FROM public.game_members WHERE role = 'player';
  SELECT gm.user_id INTO v_player
  FROM public.game_members AS gm WHERE gm.role = 'player' ORDER BY gm.user_id LIMIT 1;
  IF v_dm_count <> 1 OR v_player_count <> 1 OR v_dm IS NULL OR v_player IS NULL THEN
    RAISE EXCEPTION 'La base de pruebas debe tener exactamente un usuario dm y uno player.';
  END IF;

  INSERT INTO public.game_state(id, data, updated_at)
  VALUES (
    'neo_test',
    '{
      "schemaVersion":1,"revision":0,
      "hero":{"hp":30,"maxHp":30,"atk":17,"xp":100,"weapon":"Synthetic","sign":"Test","levelName":"Test Hero"},
      "inventory":["morision"],
      "currentEncounter":null,
      "battles":{}
    }'::jsonb,
    pg_catalog.clock_timestamp()
  )
  ON CONFLICT (id) DO UPDATE
  SET data = EXCLUDED.data, updated_at = EXCLUDED.updated_at;

  IF pg_catalog.has_table_privilege('authenticated', 'public.game_state', 'UPDATE')
     OR pg_catalog.has_table_privilege('authenticated', 'public.game_state', 'INSERT')
     OR pg_catalog.has_table_privilege('authenticated', 'public.game_state', 'DELETE')
     OR pg_catalog.has_table_privilege('anon', 'public.game_state', 'UPDATE')
     OR pg_catalog.has_table_privilege('anon', 'public.game_state', 'INSERT')
     OR pg_catalog.has_table_privilege('anon', 'public.game_state', 'DELETE')
     OR pg_catalog.has_table_privilege('authenticated', 'private.game_notifications', 'SELECT')
     OR pg_catalog.has_table_privilege('authenticated', 'private.game_notifications', 'INSERT')
     OR pg_catalog.has_table_privilege('authenticated', 'private.game_notifications', 'UPDATE')
     OR pg_catalog.has_table_privilege('authenticated', 'private.game_notifications', 'DELETE')
     OR pg_catalog.has_table_privilege('anon', 'private.game_notifications', 'SELECT')
     OR pg_catalog.has_table_privilege('anon', 'private.game_notifications', 'INSERT')
     OR pg_catalog.has_table_privilege('anon', 'private.game_notifications', 'UPDATE')
     OR pg_catalog.has_table_privilege('anon', 'private.game_notifications', 'DELETE')
     OR pg_catalog.has_table_privilege('service_role', 'private.game_notifications', 'SELECT')
     OR pg_catalog.has_table_privilege('service_role', 'private.game_notifications', 'INSERT')
     OR pg_catalog.has_table_privilege('service_role', 'private.game_notifications', 'UPDATE')
     OR pg_catalog.has_table_privilege('service_role', 'private.game_notifications', 'DELETE')
     OR pg_catalog.has_function_privilege(
       'authenticated', 'private._dm_list_notifications(text,integer)', 'EXECUTE'
     )
     OR pg_catalog.has_function_privilege(
       'authenticated', 'private._dm_mark_notification_read(text,uuid)', 'EXECUTE'
     )
     OR pg_catalog.has_function_privilege(
       'authenticated', 'private._dm_mark_all_notifications_read(text)', 'EXECUTE'
     )
     OR pg_catalog.has_function_privilege(
       'authenticated', 'private._dm_send_challenge(text,text,text,integer,uuid)', 'EXECUTE'
     )
     OR pg_catalog.has_function_privilege(
       'authenticated', 'private._player_respond_challenge(text,uuid,text,integer,uuid)', 'EXECUTE'
     )
     OR pg_catalog.has_function_privilege(
       'authenticated', 'private._dm_complete_challenge(text,uuid,integer,integer,uuid)', 'EXECUTE'
     )
     OR pg_catalog.has_function_privilege(
       'authenticated', 'private._dm_cancel_challenge(text,uuid,integer,uuid)', 'EXECUTE'
     )
     OR NOT pg_catalog.has_function_privilege(
       'authenticated', 'public.dm_list_notifications(integer)', 'EXECUTE'
     )
     OR pg_catalog.has_function_privilege(
       'anon', 'public.dm_list_notifications(integer)', 'EXECUTE'
     )
     OR NOT pg_catalog.has_function_privilege(
       'authenticated', 'public.dm_mark_notification_read(uuid)', 'EXECUTE'
     )
     OR pg_catalog.has_function_privilege(
       'anon', 'public.dm_mark_notification_read(uuid)', 'EXECUTE'
     )
     OR NOT pg_catalog.has_function_privilege(
       'authenticated', 'public.dm_mark_all_notifications()', 'EXECUTE'
     )
     OR pg_catalog.has_function_privilege(
       'anon', 'public.dm_mark_all_notifications()', 'EXECUTE'
     )
     OR NOT pg_catalog.has_function_privilege(
       'authenticated', 'public.dm_send_challenge(text,text,integer,uuid)', 'EXECUTE'
     )
     OR pg_catalog.has_function_privilege(
       'anon', 'public.dm_send_challenge(text,text,integer,uuid)', 'EXECUTE'
     )
     OR NOT pg_catalog.has_function_privilege(
       'authenticated', 'public.player_respond_challenge(uuid,text,integer,uuid)', 'EXECUTE'
     )
     OR pg_catalog.has_function_privilege(
       'anon', 'public.player_respond_challenge(uuid,text,integer,uuid)', 'EXECUTE'
     )
     OR NOT pg_catalog.has_function_privilege(
       'authenticated', 'public.dm_complete_challenge(uuid,integer,integer,uuid)', 'EXECUTE'
     )
     OR pg_catalog.has_function_privilege(
       'anon', 'public.dm_complete_challenge(uuid,integer,integer,uuid)', 'EXECUTE'
     )
     OR NOT pg_catalog.has_function_privilege(
       'authenticated', 'public.dm_cancel_challenge(uuid,integer,uuid)', 'EXECUTE'
     )
     OR pg_catalog.has_function_privilege(
       'anon', 'public.dm_cancel_challenge(uuid,integer,uuid)', 'EXECUTE'
     ) THEN
    RAISE EXCEPTION 'Los permisos de estado, Challenges o notificaciones no cumplen la separación de roles.';
  END IF;
  IF NOT EXISTS (
    SELECT 1
    FROM pg_catalog.pg_class AS c
    JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace
    WHERE n.nspname = 'private'
      AND c.relname = 'game_rpc_receipts'
      AND c.relrowsecurity
      AND NOT c.relforcerowsecurity
  ) THEN
    RAISE EXCEPTION 'game_rpc_receipts debe tener RLS habilitado, sin FORCE.';
  END IF;
  IF pg_catalog.has_schema_privilege('authenticated', 'private', 'USAGE')
     OR pg_catalog.has_schema_privilege('anon', 'private', 'USAGE')
     OR pg_catalog.has_table_privilege('authenticated', 'private.game_rpc_receipts', 'SELECT')
     OR pg_catalog.has_table_privilege('authenticated', 'private.game_rpc_receipts', 'INSERT')
     OR pg_catalog.has_table_privilege('authenticated', 'private.game_rpc_receipts', 'UPDATE')
     OR pg_catalog.has_table_privilege('authenticated', 'private.game_rpc_receipts', 'DELETE')
     OR pg_catalog.has_table_privilege('anon', 'private.game_rpc_receipts', 'SELECT')
     OR pg_catalog.has_table_privilege('anon', 'private.game_rpc_receipts', 'INSERT')
     OR pg_catalog.has_table_privilege('anon', 'private.game_rpc_receipts', 'UPDATE')
     OR pg_catalog.has_table_privilege('anon', 'private.game_rpc_receipts', 'DELETE') THEN
    RAISE EXCEPTION 'Los roles de cliente conservan acceso directo a game_rpc_receipts.';
  END IF;

  PERFORM pg_catalog.set_config('request.jwt.claim.sub', v_dm::text, true);
  PERFORM pg_catalog.set_config('request.jwt.claims',
    pg_catalog.jsonb_build_object('sub', v_dm::text, 'role', 'authenticated')::text, true);
  v_result := muscules_rpc_test.dm_activate_encounter(
    'carrotnero', '', 0, '10000000-0000-4000-8000-000000000001'
  );
  v_encounter := (v_result#>>'{result,encounterId}')::uuid;
  v_revision := (v_result->>'revision')::integer;
  IF v_encounter IS NULL OR v_revision IS DISTINCT FROM 1
     OR (v_result#>>'{data,currentEncounter,expiresAt}')::bigint
        - (v_result#>>'{data,currentEncounter,startedAt}')::bigint IS DISTINCT FROM 86400000 THEN
    RAISE EXCEPTION 'Encounter creation/24-hour expiry assertion failed.';
  END IF;

  PERFORM pg_catalog.set_config('request.jwt.claim.sub', v_player::text, true);
  PERFORM pg_catalog.set_config('request.jwt.claims',
    pg_catalog.jsonb_build_object('sub', v_player::text, 'role', 'authenticated')::text, true);
  v_request := '20000000-0000-4000-8000-000000000001';
  v_first_use := muscules_rpc_test.player_use_item(v_encounter, 0, v_revision, v_request);
  v_result := muscules_rpc_test.player_use_item(v_encounter, 0, v_revision, v_request);
  IF v_result IS DISTINCT FROM v_first_use
     OR v_result#>>'{data,inventory}' IS DISTINCT FROM '[]'
     OR v_result#>>ARRAY['data','battles',v_encounter::text,'status'] IS DISTINCT FROM 'won' THEN
    RAISE EXCEPTION 'Same-request retry did not return the same instant-kill result.';
  END IF;
  BEGIN
    PERFORM muscules_rpc_test.player_use_item(v_encounter, 1, v_revision, v_request);
    RAISE EXCEPTION 'A reused request_id with different arguments was accepted.';
  EXCEPTION WHEN SQLSTATE '22023' THEN
    NULL;
  END;

  v_revision := (v_first_use->>'revision')::integer;
  BEGIN
    PERFORM muscules_rpc_test.player_claim_reward(
      v_encounter, v_revision - 1, '25000000-0000-4000-8000-000000000001'
    );
    RAISE EXCEPTION 'A stale state revision was accepted.';
  EXCEPTION WHEN SQLSTATE '40001' THEN
    NULL;
  END;
  v_request := '30000000-0000-4000-8000-000000000001';
  v_battle_before := v_first_use#>ARRAY['data','battles',v_encounter::text];
  v_first_claim := muscules_rpc_test.player_claim_reward(v_encounter, v_revision, v_request);
  v_result := muscules_rpc_test.player_claim_reward(v_encounter, v_revision, v_request);
  v_battle := v_result#>ARRAY['data','battles',v_encounter::text];
  IF v_first_claim IS DISTINCT FROM v_result
     OR (v_result#>>'{data,hero,xp}')::integer IS DISTINCT FROM 130
     OR v_battle->'claimed' IS DISTINCT FROM 'true'::jsonb
     OR v_battle->'encounterId' IS DISTINCT FROM v_battle_before->'encounterId'
     OR v_battle->'enemyId' IS DISTINCT FROM v_battle_before->'enemyId'
     OR v_battle->'status' IS DISTINCT FROM v_battle_before->'status'
     OR v_battle->'reason' IS DISTINCT FROM v_battle_before->'reason' THEN
    RAISE EXCEPTION 'XP reward was not idempotent.';
  END IF;
  v_revision := (v_first_claim->>'revision')::integer;
  v_result := muscules_rpc_test.player_claim_reward(
    v_encounter, v_revision, '30000000-0000-4000-8000-000000000002'
  );
  IF (v_result#>>'{data,hero,xp}')::integer IS DISTINCT FROM 130
     OR coalesce((v_result#>>'{result,alreadyClaimed}')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'A second reward claim duplicated XP.';
  END IF;

  BEGIN
    PERFORM muscules_rpc_test.dm_update_hero(
      20, 30, 17, 100, (v_result->>'revision')::integer,
      '40000000-0000-4000-8000-000000000001'
    );
    RAISE EXCEPTION 'A player was allowed to edit hero statistics.';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;

  PERFORM pg_catalog.set_config('request.jwt.claim.sub', v_dm::text, true);
  PERFORM pg_catalog.set_config('request.jwt.claims',
    pg_catalog.jsonb_build_object('sub', v_dm::text, 'role', 'authenticated')::text, true);
  v_result := muscules_rpc_test.dm_grant_item(
    'gatito', (v_result->>'revision')::integer, '50000000-0000-4000-8000-000000000001'
  );
  IF v_result#>>'{data,inventory,0}' IS DISTINCT FROM 'gatito' THEN
    RAISE EXCEPTION 'DM item grant did not append the object.';
  END IF;

  v_revision := (v_result->>'revision')::integer;
  v_result := muscules_rpc_test.dm_activate_encounter(
    'carrotnero', '', v_revision, 'a1000000-0000-4000-8000-000000000001'
  );
  v_replaced_encounter := (v_result#>>'{result,encounterId}')::uuid;
  v_result := muscules_rpc_test.dm_activate_encounter(
    'carrotnero', '', (v_result->>'revision')::integer,
    'a1000000-0000-4000-8000-000000000002'
  );
  v_encounter := (v_result#>>'{result,encounterId}')::uuid;
  IF v_encounter = v_replaced_encounter
     OR v_result#>>ARRAY['data','battles',v_replaced_encounter::text,'reason'] IS DISTINCT FROM 'replaced'
     OR v_result#>>'{data,currentEncounter,encounterId}' IS DISTINCT FROM v_encounter::text THEN
    RAISE EXCEPTION 'Replacing an encounter overwrote or confused the previous battle.';
  END IF;

  PERFORM pg_catalog.set_config('request.jwt.claim.sub', v_player::text, true);
  PERFORM pg_catalog.set_config('request.jwt.claims',
    pg_catalog.jsonb_build_object('sub', v_player::text, 'role', 'authenticated')::text, true);
  v_revision := (v_result->>'revision')::integer;
  v_state := v_result->'data';
  v_battle := v_state#>ARRAY['battles',v_encounter::text];
  v_battle := pg_catalog.jsonb_set(v_battle, '{expiresAt}',
    pg_catalog.to_jsonb(pg_catalog.floor(extract(epoch FROM pg_catalog.clock_timestamp()) * 1000)::bigint - 1), true);
  v_state := pg_catalog.jsonb_set(v_state, ARRAY['battles',v_encounter::text], v_battle, true);
  v_state := pg_catalog.jsonb_set(v_state, '{currentEncounter,expiresAt}',
    pg_catalog.to_jsonb(pg_catalog.floor(extract(epoch FROM pg_catalog.clock_timestamp()) * 1000)::bigint - 1), true);
  UPDATE public.game_state SET data = v_state WHERE id = 'neo_test';
  v_result := muscules_rpc_test.player_combat_turn(
    v_encounter, v_revision, 'a2000000-0000-4000-8000-000000000001'
  );
  v_battle := v_result#>ARRAY['data','battles',v_encounter::text];
  IF v_result#>>'{result,expired}' IS DISTINCT FROM 'true'
     OR v_battle->>'reason' IS DISTINCT FROM 'time'
     OR (v_battle->>'round')::integer IS DISTINCT FROM 0 THEN
    RAISE EXCEPTION 'An expired encounter accepted a combat turn.';
  END IF;
  BEGIN
    PERFORM muscules_rpc_test.player_combat_turn(
      v_replaced_encounter, (v_result->>'revision')::integer,
      'a2000000-0000-4000-8000-000000000002'
    );
    RAISE EXCEPTION 'The replaced encounter accepted a combat turn.';
  EXCEPTION WHEN SQLSTATE '22023' THEN
    NULL;
  END;

  v_encounter := muscules_rpc_test.seed_active_low_hp('gatito');
  v_result := muscules_rpc_test.player_combat_turn(
    v_encounter, 0, 'a3000000-0000-4000-8000-000000000001'
  );
  v_battle := v_result#>ARRAY['data','battles',v_encounter::text];
  IF v_result#>>'{data,hero,hp}' IS DISTINCT FROM '0'
     OR v_battle->>'status' IS DISTINCT FROM 'lost'
     OR v_battle->>'reason' IS DISTINCT FROM 'hp'
     OR (v_battle->>'round')::integer IS DISTINCT FROM 1
     OR (v_battle->>'enemyHp')::integer <= 0 THEN
    RAISE EXCEPTION 'Reaching 0 HP did not immediately finalize the battle as a loss.';
  END IF;
  v_revision := (v_result->>'revision')::integer;
  v_battle_before := v_battle;
  v_pointer_before := v_result->'data'->'currentEncounter';
  BEGIN
    PERFORM muscules_rpc_test.player_combat_turn(
      v_encounter, v_revision, 'a3000000-0000-4000-8000-000000000002'
    );
    RAISE EXCEPTION 'A defeated battle accepted another combat turn.';
  EXCEPTION WHEN SQLSTATE '22023' THEN
    NULL;
  END;

  v_first_use := muscules_rpc_test.player_use_item(
    v_encounter, 0, v_revision, 'a4000000-0000-4000-8000-000000000001'
  );
  v_battle := v_first_use#>ARRAY['data','battles',v_encounter::text];
  IF v_first_use#>>'{data,hero,hp}' IS DISTINCT FROM '10'
     OR v_first_use#>>'{data,inventory}' IS DISTINCT FROM '[]'
     OR v_battle IS DISTINCT FROM v_battle_before
     OR v_first_use->'data'->'currentEncounter' IS DISTINCT FROM v_pointer_before THEN
    RAISE EXCEPTION 'Gatito did not restore HP while preserving the defeated battle.';
  END IF;
  v_result := muscules_rpc_test.player_use_item(
    v_encounter, 0, v_revision, 'a4000000-0000-4000-8000-000000000001'
  );
  IF v_result IS DISTINCT FROM v_first_use THEN
    RAISE EXCEPTION 'Retrying a successful revive did not return the original response.';
  END IF;
  BEGIN
    PERFORM muscules_rpc_test.player_claim_reward(
      v_encounter, (v_first_use->>'revision')::integer,
      'a4000000-0000-4000-8000-000000000002'
    );
    RAISE EXCEPTION 'Reviving a lost battle allowed a victory reward claim.';
  EXCEPTION WHEN SQLSTATE '22023' THEN
    NULL;
  END;

  v_item_index := 1;
  FOREACH v_item IN ARRAY v_items
  LOOP
    v_encounter := muscules_rpc_test.seed_revive(v_item, 'carrotnero');
    v_expected_hp := v_expected[v_item_index];
    SELECT gs.data#>ARRAY['battles',v_encounter::text],
           gs.data->'currentEncounter'
    INTO v_battle_before, v_pointer_before
    FROM public.game_state AS gs WHERE gs.id = 'neo_test';
    v_result := muscules_rpc_test.player_use_item(
      v_encounter, 0, 0,
      ('60000000-0000-4000-8000-' || pg_catalog.lpad(v_item_index::text, 12, '0'))::uuid
    );
    v_battle := v_result#>ARRAY['data','battles',v_encounter::text];
    IF (v_result#>>'{data,hero,hp}')::integer IS DISTINCT FROM v_expected_hp
       OR v_result#>>'{data,inventory}' IS DISTINCT FROM '[]'
       OR v_battle IS DISTINCT FROM v_battle_before
       OR v_result->'data'->'currentEncounter' IS DISTINCT FROM v_pointer_before THEN
      RAISE EXCEPTION 'Revive effect or defeated battle persistence failed for item %.', v_item;
    END IF;
    v_item_index := v_item_index + 1;
  END LOOP;

  v_encounter := muscules_rpc_test.seed_revive('gatito', 'lapida');
  SELECT gs.data INTO v_state
  FROM public.game_state AS gs WHERE gs.id = 'neo_test';
  v_battle := v_state#>ARRAY['battles',v_encounter::text];
  v_battle := pg_catalog.jsonb_set(v_battle, '{reason}', '"lapida"'::jsonb, true);
  v_state := pg_catalog.jsonb_set(v_state, ARRAY['battles',v_encounter::text], v_battle, true);
  UPDATE public.game_state SET data = v_state WHERE id = 'neo_test';
  SELECT gs.data#>ARRAY['battles',v_encounter::text]
  INTO v_battle_before
  FROM public.game_state AS gs WHERE gs.id = 'neo_test';
  BEGIN
    PERFORM muscules_rpc_test.player_use_item(
      v_encounter, 0, 0, '61000000-0000-4000-8000-000000000001'
    );
    RAISE EXCEPTION 'A revive item was accepted for a Lápida loss.';
  EXCEPTION WHEN SQLSTATE '22023' THEN
    NULL;
  END;
  SELECT gs.data#>ARRAY['battles',v_encounter::text]
  INTO v_battle
  FROM public.game_state AS gs WHERE gs.id = 'neo_test';
  IF v_battle IS DISTINCT FROM v_battle_before
     OR (SELECT data->>'inventory' FROM public.game_state WHERE id = 'neo_test')
        IS DISTINCT FROM '["gatito"]'
     OR (SELECT data#>>'{hero,hp}' FROM public.game_state WHERE id = 'neo_test')
        IS DISTINCT FROM '0' THEN
    RAISE EXCEPTION 'A failed Lápida revive changed HP, inventory, or battle state.';
  END IF;

  v_encounter := muscules_rpc_test.seed_revive('gatito', 'slime');
  UPDATE public.game_state
  SET data = pg_catalog.jsonb_set(data, '{inventory}', '[]'::jsonb, true)
  WHERE id = 'neo_test';
  SELECT gs.data#>ARRAY['battles',v_encounter::text],
         gs.data->'currentEncounter'
  INTO v_battle_before, v_pointer_before
  FROM public.game_state AS gs WHERE gs.id = 'neo_test';
  PERFORM pg_catalog.set_config('request.jwt.claim.sub', v_dm::text, true);
  PERFORM pg_catalog.set_config('request.jwt.claims',
    pg_catalog.jsonb_build_object('sub', v_dm::text, 'role', 'authenticated')::text, true);
  v_result := muscules_rpc_test.dm_update_hero(
    8, 30, 17, 100, 0, '70000000-0000-4000-8000-000000000001'
  );
  v_battle := v_result#>ARRAY['data','battles',v_encounter::text];
  IF v_result#>>'{data,hero,hp}' IS DISTINCT FROM '8'
     OR v_battle IS DISTINCT FROM v_battle_before
     OR v_battle->>'status' IS DISTINCT FROM 'lost'
     OR v_battle->>'reason' IS DISTINCT FROM 'hp'
     OR v_result->'data'->'currentEncounter' IS DISTINCT FROM v_pointer_before THEN
    RAISE EXCEPTION 'Cherry HP edit did not revive Neo while preserving the lost battle.';
  END IF;

  PERFORM pg_catalog.set_config('request.jwt.claim.sub', v_player::text, true);
  PERFORM pg_catalog.set_config('request.jwt.claims',
    pg_catalog.jsonb_build_object('sub', v_player::text, 'role', 'authenticated')::text, true);
  BEGIN
    PERFORM muscules_rpc_test.player_claim_reward(
      v_encounter, (v_result->>'revision')::integer,
      '70000000-0000-4000-8000-000000000002'
    );
    RAISE EXCEPTION 'A DM revival allowed a victory reward claim.';
  EXCEPTION WHEN SQLSTATE '22023' THEN
    NULL;
  END;

  PERFORM pg_catalog.set_config('request.jwt.claim.sub', v_dm::text, true);
  PERFORM pg_catalog.set_config('request.jwt.claims',
    pg_catalog.jsonb_build_object('sub', v_dm::text, 'role', 'authenticated')::text, true);
  v_result := muscules_rpc_test.dm_activate_encounter(
    'carrotnero', '', (v_result->>'revision')::integer,
    '70000000-0000-4000-8000-000000000003'
  );
  v_battle := v_result#>ARRAY['data','battles',v_encounter::text];
  IF v_result#>>'{result,encounterId}' = v_encounter::text
     OR v_battle IS DISTINCT FROM v_battle_before
     OR v_battle->>'status' IS DISTINCT FROM 'lost' THEN
    RAISE EXCEPTION 'The next encounter did not preserve the previous defeated battle.';
  END IF;

  v_state := v_result->'data';
  v_revision := (v_result->>'revision')::integer;
  v_encounter := (v_result#>>'{result,encounterId}')::uuid;
  v_battle := v_state#>ARRAY['battles',v_encounter::text];
  v_state := pg_catalog.jsonb_set(v_state, '{hero,hp}', '15'::jsonb, true);
  v_battle := pg_catalog.jsonb_set(v_battle, '{heroHp}', '15'::jsonb, true);
  v_battle := pg_catalog.jsonb_set(v_battle, '{enemyHp}', '20'::jsonb, true);
  v_battle := pg_catalog.jsonb_set(v_battle, '{round}', '2'::jsonb, true);
  v_state := pg_catalog.jsonb_set(v_state, ARRAY['battles',v_encounter::text], v_battle, true);
  UPDATE public.game_state SET data = v_state WHERE id = 'neo_test';
  v_result := muscules_rpc_test.dm_update_hero(
    12, 30, 17, 100, v_revision, '70000000-0000-4000-8000-000000000004'
  );
  v_battle := v_result#>ARRAY['data','battles',v_encounter::text];
  IF (v_battle->>'round')::integer IS DISTINCT FROM 2
     OR (v_battle->>'enemyHp')::integer IS DISTINCT FROM 20
     OR (v_battle->>'heroHp')::integer IS DISTINCT FROM 12 THEN
    RAISE EXCEPTION 'An ordinary Cherry HP edit reset or corrupted an active battle.';
  END IF;

  PERFORM pg_catalog.set_config('request.jwt.claim.sub', v_player::text, true);
  PERFORM pg_catalog.set_config('request.jwt.claims',
    pg_catalog.jsonb_build_object('sub', v_player::text, 'role', 'authenticated')::text, true);
  v_encounter := muscules_rpc_test.seed_won('lapida');
  SELECT gs.data#>ARRAY['battles',v_encounter::text] INTO v_battle_before
  FROM public.game_state AS gs WHERE gs.id = 'neo_test';
  PERFORM pg_catalog.set_config('request.jwt.claim.sub', v_dm::text, true);
  PERFORM pg_catalog.set_config('request.jwt.claims',
    pg_catalog.jsonb_build_object('sub', v_dm::text, 'role', 'authenticated')::text, true);
  PERFORM muscules_rpc_test.dm_activate_encounter(
    'carrotnero', '', 0, 'b0000000-0000-4000-8000-000000000001'
  );
  PERFORM pg_catalog.set_config('request.jwt.claim.sub', v_player::text, true);
  PERFORM pg_catalog.set_config('request.jwt.claims',
    pg_catalog.jsonb_build_object('sub', v_player::text, 'role', 'authenticated')::text, true);
  v_first_claim := muscules_rpc_test.player_claim_reward(
    v_encounter, 1, '80000000-0000-4000-8000-000000000001'
  );
  v_result := muscules_rpc_test.player_claim_reward(
    v_encounter, 1, '80000000-0000-4000-8000-000000000001'
  );
  v_battle := v_result#>ARRAY['data','battles',v_encounter::text];
  IF v_result IS DISTINCT FROM v_first_claim
     OR v_result#>>'{data,inventory,0}' IS DISTINCT FROM 'vida_extra'
     OR v_battle->'claimed' IS DISTINCT FROM 'true'::jsonb
     OR v_battle->'encounterId' IS DISTINCT FROM v_battle_before->'encounterId'
     OR v_battle->'enemyId' IS DISTINCT FROM v_battle_before->'enemyId'
     OR v_battle->'status' IS DISTINCT FROM v_battle_before->'status'
     OR v_battle->'reason' IS DISTINCT FROM v_battle_before->'reason' THEN
    RAISE EXCEPTION 'Retry duplicated or lost the item reward.';
  END IF;
  v_result := muscules_rpc_test.player_claim_reward(
    v_encounter, 2, '80000000-0000-4000-8000-000000000002'
  );
  IF v_result#>>'{data,inventory}' IS DISTINCT FROM '["vida_extra"]'
     OR coalesce((v_result#>>'{result,alreadyClaimed}')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'A second item reward claim duplicated the object.';
  END IF;

  PERFORM pg_catalog.set_config('request.jwt.claim.sub', v_dm::text, true);
  PERFORM pg_catalog.set_config('request.jwt.claims',
    pg_catalog.jsonb_build_object('sub', v_dm::text, 'role', 'authenticated')::text, true);
  v_state := pg_catalog.jsonb_build_object(
    'schemaVersion', 1, 'revision', 0,
    'hero', pg_catalog.jsonb_build_object('hp', 30, 'maxHp', 30, 'atk', 17, 'xp', 100),
    'inventory', '["gatito","gatito","miau","vida_extra","bola","llave","totem","encendedor","ojo","maaaake","fuego","stirfry","morision","cumbia","galleta"]'::jsonb,
    'currentEncounter', NULL,
    'battles', '{}'::jsonb
  );
  UPDATE public.game_state SET data = v_state WHERE id = 'neo_test';
  BEGIN
    PERFORM muscules_rpc_test.dm_grant_item(
      'sherma', 0, '90000000-0000-4000-8000-000000000001'
    );
    RAISE EXCEPTION 'Inventory capacity above 15 was accepted.';
  EXCEPTION WHEN SQLSTATE '22023' THEN
    NULL;
  END;
  IF (SELECT pg_catalog.jsonb_array_length(data->'inventory')
      FROM public.game_state WHERE id = 'neo_test') <> 15 THEN
    RAISE EXCEPTION 'Failed grant changed the full inventory.';
  END IF;
  v_result := muscules_rpc_test.dm_remove_item(
    0, 0, '90000000-0000-4000-8000-000000000002'
  );
  IF pg_catalog.jsonb_array_length(v_result#>'{data,inventory}') IS DISTINCT FROM 14
     OR v_result#>>'{data,inventory,0}' IS DISTINCT FROM 'gatito' THEN
    RAISE EXCEPTION 'Removing one duplicate did not preserve the other copy.';
  END IF;

  FOR v_case IN
    SELECT * FROM (VALUES
      ('won', NULL::text), ('lost', 'hp'), ('lost', 'lapida'),
      ('lost', 'time'), ('lost', 'escape'), ('lost', 'replaced')
    ) AS outcomes(status, reason)
  LOOP
    v_encounter := muscules_rpc_test.seed_won('carrotnero');
    SELECT data INTO v_state FROM public.game_state WHERE id = 'neo_test';
    v_battle := v_state#>ARRAY['battles',v_encounter::text];
    v_battle := pg_catalog.jsonb_set(v_battle, '{status}', pg_catalog.to_jsonb(v_case.status), true);
    v_battle := pg_catalog.jsonb_set(v_battle, '{reason}',
      coalesce(pg_catalog.to_jsonb(v_case.reason), 'null'::jsonb), true);
    v_state := pg_catalog.jsonb_set(v_state, ARRAY['battles',v_encounter::text], v_battle, true);
    UPDATE public.game_state SET data = v_state WHERE id = 'neo_test';

    FOREACH v_field IN ARRAY ARRAY['encounterId', 'enemyId', 'status', 'reason']
    LOOP
      v_modified := pg_catalog.jsonb_set(
        v_state, ARRAY['battles',v_encounter::text,v_field], '"changed"'::jsonb, true
      );
      BEGIN
        PERFORM private._write_state('neo_test', v_modified);
        RAISE EXCEPTION 'Terminal field % was changed for %/%', v_field, v_case.status, v_case.reason;
      EXCEPTION WHEN check_violation THEN
        NULL;
      END;
    END LOOP;

    v_modified := pg_catalog.jsonb_set(
      v_state, ARRAY['battles',v_encounter::text], v_battle - 'reason', true
    );
    BEGIN
      PERFORM private._write_state('neo_test', v_modified);
      RAISE EXCEPTION 'A terminal reason was removed.';
    EXCEPTION WHEN check_violation THEN
      NULL;
    END;
    v_modified := pg_catalog.jsonb_set(
      v_state, ARRAY['battles',v_encounter::text], 'null'::jsonb, true
    );
    BEGIN
      PERFORM private._write_state('neo_test', v_modified);
      RAISE EXCEPTION 'A terminal battle was replaced by a non-object.';
    EXCEPTION WHEN check_violation THEN
      NULL;
    END;
    v_modified := pg_catalog.jsonb_set(v_state, '{battles}', '{}'::jsonb, true);
    BEGIN
      PERFORM private._write_state('neo_test', v_modified);
      RAISE EXCEPTION 'A terminal battle was removed.';
    EXCEPTION WHEN check_violation THEN
      NULL;
    END;
    IF (SELECT data FROM public.game_state WHERE id = 'neo_test') IS DISTINCT FROM v_state THEN
      RAISE EXCEPTION 'A rejected terminal change modified the stored state.';
    END IF;
  END LOOP;

  v_encounter := muscules_rpc_test.seed_active_low_hp('gatito');
  SELECT data INTO v_state FROM public.game_state WHERE id = 'neo_test';
  v_modified := pg_catalog.jsonb_set(v_state, '{battles}', '{}'::jsonb, true);
  BEGIN
    PERFORM private._write_state('neo_test', v_modified);
    RAISE EXCEPTION 'An active battle was removed from the history.';
  EXCEPTION WHEN check_violation THEN
    NULL;
  END;

  PERFORM pg_catalog.set_config('request.jwt.claim.sub', v_player::text, true);
  PERFORM pg_catalog.set_config('request.jwt.claims',
    pg_catalog.jsonb_build_object('sub', v_player::text, 'role', 'authenticated')::text, true);
  v_encounter := muscules_rpc_test.seed_revive('gatito', 'carrotnero');
  SELECT data INTO v_state FROM public.game_state WHERE id = 'neo_test';
  v_battle := v_state#>ARRAY['battles',v_encounter::text];
  v_battle := pg_catalog.jsonb_set(v_battle, '{expiresAt}',
    pg_catalog.to_jsonb(pg_catalog.floor(extract(epoch FROM pg_catalog.clock_timestamp()) * 1000)::bigint - 1), true);
  v_state := pg_catalog.jsonb_set(v_state, ARRAY['battles',v_encounter::text], v_battle, true);
  UPDATE public.game_state SET data = v_state WHERE id = 'neo_test';
  v_battle_before := v_battle;
  v_request := 'a5000000-0000-4000-8000-000000000001';
  v_first_use := muscules_rpc_test.player_use_item(v_encounter, 0, 0, v_request);
  v_result := muscules_rpc_test.player_use_item(v_encounter, 0, 0, v_request);
  v_battle := v_result#>ARRAY['data','battles',v_encounter::text];
  IF v_first_use IS DISTINCT FROM v_result
     OR v_result#>>'{result,expired}' IS DISTINCT FROM 'true'
     OR v_result#>>'{data,hero,hp}' IS DISTINCT FROM '0'
     OR v_result#>>'{data,inventory}' IS DISTINCT FROM '["gatito"]'
     OR (v_battle - 'message') IS DISTINCT FROM (v_battle_before - 'message')
     OR v_battle->>'reason' IS DISTINCT FROM 'hp' THEN
    RAISE EXCEPTION 'Expired revive changed the terminal loss, item or retry response.';
  END IF;
  v_result := muscules_rpc_test.player_use_item(
    v_encounter, 0, (v_first_use->>'revision')::integer,
    'a5000000-0000-4000-8000-000000000002'
  );
  IF v_result#>>'{result,expired}' IS DISTINCT FROM 'true'
     OR v_result#>>ARRAY['data','battles',v_encounter::text,'reason'] IS DISTINCT FROM 'hp'
     OR v_result#>>'{data,inventory}' IS DISTINCT FROM '["gatito"]' THEN
    RAISE EXCEPTION 'A new expired revive request changed the terminal loss or inventory.';
  END IF;

  PERFORM pg_catalog.set_config('request.jwt.claim.sub', v_dm::text, true);
  PERFORM pg_catalog.set_config('request.jwt.claims',
    pg_catalog.jsonb_build_object('sub', v_dm::text, 'role', 'authenticated')::text, true);
  SELECT data INTO v_state FROM public.game_state WHERE id = 'neo_test';
  v_state := pg_catalog.jsonb_set(v_state, '{challenges}',
    '{"current":null,"history":[]}'::jsonb, true);
  UPDATE public.game_state SET data = v_state WHERE id = 'neo_test';

  v_result := muscules_rpc_test.dm_send_challenge(
    'cancion', 'Mensaje de prueba', (v_state->>'revision')::integer,
    'b1000000-0000-4000-8000-000000000001'
  );
  v_challenge_id := (v_result#>>'{result,instanceId}')::uuid;
  v_revision := (v_result->>'revision')::integer;
  v_challenge_before := v_result#>'{data,battles}';
  v_challenge_xp := (v_result#>>'{data,hero,xp}')::integer;
  v_first_use := muscules_rpc_test.dm_send_challenge(
    'cancion', 'Mensaje de prueba', (v_state->>'revision')::integer,
    'b1000000-0000-4000-8000-000000000001'
  );
  IF v_first_use IS DISTINCT FROM v_result
     OR v_challenge_id IS NULL
     OR v_result#>>'{data,challenges,current,status}' IS DISTINCT FROM 'sent'
     OR v_result#>>'{data,challenges,current,dmMessage}' IS DISTINCT FROM 'Mensaje de prueba' THEN
    RAISE EXCEPTION 'Sending a challenge was not stable for an idempotent retry.';
  END IF;
  BEGIN
    PERFORM muscules_rpc_test.dm_send_challenge(
      'abrazo', '', v_revision, 'b1000000-0000-4000-8000-000000000002'
    );
    RAISE EXCEPTION 'A second active challenge was accepted.';
  EXCEPTION WHEN unique_violation THEN
    NULL;
  END;

  PERFORM pg_catalog.set_config('request.jwt.claim.sub', v_player::text, true);
  PERFORM pg_catalog.set_config('request.jwt.claims',
    pg_catalog.jsonb_build_object('sub', v_player::text, 'role', 'authenticated')::text, true);
  BEGIN
    PERFORM muscules_rpc_test.player_respond_challenge(
      pg_catalog.gen_random_uuid(), 'accepted', v_revision,
      'b1000000-0000-4000-8000-000000000003'
    );
    RAISE EXCEPTION 'A response for a different challenge instance was accepted.';
  EXCEPTION WHEN SQLSTATE '22023' THEN
    NULL;
  END;
  v_result := muscules_rpc_test.player_respond_challenge(
    v_challenge_id, 'accepted', v_revision, 'b1000000-0000-4000-8000-000000000004'
  );
  v_revision := (v_result->>'revision')::integer;
  IF v_result#>>'{data,challenges,current,status}' IS DISTINCT FROM 'accepted' THEN
    RAISE EXCEPTION 'An accepted challenge did not enter the accepted state.';
  END IF;
  v_first_use := muscules_rpc_test.player_respond_challenge(
    v_challenge_id, 'accepted', v_revision - 1, 'b1000000-0000-4000-8000-000000000004'
  );
  IF v_first_use IS DISTINCT FROM v_result THEN
    RAISE EXCEPTION 'Retrying a challenge response changed its receipt or state.';
  END IF;
  BEGIN
    PERFORM private._dm_list_notifications('neo_test', 50);
    RAISE EXCEPTION 'A player was allowed to read DM notifications.';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;

  PERFORM pg_catalog.set_config('request.jwt.claim.sub', v_dm::text, true);
  PERFORM pg_catalog.set_config('request.jwt.claims',
    pg_catalog.jsonb_build_object('sub', v_dm::text, 'role', 'authenticated')::text, true);
  SELECT n.id INTO v_notification_id
  FROM private.game_notifications AS n
  WHERE n.game_state_id = 'neo_test'
    AND n.recipient_user_id = v_dm
    AND n.event_type = 'challenge.accepted'
    AND n.related_event_type = 'challenge'
    AND n.related_event_id = v_challenge_id;
  IF v_notification_id IS NULL
     OR (SELECT pg_catalog.count(*) FROM private.game_notifications AS n
         WHERE n.game_state_id = 'neo_test'
           AND n.related_event_id = v_challenge_id) <> 1 THEN
    RAISE EXCEPTION 'An accepted response did not create exactly one DM notification.';
  END IF;
  v_notifications := private._dm_list_notifications('neo_test', 50);
  IF NOT EXISTS (
    SELECT 1
    FROM pg_catalog.jsonb_array_elements(v_notifications->'notifications') AS item(value)
    WHERE item.value->>'id' = v_notification_id::text
      AND item.value->>'relatedEventData' IS NOT NULL
      AND item.value#>>'{relatedEventData,challengeId}' = 'cancion'
      AND item.value->>'isRead' = 'false'
  ) THEN
    RAISE EXCEPTION 'The DM notification omitted the challenge reference or unread state.';
  END IF;
  v_result := private._dm_mark_notification_read('neo_test', v_notification_id);
  IF v_result->>'isRead' IS DISTINCT FROM 'true'
     OR (private._dm_mark_notification_read('neo_test', v_notification_id))->>'isRead'
        IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'Marking one DM notification as read was not idempotent.';
  END IF;
  v_notifications := private._dm_list_notifications('neo_test', 50);
  IF NOT EXISTS (
    SELECT 1
    FROM pg_catalog.jsonb_array_elements(v_notifications->'notifications') AS item(value)
    WHERE item.value->>'id' = v_notification_id::text
      AND item.value->>'isRead' = 'true'
      AND item.value->>'readAt' IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'A read notification did not persist its read state.';
  END IF;

  BEGIN
    PERFORM muscules_rpc_test.dm_complete_challenge(
      v_challenge_id, 1, v_revision, 'b1000000-0000-4000-8000-000000000005'
    );
    RAISE EXCEPTION 'A fixed challenge reward accepted a custom XP amount.';
  EXCEPTION WHEN SQLSTATE '22023' THEN
    NULL;
  END;
  v_challenge_result := muscules_rpc_test.dm_complete_challenge(
    v_challenge_id, NULL, v_revision, 'b1000000-0000-4000-8000-000000000006'
  );
  v_result := muscules_rpc_test.dm_complete_challenge(
    v_challenge_id, NULL, v_revision, 'b1000000-0000-4000-8000-000000000006'
  );
  IF v_result IS DISTINCT FROM v_challenge_result
     OR v_result#>'{data,challenges,current}' IS DISTINCT FROM 'null'::jsonb
     OR v_result#>>'{data,challenges,history,0,status}' IS DISTINCT FROM 'completed'
     OR v_result#>>'{data,challenges,history,0,xpAwarded}' IS DISTINCT FROM '100'
     OR (v_result#>>'{data,hero,xp}')::integer IS DISTINCT FROM v_challenge_xp + 100
     OR v_result#>'{data,battles}' IS DISTINCT FROM v_challenge_before THEN
    RAISE EXCEPTION 'Challenge completion was not atomic, idempotent, or isolated from battles.';
  END IF;

  v_revision := (v_result->>'revision')::integer;
  v_challenge_xp := (v_result#>>'{data,hero,xp}')::integer;
  v_result := muscules_rpc_test.dm_send_challenge(
    'maquillaje', '', v_revision, 'b2000000-0000-4000-8000-000000000001'
  );
  v_challenge_id := (v_result#>>'{result,instanceId}')::uuid;
  v_revision := (v_result->>'revision')::integer;
  PERFORM pg_catalog.set_config('request.jwt.claim.sub', v_player::text, true);
  PERFORM pg_catalog.set_config('request.jwt.claims',
    pg_catalog.jsonb_build_object('sub', v_player::text, 'role', 'authenticated')::text, true);
  v_result := muscules_rpc_test.player_respond_challenge(
    v_challenge_id, 'accepted', v_revision, 'b2000000-0000-4000-8000-000000000002'
  );
  v_revision := (v_result->>'revision')::integer;
  PERFORM pg_catalog.set_config('request.jwt.claim.sub', v_dm::text, true);
  PERFORM pg_catalog.set_config('request.jwt.claims',
    pg_catalog.jsonb_build_object('sub', v_dm::text, 'role', 'authenticated')::text, true);
  BEGIN
    PERFORM muscules_rpc_test.dm_complete_challenge(
      v_challenge_id, 999, v_revision, 'b2000000-0000-4000-8000-000000000003'
    );
    RAISE EXCEPTION 'An unsupported challenge XP option was accepted.';
  EXCEPTION WHEN SQLSTATE '22023' THEN
    NULL;
  END;
  v_result := muscules_rpc_test.dm_complete_challenge(
    v_challenge_id, 300, v_revision, 'b2000000-0000-4000-8000-000000000004'
  );
  IF (v_result#>>'{data,hero,xp}')::integer IS DISTINCT FROM v_challenge_xp + 300 THEN
    RAISE EXCEPTION 'A valid challenge XP option was not awarded.';
  END IF;

  v_revision := (v_result->>'revision')::integer;
  v_challenge_xp := (v_result#>>'{data,hero,xp}')::integer;
  v_result := muscules_rpc_test.dm_send_challenge(
    'selfie', '', v_revision, 'b3000000-0000-4000-8000-000000000001'
  );
  v_challenge_id := (v_result#>>'{result,instanceId}')::uuid;
  v_revision := (v_result->>'revision')::integer;
  PERFORM pg_catalog.set_config('request.jwt.claim.sub', v_player::text, true);
  PERFORM pg_catalog.set_config('request.jwt.claims',
    pg_catalog.jsonb_build_object('sub', v_player::text, 'role', 'authenticated')::text, true);
  v_result := muscules_rpc_test.player_respond_challenge(
    v_challenge_id, 'accepted', v_revision, 'b3000000-0000-4000-8000-000000000002'
  );
  v_revision := (v_result->>'revision')::integer;
  PERFORM pg_catalog.set_config('request.jwt.claim.sub', v_dm::text, true);
  PERFORM pg_catalog.set_config('request.jwt.claims',
    pg_catalog.jsonb_build_object('sub', v_dm::text, 'role', 'authenticated')::text, true);
  BEGIN
    PERFORM muscules_rpc_test.dm_complete_challenge(
      v_challenge_id, 99, v_revision, 'b3000000-0000-4000-8000-000000000003'
    );
    RAISE EXCEPTION 'An out-of-range challenge XP amount was accepted.';
  EXCEPTION WHEN SQLSTATE '22023' THEN
    NULL;
  END;
  v_result := muscules_rpc_test.dm_complete_challenge(
    v_challenge_id, 250, v_revision, 'b3000000-0000-4000-8000-000000000004'
  );
  IF (v_result#>>'{data,hero,xp}')::integer IS DISTINCT FROM v_challenge_xp + 250 THEN
    RAISE EXCEPTION 'A valid challenge XP range amount was not awarded.';
  END IF;

  v_revision := (v_result->>'revision')::integer;
  v_challenge_xp := (v_result#>>'{data,hero,xp}')::integer;
  v_result := muscules_rpc_test.dm_send_challenge(
    'chiste-malo', '', v_revision, 'b4000000-0000-4000-8000-000000000001'
  );
  v_challenge_id := (v_result#>>'{result,instanceId}')::uuid;
  v_revision := (v_result->>'revision')::integer;
  PERFORM pg_catalog.set_config('request.jwt.claim.sub', v_player::text, true);
  PERFORM pg_catalog.set_config('request.jwt.claims',
    pg_catalog.jsonb_build_object('sub', v_player::text, 'role', 'authenticated')::text, true);
  v_result := muscules_rpc_test.player_respond_challenge(
    v_challenge_id, 'accepted', v_revision, 'b4000000-0000-4000-8000-000000000002'
  );
  v_revision := (v_result->>'revision')::integer;
  PERFORM pg_catalog.set_config('request.jwt.claim.sub', v_dm::text, true);
  PERFORM pg_catalog.set_config('request.jwt.claims',
    pg_catalog.jsonb_build_object('sub', v_dm::text, 'role', 'authenticated')::text, true);
  BEGIN
    PERFORM muscules_rpc_test.dm_complete_challenge(
      v_challenge_id, -1, v_revision, 'b4000000-0000-4000-8000-000000000003'
    );
    RAISE EXCEPTION 'A negative variable challenge XP amount was accepted.';
  EXCEPTION WHEN SQLSTATE '22023' THEN
    NULL;
  END;
  v_result := muscules_rpc_test.dm_complete_challenge(
    v_challenge_id, 75, v_revision, 'b4000000-0000-4000-8000-000000000004'
  );
  IF (v_result#>>'{data,hero,xp}')::integer IS DISTINCT FROM v_challenge_xp + 75 THEN
    RAISE EXCEPTION 'A valid variable challenge XP amount was not awarded.';
  END IF;

  v_revision := (v_result->>'revision')::integer;
  v_challenge_xp := (v_result#>>'{data,hero,xp}')::integer;
  v_result := muscules_rpc_test.dm_send_challenge(
    'miau', '', v_revision, 'b5000000-0000-4000-8000-000000000001'
  );
  v_challenge_id := (v_result#>>'{result,instanceId}')::uuid;
  v_revision := (v_result->>'revision')::integer;
  PERFORM pg_catalog.set_config('request.jwt.claim.sub', v_player::text, true);
  PERFORM pg_catalog.set_config('request.jwt.claims',
    pg_catalog.jsonb_build_object('sub', v_player::text, 'role', 'authenticated')::text, true);
  v_result := muscules_rpc_test.player_respond_challenge(
    v_challenge_id, 'accepted', v_revision, 'b5000000-0000-4000-8000-000000000002'
  );
  v_revision := (v_result->>'revision')::integer;
  PERFORM pg_catalog.set_config('request.jwt.claim.sub', v_dm::text, true);
  PERFORM pg_catalog.set_config('request.jwt.claims',
    pg_catalog.jsonb_build_object('sub', v_dm::text, 'role', 'authenticated')::text, true);
  BEGIN
    PERFORM muscules_rpc_test.dm_complete_challenge(
      v_challenge_id, 1, v_revision, 'b5000000-0000-4000-8000-000000000003'
    );
    RAISE EXCEPTION 'A challenge without automatic XP accepted a reward amount.';
  EXCEPTION WHEN SQLSTATE '22023' THEN
    NULL;
  END;
  v_result := muscules_rpc_test.dm_complete_challenge(
    v_challenge_id, NULL, v_revision, 'b5000000-0000-4000-8000-000000000004'
  );
  IF (v_result#>>'{data,hero,xp}')::integer IS DISTINCT FROM v_challenge_xp THEN
    RAISE EXCEPTION 'A challenge without automatic XP changed Neo XP.';
  END IF;

  v_revision := (v_result->>'revision')::integer;
  v_result := muscules_rpc_test.dm_send_challenge(
    'abrazo', '', v_revision, 'b6000000-0000-4000-8000-000000000001'
  );
  v_challenge_id := (v_result#>>'{result,instanceId}')::uuid;
  v_revision := (v_result->>'revision')::integer;
  PERFORM pg_catalog.set_config('request.jwt.claim.sub', v_player::text, true);
  PERFORM pg_catalog.set_config('request.jwt.claims',
    pg_catalog.jsonb_build_object('sub', v_player::text, 'role', 'authenticated')::text, true);
  v_result := muscules_rpc_test.player_respond_challenge(
    v_challenge_id, 'accepted', v_revision, 'b6000000-0000-4000-8000-000000000002'
  );
  v_revision := (v_result->>'revision')::integer;
  PERFORM pg_catalog.set_config('request.jwt.claim.sub', v_dm::text, true);
  PERFORM pg_catalog.set_config('request.jwt.claims',
    pg_catalog.jsonb_build_object('sub', v_dm::text, 'role', 'authenticated')::text, true);
  v_result := muscules_rpc_test.dm_cancel_challenge(
    v_challenge_id, v_revision, 'b6000000-0000-4000-8000-000000000003'
  );
  IF v_result#>>'{data,challenges,history,5,status}' IS DISTINCT FROM 'cancelled'
     OR (v_result#>>'{data,hero,xp}')::integer IS DISTINCT FROM v_challenge_xp THEN
    RAISE EXCEPTION 'Cancelling a challenge did not preserve history and XP.';
  END IF;

  v_revision := (v_result->>'revision')::integer;
  v_result := muscules_rpc_test.dm_send_challenge(
    'baile', '', v_revision, 'b7000000-0000-4000-8000-000000000001'
  );
  v_challenge_id := (v_result#>>'{result,instanceId}')::uuid;
  v_revision := (v_result->>'revision')::integer;
  PERFORM pg_catalog.set_config('request.jwt.claim.sub', v_player::text, true);
  PERFORM pg_catalog.set_config('request.jwt.claims',
    pg_catalog.jsonb_build_object('sub', v_player::text, 'role', 'authenticated')::text, true);
  v_result := muscules_rpc_test.player_respond_challenge(
    v_challenge_id, 'rejected', v_revision, 'b7000000-0000-4000-8000-000000000002'
  );
  IF v_result#>'{data,challenges,current}' IS DISTINCT FROM 'null'::jsonb
     OR v_result#>>'{data,challenges,history,6,status}' IS DISTINCT FROM 'rejected'
     OR (v_result#>>'{data,hero,xp}')::integer IS DISTINCT FROM v_challenge_xp THEN
    RAISE EXCEPTION 'Rejecting a challenge did not preserve history or XP.';
  END IF;
  IF (SELECT pg_catalog.count(*) FROM private.game_notifications AS n
      WHERE n.game_state_id = 'neo_test'
        AND n.recipient_user_id = v_dm
        AND n.event_type = 'challenge.rejected'
        AND n.related_event_type = 'challenge'
        AND n.related_event_id = v_challenge_id) <> 1 THEN
    RAISE EXCEPTION 'A rejected response did not create exactly one DM notification.';
  END IF;
  PERFORM pg_catalog.set_config('request.jwt.claim.sub', v_dm::text, true);
  PERFORM pg_catalog.set_config('request.jwt.claims',
    pg_catalog.jsonb_build_object('sub', v_dm::text, 'role', 'authenticated')::text, true);
  v_notifications := private._dm_list_notifications('neo_test', 50);
  SELECT pg_catalog.count(*)::integer INTO v_unread_count
  FROM pg_catalog.jsonb_array_elements(v_notifications->'notifications') AS item(value)
  WHERE item.value->>'isRead' = 'false';
  v_result := private._dm_mark_all_notifications_read('neo_test');
  IF (v_result->>'updatedCount')::integer IS DISTINCT FROM v_unread_count
     OR EXISTS (
       SELECT 1
       FROM pg_catalog.jsonb_array_elements(
         (private._dm_list_notifications('neo_test', 50))->'notifications'
       ) AS item(value)
       WHERE item.value->>'isRead' = 'false'
     ) THEN
    RAISE EXCEPTION 'Mark all read did not persist across the notification list.';
  END IF;
  BEGIN
    PERFORM pg_catalog.set_config('request.jwt.claim.sub', v_player::text, true);
    PERFORM pg_catalog.set_config('request.jwt.claims',
      pg_catalog.jsonb_build_object('sub', v_player::text, 'role', 'authenticated')::text, true);
    PERFORM muscules_rpc_test.dm_send_challenge(
      'abrazo', '', (v_result->>'revision')::integer,
      'b7000000-0000-4000-8000-000000000003'
    );
    RAISE EXCEPTION 'A player was allowed to send a challenge.';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;

  RAISE NOTICE 'Core RPC assertions passed. Run the two-session concurrency procedure in the test README.';
END
$tests$;

ROLLBACK;
