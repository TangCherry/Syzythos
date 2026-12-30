BEGIN;

DO $preflight$
BEGIN
  IF current_user <> 'postgres'
     OR pg_catalog.to_regclass('public.game_state') IS NULL
     OR pg_catalog.to_regclass('public.game_members') IS NULL
     OR pg_catalog.to_regclass('private.game_rpc_receipts') IS NULL
     OR pg_catalog.to_regclass('private.game_notifications') IS NULL
     OR pg_catalog.to_regclass('private.push_subscriptions') IS NULL
     OR pg_catalog.to_regprocedure('public._remove_expired_push_subscription(uuid,text,timestamp with time zone)') IS NULL
     OR pg_catalog.to_regrole('service_role') IS NULL THEN
    RAISE EXCEPTION 'Los eventos push requieren las migraciones anteriores de Challenges, notificaciones y suscripciones.';
  END IF;
  IF pg_catalog.to_regclass('private.push_events') IS NOT NULL
     OR pg_catalog.to_regclass('private.push_deliveries') IS NOT NULL
     OR pg_catalog.to_regprocedure('private._enqueue_push(text,text,text,text,text,text,text)') IS NOT NULL
     OR pg_catalog.to_regprocedure('private._push_state_events()') IS NOT NULL
     OR pg_catalog.to_regprocedure('private._push_challenge_response()') IS NOT NULL
     OR pg_catalog.to_regprocedure('private._push_gift_receipt()') IS NOT NULL
     OR pg_catalog.to_regprocedure('public._claim_push_deliveries()') IS NOT NULL
     OR pg_catalog.to_regprocedure('public._finish_push_delivery(uuid,text)') IS NOT NULL THEN
    RAISE EXCEPTION 'Los objetos de eventos push ya existen.';
  END IF;
END
$preflight$;

CREATE TABLE private.push_events (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  game_state_id text NOT NULL REFERENCES public.game_state(id) ON DELETE CASCADE,
  recipient_user_id uuid NOT NULL REFERENCES public.game_members(user_id) ON DELETE CASCADE,
  event_type text NOT NULL,
  event_key text NOT NULL,
  title text NOT NULL,
  message text NOT NULL,
  destination text NOT NULL,
  created_at timestamp with time zone NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  UNIQUE (game_state_id, recipient_user_id, event_type, event_key)
);

CREATE TABLE private.push_deliveries (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  event_id uuid NOT NULL REFERENCES private.push_events(id) ON DELETE CASCADE,
  endpoint text NOT NULL,
  subscription_updated_at timestamp with time zone NOT NULL,
  state text NOT NULL DEFAULT 'pending'
    CHECK (state IN ('pending', 'attempted', 'sent', 'expired', 'failed', 'skipped')),
  created_at timestamp with time zone NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  attempted_at timestamp with time zone,
  finished_at timestamp with time zone,
  UNIQUE (event_id, endpoint)
);
CREATE INDEX push_deliveries_pending_idx ON private.push_deliveries (created_at, id) WHERE state = 'pending';
ALTER TABLE private.push_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.push_deliveries ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE private.push_events, private.push_deliveries FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION private._enqueue_push(
  p_game text, p_role text, p_type text, p_key text, p_title text, p_message text, p_destination text
)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
  v_recipient uuid;
  v_event uuid;
BEGIN
  IF p_game <> 'neo_main' OR p_role NOT IN ('dm', 'player') THEN
    RAISE EXCEPTION 'Destinatario push no válido.';
  END IF;
  FOR v_recipient IN SELECT user_id FROM public.game_members WHERE role = p_role LOOP
    v_event := NULL;
    INSERT INTO private.push_events (game_state_id, recipient_user_id, event_type, event_key, title, message, destination)
    VALUES (p_game, v_recipient, p_type, p_key, p_title, p_message, p_destination)
    ON CONFLICT (game_state_id, recipient_user_id, event_type, event_key) DO NOTHING
    RETURNING id INTO v_event;
    IF v_event IS NOT NULL THEN
      INSERT INTO private.push_deliveries (event_id, endpoint, subscription_updated_at)
      SELECT v_event, endpoint, updated_at FROM private.push_subscriptions
      WHERE user_id = v_recipient AND game_state_id = p_game;
    END IF;
  END LOOP;
END
$$;

CREATE FUNCTION private._push_state_events()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
  v_role text;
  v_old_id text := OLD.data #>> '{currentEncounter,encounterId}';
  v_new_id text := NEW.data #>> '{currentEncounter,encounterId}';
  v_old_battle jsonb;
  v_battle jsonb;
  v_old_challenge jsonb := OLD.data #> '{challenges,current}';
  v_challenge jsonb := NEW.data #> '{challenges,current}';
BEGIN
  IF NEW.id <> 'neo_main' THEN RETURN NEW; END IF;
  SELECT role INTO v_role FROM public.game_members WHERE user_id = auth.uid();
  IF v_role NOT IN ('dm', 'player') OR v_role IS NULL THEN RETURN NEW; END IF;

  IF v_role = 'dm' AND v_new_id IS NOT NULL AND v_new_id IS DISTINCT FROM v_old_id THEN
    PERFORM private._enqueue_push(NEW.id, 'player', 'encounter.activated', v_new_id,
      '¡Un enemigo se aproxima!', 'Cherry activó un encuentro.', 'combate.html');
  END IF;

  IF v_new_id IS NOT NULL THEN
    v_battle := NEW.data->'battles'->v_new_id;
    v_old_battle := OLD.data->'battles'->v_new_id;
    IF v_old_battle->>'status' = 'active' THEN
      IF v_battle->>'status' = 'won' THEN
        PERFORM private._enqueue_push(NEW.id, 'dm', 'battle.won', v_new_id,
          '¡Victoria!', 'Neo ganó una batalla.', 'dm-encuentro.html');
      ELSIF v_battle->>'status' = 'lost' AND v_battle->>'reason' IN ('hp', 'lapida') THEN
        PERFORM private._enqueue_push(NEW.id, 'dm', 'battle.lost', v_new_id,
          'Una batalla perdida.', 'Neo cayó en batalla.', 'dm-encuentro.html');
      END IF;
    ELSIF v_role = 'dm' AND v_new_id IS DISTINCT FROM v_old_id
      AND v_old_battle IS NULL AND (OLD.data #>> '{hero,hp}')::integer > 0
      AND v_battle->>'status' = 'lost' AND v_battle->>'reason' IN ('hp', 'lapida')
      AND v_battle #>> '{enemySnapshot,effect,type}' IN ('opening_damage', 'half_hp') THEN
      PERFORM private._enqueue_push(NEW.id, 'dm', 'battle.lost', v_new_id,
        'Una batalla perdida.', 'Neo cayó en batalla.', 'dm-encuentro.html');
    END IF;
  END IF;

  IF v_role = 'dm' AND v_challenge->>'status' = 'sent'
     AND v_challenge->>'instanceId' IS NOT NULL
     AND v_challenge->>'instanceId' IS DISTINCT FROM v_old_challenge->>'instanceId' THEN
    PERFORM private._enqueue_push(NEW.id, 'player', 'challenge.sent', v_challenge->>'instanceId',
      'Algo se mueve entre la maleza...', 'Cherry te envió un challenge.', 'challenge.html');
  END IF;
  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  RAISE WARNING 'No se pudo registrar un evento push; la acción del juego continúa.';
  RETURN NEW;
END
$$;

CREATE FUNCTION private._push_challenge_response()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
  v_title text;
  v_message text;
BEGIN
  IF NEW.game_state_id <> 'neo_main' OR NEW.event_type NOT IN ('challenge.accepted', 'challenge.rejected') THEN
    RETURN NEW;
  END IF;
  IF NEW.event_type = 'challenge.accepted' THEN
    v_title := '¡Reto aceptado!';
    v_message := 'Neo aceptó tu challenge.';
  ELSE
    v_title := 'Un reto se ha escapado.';
    v_message := 'Neo rechazó tu challenge.';
  END IF;
  PERFORM private._enqueue_push(NEW.game_state_id, 'dm', NEW.event_type, NEW.related_event_id::text,
    v_title, v_message, 'dm-challenge.html');
  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  RAISE WARNING 'No se pudo registrar una respuesta push; la notificación interna se conserva.';
  RETURN NEW;
END
$$;

CREATE FUNCTION private._push_gift_receipt()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
BEGIN
  IF NEW.game_state_id = 'neo_main' AND NEW.operation = 'dm_grant_item'
     AND NEW.response #>> '{result,granted}' IS NOT NULL THEN
    PERFORM private._enqueue_push(NEW.game_state_id, 'player', 'inventory.gift',
      NEW.user_id::text || ':' || NEW.request_id::text,
      '¡Una sorpresa para ti!', 'Cherry te envió un regalo.', 'inventario.html');
  END IF;
  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  RAISE WARNING 'No se pudo registrar un regalo push; la entrega continúa.';
  RETURN NEW;
END
$$;

CREATE TRIGGER game_state_push_events AFTER UPDATE OF data ON public.game_state
FOR EACH ROW EXECUTE FUNCTION private._push_state_events();
CREATE TRIGGER challenge_response_push AFTER INSERT ON private.game_notifications
FOR EACH ROW EXECUTE FUNCTION private._push_challenge_response();
CREATE TRIGGER gift_receipt_push AFTER INSERT ON private.game_rpc_receipts
FOR EACH ROW EXECUTE FUNCTION private._push_gift_receipt();

CREATE FUNCTION public._claim_push_deliveries()
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog
AS $$
  WITH candidates AS (
    SELECT d.id FROM private.push_deliveries AS d
    WHERE d.state = 'pending' ORDER BY d.created_at, d.id
    FOR UPDATE SKIP LOCKED LIMIT 10
  ), claimed AS (
    UPDATE private.push_deliveries AS d
    SET state = 'attempted', attempted_at = pg_catalog.clock_timestamp()
    FROM candidates AS c WHERE d.id = c.id
    RETURNING d.id, d.event_id, d.endpoint, d.subscription_updated_at
  )
  SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
    'delivery_id', d.id, 'recipient_id', e.recipient_user_id,
    'title', e.title, 'body', e.message, 'url', e.destination,
    'subscription', CASE WHEN s.endpoint IS NULL THEN NULL ELSE pg_catalog.jsonb_build_object(
      'endpoint', s.endpoint, 'p256dh', s.p256dh, 'auth', s.auth, 'updated_at', s.updated_at
    ) END
  )), '[]'::jsonb)
  FROM claimed AS d
  JOIN private.push_events AS e ON e.id = d.event_id
  LEFT JOIN private.push_subscriptions AS s
    ON s.endpoint = d.endpoint AND s.user_id = e.recipient_user_id AND s.game_state_id = e.game_state_id
      AND s.updated_at = d.subscription_updated_at
$$;

CREATE FUNCTION public._finish_push_delivery(p_id uuid, p_state text)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
BEGIN
  IF p_state IS NULL OR p_state NOT IN ('sent', 'expired', 'failed', 'skipped') THEN
    RAISE EXCEPTION 'Estado de entrega push inválido.' USING ERRCODE = '22023';
  END IF;
  UPDATE private.push_deliveries SET state = p_state, finished_at = pg_catalog.clock_timestamp()
  WHERE id = p_id AND state = 'attempted';
  RETURN FOUND;
END
$$;

REVOKE ALL ON FUNCTION private._enqueue_push(text,text,text,text,text,text,text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION private._push_state_events() FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION private._push_challenge_response() FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION private._push_gift_receipt() FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public._claim_push_deliveries() FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public._finish_push_delivery(uuid,text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public._claim_push_deliveries() TO service_role;
GRANT EXECUTE ON FUNCTION public._finish_push_delivery(uuid,text) TO service_role;

COMMIT;
