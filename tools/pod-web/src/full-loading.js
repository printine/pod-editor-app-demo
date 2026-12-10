// Align the SDK's own animation to the native preparation phase and acknowledge
// its first painted loading/UI frame. Data readiness alone precedes canvas UI.
export function connectFullLoading({ root, startedAt, onPainted,
  now = Date.now, frame = requestAnimationFrame, cancelFrame = cancelAnimationFrame,
  observe = callback => new MutationObserver(callback) }) {
  let disposed = false, scheduled = false, first, second;
  const observer = observe(check);
  function check() {
    if (disposed || scheduled) return;
    const images = [...root.querySelectorAll('.printine-designer .animate-step-3')];
    if (images.length === 3) {
      const elapsed = Number.isFinite(startedAt) ? Math.max(0, now() - startedAt) % 2400 / 1000 : 0;
      images.forEach((image, index) => { image.style.animationDelay = `${index * .8 - elapsed}s`; });
    } else if (!root.querySelector('.printine-designer .design-overlay')) return;
    scheduled = true;
    first = frame(() => { second = frame(() => {
      if (disposed) return;
      scheduled = false;
      if (!root.querySelector('.printine-designer')) { check(); return; }
      disposed = true;
      observer.disconnect();
      onPainted();
    }); });
  }
  observer.observe(root, { childList: true, subtree: true });
  check();
  return () => { disposed = true; observer.disconnect(); cancelFrame(first); cancelFrame(second); };
}
