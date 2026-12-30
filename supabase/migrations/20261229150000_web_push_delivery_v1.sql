BEGIN;

DO $preflight$
BEGIN
  IF current_user <> 'postgres'
     OR pg_catalog.to_regclass('private.push_subscriptions') IS NULL
     OR pg_catalog.to_regclass('public.game_members') IS NULL
     OR pg_catalog.to_regclass('public.game_state') IS NULL
     OR pg_catalog.to_regrole('service_role') IS NULL THEN
    RAISE EXCEPTION 'El envío push requiere la migración de suscripciones y el esquema seguro.';
  END IF;
  IF pg_catalog.to_regclass('private.push_test_limits') IS NOT NULL
     OR pg_catalog.to_regprocedure('public._push_test_subscriptions(uuid)') IS NOT NULL
     OR pg_catalog.to_regprocedure('public._remove_expired_push_subscription(uuid,text,timestamp with time zone)') IS NOT NULL THEN
    RAISE EXCEPTION 'Los objetos del envío push ya existen.';
  END IF;
END
$preflight$;

CREATE TABLE private.push_test_limits (
  user_id uuid PRIMARY KEY REFERENCES public.game_members(user_id) ON DELETE CASCADE,
  requested_at timestamp with time zone NOT NULL
);
ALTER TABLE private.push_test_limits ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE private.push_test_limits FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION public._push_test_subscriptions(p_actor uuid)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
  v_role text;
  v_claimed timestamp with time zone;
  v_subscriptions jsonb;
BEGIN
  SELECT gm.role INTO v_role FROM public.game_members AS gm
  WHERE gm.user_id = p_actor AND gm.role IN ('dm', 'player');
  IF v_role IS NULL THEN
    RETURN pg_catalog.jsonb_build_object('status', 'forbidden');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.game_state WHERE id = 'neo_main') THEN
    RAISE EXCEPTION 'No existe la partida configurada.' USING ERRCODE = 'P0002';
  END IF;

  INSERT INTO private.push_test_limits AS limits (user_id, requested_at)
  VALUES (p_actor, pg_catalog.clock_timestamp())
  ON CONFLICT (user_id) DO UPDATE SET requested_at = EXCLUDED.requested_at
    WHERE limits.requested_at <= EXCLUDED.requested_at - interval '1 minute'
  RETURNING requested_at INTO v_claimed;
  IF v_claimed IS NULL THEN
    RETURN pg_catalog.jsonb_build_object('status', 'rate_limited');
  END IF;

  SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
    'endpoint', subscriptions.endpoint,
    'p256dh', subscriptions.p256dh,
    'auth', subscriptions.auth,
    'updated_at', subscriptions.updated_at
  )), '[]'::jsonb)
  INTO v_subscriptions
  FROM private.push_subscriptions AS subscriptions
  WHERE subscriptions.user_id = p_actor AND subscriptions.game_state_id = 'neo_main';
  RETURN pg_catalog.jsonb_build_object('status', 'ok', 'role', v_role, 'subscriptions', v_subscriptions);
END
$$;

CREATE FUNCTION public._remove_expired_push_subscription(
  p_actor uuid, p_endpoint text, p_updated_at timestamp with time zone
)
RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
BEGIN
  DELETE FROM private.push_subscriptions
  WHERE user_id = p_actor AND game_state_id = 'neo_main'
    AND endpoint = p_endpoint AND updated_at = p_updated_at;
  RETURN FOUND;
END
$$;

REVOKE ALL ON FUNCTION public._push_test_subscriptions(uuid) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public._remove_expired_push_subscription(uuid,text,timestamp with time zone)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public._push_test_subscriptions(uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public._remove_expired_push_subscription(uuid,text,timestamp with time zone) TO service_role;

COMMIT;
