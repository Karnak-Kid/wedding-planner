import { createHash } from 'node:crypto';

const lifetime = 45_000;
const maxSessions = 1024;
const maxSessionsPerMember = 32;
const maxMembersPerEvent = 64;

// Only IDs and deadlines live here. The service looks up display names and
// roles in SQLite after checking the requester's membership on every reply.
export function createPresence(notify) {
  const sessions = new Map();
  const closed = new Map();

  // Expire idle leases on access. Each waiting request also sets its own
  // deadline for the first member due to disappear, so idle events need no
  // background timers or storage writes.
  function current(eventId) {
    const now = Date.now();
    for (const [key, until] of closed) {
      if (until > now) break;
      closed.delete(key);
    }
    const members = new Map();
    for (const [key, lease] of sessions) {
      if (lease.until <= now) {
        sessions.delete(key);
      } else if (lease.eventId === eventId) {
        const last = members.get(lease.memberId) ?? 0;
        members.set(lease.memberId, Math.max(last, lease.until));
      }
    }
    const ids = [...members.keys()].sort();
    const version = createHash('sha256').update(eventId + '/' + ids.join('/')).digest('hex');
    return { ids, version, expires: Math.min(...members.values()) };
  }

  function refresh(eventId, memberId, session) {
    const key = eventId + '/' + memberId + '/' + session;
    const now = Date.now();
    if (closed.get(key) > now) return 'closed';
    const lease = sessions.get(key);
    if (lease && lease.until > now) {
      lease.until = now + lifetime;
      return 'active';
    }
    const { ids } = current(eventId);
    const present = ids.includes(memberId);
    if (sessions.size >= maxSessions || (!present && ids.length >= maxMembersPerEvent)) {
      return 'full';
    }
    if (present) {
      let count = 0;
      for (const other of sessions.values()) {
        if (other.eventId === eventId && other.memberId === memberId) count++;
      }
      if (count >= maxSessionsPerMember) return 'full';
    }
    sessions.set(key, { eventId, memberId, until: now + lifetime });
    if (!present) notify(eventId);
    return 'active';
  }

  function leave(eventId, memberId, session) {
    const key = eventId + '/' + memberId + '/' + session;
    // A DELETE can arrive before an earlier heartbeat completes. Ignore
    // that session for one lease period, even if it hasn't arrived yet.
    closed.delete(key);
    closed.set(key, Date.now() + lifetime);
    if (closed.size > maxSessions) closed.delete(closed.keys().next().value);
    if (sessions.delete(key) && !current(eventId).ids.includes(memberId)) notify(eventId);
  }

  function revoke(eventId, memberId) {
    for (const [key, lease] of sessions) {
      if (lease.eventId === eventId && (!memberId || lease.memberId === memberId)) {
        sessions.delete(key);
      }
    }
    notify(eventId);
  }

  return { current, refresh, leave, revoke };
}
