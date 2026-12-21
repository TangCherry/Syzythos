const PROTECTED_PROJECT_REFS = new Set([
  'kooaebewhqljmqzkqrgr',
  'onirzzegblnexmhoecha'
]);

export function isIsolatedProjectRef(value) {
  return typeof value === 'string'
    && /^[a-z]{20}$/.test(value)
    && !PROTECTED_PROJECT_REFS.has(value);
}
