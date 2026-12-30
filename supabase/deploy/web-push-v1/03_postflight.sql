-- SOLO LECTURA. Ejecutar tras las tres migraciones, aún con tráfico pausado.
-- Cada función y comprobación debe devolver true; comparar las huellas con 02_respaldo.sql.
WITH expected(signature, source_md5, definer, grant_to) AS (
  VALUES
    ('private._assert_push_member()', '5b2e8d0993d9178bc9c626793b03979e', true, 'none'),
    ('private._validate_push_endpoint(text)', '36d4692f5fe8439916ec28da11cb8148', false, 'none'),
    ('private._validate_push_keys(text,text)', '9f955249699f66df91b74847e65c5ddd', false, 'none'),
    ('public.register_push_subscription(text,text,text)', '31df8850c6d88f6e4d50e9891418075e', true, 'authenticated'),
    ('public.get_push_subscription_status(text,text,text)', '71104ea2a3aed73c2a36b072ad7669b3', true, 'authenticated'),
    ('public.remove_push_subscription(text)', 'e85bf18b054f3a33b19280333c3b0282', true, 'authenticated'),
    ('public._push_test_subscriptions(uuid)', '6a6312a1c8de4691615d5f6b7b58ea10', true, 'service_role'),
    ('public._remove_expired_push_subscription(uuid,text,timestamp with time zone)', '8272e36d90aeab2c8965fc6a4e011966', true, 'service_role'),
    ('private._enqueue_push(text,text,text,text,text,text,text)', '2691e88d66bacfcc113b494695a44820', true, 'none'),
    ('private._push_state_events()', '2c81c43fd779f72717a3d0c493701c9a', true, 'none'),
    ('private._push_challenge_response()', '897f047b38cb03492e80fcbdf68b81a5', true, 'none'),
    ('private._push_gift_receipt()', '50cd7cbcf1f47493fa10e64dcdc47c2b', true, 'none'),
    ('public._claim_push_deliveries()', '4fb692f96ac2b9d5f57efd5d4102a518', true, 'service_role'),
    ('public._finish_push_delivery(uuid,text)', '16c6f702a7c665d305c4641a2dde0d9d', true, 'service_role')
)
SELECT e.signature,
  coalesce(md5(p.prosrc) = e.source_md5, false) AS source_ok,
  coalesce(p.prosecdef = e.definer AND p.proconfig @> ARRAY['search_path=pg_catalog']
    AND pg_catalog.pg_get_userbyid(p.proowner) = 'postgres', false) AS security_ok,
  coalesce(NOT pg_catalog.has_function_privilege('anon', p.oid, 'EXECUTE')
    AND pg_catalog.has_function_privilege('authenticated', p.oid, 'EXECUTE') = (e.grant_to = 'authenticated')
    AND pg_catalog.has_function_privilege('service_role', p.oid, 'EXECUTE') = (e.grant_to = 'service_role')
    AND NOT EXISTS (SELECT 1 FROM pg_catalog.aclexplode(coalesce(p.proacl, pg_catalog.acldefault('f', p.proowner))) a
      WHERE a.grantee = 0 AND a.privilege_type = 'EXECUTE'), false) AS grants_ok
FROM expected e LEFT JOIN pg_catalog.pg_proc p ON p.oid = pg_catalog.to_regprocedure(e.signature)
ORDER BY e.signature;

WITH tables(name) AS (VALUES ('private.push_subscriptions'), ('private.push_test_limits'),
  ('private.push_events'), ('private.push_deliveries')),
checks(check_name, ok) AS (
  SELECT '01_tablas_privadas_rls_permisos', bool_and(coalesce(
    c.relkind = 'r' AND c.relrowsecurity AND NOT c.relforcerowsecurity
    AND pg_catalog.pg_get_userbyid(c.relowner) = 'postgres'
    AND NOT pg_catalog.has_table_privilege('anon', c.oid, 'SELECT,INSERT,UPDATE,DELETE')
    AND NOT pg_catalog.has_table_privilege('authenticated', c.oid, 'SELECT,INSERT,UPDATE,DELETE')
    AND NOT pg_catalog.has_table_privilege('service_role', c.oid, 'SELECT,INSERT,UPDATE,DELETE')
    AND NOT EXISTS (SELECT 1 FROM pg_catalog.aclexplode(coalesce(c.relacl, pg_catalog.acldefault('r', c.relowner))) a
      WHERE a.grantee = 0), false))
  FROM tables t LEFT JOIN pg_catalog.pg_class c ON c.oid = pg_catalog.to_regclass(t.name)
  UNION ALL
  SELECT '02_indices', count(*) = 2
  FROM (VALUES ('private.push_subscriptions_user_idx', 'private.push_subscriptions'),
    ('private.push_deliveries_pending_idx', 'private.push_deliveries')) e(index_name, table_name)
  JOIN pg_catalog.pg_index i ON i.indexrelid = pg_catalog.to_regclass(e.index_name)
    AND i.indrelid = pg_catalog.to_regclass(e.table_name) AND i.indisvalid AND i.indisready
    AND ((e.index_name = 'private.push_deliveries_pending_idx' AND i.indpred IS NOT NULL)
      OR (e.index_name = 'private.push_subscriptions_user_idx' AND i.indpred IS NULL))
  UNION ALL
  SELECT '03_unicidad', count(*) = 4 FROM pg_catalog.pg_constraint c
  WHERE (c.conrelid = pg_catalog.to_regclass('private.push_subscriptions')
      AND pg_catalog.pg_get_constraintdef(c.oid) = 'PRIMARY KEY (endpoint)')
    OR (c.conrelid = pg_catalog.to_regclass('private.push_test_limits')
      AND pg_catalog.pg_get_constraintdef(c.oid) = 'PRIMARY KEY (user_id)')
    OR (c.conrelid = pg_catalog.to_regclass('private.push_events')
      AND pg_catalog.pg_get_constraintdef(c.oid) = 'UNIQUE (game_state_id, recipient_user_id, event_type, event_key)')
    OR (c.conrelid = pg_catalog.to_regclass('private.push_deliveries')
      AND pg_catalog.pg_get_constraintdef(c.oid) = 'UNIQUE (event_id, endpoint)')
  UNION ALL
  SELECT '04_triggers_push_activos', count(*) = 3
  FROM (VALUES
    ('public.game_state', 'game_state_push_events', 'private._push_state_events()', 17),
    ('private.game_notifications', 'challenge_response_push', 'private._push_challenge_response()', 5),
    ('private.game_rpc_receipts', 'gift_receipt_push', 'private._push_gift_receipt()', 5)
  ) AS e(table_name, trigger_name, function_name, trigger_type)
  JOIN pg_catalog.pg_trigger t ON t.tgrelid = pg_catalog.to_regclass(e.table_name)
    AND t.tgname = e.trigger_name AND NOT t.tgisinternal AND t.tgenabled = 'O'
    AND t.tgtype = e.trigger_type AND t.tgfoid = pg_catalog.to_regprocedure(e.function_name)::oid
    AND t.tgqual IS NULL
    AND (e.trigger_name <> 'game_state_push_events' OR t.tgattr::text = (
      SELECT attnum::text FROM pg_catalog.pg_attribute
      WHERE attrelid = t.tgrelid AND attname = 'data' AND NOT attisdropped))
  UNION ALL
  SELECT '05_write_state_bestiario', coalesce((
    SELECT md5(prosrc) = 'c3d605811d8dab7ac1954f1fcc210cf7'
    FROM pg_catalog.pg_proc WHERE oid = pg_catalog.to_regprocedure('private._write_state(text,jsonb)')), false)
  UNION ALL
  SELECT '06_trigger_notificaciones_conservado', EXISTS (
    SELECT 1 FROM pg_catalog.pg_trigger t
    WHERE t.tgrelid = pg_catalog.to_regclass('public.game_state')
      AND t.tgname = 'game_state_notify_challenge_response' AND NOT t.tgisinternal
      AND t.tgenabled = 'O' AND t.tgfoid = pg_catalog.to_regprocedure('private._notify_challenge_response()')::oid)
  UNION ALL
  SELECT '07_claves_foraneas', count(*) = 6 FROM pg_catalog.pg_constraint c
  WHERE c.contype = 'f' AND (
    (c.conrelid = pg_catalog.to_regclass('private.push_subscriptions')
      AND c.confrelid IN (pg_catalog.to_regclass('public.game_members'), pg_catalog.to_regclass('public.game_state')))
    OR (c.conrelid = pg_catalog.to_regclass('private.push_test_limits')
      AND c.confrelid = pg_catalog.to_regclass('public.game_members'))
    OR (c.conrelid = pg_catalog.to_regclass('private.push_events')
      AND c.confrelid IN (pg_catalog.to_regclass('public.game_members'), pg_catalog.to_regclass('public.game_state')))
    OR (c.conrelid = pg_catalog.to_regclass('private.push_deliveries')
      AND c.confrelid = pg_catalog.to_regclass('private.push_events')))
  UNION ALL
  SELECT '08_restricciones_check', count(*) = 4 FROM pg_catalog.pg_constraint c
  WHERE c.contype = 'c' AND (
    (c.conrelid = pg_catalog.to_regclass('private.push_subscriptions')
      AND c.conname IN ('push_subscriptions_endpoint_check', 'push_subscriptions_p256dh_check', 'push_subscriptions_auth_check'))
    OR (c.conrelid = pg_catalog.to_regclass('private.push_deliveries')
      AND c.conname = 'push_deliveries_state_check'))
)
SELECT check_name, coalesce(ok, false) AS ok FROM checks ORDER BY check_name;

SELECT 'neo_main' AS dataset, count(*) AS rows,
  md5(coalesce(string_agg(md5(to_jsonb(s)::text), ',' ORDER BY id), '')) AS fingerprint
FROM public.game_state s WHERE id = 'neo_main'
UNION ALL
SELECT 'receipts', count(*),
  md5(coalesce(string_agg(md5(to_jsonb(r)::text), ',' ORDER BY game_state_id, user_id, operation, request_id), ''))
FROM private.game_rpc_receipts r
UNION ALL
SELECT 'notifications', count(*),
  md5(coalesce(string_agg(md5(to_jsonb(n)::text), ',' ORDER BY created_at, id), ''))
FROM private.game_notifications n;
