-- SOLO proyecto aislado confirmado. Restaura el snapshot de neo_test.
-- Cierre las sesiones del navegador antes de ejecutar. No elimina recibos RPC.
BEGIN;

DO $restore$
DECLARE
  v_marker_count integer;
  v_project_ref text;
  v_expected_ref text := pg_catalog.current_setting('muscules.isolated_project_ref', true);
  v_environment text;
  v_main_count integer;
  v_state_count integer;
  v_snapshot_data jsonb;
  v_snapshot_updated_at timestamptz;
  v_updated_count integer;
BEGIN
  IF v_expected_ref IS NULL OR v_expected_ref !~ '^[a-z]{20}$'
     OR v_expected_ref IN ('kooaebewhqljmqzkqrgr', 'onirzzegblnexmhoecha') THEN
    RAISE EXCEPTION 'Restauracion detenida: identidad aislada invalida.';
  END IF;
  IF pg_catalog.current_database() <> 'postgres' THEN
    RAISE EXCEPTION 'Restauracion detenida: base de datos inesperada.';
  END IF;
  IF pg_catalog.to_regclass('muscules_test_meta.project_identity') IS NULL
     OR pg_catalog.to_regclass('muscules_test_meta.browser_test_snapshot') IS NULL THEN
    RAISE EXCEPTION 'Restauración detenida: falta la preparación del proyecto aislado.';
  END IF;

  SELECT count(*)::integer, min(project_ref), min(environment)
  INTO v_marker_count, v_project_ref, v_environment
  FROM muscules_test_meta.project_identity
  WHERE singleton IS TRUE;
  IF v_marker_count <> 1
     OR v_project_ref IS DISTINCT FROM v_expected_ref
     OR v_environment IS DISTINCT FROM 'test' THEN
    RAISE EXCEPTION 'Restauración detenida: el marcador no confirma el proyecto aislado.';
  END IF;

  SELECT count(*)::integer INTO v_main_count
  FROM public.game_state WHERE id = 'neo_main';
  IF v_main_count <> 0 THEN
    RAISE EXCEPTION 'Restauración detenida: se encontró neo_main; no se modificó ningún dato.';
  END IF;

  SELECT count(*)::integer INTO v_state_count
  FROM public.game_state WHERE id = 'neo_test';
  IF v_state_count <> 1 OR (SELECT count(*) FROM public.game_state) <> 1 THEN
    RAISE EXCEPTION 'Restauración detenida: se esperaba solamente la fila neo_test.';
  END IF;

  SELECT data, updated_at
  INTO v_snapshot_data, v_snapshot_updated_at
  FROM muscules_test_meta.browser_test_snapshot
  WHERE singleton IS TRUE
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Restauración detenida: no existe un snapshot previo.';
  END IF;

  PERFORM 1
  FROM public.game_state
  WHERE id = 'neo_test'
  FOR UPDATE;

  UPDATE public.game_state
  SET data = v_snapshot_data,
      updated_at = v_snapshot_updated_at
  WHERE id = 'neo_test';
  GET DIAGNOSTICS v_updated_count = ROW_COUNT;
  IF v_updated_count <> 1 THEN
    RAISE EXCEPTION 'Restauración detenida: no se actualizó exactamente una fila neo_test.';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.game_state AS gs
    WHERE gs.id = 'neo_test'
      AND gs.data IS NOT DISTINCT FROM v_snapshot_data
      AND gs.updated_at IS NOT DISTINCT FROM v_snapshot_updated_at
  ) THEN
    RAISE EXCEPTION 'Restauración fallida: la comprobación posterior no coincide.';
  END IF;

  IF EXISTS (SELECT 1 FROM public.game_state WHERE id = 'neo_main') THEN
    RAISE EXCEPTION 'Restauración fallida: apareció neo_main.';
  END IF;
END
$restore$;

COMMIT;

SELECT
  id,
  data->>'revision' AS revision,
  data->'hero' AS hero,
  data->'inventory' AS inventory,
  data->'currentEncounter' AS current_encounter,
  data->'battles' AS battles,
  updated_at
FROM public.game_state
WHERE id = 'neo_test';
