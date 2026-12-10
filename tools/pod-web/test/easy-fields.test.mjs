import test from 'node:test';
import assert from 'node:assert/strict';
import { designData, fields, patch, imagePatch, mergeMovement, backgroundRules, backgroundColor,
  withBackground } from '../src/easy-fields.js';
test('saved Fabric strings and fixed transforms survive native field edits', () => {
  const before = designData({ front: { object: JSON.stringify({ objects: [
    { type: 'group', left: 42, objects: [{ id: 'name', type: 'i-text', text: '你好', angle: 13,
      customConfig: { maxCount: 20, syncKey: 'name' } }] },
  ] }) }, back: { objects: [{ id: 'other', type: 'text', text: '你好', customConfig: { syncKey: 'name' } }] } });
  const allowed = fields(before);
  assert.equal(allowed.length, 1);
  const changed = patch(before, allowed[0], { text: '世界 🌏' });
  assert.equal(changed.front.objects[0].left, 42);
  assert.equal(changed.front.objects[0].objects[0].angle, 13);
  assert.equal(changed.back.objects[0].text, '世界 🌏');
  assert.equal(before.back.objects[0].text, '你好');
});
test('explicit empty object arrays are authoritative, malformed states fail closed', () => {
  assert.deepEqual(designData({ front: { objects: [], object: '{"objects":[{"id":"hidden"}]}' } }).front.objects, []);
  assert.throws(() => designData({ front: [] }));
});
test('image replacement preserves the printed box and mirrored direction', () => {
  const result = imagePatch({ width: 100, height: 200, scaleX: -2, scaleY: 2 }, '/image', 800, 800);
  assert.equal(result.width * Math.abs(result.scaleX), 200);
  assert.equal(result.height * Math.abs(result.scaleY), 400);
  assert.equal(result.scaleX < 0, true);
  assert.equal(result.originSrc, '/image');
  assert.throws(() => imagePatch({}, '/image', 0, 0));
});

test('a move copies back only the transform of moveable objects, in the original workspace size', () => {
  const previous = {
    workspaceMetadata: { width: 1000, height: 1000, centerX: 500, centerY: 500 },
    objects: [
      { id: 'name', text: 'Ann', left: 500, top: 500, scaleX: 1, scaleY: 1, customConfig: { moveable: true } },
      { id: 'logo', left: 100, top: 100, customConfig: { moveable: false } },
      { id: 'group', objects: [{ id: 'inner', left: 1, customConfig: { moveable: true } }] },
    ],
  };
  const moved = {
    workspaceMetadata: { width: 500, height: 500, centerX: 250, centerY: 250 },
    objects: [
      { id: 'name', text: 'changed', left: 300, top: 200, scaleX: 1, scaleY: 1, angle: 15 },
      { id: 'logo', left: 0, top: 0 },
      { id: 'group', objects: [{ id: 'inner', left: 50 }] },
    ],
  };
  const result = mergeMovement(previous, moved);
  assert.deepEqual(result.objects[0], { id: 'name', text: 'Ann', left: 600, top: 400, scaleX: 2, scaleY: 2,
    angle: 15, customConfig: { moveable: true } });
  assert.equal(result.objects[1], previous.objects[1], 'fixed artwork never moves');
  assert.equal(result.objects[2].objects[0].left, 500 + (50 - 250) * 2, 'moveable children of groups move');
  assert.equal(result.workspaceMetadata, previous.workspaceMetadata);
});

test('background rules need presets or a free palette, and apply to every area', () => {
  assert.equal(backgroundRules({ enable: true, palette: false, colors: [] }).enabled, false);
  assert.deepEqual(backgroundRules({ enable: true, colors: ['#ff0000', 'red'] }),
    { enabled: true, free: false, presets: ['#ff0000'] });
  assert.equal(backgroundRules({ enable: false, palette: true }).enabled, false);
  const data = { a: { objects: [] }, b: { objects: [], color: '' } };
  assert.equal(backgroundColor(data), '');
  const colored = withBackground(data, '#00ff00');
  assert.deepEqual(Object.values(colored).map(state => state.color), ['#00ff00', '#00ff00']);
  assert.equal(backgroundColor(colored), '#00ff00');
});
