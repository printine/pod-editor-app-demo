import { BLEND_MODES_MAP } from '@printine/pod-editor/engine/constants';
export const view = render => ({ ...render, render_areas: render.render_areas.map(area => {
  const mode = area.texture_transform?.blendMode;
  return typeof mode === 'string' && Object.hasOwn(BLEND_MODES_MAP, mode)
    ? { ...area, texture_transform: { ...area.texture_transform, blendMode: BLEND_MODES_MAP[mode] } } : area;
}) });
