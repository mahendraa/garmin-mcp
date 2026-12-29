import test from 'node:test';
import assert from 'node:assert/strict';
import { scopedActivities } from '../lib/supabase/runner-scope.ts';

function client({ user = 'user-a', runner = 'runner-a', authError = null, runnerError = null } = {}) {
  const calls = [];
  return {
    calls,
    auth: { async getUser() { return { data: { user: user ? { id: user } : null }, error: authError }; } },
    from(table) {
      calls.push(['from', table]);
      return {
        select(columns) {
          calls.push(['select', columns]);
          return {
            eq(column, value) {
              calls.push(['eq', column, value]);
              if (table === 'runners') {
                return { async maybeSingle() { return { data: runner ? { id: runner } : null, error: runnerError }; } };
              }
              return { table, column, value };
            },
          };
        },
      };
    },
  };
}

test('scopes activity reads to the mapped runner, not the auth user', async () => {
  const db = client();
  const { query } = await scopedActivities(db, 'distance_m');
  assert.deepEqual(query, { table: 'activities', column: 'runner_id', value: 'runner-a' });
  assert.deepEqual(db.calls, [
    ['from', 'runners'], ['select', 'id'], ['eq', 'user_id', 'user-a'],
    ['from', 'activities'], ['select', 'distance_m'], ['eq', 'runner_id', 'runner-a'],
  ]);
});

test('different users receive different runner scopes', async () => {
  const { query } = await scopedActivities(client({ user: 'user-b', runner: 'runner-b' }), '*');
  assert.equal(query.value, 'runner-b');
});

test('rejects unauthenticated requests before querying', async () => {
  const db = client({ user: null });
  await assert.rejects(scopedActivities(db, '*'), /Authentication required/);
  assert.deepEqual(db.calls, []);
});

test('rejects missing and failed runner mappings before reading activities', async () => {
  for (const options of [{ runner: null }, { runnerError: new Error('lookup failed') }]) {
    const db = client(options);
    await assert.rejects(scopedActivities(db, '*'), /Personal runner access unavailable/);
    assert.equal(db.calls.some(([operation, table]) => operation === 'from' && table === 'activities'), false);
  }
});

test('does not execute the PostgREST thenable before tool filters are applied', async () => {
  const db = client();
  const originalFrom = db.from.bind(db);
  let executed = false;
  db.from = (table) => {
    const builder = originalFrom(table);
    if (table !== 'activities') return builder;
    return { select(columns) {
      const selected = builder.select(columns);
      return { eq(column, value) {
        const query = selected.eq(column, value);
        return { ...query, then(resolve) { executed = true; resolve({ data: [] }); } };
      } };
    } };
  };
  const { query } = await scopedActivities(db, '*');
  assert.equal(executed, false);
  await query;
  assert.equal(executed, true);
});
