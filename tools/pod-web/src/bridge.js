const sessionId = location.pathname.split('/')[1];
export const endpoint = path => new URL(path, new URL('./', location.href));
export function emit(type, payload = {}, editVersion = 0) {
  window.Printine?.postMessage(JSON.stringify({ schemaVersion: 1, sessionId, type, editVersion, payload }));
}
export async function request(path, options) {
  const response = await fetch(endpoint(path), { ...options, credentials: 'omit', cache: 'no-store' });
  const data = await response.json();
  if (!response.ok) throw new Error(data.error || 'network');
  return data;
}
export async function initialize(mode) {
  const data = await request('context');
  if (data.schemaVersion !== 1 || data.sdkVersion !== '0.1.19' || data.mode !== mode ||
      typeof data.variantId !== 'string' || !data.context) throw new Error('invalidResponse');
  return data;
}
export async function save(designData, preview, extra = {}, editVersion = 0) {
  if (!(preview instanceof Blob) || !['image/png', 'image/webp'].includes(preview.type) ||
      preview.size < 32 || preview.size > 5 * 1024 * 1024) throw new Error('unsupportedMedia');
  emit('editor.progress', { saving: true }, editVersion);
  try {
    const { id } = await request('preview', { method: 'POST', headers: { 'Content-Type': preview.type }, body: preview });
    await request('save', { method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ designData, previewId: id, editVersion, ...extra }) });
    emit('editor.saved', {}, editVersion);
  } finally { emit('editor.progress', { saving: false }, editVersion); }
}
export async function upload(file) {
  if (file.size > 10 * 1024 * 1024) throw new Error('payloadTooLarge');
  if (!['image/png', 'image/jpeg', 'image/webp'].includes(file.type)) throw new Error('unsupportedMedia');
  return request(`upload?filename=${encodeURIComponent(file.name)}`, {
    method: 'POST', headers: { 'Content-Type': file.type }, body: file });
}
export const fail = error => emit('editor.error', { code: error.message || 'unknown' });
window.addEventListener('unhandledrejection', event => { event.preventDefault(); fail(event.reason || {}); });
window.addEventListener('error', () => fail({ message: 'invalidResponse' }));
