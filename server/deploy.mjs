// Cloud deployment helper. The setup key lives outside the repository and
// goes to the Worker as a secret binding. Never print it or pass it as argv.
import { randomBytes } from 'node:crypto';
import { spawnSync } from 'node:child_process';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { existsSync, lstatSync, mkdirSync, readdirSync, readFileSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

process.umask(0o077);
const dir = join(homedir(), '.everafter-cloud');
mkdirSync(dir, { recursive: true, mode: 0o700 });
const info = lstatSync(dir);
if (!info.isDirectory() || (info.mode & 0o077)) throw new Error('The host folder must be private.');
const nameFile = join(dir, 'worker-name.txt');
const secrets = join(dir, 'secrets.json');
const setup = join(dir, 'host-code.txt');
if (!existsSync(nameFile) && !existsSync(secrets) && !existsSync(setup)) {
  writeFileSync(nameFile, 'everafter-events-' + randomBytes(6).toString('hex'), {flag: 'wx'});
  writeFileSync(secrets, JSON.stringify({ EVERAFTER_CREATE_KEY: randomBytes(32).toString('base64url') }), {flag:'wx'});
}
const name = readFileSync(nameFile, 'utf8').trim();
const createKey = JSON.parse(readFileSync(secrets, 'utf8')).EVERAFTER_CREATE_KEY;
if (!/^everafter-events-[0-9a-f]{12}$/.test(name) || !/^[A-Za-z0-9_-]{43}$/.test(createKey)) {
  throw new Error('Invalid deployment configuration.');
}
const config = fileURLToPath(new URL('./cloud/wrangler.jsonc', import.meta.url));
const web = process.argv.slice(2);
if (web.length && (web.length !== 1 || web[0] !== '--web')) {
  throw new Error('Usage: node server/deploy.mjs [--web]');
}
const webArgs = [];
const published = join(dir, 'web-enabled');
if (web.length) {
  // Derive the exact allowed browser origin from the previous API deployment.
  // Only the compiled Flutter directory may be published. The creation key
  // remains a Worker secret, never a runtime setting in the browser.
  if (!existsSync(setup)) throw new Error('Deploy the event service first.');
  const code = readFileSync(setup, 'utf8').trim();
  const configured = JSON.parse(Buffer.from(code.slice(4), 'base64url'));
  const origin = new URL(configured.url);
  if (configured.createKey !== createKey || origin.origin !== configured.url ||
      origin.protocol !== 'https:' || origin.hostname.split('.')[0] !== name ||
      !/^[a-z0-9-]+\.[a-z0-9-]+\.workers\.dev$/.test(origin.host)) {
    throw new Error('Check the existing host configuration.');
  }
  const assets = fileURLToPath(new URL('../build/web/', import.meta.url));
  for (const file of ['index.html', 'main.dart.js', '_headers', '.assetsignore']) {
    if (!existsSync(join(assets, file))) throw new Error('Rebuild the Flutter web release first.');
  }
  for (const file of readdirSync(assets, { recursive: true, withFileTypes: true })) {
    if (file.isDirectory()) continue;
    if (!file.isFile() || /^(?:host-code\.txt|plan\.json|secrets\.json|\.env.*)$/i.test(file.name)) {
      throw new Error('Unexpected file in the web release.');
    }
    const contents = readFileSync(join(file.parentPath, file.name));
    if (contents.includes(createKey) || contents.includes(code)) {
      throw new Error('Private setup found in the web release.');
    }
  }
  webArgs.push('--assets', assets, '--var', 'EVERAFTER_ORIGIN:' + origin.origin);
} else if (existsSync(published)) {
  throw new Error('Rebuild the web release and deploy with --web to keep the website online.');
}
// Avoid using a personal directory name for first-time workers.dev registration.
const cwd = join(dir, 'plans-' + name.slice(-12));
mkdirSync(cwd, {recursive:true, mode:0o700});
const result = spawnSync(process.env.EVERAFTER_WRANGLER || 'wrangler', [
  'deploy','--config',config,'--name',name,'--secrets-file',secrets,'--keep-vars', ...webArgs,
], { cwd, encoding:'utf8', env:{...process.env, WRANGLER_HIDE_BANNER:'true', WRANGLER_SEND_METRICS:'false',
  CLOUDFLARE_LOAD_DEV_VARS_FROM_DOT_ENV:'false', CI:'true'} });
const output = (result.stdout || '') + (result.stderr || '');
console.log(output.replaceAll(createKey, '[redacted]'));
if (result.status !== 0) process.exit(result.status || 1);
if (web.length) writeFileSync(published, 'enabled\n', {mode:0o600});
const url = output.match(/https:\/\/([a-z0-9-]+)\.[a-z0-9-]+\.workers\.dev\b/g)?.find(v=>new URL(v).hostname.split('.')[0]===name);
if(!url) throw new Error('No Workers URL returned. Configure a workers.dev subdomain and retry.');
writeFileSync(setup,'EA1.' + Buffer.from(JSON.stringify({url,createKey})).toString('base64url')+'\n',{mode:0o600});
console.log('Saved the owner setup code to ~/.everafter-cloud/host-code.txt');
