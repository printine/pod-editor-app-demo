// Native thumbnails and the renderer use previewViews order, joined by ID.
export function previewRenders(context) {
  return context.previewViews.map(item => {
    const render = context.basePlate.renders.find(render => render.id === item.renderId);
    if (!render) throw new Error('invalidResponse');
    return render;
  });
}

export function previewSources(renders) {
  return [...new Set(renders.flatMap(render => render.render_areas.map(area => area.image))
    .filter(source => typeof source === 'string' && source))];
}

export function loadingBackground(render, basePlate, assetUrls) {
  const inherited = render.defaultPrintColor !== undefined ? render.defaultPrintColor : basePlate.defaultPrintColor;
  const material = render.render_areas.some(area => {
    const color = area.defaultPrintColor !== undefined ? area.defaultPrintColor : inherited;
    return area.design === 1 && typeof color === 'string' && /^#[0-9a-f]{6}$/i.test(color);
  });
  const source = render.render_areas.find(area => area.name === 'bg' || area.design === 0)?.image;
  return !material && source ? assetUrls[source] : undefined;
}
