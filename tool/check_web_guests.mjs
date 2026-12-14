// After building the web release: node tool/check_web_guests.mjs [--capture]
import assert from 'node:assert/strict';
import { mkdir, readFile, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { checkRelease, until } from './web_release_fixture.mjs';

const csvHeader = 'name,side,additional_guests,likely_to_come';
const initialCsv = [
  'name,side,additional_guests',
  'Nora Hassan,bride,1',
  '"Salma, Noor",bride,2',
  'مريم علي,bride,0',
  'Omar Ahmed,groom,3',
  'Jules Martin,groom,0',
  'Emil Chen,groom,1',
].join('\r\n') + '\r\n';

async function checkGuests({ chrome, profile, cmd, evaluate, plan, nodes, nameOf,
  clickControl, enableSemantics, before }) {
  assert.deepEqual(before.guests, []);
  const downloads = path.join(profile, 'csv-downloads');
  await mkdir(downloads);
  await chrome.send('Browser.setDownloadBehavior', { behavior: 'allow', downloadPath: downloads });
  await cmd('Page.setInterceptFileChooserDialog', { enabled: true });
  const chooser = 'Page.fileChooserOpened', button = re => clickControl('button', re);
  async function importFile(file) {
    chrome.events.set(chooser, null);
    await button(/^Import CSV$/);
    const event = await until('CSV file chooser for ' + path.basename(file), () => chrome.events.get(chooser));
    assert.equal(event.mode, 'selectSingle');
    assert(event.backendNodeId, 'Expected a file input for CSV import');
    await cmd('DOM.setFileInputFiles', { backendNodeId: event.backendNodeId, files: [file] });
  }
  const people = count => count + (count === 1 ? ' guest' : ' guests');
  const labelOf = n => n.name?.value?.split('\n')[0];
  const fullView = 'Full total', likelyView = 'Likely to come';
  const viewLabel = (view, count) => view + ', ' + people(count);
  const summaryButton = (tree, view, count) => tree.find(n =>
    n.role?.value === 'button' && labelOf(n) === viewLabel(view, count));
  const likely = count => until(viewLabel(likelyView, count),
    async () => summaryButton(await nodes(), likelyView, count));
  async function checkView(view, fullCount, likelyCount) {
    await until('current view ' + view, async () => {
      const tree = await nodes();
      assert(!tree.some(n => ['Show all guests', 'Showing starred guests'].includes(labelOf(n))),
        'The two view buttons should be the only view selectors');
      for (const [name, count] of [[fullView, fullCount], [likelyView, likelyCount]]) {
        const node = summaryButton(tree, name, count);
        if (!node?.backendDOMNodeId) return false;
        const {node: {attributes}} = await cmd('DOM.describeNode', {backendNodeId: node.backendDOMNodeId});
        const attrs = new Map();
        for (let i = 0; i < attributes.length; i += 2) attrs.set(attributes[i], attributes[i + 1]);
        assert(!attrs.has('aria-expanded') && !attrs.has('aria-haspopup'), 'A view button should open its list directly');
        if ((attrs.get('aria-current') ?? attrs.get('aria-selected')) !== String(view === name)) return false;
      }
      return true;
    });
  }
  async function selectView(view, fullCount, likelyCount) {
    const count = view === fullView ? fullCount : likelyCount;
    await button(new RegExp('^' + viewLabel(view, count) + '\\b'));
    await checkView(view, fullCount, likelyCount);
  }
  async function showCounts(bride, groom, {total = bride + groom, side} = {}) {
    const expected = [
      ...(!side || side === 'bride' ? ['Bride’s list, ' + people(bride)] : []),
      ...(!side || side === 'groom' ? ['Groom’s list, ' + people(groom)] : []),
    ];
    await until('side headings ' + expected.join(' / ') + ' and full total ' + total, async () => {
      const tree = await nodes();
      const headings = tree.filter(n => n.role?.value === 'heading').map(nameOf);
      const names = tree.map(nameOf);
      assert(!names.some(label => /^(Bride|Groom), \d+ guests?$/.test(label)), 'Side counts should not also appear in the top summary');
      // The requested heading already exists before the phone filter applies.
      // Wait until the opposite side disappears from the accessibility tree.
      if (side && headings.some(h => h.startsWith(side === 'groom' ? 'Bride’s list' : 'Groom’s list'))) return false;
      return expected.every(label => headings.includes(label)) && summaryButton(tree, fullView, total);
    });
  }
  async function toggleStar(name, wasStarred) {
    const label = (wasStarred ? 'Unstar ' : 'Star ') + name;
    const n = await until(label, async () => (await nodes()).find(n =>
      ['button','switch','checkbox','toggle button'].includes(n.role?.value) &&
      n.name?.value?.split('\n')[0] === label));
    await clickControl(n.role.value, new RegExp('^' + label + '\\b'));
  }
  async function visibleGuestNames(expected) {
    let rows = [];
    await until('visible guests: ' + expected.join(', '), async () => {
      rows = (await nodes()).filter(n => n.role?.value === 'button').map(n => n.name?.value ?? '').filter(name => name.startsWith('Edit '));
      return rows.length === expected.length && expected.every(name => rows.some(row => row.startsWith('Edit ' + name + ',')));
    }).catch(error => { throw new Error(error.message + '. Got ' + rows.join(' / ')); });
  }
  await button(/^Guests$/);
  const file = path.join(profile, 'example-guests.csv');
  await writeFile(file, initialCsv, 'utf8');
  await importFile(file);
  const preview = await until('import preview counting all guests including companions', async () => {
    const labels = (await nodes()).map(nameOf);
    return labels.some(l => l.includes('Guests in this file · 13')) && labels;
  });
  assert(!preview.some(l => /\bpart(?:y|ies)\b|\d+ new · \d+ matched/i.test(l)), 'Unexpected group count in import review');
  await button(/^Import guests$/);
  await showCounts(6, 7);
  const editLabels = (await nodes())
    .filter(n => n.role?.value === 'button')
    .map(n => (n.name?.value ?? '').split('\n')[0]);
  for (const expected of [
    'Edit Nora Hassan, Bride’s list, 1 companion',
    'Edit Salma, Noor, Bride’s list, 2 companions',
    'Edit مريم علي, Bride’s list',
    'Edit Omar Ahmed, Groom’s list, 3 companions',
    'Edit Jules Martin, Groom’s list',
    'Edit Emil Chen, Groom’s list, 1 companion',
  ]) assert(editLabels.includes(expected), 'Unexpected guest row labels: ' + editLabels.filter(s => s.startsWith('Edit ')).join(' / '));

  // The overall headcount stays fixed when switching views, while the counts
  // beside the side headings follow the selected view and include companions.
  await checkView(fullView, 13, 0);
  await selectView(likelyView, 13, 0);
  await showCounts(0, 0, {total: 13});
  await visibleGuestNames([]);
  await selectView(fullView, 13, 0);
  await toggleStar('Jules Martin', false);
  for (let i = 0; i < 2; i++) {
    await selectView(likelyView, 13, 1);
    await showCounts(0, 1, {total: 13});
    await visibleGuestNames(['Jules Martin']);
  }
  for (let i = 0; i < 2; i++) {
    await selectView(fullView, 13, 1);
    await showCounts(6, 7);
  }
  await toggleStar('Nora Hassan', false);
  await likely(3);
  await toggleStar('Omar Ahmed', false);
  await likely(7);
  await showCounts(6, 7);
  await selectView(likelyView, 13, 7);
  await visibleGuestNames(['Jules Martin', 'Nora Hassan', 'Omar Ahmed']);
  await showCounts(2, 5, {total: 13});
  await clickControl('textbox', /Search guest names/);
  await cmd('Input.insertText', {text: 'Chen'});
  await visibleGuestNames([]);
  await showCounts(2, 5, {total: 13});
  await selectView(fullView, 13, 7);
  await visibleGuestNames(['Emil Chen']);
  await showCounts(6, 7);
  await selectView(likelyView, 13, 7);
  await visibleGuestNames([]);
  await button(/^Clear search$/);
  await clickControl('textbox', /Search guest names/);
  await cmd('Input.insertText', {text: 'Nora'});
  await visibleGuestNames(['Nora Hassan']);
  await showCounts(2, 5, {total: 13});
  await button(/^Clear search$/);
  await toggleStar('Jules Martin', true);
  await likely(6);
  await visibleGuestNames(['Nora Hassan', 'Omar Ahmed']);
  await showCounts(2, 4, {total: 13});
  await selectView(fullView, 13, 6);
  await visibleGuestNames(['Nora Hassan','Salma, Noor','مريم علي','Omar Ahmed','Jules Martin','Emil Chen']);
  await showCounts(6, 7);

  // Add one guest in the app and count both companions before exporting.
  await button(/^Add guest$/);
  await clickControl('textbox', /Guest name/);
  await cmd('Input.insertText', { text: 'Avery Taylor' });
  await button(/Add one companion/);
  await button(/Add one companion/);
  await button(/^Save guest$/);
  await showCounts(9, 7);
  const saved = await until('guest list saved', async () => {
    const value = await plan();
    return value?.guests?.length === 7 && value;
  });
  assert.equal(saved.guests.find(g => g.name === 'Avery Taylor').additionalGuests, 2);
  assert(saved.guests.some(g => g.name === 'مريم علي'));
  assert(saved.guests.some(g => g.name === 'Salma, Noor'));
  assert.equal(new Set(saved.guests.map(g => g.id)).size, 7);
  assert.deepEqual(saved.options, before.options);

  await button(/^Export CSV$/);
  const exportedFile = path.join(downloads, 'everafter-guests.csv');
  const exported = await until('downloaded CSV', async () => {
    try { return await readFile(exportedFile, 'utf8'); }
    catch (error) { if (error.code === 'ENOENT') return false; throw error; }
  });
  const exportedRows = ['bride', 'groom'].flatMap(side => saved.guests.filter(g => g.side === side));
  assert.deepEqual(exported.replace(/^\uFEFF/, '').trimEnd().split(/\r?\n/), [
    csvHeader,
    ...exportedRows.map(g => ['"' + g.name.replaceAll('"', '""') + '"', g.side, g.additionalGuests,
      g.starred ? 'yes' : 'no'].join(',')),
  ], 'Expected a yes/no likely_to_come column, escaped names and the displayed order within each side');

  // First remove the in-app guest. Reimporting the actual download must
  // restore it and match the other six by name and side, including the quoted name.
  await button(/^Edit Avery Taylor,/);
  await button(/^Remove$/);
  await button(/^Remove guest$/);
  await showCounts(6, 7);
  await importFile(exportedFile);
  await button(/^Import guests$/);
  await showCounts(9, 7);
  const restored = await until('CSV restored missing guest', async () => {
    const value = await plan();
    return value?.guests?.length === 7 && value;
  });
  const guestFields = guests => guests.map(({name, side, additionalGuests, starred = false}) =>
    ({name, side, additionalGuests, starred}));
  assert.deepEqual(guestFields(restored.guests), guestFields(saved.guests));
  assert.deepEqual(restored.guests.filter(g => g.name !== 'Avery Taylor'),
    saved.guests.filter(g => g.name !== 'Avery Taylor'), 'Existing guests should keep their internal identities');

  // Import the same export again without removing anything. All rows should
  // match by name and side so both names and headcounts stay exactly the same.
  await importFile(exportedFile);
  await button(/^Import guests$/);
  await until('review closed after repeated import', async () =>
    !(await nodes()).some(n => nameOf(n) === 'Import guests'));
  await showCounts(9, 7);
  assert.deepEqual((await plan()).guests, restored.guests);

  // Edit the companion cell in a copy of the actual downloaded four-column
  // export. Matching the same name and side must update one guest in place.
  const revisedFile = path.join(profile, 'revised-export.csv');
  const revised = exported.replace('"Nora Hassan",bride,1', '"Nora Hassan",bride,4');
  assert.notEqual(revised, exported, 'Expected to edit one real exported row');
  await writeFile(revisedFile, revised, 'utf8');
  await importFile(revisedFile);
  await button(/^Import guests$/);
  await showCounts(12, 7);
  await likely(9);
  const revisedPlan = await until('revised companion count saved', async () => {
    const value = await plan();
    return value?.guests.find(g => g.name === 'Nora Hassan')?.additionalGuests === 4 && value;
  });
  assert.deepEqual(revisedPlan.guests, restored.guests.map(g =>
    g.name === 'Nora Hassan' ? {...g, additionalGuests: 4} : g));
  await importFile(exportedFile);
  await button(/^Import guests$/);
  await showCounts(9, 7);
  await likely(6);

  await until('restored companion count saved before reload', async () => {
    const value = await plan();
    return value?.guests.find(g => g.name === 'Nora Hassan')?.additionalGuests === 1;
  });
  const documentStart = await evaluate('performance.timeOrigin');
  await cmd('Page.reload', { ignoreCache: true });
  await until('fresh document', async () => {
    try { return (await evaluate('performance.timeOrigin')) !== documentStart; }
    catch { return false; }
  });
  await enableSemantics();
  await button(/^Guests$/);
  await showCounts(9, 7);
  await checkView(fullView, 16, 6);
  const activeStars = (await nodes()).map(n => n.name?.value?.split('\n')[0] ?? '').filter(name => name.startsWith('Unstar '));
  assert.deepEqual(activeStars.sort(), ['Unstar Nora Hassan', 'Unstar Omar Ahmed']);
  const final = await plan();
  assert.deepEqual(final.guests, restored.guests);
  assert.deepEqual(final.options, before.options);
  if (process.argv.includes('--capture')) {
    const target = fileURLToPath(new URL('../docs/images/guest-list.png', import.meta.url));
    const { data } = await cmd('Page.captureScreenshot', { format: 'png' });
    await writeFile(target, Buffer.from(data, 'base64'));
    console.log('Wrote sample guest-list screenshot to docs/images/guest-list.png');
  }

  // The phone layout shows just the selected side header when filtered.
  await cmd('Emulation.setDeviceMetricsOverride', {
    width: 390, height: 844, deviceScaleFactor: 1, mobile: false,
  });
  const selector = await until('phone Groom filter', async () => (await nodes()).find(n =>
    ['button', 'checkbox', 'radio', 'switch'].includes(n.role?.value) && nameOf(n) === 'Groom'));
  await clickControl(selector.role.value, /^Groom$/);
  await showCounts(9, 7, {side: 'groom'});
  assert(!(await nodes()).some(n => n.role?.value === 'heading' && nameOf(n).startsWith('Bride’s list')));
  await selectView(likelyView, 16, 6);
  await showCounts(2, 4, {total: 16, side: 'groom'});
  await visibleGuestNames(['Omar Ahmed']);
  assert(!(await nodes()).some(n => n.role?.value === 'heading' && nameOf(n).startsWith('Bride’s list')));
  await selectView(fullView, 16, 6);
  await showCounts(9, 7, {side: 'groom'});
  const visibleNames = async () => (await nodes()).map(nameOf).join('\n');
  const firstGroomRows = await until('groom guest row alone on the compact list', async () => {
    const content = await visibleNames();
    return content.includes('Omar Ahmed') && !content.includes('Avery Taylor') && content;
  });
  await cmd('Input.dispatchMouseEvent', { type: 'mouseWheel', x: 180, y: 665, deltaX: 0, deltaY: 420 });
  const lastGroomRows = await until('remaining groom guests', async () => {
    const content = await visibleNames();
    return content.includes('Emil Chen') && content;
  });
  const listed = firstGroomRows + '\n' + lastGroomRows;
  for (const guest of saved.guests) assert.equal(listed.includes(guest.name), guest.side === 'groom');

  // Older files can carry IDs which now have no bearing on who gets updated.
  // Both rows below carry the ID of an unrelated groom. The bride's existing
  // guest is updated and a distinct same-name guest is added on the other side.
  await cmd('Emulation.setDeviceMetricsOverride', {width: 1440, height: 950, deviceScaleFactor: 1, mobile: false});
  await showCounts(9, 7);
  const legacyFile = path.join(profile, 'legacy-export.csv');
  const unrelated = restored.guests.find(g => g.name === 'Omar Ahmed');
  const oldBride = restored.guests.find(g => g.name === 'Nora Hassan');
  await writeFile(legacyFile, [
    'name,side,additional_guests,id',
    '"  NORA   HASSAN ",bride,4,' + unrelated.id,
    '"Nora Hassan",groom,2,' + unrelated.id,
  ].join('\r\n'), 'utf8');
  await importFile(legacyFile);
  await button(/^Import guests$/);
  await showCounts(12, 10);
  await likely(9);
  const updated = await until('legacy export merged across both sides', async () => {
    const value = await plan();
    return value?.guests?.length === 8 && value;
  });
  assert.deepEqual(updated.guests.find(g => g.id === unrelated.id), unrelated);
  assert.equal(updated.guests.find(g => g.id === oldBride.id)?.additionalGuests, 4);
  assert.equal(updated.guests.find(g => g.id === oldBride.id)?.starred, true,
    'A legacy file without likely_to_come should preserve a matched guest’s star');
  const otherSide = updated.guests.find(g => g.side === 'groom' && g.name === 'Nora Hassan');
  assert.equal(otherSide?.additionalGuests, 2);
  assert.notEqual(otherSide?.id, oldBride.id);
  assert.deepEqual(updated.options, before.options);

  // Two incoming guests request the same existing bride. Nothing should
  // change while these choices are unresolved or when the review is cancelled.
  const duplicateFile = path.join(profile, 'ambiguous.csv');
  await writeFile(duplicateFile,
    'name,side,additional_guests\r\nNora Hassan,bride,2\r\nNora Hassan,bride,3\r\n', 'utf8');
  await importFile(duplicateFile);
  await until('duplicate guests require review', async () =>
    (await nodes()).some(n => nameOf(n).includes('Choose matching guests')));
  const review = await nodes();
  assert(!review.some(n => nameOf(n).includes('After import')), 'Unresolved choices should not promise a headcount');
  const importButton = review.find(n => n.role?.value === 'button' && nameOf(n) === 'Import guests');
  assert(importButton?.properties?.some(p => p.name === 'disabled' && p.value?.value === true),
    'A merge with an ambiguous match must require a choice');
  await button(/^Cancel$/);
  await showCounts(12, 10);
  assert.deepEqual((await plan()).guests, updated.guests);

  const attendanceFile = path.join(profile, 'updated-attendance.csv');
  await writeFile(attendanceFile, [
    csvHeader,
    'Nora Hassan,bride,4,false',
    'Jules Martin,groom,2,true',
    'Omar Ahmed,groom,3,',
    'Nora Hassan,groom,2,',
  ].join('\r\n'), 'utf8');
  await importFile(attendanceFile);
  await button(/^Import guests$/);
  await showCounts(12, 12);
  await selectView(likelyView, 24, 7);
  await showCounts(0, 7, {total: 24});
  await visibleGuestNames(['Jules Martin', 'Omar Ahmed']);
  const merged = await plan();
  assert.deepEqual(merged.guests.map(g => g.id), updated.guests.map(g => g.id));
  assert.equal(merged.guests.find(g => g.id === oldBride.id).starred ?? false, false);
  assert.equal(merged.guests.find(g => g.name === 'Jules Martin').starred, true);
  for (const guest of [unrelated, otherSide]) {
    assert.deepEqual(merged.guests.find(g => g.id === guest.id), guest, 'Blank cells should preserve matched stars');
  }
  await selectView(fullView, 24, 7);

  // Replacing both lists with the original download should also restore the two
  // original starred guests, their companions and the file’s per-side row order.
  await importFile(exportedFile);
  const replace = await until('replace guest list control', async () => (await nodes()).find(n =>
    ['switch','checkbox','button'].includes(n.role?.value) && /^Replace entire guest list\b/.test(nameOf(n))));
  await clickControl(replace.role.value, /^Replace entire guest list\b/);
  await button(/^Continue$/);
  await button(/^Replace guest list$/);
  await showCounts(9, 7);
  await selectView(likelyView, 16, 6);
  await showCounts(2, 4, {total: 16});
  await visibleGuestNames(['Nora Hassan', 'Omar Ahmed']);
  const replaced = await plan();
  assert.deepEqual(guestFields(replaced.guests), guestFields(exportedRows));
}

checkRelease(checkGuests)
  .then(() => console.log('PASS: CSV exports yes/no, merges true/false, preserves blank and legacy flags, and restores stars and companions when replacing both lists. Guest view, search and persistence checks passed.'))
  .catch(error => { console.error(error.message); process.exitCode = 1; });
