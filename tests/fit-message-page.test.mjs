import test from 'node:test';
import assert from 'node:assert/strict';
import { pageOtherMessages } from '../lib/fit-message-page.ts';

const messages = [{ type: 'unknown_233', fields: [1] }, { type: 'lap_extra', fields: [2] },
  { type: 'unknown_233', fields: [3] }];
test('summarizes without returning raw messages by default', () => {
  const result = pageOtherMessages(messages, false, 0, 1);
  assert.deepEqual(result.other_message_counts, { unknown_233: 2, lap_extra: 1 });
  assert.deepEqual(result.other_messages, []);
  assert.equal(result.next_other_offset, null);
});
test('paginates opt-in messages', () => {
  const first = pageOtherMessages(messages, true, 0, 2);
  assert.deepEqual(first.other_messages, messages.slice(0, 2));
  assert.equal(first.next_other_offset, 2);
  const last = pageOtherMessages(messages, true, 2, 2);
  assert.deepEqual(last.other_messages, messages.slice(2));
  assert.equal(last.next_other_offset, null);
});
