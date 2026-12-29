import test from 'node:test';
import assert from 'node:assert/strict';
import { safeRedirect } from '../lib/safe-redirect.ts';

const origin = 'https://example.com';
test('allows internal consent redirects', () => {
  const path = '/oauth/consent?authorization_id=abc';
  assert.equal(safeRedirect(path, origin), path);
});
test('rejects external and ambiguous redirects', () => {
  for (const path of [null, '', 'https://evil.example', '//evil.example',
    '/\\evil.example', '/%5cevil.example', '/%2fexample.com',
    '/%255cevil.example', '/a/..//evil.example', '/%0a/evil.example', '/%']) {
    assert.equal(safeRedirect(path, origin), '/', String(path));
  }
});
