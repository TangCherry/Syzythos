-- SOLO LECTURA. Tras rollback, ejecutar también las huellas de 03_postflight.sql
-- y compararlas con un respaldo tomado inmediatamente antes del rollback.
WITH functions(signature) AS (VALUES
  ('private._assert_push_member()'), ('private._validate_push_endpoint(text)'),
  ('private._validate_push_keys(text,text)'), ('public.register_push_subscription(text,text,text)'),
  ('public.get_push_subscription_status(text,text,text)'), ('public.remove_push_subscription(text)'),
  ('public._push_test_subscriptions(uuid)'),
  ('public._remove_expired_push_subscription(uuid,text,timestamp with time zone)'),
  ('private._enqueue_push(text,text,text,text,text,text,text)'), ('private._push_state_events()'),
  ('private._push_challenge_response()'), ('private._push_gift_receipt()'),
  ('public._claim_push_deliveries()'), ('public._finish_push_delivery(uuid,text)')),
checks(check_name, ok) AS (
  SELECT '01_funciones_push_ausentes', bool_and(pg_catalog.to_regprocedure(signature) IS NULL) FROM functions
  UNION ALL
  SELECT '02_tablas_push_ausentes', bool_and(pg_catalog.to_regclass(name) IS NULL)
  FROM (VALUES ('private.push_subscriptions'), ('private.push_test_limits'),
    ('private.push_events'), ('private.push_deliveries')) AS t(name)
  UNION ALL
  SELECT '03_triggers_push_ausentes', NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_trigger t WHERE NOT t.tgisinternal AND (
      (t.tgrelid = pg_catalog.to_regclass('public.game_state') AND t.tgname = 'game_state_push_events')
      OR (t.tgrelid = pg_catalog.to_regclass('private.game_notifications') AND t.tgname = 'challenge_response_push')
      OR (t.tgrelid = pg_catalog.to_regclass('private.game_rpc_receipts') AND t.tgname = 'gift_receipt_push')))
  UNION ALL
  SELECT '04_bestiario_y_notificaciones_conservados', coalesce((
    SELECT md5(prosrc) = 'c3d605811d8dab7ac1954f1fcc210cf7'
    FROM pg_catalog.pg_proc WHERE oid = pg_catalog.to_regprocedure('private._write_state(text,jsonb)')), false)
    AND EXISTS (SELECT 1 FROM pg_catalog.pg_trigger t
      WHERE t.tgrelid = pg_catalog.to_regclass('public.game_state')
        AND t.tgname = 'game_state_notify_challenge_response' AND NOT t.tgisinternal
        AND t.tgenabled = 'O' AND t.tgfoid = pg_catalog.to_regprocedure('private._notify_challenge_response()')::oid)
)
SELECT check_name, coalesce(ok, false) AS ok FROM checks ORDER BY check_name;
