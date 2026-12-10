// Only encode a display/order image. Original artwork and Fabric documents stay
// unchanged; no SDK mockup composition is required for an unedited product.
export async function originalPreviewBlob(url, { documentRef = document,
  createImage = () => new Image(), maximumBytes = 550000 } = {}) {
  let image = [...documentRef.images].find(image => (image.currentSrc || image.src) === url &&
    image.complete && image.naturalWidth > 0);
  if (!image) {
    image = createImage();
    image.crossOrigin = 'anonymous';
    image.src = url;
    await image.decode();
  }
  const canvas = documentRef.createElement('canvas');
  for (const maximum of [1200, 900, 640, 480, 320, 200]) {
    const scale = Math.min(1, maximum / Math.max(image.naturalWidth, image.naturalHeight));
    canvas.width = Math.max(1, Math.round(image.naturalWidth * scale));
    canvas.height = Math.max(1, Math.round(image.naturalHeight * scale));
    const ctx = canvas.getContext('2d');
    if (!ctx) throw new Error('invalidResponse');
    ctx.drawImage(image, 0, 0, canvas.width, canvas.height);
    const blob = await new Promise(resolve => canvas.toBlob(resolve, 'image/webp', .88));
    if (blob && ['image/webp', 'image/png'].includes(blob.type) && blob.size >= 32 && blob.size <= maximumBytes) return blob;
  }
  throw new Error('unsupportedMedia');
}
