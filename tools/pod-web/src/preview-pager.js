// The browser scrolls the actual image strip, so both pages follow the finger.
// CSS scroll snap owns momentum and settling; this only synchronizes selection.
export class PreviewPager {
  constructor(element, { count, onChange, reducedMotion = false,
    resizeObserver = globalThis.ResizeObserver,
    schedule = (callback, delay) => setTimeout(callback, delay),
    cancel = timer => clearTimeout(timer) }) {
    this.element = element;
    this.count = count;
    this.onChange = onChange;
    this.reducedMotion = reducedMotion;
    this.schedule = schedule;
    this.cancel = cancel;
    this.index = 0;
    this.target = null;
    this.timer = null;
    // Only a finger or select() may change the page. WebKit can scroll the
    // strip on its own while it is laid out (re-snapping to any page while
    // the strip is 0 px wide), and that must not pick a page.
    this.dragging = false;
    this.scroll = () => {
      if (this.target === null && !this.dragging) {
        this.realign();
        return;
      }
      if (this.target === null) this.commit(this.nearest());
      this.waitForSettle();
    };
    this.settle = () => {
      this.cancel(this.timer);
      this.timer = null;
      const moved = this.dragging || this.target !== null;
      this.target = null;
      this.dragging = false;
      if (moved) this.commit(this.nearest());
      else this.realign();
    };
    this.end = () => {
      // A new thumbnail tap can interrupt an earlier smooth scroll. Its late
      // scrollend must not replace the most recently requested destination.
      if (this.target !== null && this.nearest() !== this.target) return;
      this.settle();
    };
    this.interrupt = () => {
      this.dragging = true;
      this.target = null;
      this.cancel(this.timer);
      this.timer = null;
      this.commit(this.nearest());
    };
    element.addEventListener('scroll', this.scroll, { passive: true });
    element.addEventListener('scrollend', this.end);
    element.addEventListener('pointerdown', this.interrupt, { passive: true });
    element.addEventListener('touchstart', this.interrupt, { passive: true });
    this.observer = resizeObserver ? new resizeObserver(() => {
      this.target = null;
      element.scrollTo({ left: this.index * element.clientWidth, behavior: 'instant' });
    }) : null;
    this.observer?.observe(element);
  }
  nearest() {
    if (!this.element.clientWidth) return this.index;
    return Math.max(0, Math.min(this.count - 1,
      Math.round(this.element.scrollLeft / this.element.clientWidth)));
  }
  realign() {
    const left = this.index * this.element.clientWidth;
    if (this.element.clientWidth && Math.abs(this.element.scrollLeft - left) > 1)
      this.element.scrollTo({ left, behavior: 'instant' });
  }
  commit(index) {
    if (index === this.index) return;
    this.index = index;
    this.onChange(index);
  }
  select(index) {
    if (!Number.isInteger(index) || index < 0 || index >= this.count) return false;
    this.target = index;
    this.commit(index);
    this.element.scrollTo({ left: index * this.element.clientWidth,
      behavior: this.reducedMotion ? 'instant' : 'smooth' });
    this.waitForSettle();
    return true;
  }
  waitForSettle() {
    this.cancel(this.timer);
    // Also supports WebViews without the scrollend event.
    this.timer = this.schedule(this.settle, 160);
  }
  dispose() {
    this.cancel(this.timer);
    this.observer?.disconnect();
    this.element.removeEventListener('scroll', this.scroll);
    this.element.removeEventListener('scrollend', this.end);
    this.element.removeEventListener('pointerdown', this.interrupt);
    this.element.removeEventListener('touchstart', this.interrupt);
  }
}
