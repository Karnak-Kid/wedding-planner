// With a locally built web release, run node tool/check_web_venue_cards.mjs [--capture].
import assert from 'node:assert/strict';
import { writeFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { checkRelease, until } from './web_release_fixture.mjs';

async function checkVenues({before, chrome, profile, cmd, plan, nodes, nameOf, box,
  evaluate, click, clickControl, enableSemantics}) {
  const venues = before.options.map(({name}) => name);
  const [glass, willow] = venues;
  const id = name => before.options.find(o => o.name === name).id;
  const photo = (state, name) => state?.options.find(o => o.name === name)?.photoBase64;
  const label = (name, hasPhoto) => hasPhoto ? 'Change photo for ' + name : 'Add photo to ' + name;
  const button = re => clickControl('button', re);
  const tag = 'Page.fileChooserOpened';
  await cmd('Page.setInterceptFileChooserDialog', {enabled: true});

  // Prepare distinct local fixtures through the browser's own PNG/JPEG encoder.
  async function fixture(filename, mime, color) {
    const data = await evaluate(`(() => {
      const canvas = document.createElement('canvas');
      canvas.width = 95; canvas.height = 61;
      const g = canvas.getContext('2d');
      g.fillStyle = ${JSON.stringify(color)}; g.fillRect(0, 0, 95, 61);
      return canvas.toDataURL(${JSON.stringify(mime)}).split(',')[1];
    })()`);
    const file = path.join(profile, filename);
    await writeFile(file, Buffer.from(data, 'base64'));
    return file;
  }
  const peach = await fixture('peach.png', 'image/png', '#f8a172');
  const teal = await fixture('teal.jpg', 'image/jpeg', '#12acaa');

  async function controls(name, hasPhoto) {
    return until('card and photo control for ' + name, async () => {
      const tree = await nodes();
      const action = tree.find(n => n.role?.value === 'button' && nameOf(n) === label(name, hasPhoto));
      if (!action) return false;
      const card = tree.find(n => n.nodeId === action.parentId);
      if (!card || !nameOf(card).includes(name)) return false;
      return {action, card};
    });
  }
  async function rect(node) {
    const {object} = await cmd('DOM.resolveNode', {backendNodeId: node.backendDOMNodeId});
    try {
      return (await cmd('Runtime.callFunctionOn', {objectId: object.objectId, returnByValue: true,
        functionDeclaration: 'function(){const r=this.getBoundingClientRect();return [r.x,r.y,r.width,r.height]}' })).result.value;
    } finally { await cmd('Runtime.releaseObject', {objectId: object.objectId}); }
  }
  async function layout(active, {width = 1440, withPhoto} = {}) {
    const cards = new Map();
    for (const venue of venues) {
      const {card, action} = await controls(venue, venue === withPhoto);
      const name = nameOf(card);
      assert(!/\boption\s*\d+\b|\bunselected\b/i.test(name), 'Unexpected venue label: ' + name);
      assert.equal(/\bSelected\b/.test(name), venue === active,
        'Only ' + active + ' should have a Selected badge. Found: ' + name);
      assert(/Sample prices/i.test(name), 'The example price disclosure should remain on the card');
      const {node: {attributes}} = await cmd('DOM.describeNode', {backendNodeId: card.backendDOMNodeId});
      assert.equal(attributes[attributes.indexOf('aria-current') + 1], String(venue === active),
        'Wrong currently selected venue: ' + name);
      const [x, y, w, h] = await rect(card), [px, py, pw, ph] = await rect(action);
      assert(x >= 0 && x + w <= width + 1, 'Card exceeds viewport: ' + venue);
      assert(pw >= 44 && ph >= 44 && Math.abs(pw - ph) < 1,
        `Expected a square photo hit area for ${venue} at ${width} px. Got ${[px, py, pw, ph]}; card ${[x, y, w, h]}`);
      assert(py >= y - 1 && py - y <= 14, 'Photo control should be at the top of ' + venue);
      assert(px >= x && px + pw <= x + w + 1, 'Photo control should stay inside its venue card');
      assert(x + w - px - pw <= 14, 'Photo control should be on the right');
      cards.set(venue, [x, y, w, h]);
    }
    return cards;
  }
  async function select(name, hasPhoto = false) {
    const [x, y, w, h] = await rect((await controls(name, hasPhoto)).card);
    await click(x + w * 0.47, y + h * 0.74);
    await until('selected venue saved: ' + name, async () => (await plan()).selectedOptionId === id(name));
    // Saving to localStorage can precede the frame updating the card labels.
    await until('selected badge for ' + name, async () =>
      /\bSelected\b/.test(nameOf((await controls(name, hasPhoto)).card)));
  }
  async function pick(name, file, oldPhoto) {
    chrome.events.set(tag, null);
    await button(new RegExp('^' + label(name, !!oldPhoto) + '$'));
    const chooser = await until('system file picker', () => chrome.events.get(tag));
    assert.equal(chooser.mode, 'selectSingle');
    await cmd('DOM.setFileInputFiles', {backendNodeId: chooser.backendNodeId, files: [file]});
    const stored = await until('new thumbnail saved to ' + name, async () => {
      const value = photo(await plan(), name);
      return value && value !== oldPhoto && value;
    });
    assert(stored.startsWith('/9j/') && Buffer.from(stored, 'base64').length <= 96 * 1024,
      'The persisted photo should be a compact JPEG');
    await controls(name, true);
    return stored;
  }
  async function checkRenderedPhoto(name, expected) {
    const {action} = await controls(name, true);
    const [x, y, w, h] = await rect(action);
    const {data} = await cmd('Page.captureScreenshot', {format: 'png', clip: {
      x: Math.round(x), y: Math.round(y), width: Math.round(w), height: Math.round(h), scale: 1,
    }});
    const {result, exceptionDetails} = await cmd('Runtime.evaluate', {awaitPromise: true, returnByValue: true,
      expression: `(async () => {
        const img = new Image(); img.src = 'data:image/png;base64,' + ${JSON.stringify(data)}; await img.decode();
        const c = document.createElement('canvas'); c.width = img.width; c.height = img.height;
        const g = c.getContext('2d'); g.drawImage(img, 0, 0);
        const rgb = (dx, dy) => Array.from(g.getImageData(c.width/2 + dx, c.height/2 + dy, 1, 1).data).slice(0, 3);
        return [[-12,0],[12,0],[0,12],[0,-12],[14,14],[-14,14],[-14,-14],[14,-14]].map(d => rgb(...d));
      })()`});
    assert(!exceptionDetails, 'Unable to inspect screenshot pixels');
    const close = (rgb, color) => rgb.every((v, i) => Math.abs(v - color[i]) <= 10);
    const pixels = result.value;
    assert(pixels.slice(0, 4).every(rgb => close(rgb, [255,253,251])),
      'The photo icon should have a light circular background');
    assert(pixels.slice(4).every(rgb => close(rgb, expected)),
      'Expected the uploaded image to appear through all four corners around the circle');
  }
  async function capture(file) {
    if (!process.argv.includes('--capture')) return;
    const {data} = await cmd('Page.captureScreenshot', {format: 'png'});
    const target = fileURLToPath(new URL('../docs/images/' + file, import.meta.url));
    await writeFile(target, Buffer.from(data, 'base64'));
    console.log('Updated docs/images/' + file);
  }
  async function scrollToComparison(hasPhoto) {
    const top = (await rect((await controls(glass, hasPhoto)).card))[1];
    if (top < 170) return;
    await cmd('Input.dispatchMouseEvent', {type: 'mouseWheel', x: 180, y: 648,
      deltaX: 0, deltaY: top - 148});
    await until('comparison cards visible above the phone navigation bar', async () =>
      (await rect((await controls(glass, hasPhoto)).card))[1] < 170);
  }

  await layout(glass);
  await capture('budget-desktop.png');
  await button(/^Edit Willow Estate$/);
  await box('button', /^Save changes$/);
  await button(/^Cancel$/);
  await box('button', /^Manage Willow Estate$/);
  assert.deepEqual(await plan(), before, 'Opening and cancelling Edit should keep the current selection');
  await select(willow);
  await layout(willow);
  const original = await pick(glass, peach);
  await cmd('Input.dispatchMouseEvent', {type: 'mouseMoved', x: 7, y: 22});
  assert.equal((await plan()).selectedOptionId, id(willow), 'Adding a photo must keep the active venue');
  await layout(willow, {withPhoto: glass});
  await checkRenderedPhoto(glass, [248,161,114]);
  const changed = await pick(glass, teal, original);
  assert.equal((await plan()).selectedOptionId, id(willow), 'Replacing a photo must keep the active venue');
  const documentStart = await evaluate('performance.timeOrigin');
  await cmd('Page.reload', {ignoreCache: true});
  await until('new document', async () => {
    try { return (await evaluate('performance.timeOrigin')) !== documentStart; } catch { return false; }
  });
  await enableSemantics();
  await layout(willow, {withPhoto: glass});
  assert.equal(photo(await plan(), glass), changed);
  await checkRenderedPhoto(glass, [18,172,170]);

  // At compact widths the photo action and the active badge share the image.
  for (const width of [320, 390]) {
    await cmd('Emulation.setDeviceMetricsOverride', {width, height: 844, deviceScaleFactor: 1, mobile: false});
    await until('compact cards at ' + width, async () => {
      const [x,,w] = await rect((await controls(glass, true)).card);
      return x >= 0 && x + w <= width && w > width * 0.8;
    });
    await scrollToComparison(true);
    await layout(willow, {width, withPhoto: glass});
    await checkRenderedPhoto(glass, [18,172,170]);
  }
  await select(glass, true);
  await layout(glass, {width: 390, withPhoto: glass});
  await button(/^Manage The Glasshouse$/);
  const menu = await until('photo removal menu option', async () =>
    (await nodes()).find(n => /^(button|menuitem)$/.test(n.role?.value) && nameOf(n) === 'Remove photo'));
  await clickControl(menu.role.value, /^Remove photo$/);
  await until('confirm removal of venue photo', async () => (await nodes()).some(n => nameOf(n).includes('Remove venue photo?')));
  await button(/^Remove photo$/);
  await until('illustration restored', async () => !photo(await plan(), glass));
  await layout(glass, {width: 390});
  assert.deepEqual((await plan()).options, before.options, 'Photo and selection actions should preserve all other venue data');
  // Frame the comparison heading and all three sample venues for the phone image.
  const firstY = (await rect((await controls(glass, false)).card))[1];
  await cmd('Input.dispatchMouseEvent', {type: 'mouseWheel', x: 180, y: 648,
    deltaX: 0, deltaY: firstY - 180});
  await until('phone comparison screenshot aligned', async () => {
    const y = (await rect((await controls(glass, false)).card))[1];
    return y >= 155 && y <= 210;
  });
  await cmd('Input.dispatchMouseEvent', {type: 'mouseMoved', x: 8, y: 15});
  await capture('budget-venues-phone.png');
}

checkRelease(checkVenues)
  .then(() => console.log('PASS: venue cards, selection, desktop and phone controls, photo import, replacement, reload and removal.'))
  .catch(error => { console.error(error.message); process.exitCode = 1; });
