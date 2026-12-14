// Run after building the web release with: node tool/check_web_events.mjs
import assert from 'node:assert/strict';
import { checkRelease, until } from './web_release_fixture.mjs';

await checkRelease(async ({ cmd, evaluate, before, plan, box, clickControl, nodes, nameOf, enableSemantics }) => {
  const button = label => clickControl('button', label);
  async function enter(label, text) {
    await clickControl('textbox', label);
    await cmd('Input.insertText', { text });
  }
  async function checkNotes(expected) {
    await button(/^Notes$/);
    await box('button', /^Edit note /);
    const cards = (await nodes()).filter(n => n.role?.value === 'button' && /^Edit note /.test(nameOf(n)));
    assert.equal(cards.length, expected.length);
    for (const note of expected) {
      assert(cards.some(n => nameOf(n).startsWith('Edit note ' + note.title + ' ')),
        'Missing note in selected event: ' + note.title);
    }
  }

  await button(/^My events\b/);
  await button(/^New event$/);
  await enter(/^Event name\b/, 'Farewell brunch');
  await enter(/^Budget target\b/, '1450.25');
  await button(/^Create event$/);
  const brunch = /^My events\b.*Farewell brunch$/;
  await box('button', brunch);
  const library = await plan();
  assert.equal(library.eventLibrary, 1);
  assert.equal(library.events.length, 2);
  const created = library.events.find(e => e.id === library.active);
  const original = library.events.find(e => e.id !== library.active);
  assert.deepEqual(original.plan, before);
  assert.equal(created.plan.weddingName, 'Farewell brunch');
  assert.equal(created.plan.budget, 1450.25);
  for (const field of ['options', 'events', 'tasks', 'notes', 'guests']) {
    assert.deepEqual(created.plan[field], [], 'New event inherited ' + field);
  }

  await button(/^Notes$/);
  await box('button', /^Write a note$/);
  await button(/^New note$/);
  await enter(/^Title\b/, 'Coffee order');
  await enter(/^Note$/, 'Cappuccino');
  await button(/^Save note$/);
  await box('button', /^Edit note Coffee order Cappuccino\b/);
  const saved = await plan();
  const notes = saved.events.find(e => e.id === created.id).plan.notes;
  assert.equal(notes.length, 1);
  assert.equal(notes[0].title, 'Coffee order');
  assert.equal(notes[0].body, 'Cappuccino');
  assert.deepEqual(saved.events.find(e => e.id === original.id).plan, before);

  // Reopen from browser storage before switching, so an app that always
  // selects the first saved event at startup fails this check.
  const start = await evaluate('performance.timeOrigin');
  await cmd('Page.reload', { ignoreCache: true });
  await until('new document', async () => {
    try { return await evaluate('performance.timeOrigin') !== start; }
    catch { return false; }
  });
  await enableSemantics();
  await box('button', brunch);
  await checkNotes(notes);

  await button(brunch);
  await box('button', /^Farewell brunch Private Current event$/);
  await button(/^Our wedding Private$/);
  const wedding = /^My events\b.*Our wedding$/;
  await box('button', wedding);
  await checkNotes(before.notes);
  assert.deepEqual(await plan(), { ...saved, active: original.id });

  await button(wedding);
  await button(/^Farewell brunch Private$/);
  await box('button', brunch);
  await checkNotes(notes);
  assert.deepEqual(await plan(), saved);
  console.log('Private events retain their own budgets and notes across reloads and switches.');
});
