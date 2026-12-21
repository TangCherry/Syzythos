-- Match the audited V1 privileges on Muscules objects in a dedicated project.
DO $preflight$
BEGIN
  IF current_user <> 'postgres' THEN
    RAISE EXCEPTION 'V1 permissions require the postgres owner.';
  END IF;
  IF EXISTS (
    SELECT 1
    FROM (VALUES ('anon'), ('authenticated'), ('service_role')) AS expected(role_name)
    WHERE NOT pg_catalog.has_schema_privilege(expected.role_name, 'public', 'USAGE')
       OR pg_catalog.has_schema_privilege(expected.role_name, 'public', 'CREATE')
  ) THEN
    RAISE EXCEPTION 'The public schema privileges do not match the audited prerequisites.';
  END IF;
END
$preflight$;

REVOKE ALL ON TABLE public.game_members, public.game_state
FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON TABLE public.game_members, public.game_state TO authenticated;
GRANT TRUNCATE, REFERENCES, TRIGGER, MAINTAIN ON TABLE public.game_members, public.game_state TO service_role;

REVOKE ALL ON SCHEMA private FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON TABLE private.game_rpc_receipts FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA private FROM PUBLIC, anon, authenticated, service_role;

REVOKE ALL ON FUNCTION public.dm_update_hero(integer, integer, integer, integer, integer, uuid)
FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.dm_grant_item(text, integer, uuid)
FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.dm_remove_item(integer, integer, uuid)
FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.dm_activate_encounter(text, text, integer, uuid)
FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.player_combat_turn(uuid, integer, uuid)
FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.player_use_item(uuid, integer, integer, uuid)
FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.player_claim_reward(uuid, integer, uuid)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.dm_update_hero(integer, integer, integer, integer, integer, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.dm_grant_item(text, integer, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.dm_remove_item(integer, integer, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.dm_activate_encounter(text, text, integer, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.player_combat_turn(uuid, integer, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.player_use_item(uuid, integer, integer, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.player_claim_reward(uuid, integer, uuid) TO authenticated;
