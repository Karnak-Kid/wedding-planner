// Loopback HTTPS integration fixture. The production entry is cloud/worker.mjs.
import { execFileSync } from 'node:child_process';
import { createHash, randomBytes, randomUUID, X509Certificate } from 'node:crypto';
import { once } from 'node:events';
import {
  existsSync, lstatSync, mkdirSync, mkdtempSync, readFileSync, renameSync, rmSync, writeFileSync,
} from 'node:fs';
import { createServer } from 'node:https';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { Readable } from 'node:stream';
import { pathToFileURL } from 'node:url';
import { isSecret, makeService } from './protocol.mjs';

function localCertificate(dir) {
  const cert = join(dir, 'server.crt');
  const key = join(dir, 'server.key');
  if (!existsSync(cert) && !existsSync(key)) {
    const temp = mkdtempSync(join(dir, 'certificate-'));
    try {
      execFileSync('openssl', [
        'req', '-newkey', 'rsa:2048', '-nodes', '-x509', '-sha256', '-days', '3650',
        '-subj', '/CN=Everafter local test host',
        '-keyout', join(temp, 'server.key'), '-out', join(temp, 'server.crt'),
      ], { stdio: 'ignore' });
      renameSync(join(temp, 'server.key'), key);
      renameSync(join(temp, 'server.crt'), cert);
    } finally {
      rmSync(temp, { recursive: true, force: true });
    }
  }
  // A missing half of the key pair must never silently rotate the pin.
  return { cert: readFileSync(cert), key: readFileSync(key) };
}

function hostCode(dir, url, pin) {
  const path = join(dir, 'host-code.txt');
  let createKey;
  if (existsSync(path)) {
    const code = readFileSync(path, 'utf8').trim();
    if (code.startsWith('EA1.')) {
      createKey = JSON.parse(Buffer.from(code.slice(4), 'base64url').toString()).createKey;
    }
    if (!isSecret(createKey)) throw new Error('Invalid host code');
  } else {
    createKey = randomBytes(32).toString('base64url');
  }
  const encoded = Buffer.from(JSON.stringify({ url, pin, createKey })).toString('base64url');
  const temp = path + '.' + randomUUID();
  writeFileSync(temp, 'EA1.' + encoded + '\n', { flag: 'wx', mode: 0o600 });
  renameSync(temp, path);
  return createKey;
}

function database(db) {
  db.exec('PRAGMA foreign_keys = ON; PRAGMA secure_delete = ON; PRAGMA busy_timeout = 3000');
  return {
    exec(query, ...args) {
      const statement = db.prepare(query);
      if (statement.columns().length) return statement.all(...args);
      statement.run(...args);
      return [];
    },
    transaction(operation) {
      db.exec('BEGIN IMMEDIATE');
      try {
        const result = operation();
        db.exec('COMMIT');
        return result;
      } catch (error) {
        db.exec('ROLLBACK');
        throw error;
      }
    },
  };
}

function bridge(handle) {
  return async (req, res) => {
    try {
      const controller = new AbortController();
      res.once('close', () => controller.abort());
      const request = new Request('https://localhost' + req.url, {
        method: req.method, headers: req.headers, signal: controller.signal,
        ...['POST', 'PUT'].includes(req.method) && { body: Readable.toWeb(req), duplex: 'half' },
      });
      const response = await handle(request);
      if (!req.complete) res.setHeader('Connection', 'close');
      res.writeHead(response.status, Object.fromEntries(response.headers));
      res.end(new Uint8Array(await response.arrayBuffer()));
    } catch {
      if (!res.headersSent) res.writeHead(500);
      res.end();
    }
  };
}

export async function startHost(env) {
  const dir = env.EVERAFTER_DATA || join(homedir(), '.everafter-test');
  mkdirSync(dir, { recursive: true, mode: 0o700 });
  const info = lstatSync(dir);
  if (!info.isDirectory() || (info.mode & 0o077) !== 0) {
    throw new Error('The test directory must be private (mode 0700)');
  }
  const bind = env.EVERAFTER_BIND || '127.0.0.1';
  const port = Number(env.EVERAFTER_PORT ?? 43927);
  const tls = localCertificate(dir);
  const pin = createHash('sha256').update(new X509Certificate(tls.cert).raw).digest('hex');
  const db = new DatabaseSync(join(dir, 'events.sqlite'));
  const server = createServer({ ...tls, minVersion: 'TLSv1.2', requestTimeout: 30_000 });
  server.maxConnections = 256;
  server.once('close', () => db.close());
  try {
    server.listen(port, bind);
    await once(server, 'listening');
    const host = bind.includes(':') ? '[' + bind + ']' : bind;
    const url = env.EVERAFTER_URL || 'https://' + host + ':' + server.address().port;
    server.on('request', bridge(makeService(database(db), hostCode(dir, url, pin), env.EVERAFTER_ORIGIN)));
    return server;
  } catch (error) {
    server.close();
    throw error;
  }
}

if (process.argv[1] && pathToFileURL(process.argv[1]).href === import.meta.url) {
  process.umask(0o077);
  try {
    const server = await startHost(process.env);
    console.log('Everafter test host listening on port ' + server.address().port);
    for (const signal of ['SIGINT', 'SIGTERM']) {
      process.once(signal, () => {
        server.close();
        server.closeAllConnections();
      });
    }
  } catch {
    console.error('Could not start the event test host. Check the private directory and port.');
    process.exitCode = 1;
  }
}
