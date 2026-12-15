// Run after building the Flutter web release with node tool/check_web_currency.mjs
import assert from 'node:assert/strict';
import { checkRelease, until } from './web_release_fixture.mjs';

await checkRelease(async ({ cmd, plan, box, click, clickControl, nodes, nameOf, evaluate, enableSemantics }) => {
  // Show the budget and the newly appended cost on the same screen.
  await cmd('Emulation.setDeviceMetricsOverride', {
    width: 1440, height: 1600, deviceScaleFactor: 1, mobile: false,
  });
  const button = label => clickControl('button', label);
  const field = label => clickControl('textbox', label);
  const input = 'document.querySelector("input:focus, textarea:focus")';
  async function enter(label, text) {
    await field(label);
    await evaluate(input + '.select()');
    await cmd('Input.insertText', { text });
  }
  async function choose(code) {
    await button(/^Currency · /);
    await enter(/Search currencies|Name or currency code/, code);
    await button(new RegExp('^' + code + ','));
    await box('button', new RegExp('^Currency · ' + code + '$'));
  }
  async function readAmount(label) {
    await field(label);
    const value = await evaluate(input + '.value');
    await button(/^Cancel$/);
    return Number(value.replaceAll(',', ''));
  }
  async function checkAmounts(stage) {
    await box('button', /^of E£/);
    await box('group', /^Cairo deposit\b/);
    const tree = await nodes();
    const budget = tree.find(n => n.role?.value === 'button' && /^of E£/.test(nameOf(n)));
    const item = tree.find(n => n.role?.value === 'group' && /^Cairo deposit\b/.test(nameOf(n)));
    await button(/^of E£/);
    const target = await readAmount(/^Budget target\b/);
    // The item name opens its editor. The center of the row opens quotes.
    const [x, y, width, height] = await box('group', /^Cairo deposit\b/);
    await click(x + width / 4, y + height / 2);
    const price = await readAmount(/^Fixed amount\b/);
    assert.deepEqual({ target, price }, { target: 10000, price: 10000 }, stage);
    assert.match(nameOf(budget), /^of E£10,000(?:\.00)?$/, stage);
    assert.match(nameOf(item), /Fixed cost E£10,000(?:\.00)?$/, stage);
  }

  await choose('EGP');
  await button(/^of E£/);
  await enter(/^Budget target\b/, '10,000');
  await button(/^Save budget$/);
  await button(/^Add item$/);
  await enter(/^Item name\b/, 'Cairo deposit');
  await enter(/^Fixed amount\b/, '10,000');
  await button(/^Add cost item$/);
  await box('group', /^Cairo deposit\b/);
  const saved = await plan();
  assert.equal(saved.currencyCode, 'USD');
  assert.equal(saved.displayCurrencyCode, 'EGP');

  const start = await evaluate('performance.timeOrigin');
  await cmd('Page.reload', { ignoreCache: true });
  await until('new document', async () => {
    try { return await evaluate('performance.timeOrigin') !== start; }
    catch { return false; }
  });
  await enableSemantics();
  await checkAmounts('EGP amounts after reopening the planner');
  await choose('USD');
  await box('button', /^of \$/);
  assert.deepEqual(await plan(), { ...saved, displayCurrencyCode: 'USD' });
  await choose('EGP');
  await checkAmounts('EGP amounts after switching back from USD');
  assert.deepEqual(await plan(), saved);
  console.log('The budget target and fixed cost both retain EGP 10,000 across reload and currency changes.');
});
