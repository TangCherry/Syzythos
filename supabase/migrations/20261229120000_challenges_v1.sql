BEGIN;

DO $preflight$
DECLARE
  v_signature text;
BEGIN
  IF current_user <> 'postgres'
     OR pg_catalog.to_regclass('public.game_state') IS NULL
     OR pg_catalog.to_regclass('private.game_rpc_receipts') IS NULL
     OR pg_catalog.to_regprocedure('private._lock_state(text,text)') IS NULL
     OR pg_catalog.to_regprocedure('private._check_revision(jsonb,integer)') IS NULL
     OR pg_catalog.to_regprocedure('private._prior_response(text,text,uuid,jsonb)') IS NULL
     OR pg_catalog.to_regprocedure('private._store_response(text,text,uuid,jsonb,jsonb)') IS NULL
     OR pg_catalog.to_regprocedure('private._write_state(text,jsonb)') IS NULL
     OR pg_catalog.to_regprocedure('private._response(jsonb,jsonb)') IS NULL THEN
    RAISE EXCEPTION 'Challenges V1 requiere el esquema y los helpers seguros de game_state.';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM pg_catalog.pg_proc AS p
    WHERE p.oid = pg_catalog.to_regprocedure('private._write_state(text,jsonb)')
      AND p.prosecdef
      AND p.proconfig @> ARRAY['search_path=pg_catalog']
      AND p.proowner = (SELECT oid FROM pg_catalog.pg_roles WHERE rolname = current_user)
  ) THEN
    RAISE EXCEPTION 'private._write_state no conserva SECURITY DEFINER, search_path o propietario.';
  END IF;

  FOREACH v_signature IN ARRAY ARRAY[
    'private._challenge_reward_catalog()',
    'private._challenge_state(jsonb)',
    'private._dm_send_challenge(text,text,text,integer,uuid)',
    'private._player_respond_challenge(text,uuid,text,integer,uuid)',
    'private._dm_complete_challenge(text,uuid,integer,integer,uuid)',
    'private._dm_cancel_challenge(text,uuid,integer,uuid)',
    'public.dm_send_challenge(text,text,integer,uuid)',
    'public.player_respond_challenge(uuid,text,integer,uuid)',
    'public.dm_complete_challenge(uuid,integer,integer,uuid)',
    'public.dm_cancel_challenge(uuid,integer,uuid)'
  ] LOOP
    IF pg_catalog.to_regprocedure(v_signature) IS NOT NULL THEN
      RAISE EXCEPTION 'La migración se detuvo porque ya existe %.', v_signature;
    END IF;
  END LOOP;
END
$preflight$;

CREATE FUNCTION private._challenge_reward_catalog()
RETURNS jsonb
LANGUAGE sql
IMMUTABLE
SET search_path = pg_catalog
AS $$
  SELECT '{
    "abrazo":{"kind":"fixed","xp":100},
    "animal-random":{"kind":"fixed","xp":500},
    "baile":{"kind":"none"},
    "batman":{"kind":"fixed","xp":200},
    "blushed":{"kind":"none"},
    "cancion":{"kind":"fixed","xp":100},
    "chiste-malo":{"kind":"variable"},
    "combo-breaker":{"kind":"fixed","xp":500},
    "comercial":{"kind":"fixed","xp":200},
    "comprame-algo":{"kind":"none"},
    "cuchara":{"kind":"fixed","xp":150},
    "dibujo":{"kind":"none"},
    "epic-voice":{"kind":"fixed","xp":50},
    "equilibrio":{"kind":"none"},
    "foto":{"kind":"none"},
    "girly-pose":{"kind":"fixed","xp":150},
    "hechizo":{"kind":"variable"},
    "jojo-pose":{"kind":"none"},
    "kaiju":{"kind":"variable"},
    "lectura-dramatica":{"kind":"fixed","xp":100},
    "lento":{"kind":"fixed","xp":80},
    "lobo":{"kind":"fixed","xp":200},
    "mago":{"kind":"fixed","xp":100},
    "maquillaje":{"kind":"options","xp":[100,300]},
    "miau":{"kind":"none"},
    "moco":{"kind":"fixed","xp":50},
    "musculos":{"kind":"none"},
    "neo-ego":{"kind":"fixed","xp":150},
    "opening":{"kind":"none"},
    "pasarela":{"kind":"fixed","xp":150},
    "pedito":{"kind":"fixed","xp":500},
    "perico":{"kind":"fixed","xp":200},
    "playera":{"kind":"fixed","xp":150},
    "proteina":{"kind":"fixed","xp":1000},
    "reto-a-la-dm":{"kind":"none"},
    "reto-improvisado":{"kind":"none"},
    "robot":{"kind":"fixed","xp":800},
    "ropa-interior":{"kind":"none"},
    "selfie":{"kind":"range","min":100,"max":300},
    "senalamiento":{"kind":"none"},
    "sin-reir":{"kind":"none"},
    "tennis":{"kind":"fixed","xp":300},
    "vaca":{"kind":"fixed","xp":200},
    "verdades":{"kind":"options","xp":[200,5]},
    "verguenza":{"kind":"fixed","xp":100}
  }'::jsonb
$$;

CREATE FUNCTION private._challenge_state(p_data jsonb)
RETURNS jsonb
LANGUAGE plpgsql
IMMUTABLE
SET search_path = pg_catalog
AS $$
DECLARE
  v_challenges jsonb;
  v_current jsonb;
  v_status text;
BEGIN
  IF NOT (p_data ? 'challenges') THEN
    RETURN pg_catalog.jsonb_build_object('current', NULL, 'history', '[]'::jsonb);
  END IF;

  v_challenges := p_data->'challenges';
  IF pg_catalog.jsonb_typeof(v_challenges) IS DISTINCT FROM 'object' THEN
    RAISE EXCEPTION 'El estado de challenges tiene un formato inválido.' USING ERRCODE = '22023';
  END IF;
  IF NOT (v_challenges ? 'current') THEN
    v_challenges := pg_catalog.jsonb_set(v_challenges, '{current}', 'null'::jsonb, true);
  END IF;
  IF NOT (v_challenges ? 'history') THEN
    v_challenges := pg_catalog.jsonb_set(v_challenges, '{history}', '[]'::jsonb, true);
  END IF;

  v_current := v_challenges->'current';
  IF v_current <> 'null'::jsonb THEN
    IF pg_catalog.jsonb_typeof(v_current) IS DISTINCT FROM 'object' THEN
      RAISE EXCEPTION 'El challenge actual tiene un formato inválido.' USING ERRCODE = '22023';
    END IF;
    v_status := v_current->>'status';
    IF v_status IS NULL
       OR v_status NOT IN ('sent', 'accepted')
       OR coalesce(v_current->>'challengeId', '') = ''
       OR NOT (private._challenge_reward_catalog() ? (v_current->>'challengeId'))
       OR coalesce(v_current->>'instanceId', '') !~
         '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
       OR pg_catalog.jsonb_typeof(v_current->'dmMessage') IS DISTINCT FROM 'string'
       OR pg_catalog.length(v_current->>'dmMessage') > 200
       OR pg_catalog.jsonb_typeof(v_current->'sentAt') IS DISTINCT FROM 'number'
       OR (v_current->>'sentAt')::numeric < 0
       OR (v_current->>'sentAt')::numeric <> pg_catalog.trunc((v_current->>'sentAt')::numeric) THEN
      RAISE EXCEPTION 'El challenge actual tiene un formato o estado inválido.' USING ERRCODE = '22023';
    END IF;
    PERFORM (v_current->>'instanceId')::uuid;
    IF v_status = 'sent'
       AND v_current->'respondedAt' IS DISTINCT FROM 'null'::jsonb THEN
      RAISE EXCEPTION 'La respuesta del challenge enviado tiene un formato inválido.' USING ERRCODE = '22023';
    END IF;
    IF v_status = 'accepted'
       AND (pg_catalog.jsonb_typeof(v_current->'respondedAt') IS DISTINCT FROM 'number'
         OR (v_current->>'respondedAt')::numeric < 0
         OR (v_current->>'respondedAt')::numeric <> pg_catalog.trunc((v_current->>'respondedAt')::numeric)) THEN
      RAISE EXCEPTION 'La aceptación del challenge tiene un formato inválido.' USING ERRCODE = '22023';
    END IF;
  END IF;

  IF pg_catalog.jsonb_typeof(v_challenges->'history') IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'El historial de challenges tiene un formato inválido.' USING ERRCODE = '22023';
  END IF;
  RETURN v_challenges;
END
$$;

CREATE FUNCTION private._dm_send_challenge(
  p_game_state_id text,
  p_challenge_id text,
  p_dm_message text,
  p_expected_revision integer,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
  v_data jsonb;
  v_challenges jsonb;
  v_current jsonb;
  v_message text := coalesce(p_dm_message, '');
  v_instance_id uuid;
  v_now bigint := pg_catalog.floor(extract(epoch FROM pg_catalog.clock_timestamp()) * 1000)::bigint;
  v_payload jsonb;
  v_response jsonb;
BEGIN
  v_data := private._lock_state(p_game_state_id, 'dm');
  v_payload := pg_catalog.jsonb_build_object(
    'challengeId', p_challenge_id, 'dmMessage', v_message,
    'expectedRevision', p_expected_revision
  );
  v_response := private._prior_response(p_game_state_id, 'dm_send_challenge', p_request_id, v_payload);
  IF v_response IS NOT NULL THEN RETURN v_response; END IF;
  PERFORM private._check_revision(v_data, p_expected_revision);

  IF p_challenge_id IS NULL
     OR NOT (private._challenge_reward_catalog() ? p_challenge_id)
     OR pg_catalog.length(v_message) > 200 THEN
    RAISE EXCEPTION 'El challenge o el mensaje solicitado no es válido.' USING ERRCODE = '22023';
  END IF;

  v_challenges := private._challenge_state(v_data);
  v_current := v_challenges->'current';
  IF v_current <> 'null'::jsonb THEN
    RAISE EXCEPTION 'Neo ya tiene un challenge activo.' USING ERRCODE = '23505';
  END IF;

  v_instance_id := pg_catalog.gen_random_uuid();
  v_current := pg_catalog.jsonb_build_object(
    'instanceId', v_instance_id,
    'challengeId', p_challenge_id,
    'status', 'sent',
    'dmMessage', v_message,
    'sentAt', v_now,
    'respondedAt', NULL
  );
  v_challenges := pg_catalog.jsonb_set(v_challenges, '{current}', v_current, true);
  v_data := pg_catalog.jsonb_set(v_data, '{challenges}', v_challenges, true);
  v_data := private._write_state(p_game_state_id, v_data);
  v_response := private._response(v_data, pg_catalog.jsonb_build_object(
    'sent', true, 'instanceId', v_instance_id, 'challengeId', p_challenge_id
  ));
  RETURN private._store_response(p_game_state_id, 'dm_send_challenge', p_request_id, v_payload, v_response);
END
$$;

CREATE FUNCTION private._player_respond_challenge(
  p_game_state_id text,
  p_instance_id uuid,
  p_response text,
  p_expected_revision integer,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
  v_data jsonb;
  v_challenges jsonb;
  v_current jsonb;
  v_history jsonb;
  v_now bigint := pg_catalog.floor(extract(epoch FROM pg_catalog.clock_timestamp()) * 1000)::bigint;
  v_payload jsonb;
  v_response jsonb;
BEGIN
  v_data := private._lock_state(p_game_state_id, 'player');
  v_payload := pg_catalog.jsonb_build_object(
    'instanceId', p_instance_id, 'response', p_response,
    'expectedRevision', p_expected_revision
  );
  v_response := private._prior_response(p_game_state_id, 'player_respond_challenge', p_request_id, v_payload);
  IF v_response IS NOT NULL THEN RETURN v_response; END IF;
  PERFORM private._check_revision(v_data, p_expected_revision);

  IF p_instance_id IS NULL OR p_response IS NULL OR p_response NOT IN ('accepted', 'rejected') THEN
    RAISE EXCEPTION 'La respuesta o instancia del challenge no es válida.' USING ERRCODE = '22023';
  END IF;
  v_challenges := private._challenge_state(v_data);
  v_current := v_challenges->'current';
  IF v_current = 'null'::jsonb
     OR v_current->>'instanceId' IS DISTINCT FROM p_instance_id::text
     OR v_current->>'status' IS DISTINCT FROM 'sent' THEN
    RAISE EXCEPTION 'El challenge ya no está disponible para responder.' USING ERRCODE = '22023';
  END IF;

  v_current := pg_catalog.jsonb_set(v_current, '{respondedAt}', pg_catalog.to_jsonb(v_now), true);
  IF p_response = 'accepted' THEN
    v_current := pg_catalog.jsonb_set(v_current, '{status}', '"accepted"'::jsonb, true);
    v_challenges := pg_catalog.jsonb_set(v_challenges, '{current}', v_current, true);
  ELSE
    v_current := pg_catalog.jsonb_set(v_current, '{status}', '"rejected"'::jsonb, true);
    v_current := pg_catalog.jsonb_set(v_current, '{resolvedAt}', pg_catalog.to_jsonb(v_now), true);
    v_current := pg_catalog.jsonb_set(v_current, '{xpAwarded}', '0'::jsonb, true);
    v_history := v_challenges->'history';
    v_challenges := pg_catalog.jsonb_set(v_challenges, '{history}', v_history || pg_catalog.jsonb_build_array(v_current), true);
    v_challenges := pg_catalog.jsonb_set(v_challenges, '{current}', 'null'::jsonb, true);
  END IF;

  v_data := pg_catalog.jsonb_set(v_data, '{challenges}', v_challenges, true);
  v_data := private._write_state(p_game_state_id, v_data);
  v_response := private._response(v_data, pg_catalog.jsonb_build_object(
    'instanceId', p_instance_id, 'status', p_response
  ));
  RETURN private._store_response(p_game_state_id, 'player_respond_challenge', p_request_id, v_payload, v_response);
END
$$;

CREATE FUNCTION private._dm_complete_challenge(
  p_game_state_id text,
  p_instance_id uuid,
  p_reward_xp integer,
  p_expected_revision integer,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
  v_data jsonb;
  v_challenges jsonb;
  v_current jsonb;
  v_history jsonb;
  v_rule jsonb;
  v_kind text;
  v_awarded_xp integer := 0;
  v_new_xp bigint;
  v_valid_option boolean;
  v_now bigint := pg_catalog.floor(extract(epoch FROM pg_catalog.clock_timestamp()) * 1000)::bigint;
  v_payload jsonb;
  v_response jsonb;
BEGIN
  v_data := private._lock_state(p_game_state_id, 'dm');
  v_payload := pg_catalog.jsonb_build_object(
    'instanceId', p_instance_id, 'rewardXp', p_reward_xp,
    'expectedRevision', p_expected_revision
  );
  v_response := private._prior_response(p_game_state_id, 'dm_complete_challenge', p_request_id, v_payload);
  IF v_response IS NOT NULL THEN RETURN v_response; END IF;
  PERFORM private._check_revision(v_data, p_expected_revision);

  IF p_instance_id IS NULL THEN
    RAISE EXCEPTION 'Se requiere el identificador de instancia del challenge.' USING ERRCODE = '22023';
  END IF;
  v_challenges := private._challenge_state(v_data);
  v_current := v_challenges->'current';
  IF v_current = 'null'::jsonb
     OR v_current->>'instanceId' IS DISTINCT FROM p_instance_id::text
     OR v_current->>'status' IS DISTINCT FROM 'accepted' THEN
    RAISE EXCEPTION 'Solo se puede completar el challenge aceptado que sigue activo.' USING ERRCODE = '22023';
  END IF;

  v_rule := private._challenge_reward_catalog()->(v_current->>'challengeId');
  v_kind := v_rule->>'kind';
  IF v_kind = 'fixed' THEN
    IF p_reward_xp IS NOT NULL THEN
      RAISE EXCEPTION 'La recompensa fija se asigna automáticamente.' USING ERRCODE = '22023';
    END IF;
    v_awarded_xp := (v_rule->>'xp')::integer;
  ELSIF v_kind = 'variable' THEN
    IF p_reward_xp IS NULL OR p_reward_xp < 0 THEN
      RAISE EXCEPTION 'Este challenge requiere una cantidad de XP válida.' USING ERRCODE = '22023';
    END IF;
    v_awarded_xp := p_reward_xp;
  ELSIF v_kind = 'options' THEN
    SELECT EXISTS (
      SELECT 1
      FROM pg_catalog.jsonb_array_elements_text(v_rule->'xp') AS choice(value)
      WHERE choice.value = p_reward_xp::text
    ) INTO v_valid_option;
    IF p_reward_xp IS NULL OR NOT v_valid_option THEN
      RAISE EXCEPTION 'La cantidad de XP no es una opción permitida para este challenge.' USING ERRCODE = '22023';
    END IF;
    v_awarded_xp := p_reward_xp;
  ELSIF v_kind = 'range' THEN
    IF p_reward_xp IS NULL
       OR p_reward_xp < (v_rule->>'min')::integer
       OR p_reward_xp > (v_rule->>'max')::integer THEN
      RAISE EXCEPTION 'La cantidad de XP está fuera del rango permitido para este challenge.' USING ERRCODE = '22023';
    END IF;
    v_awarded_xp := p_reward_xp;
  ELSIF v_kind = 'none' THEN
    IF p_reward_xp IS NOT NULL THEN
      RAISE EXCEPTION 'Este challenge no asigna XP automáticamente.' USING ERRCODE = '22023';
    END IF;
  ELSE
    RAISE EXCEPTION 'No existe una regla de recompensa para este challenge.' USING ERRCODE = '22023';
  END IF;

  v_new_xp := (v_data#>>'{hero,xp}')::bigint + v_awarded_xp::bigint;
  IF v_new_xp > 2147483647 THEN
    RAISE EXCEPTION 'La recompensa excede el límite de XP admitido.' USING ERRCODE = '22023';
  END IF;
  v_data := pg_catalog.jsonb_set(v_data, '{hero,xp}', pg_catalog.to_jsonb(v_new_xp::integer), true);

  v_current := pg_catalog.jsonb_set(v_current, '{status}', '"completed"'::jsonb, true);
  v_current := pg_catalog.jsonb_set(v_current, '{resolvedAt}', pg_catalog.to_jsonb(v_now), true);
  v_current := pg_catalog.jsonb_set(v_current, '{xpAwarded}', pg_catalog.to_jsonb(v_awarded_xp), true);
  v_history := v_challenges->'history';
  v_challenges := pg_catalog.jsonb_set(v_challenges, '{history}', v_history || pg_catalog.jsonb_build_array(v_current), true);
  v_challenges := pg_catalog.jsonb_set(v_challenges, '{current}', 'null'::jsonb, true);
  v_data := pg_catalog.jsonb_set(v_data, '{challenges}', v_challenges, true);
  v_data := private._write_state(p_game_state_id, v_data);
  v_response := private._response(v_data, pg_catalog.jsonb_build_object(
    'completed', true, 'instanceId', p_instance_id, 'xpAwarded', v_awarded_xp
  ));
  RETURN private._store_response(p_game_state_id, 'dm_complete_challenge', p_request_id, v_payload, v_response);
END
$$;

CREATE FUNCTION private._dm_cancel_challenge(
  p_game_state_id text,
  p_instance_id uuid,
  p_expected_revision integer,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
  v_data jsonb;
  v_challenges jsonb;
  v_current jsonb;
  v_history jsonb;
  v_now bigint := pg_catalog.floor(extract(epoch FROM pg_catalog.clock_timestamp()) * 1000)::bigint;
  v_payload jsonb;
  v_response jsonb;
BEGIN
  v_data := private._lock_state(p_game_state_id, 'dm');
  v_payload := pg_catalog.jsonb_build_object(
    'instanceId', p_instance_id, 'expectedRevision', p_expected_revision
  );
  v_response := private._prior_response(p_game_state_id, 'dm_cancel_challenge', p_request_id, v_payload);
  IF v_response IS NOT NULL THEN RETURN v_response; END IF;
  PERFORM private._check_revision(v_data, p_expected_revision);

  IF p_instance_id IS NULL THEN
    RAISE EXCEPTION 'Se requiere el identificador de instancia del challenge.' USING ERRCODE = '22023';
  END IF;
  v_challenges := private._challenge_state(v_data);
  v_current := v_challenges->'current';
  IF v_current = 'null'::jsonb
     OR v_current->>'instanceId' IS DISTINCT FROM p_instance_id::text
     OR v_current->>'status' IS DISTINCT FROM 'accepted' THEN
    RAISE EXCEPTION 'Solo se puede cancelar el challenge aceptado que sigue activo.' USING ERRCODE = '22023';
  END IF;

  v_current := pg_catalog.jsonb_set(v_current, '{status}', '"cancelled"'::jsonb, true);
  v_current := pg_catalog.jsonb_set(v_current, '{resolvedAt}', pg_catalog.to_jsonb(v_now), true);
  v_current := pg_catalog.jsonb_set(v_current, '{xpAwarded}', '0'::jsonb, true);
  v_history := v_challenges->'history';
  v_challenges := pg_catalog.jsonb_set(v_challenges, '{history}', v_history || pg_catalog.jsonb_build_array(v_current), true);
  v_challenges := pg_catalog.jsonb_set(v_challenges, '{current}', 'null'::jsonb, true);
  v_data := pg_catalog.jsonb_set(v_data, '{challenges}', v_challenges, true);
  v_data := private._write_state(p_game_state_id, v_data);
  v_response := private._response(v_data, pg_catalog.jsonb_build_object(
    'cancelled', true, 'instanceId', p_instance_id, 'xpAwarded', 0
  ));
  RETURN private._store_response(p_game_state_id, 'dm_cancel_challenge', p_request_id, v_payload, v_response);
END
$$;

CREATE FUNCTION public.dm_send_challenge(
  p_challenge_id text,
  p_dm_message text,
  p_expected_revision integer,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
  SELECT private._dm_send_challenge('neo_main', $1, $2, $3, $4)
$$;

CREATE FUNCTION public.player_respond_challenge(
  p_instance_id uuid,
  p_response text,
  p_expected_revision integer,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
  SELECT private._player_respond_challenge('neo_main', $1, $2, $3, $4)
$$;

CREATE FUNCTION public.dm_complete_challenge(
  p_instance_id uuid,
  p_reward_xp integer,
  p_expected_revision integer,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
  SELECT private._dm_complete_challenge('neo_main', $1, $2, $3, $4)
$$;

CREATE FUNCTION public.dm_cancel_challenge(
  p_instance_id uuid,
  p_expected_revision integer,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
  SELECT private._dm_cancel_challenge('neo_main', $1, $2, $3)
$$;

REVOKE ALL ON FUNCTION private._challenge_reward_catalog() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private._challenge_state(jsonb) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private._dm_send_challenge(text,text,text,integer,uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private._player_respond_challenge(text,uuid,text,integer,uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private._dm_complete_challenge(text,uuid,integer,integer,uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private._dm_cancel_challenge(text,uuid,integer,uuid) FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION public.dm_send_challenge(text,text,integer,uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.player_respond_challenge(uuid,text,integer,uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.dm_complete_challenge(uuid,integer,integer,uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.dm_cancel_challenge(uuid,integer,uuid) FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.dm_send_challenge(text,text,integer,uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.player_respond_challenge(uuid,text,integer,uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.dm_complete_challenge(uuid,integer,integer,uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.dm_cancel_challenge(uuid,integer,uuid) TO authenticated;

COMMIT;
