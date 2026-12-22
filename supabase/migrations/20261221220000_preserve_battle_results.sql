-- Preserve terminal battle identities and outcomes without preventing reward claims.
BEGIN;

DO $preflight$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc AS p
    WHERE p.oid = pg_catalog.to_regprocedure('private._write_state(text,jsonb)')
      AND p.prosecdef
      AND p.proconfig @> ARRAY['search_path=pg_catalog']
      AND p.proowner = (SELECT oid FROM pg_catalog.pg_roles WHERE rolname = current_user)
  ) THEN
    RAISE EXCEPTION 'La función de escritura no tiene la configuración o propietario esperados.';
  END IF;
END
$preflight$;

CREATE OR REPLACE FUNCTION private._write_state(p_game_state_id text, p_data jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
  v_data jsonb := p_data;
  v_previous jsonb;
  v_previous_battles jsonb;
  v_next_battles jsonb;
  v_encounter_id text;
  v_battle jsonb;
  v_next_battle jsonb;
  v_revision integer;
BEGIN
  SELECT gs.data INTO v_previous
  FROM public.game_state AS gs
  WHERE gs.id = p_game_state_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'No existe el estado de juego solicitado.' USING ERRCODE = 'P0002';
  END IF;

  v_previous_battles := coalesce(v_previous->'battles', '{}'::jsonb);
  v_next_battles := p_data->'battles';
  IF pg_catalog.jsonb_typeof(v_previous_battles) IS DISTINCT FROM 'object'
     OR pg_catalog.jsonb_typeof(v_next_battles) IS DISTINCT FROM 'object' THEN
    RAISE EXCEPTION 'El historial de batallas tiene un formato inválido.' USING ERRCODE = '22023';
  END IF;

  FOR v_encounter_id, v_battle IN
    SELECT key, value FROM pg_catalog.jsonb_each(v_previous_battles)
  LOOP
    IF NOT (v_next_battles ? v_encounter_id) THEN
      RAISE EXCEPTION 'No se puede eliminar un encuentro del historial.' USING ERRCODE = '23514';
    END IF;
    IF v_battle->>'status' IN ('won', 'lost') THEN
      v_next_battle := v_next_battles->v_encounter_id;
      IF pg_catalog.jsonb_typeof(v_next_battle) IS DISTINCT FROM 'object'
         OR v_next_battle->'encounterId' IS DISTINCT FROM v_battle->'encounterId'
         OR v_next_battle->'enemyId' IS DISTINCT FROM v_battle->'enemyId'
         OR v_next_battle->'status' IS DISTINCT FROM v_battle->'status'
         OR v_next_battle->'reason' IS DISTINCT FROM v_battle->'reason' THEN
        RAISE EXCEPTION 'No se puede modificar el resultado definitivo de un encuentro.'
          USING ERRCODE = '23514';
      END IF;
    END IF;
  END LOOP;

  v_revision := (p_data->>'revision')::integer + 1;
  v_data := pg_catalog.jsonb_set(v_data, '{schemaVersion}', '1'::jsonb, true);
  v_data := pg_catalog.jsonb_set(v_data, '{revision}', pg_catalog.to_jsonb(v_revision), true);

  UPDATE public.game_state AS gs
  SET data = v_data, updated_at = pg_catalog.clock_timestamp()
  WHERE gs.id = p_game_state_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'No existe el estado de juego solicitado.' USING ERRCODE = 'P0002';
  END IF;

  RETURN v_data;
END
$$;

DO $fix$
DECLARE
  v_function_oid oid;
  v_definition text;
  v_old text := $old$  IF v_battle->>'status' = 'lost' AND v_battle->>'reason' = 'hp'
     AND (v_battle->>'expiresAt')::bigint <= v_now THEN
    v_battle := pg_catalog.jsonb_set(v_battle, '{reason}', '"time"'::jsonb, true);
    v_battle := pg_catalog.jsonb_set(v_battle, '{message}', pg_catalog.to_jsonb('El encuentro venció; no se puede revivir.'::text), true);
$old$;
  v_new text := $new$  IF v_battle->>'status' = 'lost' AND v_battle->>'reason' = 'hp'
     AND (v_battle->>'expiresAt')::bigint <= v_now THEN
    v_battle := pg_catalog.jsonb_set(v_battle, '{message}', pg_catalog.to_jsonb('El encuentro venció; no se puede revivir.'::text), true);
$new$;
  v_position integer;
BEGIN
  v_function_oid := pg_catalog.to_regprocedure(
    'private._player_use_item(text,uuid,integer,integer,uuid)'
  )::oid;
  IF v_function_oid IS NULL OR NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc AS p
    WHERE p.oid = v_function_oid
      AND p.prosecdef
      AND p.proconfig @> ARRAY['search_path=pg_catalog']
      AND p.proowner = (SELECT oid FROM pg_catalog.pg_roles WHERE rolname = current_user)
  ) THEN
    RAISE EXCEPTION 'La función de uso de objetos no tiene la configuración esperada.';
  END IF;

  v_definition := pg_catalog.pg_get_functiondef(v_function_oid);
  v_position := pg_catalog.strpos(v_definition, v_old);
  IF v_position > 0 THEN
    IF pg_catalog.strpos(
      pg_catalog.substr(v_definition, v_position + pg_catalog.length(v_old)), v_old
    ) > 0 THEN
      RAISE EXCEPTION 'La corrección del resultado aparece más de una vez.';
    END IF;
    EXECUTE pg_catalog.replace(v_definition, v_old, v_new);
  ELSIF pg_catalog.strpos(v_definition, v_new) = 0 THEN
    RAISE EXCEPTION 'No se encontró la rama esperada de la función de uso de objetos.';
  END IF;
END
$fix$;

COMMIT;
