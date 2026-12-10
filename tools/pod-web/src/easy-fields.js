// The store validates saved customConfig against the frozen approved document.
// Keep group geometry and non-editable properties verbatim when updating fields.
export const record = value => value !== null && typeof value === 'object' && !Array.isArray(value);
export function designData(value) {
  if (!record(value)) throw new Error('invalidResponse');
  return Object.fromEntries(Object.entries(value).map(([id, raw]) => {
    if (!record(raw)) throw new Error('invalidResponse');
    const state = !Array.isArray(raw.objects) && typeof raw.object === 'string'
      ? { ...raw, ...JSON.parse(raw.object) } : raw;
    if (!Array.isArray(state.objects)) throw new Error('invalidResponse');
    const result = { ...state }; delete result.object;
    return [id, result];
  }));
}
export function objects(nodes) {
  return Array.isArray(nodes) ? nodes.filter(record).flatMap(node => [node, ...objects(node.objects)]) : [];
}
export function fields(data) {
  const result = [], synced = new Set();
  for (const [area, state] of Object.entries(data)) for (const object of objects(state.objects)) {
    const config = object.customConfig;
    if (typeof object.id !== 'string' || !record(config)) continue;
    const type = object.type === 'image' ? 'image' : String(object.type).toLowerCase().includes('text') ? 'text' : null;
    if (!type || config.syncKey && synced.has(String(config.syncKey))) continue;
    if (config.syncKey) synced.add(String(config.syncKey));
    const options = Array.isArray(config.options) ? config.options.filter(record) : [];
    const choices = type === 'text'
      ? [...new Set([object.text, ...options.map(option => option.value)].filter(value => typeof value === 'string'))]
        .map(value => ({ label: value, value }))
      : options.map((option, index) => ({ label: String(option.label || option.name || index + 1), value: option.value, ...option }));
    const fonts = config.enableOptionalFont === true && Array.isArray(config.optionalFontList)
      ? config.optionalFontList.flatMap(font => (font.files || []).map(file => ({
        label: `${font.family} ${file.weight || ''} ${file.style || ''}`.trim(),
        patch: { fontFamily: font.family, fontWeight: file.weight, fontStyle: file.style, fontPath: file.url || '' },
      }))) : [];
    result.push({ id: object.id, area, type, label: String(config.name || object.name || 'Personalize'),
      description: String(config.description || ''), hint: String(config.hintText || ''),
      fontFamily: String(object.fontFamily || ''), fontWeight: object.fontWeight ?? 400,
      fontStyle: object.fontStyle || 'normal', fontPath: object.fontPath || '',
      fill: typeof object.fill === 'string' ? object.fill : '#000000',
      showCount: Number(config.maxCount) > 0,
      value: type === 'text' ? String(object.text || '') : String(object.src || ''),
      maxLength: Number(config.maxCount) > 0 ? Math.max(1, Math.floor(Math.min(500, Number(config.maxCount)))) : 500,
      choices: options.length ? choices : [], fonts, color: config.enableColor === true || object.sourceType === 'svg',
      moveable: config.moveable === true, config, object });
  }
  if (result.length > 100 || new Set(result.map(field => field.id)).size !== result.length) throw new Error('invalidResponse');
  return result;
}
export function patch(data, field, changes) {
  const apply = (nodes, area) => nodes.map(node => {
    if (!record(node)) return node;
    const match = area === field.area && node.id === field.id ||
      field.config.syncKey && node.customConfig?.syncKey === field.config.syncKey;
    return match ? { ...node, ...changes }
      : Array.isArray(node.objects) ? { ...node, objects: apply(node.objects, area) } : node;
  });
  return Object.fromEntries(Object.entries(data).map(([area, state]) => [area, { ...state, objects: apply(state.objects, area) }]));
}
export function imagePatch(object, src, width, height) {
  const boxWidth = Number(object.width) * Math.abs(Number(object.scaleX ?? 1));
  const boxHeight = Number(object.height) * Math.abs(Number(object.scaleY ?? 1));
  if (![width, height, boxWidth, boxHeight].every(n => Number.isFinite(n) && n > 0)) throw new Error('invalidResponse');
  const scale = Math.max(boxWidth / width, boxHeight / height);
  return { src, originSrc: src, fullSizeSrc: src, width: boxWidth / scale, height: boxHeight / scale,
    scaleX: scale * Math.sign(Number(object.scaleX ?? 1)), scaleY: scale * Math.sign(Number(object.scaleY ?? 1)),
    cropX: (width - boxWidth / scale) / 2, cropY: (height - boxHeight / scale) / 2 };
}

// Background rules of the approved design (`background_customized`): whether
// shoppers may change it, preset colors, and whether any color is allowed.
export function backgroundRules(value) {
  const config = record(value) ? value : {};
  const presets = Array.isArray(config.colors)
    ? config.colors.filter(color => typeof color === 'string' && /^#[0-9a-f]{6}$/i.test(color)) : [];
  const free = config.palette === true;
  return { enabled: config.enable === true && (free || presets.length > 0), free, presets };
}
// The background color shown now: the first area with a color.
export function backgroundColor(data) {
  const state = Object.values(data).find(item => typeof item.color === 'string' && item.color);
  return state ? state.color : '';
}
export const withBackground = (data, color) =>
  Object.fromEntries(Object.entries(data).map(([area, state]) => [area, { ...state, color }]));
// PrintineSemiInteractEditor returns the whole area after a move. Copy back only
// the transform of objects allowed to move, converting from its workspace size to ours.
export function mergeMovement(previous, moved) {
  const before = record(previous.workspaceMetadata) ? previous.workspaceMetadata : null;
  const after = record(moved.workspaceMetadata) ? moved.workspaceMetadata : null;
  const ratio = before && after
    ? Math.min(Number(after.width) / Number(before.width), Number(after.height) / Number(before.height)) : 1;
  const convert = before && after && Number.isFinite(ratio) && ratio > 0;
  const incoming = new Map(objects(moved.objects).map(object => [object.id, object]));
  const keys = ['left', 'top', 'scaleX', 'scaleY', 'angle', 'flipX', 'flipY', 'skewX', 'skewY'];
  const apply = nodes => nodes.map(node => {
    if (!record(node)) return node;
    const next = incoming.get(node.id);
    if (!next || !record(node.customConfig) || node.customConfig.moveable !== true)
      return Array.isArray(node.objects) ? { ...node, objects: apply(node.objects) } : node;
    const result = { ...node };
    for (const key of keys) if (next[key] !== undefined) result[key] = next[key];
    if (convert) {
      result.left = Number(before.centerX) + (Number(result.left) - Number(after.centerX)) / ratio;
      result.top = Number(before.centerY) + (Number(result.top) - Number(after.centerY)) / ratio;
      result.scaleX = Number(result.scaleX) / ratio;
      result.scaleY = Number(result.scaleY) / ratio;
    }
    return result;
  });
  return { ...previous, objects: apply(Array.isArray(previous.objects) ? previous.objects : []) };
}
