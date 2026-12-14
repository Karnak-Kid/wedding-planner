// Optional real Workers-runtime smoke test. EVERAFTER_WRANGLER must point to
// a Wrangler executable. Never contacts a deployed Worker or uses live keys.
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { once } from 'node:events';
import { mkdirSync, mkdtempSync, rmSync } from 'node:fs';
import { createServer } from 'node:net';
import { resolve } from 'node:path';
import test from 'node:test';
import { setTimeout as delay } from 'node:timers/promises';

const wrangler = process.env.EVERAFTER_WRANGLER;

async function localWorker(t, key) {
  const portCheck = createServer();
  portCheck.listen(0, '127.0.0.1');
  await once(portCheck, 'listening');
  const { port } = portCheck.address();
  portCheck.close();
  await once(portCheck, 'close');
  mkdirSync('.tooling', { recursive: true });
  const dir = mkdtempSync(resolve('.tooling/worker-test-'));
  const child = spawn(wrangler, [
    'dev', '--local', '--config', 'server/cloud/wrangler.jsonc',
    '--ip', '127.0.0.1', '--port', String(port), '--inspector-port', '0',
    '--persist-to', dir, '--show-interactive-dev-session=false',
    '--var', 'EVERAFTER_CREATE_KEY:' + key,
  ], {
    env: {
      ...process.env, WRANGLER_SEND_METRICS: 'false',
      CLOUDFLARE_LOAD_DEV_VARS_FROM_DOT_ENV: 'false',
    },
    stdio: ['ignore', 'ignore', 'pipe'],
  });
  let errors = '';
  child.stderr.on('data', text => errors += text);
  t.after(async () => {
    if (child.exitCode === null && child.signalCode === null) {
      const closed = once(child, 'close');
      child.kill('SIGTERM');
      await closed;
    }
    rmSync(dir, { recursive: true, force: true });
  });
  const base = 'http://127.0.0.1:' + port + '/v1';
  for (let count = 0; count < 150; count++) {
    if (child.exitCode !== null) break;
    const probe = await fetch(base + '/events').catch(() => null);
    if (probe) {
      await probe.body?.cancel();
      return async (path, { method = 'GET', token, body, status = 200 } = {}) => {
        const response = await fetch(base + path, {
          method, redirect: 'error', signal: AbortSignal.timeout(8000),
          headers: {
            'content-type': 'application/json',
            ...token && { authorization: 'Bearer ' + token },
          },
          body: JSON.stringify(body),
        });
        assert.equal(response.status, status, method + ' ' + path + ' status');
        return status === 204 ? null : response.json();
      };
    }
    await delay(100);
  }
  throw new Error('Wrangler failed to start. ' + errors.replaceAll(key, '[redacted]').slice(0, 400));
}

test('local Worker authenticates, stores large plans atomically, updates readers and revokes access', {
  skip: !wrangler && 'Set EVERAFTER_WRANGLER to test the production Worker locally.',
}, async t => {
  const createKey = randomBytes(32).toString('base64url');
  const call = await localWorker(t, createKey);
  const plan = {
    version: 1, weddingName: 'Ceremony', budget: 10000, currencyCode: 'USD',
    events: [], tasks: [], guests: [], options: [], notes: [],
  };
  const owner = await call('/events', {
    method: 'POST', token: createKey, body: { plan, device: 'Mac' }, status: 201,
  });
  const path = '/events/' + owner.eventId;
  await call(path, { status: 401 });
  await call(path, { token: createKey, status: 403 });
  const { invite } = await call(path + '/invites', { method: 'POST', token: owner.token, status: 201 });
  const join = { method: 'POST', body: { invite, device: 'Phone' } };
  const editor = await call('/join', { ...join, status: 201 });
  await call('/join', { ...join, status: 410 });
  await call(path + '/members', { token: editor.token, status: 403 });
  const present = (who, after, status = 200) => call(path + '/presence', {
    method: 'POST', token: who.token, status,
    body: { session: 'd'.repeat(32), after, wait: 20 },
  });
  const alone = await present(owner);
  assert.deepEqual(alone.members, [{ id: owner.memberId, name: 'Mac', owner: true }]);
  const waiting = present(owner, alone.version);
  await delay(100);
  const together = await present(editor);
  assert.deepEqual(together.members, [...alone.members, { id: editor.memberId, name: 'Phone', owner: false }]);
  assert.deepEqual(await waiting, together);
  const read = () => call(path, { token: editor.token });
  const update = (revision, next, status) => call(path, {
    method: 'PUT', token: owner.token, body: { revision, plan: next }, status,
  });
  const watching = call(path + '?after=1&wait=20', { token: editor.token });
  await delay(200);
  const body = '🌸'.repeat(650000);
  const large = { ...plan, notes: [{ id: 'flowers', title: 'Flowers', body, updated: '2027-07-19' }] };
  const updated = await update(1, large);
  assert.equal(updated.revision, 2);
  assert.ok((await watching).plan.notes[0].body === body);
  assert.equal((await update(1, plan, 409)).revision, 2);
  assert.ok((await read()).plan.notes[0].body === body);
  await update(2, plan);
  assert.deepEqual((await read()).plan, plan);
  const listening = call(path + '?after=3&wait=20', { token: editor.token, status: 403 });
  const revoked = present(editor, together.version, 403);
  const remaining = present(owner, together.version);
  await delay(200);
  await call(path + '/members/' + editor.memberId, { method: 'DELETE', token: owner.token, status: 204 });
  await Promise.all([listening, revoked]);
  assert.deepEqual(await remaining, alone);
  await call(path, { method: 'DELETE', token: owner.token, status: 204 });
  await call(path, { token: owner.token, status: 403 });
});

test('local Worker stays closed when the creation key is invalid', {
  skip: !wrangler && 'Set EVERAFTER_WRANGLER to run in Wrangler.',
}, async t => {
  const call = await localWorker(t, 'unconfigured');
  await call('/events', { method: 'POST', status: 503 });
  await call('/join', { method: 'POST', status: 503 });
});
