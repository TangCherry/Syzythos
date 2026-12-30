-- DESTRUCTIVO SOLO PARA WEB PUSH. Leer primero la guía.
-- Detener Cron, esperar las ejecuciones en curso, desactivar suscripciones en los
-- dispositivos, pausar el juego y respaldar. No toca game_state ni historial.
-- La confirmación predeterminada impide borrar datos push existentes.
BEGIN;
SET LOCAL lock_timeout = '5s';
LOCK TABLE public.game_state, private.game_notifications, private.game_rpc_receipts
  IN SHARE ROW EXCLUSIVE MODE;

DO $guard$
DECLARE
  v_confirm_loss boolean := false;
  v_signature text;
  v_md5 text;
  v_oid oid;
  v_table text;
  v_columns text[];
  v_expected_columns text[];
  v_count bigint;
  v_row record;
BEGIN
  IF current_user <> 'postgres' THEN RAISE EXCEPTION 'Se requiere postgres.'; END IF;

  FOR v_signature, v_md5 IN SELECT * FROM (VALUES
    ('private._assert_push_member()', '5b2e8d0993d9178bc9c626793b03979e'),
    ('private._validate_push_endpoint(text)', '36d4692f5fe8439916ec28da11cb8148'),
    ('private._validate_push_keys(text,text)', '9f955249699f66df91b74847e65c5ddd'),
    ('public.register_push_subscription(text,text,text)', '31df8850c6d88f6e4d50e9891418075e'),
    ('public.get_push_subscription_status(text,text,text)', '71104ea2a3aed73c2a36b072ad7669b3'),
    ('public.remove_push_subscription(text)', 'e85bf18b054f3a33b19280333c3b0282'),
    ('public._push_test_subscriptions(uuid)', '6a6312a1c8de4691615d5f6b7b58ea10'),
    ('public._remove_expired_push_subscription(uuid,text,timestamp with time zone)', '8272e36d90aeab2c8965fc6a4e011966'),
    ('private._enqueue_push(text,text,text,text,text,text,text)', '2691e88d66bacfcc113b494695a44820'),
    ('private._push_state_events()', '2c81c43fd779f72717a3d0c493701c9a'),
    ('private._push_challenge_response()', '897f047b38cb03492e80fcbdf68b81a5'),
    ('private._push_gift_receipt()', '50cd7cbcf1f47493fa10e64dcdc47c2b'),
    ('public._claim_push_deliveries()', '4fb692f96ac2b9d5f57efd5d4102a518'),
    ('public._finish_push_delivery(uuid,text)', '16c6f702a7c665d305c4641a2dde0d9d')
  ) AS expected(signature, source_md5)
  LOOP
    v_oid := pg_catalog.to_regprocedure(v_signature);
    IF v_oid IS NOT NULL AND NOT EXISTS (
      SELECT 1 FROM pg_catalog.pg_proc p WHERE p.oid = v_oid
        AND md5(p.prosrc) = v_md5 AND pg_catalog.pg_get_userbyid(p.proowner) = 'postgres'
    ) THEN RAISE EXCEPTION 'Función inesperada: %', v_signature; END IF;
  END LOOP;

  FOR v_row IN SELECT * FROM (VALUES
    ('public.game_state', 'game_state_push_events', 'private._push_state_events()', 17),
    ('private.game_notifications', 'challenge_response_push', 'private._push_challenge_response()', 5),
    ('private.game_rpc_receipts', 'gift_receipt_push', 'private._push_gift_receipt()', 5)
  ) AS expected(table_name, trigger_name, function_name, trigger_type)
  LOOP
    IF EXISTS (
      SELECT 1 FROM pg_catalog.pg_trigger t
      WHERE t.tgrelid = pg_catalog.to_regclass(v_row.table_name)
        AND t.tgname = v_row.trigger_name AND NOT t.tgisinternal
        AND (t.tgfoid IS DISTINCT FROM pg_catalog.to_regprocedure(v_row.function_name)::oid
          OR t.tgtype <> v_row.trigger_type OR t.tgqual IS NOT NULL)
    ) THEN RAISE EXCEPTION 'Trigger inesperado: %', v_row.trigger_name; END IF;
  END LOOP;

  FOR v_table, v_expected_columns IN SELECT * FROM (VALUES
    ('private.push_subscriptions', ARRAY['endpoint','user_id','game_state_id','p256dh','auth','created_at','updated_at']),
    ('private.push_test_limits', ARRAY['user_id','requested_at']),
    ('private.push_events', ARRAY['id','game_state_id','recipient_user_id','event_type','event_key','title','message','destination','created_at']),
    ('private.push_deliveries', ARRAY['id','event_id','endpoint','subscription_updated_at','state','created_at','attempted_at','finished_at'])
  ) AS expected(table_name, columns)
  LOOP
    v_oid := pg_catalog.to_regclass(v_table);
    IF v_oid IS NOT NULL THEN
      SELECT array_agg(a.attname::text ORDER BY a.attnum) INTO v_columns
      FROM pg_catalog.pg_attribute a WHERE a.attrelid = v_oid AND a.attnum > 0 AND NOT a.attisdropped;
      IF v_columns IS DISTINCT FROM v_expected_columns OR NOT EXISTS (
        SELECT 1 FROM pg_catalog.pg_class c WHERE c.oid = v_oid AND c.relkind = 'r'
          AND c.relrowsecurity AND pg_catalog.pg_get_userbyid(c.relowner) = 'postgres'
      ) THEN RAISE EXCEPTION 'Tabla inesperada: %', v_table; END IF;
      EXECUTE pg_catalog.format('LOCK TABLE %s IN ACCESS EXCLUSIVE MODE', v_oid::regclass);
      EXECUTE pg_catalog.format('SELECT count(*) FROM %s', v_oid::regclass) INTO v_count;
      IF v_count > 0 AND NOT v_confirm_loss THEN
        RAISE EXCEPTION 'Hay % filas en %. Respaldar y confirmar expresamente su pérdida.', v_count, v_table;
      END IF;
    END IF;
  END LOOP;
END
$guard$;

DROP TRIGGER IF EXISTS gift_receipt_push ON private.game_rpc_receipts;
DROP TRIGGER IF EXISTS challenge_response_push ON private.game_notifications;
DROP TRIGGER IF EXISTS game_state_push_events ON public.game_state;
DROP FUNCTION IF EXISTS public._finish_push_delivery(uuid,text);
DROP FUNCTION IF EXISTS public._claim_push_deliveries();
DROP FUNCTION IF EXISTS private._push_gift_receipt();
DROP FUNCTION IF EXISTS private._push_challenge_response();
DROP FUNCTION IF EXISTS private._push_state_events();
DROP FUNCTION IF EXISTS private._enqueue_push(text,text,text,text,text,text,text);
DROP TABLE IF EXISTS private.push_deliveries;
DROP TABLE IF EXISTS private.push_events;
DROP FUNCTION IF EXISTS public._remove_expired_push_subscription(uuid,text,timestamp with time zone);
DROP FUNCTION IF EXISTS public._push_test_subscriptions(uuid);
DROP TABLE IF EXISTS private.push_test_limits;
DROP FUNCTION IF EXISTS public.remove_push_subscription(text);
DROP FUNCTION IF EXISTS public.get_push_subscription_status(text,text,text);
DROP FUNCTION IF EXISTS public.register_push_subscription(text,text,text);
DROP FUNCTION IF EXISTS private._validate_push_keys(text,text);
DROP FUNCTION IF EXISTS private._validate_push_endpoint(text);
DROP FUNCTION IF EXISTS private._assert_push_member();
DROP TABLE IF EXISTS private.push_subscriptions;
COMMIT;
