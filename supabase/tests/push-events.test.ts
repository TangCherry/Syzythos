import { strict as assert } from 'node:assert';
import { PGlite } from 'npm:@electric-sql/pglite@0.6.4';

const player = '00000000-0000-4000-8000-000000000001';
const dm = '00000000-0000-4000-8000-000000000002';
const oldBattle = '00000000-0000-4000-8000-000000000003';
const migrations = [
  '20261120140000_v1_public_schema.sql',
  '20261120142706_secure_game_rpc.sql',
  '20261120204500_fix_to_jsonb_text_literals.sql',
  '20261120210000_v1_permissions.sql',
  '20261221220000_preserve_battle_results.sql',
  '20261229120000_challenges_v1.sql',
  '20261229130000_dm_notifications_v1.sql',
  '20261229140000_web_push_subscriptions_v1.sql',
  '20261229150000_web_push_delivery_v1.sql'
];

Deno.test('eventos confirmados, deduplicación, exclusiones y cola en PostgreSQL aislado en memoria', async () => {
  const db = new PGlite();
  try {
    await db.exec(`
      CREATE ROLE anon;
      CREATE ROLE authenticated;
      CREATE ROLE service_role;
      CREATE SCHEMA auth;
      CREATE TABLE auth.users (id uuid PRIMARY KEY);
      CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE
        AS $$ SELECT NULLIF(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
    `);
    for (const migration of migrations) {
      await db.exec(await Deno.readTextFile(`supabase/migrations/${migration}`));
    }
    await db.query('INSERT INTO auth.users (id) VALUES ($1), ($2)', [player, dm]);
    await db.query("INSERT INTO public.game_members (user_id, role) VALUES ($1, 'player'), ($2, 'dm')", [player, dm]);
    const data = {
      schemaVersion: 1, revision: 0,
      hero: { hp: 100, maxHp: 100, atk: 10, xp: 0 },
      inventory: ['morision', 'llave'],
      currentEncounter: null,
      battles: { [oldBattle]: { encounterId: oldBattle, enemyId: 'ojo', status: 'won' } }
    };
    await db.query("INSERT INTO public.game_state (id, data) VALUES ('neo_main', $1::jsonb)", [JSON.stringify(data)]);
    const subscribe = async (user: string, token: string) => {
      await db.query(`INSERT INTO private.push_subscriptions
        (endpoint,user_id,game_state_id,p256dh,auth) VALUES ($1,$2,'neo_main',$3,$4)`,
      [`https://fcm.googleapis.com/fcm/send/${token}`, user, `B${'A'.repeat(86)}`, 'A'.repeat(22)]);
    };
    await subscribe(player, 'neo-a');
    await subscribe(player, 'neo-b');
    await subscribe(dm, 'cherry-a');
    await db.exec(await Deno.readTextFile('supabase/migrations/20261229160000_web_push_events_v1.sql'));

    const count = async (type: string) => Number((await db.query<{ n: number }>(
      'SELECT count(*)::integer AS n FROM private.push_events WHERE event_type = $1', [type]
    )).rows[0].n);
    const revision = async () => Number((await db.query<{ revision: number }>(
      "SELECT (data->>'revision')::integer AS revision FROM public.game_state WHERE id = 'neo_main'"
    )).rows[0].revision);
    const rpc = async (user: string, sql: string, args: unknown[]) => {
      await db.exec('SET ROLE authenticated');
      try {
        await db.query("SELECT set_config('request.jwt.claim.sub', $1, false)", [user]);
        const result = await db.query<{ result: Record<string, unknown> }>(sql, args);
        return result.rows[0].result;
      } finally {
        await db.exec('RESET ROLE');
      }
    };
    const resultOf = (value: Record<string, unknown>) => value.result as Record<string, unknown>;

    assert.equal((await db.query<{ n: number }>('SELECT count(*)::integer AS n FROM private.push_events')).rows[0].n, 0);
    await db.exec('BEGIN');
    await rpc(dm, 'SELECT public.dm_grant_item($1,$2,$3) AS result', ['bola', await revision(), crypto.randomUUID()]);
    assert.equal(await count('inventory.gift'), 1);
    await db.exec('ROLLBACK');
    assert.equal(await count('inventory.gift'), 0);
    const giftRevision = await revision();
    const giftId = crypto.randomUUID();
    await rpc(dm, 'SELECT public.dm_grant_item($1,$2,$3) AS result', ['bola', giftRevision, giftId]);
    await rpc(dm, 'SELECT public.dm_grant_item($1,$2,$3) AS result', ['bola', giftRevision, giftId]);
    assert.equal(await count('inventory.gift'), 1);
    await subscribe(player, 'neo-new');
    const giftDeliveries = await db.query<{ n: number }>(`
      SELECT count(*)::integer AS n FROM private.push_deliveries d
      JOIN private.push_events e ON e.id = d.event_id WHERE e.event_type = 'inventory.gift'`);
    assert.equal(giftDeliveries.rows[0].n, 2);

    const challengeRevision = await revision();
    const challengeRequest = crypto.randomUUID();
    const challenge = await rpc(dm, 'SELECT public.dm_send_challenge($1,$2,$3,$4) AS result',
      ['abrazo', '', challengeRevision, challengeRequest]);
    await rpc(dm, 'SELECT public.dm_send_challenge($1,$2,$3,$4) AS result',
      ['abrazo', '', challengeRevision, challengeRequest]);
    const challengeId = resultOf(challenge).instanceId;
    const responseRevision = await revision();
    const responseRequest = crypto.randomUUID();
    await rpc(player, 'SELECT public.player_respond_challenge($1,$2,$3,$4) AS result',
      [challengeId, 'accepted', responseRevision, responseRequest]);
    await rpc(player, 'SELECT public.player_respond_challenge($1,$2,$3,$4) AS result',
      [challengeId, 'accepted', responseRevision, responseRequest]);
    assert.equal(await count('challenge.sent'), 1);
    assert.equal(await count('challenge.accepted'), 1);
    await rpc(dm, 'SELECT public.dm_cancel_challenge($1,$2,$3) AS result',
      [challengeId, await revision(), crypto.randomUUID()]);
    const rejectedChallenge = await rpc(dm, 'SELECT public.dm_send_challenge($1,$2,$3,$4) AS result',
      ['abrazo', '', await revision(), crypto.randomUUID()]);
    await rpc(player, 'SELECT public.player_respond_challenge($1,$2,$3,$4) AS result',
      [resultOf(rejectedChallenge).instanceId, 'rejected', await revision(), crypto.randomUUID()]);
    assert.equal(await count('challenge.rejected'), 1);
    assert.equal((await db.query<{ n: number }>('SELECT count(*)::integer AS n FROM private.game_notifications')).rows[0].n, 2);

    const encounter = async (enemy: string) => resultOf(await rpc(dm,
      'SELECT public.dm_activate_encounter($1,$2,$3,$4) AS result',
      [enemy, '', await revision(), crypto.randomUUID()])).encounterId;
    await encounter('carrotnero');
    const winningEncounter = await encounter('carrotnero');
    assert.equal(await count('encounter.activated'), 2);
    assert.equal(await count('battle.lost'), 0);
    const winRevision = await revision();
    const winRequest = crypto.randomUUID();
    await rpc(player, 'SELECT public.player_use_item($1,$2,$3,$4) AS result',
      [winningEncounter, 0, winRevision, winRequest]);
    await rpc(player, 'SELECT public.player_use_item($1,$2,$3,$4) AS result',
      [winningEncounter, 0, winRevision, winRequest]);
    assert.equal(await count('battle.won'), 1);

    const escapeEncounter = await encounter('carrotnero');
    await rpc(player, 'SELECT public.player_use_item($1,$2,$3,$4) AS result',
      [escapeEncounter, 0, await revision(), crypto.randomUUID()]);
    assert.equal(await count('battle.lost'), 0);

    await rpc(dm, 'SELECT public.dm_update_hero($1,$2,$3,$4,$5,$6) AS result',
      [1, 100, 0, 0, await revision(), crypto.randomUUID()]);
    await encounter('bola');
    assert.equal(await count('battle.lost'), 1);
    await rpc(dm, 'SELECT public.dm_update_hero($1,$2,$3,$4,$5,$6) AS result',
      [1, 100, 0, 0, await revision(), crypto.randomUUID()]);
    const lostEncounter = await encounter('duendecillo');
    await rpc(player, 'SELECT public.player_combat_turn($1,$2,$3) AS result',
      [lostEncounter, await revision(), crypto.randomUUID()]);
    assert.equal(await count('battle.lost'), 2);

    await rpc(dm, 'SELECT public.dm_update_hero($1,$2,$3,$4,$5,$6) AS result',
      [100, 100, 0, 0, await revision(), crypto.randomUUID()]);
    await encounter('carrotnero');
    await rpc(dm, 'SELECT public.dm_update_hero($1,$2,$3,$4,$5,$6) AS result',
      [0, 100, 0, 0, await revision(), crypto.randomUUID()]);
    assert.equal(await count('battle.lost'), 3);

    await rpc(dm, 'SELECT public.dm_update_hero($1,$2,$3,$4,$5,$6) AS result',
      [100, 100, 0, 0, await revision(), crypto.randomUUID()]);
    const expiring = await encounter('carrotnero');
    await db.exec("SELECT set_config('request.jwt.claim.sub', '', false)");
    await db.query(`UPDATE public.game_state SET data =
      jsonb_set(jsonb_set(data, ARRAY['battles',$1,'expiresAt'], '0'::jsonb),
        '{currentEncounter,expiresAt}', '0'::jsonb) WHERE id = 'neo_main'`, [expiring]);
    await rpc(player, 'SELECT public.player_combat_turn($1,$2,$3) AS result',
      [expiring, await revision(), crypto.randomUUID()]);
    assert.equal(await count('battle.lost'), 3);

    await db.exec('ALTER TABLE private.push_deliveries ADD CONSTRAINT synthetic_failure CHECK (false) NOT VALID');
    const gift = await rpc(dm, 'SELECT public.dm_grant_item($1,$2,$3) AS result',
      ['bola', await revision(), crypto.randomUUID()]);
    assert.equal(resultOf(gift).granted, 'bola');
    assert.equal(await count('inventory.gift'), 1);
    const encountersBeforeFailure = await count('encounter.activated');
    assert.ok(await encounter('carrotnero'));
    assert.equal(await count('encounter.activated'), encountersBeforeFailure);
    await db.exec('ALTER TABLE private.push_deliveries DROP CONSTRAINT synthetic_failure');

    const eventTypes = await db.query(`SELECT DISTINCT event_type, title, destination, recipient_user_id
      FROM private.push_events ORDER BY event_type`);
    assert.deepEqual(eventTypes.rows, [
      { event_type: 'battle.lost', title: 'Una batalla perdida.', destination: 'dm-encuentro.html', recipient_user_id: dm },
      { event_type: 'battle.won', title: '¡Victoria!', destination: 'dm-encuentro.html', recipient_user_id: dm },
      { event_type: 'challenge.accepted', title: '¡Reto aceptado!', destination: 'dm-challenge.html', recipient_user_id: dm },
      { event_type: 'challenge.rejected', title: 'Un reto se ha escapado.', destination: 'dm-challenge.html', recipient_user_id: dm },
      { event_type: 'challenge.sent', title: 'Algo se mueve entre la maleza...', destination: 'challenge.html', recipient_user_id: player },
      { event_type: 'encounter.activated', title: '¡Un enemigo se aproxima!', destination: 'combate.html', recipient_user_id: player },
      { event_type: 'inventory.gift', title: '¡Una sorpresa para ti!', destination: 'inventario.html', recipient_user_id: player }
    ]);

    await db.query('DELETE FROM private.push_subscriptions WHERE endpoint = $1',
      ['https://fcm.googleapis.com/fcm/send/neo-a']);
    await db.query('UPDATE private.push_subscriptions SET updated_at = clock_timestamp() WHERE endpoint = $1',
      ['https://fcm.googleapis.com/fcm/send/neo-b']);
    await db.exec("SET ROLE service_role");
    const claimed = (await db.query<{ jobs: Array<Record<string, unknown>> }>(
      'SELECT public._claim_push_deliveries() AS jobs')).rows[0].jobs;
    assert.equal(claimed.length, 10);
    assert.equal(claimed.some(job => job.subscription === null), true);
    const claimedAgain = (await db.query<{ jobs: Array<Record<string, unknown>> }>(
      'SELECT public._claim_push_deliveries() AS jobs')).rows[0].jobs;
    assert.equal(claimedAgain.some(job => claimed.some(first => first.delivery_id === job.delivery_id)), false);
    const first = claimed[0].delivery_id;
    assert.equal((await db.query<{ ok: boolean }>(
      "SELECT public._finish_push_delivery($1, 'sent') AS ok", [first])).rows[0].ok, true);
    assert.equal((await db.query<{ ok: boolean }>(
      "SELECT public._finish_push_delivery($1, 'sent') AS ok", [first])).rows[0].ok, false);
    await db.exec('RESET ROLE; SET ROLE authenticated');
    await assert.rejects(() => db.query('SELECT public._claim_push_deliveries()'), /permission denied/);
    await assert.rejects(() => db.query('SELECT * FROM private.push_events'), /permission denied/);
    await db.exec('RESET ROLE');
  } finally {
    await db.close();
  }
});
