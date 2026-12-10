import test from 'node:test';
import assert from 'node:assert/strict';
import { PreviewPager } from '../src/preview-pager.js';

function fixture(options = {}) {
  class Strip extends EventTarget {
    clientWidth = 400;
    scrollLeft = 0;
    requests = [];
    scrollTo(request) {
      this.requests.push(request);
      if (request.behavior === 'instant') this.scrollLeft = request.left;
    }
    move(left) { this.scrollLeft = left; this.dispatchEvent(new Event('scroll')); }
    end() { this.dispatchEvent(new Event('scrollend')); }
    touch() { this.dispatchEvent(new Event('pointerdown')); }
  }
  const element = new Strip(), changes = [], timers = new Map();
  let serial = 0;
  let resize;
  let disconnected = false;
  const pager = new PreviewPager(element, { count: 4, onChange: index => changes.push(index),
    resizeObserver: class {
      constructor(callback) { resize = callback; }
      observe() {}
      disconnect() { disconnected = true; }
    },
    schedule: callback => { timers.set(++serial, callback); return serial; },
    cancel: id => timers.delete(id), ...options });
  return { element, pager, changes, timers, resize: () => resize(),
    disconnected: () => disconnected,
    finish: () => [...timers.values()].forEach(callback => callback()) };
}

test('dragging updates selection as the strip crosses page centers without commanding a jump', () => {
  const { element, pager, changes } = fixture();
  element.touch();
  element.move(130);
  assert.deepEqual(changes, []);
  element.move(250);
  assert.deepEqual(changes, [1]);
  element.move(400);
  element.end();
  assert.equal(pager.index, 1);
  assert.deepEqual(element.requests, []);
  pager.dispose();
});

test('a short reversed drag settles back to its original page', () => {
  const { element, pager, changes } = fixture();
  element.touch();
  element.move(240);
  element.move(90);
  element.move(0);
  element.end();
  assert.deepEqual(changes, [1, 0]);
  assert.equal(pager.index, 0);
  pager.dispose();
});

test('a thumbnail tap animates to the destination without rendering intermediate pages', () => {
  const { element, pager, changes } = fixture();
  pager.select(3);
  element.move(250);
  element.move(650);
  element.move(1200);
  element.end();
  assert.deepEqual(changes, [3]);
  assert.deepEqual(element.requests, [{ left: 1200, behavior: 'smooth' }]);
  assert.equal(pager.target, null);
  pager.dispose();
});

test('rapid thumbnail taps ignore the interrupted animation end event', () => {
  const { element, pager, changes } = fixture();
  pager.select(1);
  element.move(350);
  pager.select(3);
  element.end();
  assert.equal(pager.index, 3);
  assert.equal(pager.target, 3);
  element.move(1200);
  element.end();
  assert.deepEqual(changes, [1, 3]);
  assert.equal(pager.index, 3);
  pager.dispose();
});

test('touching during thumbnail animation returns control to the finger', () => {
  const { element, pager, changes } = fixture();
  pager.select(3);
  element.move(550);
  element.touch();
  element.move(250);
  element.move(0);
  element.end();
  assert.equal(pager.index, 0);
  assert.equal(pager.target, null);
  assert.deepEqual(changes, [3, 1, 0]);
  pager.dispose();
});

test('settling also works on WebViews without scrollend support', () => {
  const { element, pager, finish } = fixture();
  pager.select(2);
  element.move(800);
  finish();
  assert.equal(pager.index, 2);
  assert.equal(pager.target, null);
  pager.dispose();
});

test('edge bounce is clamped, rotation keeps the selected page and reduced motion avoids animation', () => {
  const { element, pager, changes, resize } = fixture({ reducedMotion: true });
  element.move(-90);
  assert.deepEqual(changes, []);
  pager.select(2);
  assert.equal(element.scrollLeft, 800);
  assert.equal(element.requests.at(-1).behavior, 'instant');
  element.clientWidth = 600;
  resize();
  assert.equal(element.scrollLeft, 1200);
  element.touch();
  element.move(20000);
  assert.equal(pager.index, 3);
  for (const index of [-1, 4, 0.5, '1']) assert.equal(pager.select(index), false);
  pager.dispose();
});

test('disposing cancels deferred updates and detaches listeners', () => {
  const { element, pager, changes, timers, disconnected } = fixture();
  element.touch();
  element.move(250);
  assert.equal(timers.size, 1);
  pager.dispose();
  assert.equal(timers.size, 0);
  assert.equal(disconnected(), true);
  element.move(900);
  element.end();
  assert.deepEqual(changes, [1]);
});

test('the strip scrolling itself during layout keeps the page until a finger moves it', () => {
  const { element, pager, changes, finish } = fixture();
  // WebKit re-snaps a strip that was laid out at 0 px wide to some page.
  element.move(800);
  assert.deepEqual(changes, []);
  assert.equal(element.scrollLeft, 0);
  element.end();
  finish();
  assert.equal(pager.index, 0);
  // After a real swipe settles, layout scrolls are ignored again.
  element.touch();
  element.move(400);
  element.end();
  assert.deepEqual(changes, [1]);
  element.move(1200);
  assert.equal(element.scrollLeft, 400);
  assert.deepEqual(changes, [1]);
  pager.dispose();
});
