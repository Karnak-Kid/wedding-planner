// Run after building the Flutter web release with node tool/check_web_budget_reorder.mjs
import assert from 'node:assert/strict';
import { setTimeout as delay } from 'node:timers/promises';
import { checkRelease, until } from './web_release_fixture.mjs';

await checkRelease(async ({ cmd, evaluate, nodes, nameOf, before, plan, enableSemantics }) => {
  // Keep all three sample cards and the first three line items visible together.
  await cmd('Emulation.setDeviceMetricsOverride', {
    width: 1440, height: 1440, deviceScaleFactor: 1, mobile: false,
  });
  async function grip({ name }) {
    return until('drag grip for ' + name, async () => {
      const node = (await nodes()).find(n => n.backendDOMNodeId && nameOf(n).startsWith('Reorder ' + name));
      if (!node) return false;
      const { object } = await cmd('DOM.resolveNode', { backendNodeId: node.backendDOMNodeId });
      try {
        const { result } = await cmd('Runtime.callFunctionOn', {
          objectId: object.objectId, returnByValue: true,
          functionDeclaration: `function() {
            const el = this.nodeType === 1 ? this : this.parentElement;
            const grip = el?.closest('flt-semantics');
            const r = grip?.getBoundingClientRect();
            return r && r.width >= 44 && r.height >= 44 &&
              { x: r.x + r.width/2, y: r.y + r.height/2, action: getComputedStyle(grip).touchAction };
          }`,
        });
        if (!result.value) return false;
        const {x, y, action} = result.value;
        assert.equal(action, 'none', 'A scroll must not interrupt a drag on ' + name);
        return {x, y};
      } finally {
        await cmd('Runtime.releaseObject', { objectId: object.objectId });
      }
    });
  }

  async function drag(from, to, movingPast) {
    const touch = !!movingPast;
    const send = (type, x, y) => touch
      ? cmd('Input.dispatchTouchEvent', { type, touchPoints: type === 'touchEnd' ? [] : [{ x, y, id: 1 }] })
      : cmd('Input.dispatchMouseEvent', { type, x, y, button: 'left',
          buttons: type === 'mouseReleased' ? 0 : 1, clickCount: type === 'mouseMoved' ? 0 : 1 });
    if (touch) await cmd('Emulation.setTouchEmulationEnabled', { enabled: true });
    else await cmd('Input.dispatchMouseEvent', { type: 'mouseMoved', ...from });
    await send(touch ? 'touchStart' : 'mousePressed', from.x, from.y);
    for (let step = 1; step <= 12; step++) {
      await send(touch ? 'touchMove' : 'mouseMoved',
        from.x + (to.x - from.x) * step / 12, from.y + (to.y - from.y) * step / 12);
      await delay(30);
    }
    if (touch) {
      // Wait for an actual gap at the destination, even on slower CI browsers.
      await until('the last crossed row slides up', async () =>
        (await grip(movingPast)).y < to.y - 60);
    }
    await send(touch ? 'touchEnd' : 'mouseReleased', to.x, to.y);
  }

  const [glass, willow, seaside] = before.options;
  const [hire, dinner, flowers, ...rest] = glass.items;
  // Drag an unselected option ahead of the selected one, then edit the order
  // of the still-selected option's costs using touch instead of a mouse.
  const target = await grip(glass);
  await drag(await grip(seaside), { x: target.x, y: target.y + 60 });
  await until('Seaside Pavilion moved to the first position', async () => (await plan()).options[0].id === seaside.id);
  assert.deepEqual(await plan(), { ...before, options: [seaside, glass, willow] });
  const row = await grip(flowers);
  await drag(await grip(hire), { x: row.x, y: row.y + 16 }, flowers);
  const items = [dinner, flowers, hire, ...rest];
  const expected = { ...before, options: [seaside, { ...glass, items }, willow] };
  await until('venue hire moved below flowers', async () => (await plan()).options[1].items[2].id === hire.id);
  // Flutter commits the move after animating the drop. Keep the same input
  // device throughout the gesture and its completion.
  await cmd('Emulation.setTouchEmulationEnabled', { enabled: false });
  assert.deepEqual(await plan(), expected);

  const start = await evaluate('performance.timeOrigin');
  await cmd('Page.reload', { ignoreCache: true });
  await until('new document', async () => {
    try { return await evaluate('performance.timeOrigin') !== start; }
    catch { return false; }
  });
  await enableSemantics();
  const cards = await Promise.all(expected.options.map(grip));
  const rows = await Promise.all(items.slice(0, 3).map(grip));
  assert(cards[0].x < cards[1].x && cards[1].x < cards[2].x, 'Option cards should reopen in the saved order');
  assert(rows[0].y < rows[1].y && rows[1].y < rows[2].y, 'Costs should reopen in the saved order');
  assert.deepEqual(await plan(), expected);
  console.log('Mouse and touch reorders persist across reloads with the selected option and all prices intact.');
});
