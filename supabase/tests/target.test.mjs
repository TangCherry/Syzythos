import { test } from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import {
  isAuthorizedTestDatabaseUrl,
  isAuthorizedTestProjectRef,
  isIsolatedProjectRef
} from '../test-support/target.mjs';

const testRef = 'onirzzegblnexmhoecha';
const production = 'kooaebewhqljmqzkqrgr';
const direct = `postgresql://postgres:synthetic@db.${testRef}.supabase.co:5432/postgres`;
const pooler = `postgresql://postgres.${testRef}:synthetic@aws-0-region.pooler.supabase.com:5432/postgres`;

test('solo Test se autoriza explícitamente; el navegador aislado sigue bloqueando Test y producción', () => {
  assert.equal(isAuthorizedTestProjectRef(testRef), true);
  for (const ref of [production, 'aaaaaaaaaaaaaaaaaaaa', '', null]) {
    assert.equal(isAuthorizedTestProjectRef(ref), false);
  }
  assert.equal(isIsolatedProjectRef(testRef), false);
  assert.equal(isIsolatedProjectRef(production), false);
  assert.equal(isIsolatedProjectRef('aaaaaaaaaaaaaaaaaaaa'), true);
});

test('la URL exige el host o usuario de pooler exacto de Test sin parámetros', () => {
  assert.equal(isAuthorizedTestDatabaseUrl(direct), true);
  assert.equal(isAuthorizedTestDatabaseUrl(pooler), true);
  for (const url of [
    direct.replace(testRef, production),
    pooler.replace(testRef, production),
    direct.replace('.supabase.co', '.supabase.co.example.com'),
    direct.replace(':5432/', ':6543/'),
    `${direct}?sslmode=disable`,
    `${direct}#fragment`,
    direct.replace('/postgres', '/other'),
    direct.replace(':synthetic@', '@'),
    'https://example.invalid',
    null
  ]) assert.equal(isAuthorizedTestDatabaseUrl(url), false);
});

test('los runners rechazan producción y discrepancias antes de conectarse', () => {
  const cases = ['inspect', 'backup', 'prepare', 'migrate', 'integration', 'verify'].flatMap(action => [
    ['supabase/test-support/run-authorized-test.mjs', [action], production, direct.replace(testRef, production)],
    ['supabase/test-support/run-authorized-test.mjs', [action], testRef, direct.replace(testRef, production)]
  ]);
  cases.push(
    ['supabase/tests/run_concurrency.mjs', [], production, direct.replace(testRef, production)],
    ['supabase/tests/run_concurrency.mjs', [], testRef, direct.replace(testRef, production)]
  );
  for (const [script, args, ref, url] of cases) {
    const result = spawnSync(process.execPath, [script, ...args], {
      env: { ...process.env, MUSCULES_ISOLATED_PROJECT_REF: ref, SUPABASE_TEST_DB_URL: url },
      encoding: 'utf8',
      timeout: 5000
    });
    assert.equal(result.status, 1, result.stderr);
    assert.match(result.stderr, /rechazado antes de conectar|proyecto aislado permitido|URL no corresponde/);
    assert.doesNotMatch(result.stderr, /synthetic/);
  }
});
