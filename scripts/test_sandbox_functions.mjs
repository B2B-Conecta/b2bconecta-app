// Run the existing pure Deno handler tests with Node's test runner.
// No Deno runtime emulation beyond registering tests; no network or DB access.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { previewOrigin } from '../supabase/functions/product-share-preview/origin.ts';

globalThis.Deno = { test };
await import('../supabase/functions/profit-stock-sync/handler_test.ts');

test('share preview destinations are isolated by project', () => {
  assert.equal(previewOrigin('https://czswojzpekcsisudgfsg.supabase.co'), 'http://localhost:3001');
  assert.equal(previewOrigin('https://kdrccmqcrruixuworlmz.supabase.co'), 'https://b2bconecta-app-git-dev-b2bconecta.vercel.app');
  assert.equal(previewOrigin('https://fzugzjcwdzcwfxgviltw.supabase.co'), 'https://app.b2bconecta.com.ve');
});
