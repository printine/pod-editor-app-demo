import test from 'node:test';
import assert from 'node:assert/strict';
import { connectFullLoading } from '../src/full-loading.js';
import { sdkLoadingIllustrations } from '../scripts/generate-loading.mjs';

function harness({ illustrations = true } = {}) {
  let mounted = illustrations, ui = false, notification, disconnected = false, count = 0;
  const images = Array.from({ length: 3 }, () => ({ style: {} }));
  const frames = new Map();
  const root = {
    querySelectorAll: () => mounted && illustrations ? images : [],
    querySelector: selector => mounted && (selector === '.printine-designer' || ui) ? {} : null,
  };
  const dispose = connectFullLoading({ root, startedAt: 11000, now: () => 12200,
    onPainted: () => count++,
    frame: callback => { const id = Symbol(); frames.set(id, callback); return id; },
    cancelFrame: id => frames.delete(id),
    observe: callback => { notification = callback; return {
      observe() {}, disconnect() { disconnected = true; },
    }; },
  });
  return { images, dispose, get count() { return count; }, get disconnected() { return disconnected; },
    paint() { const callbacks = [...frames.values()]; frames.clear(); callbacks.forEach(callback => callback()); },
    showUi() { mounted = true; ui = true; notification(); },
    notify() { notification(); },
    get pendingFrames() { return frames.size; },
  };
}

test('handoff aligns SDK illustration phase and waits for a painted frame', () => {
  const h = harness();
  const delays = h.images.map(image => parseFloat(image.style.animationDelay));
  assert.ok(Math.abs(delays[0] + 1.2) < .001);
  assert.ok(Math.abs(delays[1] + .4) < .001);
  assert.ok(Math.abs(delays[2] - .4) < .001);
  assert.equal(h.count, 0);
  h.paint(); assert.equal(h.count, 0);
  h.paint(); assert.equal(h.count, 1); assert.equal(h.disconnected, true);
  h.notify(); h.paint(); assert.equal(h.count, 1);
});

test('fast initialization can hand off directly to SDK UI without flashing a second loader', () => {
  const h = harness({ illustrations: false });
  assert.equal(h.pendingFrames, 0);
  h.showUi(); h.paint(); h.paint();
  assert.equal(h.count, 1);
});

test('unmounting cancels pending frame notifications', () => {
  const h = harness();
  h.paint(); h.dispose(); h.paint();
  assert.equal(h.count, 0); assert.equal(h.pendingFrames, 0);
  assert.equal(h.disconnected, true);
});

test('repeated DOM mutations cannot schedule duplicate handoffs', () => {
  const h = harness();
  h.notify(); h.notify(); h.notify();
  assert.equal(h.pendingFrames, 1);
  h.paint(); h.notify(); h.paint();
  assert.equal(h.count, 1);
});

test('native loading illustrations are extracted from the pinned SDK and stay self-contained', async () => {
  const images = await sdkLoadingIllustrations();
  assert.equal(images.length, 3);
  assert.equal(new Set(images).size, 3);
  for (const image of images) {
    assert.ok(image.includes('width="180"'));
    assert.ok(image.includes('<path'));
    assert.ok(!image.includes('<script') && !image.includes('<image') && !image.includes('href='));
  }
});
