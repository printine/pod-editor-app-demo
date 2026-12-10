import React from 'react';

const COLORS = ['#FBBF24', '#A78BFA', '#34D399', '#60A5FA', '#F87171', '#FB923C'];

// Same loading artwork and timing as storefront-demo/EasyPreviewLoading.
export function EasyPreviewLoading({ image, label = 'Rendering preview' }) {
  return <div className="easy-custom-preview__loading" role="status" aria-label={label}>
    {image && <img className="easy-custom-preview__loading-image" src={image} alt="" aria-hidden="true" />}
    <div className="easy-custom-preview__loading-effects" aria-hidden="true">
      <div className="easy-custom-preview__loading-wand">
        {COLORS.map((color, index) => {
          const angle = index * Math.PI * 2 / COLORS.length;
          return <span key={color} className="easy-custom-preview__loading-particle" style={{
            width: index % 2 === 0 ? 7 : 5, height: index % 2 === 0 ? 7 : 5, backgroundColor: color,
            top: '50%', left: '50%', marginTop: Number((32 * Math.sin(angle)).toFixed(3)),
            marginLeft: Number((32 * Math.cos(angle)).toFixed(3)), animationDelay: `${index * .23}s`,
          }} />;
        })}
        <svg width="36" height="36" viewBox="0 0 24 24" fill="none" stroke="currentColor"
          strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" className="easy-custom-preview__loading-icon">
          <path d="M11.017 2.814a1 1 0 0 1 1.966 0l1.051 5.558a2 2 0 0 0 1.594 1.594l5.558 1.051a1 1 0 0 1 0 1.966l-5.558 1.051a2 2 0 0 0-1.594 1.594l-1.051 5.558a1 1 0 0 1-1.966 0l-1.051-5.558a2 2 0 0 0-1.594-1.594l-5.558-1.051a1 1 0 0 1 0-1.966l5.558-1.051a2 2 0 0 0 1.594-1.594z" />
          <path d="M20 2v4M22 4h-4" /><circle cx="4" cy="20" r="2" />
        </svg>
      </div>
    </div>
  </div>;
}

/*! @license Sparkles SVG: Lucide ISC License.
Copyright (c) for portions of Lucide are held by Cole Bemis 2013-2023 as part
of Feather (MIT). All other copyright (c) for Lucide are held by Lucide
Contributors 2025.
Permission to use, copy, modify, and/or distribute this software for any purpose
with or without fee is hereby granted, provided that the above copyright notice
and this permission notice appear in all copies.
THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES WITH
REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF MERCHANTABILITY
AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR ANY SPECIAL, DIRECT,
INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES WHATSOEVER RESULTING FROM LOSS
OF USE, DATA OR PROFITS, WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER
TORTIOUS ACTION, ARISING OUT OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF
THIS SOFTWARE. */
