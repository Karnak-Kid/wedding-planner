import { DurableObject } from 'cloudflare:workers';
import { isSecret, makeService } from '../protocol.mjs';

export class EventHost extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    this.handle = makeService({
      exec: (query, ...args) => ctx.storage.sql.exec(query, ...args),
      transaction: callback => ctx.storage.transactionSync(callback),
    }, env.EVERAFTER_CREATE_KEY, env.EVERAFTER_ORIGIN);
  }

  fetch(request) {
    return this.handle(request);
  }
}

function unavailable(status) {
  return Response.json({ error: 'Host unavailable' }, {
    status, headers: { 'Cache-Control': 'no-store' },
  });
}

export default {
  async fetch(request, env) {
    if (!isSecret(env.EVERAFTER_CREATE_KEY)) return unavailable(503);
    const url = new URL(request.url);
    if (url.protocol !== 'https:' && !['127.0.0.1', 'localhost', '[::1]'].includes(url.hostname)) {
      return unavailable(400);
    }
    if (!url.pathname.startsWith('/v1/')) return new Response(null, { status: 404 });
    try {
      // Use one database per deployment. Opaque invitations are redeemed
      // without exposing an event ID or a public directory of events.
      return await env.EVENTS.getByName('private-events-v1').fetch(request);
    } catch {
      return unavailable(503);
    }
  },
};
