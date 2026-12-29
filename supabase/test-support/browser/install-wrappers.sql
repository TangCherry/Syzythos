-- SOLO proyecto aislado confirmado. Expone wrappers de navegador test_*
-- que delegan al núcleo privado existente y fijan el estado a neo_test.
-- No instalar en producción. No crea usuarios ni modifica game_state.
BEGIN;

DO $preflight$
DECLARE
  v_main_count integer;
  v_test_count integer;
  v_marker_count integer;
  v_project_ref text;
  v_expected_ref text := pg_catalog.current_setting('muscules.isolated_project_ref', true);
  v_environment text;
  v_signature text;
  v_proc regprocedure;
  v_owner oid;
  v_is_security_definer boolean;
  v_function_settings text[];
BEGIN
  IF v_expected_ref IS NULL OR v_expected_ref !~ '^[a-z]{20}$'
     OR v_expected_ref IN ('kooaebewhqljmqzkqrgr', 'onirzzegblnexmhoecha') THEN
    RAISE EXCEPTION 'Instalacion detenida: identidad aislada invalida.';
  END IF;
  IF pg_catalog.current_database() <> 'postgres' THEN
    RAISE EXCEPTION 'Instalacion detenida: base de datos inesperada.';
  END IF;
  IF pg_catalog.to_regclass('muscules_test_meta.project_identity') IS NULL THEN
    RAISE EXCEPTION 'Instalación detenida: falta el marcador del proyecto aislado.';
  END IF;

  SELECT count(*)::integer, min(project_ref), min(environment)
  INTO v_marker_count, v_project_ref, v_environment
  FROM muscules_test_meta.project_identity
  WHERE singleton IS TRUE;

  IF v_marker_count <> 1
     OR v_project_ref IS DISTINCT FROM v_expected_ref
     OR v_environment IS DISTINCT FROM 'test' THEN
    RAISE EXCEPTION 'Instalación detenida: la identidad no coincide con el proyecto aislado.';
  END IF;

  SELECT count(*)::integer INTO v_main_count
  FROM public.game_state
  WHERE id = 'neo_main';
  IF v_main_count <> 0 THEN
    RAISE EXCEPTION 'Instalación detenida: se encontró neo_main; no se modificó ningún dato.';
  END IF;

  SELECT count(*)::integer INTO v_test_count
  FROM public.game_state
  WHERE id = 'neo_test';
  IF v_test_count <> 1 OR (SELECT count(*) FROM public.game_state) <> 1 THEN
    RAISE EXCEPTION 'Instalación detenida: se esperaba solamente la fila neo_test.';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM pg_catalog.pg_class AS c
    WHERE c.oid = 'public.game_state'::regclass
      AND c.relrowsecurity IS TRUE
  ) OR NOT pg_catalog.has_table_privilege('authenticated', 'public.game_state', 'SELECT')
    OR NOT pg_catalog.has_table_privilege('authenticated', 'public.game_members', 'SELECT') THEN
    RAISE EXCEPTION 'Instalación detenida: faltan RLS o permisos de lectura para el cliente.';
  END IF;

  FOREACH v_signature IN ARRAY ARRAY[
    'public.dm_update_hero(integer,integer,integer,integer,integer,uuid)',
    'public.dm_grant_item(text,integer,uuid)',
    'public.dm_remove_item(integer,integer,uuid)',
    'public.dm_activate_encounter(text,text,integer,uuid)',
    'public.dm_send_challenge(text,text,integer,uuid)',
    'public.player_respond_challenge(uuid,text,integer,uuid)',
    'public.dm_complete_challenge(uuid,integer,integer,uuid)',
    'public.dm_cancel_challenge(uuid,integer,uuid)',
    'public.dm_list_notifications(integer)',
    'public.dm_mark_notification_read(uuid)',
    'public.dm_mark_all_notifications()',
    'public.player_combat_turn(uuid,integer,uuid)',
    'public.player_use_item(uuid,integer,integer,uuid)',
    'public.player_claim_reward(uuid,integer,uuid)'
  ] LOOP
    v_proc := pg_catalog.to_regprocedure(v_signature);
    IF v_proc IS NULL THEN
      RAISE EXCEPTION 'Instalación detenida: falta una RPC base: %.', v_signature;
    END IF;

    SELECT p.prosecdef, p.proconfig
    INTO v_is_security_definer, v_function_settings
    FROM pg_catalog.pg_proc AS p
    WHERE p.oid = v_proc;
    IF v_is_security_definer IS DISTINCT FROM TRUE
       OR NOT coalesce(v_function_settings @> ARRAY['search_path=pg_catalog'], false)
       OR NOT pg_catalog.has_function_privilege('authenticated', v_proc, 'EXECUTE')
       OR pg_catalog.has_function_privilege('anon', v_proc, 'EXECUTE') THEN
      RAISE EXCEPTION 'Instalación detenida: permisos o configuración inseguros en %.', v_signature;
    END IF;
  END LOOP;

  FOREACH v_signature IN ARRAY ARRAY[
    'private._dm_update_hero(text,integer,integer,integer,integer,integer,uuid)',
    'private._dm_grant_item(text,text,integer,uuid)',
    'private._dm_remove_item(text,integer,integer,uuid)',
    'private._dm_activate_encounter(text,text,text,integer,uuid)',
    'private._dm_send_challenge(text,text,text,integer,uuid)',
    'private._player_respond_challenge(text,uuid,text,integer,uuid)',
    'private._dm_complete_challenge(text,uuid,integer,integer,uuid)',
    'private._dm_cancel_challenge(text,uuid,integer,uuid)',
    'private._dm_list_notifications(text,integer)',
    'private._dm_mark_notification_read(text,uuid)',
    'private._dm_mark_all_notifications_read(text)',
    'private._player_combat_turn(text,uuid,integer,uuid)',
    'private._player_use_item(text,uuid,integer,integer,uuid)',
    'private._player_claim_reward(text,uuid,integer,uuid)'
  ] LOOP
    v_proc := pg_catalog.to_regprocedure(v_signature);
    IF v_proc IS NULL THEN
      RAISE EXCEPTION 'Instalación detenida: falta la función base %.', v_signature;
    END IF;

    SELECT p.proowner, p.prosecdef, p.proconfig
    INTO v_owner, v_is_security_definer, v_function_settings
    FROM pg_catalog.pg_proc AS p
    WHERE p.oid = v_proc;
    IF v_owner IS DISTINCT FROM (
         SELECT r.oid FROM pg_catalog.pg_roles AS r WHERE r.rolname = current_user
       )
       OR v_is_security_definer IS DISTINCT FROM TRUE
       OR NOT coalesce(v_function_settings @> ARRAY['search_path=pg_catalog'], false) THEN
      RAISE EXCEPTION
        'Instalación detenida: propietario, SECURITY DEFINER o search_path inesperado en %.',
        v_signature;
    END IF;
  END LOOP;

  IF pg_catalog.to_regprocedure('public.test_dm_update_hero(integer,integer,integer,integer,integer,uuid)') IS NOT NULL
     OR pg_catalog.to_regprocedure('public.test_dm_grant_item(text,integer,uuid)') IS NOT NULL
     OR pg_catalog.to_regprocedure('public.test_dm_remove_item(integer,integer,uuid)') IS NOT NULL
     OR pg_catalog.to_regprocedure('public.test_dm_activate_encounter(text,text,integer,uuid)') IS NOT NULL
     OR pg_catalog.to_regprocedure('public.test_dm_send_challenge(text,text,integer,uuid)') IS NOT NULL
     OR pg_catalog.to_regprocedure('public.test_player_respond_challenge(uuid,text,integer,uuid)') IS NOT NULL
     OR pg_catalog.to_regprocedure('public.test_dm_complete_challenge(uuid,integer,integer,uuid)') IS NOT NULL
     OR pg_catalog.to_regprocedure('public.test_dm_cancel_challenge(uuid,integer,uuid)') IS NOT NULL
     OR pg_catalog.to_regprocedure('public.test_dm_list_notifications(integer)') IS NOT NULL
     OR pg_catalog.to_regprocedure('public.test_dm_mark_notification_read(uuid)') IS NOT NULL
     OR pg_catalog.to_regprocedure('public.test_dm_mark_all_notifications()') IS NOT NULL
     OR pg_catalog.to_regprocedure('public.test_player_combat_turn(uuid,integer,uuid)') IS NOT NULL
     OR pg_catalog.to_regprocedure('public.test_player_use_item(uuid,integer,integer,uuid)') IS NOT NULL
     OR pg_catalog.to_regprocedure('public.test_player_claim_reward(uuid,integer,uuid)') IS NOT NULL
     OR pg_catalog.to_regclass('muscules_test_meta.browser_test_snapshot') IS NOT NULL THEN
    RAISE EXCEPTION 'Instalación detenida: ya existen objetos del frontend de prueba; inspecciónelos antes de continuar.';
  END IF;
END
$preflight$;

CREATE FUNCTION public.test_dm_update_hero(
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
AS $function$
  SELECT private._dm_update_hero('neo_test', $1, $2, $3, $4, $5, $6)
$function$;

CREATE FUNCTION public.test_dm_grant_item(
  p_item_id text,
  p_expected_revision integer,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
  SELECT private._dm_grant_item('neo_test', $1, $2, $3)
$function$;

CREATE FUNCTION public.test_dm_remove_item(
  p_slot integer,
  p_expected_revision integer,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
  SELECT private._dm_remove_item('neo_test', $1, $2, $3)
$function$;

CREATE FUNCTION public.test_dm_activate_encounter(
  p_enemy_id text,
  p_dm_message text,
  p_expected_revision integer,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
  SELECT private._dm_activate_encounter('neo_test', $1, $2, $3, $4)
$function$;

CREATE FUNCTION public.test_player_combat_turn(
  p_encounter_id uuid,
  p_expected_revision integer,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
  SELECT private._player_combat_turn('neo_test', $1, $2, $3)
$function$;

CREATE FUNCTION public.test_player_use_item(
  p_encounter_id uuid,
  p_slot integer,
  p_expected_revision integer,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
  SELECT private._player_use_item('neo_test', $1, $2, $3, $4)
$function$;

CREATE FUNCTION public.test_player_claim_reward(
  p_encounter_id uuid,
  p_expected_revision integer,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
  SELECT private._player_claim_reward('neo_test', $1, $2, $3)
$function$;

CREATE FUNCTION public.test_dm_send_challenge(
  p_challenge_id text,
  p_dm_message text,
  p_expected_revision integer,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
  SELECT private._dm_send_challenge('neo_test', $1, $2, $3, $4)
$function$;

CREATE FUNCTION public.test_player_respond_challenge(
  p_instance_id uuid,
  p_response text,
  p_expected_revision integer,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
  SELECT private._player_respond_challenge('neo_test', $1, $2, $3, $4)
$function$;

CREATE FUNCTION public.test_dm_complete_challenge(
  p_instance_id uuid,
  p_reward_xp integer,
  p_expected_revision integer,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
  SELECT private._dm_complete_challenge('neo_test', $1, $2, $3, $4)
$function$;

CREATE FUNCTION public.test_dm_cancel_challenge(
  p_instance_id uuid,
  p_expected_revision integer,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
  SELECT private._dm_cancel_challenge('neo_test', $1, $2, $3)
$function$;

CREATE FUNCTION public.test_dm_list_notifications(p_limit integer DEFAULT 50)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
  SELECT private._dm_list_notifications('neo_test', $1)
$function$;

CREATE FUNCTION public.test_dm_mark_notification_read(p_notification_id uuid)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
  SELECT private._dm_mark_notification_read('neo_test', $1)
$function$;

CREATE FUNCTION public.test_dm_mark_all_notifications()
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
  SELECT private._dm_mark_all_notifications_read('neo_test')
$function$;

REVOKE ALL ON FUNCTION public.test_dm_update_hero(integer,integer,integer,integer,integer,uuid)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.test_dm_grant_item(text,integer,uuid)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.test_dm_remove_item(integer,integer,uuid)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.test_dm_activate_encounter(text,text,integer,uuid)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.test_dm_send_challenge(text,text,integer,uuid)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.test_player_respond_challenge(uuid,text,integer,uuid)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.test_dm_complete_challenge(uuid,integer,integer,uuid)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.test_dm_cancel_challenge(uuid,integer,uuid)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.test_dm_list_notifications(integer)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.test_dm_mark_notification_read(uuid)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.test_dm_mark_all_notifications()
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.test_player_combat_turn(uuid,integer,uuid)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.test_player_use_item(uuid,integer,integer,uuid)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.test_player_claim_reward(uuid,integer,uuid)
  FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.test_dm_update_hero(integer,integer,integer,integer,integer,uuid)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.test_dm_grant_item(text,integer,uuid)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.test_dm_remove_item(integer,integer,uuid)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.test_dm_activate_encounter(text,text,integer,uuid)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.test_dm_send_challenge(text,text,integer,uuid)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.test_player_respond_challenge(uuid,text,integer,uuid)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.test_dm_complete_challenge(uuid,integer,integer,uuid)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.test_dm_cancel_challenge(uuid,integer,uuid)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.test_dm_list_notifications(integer)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.test_dm_mark_notification_read(uuid)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.test_dm_mark_all_notifications()
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.test_player_combat_turn(uuid,integer,uuid)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.test_player_use_item(uuid,integer,integer,uuid)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.test_player_claim_reward(uuid,integer,uuid)
  TO authenticated;

CREATE TABLE muscules_test_meta.browser_test_snapshot (
  singleton boolean PRIMARY KEY DEFAULT true CHECK (singleton IS TRUE),
  data jsonb NOT NULL CHECK (jsonb_typeof(data) = 'object'),
  updated_at timestamptz NOT NULL,
  captured_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp()
);
ALTER TABLE muscules_test_meta.browser_test_snapshot ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE muscules_test_meta.browser_test_snapshot
  FROM PUBLIC, anon, authenticated, service_role;

DO $verify$
DECLARE
  v_proc regprocedure;
  v_signature text;
  v_count integer;
BEGIN
  SELECT count(*)::integer INTO v_count
  FROM pg_catalog.pg_proc AS p
  JOIN pg_catalog.pg_namespace AS n ON n.oid = p.pronamespace
  WHERE n.nspname = 'public'
    AND p.proname IN (
      'test_dm_update_hero', 'test_dm_grant_item', 'test_dm_remove_item',
      'test_dm_activate_encounter', 'test_dm_send_challenge',
      'test_player_respond_challenge', 'test_dm_complete_challenge',
      'test_dm_cancel_challenge', 'test_dm_list_notifications',
      'test_dm_mark_notification_read', 'test_dm_mark_all_notifications',
      'test_player_combat_turn',
      'test_player_use_item', 'test_player_claim_reward'
    );
  IF v_count <> 14 THEN
    RAISE EXCEPTION 'Verificación fallida: no quedaron exactamente catorce RPC de Test.';
  END IF;

  FOREACH v_signature IN ARRAY ARRAY[
    'public.test_dm_update_hero(integer,integer,integer,integer,integer,uuid)',
    'public.test_dm_grant_item(text,integer,uuid)',
    'public.test_dm_remove_item(integer,integer,uuid)',
    'public.test_dm_activate_encounter(text,text,integer,uuid)',
    'public.test_dm_send_challenge(text,text,integer,uuid)',
    'public.test_player_respond_challenge(uuid,text,integer,uuid)',
    'public.test_dm_complete_challenge(uuid,integer,integer,uuid)',
    'public.test_dm_cancel_challenge(uuid,integer,uuid)',
    'public.test_dm_list_notifications(integer)',
    'public.test_dm_mark_notification_read(uuid)',
    'public.test_dm_mark_all_notifications()',
    'public.test_player_combat_turn(uuid,integer,uuid)',
    'public.test_player_use_item(uuid,integer,integer,uuid)',
    'public.test_player_claim_reward(uuid,integer,uuid)'
  ] LOOP
    v_proc := pg_catalog.to_regprocedure(v_signature);
    IF v_proc IS NULL
       OR (SELECT p.prosecdef FROM pg_catalog.pg_proc AS p WHERE p.oid = v_proc) IS DISTINCT FROM TRUE
       OR NOT coalesce(
         (SELECT p.proconfig @> ARRAY['search_path=pg_catalog']
          FROM pg_catalog.pg_proc AS p WHERE p.oid = v_proc),
         false
       )
       OR NOT pg_catalog.has_function_privilege('authenticated', v_proc, 'EXECUTE')
       OR pg_catalog.has_function_privilege('anon', v_proc, 'EXECUTE')
       OR EXISTS (
         SELECT 1
         FROM pg_catalog.pg_proc AS p
         CROSS JOIN LATERAL pg_catalog.aclexplode(
           coalesce(p.proacl, pg_catalog.acldefault('f', p.proowner))
         ) AS acl_entry
         WHERE p.oid = v_proc
           AND acl_entry.grantee = 0
           AND acl_entry.privilege_type = 'EXECUTE'
       ) THEN
      RAISE EXCEPTION 'Verificación fallida para %.', v_signature;
    END IF;
  END LOOP;

  IF pg_catalog.has_schema_privilege('anon', 'private', 'USAGE')
     OR pg_catalog.has_schema_privilege('authenticated', 'private', 'USAGE')
     OR pg_catalog.has_table_privilege('anon', 'public.game_state', 'UPDATE')
     OR pg_catalog.has_table_privilege('authenticated', 'public.game_state', 'UPDATE')
     OR pg_catalog.has_table_privilege('anon', 'muscules_test_meta.browser_test_snapshot', 'SELECT')
     OR pg_catalog.has_table_privilege('authenticated', 'muscules_test_meta.browser_test_snapshot', 'SELECT') THEN
    RAISE EXCEPTION 'Verificación fallida: un rol cliente tiene acceso directo no permitido.';
  END IF;
END
$verify$;

COMMIT;
