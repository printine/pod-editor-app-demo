// Browsing changes the requested render, never the design's save readiness.
// Keep save data paired with its actual view and revision. Display URLs belong
// to this host, since the SDK revokes its own URL on the next composition.
export class EasyPreviewState {
  constructor(viewIds, { maxBytes = 16 * 1024 * 1024, maxEntries = 4,
    originals = [],
    createUrl = blob => URL.createObjectURL(blob), revokeUrl = url => URL.revokeObjectURL(url) } = {}) {
    this.viewIds = viewIds;
    this.version = 0;
    this.index = 0;
    this.completed = null;
    this.cache = new Map();
    this.bytes = 0;
    this.maxBytes = maxBytes;
    this.maxEntries = maxEntries;
    this.createUrl = createUrl;
    this.revokeUrl = revokeUrl;
    this.originals = new Map(originals.filter(image => viewIds.includes(image.viewId) &&
      typeof image.previewUrl === 'string' && image.previewUrl).map(image => [image.viewId, image.previewUrl]));
  }
  get renderKey() { return JSON.stringify([this.version, this.index]); }
  get edited() { return this.version > 0; }
  original(index = this.index) {
    const viewId = this.viewIds[index], url = this.originals.get(viewId);
    return url ? { version: 0, viewId, url } : null;
  }
  originalSnapshot() {
    if (this.edited) return null;
    return this.original() || this.viewIds.map((_, index) => this.original(index)).find(Boolean) || null;
  }
  // An unedited view shows its approved photo when the host supplied one;
  // otherwise the design is rendered, as it is after an edit.
  needsComposition(appliedVersion) {
    return (this.edited || !this.original()) && appliedVersion === this.version && !this.cached();
  }
  beginEdit(version) {
    if (!Number.isInteger(version) || version <= this.version) return false;
    this.version = version;
    this.completed = null;
    this.clear();
    return true;
  }
  select(index) {
    if (!Number.isInteger(index) || index < 0 || index >= this.viewIds.length) return false;
    this.index = index;
    const cached = this.cached();
    if (cached) this.completed = cached;
    return true;
  }
  capture(renderKey, blob) {
    const viewId = this.viewIds[this.index];
    if (renderKey !== this.renderKey || typeof viewId !== 'string' || !viewId || !(blob instanceof Blob)) return false;
    this.completed = { version: this.version, viewId, blob };
    this.remove(this.index);
    if (blob.size <= this.maxBytes && this.maxEntries > 0) {
      const entry = { ...this.completed, url: this.createUrl(blob) };
      this.cache.set(this.index, entry);
      this.bytes += blob.size;
      while (this.bytes > this.maxBytes || this.cache.size > this.maxEntries)
        this.remove(this.cache.keys().next().value);
    }
    return true;
  }
  cached() {
    const entry = this.cache.get(this.index);
    if (entry) {
      this.cache.delete(this.index);
      this.cache.set(this.index, entry);
    }
    return entry ?? null;
  }
  peek(index) { return this.cache.get(index) ?? null; }
  remove(index) {
    const entry = this.cache.get(index);
    if (!entry) return;
    this.revokeUrl(entry.url);
    this.bytes -= entry.blob.size;
    this.cache.delete(index);
  }
  clear() { for (const index of this.cache.keys()) this.remove(index); }
  dispose() { this.clear(); this.completed = null; this.originals.clear(); }
  snapshot() { return this.completed?.version === this.version ? this.completed : this.originalSnapshot(); }
}
