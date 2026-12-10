import test from 'node:test';
import assert from 'node:assert/strict';
import { originalPreviewBlob } from '../src/original-preview.js';

const blob = () => new Blob(['preview'.padEnd(40, '.')], { type: 'image/webp' });
function fixture(image, results = [blob()]) {
  const draws = [];
  const canvas = { width: 0, height: 0,
    getContext: () => ({ drawImage: (...args) => draws.push(args) }),
    toBlob: (callback, mime, quality) => { assert.equal(mime, 'image/webp'); assert.equal(quality, .88); callback(results.shift()); },
  };
  return { documentRef: { images: image ? [image] : [], createElement: () => canvas }, canvas, draws };
}

test('unedited checkout reuses decoded gallery pixels and only encodes a bounded order image', async () => {
  const image = { src: 'http://localhost/approved-front', complete: true, naturalWidth: 2400, naturalHeight: 1200 };
  const f = fixture(image);
  const result = await originalPreviewBlob(image.src, { documentRef: f.documentRef,
    createImage: () => { throw new Error('Existing gallery image must not download again'); } });
  assert.equal(result.type, 'image/webp');
  assert.equal(f.canvas.width, 1200);
  assert.equal(f.canvas.height, 600);
  assert.equal(f.draws[0][0], image);
});

test('saving before a lazy gallery image loads waits for decoding the actual selected URL', async () => {
  const f = fixture(null);
  let decoded = false;
  const image = { naturalWidth: 400, naturalHeight: 400, async decode() { decoded = true; } };
  await originalPreviewBlob('/approved-back', { documentRef: f.documentRef, createImage: () => image });
  assert.equal(decoded, true);
  assert.equal(image.crossOrigin, 'anonymous');
  assert.equal(image.src, '/approved-back');
  assert.equal(f.draws[0][0], image);
});

test('oversized encoding retries at lower resolution and errors if no bounded preview is available', async () => {
  const image = { src: '/photo', complete: true, naturalWidth: 2000, naturalHeight: 1000 };
  const f = fixture(image, [new Blob([new Uint8Array(551000)], { type: 'image/webp' }), blob()]);
  await originalPreviewBlob('/photo', { documentRef: f.documentRef });
  assert.equal(f.canvas.width, 900);
  assert.equal(f.canvas.height, 450);
  const failed = fixture(image, Array(6).fill(null));
  await assert.rejects(originalPreviewBlob('/photo', { documentRef: failed.documentRef }), /unsupportedMedia/);
});
