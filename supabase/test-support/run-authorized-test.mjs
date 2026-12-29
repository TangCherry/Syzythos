import { Client } from 'pg';
import { readFile, realpath, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { isDeepStrictEqual } from 'node:util';
import { isAuthorizedTestDatabaseUrl, isAuthorizedTestProjectRef } from './target.mjs';

const root = fileURLToPath(new URL('../..', import.meta.url));
const ref = process.env.MUSCULES_ISOLATED_PROJECT_REF;
const connectionString = process.env.SUPABASE_TEST_DB_URL;
const backupPath = process.env.MUSCULES_TEST_BACKUP_PATH;
const action = process.argv[2];
const actions = new Set(['inspect', 'backup', 'prepare', 'migrate', 'integration', 'verify']);
const featureSignatures = [
  'private._challenge_reward_catalog()',
  'private._challenge_state(jsonb)',
  'private._dm_send_challenge(text,text,text,integer,uuid)',
  'private._player_respond_challenge(text,uuid,text,integer,uuid)',
  'private._dm_complete_challenge(text,uuid,integer,integer,uuid)',
  'private._dm_cancel_challenge(text,uuid,integer,uuid)',
  'public.dm_send_challenge(text,text,integer,uuid)',
  'public.player_respond_challenge(uuid,text,integer,uuid)',
  'public.dm_complete_challenge(uuid,integer,integer,uuid)',
  'public.dm_cancel_challenge(uuid,integer,uuid)',
  'private._notify_challenge_response()',
  'private._dm_list_notifications(text,integer)',
  'private._dm_mark_notification_read(text,uuid)',
  'private._dm_mark_all_notifications_read(text)',
  'public.dm_list_notifications(integer)',
  'public.dm_mark_notification_read(uuid)',
  'public.dm_mark_all_notifications()'
];
const baseline = {
  schemaVersion: 1, revision: 0,
  hero: { hp: 9, maxHp: 18, atk: 12, xp: 123, weapon: 'Synthetic Weapon', sign: 'Test', levelName: 'Test Hero' },
  inventory: [], currentEncounter: null, battles: {}
};

function assert(condition, message) {
  if (!condition) throw new Error(message);
}

function functionBody(sql, name) {
  const match = sql.match(new RegExp(`CREATE FUNCTION private\\.${name}\\([\\s\\S]*?\\nAS \\$\\$([\\s\\S]*?)\\$\\$;`));
  assert(match, `No se encontró la definición local de ${name}.`);
  return match[1];
}

function transactionBody(sql, ending) {
  const match = sql.match(new RegExp(`^[\\s\\S]*?\\bBEGIN;([\\s\\S]*)\\b${ending};\\s*$`));
  assert(match, 'El archivo SQL no tiene los límites de transacción esperados.');
  return match[1];
}

async function readFeatureStatus(client) {
  const signatures = featureSignatures
    .map(signature => `pg_catalog.to_regprocedure('${signature}')::oid`)
    .join(', ');
  const result = await client.query(`
    SELECT
      (SELECT count(*)::integer FROM pg_catalog.pg_proc p
       WHERE p.oid = ANY(ARRAY[${signatures}])) AS function_count,
      pg_catalog.to_regclass('private.game_notifications') IS NOT NULL AS notification_table,
      EXISTS (
        SELECT 1 FROM pg_catalog.pg_trigger t
        WHERE t.tgrelid = pg_catalog.to_regclass('public.game_state')
          AND t.tgname = 'game_state_notify_challenge_response'
          AND NOT t.tgisinternal
      ) AS notification_trigger`);
  const status = result.rows[0];
  const complete = status.function_count === featureSignatures.length
    && status.notification_table && status.notification_trigger;
  const absent = status.function_count === 0
    && !status.notification_table && !status.notification_trigger;
  return {
    status: complete ? 'complete' : absent ? 'absent' : 'partial',
    functionCount: status.function_count,
    notificationTable: status.notification_table,
    notificationTrigger: status.notification_trigger
  };
}

async function safeBackupPath() {
  assert(path.isAbsolute(backupPath || ''), 'MUSCULES_TEST_BACKUP_PATH debe ser una ruta absoluta.');
  const parent = await realpath(path.dirname(backupPath));
  const repo = await realpath(root);
  assert(parent !== repo && !parent.startsWith(`${repo}${path.sep}`), 'El respaldo debe estar fuera del repositorio.');
  return path.join(parent, path.basename(backupPath));
}

async function readContext(client) {
  const result = await client.query(`
    SELECT current_database() AS database_name, current_user AS executor,
      (SELECT count(*)::integer FROM public.game_state) AS state_count,
      (SELECT count(*)::integer FROM public.game_state WHERE id = 'neo_main') AS main_count,
      (SELECT count(*)::integer FROM public.game_state WHERE id = 'neo_test') AS test_count,
      (SELECT jsonb_build_object('data', data, 'updated_at', updated_at::text)
         FROM public.game_state WHERE id = 'neo_test') AS state,
      (SELECT count(*)::integer FROM public.game_members) AS members,
      (SELECT count(*)::integer FROM public.game_members m JOIN auth.users u ON u.id = m.user_id WHERE m.role = 'dm') AS dm,
      (SELECT count(*)::integer FROM public.game_members m JOIN auth.users u ON u.id = m.user_id WHERE m.role = 'player') AS player,
      (SELECT relrowsecurity FROM pg_catalog.pg_class WHERE oid = pg_catalog.to_regclass('public.game_state')) AS state_rls,
      (SELECT relrowsecurity AND NOT relforcerowsecurity FROM pg_catalog.pg_class
         WHERE oid = pg_catalog.to_regclass('private.game_rpc_receipts')) AS receipts_rls,
      NOT pg_catalog.has_schema_privilege('authenticated', 'private', 'USAGE')
        AND NOT pg_catalog.has_schema_privilege('anon', 'private', 'USAGE')
        AND pg_catalog.has_table_privilege('authenticated', 'public.game_state', 'SELECT')
        AND pg_catalog.has_table_privilege('authenticated', 'public.game_members', 'SELECT')
        AND NOT pg_catalog.has_table_privilege('authenticated', 'public.game_state', 'UPDATE')
        AND NOT pg_catalog.has_table_privilege('authenticated', 'public.game_state', 'INSERT')
        AND NOT pg_catalog.has_table_privilege('authenticated', 'public.game_state', 'DELETE')
        AND NOT pg_catalog.has_table_privilege('anon', 'public.game_state', 'UPDATE')
        AND NOT pg_catalog.has_table_privilege('anon', 'public.game_state', 'INSERT')
        AND NOT pg_catalog.has_table_privilege('anon', 'public.game_state', 'DELETE')
        AND NOT pg_catalog.has_table_privilege('authenticated', 'private.game_rpc_receipts', 'SELECT,INSERT,UPDATE,DELETE')
        AND NOT pg_catalog.has_table_privilege('anon', 'private.game_rpc_receipts', 'SELECT,INSERT,UPDATE,DELETE') AS client_permissions_safe,
      pg_catalog.to_regclass('muscules_test_meta.project_identity') IS NOT NULL AS has_marker`);
  const context = result.rows[0];
  assert(context.database_name === 'postgres' && context.executor === 'postgres', 'Base o rol administrativo inesperado.');
  assert(context.state_count === 1 && context.main_count === 0 && context.test_count === 1, 'Se requiere únicamente neo_test, sin neo_main.');
  assert(context.members === 2 && context.dm === 1 && context.player === 1, 'Se requiere exactamente un usuario Auth dm y uno player.');
  assert(context.state_rls && context.receipts_rls, 'RLS no coincide con los requisitos de prueba.');
  assert(context.client_permissions_safe, 'Los roles cliente tienen permisos directos no permitidos.');

  if (context.has_marker) {
    const marker = await client.query('SELECT project_ref, environment FROM muscules_test_meta.project_identity WHERE singleton IS TRUE');
    assert(marker.rows.length === 1 && marker.rows[0].project_ref === ref && marker.rows[0].environment === 'test', 'El marcador no corresponde a Syzythos Test.');
  }
  const definitions = await client.query(`
    SELECT p.proname AS name, p.oid::regprocedure::text AS signature, p.prosrc AS body,
      pg_catalog.pg_get_functiondef(p.oid) AS definition,
      pg_catalog.pg_get_userbyid(p.proowner) AS owner, p.prosecdef AS security_definer,
      p.proconfig AS settings, p.proacl::text AS acl
    FROM pg_catalog.pg_proc p
    WHERE p.oid IN (
      pg_catalog.to_regprocedure('private._write_state(text,jsonb)'),
      pg_catalog.to_regprocedure('private._player_use_item(text,uuid,integer,integer,uuid)')
    ) ORDER BY signature`);
  assert(definitions.rows.length === 2, 'Faltan funciones afectadas por la migración.');
  for (const fn of definitions.rows) {
    assert(fn.owner === context.executor && fn.security_definer && fn.settings?.includes('search_path=pg_catalog'), 'Propietario o configuración de funciones inesperados.');
  }
  return { context, definitions: definitions.rows, migrationStatus: await readFeatureStatus(client) };
}

async function assertFeatureInstallation(client, executor) {
  const signatures = featureSignatures
    .map(signature => `pg_catalog.to_regprocedure('${signature}')::oid`)
    .join(', ');
  const functions = await client.query(`
    SELECT p.oid::regprocedure::text AS signature,
      pg_catalog.pg_get_userbyid(p.proowner) AS owner,
      p.prosecdef AS security_definer,
      p.proconfig AS settings,
      pg_catalog.has_function_privilege('authenticated', p.oid, 'EXECUTE') AS authenticated_execute,
      pg_catalog.has_function_privilege('anon', p.oid, 'EXECUTE') AS anon_execute
    FROM pg_catalog.pg_proc p
    WHERE p.oid = ANY(ARRAY[${signatures}])
    ORDER BY signature`);
  assert(functions.rows.length === featureSignatures.length, 'Faltan funciones de Challenges o notificaciones.');
  for (const fn of functions.rows) {
    const privatePureHelper = [
      'private._challenge_reward_catalog()',
      'private._challenge_state(jsonb)'
    ].includes(fn.signature);
    assert(fn.owner === executor && fn.security_definer === !privatePureHelper
      && fn.settings?.includes('search_path=pg_catalog'),
    `Propietario o configuración inesperados en ${fn.signature}.`);
    const shouldBePublic = fn.signature.startsWith('public.');
    assert(fn.authenticated_execute === shouldBePublic && !fn.anon_execute,
      `Permisos inesperados en ${fn.signature}.`);
  }

  const table = await client.query(`
    SELECT c.relrowsecurity AS rls_enabled, c.relforcerowsecurity AS force_rls,
      pg_catalog.has_table_privilege('authenticated', c.oid, 'SELECT')
        OR pg_catalog.has_table_privilege('authenticated', c.oid, 'INSERT')
        OR pg_catalog.has_table_privilege('authenticated', c.oid, 'UPDATE')
        OR pg_catalog.has_table_privilege('authenticated', c.oid, 'DELETE')
        OR pg_catalog.has_table_privilege('anon', c.oid, 'SELECT')
        OR pg_catalog.has_table_privilege('anon', c.oid, 'INSERT')
        OR pg_catalog.has_table_privilege('anon', c.oid, 'UPDATE')
        OR pg_catalog.has_table_privilege('anon', c.oid, 'DELETE')
        OR pg_catalog.has_table_privilege('service_role', c.oid, 'SELECT')
        OR pg_catalog.has_table_privilege('service_role', c.oid, 'INSERT')
        OR pg_catalog.has_table_privilege('service_role', c.oid, 'UPDATE')
        OR pg_catalog.has_table_privilege('service_role', c.oid, 'DELETE') AS client_access
    FROM pg_catalog.pg_class c
    WHERE c.oid = pg_catalog.to_regclass('private.game_notifications')`);
  assert(table.rows.length === 1 && table.rows[0].rls_enabled && !table.rows[0].force_rls
    && !table.rows[0].client_access, 'RLS o permisos de game_notifications inesperados.');
  const uniqueEvent = await client.query(`
    SELECT EXISTS (
      SELECT 1 FROM pg_catalog.pg_constraint
      WHERE conrelid = pg_catalog.to_regclass('private.game_notifications')
        AND conname = 'game_notifications_unique_event'
        AND contype = 'u'
    ) AS present`);
  assert(uniqueEvent.rows[0].present, 'Falta la restricción de unicidad de notificaciones.');
  const status = await readFeatureStatus(client);
  assert(status.status === 'complete', 'Faltan objetos de las migraciones de Challenges o notificaciones.');
}

async function main() {
  assert(actions.has(action) && process.argv.length === 3, 'Acción requerida: inspect, backup, prepare, migrate, integration o verify.');
  assert(isAuthorizedTestProjectRef(ref) && isAuthorizedTestDatabaseUrl(connectionString), 'Destino rechazado antes de conectar: se requiere exclusivamente Syzythos Test.');
  const migration = await readFile(path.join(root, 'supabase/migrations/20261221220000_preserve_battle_results.sql'), 'utf8');
  const challengesMigration = await readFile(path.join(root, 'supabase/migrations/20261229120000_challenges_v1.sql'), 'utf8');
  const notificationsMigration = await readFile(path.join(root, 'supabase/migrations/20261229130000_dm_notifications_v1.sql'), 'utf8');
  const original = await readFile(path.join(root, 'supabase/migrations/20261120142706_secure_game_rpc.sql'), 'utf8');
  const writeOriginal = functionBody(original, '_write_state');
  const itemOriginal = functionBody(original, '_player_use_item');
  const writeNew = migration.match(/CREATE OR REPLACE FUNCTION private\._write_state\([\s\S]*?\nAS \$\$([\s\S]*?)\$\$;/)?.[1];
  const oldBranch = migration.match(/v_old text := \$old\$([\s\S]*?)\$old\$;/)?.[1];
  const newBranch = migration.match(/v_new text := \$new\$([\s\S]*?)\$new\$;/)?.[1];
  assert(writeNew && oldBranch && newBranch && itemOriginal.split(oldBranch).length === 2, 'No se pudo verificar la compatibilidad con los archivos locales.');
  const itemNew = itemOriginal.replace(oldBranch, newBranch);
  const client = new Client({ connectionString, connectionTimeoutMillis: 10000, ssl: { rejectUnauthorized: true } });
  let connected = false;
  let inTransaction = false;
  let integrationRequestIds = [];
  try {
    await client.connect();
    connected = true;
    const readOnly = ['inspect', 'backup', 'verify'].includes(action);
    await client.query(readOnly ? 'BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY' : 'BEGIN');
    inTransaction = true;
    await client.query("SET LOCAL statement_timeout = '30000ms'");
    if (!readOnly) {
      await client.query('LOCK TABLE public.game_state IN SHARE ROW EXCLUSIVE MODE');
    }
    const snapshot = await readContext(client);
    const write = snapshot.definitions.find(fn => fn.name === '_write_state');
    const item = snapshot.definitions.find(fn => fn.name === '_player_use_item');
    assert(write && item, 'No se pudieron identificar las funciones afectadas.');
    const originalVersion = write.body === writeOriginal && item.body === itemOriginal;
    const migratedVersion = write.body === writeNew && item.body === itemNew;
    assert(action === 'backup' || originalVersion || migratedVersion, 'Las definiciones difieren de las versiones locales conocidas; detener la operación.');
    const fixtureMatches = isDeepStrictEqual(snapshot.context.state.data, baseline);
    if (action === 'inspect') {
      console.log(`Destino verificado. Funciones: ${originalVersion ? 'compatibles antes de migrar' : 'preservación instalada'}. Challenges/notificaciones: ${snapshot.migrationStatus.status}. Fixture: ${fixtureMatches ? 'coincide' : 'no coincide'}. Marcador: ${snapshot.context.has_marker ? 'presente' : 'ausente'}.`);
    } else if (action === 'backup') {
      const destination = await safeBackupPath();
      await writeFile(destination, JSON.stringify({
        projectRef: ref,
        state: snapshot.context.state,
        definitions: snapshot.definitions,
        migrationStatus: snapshot.migrationStatus
      }, null, 2), { flag: 'wx', mode: 0o600 });
      console.log('Respaldo local privado creado sin sobrescribir archivos.');
    } else {
      assert(fixtureMatches, 'neo_test no coincide con el fixture; no se reemplazará automáticamente.');
      const backup = JSON.parse(await readFile(await safeBackupPath(), 'utf8'));
      assert(backup.projectRef === ref && isDeepStrictEqual(backup.state, snapshot.context.state), 'El respaldo no coincide con el estado actual.');
      if (action === 'verify') {
        assert(snapshot.context.has_marker && migratedVersion
          && backup.migrationStatus?.status === 'absent'
          && snapshot.migrationStatus.status === 'complete',
        'La verificación requiere el marcador, las migraciones exactas y un respaldo anterior a su instalación.');
        await assertFeatureInstallation(client, snapshot.context.executor);
        console.log('neo_test y updated_at coinciden con el respaldo; la migración está presente.');
        await client.query('ROLLBACK');
        inTransaction = false;
        return;
      }
      if (action === 'prepare' || action === 'migrate') {
        assert((originalVersion || migratedVersion)
          && isDeepStrictEqual(backup.definitions, snapshot.definitions),
        'El respaldo no coincide con las funciones conocidas anteriores a la validación.');
      }
      await client.query("SELECT pg_catalog.set_config('muscules.isolated_project_ref', $1, true)", [ref]);
      if (action === 'prepare') {
        assert(!snapshot.context.has_marker, 'El marcador ya existe; no se sobrescribirá.');
        const sql = await readFile(path.join(root, 'supabase/test-support/identity.sql'), 'utf8');
        await client.query(transactionBody(sql, 'COMMIT'));
        const after = await readContext(client);
        assert(after.context.has_marker && isDeepStrictEqual(after.context.state, snapshot.context.state), 'La verificación del marcador o del estado falló.');
      } else if (action === 'migrate') {
        assert(snapshot.context.has_marker, 'Falta el marcador de identidad.');
        assert(snapshot.migrationStatus.status === 'absent'
          && backup.migrationStatus?.status === 'absent',
        'Los objetos de Challenges/notificaciones ya existen o están incompletos; detener la migración.');
        assert(isDeepStrictEqual(backup.migrationStatus, snapshot.migrationStatus),
          'El estado de las migraciones no coincide con el respaldo.');
        await client.query(transactionBody(migration, 'COMMIT'));
        await client.query(transactionBody(challengesMigration, 'COMMIT'));
        await client.query(transactionBody(notificationsMigration, 'COMMIT'));
        const after = await readContext(client);
        const afterWrite = after.definitions.find(fn => fn.name === '_write_state');
        const afterItem = after.definitions.find(fn => fn.name === '_player_use_item');
        assert(afterWrite?.body === writeNew && afterItem?.body === itemNew, 'Las funciones migradas no coinciden con lo esperado.');
        assert(isDeepStrictEqual(after.context.state, snapshot.context.state), 'La migración alteró neo_test.');
        await assertFeatureInstallation(client, after.context.executor);
        for (const before of snapshot.definitions) {
          const current = after.definitions.find(fn => fn.name === before.name);
          assert(current && current.owner === before.owner && current.security_definer === before.security_definer
            && isDeepStrictEqual(current.settings, before.settings) && current.acl === before.acl,
          'La migración alteró el propietario, la configuración o los permisos de una función.');
        }
      } else {
        assert(snapshot.context.has_marker && migratedVersion
          && snapshot.migrationStatus.status === 'complete',
        'La integración requiere el marcador y las tres migraciones en orden.');
        await assertFeatureInstallation(client, snapshot.context.executor);
        const sql = await readFile(path.join(root, 'supabase/tests/secure_game_rpc.integration.sql'), 'utf8');
        integrationRequestIds = [...new Set([
          ...(sql.match(/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/gi) || []),
          ...[1, 2, 3].map(index => `60000000-0000-4000-8000-${String(index).padStart(12, '0')}`)
        ])];
        const collisions = await client.query("SELECT count(*)::integer AS count FROM private.game_rpc_receipts WHERE game_state_id = 'neo_test' AND request_id = ANY($1::uuid[])", [integrationRequestIds]);
        assert(collisions.rows[0].count === 0, 'Hay recibos previos con identificadores de esta prueba.');
        await client.query(transactionBody(sql, 'ROLLBACK'));
      }
      if (action === 'integration') {
        await client.query('ROLLBACK');
        inTransaction = false;
        await client.query('BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY');
        inTransaction = true;
        const after = await readContext(client);
        assert(isDeepStrictEqual(after.context.state, snapshot.context.state)
          && isDeepStrictEqual(after.definitions, snapshot.definitions)
          && isDeepStrictEqual(after.migrationStatus, snapshot.migrationStatus),
        'La comprobación posterior al rollback no coincide con el estado inicial.');
        const cleanup = await client.query(`
          SELECT pg_catalog.to_regnamespace('muscules_rpc_test') IS NULL AS schema_removed,
            (SELECT count(*)::integer FROM private.game_rpc_receipts
             WHERE game_state_id = 'neo_test' AND request_id = ANY($1::uuid[])) AS receipt_count`,
        [integrationRequestIds]);
        assert(cleanup.rows[0].schema_removed && cleanup.rows[0].receipt_count === 0, 'Quedaron objetos o recibos de la integración.');
        await client.query('ROLLBACK');
        inTransaction = false;
        console.log('Pruebas SQL aprobadas; rollback y estado verificados.');
        return;
      }
      await client.query('COMMIT');
      inTransaction = false;
      console.log(action === 'prepare' ? 'Marcador de Test creado.' : 'Migración incremental aplicada en Test.');
      return;
    }
    await client.query('ROLLBACK');
    inTransaction = false;
  } finally {
    if (inTransaction) {
      try { await client.query('ROLLBACK'); } catch { console.error('ERROR: no se pudo confirmar el rollback.'); process.exitCode = 1; }
    }
    if (connected) await client.end();
  }
}

main().catch(error => {
  const code = typeof error.code === 'string' && /^[0-9A-Z]{5}$/.test(error.code) ? ` (SQLSTATE ${error.code})` : '';
  console.error(`ERROR: ${error.message?.includes('contraseña') ? 'Error de conexión' : error.message}${code}`);
  process.exitCode = 1;
});
