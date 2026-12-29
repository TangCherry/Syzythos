import { randomUUID } from "node:crypto";
import { isDeepStrictEqual } from "node:util";
import { Client } from "pg";
import {
  isAuthorizedTestDatabaseUrl,
  isAuthorizedTestProjectRef,
  isIsolatedProjectRef,
} from "../test-support/target.mjs";

const GAME_STATE_ID = "neo_test";
const LOCK_NAMESPACE = 1297432371;
const LOCK_KEY = 1;
const WAIT_TIMEOUT_MS = 8000;

const BASELINE = {
  schemaVersion: 1,
  revision: 0,
  hero: {
    hp: 9,
    maxHp: 18,
    atk: 12,
    xp: 123,
    weapon: "Synthetic Weapon",
    sign: "Test",
    levelName: "Test Hero",
  },
  inventory: [],
  currentEncounter: null,
  battles: {},
};

class SafeError extends Error {}

function requireCondition(condition, message) {
  if (!condition) throw new SafeError(message);
}

function readTargetConfig() {
  const connectionString = process.env.SUPABASE_TEST_DB_URL;
  const projectRef = process.env.MUSCULES_ISOLATED_PROJECT_REF;

  requireCondition(
    isIsolatedProjectRef(projectRef) || isAuthorizedTestProjectRef(projectRef),
    "MUSCULES_ISOLATED_PROJECT_REF debe identificar un proyecto aislado permitido."
  );

  requireCondition(
    typeof connectionString === "string" && connectionString.length > 0,
    "Falta SUPABASE_TEST_DB_URL; no se abrió ninguna conexión."
  );
  if (isAuthorizedTestProjectRef(projectRef)) {
    requireCondition(
      isAuthorizedTestDatabaseUrl(connectionString),
      "La URL no corresponde al proyecto Syzythos Test autorizado."
    );
  }

  let url;
  let username;
  try {
    url = new URL(connectionString);
    username = decodeURIComponent(url.username);
  } catch {
    throw new SafeError("SUPABASE_TEST_DB_URL no es una URL PostgreSQL válida.");
  }

  requireCondition(
    url.protocol === "postgres:" || url.protocol === "postgresql:",
    "SUPABASE_TEST_DB_URL debe usar el protocolo PostgreSQL."
  );
  requireCondition(url.password.length > 0, "La URL PostgreSQL debe incluir la contraseña de la base.");
  requireCondition(
    url.pathname === "/postgres" && !url.search && !url.hash,
    "La URL debe apuntar a postgres sin parametros ni fragmento."
  );
  requireCondition(
    Number(url.port || 5432) === 5432,
    "Usa la conexión directa o el session pooler (puerto 5432), no el transaction pooler."
  );

  const directHost = url.hostname === `db.${projectRef}.supabase.co`;
  const sessionPooler = url.hostname.endsWith(".pooler.supabase.com")
    && username === `postgres.${projectRef}`;
  requireCondition(
    (directHost && username === "postgres") || sessionPooler,
    "La URL no coincide con el project ref del entorno aislado."
  );

  return { connectionString, projectRef };
}

function safeFailureMessage(error, fallback) {
  return error instanceof SafeError ? error.message : fallback;
}

function newClient(connectionString, applicationName) {
  return new Client({
    connectionString,
    application_name: applicationName,
    connectionTimeoutMillis: 10000,
    keepAlive: true,
    ssl: { rejectUnauthorized: true },
  });
}

async function safeQuery(client, sql, params, label) {
  try {
    return await client.query(sql, params);
  } catch (error) {
    const code = typeof error?.code === "string" ? ` (SQLSTATE ${error.code})` : "";
    throw new SafeError(`${label} falló${code}.`);
  }
}

async function setAuthClaims(client, userId) {
  await safeQuery(
    client,
    `SELECT
       pg_catalog.set_config('request.jwt.claim.sub', $1, true),
       pg_catalog.set_config(
         'request.jwt.claims',
         pg_catalog.jsonb_build_object('sub', $1, 'role', 'authenticated')::text,
         true
       )`,
    [userId],
    "Configurar el usuario de prueba"
  );
}

async function callInTransaction(client, userId, sql, params, label) {
  let open = false;
  try {
    await safeQuery(client, "BEGIN", [], "Iniciar transacción");
    open = true;
    await safeQuery(client, "SET LOCAL statement_timeout = '15000ms'", [], "Limitar la transacción");
    await setAuthClaims(client, userId);
    const result = await safeQuery(client, sql, params, label);
    await safeQuery(client, "COMMIT", [], "Confirmar transacción");
    open = false;
    return result.rows[0]?.response;
  } catch (error) {
    let rollbackFailed = false;
    if (open) {
      try {
        await client.query("ROLLBACK");
      } catch {
        rollbackFailed = true;
      }
    }
    const message = safeFailureMessage(error, "La operación de la transacción falló.");
    throw new SafeError(
      rollbackFailed ? `${message} También falló el rollback de la transacción.` : message
    );
  }
}

async function waitForLock(blockedPid, blockerPid, observer, pendingQuery, label) {
  const deadline = Date.now() + WAIT_TIMEOUT_MS;
  while (Date.now() < deadline) {
    const result = await safeQuery(
      observer,
      `SELECT $2::integer = ANY(pg_catalog.pg_blocking_pids(activity.pid)) AS blocked
       FROM pg_catalog.pg_stat_activity AS activity
       WHERE activity.pid = $1::integer`,
      [blockedPid, blockerPid],
      "Comprobar el bloqueo de fila"
    );
    if (result.rows[0]?.blocked === true) return;
    const outcome = await Promise.race([
      pendingQuery.then((queryOutcome) => ({ completed: true, queryOutcome })),
      new Promise((resolve) => setTimeout(() => resolve({ completed: false }), 40)),
    ]);
    if (outcome.completed) {
      throw new SafeError(`La solicitud B de ${label} terminó antes de quedar bloqueada por A.`);
    }
  }
  throw new SafeError("La segunda conexión no quedó bloqueada por la primera dentro del tiempo esperado.");
}

async function runLockedRace({
  clientA,
  clientB,
  pidA,
  pidB,
  userIdA,
  userIdB,
  sql,
  paramsA,
  paramsB,
  label,
  expectedErrorCode,
}) {
  let transactionA = false;
  let transactionB = false;
  let pendingB;

  try {
    await safeQuery(clientA, "BEGIN", [], `Iniciar transacción A para ${label}`);
    transactionA = true;
    await safeQuery(clientA, "SET LOCAL statement_timeout = '15000ms'", [], `Limitar transacción A para ${label}`);
    await setAuthClaims(clientA, userIdA);
    const responseA = (await safeQuery(clientA, sql, paramsA, `Solicitud A de ${label}`)).rows[0]?.response;

    await safeQuery(clientB, "BEGIN", [], `Iniciar transacción B para ${label}`);
    transactionB = true;
    await safeQuery(clientB, "SET LOCAL statement_timeout = '15000ms'", [], `Limitar transacción B para ${label}`);
    await setAuthClaims(clientB, userIdB);
    pendingB = clientB.query(sql, paramsB).then(
      (result) => ({ result }),
      (error) => ({ error })
    );

    await waitForLock(pidB, pidA, clientA, pendingB, label);
    await safeQuery(clientA, "COMMIT", [], `Confirmar transacción A para ${label}`);
    transactionA = false;

    const outcomeB = await pendingB;
    const responseB = outcomeB.result?.rows[0]?.response;
    const errorCode = typeof outcomeB.error?.code === "string" ? outcomeB.error.code : undefined;

    if (expectedErrorCode) {
      requireCondition(
        errorCode === expectedErrorCode,
        `La solicitud B de ${label} debía fallar con SQLSTATE ${expectedErrorCode}.`
      );
      await safeQuery(clientB, "ROLLBACK", [], `Revertir transacción B para ${label}`);
      transactionB = false;
    } else {
      requireCondition(!errorCode, `La solicitud B de ${label} falló inesperadamente.`);
      await safeQuery(clientB, "COMMIT", [], `Confirmar transacción B para ${label}`);
      transactionB = false;
    }

    return { responseA, responseB, errorCode };
  } catch (error) {
    const recoveryErrors = [];
    if (transactionA) {
      try {
        await clientA.query("ROLLBACK");
      } catch {
        recoveryErrors.push("Falló el rollback de la transacción A.");
      }
    }
    if (pendingB) {
      try {
        await pendingB;
      } catch {
        // A failed SQL statement is expected to leave B's transaction aborted.
      }
    }
    if (transactionB) {
      try {
        await clientB.query("ROLLBACK");
      } catch {
        recoveryErrors.push("Falló el rollback de la transacción B.");
      }
    }
    const message = safeFailureMessage(error, `Falló la prueba concurrente de ${label}.`);
    if (recoveryErrors.length > 0) {
      throw new SafeError(`${message} Recuperación adicional fallida: ${recoveryErrors.join(" ")}`);
    }
    throw new SafeError(message);
  }
}

async function countReceipt(client, operation, requestId) {
  const result = await safeQuery(
    client,
    `SELECT pg_catalog.count(*)::integer AS count
     FROM private.game_rpc_receipts
     WHERE game_state_id = 'neo_test'
       AND operation = $1
       AND request_id = $2::uuid`,
    [operation, requestId],
    "Verificar recibo idempotente"
  );
  return result.rows[0].count;
}

async function restoreSnapshot(client, snapshot, requestIds, notificationEventIds) {
  let open = false;
  try {
    await safeQuery(client, "BEGIN", [], "Iniciar restauración");
    open = true;
    await safeQuery(
      client,
      `DELETE FROM private.game_rpc_receipts
       WHERE game_state_id = 'neo_test'
         AND request_id = ANY($1::uuid[])`,
      [requestIds],
      "Limpiar recibos de esta prueba"
    );
    if (notificationEventIds.length > 0) {
      await safeQuery(
        client,
        `DELETE FROM private.game_notifications
         WHERE game_state_id = 'neo_test'
           AND related_event_type = 'challenge'
           AND related_event_id = ANY($1::uuid[])`,
        [notificationEventIds],
        "Limpiar notificaciones de esta prueba"
      );
    }
    const restored = await safeQuery(
      client,
      `UPDATE public.game_state
       SET data = $1::jsonb, updated_at = $2::timestamptz
       WHERE id = 'neo_test'`,
      [snapshot.data, snapshot.updatedAt],
      "Restaurar neo_test"
    );
    requireCondition(restored.rowCount === 1, "No se pudo restaurar exactamente la fila neo_test.");
    await safeQuery(client, "COMMIT", [], "Confirmar restauración");
    open = false;

    const check = await safeQuery(
      client,
      `SELECT data, updated_at::text AS updated_at
       FROM public.game_state
       WHERE id = 'neo_test'`,
      [],
      "Verificar restauración"
    );
    requireCondition(
      check.rows.length === 1
        && isDeepStrictEqual(check.rows[0].data, snapshot.data)
        && check.rows[0].updated_at === snapshot.updatedAt,
      "La verificación posterior no confirmó la restauración de neo_test."
    );
    const remaining = await safeQuery(
      client,
      `SELECT pg_catalog.count(*)::integer AS count
       FROM private.game_rpc_receipts
       WHERE game_state_id = 'neo_test'
         AND request_id = ANY($1::uuid[])`,
      [requestIds],
      "Verificar limpieza de recibos"
    );
    requireCondition(remaining.rows[0].count === 0, "Quedaron recibos generados por esta prueba.");
    if (notificationEventIds.length > 0) {
      const remainingNotifications = await safeQuery(
        client,
        `SELECT pg_catalog.count(*)::integer AS count
         FROM private.game_notifications
         WHERE game_state_id = 'neo_test'
           AND related_event_type = 'challenge'
           AND related_event_id = ANY($1::uuid[])`,
        [notificationEventIds],
        "Verificar limpieza de notificaciones"
      );
      requireCondition(
        remainingNotifications.rows[0].count === 0,
        "Quedaron notificaciones generadas por esta prueba."
      );
    }
  } catch (error) {
    let message = safeFailureMessage(error, "Falló la restauración de neo_test.");
    if (open) {
      try {
        await client.query("ROLLBACK");
      } catch {
        message += " También falló el rollback de la restauración.";
      }
    }
    throw new SafeError(message);
  }
}

async function main() {
  const { connectionString, projectRef } = readTargetConfig();
  const clientA = newClient(connectionString, "muscules-concurrency-a");
  const clientB = newClient(connectionString, "muscules-concurrency-b");
  const requestIds = {
    activate: randomUUID(),
    turn: randomUUID(),
    grant: randomUUID(),
    useItem: randomUUID(),
    claimA: randomUUID(),
    claimB: randomUUID(),
    claimRetry: randomUUID(),
    challengeSendA: randomUUID(),
    challengeSendB: randomUUID(),
    challengeAcceptA: randomUUID(),
    challengeAcceptB: randomUUID(),
    challengeComplete: randomUUID(),
  };
  const allRequestIds = Object.values(requestIds);
  let connectedA = false;
  let connectedB = false;
  let lockAcquired = false;
  let snapshot;
  let notificationEventIds = [];
  let challengeInstanceId;
  let mutationStarted = false;
  let primaryError;
  const cleanupErrors = [];

  try {
    await clientA.connect();
    connectedA = true;
    await clientB.connect();
    connectedB = true;

    const markerSql = `SELECT project_ref, environment
       FROM muscules_test_meta.project_identity
       WHERE singleton IS TRUE`;
    const identityA = await safeQuery(
      clientA,
      markerSql,
      [],
      "Verificar la identidad del proyecto desde la base de datos (sesión A)"
    );
    const identityB = await safeQuery(
      clientB,
      markerSql,
      [],
      "Verificar la identidad del proyecto desde la base de datos (sesión B)"
    );
    for (const identity of [identityA, identityB]) {
      requireCondition(
        identity.rows.length === 1
          && identity.rows[0].project_ref === projectRef
          && identity.rows[0].environment === "test",
        "El marcador de identidad no confirma el entorno aislado; se aborta sin escribir."
      );
    }

    const sessionA = await safeQuery(
      clientA,
      "SELECT pg_catalog.current_database() AS database_name, pg_catalog.pg_backend_pid() AS pid",
      [],
      "Identificar conexión A"
    );
    const sessionB = await safeQuery(
      clientB,
      "SELECT pg_catalog.current_database() AS database_name, pg_catalog.pg_backend_pid() AS pid",
      [],
      "Identificar conexión B"
    );
    requireCondition(
      sessionA.rows[0].database_name === "postgres"
        && sessionB.rows[0].database_name === "postgres"
        && sessionA.rows[0].pid !== sessionB.rows[0].pid,
      "Las conexiones no son dos sesiones PostgreSQL independientes del proyecto esperado."
    );
    const pidA = sessionA.rows[0].pid;
    const pidB = sessionB.rows[0].pid;

    const lock = await safeQuery(
      clientA,
      "SELECT pg_catalog.pg_try_advisory_lock($1::integer, $2::integer) AS acquired",
      [LOCK_NAMESPACE, LOCK_KEY],
      "Adquirir exclusión del runner"
    );
    requireCondition(lock.rows[0].acquired, "Ya hay otra ejecución del runner activa en este proyecto.");
    lockAcquired = true;

    const preflight = await safeQuery(
      clientA,
      `SELECT
         EXISTS (SELECT 1 FROM public.game_state WHERE id = 'neo_main') AS has_neo_main,
         (SELECT pg_catalog.count(*)::integer FROM public.game_state) AS state_count,
         (SELECT pg_catalog.count(*)::integer FROM public.game_state WHERE id = 'neo_test') AS neo_test_count,
         (SELECT data FROM public.game_state WHERE id = 'neo_test') AS neo_test_data,
         (SELECT updated_at::text FROM public.game_state WHERE id = 'neo_test') AS neo_test_updated_at,
         EXISTS (
           SELECT 1 FROM pg_catalog.pg_class
           WHERE oid = pg_catalog.to_regclass('public.game_state') AND relrowsecurity
         ) AS game_state_rls,
         EXISTS (
           SELECT 1 FROM pg_catalog.pg_class
           WHERE oid = pg_catalog.to_regclass('private.game_rpc_receipts') AND relrowsecurity
         ) AS receipts_rls,
         EXISTS (
           SELECT 1 FROM pg_catalog.pg_class
           WHERE oid = pg_catalog.to_regclass('private.game_notifications') AND relrowsecurity
         ) AS notifications_rls`,
      [],
      "Validar el aislamiento del proyecto de prueba"
    );
    const target = preflight.rows[0];
    requireCondition(!target.has_neo_main, "Se encontró neo_main; se aborta antes de modificar datos.");
    requireCondition(
      target.state_count === 1 && target.neo_test_count === 1 && target.neo_test_data,
      "Se esperaba solamente la fila sintetica neo_test."
    );
    requireCondition(
      target.game_state_rls && target.receipts_rls && target.notifications_rls,
      "RLS no está habilitado en game_state, receipts y notificaciones."
    );
    requireCondition(
      isDeepStrictEqual(target.neo_test_data, BASELINE),
      "neo_test no coincide con el estado sintético inicial; no se modificó."
    );

    const access = await safeQuery(
      clientA,
      `SELECT
         pg_catalog.has_table_privilege(current_user, 'public.game_state', 'SELECT') AS can_read_state,
         pg_catalog.has_table_privilege(current_user, 'public.game_state', 'UPDATE') AS can_update_state,
         pg_catalog.has_table_privilege(current_user, 'private.game_rpc_receipts', 'DELETE') AS can_delete_receipts,
         pg_catalog.to_regclass('private.game_notifications') IS NOT NULL AS notifications_exist,
         pg_catalog.has_table_privilege(
           current_user, 'private.game_notifications', 'DELETE'
         ) AS can_clean_notifications,
         pg_catalog.has_schema_privilege(current_user, 'private', 'USAGE') AS can_use_private,
         pg_catalog.has_function_privilege(
           current_user, 'private._dm_activate_encounter(text,text,text,integer,uuid)', 'EXECUTE'
         ) AS can_activate,
         pg_catalog.has_function_privilege(
           current_user, 'private._player_combat_turn(text,uuid,integer,uuid)', 'EXECUTE'
         ) AS can_turn,
         pg_catalog.has_function_privilege(
           current_user, 'private._dm_grant_item(text,text,integer,uuid)', 'EXECUTE'
         ) AS can_grant,
         pg_catalog.has_function_privilege(
           current_user, 'private._player_use_item(text,uuid,integer,integer,uuid)', 'EXECUTE'
         ) AS can_use_item,
         pg_catalog.has_function_privilege(
           current_user, 'private._player_claim_reward(text,uuid,integer,uuid)', 'EXECUTE'
         ) AS can_claim,
         EXISTS (
           SELECT 1
           FROM pg_catalog.pg_roles AS role
           CROSS JOIN pg_catalog.pg_class AS state_table
           WHERE role.rolname = current_user
             AND state_table.oid = pg_catalog.to_regclass('public.game_state')
             AND (role.rolsuper OR role.rolbypassrls
                  OR (state_table.relowner = role.oid AND NOT state_table.relforcerowsecurity))
         ) AS can_restore_state,
         EXISTS (
           SELECT 1
           FROM pg_catalog.pg_roles AS role
           CROSS JOIN pg_catalog.pg_class AS receipt_table
           WHERE role.rolname = current_user
             AND receipt_table.oid = pg_catalog.to_regclass('private.game_rpc_receipts')
             AND (role.rolsuper OR role.rolbypassrls
                  OR (receipt_table.relowner = role.oid AND NOT receipt_table.relforcerowsecurity))
         ) AS can_clean_receipts`,
      [],
      "Validar permisos administrativos del runner"
    );
    const permissions = access.rows[0];
    requireCondition(
      permissions.can_read_state
        && permissions.can_update_state
        && permissions.can_delete_receipts
        && permissions.notifications_exist
        && permissions.can_clean_notifications
        && permissions.can_use_private
        && permissions.can_activate
        && permissions.can_turn
        && permissions.can_grant
        && permissions.can_use_item
        && permissions.can_claim
        && permissions.can_restore_state
        && permissions.can_clean_receipts,
      "La conexión necesita permisos administrativos para ejecutar y restaurar el test aislado."
    );

    const members = await safeQuery(
      clientA,
      "SELECT user_id, role FROM public.game_members ORDER BY role",
      [],
      "Validar usuarios de prueba"
    );
    requireCondition(
      members.rows.length === 2
        && members.rows[0].role === "dm"
        && members.rows[1].role === "player",
      "game_members debe contener exactamente un usuario dm y uno player."
    );
    const [dm, player] = members.rows;
    snapshot = { data: target.neo_test_data, updatedAt: target.neo_test_updated_at };

    const collision = await safeQuery(
      clientA,
      `SELECT pg_catalog.count(*)::integer AS count
       FROM private.game_rpc_receipts
       WHERE game_state_id = 'neo_test'
         AND request_id = ANY($1::uuid[])`,
      [allRequestIds],
      "Comprobar unicidad de request_id"
    );
    requireCondition(collision.rows[0].count === 0, "Colisión inesperada de request_id; no se inició el test.");

    mutationStarted = true;
    const activated = await callInTransaction(
      clientA,
      dm.user_id,
      `SELECT private._dm_activate_encounter(
         'neo_test', $1::text, $2::text, $3::integer, $4::uuid
       ) AS response`,
      ["carrotnero", "", 0, requestIds.activate],
      "Activar encuentro sintético"
    );
    requireCondition(
      activated?.revision === 1 && activated.result?.activated === true,
      "No se activó carrotnero en neo_test con la revisión inicial."
    );
    const encounterId = activated.result.encounterId;

    const turnSql = `SELECT private._player_combat_turn(
       'neo_test', $1::uuid, $2::integer, $3::uuid
     ) AS response`;
    const turnRace = await runLockedRace({
      clientA,
      clientB,
      pidA,
      pidB,
      userIdA: player.user_id,
      userIdB: player.user_id,
      sql: turnSql,
      paramsA: [encounterId, 1, requestIds.turn],
      paramsB: [encounterId, 1, requestIds.turn],
      label: "el mismo turno",
    });
    requireCondition(
      isDeepStrictEqual(turnRace.responseA, turnRace.responseB)
        && turnRace.responseA?.revision === 2
        && turnRace.responseA?.result?.round === 1
        && turnRace.responseA?.data?.battles?.[encounterId]?.round === 1,
      "La repetición concurrente del turno no devolvió una sola respuesta aplicada."
    );
    requireCondition(
      await countReceipt(clientA, "player_combat_turn", requestIds.turn) === 1,
      "El turno idempotente no produjo exactamente un recibo."
    );

    const granted = await callInTransaction(
      clientA,
      dm.user_id,
      `SELECT private._dm_grant_item(
         'neo_test', $1::text, $2::integer, $3::uuid
       ) AS response`,
      ["morision", 2, requestIds.grant],
      "Conceder el objeto de preparación"
    );
    requireCondition(granted?.revision === 3, "No se pudo preparar el objeto para la victoria sintética.");

    const used = await callInTransaction(
      clientA,
      player.user_id,
      `SELECT private._player_use_item(
         'neo_test', $1::uuid, $2::integer, $3::integer, $4::uuid
       ) AS response`,
      [encounterId, 0, 3, requestIds.useItem],
      "Finalizar la batalla sintética"
    );
    requireCondition(
      used?.revision === 4 && used.result?.status === "won",
      "El objeto de preparación no produjo una victoria sintética."
    );

    const claimSql = `SELECT private._player_claim_reward(
       'neo_test', $1::uuid, $2::integer, $3::uuid
     ) AS response`;
    const claimRace = await runLockedRace({
      clientA,
      clientB,
      pidA,
      pidB,
      userIdA: player.user_id,
      userIdB: player.user_id,
      sql: claimSql,
      paramsA: [encounterId, 4, requestIds.claimA],
      paramsB: [encounterId, 4, requestIds.claimB],
      label: "la reclamación de recompensa",
      expectedErrorCode: "40001",
    });
    requireCondition(
      claimRace.responseA?.revision === 5
        && claimRace.responseA?.result?.claimed === true
        && claimRace.responseA?.data?.hero?.xp === 153
        && claimRace.responseA?.data?.battles?.[encounterId]?.claimed === true,
      "La primera reclamación no aplicó exactamente la recompensa sintética esperada."
    );
    requireCondition(
      await countReceipt(clientA, "player_claim_reward", requestIds.claimA) === 1
        && await countReceipt(clientA, "player_claim_reward", requestIds.claimB) === 0,
      "La carrera dejó recibos incompatibles con una única reclamación."
    );

    const retry = await callInTransaction(
      clientB,
      player.user_id,
      claimSql,
      [encounterId, 5, requestIds.claimRetry],
      "Reintentar una recompensa ya reclamada"
    );
    requireCondition(
      retry?.revision === 5
        && retry.result?.alreadyClaimed === true
        && retry.data?.hero?.xp === 153
        && retry.data?.inventory?.length === 0,
      "El reintento de recompensa duplicó XP, objetos o revisiones."
    );

    const challengeSendSql = `SELECT private._dm_send_challenge(
       'neo_test', $1::text, $2::text, $3::integer, $4::uuid
     ) AS response`;
    const challengeSendRace = await runLockedRace({
      clientA,
      clientB,
      pidA,
      pidB,
      userIdA: dm.user_id,
      userIdB: dm.user_id,
      sql: challengeSendSql,
      paramsA: ["cancion", "Concurrente A", 5, requestIds.challengeSendA],
      paramsB: ["abrazo", "Concurrente B", 6, requestIds.challengeSendB],
      label: "el envío concurrente de challenges",
      expectedErrorCode: "23505",
    });
    challengeInstanceId = challengeSendRace.responseA?.result?.instanceId;
    if (typeof challengeInstanceId === "string") notificationEventIds = [challengeInstanceId];
    requireCondition(
      challengeSendRace.responseA?.revision === 6
        && challengeSendRace.responseA?.data?.challenges?.current?.status === "sent"
        && typeof challengeInstanceId === "string"
        && isDeepStrictEqual(
          challengeSendRace.responseA.data.battles,
          used.data.battles
        ),
      "El envío concurrente no creó exactamente una instancia o alteró las batallas."
    );
    requireCondition(
      await countReceipt(clientA, "dm_send_challenge", requestIds.challengeSendA) === 1
        && await countReceipt(clientA, "dm_send_challenge", requestIds.challengeSendB) === 0,
      "La carrera de envío dejó recibos incompatibles con un único challenge activo."
    );

    const challengeAcceptSql = `SELECT private._player_respond_challenge(
       'neo_test', $1::uuid, 'accepted', $2::integer, $3::uuid
     ) AS response`;
    const challengeAcceptRace = await runLockedRace({
      clientA,
      clientB,
      pidA,
      pidB,
      userIdA: player.user_id,
      userIdB: player.user_id,
      sql: challengeAcceptSql,
      paramsA: [challengeInstanceId, 6, requestIds.challengeAcceptA],
      paramsB: [challengeInstanceId, 7, requestIds.challengeAcceptB],
      label: "la respuesta concurrente al challenge",
      expectedErrorCode: "22023",
    });
    requireCondition(
      challengeAcceptRace.responseA?.revision === 7
        && challengeAcceptRace.responseA.data?.challenges?.current?.status === "accepted",
      "La respuesta concurrente al challenge no aplicó una sola aceptación."
    );
    requireCondition(
      await countReceipt(clientA, "player_respond_challenge", requestIds.challengeAcceptA) === 1
        && await countReceipt(clientA, "player_respond_challenge", requestIds.challengeAcceptB) === 0,
      "La carrera de respuesta dejó recibos incompatibles con una única transición."
    );
    const createdNotifications = await safeQuery(
      clientA,
      `SELECT pg_catalog.count(*)::integer AS count
       FROM private.game_notifications
       WHERE game_state_id = 'neo_test'
         AND recipient_user_id = $2::uuid
         AND event_type = 'challenge.accepted'
         AND related_event_type = 'challenge'
         AND related_event_id = $1::uuid`,
      [challengeInstanceId, dm.user_id],
      "Verificar notificación del challenge"
    );
    requireCondition(
      createdNotifications.rows[0]?.count === 1,
      "La respuesta concurrente no generó exactamente una notificación."
    );

    const challengeCompleteSql = `SELECT private._dm_complete_challenge(
       'neo_test', $1::uuid, NULL, $2::integer, $3::uuid
     ) AS response`;
    const challengeCompleteRace = await runLockedRace({
      clientA,
      clientB,
      pidA,
      pidB,
      userIdA: dm.user_id,
      userIdB: dm.user_id,
      sql: challengeCompleteSql,
      paramsA: [challengeInstanceId, 7, requestIds.challengeComplete],
      paramsB: [challengeInstanceId, 7, requestIds.challengeComplete],
      label: "la finalización concurrente de un challenge",
    });
    requireCondition(
      isDeepStrictEqual(challengeCompleteRace.responseA, challengeCompleteRace.responseB)
        && challengeCompleteRace.responseA?.revision === 8
        && challengeCompleteRace.responseA?.data?.hero?.xp === 253
        && challengeCompleteRace.responseA?.data?.challenges?.current === null
        && challengeCompleteRace.responseA?.data?.challenges?.history?.at(-1)?.instanceId
          === challengeInstanceId
        && challengeCompleteRace.responseA?.data?.challenges?.history?.at(-1)?.xpAwarded === 100
        && isDeepStrictEqual(
          challengeCompleteRace.responseA.data.battles,
          used.data.battles
        ),
      "La finalización concurrente no fue idempotente o alteró XP/batallas."
    );
    requireCondition(
      await countReceipt(clientA, "dm_complete_challenge", requestIds.challengeComplete) === 1,
      "La finalización concurrente no produjo exactamente un recibo."
    );

    console.log("OK: dos sesiones PostgreSQL independientes verificadas.");
    console.log("OK: el mismo turno concurrente se aplicó una sola vez y devolvió la misma respuesta.");
    console.log("OK: dos reclamaciones concurrentes produjeron una sola recompensa; el reintento no duplicó XP ni objetos.");
    console.log("OK: envíos/respuestas concurrentes dejaron un solo challenge y una notificación; el XP se asignó una vez.");
  } catch (error) {
    primaryError = error instanceof SafeError
      ? error
      : new SafeError("La prueba falló; se omiten los detalles de conexión y del servidor.");
  } finally {
    if (snapshot && mutationStarted && connectedA) {
      try {
        await restoreSnapshot(clientA, snapshot, allRequestIds, notificationEventIds);
      } catch (error) {
        cleanupErrors.push(
          safeFailureMessage(
            error,
            "ERROR CRÍTICO: no se pudo confirmar la restauración de neo_test y/o la limpieza de sus recibos."
          )
        );
      }
    }
    if (lockAcquired && connectedA) {
      try {
        await clientA.query(
          "SELECT pg_catalog.pg_advisory_unlock($1::integer, $2::integer)",
          [LOCK_NAMESPACE, LOCK_KEY]
        );
      } catch {
        cleanupErrors.push("No se pudo liberar el bloqueo local del runner.");
      }
    }
    if (connectedB) {
      try {
        await clientB.end();
      } catch {
        cleanupErrors.push("No se pudo cerrar la segunda conexión PostgreSQL.");
      }
    }
    if (connectedA) {
      try {
        await clientA.end();
      } catch {
        cleanupErrors.push("No se pudo cerrar la primera conexión PostgreSQL.");
      }
    }
  }

  if (primaryError && cleanupErrors.length > 0) {
    throw new SafeError(
      `Falló la prueba: ${primaryError.message} Falló también la limpieza/cierre: ${cleanupErrors.join(" ")}`
    );
  }
  if (primaryError) throw primaryError;
  if (cleanupErrors.length > 0) {
    throw new SafeError(`Falló la limpieza/cierre: ${cleanupErrors.join(" ")}`);
  }
  if (snapshot && mutationStarted) {
    console.log("OK: neo_test fue restaurado y solo se limpiaron los recibos de esta ejecución.");
  }
}

main().catch((error) => {
  const message = error instanceof SafeError
    ? error.message
    : "Fallo inesperado; no se muestran detalles de conexión.";
  console.error(`ERROR: ${message}`);
  process.exitCode = 1;
});
