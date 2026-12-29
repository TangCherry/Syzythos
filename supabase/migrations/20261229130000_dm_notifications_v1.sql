BEGIN;

DO $preflight$
DECLARE
  v_signature text;
BEGIN
  IF current_user <> 'postgres'
     OR pg_catalog.to_regclass('public.game_state') IS NULL
     OR pg_catalog.to_regclass('public.game_members') IS NULL
     OR pg_catalog.to_regclass('private.game_rpc_receipts') IS NULL
     OR pg_catalog.to_regprocedure('private._assert_role(text)') IS NULL THEN
    RAISE EXCEPTION 'Notificaciones V1 requiere el esquema y los helpers seguros de game_state.';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM pg_catalog.pg_proc AS p
    WHERE p.oid = pg_catalog.to_regprocedure('private._assert_role(text)')
      AND p.prosecdef
      AND p.proconfig @> ARRAY['search_path=pg_catalog']
      AND p.proowner = (SELECT oid FROM pg_catalog.pg_roles WHERE rolname = current_user)
  ) THEN
    RAISE EXCEPTION 'private._assert_role no conserva SECURITY DEFINER, search_path o propietario.';
  END IF;

  FOREACH v_signature IN ARRAY ARRAY[
    'private.game_notifications',
    'private._notify_challenge_response()',
    'private._dm_list_notifications(text,integer)',
    'private._dm_mark_notification_read(text,uuid)',
    'private._dm_mark_all_notifications_read(text)',
    'public.dm_list_notifications(integer)',
    'public.dm_mark_notification_read(uuid)',
    'public.dm_mark_all_notifications()'
  ] LOOP
    IF v_signature = 'private.game_notifications'
       AND pg_catalog.to_regclass(v_signature) IS NOT NULL THEN
      RAISE EXCEPTION 'La migración se detuvo porque ya existe %.', v_signature;
    ELSIF v_signature <> 'private.game_notifications'
       AND pg_catalog.to_regprocedure(v_signature) IS NOT NULL THEN
      RAISE EXCEPTION 'La migración se detuvo porque ya existe %.', v_signature;
    END IF;
  END LOOP;

  IF EXISTS (
    SELECT 1
    FROM pg_catalog.pg_trigger AS t
    WHERE t.tgrelid = 'public.game_state'::regclass
      AND t.tgname = 'game_state_notify_challenge_response'
      AND NOT t.tgisinternal
  ) THEN
    RAISE EXCEPTION 'La migración se detuvo porque ya existe el trigger de notificaciones.';
  END IF;
END
$preflight$;

CREATE TABLE private.game_notifications (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  game_state_id text NOT NULL
    REFERENCES public.game_state(id) ON DELETE CASCADE,
  recipient_user_id uuid NOT NULL
    REFERENCES public.game_members(user_id) ON DELETE CASCADE,
  event_type text NOT NULL
    CHECK (pg_catalog.length(pg_catalog.btrim(event_type)) BETWEEN 1 AND 80),
  title text NOT NULL
    CHECK (pg_catalog.length(pg_catalog.btrim(title)) BETWEEN 1 AND 120),
  message text NOT NULL
    CHECK (pg_catalog.length(pg_catalog.btrim(message)) BETWEEN 1 AND 500),
  created_at timestamp with time zone NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  read_at timestamp with time zone,
  related_event_type text NOT NULL
    CHECK (pg_catalog.length(pg_catalog.btrim(related_event_type)) BETWEEN 1 AND 80),
  related_event_id uuid NOT NULL,
  related_event_data jsonb NOT NULL DEFAULT '{}'::jsonb
    CHECK (pg_catalog.jsonb_typeof(related_event_data) = 'object'),
  CONSTRAINT game_notifications_unique_event
    UNIQUE (game_state_id, recipient_user_id, event_type, related_event_type, related_event_id)
);

CREATE INDEX game_notifications_recipient_created_idx
  ON private.game_notifications (game_state_id, recipient_user_id, created_at DESC);

ALTER TABLE private.game_notifications ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE private.game_notifications FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION private._notify_challenge_response()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
  v_previous jsonb := OLD.data #> '{challenges,current}';
  v_current jsonb;
  v_history jsonb;
  v_terminal jsonb;
  v_status text;
  v_event_type text;
  v_title text;
  v_message text;
  v_history_count integer;
BEGIN
  IF pg_catalog.jsonb_typeof(v_previous) IS DISTINCT FROM 'object'
     OR v_previous->>'status' IS DISTINCT FROM 'sent'
     OR coalesce(v_previous->>'instanceId', '') = '' THEN
    RETURN NEW;
  END IF;

  v_current := NEW.data #> '{challenges,current}';
  IF pg_catalog.jsonb_typeof(v_current) = 'object'
     AND v_current->>'instanceId' = v_previous->>'instanceId'
     AND v_current->>'status' = 'accepted' THEN
    v_terminal := v_current;
  ELSIF v_current = 'null'::jsonb THEN
    v_history := NEW.data #> '{challenges,history}';
    IF pg_catalog.jsonb_typeof(v_history) = 'array' THEN
      v_history_count := pg_catalog.jsonb_array_length(v_history);
      IF v_history_count > 0 THEN
        v_terminal := v_history -> (v_history_count - 1);
      END IF;
    END IF;
    IF pg_catalog.jsonb_typeof(v_terminal) IS DISTINCT FROM 'object'
       OR v_terminal->>'instanceId' IS DISTINCT FROM v_previous->>'instanceId'
       OR v_terminal->>'status' IS DISTINCT FROM 'rejected' THEN
      RETURN NEW;
    END IF;
  ELSE
    RETURN NEW;
  END IF;

  v_status := v_terminal->>'status';
  PERFORM private._assert_role('player');

  IF NOT EXISTS (SELECT 1 FROM public.game_members AS gm WHERE gm.role = 'dm') THEN
    RAISE EXCEPTION 'No hay destinatarios DM para la notificación.' USING ERRCODE = 'P0001';
  END IF;

  IF v_status = 'accepted' THEN
    v_event_type := 'challenge.accepted';
    v_title := 'Neo aceptó un challenge';
    v_message := 'Neo aceptó el challenge.';
  ELSE
    v_event_type := 'challenge.rejected';
    v_title := 'Neo rechazó un challenge';
    v_message := 'Neo rechazó el challenge.';
  END IF;

  INSERT INTO private.game_notifications (
    game_state_id,
    recipient_user_id,
    event_type,
    title,
    message,
    related_event_type,
    related_event_id,
    related_event_data
  )
  SELECT
    NEW.id,
    gm.user_id,
    v_event_type,
    v_title,
    v_message,
    'challenge',
    (v_terminal->>'instanceId')::uuid,
    pg_catalog.jsonb_build_object('challengeId', v_terminal->>'challengeId')
  FROM public.game_members AS gm
  WHERE gm.role = 'dm'
  ON CONFLICT (
    game_state_id, recipient_user_id, event_type, related_event_type, related_event_id
  ) DO NOTHING;

  RETURN NEW;
END
$$;

CREATE TRIGGER game_state_notify_challenge_response
AFTER UPDATE OF data ON public.game_state
FOR EACH ROW
EXECUTE FUNCTION private._notify_challenge_response();

CREATE FUNCTION private._dm_list_notifications(
  p_game_state_id text,
  p_limit integer
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
  v_actor uuid := private._assert_role('dm');
  v_notifications jsonb;
  v_unread_count bigint;
BEGIN
  IF p_limit IS NULL OR p_limit < 1 OR p_limit > 100 THEN
    RAISE EXCEPTION 'El límite de notificaciones debe estar entre 1 y 100.' USING ERRCODE = '22023';
  END IF;

  SELECT coalesce(
    pg_catalog.jsonb_agg(entry.notification ORDER BY entry.created_at DESC),
    '[]'::jsonb
  )
  INTO v_notifications
  FROM (
    SELECT
      pg_catalog.jsonb_build_object(
        'id', n.id,
        'eventType', n.event_type,
        'recipientId', n.recipient_user_id,
        'title', n.title,
        'message', n.message,
        'createdAt', n.created_at,
        'isRead', n.read_at IS NOT NULL,
        'readAt', n.read_at,
        'relatedEventType', n.related_event_type,
        'relatedEventId', n.related_event_id,
        'relatedEventData', n.related_event_data
      ) AS notification,
      n.created_at
    FROM private.game_notifications AS n
    WHERE n.game_state_id = p_game_state_id
      AND n.recipient_user_id = v_actor
    ORDER BY n.created_at DESC
    LIMIT p_limit
  ) AS entry;

  SELECT pg_catalog.count(*) INTO v_unread_count
  FROM private.game_notifications AS n
  WHERE n.game_state_id = p_game_state_id
    AND n.recipient_user_id = v_actor
    AND n.read_at IS NULL;

  RETURN pg_catalog.jsonb_build_object(
    'notifications', v_notifications,
    'unreadCount', v_unread_count
  );
END
$$;

CREATE FUNCTION private._dm_mark_notification_read(
  p_game_state_id text,
  p_notification_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
  v_actor uuid := private._assert_role('dm');
  v_result jsonb;
BEGIN
  IF p_notification_id IS NULL THEN
    RAISE EXCEPTION 'Se requiere el identificador de notificación.' USING ERRCODE = '22023';
  END IF;

  UPDATE private.game_notifications AS n
  SET read_at = coalesce(n.read_at, pg_catalog.clock_timestamp())
  WHERE n.id = p_notification_id
    AND n.game_state_id = p_game_state_id
    AND n.recipient_user_id = v_actor
  RETURNING pg_catalog.jsonb_build_object(
    'id', n.id,
    'isRead', n.read_at IS NOT NULL,
    'readAt', n.read_at
  )
  INTO v_result;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'No se encontró una notificación disponible para este usuario.' USING ERRCODE = 'P0002';
  END IF;
  RETURN v_result;
END
$$;

CREATE FUNCTION private._dm_mark_all_notifications_read(p_game_state_id text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
  v_actor uuid := private._assert_role('dm');
  v_updated_count bigint;
BEGIN
  UPDATE private.game_notifications AS n
  SET read_at = pg_catalog.clock_timestamp()
  WHERE n.game_state_id = p_game_state_id
    AND n.recipient_user_id = v_actor
    AND n.read_at IS NULL;
  GET DIAGNOSTICS v_updated_count = ROW_COUNT;
  RETURN pg_catalog.jsonb_build_object('updatedCount', v_updated_count);
END
$$;

CREATE FUNCTION public.dm_list_notifications(p_limit integer DEFAULT 50)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
  SELECT private._dm_list_notifications('neo_main', $1)
$$;

CREATE FUNCTION public.dm_mark_notification_read(p_notification_id uuid)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
  SELECT private._dm_mark_notification_read('neo_main', $1)
$$;

CREATE FUNCTION public.dm_mark_all_notifications()
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
  SELECT private._dm_mark_all_notifications_read('neo_main')
$$;

REVOKE ALL ON FUNCTION private._notify_challenge_response() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private._dm_list_notifications(text,integer) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private._dm_mark_notification_read(text,uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private._dm_mark_all_notifications_read(text) FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION public.dm_list_notifications(integer) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.dm_mark_notification_read(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.dm_mark_all_notifications() FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.dm_list_notifications(integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.dm_mark_notification_read(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.dm_mark_all_notifications() TO authenticated;

COMMIT;
