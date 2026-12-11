// Run against the compiled Flutter web release with node tool/check_web_guest_reorder.mjs
import assert from 'node:assert/strict';
import { mkdir, readFile, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { setTimeout as sleep } from 'node:timers/promises';
import { checkRelease, until } from './web_release_fixture.mjs';

async function checkReorder({ chrome, profile, cmd, evaluate, plan, nodes, nameOf,
  box, click, clickControl, enableSemantics, before }) {
  assert.deepEqual(before.guests, []);
  const brides = ['Ada Pine', 'Bee Birch', 'Cora Pine'];
  const grooms = ['Dan Sample', 'Eli Sample', 'Finn Sample'];
  const button = label => clickControl('button', label);
  const card = name => box('button', new RegExp('^Edit ' + name + '\\b'));
  async function grip(name) {
    return until('left drag grip for ' + name, async () => {
      const node = (await nodes()).find(n => n.name?.value?.startsWith('Reorder ' + name) && n.backendDOMNodeId);
      if (!node) return false;
      const {object} = await cmd('DOM.resolveNode', {backendNodeId: node.backendDOMNodeId});
      try {
        const {result} = await cmd('Runtime.callFunctionOn', {objectId: object.objectId, returnByValue: true,
          functionDeclaration: `function() {
            const el = this.nodeType === 1 ? this : this.parentElement;
            const r = el?.closest('flt-semantics')?.getBoundingClientRect();
            return r && [r.x, r.y, r.width, r.height];
          }`});
        if (result.value?.[2] > 1 && result.value[3] > 1) return result.value;
      } finally { await cmd('Runtime.releaseObject', {objectId: object.objectId}); }
    });
  }
  const nav = await box('button', /^Guests$/);
  await button(/^Guests$/);
  const csv = path.join(profile, 'reorder-guests.csv');
  await writeFile(csv, ['name,side,additional_guests', ...brides.map((n, i) => n + ',bride,' + i),
    ...grooms.map(n => n + ',groom,0')].join('\r\n'), 'utf8');
  const chooser = 'Page.fileChooserOpened';
  chrome.events.set(chooser, null);
  await cmd('Page.setInterceptFileChooserDialog', { enabled: true });
  await button(/^Import CSV$/);
  const event = await until('sample CSV file chooser', () => chrome.events.get(chooser));
  await cmd('DOM.setFileInputFiles', { backendNodeId: event.backendNodeId, files: [csv] });
  await button(/^Import guests$/);
  await until('six guests in the sample save', async () => (await plan())?.guests?.length === 6);
  const star = await until('star beside the guest name', async () => (await nodes()).find(n =>
    ['button','checkbox','switch','toggle button'].includes(n.role?.value) && n.name?.value?.split('\n')[0] === 'Star Cora Pine'));
  await clickControl(star.role.value, /^Star Cora Pine\b/);
  const initial = await until('star saved before reordering', async () => {
    const p = await plan(); return p?.guests?.some(g => g.name === 'Cora Pine' && g.starred) && p;
  });

  async function assertOrder(expected, label) {
    await until(label, async () => {
      const cards = await Promise.all(expected.map(card));
      return cards.every((r, i) => !i || r[1] >= cards[i - 1][1] + cards[i - 1][3] - 1);
    });
  }
  async function checkCounts() {
    const tree = await nodes();
    const buttons = tree.filter(n => n.role?.value === 'button').map(n => n.name?.value?.split('\n')[0]);
    for (const heading of ['Bride’s list, 6 guests', 'Groom’s list, 3 guests']) {
      assert(tree.some(n => n.role?.value === 'heading' && nameOf(n) === heading), 'Missing side count: ' + heading);
    }
    assert(buttons.includes('Full total, 9 guests'));
    assert(buttons.includes('Likely to come, 3 guests'), 'Reordering should keep the starred guest and both companions');
  }
  const clickCenter = r => click(r[0] + r[2] / 2, r[1] + r[3] / 2);
  async function drag(from, to, touch = false, fromName = false) {
    // The negative check uses the name area within the edit control. For a
    // reorder, press the center of the distinct left grip and immediately move.
    const x = from[0] + (fromName ? Math.min(36, from[2] / 3) : from[2] / 2);
    const start = from[1] + (fromName ? Math.min(21, from[3] / 3) : from[3] / 2);
    const end = to[1] + (to[1] < from[1] ? 7 : to[3] - 7);
    const send = (action, y) => touch
      ? cmd('Input.dispatchTouchEvent', {type: action, touchPoints:
          action === 'touchEnd' ? [] : [{x, y, radiusX: 3, radiusY: 3, id: 1}]})
      : cmd('Input.dispatchMouseEvent', {type: action, x, y, button: 'left',
          buttons: action === 'mouseReleased' ? 0 : 1, clickCount: action === 'mouseMoved' ? 0 : 1});
    if (!touch) await cmd('Input.dispatchMouseEvent', {type: 'mouseMoved', x, y: start});
    await sleep(400); // Let the previous dialog and list layout settle before pressing.
    await send(touch ? 'touchStart' : 'mousePressed', start);
    if (fromName) await sleep(550);
    // The first move is large enough to cross standard touch slop. There is
    // no intentional waiting between pressing the grip and this movement.
    const firstMove = start + Math.sign(end - start) * 26;
    await send(touch ? 'touchMove' : 'mouseMoved', firstMove);
    for (let step = 1; step <= 14; step++) {
      await send(touch ? 'touchMove' : 'mouseMoved', firstMove + (end - firstMove) * step / 14);
      await sleep(28);
    }
    await sleep(240); // Let the neighboring rows finish animating into the gap.
    await send(touch ? 'touchEnd' : 'mouseReleased', end);
    await sleep(450); // The drop animation settles before Flutter commits the order.
  }
  await assertOrder(brides, 'initial bride order');
  const firstGrip = await grip(brides[0]), firstEdit = await card(brides[0]);
  assert(firstGrip[2] >= 44 && firstGrip[0] + firstGrip[2] <= firstEdit[0] + 1,
    'Expected a separate grip to the left of the edit area');
  await clickCenter(firstGrip);
  await sleep(350);
  assert(!(await nodes()).some(n => nameOf(n) === 'Save guest'), 'A stationary grip click opened the editor');
  await drag(firstEdit, await card(brides[2]), false, true);
  await assertOrder(brides, 'holding and dragging a guest name must leave the order alone');
  await drag(await grip(brides[0]), await grip(brides[2]));
  const moved = [brides[1], brides[2], brides[0]];
  await assertOrder(moved, 'immediate mouse drag on a grip with accessibility enabled');
  await assertOrder(grooms, 'unchanged groom order');
  await checkCounts();
  // Normal click must still open the guest editor and preserve the new order.
  await button(/^Edit Ada Pine\b/);
  await box('button', /^Save guest$/);
  await button(/^Cancel$/);
  const downloads = path.join(profile, 'downloads');
  await mkdir(downloads);
  await chrome.send('Browser.setDownloadBehavior', {behavior: 'allow', downloadPath: downloads});
  await button(/^Export CSV$/);
  const csvText = await until('export in custom order', async () => {
    try { return await readFile(path.join(downloads, 'everafter-guests.csv'), 'utf8'); }
    catch (error) { if (error.code !== 'ENOENT') throw error; return false; }
  });
  assert.deepEqual(csvText.replace(/^\uFEFF/, '').trimEnd().split(/\r?\n/), [
    'name,side,additional_guests,likely_to_come',
    ...moved.map(name => '"' + name + '",bride,' + brides.indexOf(name) + ',' + (name === 'Cora Pine' ? 'yes' : 'no')),
    ...grooms.map(name => '"' + name + '",groom,0,no'),
  ], 'The CSV should preserve the stars and the order of both lists after a drag');
  await clickControl('textbox', /Search guest names/);
  await cmd('Input.insertText', {text: 'Pine'});
  await until('only Pine families on screen', async () => {
    const rows = (await nodes()).filter(n => n.role?.value === 'button').map(nameOf).filter(s => s.startsWith('Edit '));
    return rows.length === 2 && rows.every(s => s.includes('Pine'));
  });
  await assertOrder([brides[2], brides[0]], 'filtered custom order before pickup');
  await checkCounts();
  await drag(await grip(brides[0]), await grip(brides[2]));
  await assertOrder([brides[0], brides[2]], 'relative order of matching names');
  await button(/^Clear search$/);
  await assertOrder([brides[1], brides[0], brides[2]], 'hidden guest kept when reordering search results');

  await cmd('Page.addScriptToEvaluateOnNewDocument', { source:
    "window.addEventListener('flutter-first-frame', () => { window.__firstFrame = true; }, { once: true });" });
  async function reload() {
    const start = await evaluate('performance.timeOrigin');
    await cmd('Page.reload', { ignoreCache: true });
    await until('new Flutter document', async () => {
      try { return await evaluate('performance.timeOrigin !== ' + start + ' && window.__firstFrame === true'); }
      catch { return false; }
    });
  }
  const canvasFrom = await grip(brides[0]), canvasTo = await grip(brides[1]);
  const canvasName = await card(brides[0]);
  await reload();
  // The same Flutter controls remain in the same positions. Use their
  // captured coordinates to exercise the normal canvas, before enabling AX.
  await until('screen reader opt-in available', () => evaluate('!!document.querySelector("flt-semantics-placeholder")'));
  await click(nav[0] + nav[2] / 2, nav[1] + nav[3] / 2);
  await sleep(350);
  await drag(canvasName, canvasTo, false, true);
  assert.deepEqual((await plan()).guests.filter(g => g.side === 'bride').map(g => g.name),
    [brides[1], brides[0], brides[2]], 'A name drag reordered the normal desktop canvas');
  await drag(canvasFrom, canvasTo);
  await enableSemantics();
  await assertOrder(brides, 'mouse drag on the canvas after reloading the saved order');
  await checkCounts();
  const desktopUA = await evaluate('navigator.userAgent');
  await cmd('Emulation.setUserAgentOverride', {userAgent:
    'Mozilla/5.0 (Linux; Android 14; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/132.0.0.0 Mobile Safari/537.36',
    platform: 'Linux armv8l'});
  await cmd('Emulation.setTouchEmulationEnabled', {enabled: true, maxTouchPoints: 5});
  await cmd('Emulation.setDeviceMetricsOverride', {width: 390, height: 844, deviceScaleFactor: 1, mobile: true});
  await reload();
  // On Android the opt-in is a tap at the center of Flutter's view.
  async function enablePhoneSemantics() {
    const [x, y] = await until('phone accessibility opt-in', () => evaluate(`(() => {
      const rect = document.querySelector('flt-semantics-placeholder')?.getBoundingClientRect();
      return rect && [rect.x + rect.width / 2, rect.y + rect.height / 2];
    })()`));
    await cmd('Input.dispatchTouchEvent', {type: 'touchStart', touchPoints: [{x, y, id: 1}]});
    await cmd('Input.dispatchTouchEvent', {type: 'touchEnd', touchPoints: []});
  }
  await enablePhoneSemantics();
  const phoneNav = await box('tab', /^Guests$/);
  await clickCenter(phoneNav);
  const filter = await until('compact Groom filter', async () => (await nodes()).find(
    n => ['button','checkbox','radio','switch'].includes(n.role?.value) && nameOf(n) === 'Groom'));
  const groomFilter = await box(filter.role.value, /^Groom$/);
  await clickCenter(groomFilter);
  const scrollToGuests = () => cmd('Input.dispatchMouseEvent', {type: 'mouseWheel', x: 180, y: 650, deltaX: 0, deltaY: 450});
  await scrollToGuests();
  await sleep(300);
  await drag(await card(grooms[2]), await card(grooms[0]), true, true);
  await assertOrder(grooms, 'touch dragging from the name must not reorder the list');
  const mobileFrom = await grip(grooms[2]), mobileTo = await grip(grooms[0]);
  assert(mobileTo[1] >= 58 && mobileFrom[1] + mobileFrom[3] <= 780, 'Expected visible phone drag targets');
  await drag(mobileFrom, mobileTo, true);
  const touchOrder = [grooms[2], grooms[0], grooms[1]];
  await assertOrder(touchOrder, 'immediate phone drag from the grip');
  // Use the geometry from the live mobile accessibility tree to repeat the
  // gesture on a fresh normal canvas without enabling the screen reader.
  const phoneFrom = await grip(grooms[1]), phoneTo = await grip(grooms[0]);
  const phoneFromName = await card(grooms[1]);
  await reload();
  await until('fresh mobile canvas', () => evaluate('!!document.querySelector("flt-semantics-placeholder")'));
  await sleep(300);
  await clickCenter(phoneNav);
  await sleep(350);
  await clickCenter(groomFilter);
  await sleep(350);
  await scrollToGuests();
  await sleep(400);
  await drag(phoneFromName, phoneTo, true, true);
  assert.deepEqual((await plan()).guests.filter(g => g.side === 'groom').map(g => g.name),
    touchOrder, 'A name drag reordered the normal mobile canvas');
  await drag(phoneFrom, phoneTo, true);
  await cmd('Emulation.setTouchEmulationEnabled', {enabled: false});
  await cmd('Emulation.setUserAgentOverride', {userAgent: desktopUA});
  await cmd('Emulation.setDeviceMetricsOverride', {width: 1440, height: 950, deviceScaleFactor: 1, mobile: false});
  await reload();
  await enableSemantics();
  await button(/^Guests$/);
  await assertOrder([grooms[2], grooms[1], grooms[0]], 'normal phone canvas drag persisted after reopening');
  await assertOrder(brides, 'other guest list still intact');
  await checkCounts();
  const byId = guests => Object.fromEntries(guests.map(g => [g.id, g]));
  const saved = await plan();
  assert.deepEqual(byId(saved.guests), byId(initial.guests));
  assert.deepEqual(saved.options, before.options);
}

checkRelease(checkReorder)
  .then(() => console.log('PASS: immediate grip-only dragging by mouse and touch, row editing, filtered lists, CSV order, headcounts and persistence.'))
  .catch(e => { console.error(e.message); process.exitCode = 1; });
