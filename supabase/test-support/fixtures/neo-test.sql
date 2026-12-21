-- Fixture sintetico. Ejecutar solo en un proyecto aislado y verificado.
BEGIN;

DO $guard$
DECLARE
  v_ref text := pg_catalog.current_setting('muscules.isolated_project_ref', true);
BEGIN
  IF v_ref IS NULL OR v_ref !~ '^[a-z]{20}$'
     OR v_ref IN ('kooaebewhqljmqzkqrgr', 'onirzzegblnexmhoecha') THEN
    RAISE EXCEPTION 'Fixture detenido: falta una identidad aislada valida.';
  END IF;
  IF pg_catalog.current_database() <> 'postgres' THEN
    RAISE EXCEPTION 'Fixture detenido: base de datos inesperada.';
  END IF;
  IF EXISTS (SELECT 1 FROM public.game_state)
     OR pg_catalog.to_regnamespace('muscules_test_meta') IS NOT NULL THEN
    RAISE EXCEPTION 'Fixture detenido: el proyecto no esta vacio.';
  END IF;
END
$guard$;

INSERT INTO public.game_state (id, data)
VALUES (
  'neo_test',
  '{
    "schemaVersion": 1,
    "revision": 0,
    "hero": {
      "hp": 9,
      "maxHp": 18,
      "atk": 12,
      "xp": 123,
      "weapon": "Synthetic Weapon",
      "sign": "Test",
      "levelName": "Test Hero"
    },
    "inventory": [],
    "currentEncounter": null,
    "battles": {}
  }'::jsonb
);

COMMIT;
