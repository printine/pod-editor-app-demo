import React, { useCallback, useEffect, useLayoutEffect, useRef, useState } from 'react';
import { createRoot } from 'react-dom/client';
import { PrintineDesigner } from '@printine/pod-editor';
import { PrintineSemiRenderer } from '@printine/pod-editor/semi-renderer';
import '@printine/pod-editor/styles.css';
import { emit, initialize, save, fail } from './bridge.js';
import { adapters } from './library.js';
import { view } from './preview.js';
import { connectFullLoading } from './full-loading.js';
import './style.css';

function Editor({ initial }) {
  const { context, draft } = initial;
  const [capture, setCapture] = useState(null);
  const pending = useRef(null);
  const previewUrls = useRef([]);
  useLayoutEffect(() => connectFullLoading({
    root: document.getElementById('root'), startedAt: initial.loadingStartedAt,
    onPainted: () => emit('editor.loadingReady'),
  }), []);
  useEffect(() => () => {
    previewUrls.current.forEach(url => URL.revokeObjectURL(url));
    if (pending.current) { clearTimeout(pending.current.timer); pending.current.reject(new Error('cancelled')); }
  }, []);
  const capturePreview = useCallback((data, render = context.basePlate.renders[0]) => {
    return new Promise((resolve, reject) => {
      if (pending.current) return reject(new Error('conflict'));
      const timer = setTimeout(() => { pending.current = null; setCapture(null); reject(new Error('timeout')); }, 60000);
      pending.current = { resolve, reject, timer };
      setCapture({ data, render, key: crypto.randomUUID(), renderer: 'pixel-map' });
    });
  }, [context]);
  function complete(result) {
    if (!pending.current) return;
    clearTimeout(pending.current.timer);
    result instanceof Error ? pending.current.reject(result) : pending.current.resolve(result);
    pending.current = null; setCapture(null);
  }
  const onEvent = useCallback(event => {
    if (['ready', 'load-complete'].includes(event.name)) emit('editor.ready', { loadingHandoff: true });
  }, []);
  const onError = useCallback(fail, []);
  const onClose = useCallback(() => emit('editor.cancelled'), []);
  const onRenderPreview = useCallback(async input => {
    if (!input.design_data || typeof input.design_data !== 'object') throw new Error('invalidResponse');
    previewUrls.current.forEach(url => URL.revokeObjectURL(url)); previewUrls.current = [];
    const urls = [];
    for (const render of context.basePlate.renders) {
      const url = URL.createObjectURL(await capturePreview(input.design_data, render));
      urls.push(url); previewUrls.current.push(url);
    }
    return urls;
  }, [context, capturePreview]);
  return <><PrintineDesigner productId={initial.variantId} basePlate={context.basePlate}
    productInfo={context.productInfo} initialDesignData={draft.designReference?.design_data || {}}
    initialBackgroundCustomized={draft.designReference?.background_customized}
    assetBaseUrl={location.origin} adapters={adapters}
    locale={initial.locale} messages={{ design: {
      'Maximum upload file size: 20 MB': 'Maximum upload file size: 10 MB',
      'Image size must not exceed 20MB': 'Image size must not exceed 10MB',
      'This will close the editor and go back to the previous page. You can restore any unsaved changes the next time you return.':
        'This will close the editor. Changes that have not been saved will be lost.',
    } }}
    onEvent={onEvent} onError={onError} onClose={onClose} onRenderPreview={onRenderPreview}
    onSave={async input => {
      try {
        if (input.variant_id !== initial.variantId) throw new Error('conflict');
        const blob = input.previewBlob && input.previewBlob.size >= 32 && input.previewBlob.size <= 5 * 1024 * 1024 &&
          ['image/png', 'image/webp'].includes(input.previewBlob.type)
          ? input.previewBlob : await capturePreview(input.design_data);
        await save(input.design_data, blob, { backgroundCustomized: input.background_customized,
          isPartiallyCustomized: input.is_partially_customized });
      } catch (error) { emit('editor.error', { code: error.message, saveFailure: true }); throw error; }
    }} />
    {capture && <div className="capture"><PrintineSemiRenderer key={capture.key}
      render={view(capture.render)} designData={capture.data} colorMode="placement" style={{ width: '100%', height: '100%' }} renderer={capture.renderer}
      onRendered={({ blob }) => complete(blob)} onError={error => {
        if (capture.renderer === 'pixel-map') setCapture({ ...capture, renderer: 'pixi' });
        else complete(error);
      }} /></div>}
  </>;
}
initialize('full_custom').then(initial => createRoot(document.getElementById('root')).render(<Editor initial={initial} />)).catch(fail);

// Native gallery selection works consistently on iOS and Android. File bytes
// stay in the bounded resource channel, never in a JavaScript channel string.
let picker;
window.PrintineHost = {
  async picked(result) {
    if (!picker || picker.id !== result.requestId) return;
    const current = picker;
    try {
      if (result.cancelled) return;
      const response = await fetch(result.url);
      if (!response.ok) throw new Error('network');
      const file = new File([await response.blob()], result.name, { type: response.headers.get('content-type') });
      const transfer = new DataTransfer(); transfer.items.add(file);
      current.input.files = transfer.files;
      current.input.dispatchEvent(new Event('change', { bubbles: true }));
    } catch (error) { fail(error); }
    finally { if (picker === current) picker = null; }
  },
};
document.addEventListener('click', event => {
  if (!(event.target instanceof HTMLInputElement) || event.target.type !== 'file') return;
  event.preventDefault();
  if (picker) return;
  picker = { input: event.target, id: crypto.randomUUID() };
  emit('editor.pickImage', { requestId: picker.id });
}, true);
