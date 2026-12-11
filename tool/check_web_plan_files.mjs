// node tool/check_web_plan_files.mjs [--upgrade-from=path/to/extracted/older/web/release]
import assert from 'node:assert/strict';
import { mkdir, readFile, readdir, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { checkRelease, until } from './web_release_fixture.mjs';

const previousBuild = process.argv.slice(2).find(s => s.startsWith('--upgrade-from='))?.slice('--upgrade-from='.length);

async function checkPlanFiles({before, cmd, chrome, profile, clickControl, nodes, nameOf,
  evaluate, plan, serveCurrentBuild, enableSemantics}) {
  const button = async re => {
    try { await clickControl('button', re); } catch (error) {
      const controls = (await nodes()).filter(n => ['button','textbox','heading','StaticText'].includes(n.role?.value))
        .map(n => nameOf(n).slice(0, 140)).filter(Boolean);
      throw new Error(error.message + '. Visible controls: ' + controls.slice(0, 65).join(' / '));
    }
  };
  const hasButton = async re => (await nodes()).some(n => n.role?.value === 'button' && re.test(nameOf(n)));
  const settings = () => button(/^Planner settings$/);
  const openImport = /^Import plan file$/, openExport = /^Export plan file$/, replace = /^Replace plan$/;
  const unchanged = async expected => assert.deepEqual(await plan(), expected);
  async function reload() {
    const start = await evaluate('performance.timeOrigin');
    await cmd('Page.reload', {ignoreCache: true});
    await until('new document', async () => {
      try { return (await evaluate('performance.timeOrigin')) !== start; } catch { return false; }
    });
    await enableSemantics();
    await until('planner reopened', () => hasButton(/^Planner settings$/));
  }
  async function version() {
    const {result} = await cmd('Runtime.evaluate', {returnByValue: true, awaitPromise: true,
      expression: "fetch('/version.json', {cache:'no-store'}).then(r => r.json()).then(v => v.version + '+' + v.build_number)"});
    return result.value;
  }
  const dir = path.join(profile, 'downloaded-backups');
  await mkdir(dir);
  await chrome.send('Browser.setDownloadBehavior', {behavior: 'allow', downloadPath: dir});
  await cmd('Page.setInterceptFileChooserDialog', {enabled: true});
  const chooserEvent = 'Page.fileChooserOpened';
  async function openChooser() {
    chrome.events.set(chooserEvent, null);
    await button(openImport);
    const event = await until('local plan file chooser', () => chrome.events.get(chooserEvent));
    assert.equal(event.mode, 'selectSingle');
    return event.backendNodeId;
  }
  async function importFile(file) {
    const backendNodeId = await openChooser();
    await cmd('DOM.setFileInputFiles', {backendNodeId, files: [file]});
  }

  // Populate the starter plan with rich but entirely synthetic data. The old
  // app itself validates and saves the fixture so the upgrade uses an actual save.
  const sample = structuredClone(before);
  sample.weddingName = 'Sample garden wedding';
  sample.weddingDate = '2030-06-15T00:00:00.000';
  sample.budget = 41525.75;
  sample.displayCurrencyCode = 'EUR';
  sample.favoriteCurrencies = ['USD', 'EUR'];
  sample.customCurrencyRates = {EUR: 0.9};
  sample.selectedOptionId = sample.options[1].id;
  sample.options[0].photoBase64 = await evaluate(`(() => {
    const c=document.createElement('canvas'); c.width=72; c.height=55;
    const g=c.getContext('2d'); g.fillStyle='#368578'; g.fillRect(0,0,72,55);
    return c.toDataURL('image/jpeg').split(',')[1];
  })()`);
  const item = sample.options[1].items[0];
  item.choices = [
    {id:'day', name:'Day hire', amount:item.amount, perGuest:item.perGuest, isExample:true},
    {id:'evening', name:'Evening hire', amount:8500.25, perGuest:false},
  ];
  item.selectedChoiceId = 'evening'; item.amount = 8500.25; item.perGuest = false; delete item.isExample;
  sample.guests = [
    {id:'sample-z',name:'Zoe',side:'bride',additionalGuests:2,starred:true},
    {id:'sample-a',name:'Amélie',side:'bride',additionalGuests:0},
    {id:'sample-s',name:'سليم',side:'groom',additionalGuests:3,starred:true},
  ];
  sample.manualGuestOrder = ['bride'];
  sample.notes[0].body = 'Crème brûlée\nزهور الحديقة';
  sample.tasks[0].done = true;
  sample.events[0].repeat = 'weekly';
  const file = path.join(profile, 'sample-plan.json');
  await writeFile(file, JSON.stringify(sample), 'utf8');

  const sameOrigin = await evaluate('location.origin');
  const initialVersion = await version();
  await settings();
  if (previousBuild) {
    await button(/^Restore backup$/);
    await clickControl('textbox', /Backup text/);
    await cmd('Input.insertText', {text: JSON.stringify(sample)});
    await until('complete sample entered in old backup dialog', async () => (await nodes()).some(n =>
      n.value?.value === JSON.stringify(sample) || n.name?.value === JSON.stringify(sample)));
    await cmd('Runtime.evaluate', {awaitPromise:true,
      expression:'new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)))'});
    await button(/^Review backup$/);
  } else {
    await importFile(file);
  }
  await button(replace);
  await until('synthetic plan saved before continuing', async () => (await plan())?.weddingName === sample.weddingName);
  await unchanged(sample);
  await reload();

  if (previousBuild) {
    serveCurrentBuild();
    await reload();
    const updatedVersion = await version();
    assert.notEqual(updatedVersion, initialVersion, 'Specify a previous release with a different version');
    assert.equal(await evaluate('location.origin'), sameOrigin, 'Upgrade must reuse the exact browser origin');
    await unchanged(sample);
    console.log('PASS: ' + initialVersion + ' → ' + updatedVersion + ' at the same origin preserved the complete saved plan.');
  }
  await settings();
  await button(openExport);
  const exportedFile = await until('downloaded JSON file', async () => {
    const names = await readdir(dir);
    return names.length === 1 && names[0].toLowerCase().endsWith('.json') && path.join(dir, names[0]);
  });
  const downloadedText = (await readFile(exportedFile, 'utf8')).replace(/^\uFEFF/, '');
  const lines = downloadedText.split(/\r?\n/);
  assert.equal(lines[0], '{', 'The opening brace should be on its own line');
  const optionsLine = lines.indexOf('  "options": [');
  assert(optionsLine >= 0, 'Top-level fields should have two spaces of indentation');
  assert.equal(lines[optionsLine + 1], '    {', 'A venue in the options array should have four spaces of indentation');
  assert.match(lines[optionsLine + 2], /^ {6}"[^"]+": /, 'Fields inside the venue should have six spaces of indentation');
  const exported = JSON.parse(downloadedText);
  assert.deepEqual(exported, sample, 'The downloaded file should contain the complete native plan');
  await unchanged(sample);

  // Deliberately change the isolated plan so a cancelled review or a failed
  // import that silently applied even part of the backup would be detected.
  await button(/^Start a blank plan$/);
  await button(/^Start blank plan$/);
  const empty = await until('blank sample plan saved', async () => {
    const p = await plan();
    return p?.options.length === 0 && p.guests.length === 0 && p;
  });
  await settings();
  const input = await cmd('DOM.resolveNode', {backendNodeId: await openChooser()});
  try {
    await cmd('Runtime.callFunctionOn', {objectId: input.object.objectId,
      functionDeclaration: "function(){this.dispatchEvent(new Event('cancel', {bubbles:true}));}"});
  } finally { await cmd('Runtime.releaseObject', {objectId: input.object.objectId}); }
  await until('picker cancellation re-enables import', async () => (await nodes()).some(n =>
    n.role?.value === 'button' && openImport.test(nameOf(n)) &&
      !n.properties?.some(p => p.name === 'disabled' && p.value.value)));
  assert(!(await hasButton(replace)));
  await unchanged(empty);
  await importFile(exportedFile);
  await until('review is ready', () => hasButton(replace));
  const review = (await nodes()).map(nameOf).join('\n');
  for (const detail of [sample.weddingName, '3 venue options', '2 events', '3 to-dos', '2 notes', '8 people']) {
    assert(review.includes(detail), 'Missing backup review detail: ' + detail);
  }
  await unchanged(empty);
  await button(/^Cancel$/);
  await until('cancelled review closed', async () => !(await hasButton(replace)));
  await unchanged(empty);

  const brokenFile = path.join(profile, 'invalid-plan.json');
  const invalid = structuredClone(exported);
  invalid.guests[0].additionalGuests = -1;
  await writeFile(brokenFile, JSON.stringify(invalid), 'utf8');
  await importFile(brokenFile);
  await until('invalid plan reported', async () => (await nodes()).some(n =>
    /not a valid|invalid|couldn.t (read|open)|current plan is unchanged|not a supported/i.test(nameOf(n))));
  assert(!(await hasButton(replace)), 'Invalid input should never offer to replace the plan');
  await unchanged(empty);

  // A rejected browser storage write must leave the previous save intact and
  // allow retry. The temporary profile is the only storage context touched.
  await importFile(exportedFile);
  await until('valid review before simulated storage failure', () => hasButton(replace));
  await evaluate(`window.__originalSetItem = Storage.prototype.setItem;
    Storage.prototype.setItem = function(k,v) {
      if (this === localStorage && k === 'studio.everafter.plan.v1') throw new DOMException('Full', 'QuotaExceededError');
      return window.__originalSetItem.call(this,k,v);
    }; true`);
  try {
    await button(replace);
    await until('rejected write reported', async () => (await nodes()).some(n => /couldn.t save the imported plan/i.test(nameOf(n))));
    await unchanged(empty);
  } finally {
    await evaluate('Storage.prototype.setItem = window.__originalSetItem; delete window.__originalSetItem');
  }
  await importFile(exportedFile);
  await until('review before replacement', () => hasButton(replace));
  await unchanged(empty);
  await button(replace);
  await until('confirmed restore saved', async () => (await plan())?.weddingName === sample.weddingName);
  await unchanged(sample);
  await reload();
  await unchanged(sample);

  // A partner starts on a different origin in another completely fresh Chrome
  // profile. Transfer only the downloaded file and use the recipient's own UI.
  await checkRelease(async recipient => {
    assert.notEqual(await recipient.evaluate('location.origin'), sameOrigin);
    assert.deepEqual(recipient.before.guests, []);
    await recipient.cmd('Page.setInterceptFileChooserDialog', {enabled: true});
    recipient.chrome.events.set(chooserEvent, null);
    await recipient.clickControl('button', /^Planner settings$/);
    await recipient.clickControl('button', openImport);
    const picker = await until('recipient file picker', () => recipient.chrome.events.get(chooserEvent));
    await recipient.cmd('DOM.setFileInputFiles', {backendNodeId: picker.backendNodeId, files: [exportedFile]});
    await until('recipient can review before importing', async () => (await recipient.nodes())
      .some(n => n.role?.value === 'button' && replace.test(recipient.nameOf(n))));
    assert.deepEqual(await recipient.plan(), recipient.before);
    await recipient.clickControl('button', replace);
    await until('partner copy saved', async () => (await recipient.plan()).weddingName === sample.weddingName);
    assert.deepEqual(await recipient.plan(), sample);
  });
  await unchanged(sample);
}

checkRelease(checkPlanFiles, {previousBuild})
  .then(() => console.log('PASS: two-space indented JSON download, chooser and review cancellation, invalid input, rejected storage write, confirmed restore across reload and a separate recipient profile.'))
  .catch(error => {console.error(error.message); process.exitCode = 1;});
