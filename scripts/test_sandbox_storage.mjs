// Reversible Storage checks using a repository icon and a fictitious account.
import fs from 'node:fs';
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';

const config = {};
for (const name of ['sandbox.env', 'sandbox.env.local', 'qa.env.local']) {
  for (const line of fs.readFileSync(new URL(`../config/env/${name}`, import.meta.url), 'utf8').split(/\r?\n/)) {
    const match = /^([A-Z_]+)=(.*)$/.exec(line);
    if (match) config[match[1]] = match[2].trim();
  }
}
const base = config.NEXT_PUBLIC_SUPABASE_URL;
assert.equal(base, 'https://czswojzpekcsisudgfsg.supabase.co');
assert.equal(config.QA_SUPABASE_PROJECT_REF, 'czswojzpekcsisudgfsg');
const apikey = config.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY;
const image = fs.readFileSync(new URL('../web/icons/Icon-192.png', import.meta.url));
async function checked(url, options, status = 200) {
  const response = await fetch(url, { ...options, signal: AbortSignal.timeout(20000) });
  assert.equal(response.status, status, `${options?.method ?? 'GET'} ${new URL(url).pathname}`);
  return response;
}
const auth = await checked(`${base}/auth/v1/token?grant_type=password`, {
  method: 'POST', headers: { apikey, 'Content-Type': 'application/json' },
  body: JSON.stringify({ email: config.QA_IMPORTADOR_EMAIL, password: config.QA_IMPORTADOR_PASSWORD }),
});
const session = await auth.json();
const headers = { apikey, Authorization: `Bearer ${session.access_token}` };
const uploaded = [];
const results = [];
try {
  for (const bucket of ['product-images', 'profile-logos']) {
    const object = `${session.user.id}/sandbox-qa/${randomUUID()}.png`;
    await checked(`${base}/storage/v1/object/${bucket}/${object}`, {
      method: 'POST', headers: { ...headers, 'Content-Type': 'image/png' }, body: image,
    });
    uploaded.push({ bucket, object });
    const download = await checked(`${base}/storage/v1/object/authenticated/${bucket}/${object}`, { headers });
    assert.deepEqual(Buffer.from(await download.arrayBuffer()), image);
    if (bucket === 'product-images') {
      const publicDownload = await checked(`${base}/storage/v1/object/public/${bucket}/${object}`);
      assert.deepEqual(Buffer.from(await publicDownload.arrayBuffer()), image);
    } else {
      const anonymous = await fetch(`${base}/storage/v1/object/public/${bucket}/${object}`, { signal: AbortSignal.timeout(20000) });
      assert.ok([400, 403, 404].includes(anonymous.status), 'Private logo must not be publicly readable');
    }
    results.push({ bucket, upload: 'OK', download: 'OK', visibility: 'OK' });
  }
} finally {
  const cleanupErrors = [];
  for (const { bucket, object } of uploaded) {
    try {
      await checked(`${base}/storage/v1/object/${bucket}`, {
        method: 'DELETE', headers: { ...headers, 'Content-Type': 'application/json' }, body: JSON.stringify({ prefixes: [object] }),
      });
    } catch (error) { cleanupErrors.push(error); }
  }
  try { await checked(`${base}/auth/v1/logout?scope=local`, { method: 'POST', headers }, 204); }
  catch (error) { cleanupErrors.push(error); }
  if (cleanupErrors.length) throw new AggregateError(cleanupErrors, 'Sandbox cleanup incomplete');
}
fs.mkdirSync(new URL('../build/local-audit/', import.meta.url), { recursive: true });
fs.writeFileSync(new URL('../build/local-audit/sandbox-storage.json', import.meta.url), JSON.stringify(results, null, 2));
console.log(JSON.stringify({ results, temporaryFilesRemoved: true }));
