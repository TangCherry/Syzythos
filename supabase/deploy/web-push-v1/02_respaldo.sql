-- SOLO LECTURA. Pausar TODAS las escrituras mientras se exporta y compara.
-- Ejecutar cada SELECT por separado y exportar TODOS los resultados fuera de Git.
-- Contienen datos privados: no pegar en el chat ni subirlos a terceros.
SELECT * FROM public.game_state WHERE id = 'neo_main';

SELECT * FROM private.game_rpc_receipts ORDER BY game_state_id, user_id, operation, request_id;

SELECT * FROM private.game_notifications ORDER BY created_at, id;

-- Definiciones y configuración de triggers y funciones de las tablas afectadas.
SELECT n.nspname AS table_schema, c.relname AS table_name, t.tgname,
  pg_catalog.pg_get_triggerdef(t.oid, true) AS definition, t.tgenabled,
  pg_catalog.pg_get_functiondef(t.tgfoid) AS function_definition,
  p.proowner::regrole::text AS function_owner, p.proconfig, p.proacl
FROM pg_catalog.pg_trigger t
JOIN pg_catalog.pg_class c ON c.oid = t.tgrelid
JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
JOIN pg_catalog.pg_proc p ON p.oid = t.tgfoid
WHERE NOT t.tgisinternal AND t.tgrelid IN (
  'public.game_state'::regclass, 'private.game_rpc_receipts'::regclass,
  'private.game_notifications'::regclass)
ORDER BY 1, 2, 3;

SELECT p.oid::regprocedure::text AS signature, pg_catalog.pg_get_functiondef(p.oid) AS definition,
  p.proowner::regrole::text AS owner, p.proconfig, p.proacl
FROM pg_catalog.pg_proc p
WHERE p.oid IN (
  pg_catalog.to_regprocedure('private._write_state(text,jsonb)'),
  pg_catalog.to_regprocedure('private._store_response(text,text,uuid,jsonb,jsonb)'),
  pg_catalog.to_regprocedure('private._dm_send_challenge(text,text,text,integer,uuid)'),
  pg_catalog.to_regprocedure('private._player_respond_challenge(text,uuid,text,integer,uuid)'))
ORDER BY 1;

SELECT n.nspname, c.relname, c.relowner::regrole::text AS owner, c.relrowsecurity,
  c.relforcerowsecurity, c.relacl, pg_catalog.obj_description(c.oid) AS comment
FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
WHERE c.oid IN ('public.game_state'::regclass, 'public.game_members'::regclass,
  'private.game_rpc_receipts'::regclass, 'private.game_notifications'::regclass)
ORDER BY 1, 2;

SELECT schemaname, tablename, policyname, permissive, roles, cmd, qual, with_check
FROM pg_catalog.pg_policies
WHERE (schemaname, tablename) IN (('public', 'game_state'), ('public', 'game_members'),
  ('private', 'game_rpc_receipts'), ('private', 'game_notifications'))
ORDER BY 1, 2, 3;

SELECT c.conrelid::regclass::text AS table_name, c.conname, pg_catalog.pg_get_constraintdef(c.oid) AS definition
FROM pg_catalog.pg_constraint c
WHERE c.conrelid IN ('public.game_state'::regclass, 'public.game_members'::regclass,
  'private.game_rpc_receipts'::regclass, 'private.game_notifications'::regclass)
ORDER BY 1, 2;

SELECT schemaname, tablename, indexname, indexdef FROM pg_catalog.pg_indexes
WHERE (schemaname, tablename) IN (('public', 'game_state'), ('public', 'game_members'),
  ('private', 'game_rpc_receipts'), ('private', 'game_notifications'))
ORDER BY 1, 2, 3;

-- Guardar estas huellas y repetirlas con el mismo tráfico pausado en postflight.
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
