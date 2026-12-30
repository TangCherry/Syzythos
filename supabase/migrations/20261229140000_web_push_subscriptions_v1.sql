BEGIN;

DO $preflight$
DECLARE
  v_signature text;
BEGIN
  IF current_user <> 'postgres'
     OR pg_catalog.to_regclass('public.game_state') IS NULL
     OR pg_catalog.to_regclass('public.game_members') IS NULL
     OR pg_catalog.to_regprocedure('auth.uid()') IS NULL THEN
    RAISE EXCEPTION 'Web Push V1 requiere el esquema seguro de la partida.';
  END IF;
  IF pg_catalog.to_regclass('private.push_subscriptions') IS NOT NULL THEN
    RAISE EXCEPTION 'La tabla de suscripciones push ya existe.';
  END IF;
  FOREACH v_signature IN ARRAY ARRAY[
    'private._assert_push_member()',
    'private._validate_push_endpoint(text)',
    'private._validate_push_keys(text,text)',
    'public.register_push_subscription(text,text,text)',
    'public.get_push_subscription_status(text,text,text)',
    'public.remove_push_subscription(text)'
  ] LOOP
    IF pg_catalog.to_regprocedure(v_signature) IS NOT NULL THEN
      RAISE EXCEPTION 'La función % ya existe.', v_signature;
    END IF;
  END LOOP;
END
$preflight$;

CREATE TABLE private.push_subscriptions (
  endpoint text PRIMARY KEY
    CHECK (pg_catalog.length(endpoint) BETWEEN 9 AND 2048 AND endpoint ~ '^https://[^[:space:]]+$'),
  user_id uuid NOT NULL REFERENCES public.game_members(user_id) ON DELETE CASCADE,
  game_state_id text NOT NULL REFERENCES public.game_state(id) ON DELETE CASCADE,
  p256dh text NOT NULL CHECK (p256dh ~ '^[A-Za-z0-9_-]{87}$'),
  auth text NOT NULL CHECK (auth ~ '^[A-Za-z0-9_-]{22}$'),
  created_at timestamp with time zone NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  updated_at timestamp with time zone NOT NULL DEFAULT pg_catalog.clock_timestamp()
);

CREATE INDEX push_subscriptions_user_idx
  ON private.push_subscriptions (game_state_id, user_id);

ALTER TABLE private.push_subscriptions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE private.push_subscriptions FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION private._assert_push_member()
RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
  v_actor uuid := auth.uid();
BEGIN
  IF v_actor IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.game_members AS gm
    WHERE gm.user_id = v_actor AND gm.role IN ('dm', 'player')
  ) THEN
    RAISE EXCEPTION 'Se requiere una cuenta autorizada para esta partida.' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.game_state WHERE id = 'neo_main') THEN
    RAISE EXCEPTION 'No existe la partida configurada.' USING ERRCODE = 'P0002';
  END IF;
  RETURN v_actor;
END
$$;

CREATE FUNCTION private._validate_push_endpoint(p_endpoint text)
RETURNS void
LANGUAGE plpgsql IMMUTABLE SET search_path = pg_catalog
AS $$
BEGIN
  IF p_endpoint IS NULL OR pg_catalog.length(p_endpoint) NOT BETWEEN 9 AND 2048
     OR p_endpoint !~ '^https://[^[:space:]]+$' THEN
    RAISE EXCEPTION 'El endpoint push no es válido.' USING ERRCODE = '22023';
  END IF;
END
$$;

CREATE FUNCTION private._validate_push_keys(p_p256dh text, p_auth text)
RETURNS void
LANGUAGE plpgsql IMMUTABLE SET search_path = pg_catalog
AS $$
BEGIN
  IF p_p256dh IS NULL OR p_p256dh !~ '^[A-Za-z0-9_-]{87}$'
     OR p_auth IS NULL OR p_auth !~ '^[A-Za-z0-9_-]{22}$' THEN
    RAISE EXCEPTION 'Las claves de la suscripción push no son válidas.' USING ERRCODE = '22023';
  END IF;
END
$$;

CREATE FUNCTION public.register_push_subscription(p_endpoint text, p_p256dh text, p_auth text)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
  v_actor uuid := private._assert_push_member();
  v_owner uuid;
BEGIN
  PERFORM private._validate_push_endpoint(p_endpoint);
  PERFORM private._validate_push_keys(p_p256dh, p_auth);
  INSERT INTO private.push_subscriptions AS subscriptions
    (endpoint, user_id, game_state_id, p256dh, auth)
  VALUES (p_endpoint, v_actor, 'neo_main', p_p256dh, p_auth)
  ON CONFLICT (endpoint) DO UPDATE
    SET p256dh = EXCLUDED.p256dh,
        auth = EXCLUDED.auth,
        updated_at = pg_catalog.clock_timestamp()
    WHERE subscriptions.user_id = v_actor AND subscriptions.game_state_id = 'neo_main'
  RETURNING subscriptions.user_id INTO v_owner;
  IF v_owner IS NULL THEN
    RAISE EXCEPTION 'Esta suscripción pertenece a otra cuenta.' USING ERRCODE = '42501';
  END IF;
  RETURN pg_catalog.jsonb_build_object('registered', true);
END
$$;

CREATE FUNCTION public.get_push_subscription_status(p_endpoint text, p_p256dh text, p_auth text)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
  v_actor uuid := private._assert_push_member();
BEGIN
  PERFORM private._validate_push_endpoint(p_endpoint);
  PERFORM private._validate_push_keys(p_p256dh, p_auth);
  RETURN pg_catalog.jsonb_build_object('registered', EXISTS (
    SELECT 1 FROM private.push_subscriptions AS subscriptions
    WHERE subscriptions.endpoint = p_endpoint AND subscriptions.user_id = v_actor
      AND subscriptions.game_state_id = 'neo_main'
      AND subscriptions.p256dh = p_p256dh AND subscriptions.auth = p_auth
  ));
END
$$;

CREATE FUNCTION public.remove_push_subscription(p_endpoint text)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
  v_actor uuid := private._assert_push_member();
BEGIN
  PERFORM private._validate_push_endpoint(p_endpoint);
  DELETE FROM private.push_subscriptions
  WHERE endpoint = p_endpoint AND user_id = v_actor AND game_state_id = 'neo_main';
  RETURN pg_catalog.jsonb_build_object('removed', true);
END
$$;

REVOKE ALL ON FUNCTION private._assert_push_member() FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION private._validate_push_endpoint(text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION private._validate_push_keys(text,text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.register_push_subscription(text,text,text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.get_push_subscription_status(text,text,text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.remove_push_subscription(text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.register_push_subscription(text,text,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_push_subscription_status(text,text,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.remove_push_subscription(text) TO authenticated;

COMMIT;
