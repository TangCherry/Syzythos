-- En Syzythos Test, ejecutar únicamente mediante run-authorized-test.mjs.
-- Para otros proyectos aislados, confirmar el destino en el Dashboard.
-- Requiere muscules.isolated_project_ref en la misma sesion.
BEGIN;

DO $preflight$
DECLARE
  v_count integer;
  v_data jsonb;
  v_ref text := pg_catalog.current_setting('muscules.isolated_project_ref', true);
BEGIN
  IF v_ref IS NULL OR v_ref !~ '^[a-z]{20}$'
     OR v_ref = 'kooaebewhqljmqzkqrgr' THEN
    RAISE EXCEPTION 'Marcador detenido: identidad de proyecto aislado invalida.';
  END IF;
  IF pg_catalog.current_database() <> 'postgres' THEN
    RAISE EXCEPTION 'Marcador detenido: base de datos inesperada.';
  END IF;

  IF EXISTS (SELECT 1 FROM public.game_state WHERE id = 'neo_main') THEN
    RAISE EXCEPTION 'Marcador detenido: esta base contiene neo_main.';
  END IF;
  IF (SELECT count(*) FROM public.game_state) <> 1 THEN
    RAISE EXCEPTION 'Marcador detenido: el proyecto debe contener solamente neo_test.';
  END IF;

  IF pg_catalog.to_regnamespace('muscules_test_meta') IS NOT NULL THEN
    RAISE EXCEPTION 'Marcador detenido: el esquema de identidad ya existe; inspecciónelo antes de continuar.';
  END IF;

  SELECT count(*)::integer
  INTO v_count
  FROM public.game_state
  WHERE id = 'neo_test';

  SELECT data
  INTO v_data
  FROM public.game_state
  WHERE id = 'neo_test';

  IF v_count <> 1
     OR v_data IS DISTINCT FROM '{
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
     }'::jsonb THEN
    RAISE EXCEPTION 'Marcador detenido: neo_test no conserva el estado sintético inicial.';
  END IF;
END
$preflight$;

CREATE SCHEMA muscules_test_meta;
REVOKE ALL ON SCHEMA muscules_test_meta FROM PUBLIC, anon, authenticated, service_role;

CREATE TABLE muscules_test_meta.project_identity (
  singleton boolean PRIMARY KEY DEFAULT true CHECK (singleton),
  project_ref text NOT NULL CHECK (
    project_ref ~ '^[a-z]{20}$'
    AND project_ref <> 'kooaebewhqljmqzkqrgr'
  ),
  environment text NOT NULL CHECK (environment = 'test'),
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE muscules_test_meta.project_identity ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE muscules_test_meta.project_identity FROM PUBLIC, anon, authenticated, service_role;

INSERT INTO muscules_test_meta.project_identity (singleton, project_ref, environment)
VALUES (true, pg_catalog.current_setting('muscules.isolated_project_ref'), 'test');

DO $verify$
DECLARE
  v_count integer;
BEGIN
  SELECT count(*)::integer
  INTO v_count
  FROM muscules_test_meta.project_identity
  WHERE singleton IS TRUE
    AND project_ref = pg_catalog.current_setting('muscules.isolated_project_ref', true)
    AND environment = 'test';

  IF v_count <> 1 THEN
    RAISE EXCEPTION 'El marcador existente no confirma el proyecto aislado.';
  END IF;
END
$verify$;

COMMIT;
