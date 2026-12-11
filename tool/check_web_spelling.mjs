// From the project root, build the web release and run: node tool/check_web_spelling.mjs
import assert from 'node:assert/strict';
import { setTimeout as delay } from 'node:timers/promises';
import { checkRelease, until } from './web_release_fixture.mjs';

const typed = 'teh weding teh';
const corrected = 'teh weding the';

async function checkSpelling({ cmd, evaluate, plan, nodes, nameOf, box, click, clickControl, enableSemantics, before }) {
  await clickControl('button', /^Notes$/); await clickControl('button', /^New note$/);
  await clickControl('textbox', /Title/);
  await cmd('Input.insertText', { text: typed });
  await delay(800); // Let the passive check finish before looking for unsolicited UI.
  const suggestion = /^(the|Replace (with )?[“"]?the[”"]?)$/i;
  assert(!(await nodes()).some(n => /^Check [“"]/.test(nameOf(n)) || n.role?.value === 'button' && suggestion.test(nameOf(n))),
    'Suggestions appeared during typing');
  for (const type of ['keyDown', 'keyUp']) {
    await cmd('Input.dispatchKeyEvent', { type, key: 'Home', code: 'Home', windowsVirtualKeyCode: 36 });
  }
  const [x, y, , h] = await box('textbox', /Title/);
  const prefixWidth = await evaluate(`(() => {
    const field = [...document.querySelectorAll('input,textarea')].find(e => e.value === ${JSON.stringify(typed)})
      ?? document.activeElement?.shadowRoot?.activeElement ?? document.activeElement;
    const style = getComputedStyle(field), canvas = document.createElement('canvas').getContext('2d');
    canvas.font = style.fontSize + ' ' + style.fontFamily;
    return canvas.measureText('teh weding te').width;
  })()`);
  // Target the second "teh" in the padded title field, with the caret still at the start.
  await click(x + 28 + prefixWidth, y + h / 2, 'right');
  await clickControl('button', suggestion);
  await clickControl('button', /^Save note$/);
  const note = await until('only the second occurrence corrected', async () => (await plan())?.notes.find(n => n.title === corrected));
  const initialDocument = await evaluate('performance.timeOrigin');
  await cmd('Page.reload', { ignoreCache: true });
  await until('new document', async () => {
    try { return (await evaluate('performance.timeOrigin')) !== initialDocument; }
    catch { return false; } // The old JavaScript context is being destroyed.
  });
  await enableSemantics();
  await clickControl('button', /^Notes$/);
  await until('corrected title displayed after reload', async () => (await nodes()).some(n => nameOf(n).includes(corrected)));
  const restored = await plan();
  assert(restored.notes.some(n => n.id === note.id && n.title === corrected));
  assert.equal(restored.notes.length, before.notes.length + 1);
  assert.deepEqual(restored.options, before.options);
}

checkRelease(checkSpelling)
  .then(() => console.log('PASS: passive spelling, right-click correction, persistence and unchanged venues.'))
  .catch(error => { console.error(error.message); process.exitCode = 1; });
