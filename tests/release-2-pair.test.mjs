import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const read = path => readFileSync(new URL(path, import.meta.url), 'utf8');
const sql = text => text.replace(/^--.*$/gm, '').trim();
const rehearsal = sql(read('./sql/staging-release-2-rollback.sql'));

test('the staging rehearsal exercises both reviewed transaction bodies', () => {
  assert.match(rehearsal, /^begin;/i);
  assert.match(rehearsal, /rollback;$/i);
  assert.doesNotMatch(rehearsal, /^commit;/im);
  for (const step of ['rollout', 'rollback']) {
    const script = sql(read('../docs/release-2-production-' + step + '.sql'));
    assert.match(script, /^begin;[\s\S]*commit;$/i);
    const body = script.slice('begin;'.length, -'commit;'.length).trim();
    assert.doesNotMatch(body, /^(commit|rollback|begin);/im);
    // The rehearsal adds a negative test between catalog creation and restore.
    const parts = step === 'rollback' ? body.split(/(?=^do \$restore\$)/m) : [body];
    for (const part of parts) assert.ok(rehearsal.includes(part.trim()), 'Rehearse changed ' + step + ' SQL');
  }
});
