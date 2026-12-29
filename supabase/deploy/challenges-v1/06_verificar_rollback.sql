-- Solo lectura después del rollback. Las 4 comprobaciones deben ser true.
SELECT 'funciones_nuevas_ausentes' AS check_name, bool_and(pg_catalog.to_regprocedure(signature) IS NULL) AS ok
FROM (VALUES
  ('private._challenge_reward_catalog()'), ('private._challenge_state(jsonb)'),
  ('private._dm_send_challenge(text,text,text,integer,uuid)'),
  ('private._player_respond_challenge(text,uuid,text,integer,uuid)'),
  ('private._dm_complete_challenge(text,uuid,integer,integer,uuid)'),
  ('private._dm_cancel_challenge(text,uuid,integer,uuid)'),
  ('public.dm_send_challenge(text,text,integer,uuid)'),
  ('public.player_respond_challenge(uuid,text,integer,uuid)'),
  ('public.dm_complete_challenge(uuid,integer,integer,uuid)'),
  ('public.dm_cancel_challenge(uuid,integer,uuid)'),
  ('private._notify_challenge_response()'), ('private._dm_list_notifications(text,integer)'),
  ('private._dm_mark_notification_read(text,uuid)'), ('private._dm_mark_all_notifications_read(text)'),
  ('public.dm_list_notifications(integer)'), ('public.dm_mark_notification_read(uuid)'),
  ('public.dm_mark_all_notifications()')
) AS names(signature)
UNION ALL
SELECT 'tabla_y_trigger_ausentes',
  pg_catalog.to_regclass('private.game_notifications') IS NULL
  AND NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_trigger
    WHERE tgrelid = pg_catalog.to_regclass('public.game_state')
      AND tgname = 'game_state_notify_challenge_response' AND NOT tgisinternal
  )
UNION ALL
SELECT 'bestiario_write_state_intacto', coalesce((
  SELECT md5(prosrc) = 'c3d605811d8dab7ac1954f1fcc210cf7'
    AND prosecdef AND proconfig @> ARRAY['search_path=pg_catalog']
    AND pg_catalog.pg_get_userbyid(proowner) = 'postgres'
  FROM pg_catalog.pg_proc WHERE oid = pg_catalog.to_regprocedure('private._write_state(text,jsonb)')
), false)
UNION ALL
SELECT 'neo_main_y_recibos_presentes',
  (SELECT count(*) = 1 FROM public.game_state WHERE id = 'neo_main')
  AND pg_catalog.to_regclass('private.game_rpc_receipts') IS NOT NULL;
