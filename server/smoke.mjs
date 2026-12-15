// Explicit live-host check with one disposable synthetic event. No user plans.
import assert from 'node:assert/strict';
import { randomBytes } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';
const setup = readFileSync(join(homedir(), '.everafter-cloud/host-code.txt'), 'utf8').trim();
const { url, createKey } = JSON.parse(Buffer.from(setup.slice(4), 'base64url'));
assert.match(url, /^https:\/\/everafter-events-[a-f0-9]{12}\.[a-z0-9-]+\.workers\.dev$/);
async function request(path, method, token, body, expected) {
  const r = await fetch(url + '/v1/' + path, {
    method, redirect:'error', signal:AbortSignal.timeout(20000),
    headers:{'Content-Type':'application/json', ...(token ? {Authorization:'Bearer '+token} : {})},
    body: body===undefined ? undefined : JSON.stringify(body),
  });
  assert.equal(r.status, expected, method + ' expected ' + expected + ', received ' + r.status);
  return r.ok && expected!==204 ? r.json() : null;
}
const plan = {version:1,weddingName:'Temporary sync check',weddingDate:null,budget:12,
  options:[],guests:[],tasks:[],events:[],notes:[],currencyCode:'USD'};
await request('events','POST',null,{device:'Test',plan},401);
const owner = await request('events','POST',createKey,{device:'Test owner',plan},201);
const path = 'events/' + owner.eventId;
try {
  await request(path,'GET',null,undefined,401);
  const {invite} = await request(path+'/invites','POST',owner.token,{},201);
  const editor = await request('join','POST',null,{invite,device:'Test editor'},201);
  await request('join','POST',null,{invite,device:'Third device'},410);
  const pending = request(path+'?after=1&wait=8','GET',owner.token,undefined,200);
  const [received] = await Promise.all([pending,request(path,'PUT',editor.token,{revision:1,plan:{...plan,budget:42}},200)]);
  assert.equal(received.plan.budget,42);
  await request(path,'PUT',owner.token,{revision:2,plan:{...plan,budget:100}},200);
  assert.equal((await request(path,'GET',editor.token,undefined,200)).plan.budget,100);
  await request(path+'/members/'+editor.memberId,'DELETE',owner.token,undefined,204);
  await request(path,'GET',editor.token,undefined,403);
  const presence = path + '/presence';
  const session = randomBytes(16).toString('hex');
  await request(presence,'POST',null,{session},401);
  await request(presence,'POST',editor.token,{session},403);
  console.log('Live event check passed. Both directions, one-use invitation, unauthorized read and editor revocation verified.');
  if (process.argv.includes('--web')) {
    const { checkRelease, until } = await import('../tool/web_release_fixture.mjs');
    // Keep the owner credentials in Node. The isolated browser gets only a
    // single-use invite to the disposable test event.
    const otherSite = await fetch(url + '/v1/join', {
      method: 'OPTIONS', headers: {Origin: 'https://example.org'},
    });
    assert.equal(otherSite.status, 403);
    assert.equal(otherSite.headers.get('Access-Control-Allow-Origin'), null);
    await checkRelease(async ({cmd, evaluate, plan: library, box, clickControl, nodes, nameOf}) => {
      const button = pattern => clickControl('button', pattern);
      const type = async (pattern, text) => {
        await clickControl('textbox', pattern);
        await cmd('Input.insertText', {text});
      };
      await button(/^My events\b/);
      await button(/^Join event$/);
      const {invite} = await request(path+'/invites','POST',owner.token,{},201);
      const code = 'EV1.' + Buffer.from(JSON.stringify({url, invite})).toString('base64url');
      await type(/Invite code/, code);
      await type(/Device name/, 'Browser test');
      await button(/^Join event$/);
      await box('button', /^My events\b.*Temporary sync check$/);
      const saved = await library();
      assert.equal(saved.events.length, 2);
      assert(!saved.host);
      const current = state => state.events.find(e => e.id === state.active);
      assert.equal(current(saved).access.role, 'editor');
      assert.equal(current(saved).plan.budget, 100);
      await button(/^Active now · 1 device/);
      const shown = text => until(text, async () => (await nodes()).some(n => nameOf(n).includes(text)));
      await shown('Just you');
      const active = await request(presence,'POST',owner.token,{session},200);
      assert.deepEqual(active.members.map(m => m.name).sort(), ['Browser test', 'Test owner']);
      await shown('Test owner');
      await request(presence+'/'+session,'DELETE',owner.token,undefined,204);
      await shown('Just you');
      assert(!(await nodes()).some(n => nameOf(n).includes('Test owner')));
      console.log('Browser presence updated while the panel was open. Only active devices appeared.');
      const options = ['Garden', 'Lounge', 'Terrace'].map(name => ({
        id: name.toLowerCase(), name, description: '', guests: 20, items: [],
      }));
      await request(path,'PUT',owner.token,{revision:3,plan:{...plan,budget:350,options}},200);
      await until('a live budget edit in the browser',async () => current(await library()).plan.budget === 350);
      await button(/^Close$/);
      await box('group', /^Selected Garden\b/);
      await clickControl('group', /^Lounge\b/);
      await box('group', /^Selected Lounge\b/);
      await button(/^Currency · USD/);
      await type(/Search currencies|Name or currency code/, 'EUR');
      await button(/^Add EUR to favorites$/);
      await button(/^Edit exchange rate for EUR$/);
      await clickControl('textbox', /EUR per USD/);
      await evaluate('document.querySelector("input:focus, textarea:focus").select()');
      await cmd('Input.insertText', {text:'0.8'});
      await button(/^Use EUR$/);
      await shown('of €280');
      const local = current(await library());
      assert.equal(local.plan.selectedOptionId, 'lounge');
      assert.equal(local.plan.budget, 350);
      assert.equal(local.plan.displayCurrencyCode, 'EUR');
      assert.deepEqual(local.plan.favoriteCurrencies, ['EUR']);
      assert.deepEqual(local.plan.customCurrencyRates, {EUR:0.8});
      assert.equal(local.access.revision, 4);
      assert(!Object.hasOwn(local.access, 'base'), 'Browsing and currency preferences must not queue an edit');
      await request(path+'?after=4&wait=1','GET',owner.token,undefined,204);

      // Move the selected card to a different index without putting it first.
      // A reset to the first card or a selection based on index would both fail.
      const reordered = [options[2], options[0], options[1]];
      await request(path,'PUT',owner.token,{revision:4,plan:{...plan,budget:450,options:reordered}},200);
      await until('a reordered budget in the browser', async () => current(await library()).plan.budget === 450);
      const updated = current(await library());
      assert.equal(updated.access.revision, 5);
      assert.deepEqual(updated.plan.options, reordered);
      assert.equal(updated.plan.selectedOptionId, 'lounge');
      await box('group', /^Selected Lounge\b/);
      await shown('of €360');
      await button(/^Notes$/);
      await button(/^New note$/);
      await type(/^Title\b/, 'Browser note');
      await button(/^Save note$/);
      const latest = await request(path+'?after=5&wait=8','GET',owner.token,undefined,200);
      assert.equal(latest.revision, 6);
      assert.equal(latest.plan.notes[0].title, 'Browser note');
      assert.equal(latest.plan.currencyCode, 'USD');
      assert.equal(latest.plan.budget, 450);
      assert.deepEqual(latest.plan.options, reordered);
      for (const key of ['selectedOptionId', 'displayCurrencyCode', 'favoriteCurrencies', 'customCurrencyRates']) {
        assert(!Object.hasOwn(latest.plan, key), 'Owner received the browser’s ' + key);
      }
      console.log('The browser kept its selected option and vendor rate across a shared reorder and saved a note without sharing its view.');
      const secondSession = randomBytes(16).toString('hex');
      const heartbeat = after => request(presence,'POST',owner.token,
        {session:secondSession, after, wait:8},200);
      const both = await heartbeat();
      assert.equal(both.members.length, 2);
      await button(/^My events\b/);
      await button(/^Our wedding Private$/);
      await box('button', /^My events\b.*Our wedding$/);
      const solo = await heartbeat(both.version);
      assert.deepEqual(solo.members.map(m => m.name), ['Test owner']);
      await button(/^My events\b/);
      await button(/^Temporary sync check Editor/);
      await box('button', /^Active now · 2 devices/);
      assert.equal((await heartbeat(solo.version)).members.length, 2);
      console.log('Switching to a private event removed the browser from the shared event until it returned.');
      await request(path+'/members/'+current(saved).access.memberId,'DELETE',owner.token,undefined,204);
      await until('access ended',async () => (await nodes()).some(n => nameOf(n).includes('Event unavailable')));
      console.log('Published browser joined by invitation, received a budget, sent a note and locked after revocation.');
    }, {site: url + '/'});
  }
} finally {
  await request(path,'DELETE',owner.token,undefined,204);
  console.log('Temporary event removed.');
}
