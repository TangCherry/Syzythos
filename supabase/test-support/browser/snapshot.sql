-- SOLO proyecto aislado confirmado. Captura el estado anterior a la prueba.
-- No usar en producción. Requiere instalar previamente los wrappers de Test.
BEGIN;

DO $snapshot$
DECLARE
  v_marker_count integer;
  v_project_ref text;
  v_expected_ref text := pg_catalog.current_setting('muscules.isolated_project_ref', true);
  v_environment text;
  v_main_count integer;
  v_state_count integer;
  v_data jsonb;
  v_updated_at timestamptz;
  v_saved_data jsonb;
  v_saved_updated_at timestamptz;
BEGIN
  IF v_expected_ref IS NULL OR v_expected_ref !~ '^[a-z]{20}$'
     OR v_expected_ref IN ('kooaebewhqljmqzkqrgr', 'onirzzegblnexmhoecha') THEN
    RAISE EXCEPTION 'Snapshot detenido: identidad aislada invalida.';
  END IF;
  IF pg_catalog.current_database() <> 'postgres' THEN
    RAISE EXCEPTION 'Snapshot detenido: base de datos inesperada.';
  END IF;
  IF pg_catalog.to_regclass('muscules_test_meta.project_identity') IS NULL
     OR pg_catalog.to_regclass('muscules_test_meta.browser_test_snapshot') IS NULL THEN
    RAISE EXCEPTION 'Snapshot detenido: falta la preparación del proyecto aislado.';
  END IF;

  SELECT count(*)::integer, min(project_ref), min(environment)
  INTO v_marker_count, v_project_ref, v_environment
  FROM muscules_test_meta.project_identity
  WHERE singleton IS TRUE;
  IF v_marker_count <> 1
     OR v_project_ref IS DISTINCT FROM v_expected_ref
     OR v_environment IS DISTINCT FROM 'test' THEN
    RAISE EXCEPTION 'Snapshot detenido: el marcador no confirma el proyecto aislado.';
  END IF;

  SELECT count(*)::integer INTO v_main_count
  FROM public.game_state WHERE id = 'neo_main';
  IF v_main_count <> 0 THEN
    RAISE EXCEPTION 'Snapshot detenido: se encontró neo_main; no se modificó ningún dato.';
  END IF;

  SELECT count(*)::integer INTO v_state_count
  FROM public.game_state WHERE id = 'neo_test';
  IF v_state_count <> 1 OR (SELECT count(*) FROM public.game_state) <> 1 THEN
    RAISE EXCEPTION 'Snapshot detenido: se esperaba solamente la fila neo_test.';
  END IF;

  SELECT data, updated_at INTO v_data, v_updated_at
  FROM public.game_state
  WHERE id = 'neo_test'
  FOR UPDATE;

  IF jsonb_typeof(v_data) IS DISTINCT FROM 'object'
     OR v_data->>'schemaVersion' IS DISTINCT FROM '1'
     OR jsonb_typeof(v_data->'revision') IS DISTINCT FROM 'number'
     OR jsonb_typeof(v_data->'hero') IS DISTINCT FROM 'object'
     OR jsonb_typeof(v_data->'inventory') IS DISTINCT FROM 'array'
     OR jsonb_typeof(v_data->'battles') IS DISTINCT FROM 'object'
     OR v_data->'currentEncounter' IS DISTINCT FROM 'null'::jsonb THEN
    RAISE EXCEPTION 'Snapshot detenido: neo_test no está en un estado estable y compatible.';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM pg_catalog.jsonb_each(v_data->'battles') AS battle(entry_id, entry_data)
    WHERE entry_data->>'status' = 'active'
       OR (entry_data->>'status' = 'won'
           AND coalesce((entry_data->>'claimed')::boolean, false) = false)
  ) THEN
    RAISE EXCEPTION 'Snapshot detenido: hay una batalla activa o una recompensa pendiente.';
  END IF;

  SELECT data, updated_at
  INTO v_saved_data, v_saved_updated_at
  FROM muscules_test_meta.browser_test_snapshot
  WHERE singleton IS TRUE
  FOR UPDATE;

  IF FOUND THEN
    IF v_data IS DISTINCT FROM v_saved_data
       OR v_updated_at IS DISTINCT FROM v_saved_updated_at THEN
      RAISE EXCEPTION 'Snapshot detenido: restaure el snapshot anterior antes de iniciar otra prueba.';
    END IF;
    UPDATE muscules_test_meta.browser_test_snapshot
    SET captured_at = pg_catalog.clock_timestamp()
    WHERE singleton IS TRUE;
  ELSE
    INSERT INTO muscules_test_meta.browser_test_snapshot (singleton, data, updated_at)
    VALUES (true, v_data, v_updated_at);
  END IF;
END
$snapshot$;

COMMIT;

SELECT
  captured_at,
  data->>'revision' AS snapshot_revision,
  data->'hero' AS snapshot_hero,
  data->'inventory' AS snapshot_inventory,
  data->'currentEncounter' AS snapshot_current_encounter
FROM muscules_test_meta.browser_test_snapshot
WHERE singleton IS TRUE;
