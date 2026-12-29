-- Solo lectura. Esperado: 17 filas de funciones con todas las columnas booleanas true,
-- seguidas de cuatro comprobaciones true. Comparar además el respaldo de neo_main.
WITH expected(signature, source_md5, definer, client_execute) AS (
  VALUES
    ('private._challenge_reward_catalog()', 'f651cc5c135de0c002fa00133126f107', false, false),
    ('private._challenge_state(jsonb)', '15fc583a0ac06906593245fe0ed0a3b0', false, false),
    ('private._dm_send_challenge(text,text,text,integer,uuid)', 'b5ffde721e5b775a1dbb3d762799368f', true, false),
    ('private._player_respond_challenge(text,uuid,text,integer,uuid)', 'cdc6086e221855639ca5f55eba0f0a8e', true, false),
    ('private._dm_complete_challenge(text,uuid,integer,integer,uuid)', '1d12947c1466d903b6c0ed08a7c8eb78', true, false),
    ('private._dm_cancel_challenge(text,uuid,integer,uuid)', '8c58acd33980e4e2e467dd6553b09f33', true, false),
    ('public.dm_send_challenge(text,text,integer,uuid)', 'f90233a98de1b1c8a9f0094762370621', true, true),
    ('public.player_respond_challenge(uuid,text,integer,uuid)', '056fda400f1f335e32fcf7312a06dbf0', true, true),
    ('public.dm_complete_challenge(uuid,integer,integer,uuid)', '1078120809afac203e9f940459ef8406', true, true),
    ('public.dm_cancel_challenge(uuid,integer,uuid)', '37834b9b8d09b3f44aebee7161bc9e30', true, true),
    ('private._notify_challenge_response()', '6e14444650d280d27015eb554440d67e', true, false),
    ('private._dm_list_notifications(text,integer)', '1e15f6f7371ee1555d2fafabd61eed34', true, false),
    ('private._dm_mark_notification_read(text,uuid)', '695e087bcbd684003551a213c6aefc70', true, false),
    ('private._dm_mark_all_notifications_read(text)', 'bc55e9d32c2a0adaf1dec6bdf197be30', true, false),
    ('public.dm_list_notifications(integer)', '18e4c5598d754f94f9a6b529c2017f52', true, true),
    ('public.dm_mark_notification_read(uuid)', '9fcc8eeda134f7aad55295cf02a1a9ac', true, true),
    ('public.dm_mark_all_notifications()', '9fbd63d4a2f708feb97b2dfdb9ce59cd', true, true)
)
SELECT e.signature,
  coalesce(md5(p.prosrc) = e.source_md5, false) AS source_ok,
  coalesce(p.prosecdef = e.definer AND p.proconfig @> ARRAY['search_path=pg_catalog']
    AND pg_catalog.pg_get_userbyid(p.proowner) = 'postgres', false) AS security_ok,
  coalesce(pg_catalog.has_function_privilege('authenticated', p.oid, 'EXECUTE') = e.client_execute
    AND NOT pg_catalog.has_function_privilege('anon', p.oid, 'EXECUTE'), false) AS grants_ok
FROM expected e LEFT JOIN pg_catalog.pg_proc p
  ON p.oid = pg_catalog.to_regprocedure(e.signature)
ORDER BY e.signature;

SELECT 'bestiario_write_state' AS check_name, coalesce((
  SELECT md5(prosrc) = 'c3d605811d8dab7ac1954f1fcc210cf7'
    AND prosecdef AND proconfig @> ARRAY['search_path=pg_catalog']
    AND pg_catalog.pg_get_userbyid(proowner) = 'postgres'
  FROM pg_catalog.pg_proc WHERE oid = pg_catalog.to_regprocedure('private._write_state(text,jsonb)')
), false) AS ok
UNION ALL
SELECT 'tabla_privada_rls_y_permisos', coalesce((
  SELECT c.relrowsecurity AND NOT c.relforcerowsecurity
    AND pg_catalog.pg_get_userbyid(c.relowner) = 'postgres'
    AND NOT pg_catalog.has_table_privilege('authenticated', c.oid, 'SELECT,INSERT,UPDATE,DELETE')
    AND NOT pg_catalog.has_table_privilege('anon', c.oid, 'SELECT,INSERT,UPDATE,DELETE')
    AND NOT pg_catalog.has_table_privilege('service_role', c.oid, 'SELECT,INSERT,UPDATE,DELETE')
  FROM pg_catalog.pg_class c WHERE c.oid = pg_catalog.to_regclass('private.game_notifications')
), false)
UNION ALL
SELECT 'trigger_activo_y_correcto', EXISTS (
  SELECT 1 FROM pg_catalog.pg_trigger t
  WHERE t.tgrelid = pg_catalog.to_regclass('public.game_state')
    AND t.tgname = 'game_state_notify_challenge_response'
    AND NOT t.tgisinternal AND t.tgenabled = 'O' AND t.tgtype = 17
    AND t.tgfoid = pg_catalog.to_regprocedure('private._notify_challenge_response()')::oid
)
UNION ALL
SELECT 'unicidad_notificaciones', EXISTS (
  SELECT 1 FROM pg_catalog.pg_constraint c
  WHERE c.conrelid = pg_catalog.to_regclass('private.game_notifications')
    AND c.conname = 'game_notifications_unique_event' AND c.contype = 'u'
    AND pg_catalog.pg_get_constraintdef(c.oid) =
      'UNIQUE (game_state_id, recipient_user_id, event_type, related_event_type, related_event_id)'
);
