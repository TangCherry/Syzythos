-- Solo lectura. Confirmar el proyecto en el Dashboard antes de ejecutar.
-- Todos los resultados deben ser true; cualquier error o false detiene el despliegue.
WITH expected(signature, source_md5, definer) AS (
  VALUES
    ('private._assert_role(text)', 'ff9b2baac671340f41abad47d662a335', true),
    ('private._normalize_state(jsonb)', '66a727c3cb21c34a6f3028a8ed0a223a', false),
    ('private._lock_state(text,text)', '98bf8d0328b0b92498c2bb31f81e906f', true),
    ('private._check_revision(jsonb,integer)', '2eb8be88c54792891bfe9eed1d5ae788', false),
    ('private._prior_response(text,text,uuid,jsonb)', '494da6ad8b27d4e1b4bef32a407faeb8', true),
    ('private._store_response(text,text,uuid,jsonb,jsonb)', '3e6ba838213fa1c37c17200338fc5e1a', true),
    ('private._write_state(text,jsonb)', 'c3d605811d8dab7ac1954f1fcc210cf7', true),
    ('private._response(jsonb,jsonb)', '35579308f29d37647c019f0562a9d45e', false)
), checks(check_name, ok) AS (
  SELECT '01_ejecutor_postgres', current_user = 'postgres'
  UNION ALL
  SELECT '02_dependencias_y_versiones_exactas', coalesce(bool_and(
    p.oid IS NOT NULL AND md5(p.prosrc) = e.source_md5
    AND p.prosecdef = e.definer
    AND p.proconfig @> ARRAY['search_path=pg_catalog']
    AND pg_catalog.pg_get_userbyid(p.proowner) = 'postgres'
    AND NOT pg_catalog.has_function_privilege('authenticated', p.oid, 'EXECUTE')
    AND NOT pg_catalog.has_function_privilege('anon', p.oid, 'EXECUTE')
  ), false)
  FROM expected e LEFT JOIN pg_catalog.pg_proc p
    ON p.oid = pg_catalog.to_regprocedure(e.signature)
  UNION ALL
  SELECT '03_auth_y_roles_existen',
    pg_catalog.to_regclass('auth.users') IS NOT NULL
    AND pg_catalog.to_regprocedure('auth.uid()') IS NOT NULL
    AND pg_catalog.to_regrole('anon') IS NOT NULL
    AND pg_catalog.to_regrole('authenticated') IS NOT NULL
    AND pg_catalog.to_regrole('service_role') IS NOT NULL
  UNION ALL
  SELECT '04_privacidad_esquema_y_estado',
    NOT pg_catalog.has_schema_privilege('anon', 'private', 'USAGE')
    AND NOT pg_catalog.has_schema_privilege('authenticated', 'private', 'USAGE')
    AND pg_catalog.has_table_privilege('authenticated', 'public.game_state', 'SELECT')
    AND pg_catalog.has_table_privilege('authenticated', 'public.game_members', 'SELECT')
    AND NOT pg_catalog.has_table_privilege('authenticated', 'public.game_state', 'INSERT,UPDATE,DELETE')
    AND NOT pg_catalog.has_table_privilege('anon', 'public.game_state', 'INSERT,UPDATE,DELETE')
    AND NOT pg_catalog.has_table_privilege('authenticated', 'private.game_rpc_receipts', 'SELECT,INSERT,UPDATE,DELETE')
    AND NOT pg_catalog.has_table_privilege('anon', 'private.game_rpc_receipts', 'SELECT,INSERT,UPDATE,DELETE')
  UNION ALL
  SELECT '05_rls_habilitado', count(*) = 3
    AND coalesce(bool_and(c.relrowsecurity AND NOT c.relforcerowsecurity), false)
  FROM pg_catalog.pg_class c WHERE c.oid IN (
    pg_catalog.to_regclass('public.game_state'),
    pg_catalog.to_regclass('public.game_members'),
    pg_catalog.to_regclass('private.game_rpc_receipts')
  )
  UNION ALL
  SELECT '06_partida_unica_y_formato',
    count(*) = 1 AND coalesce(bool_and(
      pg_catalog.jsonb_typeof(data) = 'object'
      AND pg_catalog.jsonb_typeof(data->'hero') = 'object'
      AND pg_catalog.jsonb_typeof(data->'inventory') = 'array'
      AND pg_catalog.jsonb_typeof(data->'battles') = 'object'
      AND NOT (data ? 'challenges')
    ), false)
  FROM public.game_state WHERE id = 'neo_main'
  UNION ALL
  SELECT '07_roles_dm_y_player', count(*) FILTER (WHERE role = 'dm') >= 1
    AND count(*) FILTER (WHERE role = 'player') >= 1
  FROM public.game_members
  UNION ALL
  SELECT '08_sin_colisiones_de_funciones', bool_and(pg_catalog.to_regprocedure(signature) IS NULL)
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
  SELECT '09_sin_tabla_ni_trigger_de_notificaciones',
    pg_catalog.to_regclass('private.game_notifications') IS NULL
    AND NOT EXISTS (
      SELECT 1 FROM pg_catalog.pg_trigger
      WHERE tgrelid = pg_catalog.to_regclass('public.game_state')
        AND tgname = 'game_state_notify_challenge_response' AND NOT tgisinternal
    )
  UNION ALL
  SELECT '10_recibos_sin_operaciones_challenge', NOT EXISTS (
    SELECT 1 FROM private.game_rpc_receipts WHERE game_state_id = 'neo_main'
      AND operation IN ('dm_send_challenge', 'player_respond_challenge',
                        'dm_complete_challenge', 'dm_cancel_challenge')
  )
  UNION ALL
  SELECT '11_estado_normalizable', coalesce((
    SELECT pg_catalog.jsonb_typeof(private._normalize_state(data)) = 'object'
    FROM public.game_state WHERE id = 'neo_main'
  ), false)
  UNION ALL
  SELECT '12_membresias_clave_unica', EXISTS (
    SELECT 1 FROM pg_catalog.pg_constraint c
    WHERE c.conrelid = pg_catalog.to_regclass('public.game_members')
      AND c.contype IN ('p', 'u') AND NOT c.condeferrable
      AND pg_catalog.pg_get_constraintdef(c.oid) IN ('PRIMARY KEY (user_id)', 'UNIQUE (user_id)')
  )
  UNION ALL
  SELECT '13_recibos_clave_idempotente', EXISTS (
    SELECT 1 FROM pg_catalog.pg_constraint c
    WHERE c.conrelid = pg_catalog.to_regclass('private.game_rpc_receipts')
      AND c.contype IN ('p', 'u') AND NOT c.condeferrable
      AND pg_catalog.pg_get_constraintdef(c.oid) IN (
        'PRIMARY KEY (game_state_id, user_id, operation, request_id)',
        'UNIQUE (game_state_id, user_id, operation, request_id)'
      )
  )
  UNION ALL
  SELECT '14_partida_clave_unica', EXISTS (
    SELECT 1 FROM pg_catalog.pg_constraint c
    WHERE c.conrelid = pg_catalog.to_regclass('public.game_state')
      AND c.contype IN ('p', 'u') AND NOT c.condeferrable
      AND pg_catalog.pg_get_constraintdef(c.oid) IN ('PRIMARY KEY (id)', 'UNIQUE (id)')
  )
)
SELECT check_name, coalesce(ok, false) AS ok FROM checks ORDER BY check_name;
