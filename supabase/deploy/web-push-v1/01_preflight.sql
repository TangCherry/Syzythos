-- SOLO LECTURA. Confirmar el proyecto en el Dashboard; SQL no verifica su identidad.
-- Ejecutar como postgres con el tráfico pausado. Cualquier error o false detiene el despliegue.
WITH expected_existing(signature, source_md5) AS (
  VALUES
    ('private._write_state(text,jsonb)', 'c3d605811d8dab7ac1954f1fcc210cf7'),
    ('private._store_response(text,text,uuid,jsonb,jsonb)', '3e6ba838213fa1c37c17200338fc5e1a'),
    ('private._dm_send_challenge(text,text,text,integer,uuid)', 'b5ffde721e5b775a1dbb3d762799368f'),
    ('private._player_respond_challenge(text,uuid,text,integer,uuid)', 'cdc6086e221855639ca5f55eba0f0a8e'),
    ('private._notify_challenge_response()', '6e14444650d280d27015eb554440d67e')
), new_functions(signature) AS (
  VALUES
    ('private._assert_push_member()'),
    ('private._validate_push_endpoint(text)'),
    ('private._validate_push_keys(text,text)'),
    ('public.register_push_subscription(text,text,text)'),
    ('public.get_push_subscription_status(text,text,text)'),
    ('public.remove_push_subscription(text)'),
    ('public._push_test_subscriptions(uuid)'),
    ('public._remove_expired_push_subscription(uuid,text,timestamp with time zone)'),
    ('private._enqueue_push(text,text,text,text,text,text,text)'),
    ('private._push_state_events()'),
    ('private._push_challenge_response()'),
    ('private._push_gift_receipt()'),
    ('public._claim_push_deliveries()'),
    ('public._finish_push_delivery(uuid,text)')
), new_relations(name) AS (
  VALUES
    ('private.push_subscriptions'), ('private.push_test_limits'),
    ('private.push_events'), ('private.push_deliveries'),
    ('private.push_subscriptions_pkey'), ('private.push_test_limits_pkey'),
    ('private.push_events_pkey'), ('private.push_deliveries_pkey'),
    ('private.push_subscriptions_user_idx'), ('private.push_deliveries_pending_idx')
), checks(check_name, ok) AS (
  SELECT '01_ejecutor_y_roles', current_user = 'postgres'
    AND pg_catalog.to_regrole('anon') IS NOT NULL
    AND pg_catalog.to_regrole('authenticated') IS NOT NULL
    AND pg_catalog.to_regrole('service_role') IS NOT NULL
    AND pg_catalog.to_regclass('auth.users') IS NOT NULL
    AND pg_catalog.to_regprocedure('auth.uid()') IS NOT NULL
  UNION ALL
  SELECT '02_tablas_base', bool_and(pg_catalog.to_regclass(name) IS NOT NULL)
  FROM (VALUES ('public.game_state'), ('public.game_members'),
    ('private.game_rpc_receipts'), ('private.game_notifications')) AS t(name)
  UNION ALL
  SELECT '03_funciones_existentes_y_bestiario', bool_and(coalesce(
    md5(p.prosrc) = e.source_md5 AND p.prosecdef
    AND p.proconfig @> ARRAY['search_path=pg_catalog']
    AND pg_catalog.pg_get_userbyid(p.proowner) = 'postgres', false))
  FROM expected_existing e LEFT JOIN pg_catalog.pg_proc p
    ON p.oid = pg_catalog.to_regprocedure(e.signature)
  UNION ALL
  SELECT '04_privacidad_y_rls', bool_and(coalesce(
    c.relrowsecurity AND NOT c.relforcerowsecurity
    AND pg_catalog.pg_get_userbyid(c.relowner) = 'postgres', false))
    AND NOT pg_catalog.has_schema_privilege('anon', 'private', 'USAGE')
    AND NOT pg_catalog.has_schema_privilege('authenticated', 'private', 'USAGE')
    AND NOT pg_catalog.has_table_privilege('anon', 'private.game_rpc_receipts', 'SELECT,INSERT,UPDATE,DELETE')
    AND NOT pg_catalog.has_table_privilege('authenticated', 'private.game_rpc_receipts', 'SELECT,INSERT,UPDATE,DELETE')
    AND NOT pg_catalog.has_table_privilege('anon', 'private.game_notifications', 'SELECT,INSERT,UPDATE,DELETE')
    AND NOT pg_catalog.has_table_privilege('authenticated', 'private.game_notifications', 'SELECT,INSERT,UPDATE,DELETE')
  FROM (VALUES ('public.game_state'), ('public.game_members'),
    ('private.game_rpc_receipts'), ('private.game_notifications')) AS t(name)
  LEFT JOIN pg_catalog.pg_class c ON c.oid = pg_catalog.to_regclass(t.name)
  UNION ALL
  SELECT '05_partida_y_roles', (SELECT count(*) = 1 AND coalesce(bool_and(
      pg_catalog.jsonb_typeof(data) = 'object'
      AND pg_catalog.jsonb_typeof(data->'hero') = 'object'
      AND pg_catalog.jsonb_typeof(data->'inventory') = 'array'
      AND pg_catalog.jsonb_typeof(data->'battles') = 'object'), false)
    FROM public.game_state WHERE id = 'neo_main')
    AND (SELECT count(*) FILTER (WHERE role = 'dm') > 0
      AND count(*) FILTER (WHERE role = 'player') > 0 FROM public.game_members)
  UNION ALL
  SELECT '06_claves_referenciadas', count(*) = 2
  FROM pg_catalog.pg_constraint c
  WHERE c.contype IN ('p', 'u') AND NOT c.condeferrable AND (
    (c.conrelid = pg_catalog.to_regclass('public.game_members')
      AND pg_catalog.pg_get_constraintdef(c.oid) IN ('PRIMARY KEY (user_id)', 'UNIQUE (user_id)'))
    OR (c.conrelid = pg_catalog.to_regclass('public.game_state')
      AND pg_catalog.pg_get_constraintdef(c.oid) IN ('PRIMARY KEY (id)', 'UNIQUE (id)')))
  UNION ALL
  SELECT '07_trigger_notificaciones_existente', EXISTS (
    SELECT 1 FROM pg_catalog.pg_trigger t
    WHERE t.tgrelid = pg_catalog.to_regclass('public.game_state')
      AND t.tgname = 'game_state_notify_challenge_response'
      AND NOT t.tgisinternal AND t.tgenabled = 'O' AND t.tgtype = 17
      AND t.tgfoid = pg_catalog.to_regprocedure('private._notify_challenge_response()')::oid)
  UNION ALL
  SELECT '08_sin_funciones_push', bool_and(pg_catalog.to_regprocedure(signature) IS NULL)
  FROM new_functions
  UNION ALL
  SELECT '09_sin_tablas_ni_indices_push', bool_and(pg_catalog.to_regclass(name) IS NULL)
  FROM new_relations
  UNION ALL
  SELECT '10_sin_triggers_push', NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_trigger t WHERE NOT t.tgisinternal AND (
      (t.tgrelid = pg_catalog.to_regclass('public.game_state') AND t.tgname = 'game_state_push_events')
      OR (t.tgrelid = pg_catalog.to_regclass('private.game_notifications') AND t.tgname = 'challenge_response_push')
      OR (t.tgrelid = pg_catalog.to_regclass('private.game_rpc_receipts') AND t.tgname = 'gift_receipt_push')))
)
SELECT check_name, coalesce(ok, false) AS ok FROM checks ORDER BY check_name;
