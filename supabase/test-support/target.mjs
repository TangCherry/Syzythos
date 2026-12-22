const PROTECTED_PROJECT_REFS = new Set([
  'kooaebewhqljmqzkqrgr',
  'onirzzegblnexmhoecha'
]);

const AUTHORIZED_TEST_REF = 'onirzzegblnexmhoecha';

export function isIsolatedProjectRef(value) {
  return typeof value === 'string'
    && /^[a-z]{20}$/.test(value)
    && !PROTECTED_PROJECT_REFS.has(value);
}

export function isAuthorizedTestProjectRef(value) {
  return value === AUTHORIZED_TEST_REF;
}

export function isAuthorizedTestDatabaseUrl(value) {
  if (typeof value !== 'string') return false;
  try {
    const url = new URL(value);
    const username = decodeURIComponent(url.username);
    const direct = url.hostname === `db.${AUTHORIZED_TEST_REF}.supabase.co`
      && username === 'postgres';
    const pooler = url.hostname.endsWith('.pooler.supabase.com')
      && username === `postgres.${AUTHORIZED_TEST_REF}`;
    return ['postgres:', 'postgresql:'].includes(url.protocol)
      && Boolean(url.password) && url.pathname === '/postgres'
      && !url.search && !url.hash && Number(url.port || 5432) === 5432
      && (direct || pooler);
  } catch {
    return false;
  }
}
