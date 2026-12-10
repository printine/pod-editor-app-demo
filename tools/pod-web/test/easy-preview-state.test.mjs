import test from 'node:test';
import assert from 'node:assert/strict';
import { EasyPreviewState } from '../src/easy-preview-state.js';
import { previewRenders, previewSources, loadingBackground } from '../src/easy-preview-views.js';

const image = text => new Blob([text.padEnd(40, '.')], { type: 'image/png' });

test('initial browsing reuses approved photographs without enabling composition', () => {
  const state = new EasyPreviewState(['front', 'back'], { originals: [
    { viewId: 'back', previewUrl: '/approved-back' },
    { viewId: 'front', previewUrl: '/approved-front' },
    { viewId: 'foreign', previewUrl: '/wrong-product' },
  ] });
  assert.deepEqual(state.snapshot(), { version: 0, viewId: 'front', url: '/approved-front' });
  assert.equal(state.needsComposition(0), false);
  state.select(1);
  assert.deepEqual(state.snapshot(), { version: 0, viewId: 'back', url: '/approved-back' });
  assert.equal(state.needsComposition(0), false);
  assert.equal(state.cache.size, 0);
  assert.equal(state.originals.has('foreign'), false);
});

test('an unedited view without an approved photograph is composed', () => {
  const state = new EasyPreviewState(['front', 'back'], { originals: [
    { viewId: 'back', previewUrl: '/approved-back' },
  ] });
  assert.equal(state.needsComposition(0), true);
  state.capture(state.renderKey, image('rendered front'));
  assert.equal(state.needsComposition(0), false);
  assert.equal(state.snapshot().viewId, 'front');
  state.select(1);
  assert.equal(state.needsComposition(0), false, 'the approved back photo is still used');
  state.dispose();
});

test('edits immediately require composition once applied; originals never satisfy a new revision', () => {
  const state = new EasyPreviewState(['front', 'back'], { originals: [
    { viewId: 'front', previewUrl: '/approved-front' },
  ] });
  state.beginEdit(1);
  assert.equal(state.snapshot(), null);
  assert.equal(state.needsComposition(0), false, 'wait only for the actual field update');
  assert.equal(state.needsComposition(1), true, 'no debounce timer or further activation');
  state.capture(state.renderKey, image('updated front'));
  assert.equal(state.needsComposition(1), false);
  state.select(1);
  assert.equal(state.needsComposition(1), true);
  assert.equal(state.snapshot().viewId, 'front', 'pending view keeps the valid same-revision save Blob');
  state.beginEdit(2);
  assert.equal(state.snapshot(), null);
  assert.equal(state.needsComposition(1), false);
  assert.equal(state.needsComposition(2), true);
  state.dispose();
});

test('a missing view photo cannot be paired with another view ID for saving', () => {
  const state = new EasyPreviewState(['front', 'back'], { originals: [
    { viewId: 'front', previewUrl: '/approved-front' },
  ] });
  state.select(1);
  assert.equal(state.original(), null);
  assert.equal(state.snapshot().viewId, 'front');
});

test('loading uses the SDK cached background, but hides supplier art for material-aware renders', () => {
  const render = { render_areas: [{ name: 'bg', design: 0, image: '/bg' }, { design: 1 }] };
  assert.equal(loadingBackground(render, {}, { '/bg': 'blob:cached' }), 'blob:cached');
  assert.equal(loadingBackground(render, { defaultPrintColor: '#ffffff' }, { '/bg': 'blob:cached' }), undefined);
  assert.equal(loadingBackground({ ...render, defaultPrintColor: null }, { defaultPrintColor: '#ffffff' }, { '/bg': 'blob:cached' }), 'blob:cached');
  assert.equal(loadingBackground({ ...render, render_areas: [...render.render_areas, { design: 1, defaultPrintColor: '#000000' }] }, {}, { '/bg': 'blob:cached' }), undefined);
});

test('browsing pending views keeps a saveable Blob paired with its completed view', async () => {
  const state = new EasyPreviewState(['front', 'back', 'side']);
  const front = image('front');
  state.capture(state.renderKey, front);
  state.select(1);
  state.select(2);
  assert.equal(state.version, 0);
  const saved = state.snapshot();
  assert.equal(saved.viewId, 'front');
  assert.equal(saved.blob, front);
  assert.equal(saved.version, 0);
  assert.equal((await saved.blob.text()).startsWith('front'), true);
  const side = image('side');
  state.capture(state.renderKey, side);
  assert.equal(state.snapshot().viewId, 'side');
  assert.equal(state.snapshot().blob, side);
});

test('editing invalidates every previous view until the new document renders', () => {
  const state = new EasyPreviewState(['front', 'back']);
  const oldKey = state.renderKey;
  state.capture(oldKey, image('old design'));
  state.select(1);
  state.beginEdit(1);
  assert.equal(state.snapshot(), null);
  assert.equal(state.capture(oldKey, image('late old render')), false);
  assert.equal(state.snapshot(), null);
  state.capture(state.renderKey, image('edited back'));
  assert.equal(state.snapshot().version, 1);
  assert.equal(state.snapshot().viewId, 'back');
});

test('out-of-order view completions cannot replace the current completed preview', () => {
  const state = new EasyPreviewState(['front', 'back']);
  const firstKey = state.renderKey;
  state.select(1);
  const back = image('back');
  state.capture(state.renderKey, back);
  assert.equal(state.capture(firstKey, image('late front')), false);
  assert.equal(state.snapshot().blob, back);
  assert.equal(state.snapshot().viewId, 'back');
});

test('multiple pending edits reject intermediate renders, even for the same view', () => {
  const state = new EasyPreviewState(['front']);
  state.beginEdit(1);
  const intermediate = state.renderKey;
  state.beginEdit(2);
  assert.equal(state.capture(intermediate, image('intermediate document')), false);
  assert.equal(state.snapshot(), null);
  assert.equal(state.capture(state.renderKey, image('latest document')), true);
  assert.equal(state.snapshot().version, 2);
});

test('rapid return to an already rendered view reuses its URL and matching save data', () => {
  const state = new EasyPreviewState(['front', 'back', 'side']);
  const front = image('front');
  state.capture(state.renderKey, front);
  const frontUrl = state.cached().url;
  state.select(1);
  state.capture(state.renderKey, image('back'));
  state.select(2);
  assert.equal(state.cached(), null);
  state.select(0);
  assert.equal(state.cached().url, frontUrl);
  assert.equal(state.snapshot().blob, front);
  assert.equal(state.snapshot().viewId, 'front');
  state.dispose();
});

test('editing revokes all cached URLs and cannot display a previous revision', () => {
  const revoked = [];
  const state = new EasyPreviewState(['front', 'back'], {
    createUrl: () => `blob:test-${revoked.length}`, revokeUrl: url => revoked.push(url),
  });
  state.capture(state.renderKey, image('front'));
  state.select(1);
  state.capture(state.renderKey, image('back'));
  state.beginEdit(1);
  assert.equal(revoked.length, 2);
  assert.equal(state.bytes, 0);
  assert.equal(state.cached(), null);
  state.select(0);
  assert.equal(state.cached(), null);
  assert.equal(state.snapshot(), null);
  state.dispose();
  assert.equal(revoked.length, 2);
});

test('LRU cache stays within its memory budget and releases URLs on eviction and disposal', () => {
  const revoked = [];
  let nextUrl = 0;
  const state = new EasyPreviewState(['front', 'back', 'side'], {
    maxBytes: 80, maxEntries: 2,
    createUrl: () => `blob:test-${nextUrl++}`, revokeUrl: url => revoked.push(url),
  });
  state.capture(state.renderKey, image('front'));
  state.select(1);
  state.capture(state.renderKey, image('back'));
  state.select(0); // front is now the most recently used view.
  state.select(2);
  state.capture(state.renderKey, image('side'));
  assert.deepEqual(revoked, ['blob:test-1']);
  assert.equal(state.bytes, 80);
  state.select(1);
  assert.equal(state.cached(), null);
  assert.equal(state.capture(state.renderKey, image('x'.repeat(81))), true);
  assert.equal(state.cached(), null);
  assert.equal(state.bytes, 80);
  assert.equal(state.snapshot().viewId, 'back');
  state.dispose();
  assert.equal(new Set(revoked).size, 3);
  assert.equal(state.bytes, 0);
});

test('invalid selection leaves the current display and save preview unchanged', () => {
  const state = new EasyPreviewState(['front']);
  state.capture(state.renderKey, image('front'));
  const url = state.cached().url;
  for (const index of [-1, 1, 0.5, '0', null]) assert.equal(state.select(index), false);
  assert.equal(state.cached().url, url);
  assert.equal(state.snapshot().viewId, 'front');
  state.dispose();
});

test('view order follows native thumbnails even when base-plate order differs', () => {
  const front = { id: 'front-render', render_areas: [{ image: '/front' }, { image: '/shared' }] };
  const back = { id: 'back-render', render_areas: [{ image: '/back' }, { image: '/shared' }] };
  const context = { previewViews: [{ viewId: 'back', renderId: back.id }, { viewId: 'front', renderId: front.id }],
    basePlate: { renders: [front, back] } };
  assert.deepEqual(previewRenders(context), [back, front]);
  assert.deepEqual(previewSources(previewRenders(context)), ['/back', '/shared', '/front']);
  assert.throws(() => previewRenders({ ...context, basePlate: { renders: [] } }), /invalidResponse/);
});
