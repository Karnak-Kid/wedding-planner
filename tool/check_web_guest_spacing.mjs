// Run after building the web release with: node tool/check_web_guest_spacing.mjs
import assert from 'node:assert/strict';
import { writeFile } from 'node:fs/promises';
import path from 'node:path';
import { checkRelease, until } from './web_release_fixture.mjs';

await checkRelease(async ({ chrome, profile, cmd, box, clickControl, before, plan }) => {
  assert.deepEqual(before.guests, []);
  const button = label => clickControl('button', label);
  await button(/^Guests$/);
  await cmd('Page.setInterceptFileChooserDialog', { enabled: true });
  const names = ['Ada Sample', 'Ben Sample', 'Cam Sample'];
  async function addRows(rows) {
    const file = path.join(profile, 'guest-spacing.csv');
    await writeFile(file, 'name,side\n' + rows.join('\n'));
    chrome.events.set('Page.fileChooserOpened', null);
    await button(/^Import CSV$/);
    const chooser = await until('file chooser', () => chrome.events.get('Page.fileChooserOpened'));
    await cmd('DOM.setFileInputFiles', { backendNodeId: chooser.backendNodeId, files: [file] });
    await button(/^Import guests$/);
  }
  async function rowSpacing(description) {
    const cards = [];
    for (const name of names) cards.push(await box('button', new RegExp('^Edit ' + name)));
    // Measure top to top for equally sized names. A Flutter accessibility
    // touch target can cover the empty remainder of its paired row.
    const spaces = cards.slice(1).map((r, i) => r[1] - cards[i][1]);
    console.log(description, spaces.map(s => s.toFixed(1) + ' px').join(', '));
    return spaces;
  }
  await addRows(names.map(name => name + ',bride'));
  await until('three guests', async () => (await plan()).guests.length === 3);
  const empty = await rowSpacing('Opposite list empty');
  const longName = 'A guest with a long name '.repeat(7).trim();
  await addRows([longName + ',groom']);
  await until('wrapped opposite card', async () => (await box('button', /^Edit A guest with a long name/))[3] > 80);
  const wrapped = await rowSpacing('Opposite name wraps');
  for (const [first, second] of [empty, wrapped]) {
    assert(Math.abs(first - second) <= 1, 'Guest card spacing changes with the other list');
    assert(first > 0 && second > 0, 'Guest cards overlap');
  }
});
