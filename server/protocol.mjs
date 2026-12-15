// Shared by the production Durable Object and the loopback integration fixture.
import { createHash, randomBytes, randomUUID, timingSafeEqual } from 'node:crypto';
import { createPresence } from './presence.mjs';

const secret = () => randomBytes(32).toString('base64url');
const digest = value => createHash('sha256').update(value).digest();
const tokenHash = token => digest(token).toString('hex');
export const isSecret = value => typeof value === 'string' && /^[a-zA-Z0-9_-]{43}$/.test(value);
const inviteLifetime = 15 * 60 * 1000;
const maxBytes = 16 * 1024 * 1024;
const planKeys = new Set([
  'version', 'selectedOptionId', 'budget', 'currencyCode', 'displayCurrencyCode',
  'favoriteCurrencies', 'customCurrencyRates', 'weddingName', 'weddingDate',
  'options', 'events', 'tasks', 'notes', 'guests', 'manualGuestOrder',
]);

class RequestError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

function check(condition, status = 400, message = 'Invalid request') {
  if (!condition) throw new RequestError(status, message);
}

function authorization(request) {
  const [scheme, token, ...rest] = (request.headers.get('Authorization') ?? '').split(' ');
  check(scheme === 'Bearer' && isSecret(token) && !rest.length, 401, 'Credentials required');
  return token;
}

function record(value) {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

async function readBody(request, limit = maxBytes) {
  check(Number(request.headers.get('Content-Length') ?? 0) <= limit, 413, 'Request too large');
  check(request.headers.get('Content-Type')?.split(';')[0].trim() === 'application/json',
    415, 'JSON required');
  check(request.body);
  let size = 0;
  let text = '';
  const decoder = new TextDecoder('utf-8', { fatal: true });
  const reader = request.body.getReader();
  try {
    for (;;) {
      const { value, done } = await reader.read();
      if (done) break;
      size += value.byteLength;
      check(size <= limit, 413, 'Request too large');
      text += decoder.decode(value, { stream: true });
    }
    const body = JSON.parse(text + decoder.decode());
    check(record(body));
    return body;
  } catch (error) {
    if (error instanceof RequestError) throw error;
    throw new RequestError(400, 'Invalid JSON');
  } finally {
    reader.releaseLock();
  }
}

// Old native builds still send their view with each edit. Keep it private to
// that membership even on conflict responses. Updated clients omit these
// fields entirely. Also filter snapshots saved before the upgrade on read.
function splitPlan(plan) {
  const { selectedOptionId, displayCurrencyCode, favoriteCurrencies, ...content } = plan;
  return { content, view: { selectedOptionId, displayCurrencyCode, favoriteCurrencies } };
}

function preparePlan(plan) {
  // Only a single export can be shared. Reject an accidental upload of an
  // entire event list or its credentials. Clients also check domain details.
  check(record(plan) && plan.version === 1 && Object.keys(plan).every(k => planKeys.has(k)) &&
    typeof plan.weddingName === 'string' && plan.weddingName.trim() &&
    Number.isFinite(plan.budget) && plan.budget >= 0 && plan.budget <= 1e10 &&
    typeof plan.currencyCode === 'string' && /^[A-Z]{3}$/.test(plan.currencyCode));
  for (const key of ['options', 'events', 'tasks', 'notes', 'guests']) {
    const list = plan[key];
    check(Array.isArray(list));
    const seen = new Set();
    for (const item of list) {
      check(record(item) && typeof item.id === 'string' && item.id.trim() && !seen.has(item.id));
      seen.add(item.id);
    }
  }
  const { content, view } = splitPlan(plan);
  return { text: JSON.stringify(content), view };
}

function saveLegacyView(db, memberId, view, plan) {
  if (view.selectedOptionId === undefined && view.displayCurrencyCode === undefined &&
      view.favoriteCurrencies === undefined) {
    db.exec('DELETE FROM legacy_views WHERE member_id = ?', memberId);
    return;
  }
  const json = JSON.stringify({
    view, base: plan.currencyCode, custom: !!plan.customCurrencyRates?.[view.displayCurrencyCode],
  });
  check(json.length <= 16384);
  db.exec('INSERT OR REPLACE INTO legacy_views (member_id, contents) VALUES (?,?)', memberId, json);
}

function deviceName(value) {
  check(typeof value === 'string' && value.trim() && value.length <= 100 &&
    !/[\u0000-\u001f\u007f]/.test(value));
  return value.trim();
}

function setup(db) {
  db.exec(`CREATE TABLE IF NOT EXISTS events (
    id TEXT PRIMARY KEY, revision INTEGER NOT NULL DEFAULT 1,
    invite_hash TEXT UNIQUE, expires_at INTEGER
  ) STRICT`);
  db.exec(`CREATE TABLE IF NOT EXISTS members (
    id TEXT PRIMARY KEY,
    event_id TEXT NOT NULL REFERENCES events(id) ON DELETE CASCADE,
    token_hash TEXT NOT NULL UNIQUE,
    name TEXT NOT NULL, owner INTEGER NOT NULL CHECK (owner IN (0,1))
  ) STRICT`);
  db.exec('CREATE INDEX IF NOT EXISTS members_by_event ON members(event_id)');
  db.exec(`CREATE TABLE IF NOT EXISTS legacy_views (
    member_id TEXT PRIMARY KEY REFERENCES members(id) ON DELETE CASCADE,
    contents TEXT NOT NULL
  ) STRICT`);
  db.exec(`CREATE TABLE IF NOT EXISTS snapshots (
    event_id TEXT NOT NULL REFERENCES events(id) ON DELETE CASCADE,
    part INTEGER NOT NULL, contents TEXT NOT NULL, PRIMARY KEY (event_id,part)
  ) STRICT`);
}

// The caller has already checked the revision and entered a synchronous
// transaction. Never split a surrogate pair. Each row stays under 1 MiB even
// for three-byte characters, leaving room for indexes and SQLite metadata.
function saveParts(db, eventId, text) {
  db.exec('DELETE FROM snapshots WHERE event_id = ?', eventId);
  let part = 0;
  for (let start = 0; start < text.length;) {
    let end = Math.min(text.length, start + 256 * 1024);
    const last = text.charCodeAt(end - 1);
    if (last >= 0xd800 && last <= 0xdbff) --end;
    db.exec('INSERT INTO snapshots (event_id,part,contents) VALUES (?,?,?)',
      eventId, part++, text.slice(start, end));
    start = end;
  }
}

function readPlan(db, eventId, memberId) {
  let text = '';
  for (const row of db.exec('SELECT contents FROM snapshots WHERE event_id = ? ORDER BY part', eventId)) {
    text += row.contents;
  }
  const { content } = splitPlan(JSON.parse(text));
  if (!memberId) return content;
  const saved = first(db, 'SELECT contents FROM legacy_views WHERE member_id = ?', memberId);
  if (!saved) return content;
  const { view, base, custom } = JSON.parse(saved.contents);
  if (view.selectedOptionId !== undefined &&
      !content.options.some(option => option.id === view.selectedOptionId)) {
    view.selectedOptionId = content.options[0]?.id ?? null;
  }
  if (base !== content.currencyCode || (custom && !content.customCurrencyRates?.[view.displayCurrencyCode])) {
    delete view.displayCurrencyCode;
  }
  if (base !== content.currencyCode) delete view.favoriteCurrencies;
  return { ...content, ...view };
}

function first(db, query, ...args) {
  // Consume RETURNING statements fully before committing.
  return [...db.exec(query, ...args)][0];
}

function registerDevice(db, device, { plan, invite }) {
  const memberId = randomUUID();
  const token = secret();
  const owner = plan !== undefined;
  const prepared = owner ? preparePlan(plan) : null;
  return db.transaction(() => {
    let eventId, revision;
    if (owner) {
      eventId = randomUUID();
      revision = 1;
      db.exec('INSERT INTO events (id) VALUES (?)', eventId);
      saveParts(db, eventId, prepared.text);
    } else {
      // A concurrent claim, cancellation or expiration must never produce a
      // second membership. A failed grant rolls back consumption of the code.
      const event = first(db, `
        UPDATE events SET invite_hash = NULL, expires_at = NULL
        WHERE invite_hash = ? AND expires_at > ? RETURNING id,revision
      `, tokenHash(invite), Date.now());
      check(event, 410, 'Invite unavailable');
      eventId = event.id;
      revision = event.revision;
      plan = readPlan(db, eventId);
    }
    db.exec('INSERT INTO members (id,event_id,token_hash,name,owner) VALUES (?,?,?,?,?)',
      memberId, eventId, tokenHash(token), device, owner ? 1 : 0);
    if (owner) saveLegacyView(db, memberId, prepared.view, plan);
    return { eventId, token, memberId, role: owner ? 'owner' : 'editor', revision, plan };
  });
}

function changeListeners() {
  const listeners = new Map();
  let count = 0;
  function notify(eventId) {
    for (const resume of listeners.get(eventId) ?? []) resume();
  }
  function wait(eventId, signal, milliseconds) {
    const readers = listeners.get(eventId) ?? new Set();
    check(readers.size < 128 && count < 1024, 429, 'Too many listeners');
    listeners.set(eventId, readers);
    return new Promise(resolve => {
      const timer = setTimeout(resume, milliseconds);
      function resume() {
        clearTimeout(timer);
        signal.removeEventListener('abort', resume);
        readers.delete(resume);
        count--;
        if (!readers.size) listeners.delete(eventId);
        resolve();
      }
      readers.add(resume);
      count++;
      signal.addEventListener('abort', resume, { once: true });
      if (signal.aborted) resume();
    });
  }
  return { notify, wait };
}

export function makeService(db, createKey, origin) {
  if (!isSecret(createKey)) throw new Error('Host not configured');
  const adminHash = digest(createKey);
  if (origin && (new URL(origin).origin !== origin || !origin.startsWith('https://'))) {
    throw new Error('Invalid web origin');
  }
  setup(db);
  const plans = changeListeners();
  const people = changeListeners();
  const presence = createPresence(people.notify);

  async function dispatch(request, headers) {
    const send = (status, body) => body === undefined
      ? new Response(null, { status, headers })
      : Response.json(body, { status, headers });
    if (request.headers.has('Origin')) {
      check(origin && request.headers.get('Origin') === origin, 403, 'Origin unavailable');
      headers.set('Vary', 'Origin');
      headers.set('Access-Control-Allow-Origin', origin);
      if (request.method === 'OPTIONS') {
        headers.set('Access-Control-Allow-Methods', 'GET,POST,PUT,DELETE');
        headers.set('Access-Control-Allow-Headers', 'Authorization,Content-Type');
        return send(204);
      }
    }
    const { pathname, searchParams } = new URL(request.url);
    const method = request.method;
    if (method === 'POST' && pathname === '/v1/events') {
      check(timingSafeEqual(digest(authorization(request)), adminHash), 403, 'Access denied');
      const { device, plan } = await readBody(request);
      check(record(plan));
      return send(201, registerDevice(db, deviceName(device), { plan }));
    }
    if (method === 'POST' && pathname === '/v1/join') {
      const { device, invite } = await readBody(request, 4096);
      check(isSecret(invite), 410, 'Invite unavailable');
      return send(201, registerDevice(db, deviceName(device), { invite }));
    }

    const route = /^\/v1\/events\/([a-z0-9-]+)(?:\/(invites|members|presence)(?:\/([a-z0-9-]+))?)?$/.exec(pathname);
    check(route, 404, 'Unavailable');
    const [, eventId, action, target] = route;
    const hash = tokenHash(authorization(request));
    const authorize = () => {
      const member = first(db, 'SELECT id,owner FROM members WHERE event_id = ? AND token_hash = ?',
        eventId, hash);
      check(member, 403, 'Access denied');
      return member;
    };
    const member = authorize();
    const current = () => first(db, 'SELECT revision FROM events WHERE id = ?', eventId).revision;

    if (action === 'presence') {
      const validSession = value => typeof value === 'string' && /^[0-9a-f]{32}$/.test(value);
      if (method === 'DELETE' && target) {
        check(validSession(target));
        presence.leave(eventId, member.id, target);
        return send(204);
      }
      check(method === 'POST' && !target, 404, 'Unavailable');
      const { session, after, wait = 0 } = await readBody(request, 4096);
      check(validSession(session) && Number.isInteger(wait) && wait >= 0 && wait <= 20 &&
        (after === undefined || (typeof after === 'string' && after.length <= 128)));
      authorize(); // A slow upload may have outlived its membership.
      const status = presence.refresh(eventId, member.id, session);
      check(status !== 'full', 429, 'Too many active sessions');
      const deadline = Date.now() + wait * 1000;
      let roster = presence.current(eventId);
      while (status === 'active' && after === roster.version && !request.signal.aborted) {
        const remaining = Math.min(deadline, roster.expires) - Date.now();
        if (remaining <= 0) break;
        await people.wait(eventId, request.signal, remaining);
        authorize();
        roster = presence.current(eventId);
      }
      // Bind only active IDs. Never expose inactive members to editors.
      const placeholders = roster.ids.map(() => '?').join(',');
      const rows = !roster.ids.length ? [] : db.exec(
        'SELECT id,name,owner FROM members WHERE event_id = ? AND id IN (' + placeholders + ') ORDER BY rowid',
        eventId, ...roster.ids);
      return send(200, {
        version: roster.version,
        members: [...rows].map(({ id, name, owner }) => ({ id, name, owner: !!owner })),
      });
    }

    if (action === undefined && method === 'GET') {
      const after = Number(searchParams.get('after') ?? 0);
      const wait = Number(searchParams.get('wait') ?? 0);
      check(Number.isSafeInteger(after) && after >= 0 &&
        Number.isInteger(wait) && wait >= 0 && wait <= 25);
      if (wait && current() === after) {
        await plans.wait(eventId, request.signal, wait * 1000);
        if (request.signal.aborted) return send(204);
        authorize(); // The member may have been revoked while listening.
      }
      const revision = current();
      if (revision === after) return send(204);
      return send(200, { revision, plan: readPlan(db, eventId, member.id) });
    }

    if (action === undefined && method === 'PUT') {
      const { revision, plan } = await readBody(request);
      check(Number.isSafeInteger(revision) && revision > 0);
      authorize(); // The member may have been revoked while uploading.
      const { text, view } = preparePlan(plan);
      const updated = db.transaction(() => {
        const next = first(db, `
          UPDATE events SET revision = revision + 1
          WHERE id = ? AND revision = ? RETURNING revision
        `, eventId, revision);
        if (next) {
          saveParts(db, eventId, text);
          saveLegacyView(db, member.id, view, plan);
        }
        return next;
      });
      if (!updated) return send(409, { revision: current(), plan: readPlan(db, eventId, member.id) });
      plans.notify(eventId);
      return send(200, updated);
    }

    if (action === 'members' && target && method === 'DELETE') {
      check(member.owner || member.id === target, 403, 'Access denied');
      const removed = first(db, `
        DELETE FROM members WHERE event_id = ? AND id = ? AND owner = 0 RETURNING id
      `, eventId, target);
      check(removed, 404, 'Unavailable');
      plans.notify(eventId);
      presence.revoke(eventId, target);
      return send(204);
    }

    check(member.owner, 403, 'Owner access required');
    check(!target, 404, 'Unavailable');
    if (action === 'members' && method === 'GET') {
      const rows = db.exec('SELECT id,name,owner FROM members WHERE event_id = ? ORDER BY rowid',
        eventId);
      const { expires_at } = first(db, 'SELECT expires_at FROM events WHERE id = ?', eventId);
      return send(200, {
        members: [...rows].map(({ id, name, owner }) => ({ id, name, owner: !!owner })),
        pending: expires_at > Date.now(),
      });
    }
    if (action === 'invites' && method === 'POST') {
      const invite = secret();
      const expiresAt = Date.now() + inviteLifetime;
      db.exec('UPDATE events SET invite_hash = ?,expires_at = ? WHERE id = ?',
        tokenHash(invite), expiresAt, eventId);
      return send(201, { invite, expiresAt: new Date(expiresAt).toISOString() });
    }
    if (action === 'invites' && method === 'DELETE') {
      db.exec('UPDATE events SET invite_hash = NULL,expires_at = NULL WHERE id = ?', eventId);
      return send(204);
    }
    if (action === undefined && method === 'DELETE') {
      // Stop only the revision the owner has reviewed and saved locally.
      if (searchParams.has('revision')) {
        check(current() === Number(searchParams.get('revision')), 409, 'New changes available');
      }
      db.exec('DELETE FROM events WHERE id = ?', eventId);
      plans.notify(eventId);
      presence.revoke(eventId);
      return send(204);
    }
    throw new RequestError(404, 'Unavailable');
  }

  return async request => {
    const headers = new Headers({ 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff' });
    try {
      return await dispatch(request, headers);
    } catch (error) {
      // Raw JSON and SQLite errors can include private event details.
      const expected = error instanceof RequestError;
      return Response.json({ error: expected ? error.message : 'Host unavailable' }, {
        headers, status: expected ? error.status : 500,
      });
    }
  };
}
