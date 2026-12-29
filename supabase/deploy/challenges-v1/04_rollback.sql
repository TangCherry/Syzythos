-- SOLO tras autorización, pausa del tráfico y respaldo adicional de notificaciones.
-- Conservar receipts y game_state; no usar CASCADE. Ejecutar completo de una vez.
BEGIN;

LOCK TABLE public.game_state IN SHARE ROW EXCLUSIVE MODE;
DO $guard$
DECLARE
  v_count bigint;
  v_confirm_notification_loss boolean := false;
  v_signature text;
  v_expected_md5 text;
  v_oid oid;
BEGIN
  IF current_user <> 'postgres' THEN
    RAISE EXCEPTION 'Se requiere postgres.';
  END IF;
  FOR v_signature, v_expected_md5 IN SELECT * FROM (VALUES
    ('private._challenge_reward_catalog()', 'f651cc5c135de0c002fa00133126f107'),
    ('private._challenge_state(jsonb)', '15fc583a0ac06906593245fe0ed0a3b0'),
    ('private._dm_send_challenge(text,text,text,integer,uuid)', 'b5ffde721e5b775a1dbb3d762799368f'),
    ('private._player_respond_challenge(text,uuid,text,integer,uuid)', 'cdc6086e221855639ca5f55eba0f0a8e'),
    ('private._dm_complete_challenge(text,uuid,integer,integer,uuid)', '1d12947c1466d903b6c0ed08a7c8eb78'),
    ('private._dm_cancel_challenge(text,uuid,integer,uuid)', '8c58acd33980e4e2e467dd6553b09f33'),
    ('public.dm_send_challenge(text,text,integer,uuid)', 'f90233a98de1b1c8a9f0094762370621'),
    ('public.player_respond_challenge(uuid,text,integer,uuid)', '056fda400f1f335e32fcf7312a06dbf0'),
    ('public.dm_complete_challenge(uuid,integer,integer,uuid)', '1078120809afac203e9f940459ef8406'),
    ('public.dm_cancel_challenge(uuid,integer,uuid)', '37834b9b8d09b3f44aebee7161bc9e30'),
    ('private._notify_challenge_response()', '6e14444650d280d27015eb554440d67e'),
    ('private._dm_list_notifications(text,integer)', '1e15f6f7371ee1555d2fafabd61eed34'),
    ('private._dm_mark_notification_read(text,uuid)', '695e087bcbd684003551a213c6aefc70'),
    ('private._dm_mark_all_notifications_read(text)', 'bc55e9d32c2a0adaf1dec6bdf197be30'),
    ('public.dm_list_notifications(integer)', '18e4c5598d754f94f9a6b529c2017f52'),
    ('public.dm_mark_notification_read(uuid)', '9fcc8eeda134f7aad55295cf02a1a9ac'),
    ('public.dm_mark_all_notifications()', '9fbd63d4a2f708feb97b2dfdb9ce59cd')
  ) AS expected(signature, source_md5)
  LOOP
    v_oid := pg_catalog.to_regprocedure(v_signature);
    IF v_oid IS NOT NULL AND NOT EXISTS (
      SELECT 1 FROM pg_catalog.pg_proc WHERE oid = v_oid AND md5(prosrc) = v_expected_md5
    ) THEN
      RAISE EXCEPTION 'La función % no coincide con la versión esperada.', v_signature;
    END IF;
  END LOOP;
  IF EXISTS (
    SELECT 1 FROM pg_catalog.pg_trigger
    WHERE tgrelid = 'public.game_state'::regclass
      AND tgname = 'game_state_notify_challenge_response'
      AND NOT tgisinternal
      AND tgfoid IS DISTINCT FROM pg_catalog.to_regprocedure('private._notify_challenge_response()')::oid
  ) THEN
    RAISE EXCEPTION 'El trigger no coincide con la función esperada.';
  END IF;
  IF pg_catalog.to_regclass('private.game_notifications') IS NOT NULL THEN
    IF NOT EXISTS (
      SELECT 1 FROM pg_catalog.pg_class c
      WHERE c.oid = pg_catalog.to_regclass('private.game_notifications')
        AND c.relkind = 'r' AND pg_catalog.pg_get_userbyid(c.relowner) = 'postgres'
    ) OR NOT EXISTS (
      SELECT 1 FROM pg_catalog.pg_constraint c
      WHERE c.conrelid = pg_catalog.to_regclass('private.game_notifications')
        AND c.conname = 'game_notifications_unique_event' AND c.contype = 'u'
        AND pg_catalog.pg_get_constraintdef(c.oid) =
          'UNIQUE (game_state_id, recipient_user_id, event_type, related_event_type, related_event_id)'
    ) THEN
      RAISE EXCEPTION 'La tabla de notificaciones no coincide con la instalación esperada.';
    END IF;
    EXECUTE 'SELECT count(*) FROM private.game_notifications' INTO v_count;
    IF v_count > 0 AND NOT v_confirm_notification_loss THEN
      RAISE EXCEPTION 'Hay % notificaciones. Exportar TODA la tabla y autorizar explícitamente su pérdida antes de cambiar el guard.', v_count;
    END IF;
  END IF;
END
$guard$;

DROP TRIGGER IF EXISTS game_state_notify_challenge_response ON public.game_state;
DROP FUNCTION IF EXISTS public.dm_list_notifications(integer);
DROP FUNCTION IF EXISTS public.dm_mark_notification_read(uuid);
DROP FUNCTION IF EXISTS public.dm_mark_all_notifications();
DROP FUNCTION IF EXISTS private._dm_list_notifications(text,integer);
DROP FUNCTION IF EXISTS private._dm_mark_notification_read(text,uuid);
DROP FUNCTION IF EXISTS private._dm_mark_all_notifications_read(text);
DROP FUNCTION IF EXISTS private._notify_challenge_response();
DROP TABLE IF EXISTS private.game_notifications;

DROP FUNCTION IF EXISTS public.dm_send_challenge(text,text,integer,uuid);
DROP FUNCTION IF EXISTS public.player_respond_challenge(uuid,text,integer,uuid);
DROP FUNCTION IF EXISTS public.dm_complete_challenge(uuid,integer,integer,uuid);
DROP FUNCTION IF EXISTS public.dm_cancel_challenge(uuid,integer,uuid);
DROP FUNCTION IF EXISTS private._dm_send_challenge(text,text,text,integer,uuid);
DROP FUNCTION IF EXISTS private._player_respond_challenge(text,uuid,text,integer,uuid);
DROP FUNCTION IF EXISTS private._dm_complete_challenge(text,uuid,integer,integer,uuid);
DROP FUNCTION IF EXISTS private._dm_cancel_challenge(text,uuid,integer,uuid);
DROP FUNCTION IF EXISTS private._challenge_state(jsonb);
DROP FUNCTION IF EXISTS private._challenge_reward_catalog();

COMMIT;
