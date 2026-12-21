-- Corrección incremental para instalaciones que ya aplicaron
-- 20261120142706_secure_game_rpc.sql.
-- Reemplaza únicamente expresiones to_jsonb(unknown) en funciones existentes.
-- CREATE OR REPLACE conserva propietario y privilegios; no modifica tablas ni datos.
BEGIN;

DO $fix$
DECLARE
  v_fix record;
  v_function_oid oid;
  v_definition text;
  v_is_security_definer boolean;
BEGIN
  FOR v_fix IN
    SELECT *
    FROM (VALUES
      (
        'private._dm_update_hero(text,integer,integer,integer,integer,integer,uuid)',
        $old$pg_catalog.to_jsonb('El encuentro venció.')$old$,
        $new$pg_catalog.to_jsonb('El encuentro venció.'::text)$new$
      ),
      (
        'private._dm_update_hero(text,integer,integer,integer,integer,integer,uuid)',
        $old$pg_catalog.to_jsonb('Neo ha caído. Esperando a Cherry.')$old$,
        $new$pg_catalog.to_jsonb('Neo ha caído. Esperando a Cherry.'::text)$new$
      ),
      (
        'private._dm_activate_encounter(text,text,text,integer,uuid)',
        $old$pg_catalog.to_jsonb('Cherry reemplazó este encuentro.')$old$,
        $new$pg_catalog.to_jsonb('Cherry reemplazó este encuentro.'::text)$new$
      ),
      (
        'private._player_combat_turn(text,uuid,integer,uuid)',
        $old$pg_catalog.to_jsonb('Se acabaron las 24 horas; el enemigo escapó.')$old$,
        $new$pg_catalog.to_jsonb('Se acabaron las 24 horas; el enemigo escapó.'::text)$new$
      ),
      (
        'private._player_combat_turn(text,uuid,integer,uuid)',
        $old$pg_catalog.to_jsonb('Neo ha caído.')$old$,
        $new$pg_catalog.to_jsonb('Neo ha caído.'::text)$new$
      ),
      (
        'private._player_combat_turn(text,uuid,integer,uuid)',
        $old$pg_catalog.to_jsonb('El veneno derrota a Neo antes de su ataque.')$old$,
        $new$pg_catalog.to_jsonb('El veneno derrota a Neo antes de su ataque.'::text)$new$
      ),
      (
        'private._player_use_item(text,uuid,integer,integer,uuid)',
        $old$pg_catalog.to_jsonb('Se acabaron las 24 horas; el enemigo escapó.')$old$,
        $new$pg_catalog.to_jsonb('Se acabaron las 24 horas; el enemigo escapó.'::text)$new$
      ),
      (
        'private._player_use_item(text,uuid,integer,integer,uuid)',
        $old$pg_catalog.to_jsonb('El encuentro venció; no se puede revivir.')$old$,
        $new$pg_catalog.to_jsonb('El encuentro venció; no se puede revivir.'::text)$new$
      )
    ) AS fixes(signature, old_expression, new_expression)
  LOOP
    v_function_oid := pg_catalog.to_regprocedure(v_fix.signature)::oid;
    IF v_function_oid IS NULL THEN
      RAISE EXCEPTION 'No existe la función requerida para la corrección: %.', v_fix.signature;
    END IF;

    SELECT p.prosecdef
    INTO v_is_security_definer
    FROM pg_catalog.pg_proc AS p
    WHERE p.oid = v_function_oid;
    IF v_is_security_definer IS DISTINCT FROM true THEN
      RAISE EXCEPTION 'La función no conserva SECURITY DEFINER: %.', v_fix.signature;
    END IF;

    v_definition := pg_catalog.pg_get_functiondef(v_function_oid);
    IF pg_catalog.strpos(v_definition, v_fix.old_expression) > 0 THEN
      v_definition := pg_catalog.replace(
        v_definition, v_fix.old_expression, v_fix.new_expression
      );
      EXECUTE v_definition;
    ELSIF pg_catalog.strpos(v_definition, v_fix.new_expression) = 0 THEN
      RAISE EXCEPTION 'No se encontró la expresión esperada en %.', v_fix.signature;
    END IF;
  END LOOP;
END
$fix$;

COMMIT;
