// Exercise real HTTPS and SQLite in disposable local directories only.
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { once } from 'node:events';
import { mkdtempSync, readFileSync, rmSync, statSync } from 'node:fs';
import { request } from 'node:https';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import test from 'node:test';
import { startHost } from './server.mjs';

const plan = {
  version: 1, budget: 7500, currencyCode: 'USD', weddingName: 'Reception',
  options: [], events: [], tasks: [], notes: [], guests: [],
};

async function fixture(t, settings = {}) {
  const dir = mkdtempSync(join(tmpdir(), 'everafter-test-'));
  const env = {
    ...settings,
    EVERAFTER_BIND: '127.0.0.1', EVERAFTER_PORT: '0', EVERAFTER_DATA: dir,
  };
  let server, code, ca;
  async function start() {
    server = await startHost(env);
    const file = join(dir, 'host-code.txt');
    const text = readFileSync(file, 'utf8').trim();
    assert.equal(statSync(file).mode & 0o777, 0o600);
    assert.ok(text.startsWith('EA1.'));
    code = JSON.parse(Buffer.from(text.slice(4), 'base64url'));
    ca = readFileSync(join(dir, 'server.crt'));
  }
  async function close() {
    if (!server?.listening) return;
    const done = once(server, 'close');
    server.close();
    server.closeAllConnections();
    await done;
  }
  t.after(async () => {
    await close();
    rmSync(dir, { recursive: true, force: true });
  });
  await start();

  async function call(method, path, { token, body, status = 200, headers = {} } = {}) {
    const req = request(code.url + '/v1' + path, {
      ca, agent: false, method,
      checkServerIdentity: (_, cert) => {
        const pin = createHash('sha256').update(cert.raw).digest('hex');
        if (!code.pin || pin !== code.pin) return new Error('Certificate pin mismatch');
      },
      headers: {
        ...token && { authorization: 'Bearer ' + token },
        ...body && { 'content-type': 'application/json; charset=utf-8' },
        ...headers,
      },
    });
    req.setTimeout(4000, () => req.destroy(new Error('Request timed out')));
    req.end(body === undefined ? undefined : JSON.stringify(body));
    const [res] = await once(req, 'response');
    const raw = [];
    for await (const chunk of res) raw.push(chunk);
    assert.ok([status].flat().includes(res.statusCode), method + ' returned ' + res.statusCode);
    assert.equal(res.headers['cache-control'], 'no-store');
    return { body: raw.length ? JSON.parse(Buffer.concat(raw)) : undefined, headers: res.headers };
  }

  const create = async (data = plan) => {
    const { body } = await call('POST', '/events', {
      token: code.createKey, body: { device: 'Mac', plan: data }, status: 201,
    });
    return { ...body, path: '/events/' + body.eventId };
  };
  const invite = async owner => (await call('POST', owner.path + '/invites', {
    token: owner.token, body: {}, status: 201,
  })).body.invite;
  const redeem = async (invite, status = 201) => (await call('POST', '/join', {
    body: { device: 'Phone', invite }, status,
  })).body;
  return {
    call, create, invite, redeem, dir,
    get code() { return code; },
    waitForRequest: () => once(server, 'request'),
    restart: async () => { await close(); await start(); },
  };
}

test('event data is private to each membership, including across host restarts', async t => {
  const f = await fixture(t);
  const { call, create, invite, redeem } = f;
  const original = f.code;
  const owner = await create();
  const other = await create({ ...plan, weddingName: 'Birthday' });
  const editor = await redeem(await invite(owner));
  assert.equal(owner.role, 'owner');
  assert.equal(editor.role, 'editor');
  assert.equal(editor.eventId, owner.eventId);
  assert.equal(editor.revision, 1);
  assert.ok(owner.token !== editor.token);
  assert.deepEqual(editor.plan, plan);
  await call('GET', '/events', { status: 404 });
  await call('GET', owner.path, { status: 401 });
  await call('GET', owner.path, { token: original.createKey, status: 403 });
  await call('POST', '/events', { token: editor.token, body: { plan }, status: 403 });
  await call('GET', other.path, { token: editor.token, status: 403 });
  await call('PUT', other.path, { token: owner.token, body: { revision: 1, plan }, status: 403 });
  await call('GET', owner.path + '/members', { token: editor.token, status: 403 });
  await call('POST', owner.path + '/invites', { token: editor.token, status: 403 });
  await call('DELETE', owner.path, { token: editor.token, status: 403 });
  const { body: roster } = await call('GET', owner.path + '/members', { token: owner.token });
  assert.deepEqual(roster, { members: [
    { id: owner.memberId, name: 'Mac', owner: true },
    { id: editor.memberId, name: 'Phone', owner: false },
  ], pending: false });
  await f.restart();
  assert.ok(original.pin === f.code.pin && original.createKey === f.code.createKey);
  const { body: restored } = await call('GET', owner.path, { token: editor.token });
  assert.deepEqual(restored, { revision: 1, plan });
});

test('invites expire, can be cancelled, and only one device can redeem each', async t => {
  const { call, create, invite, redeem, dir } = await fixture(t);
  const owner = await create();
  const token = owner.token;
  const obsolete = await invite(owner);
  const cancelled = await invite(owner);
  await redeem(obsolete, 410);
  assert.equal((await call('GET', owner.path + '/members', { token })).body.pending, true);
  await call('DELETE', owner.path + '/invites', { token, status: 204 });
  await redeem(cancelled, 410);
  const expired = await invite(owner);
  const db = new DatabaseSync(join(dir, 'events.sqlite'));
  db.exec('UPDATE events SET expires_at = 0');
  db.close();
  await redeem(expired, 410);
  assert.equal((await call('GET', owner.path + '/members', { token })).body.pending, false);
  const next = await invite(owner);
  const file = readFileSync(join(dir, 'events.sqlite'));
  assert.ok(!file.includes(next) && !file.includes(token));
  // Either claimant can finish first.
  const outcomes = await Promise.all([redeem(next, [201, 410]), redeem(next, [201, 410])]);
  assert.equal(outcomes.filter(data => data.role === 'editor').length, 1);
});

test('live readers wake on changes and stale edits return the latest revision', async t => {
  const { call, create, invite, redeem, waitForRequest } = await fixture(t);
  const owner = await create();
  const { token } = await redeem(await invite(owner));
  await call('GET', owner.path + '?after=1', { token, status: 204 });
  const started = waitForRequest();
  const watching = call('GET', owner.path + '?after=1&wait=20', { token: owner.token });
  await started;
  const updated = { ...plan, weddingName: 'Garden party' };
  const saved = await call('PUT', owner.path, { token, body: { revision: 1, plan: updated } });
  assert.equal(saved.body.revision, 2);
  assert.deepEqual((await watching).body, { revision: 2, plan: updated });
  const stale = await call('PUT', owner.path, {
    token: owner.token, body: { revision: 1, plan }, status: 409,
  });
  assert.deepEqual(stale.body, { revision: 2, plan: updated });
  await call('GET', owner.path + '?after=2&wait=1', { token, status: 204 });
});

test('revoking, leaving and stopping sharing invalidate waiting and new requests', async t => {
  const { call, create, invite, redeem, waitForRequest } = await fixture(t);
  const owner = await create();
  const one = await redeem(await invite(owner));
  const two = await redeem(await invite(owner));
  const target = owner.path + '/members/' + one.memberId;
  await call('DELETE', target, { token: two.token, status: 403 });
  await call('DELETE', owner.path + '/members/' + owner.memberId, { token: owner.token, status: 404 });
  const started = waitForRequest();
  const poll = call('GET', owner.path + '?after=1&wait=20', { token: one.token, status: 403 });
  await started;
  await call('DELETE', target, { token: owner.token, status: 204 });
  await poll;
  await call('PUT', owner.path, { token: one.token, body: { revision: 1, plan }, status: 403 });
  await call('DELETE', owner.path + '/members/' + two.memberId, { token: two.token, status: 204 });
  await call('GET', owner.path, { token: two.token, status: 403 });
  const three = await redeem(await invite(owner));
  const pending = await invite(owner);
  await call('DELETE', owner.path + '?revision=0', { token: owner.token, status: 409 });
  await call('DELETE', owner.path + '?revision=1', { token: owner.token, status: 204 });
  await redeem(pending, 410);
  await call('GET', owner.path, { token: three.token, status: 403 });
  await call('GET', owner.path, { token: owner.token, status: 403 });
});

test('invalid snapshots and unapproved web origins cannot change the plan', async t => {
  const origin = 'https://planner.example.test';
  const { call, create } = await fixture(t, { EVERAFTER_ORIGIN: origin });
  const { token, path } = await create();
  const preflight = await call('OPTIONS', path, { headers: { origin }, status: 204 });
  assert.equal(preflight.headers['access-control-allow-origin'], origin);
  await call('GET', path, { token, headers: { origin: 'https://elsewhere.example.test' }, status: 403 });
  await call('PUT', path, { token, body: { revision: 1, plan: { ...plan, tasks: {} } }, status: 400 });
  await call('PUT', path, {
    token, body: { revision: 1, plan: { ...plan, credentials: {}, privateEvents: [] } }, status: 400,
  });
  await call('PUT', path, { token, headers: { 'content-length': 17 * 1024 * 1024 }, status: 413 });
  await call('GET', path + '?wait=26', { token, status: 400 });
  const { body } = await call('GET', path, { token });
  assert.deepEqual(body, { revision: 1, plan });
});

test('a failed part write rolls back both content and revision', async t => {
  const { call, create, dir } = await fixture(t);
  const { token, path } = await create();
  const db = new DatabaseSync(join(dir, 'events.sqlite'));
  db.exec(`CREATE TRIGGER simulate_full_disk BEFORE INSERT ON snapshots
    WHEN NEW.part = 1 BEGIN SELECT RAISE(ABORT, 'Write failed'); END;`);
  db.close();
  const changed = { ...plan, notes: [{ id: 'large', body: 'x'.repeat(320000) }] };
  await call('PUT', path, { token, body: { revision: 1, plan: changed }, status: 500 });
  assert.deepEqual((await call('GET', path, { token })).body, { revision: 1, plan });
});
