import test from 'node:test';
import assert from 'node:assert/strict';

const events = [];
globalThis.location = new URL('http://127.0.0.1:3020/session/full-editor.html');
globalThis.window = { addEventListener() {}, Printine: {
  postMessage(raw) { events.push(JSON.parse(raw)); },
} };
const { adapters } = await import('../src/library.js');
const file = new File(['LOCAL_IMAGE_BYTES'], 'photo.png', { type: 'image/png' });
const ok = () => Response.json({ id: 'photo', url: 'http://127.0.0.1:3020/session/resource/photo' });

test('the SDK upload Promise stays pending through the real binary request', async () => {
  events.length = 0;
  let finish;
  let requests = 0;
  globalThis.fetch = async (url, options) => {
    requests++;
    assert.equal(url.pathname, '/session/upload');
    assert.equal(options.method, 'POST');
    assert.equal(options.body, file);
    return new Promise(resolve => { finish = resolve; });
  };
  let completed = false;
  const result = adapters.uploadImage({ file }).then(value => { completed = true; return value; });
  await Promise.resolve();
  assert.equal(completed, false);
  assert.deepEqual(events.map(event => event.payload), [{ active: true }]);
  finish(ok());
  assert.equal((await result).id, 'photo');
  assert.equal(requests, 1);
  assert.deepEqual(events.map(event => event.payload), [{ active: true }, { active: false }]);
});

test('failed upload clears busy state, reports its failure and permits retry', async () => {
  events.length = 0;
  globalThis.fetch = async () => Response.json({ error: 'network' }, { status: 502 });
  await assert.rejects(adapters.uploadImage({ file }), /network/);
  assert.deepEqual(events.map(event => [event.type, event.payload]), [
    ['editor.uploading', { active: true }], ['editor.error', { code: 'network' }],
    ['editor.uploading', { active: false }],
  ]);
  globalThis.fetch = async () => ok();
  await adapters.uploadImage({ file });
  assert.equal(events.at(-1).payload.active, false);
});

test('overlapping SDK uploads keep native busy until both requests settle', async () => {
  events.length = 0;
  const pending = [];
  globalThis.fetch = () => new Promise(resolve => pending.push(resolve));
  const first = adapters.uploadImage({ file }), second = adapters.uploadImage({ file });
  pending[0](ok()); await first;
  assert.equal(events.at(-1).payload.active, true);
  pending[1](ok()); await second;
  assert.equal(events.at(-1).payload.active, false);
});
