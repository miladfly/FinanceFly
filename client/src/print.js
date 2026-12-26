import { useEffect } from 'react';
import { postNative, swiftApp } from './api.js';

// A4 at 96 CSS px per inch: 210 x 297 mm = 794 x 1123 px. 8 mm margin = 30 px.
export const A4_W = 794;
export const A4_H = 1123;
const MARGIN = 30;

const esc = (s) => String(s).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));

/**
 * Runs inside the print document as window.__fitInvoice(). Shrinks the invoice step by step
 * (down to 70%) so it fits on one A4 page. If it still does not fit, it is left at full size
 * and printed over several pages. Resolves to true for a single page.
 */
const FIT_FN = `
window.__fitInvoice = async function () {
  try { await document.fonts.ready; } catch (e) {}
  await Promise.all(Array.from(document.images).map(function (img) {
    return img.complete ? null : new Promise(function (r) { img.onload = img.onerror = r; });
  }));
  var inv = document.querySelector('.inv');
  var sheet = document.querySelector('.print-sheet');
  if (!inv || !sheet) return true;
  var page = ${A4_H}, MIN = 0.7, z = 1;
  var height = function () { return sheet.getBoundingClientRect().height; };
  inv.style.zoom = '';
  document.documentElement.classList.remove('multi-page');
  for (var k = 0; k < 10 && height() > page; k++) {
    var avail = page - 2 * ${MARGIN};
    var inner = height() - 2 * ${MARGIN};
    z = Math.max(MIN, Math.floor(z * (avail / inner) * 0.995 * 1000) / 1000);
    inv.style.zoom = String(z);
    if (z === MIN) break;
  }
  if (height() <= page) return true;
  inv.style.zoom = '';
  document.documentElement.classList.add('multi-page');
  return false;
};
`;

/** A standalone A4 document holding only the invoice, with the app's styles. */
export function invoicePrintHtml(el, title) {
  const origin = window.location.origin;
  const styles = [...document.querySelectorAll('link[rel="stylesheet"], style')]
    .map((n) => (n.tagName === 'LINK' ? `<link rel="stylesheet" href="${new URL(n.getAttribute('href'), origin).href}">` : n.outerHTML))
    .join('\n');
  return `<!DOCTYPE html>
<html lang="fa" dir="rtl" data-theme="light">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=${A4_W}">
<title>${esc(title)}</title>
<base href="${origin}/">
${styles}
<style>
  @page { size: A4; margin: 0; }
  html, body { margin: 0 !important; padding: 0 !important; background: #fff !important; min-height: 0 !important; }
  body { width: ${A4_W}px; }
  .print-sheet { box-sizing: border-box; width: ${A4_W}px; padding: ${MARGIN}px; }
  .print-sheet .inv { margin: 0 !important; box-shadow: none !important; max-width: none !important; width: 100% !important; }
  * { -webkit-print-color-adjust: exact !important; print-color-adjust: exact !important; }
  @media print {
    @page { size: A4; margin: ${Math.round(MARGIN / 3.78)}mm; }
    body, .print-sheet { width: auto; padding: 0; }
    .inv-table thead { display: table-header-group; }
    .inv-table tr, .inv-meta, .inv-parties, .inv-bottom, .inv-signs { break-inside: avoid; }
  }
</style>
<script>${FIT_FN}</script>
</head>
<body><div class="print-sheet">${el.outerHTML}</div></body>
</html>`;
}

const isIOSBrowser = () => /iPad|iPhone|iPod/.test(navigator.userAgent) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);

/**
 * Safari on iPhone can only print the page itself, so the fit is measured ahead of time (on load,
 * in a hidden A4 frame) and applied through --print-zoom by the page's print styles.
 */
export function usePrintFit(ready) {
  useEffect(() => {
    if (!ready || swiftApp() || !isIOSBrowser()) return undefined;
    let frame;
    const timer = setTimeout(() => {
      const el = document.querySelector('.inv');
      if (!el) return;
      frame = document.createElement('iframe');
      frame.setAttribute('aria-hidden', 'true');
      Object.assign(frame.style, { position: 'fixed', left: '-10000px', top: '0', width: `${A4_W}px`, height: `${A4_H}px`, border: '0' });
      document.body.appendChild(frame);
      frame.onload = async () => {
        const win = frame.contentWindow;
        try { await win.__fitInvoice(); } catch { /* keep 1 */ }
        const multi = win.document.documentElement.classList.contains('multi-page');
        const zoom = multi ? '1' : (win.document.querySelector('.inv')?.style.zoom || '1');
        document.documentElement.style.setProperty('--print-zoom', zoom);
        frame.remove();
        frame = null;
      };
      frame.srcdoc = invoicePrintHtml(el, document.title);
    }, 700);
    return () => { clearTimeout(timer); frame?.remove(); document.documentElement.style.removeProperty('--print-zoom'); };
  }, [ready]);
}

/** Print the invoice on exactly one A4 page (app, desktop browsers; Safari on iPhone falls back to the page's print CSS). */
export function printInvoice(title) {
  const el = document.querySelector('.inv');
  if (!el) return;
  const html = invoicePrintHtml(el, title);

  if (swiftApp()) { postNative({ action: 'printHTML', html, title }); return; }

  if (isIOSBrowser()) {
    const old = document.title;
    document.title = title;
    window.print();
    setTimeout(() => { document.title = old; }, 500);
    return;
  }

  const frame = document.createElement('iframe');
  frame.setAttribute('aria-hidden', 'true');
  Object.assign(frame.style, { position: 'fixed', left: '-10000px', top: '0', width: `${A4_W}px`, height: `${A4_H}px`, border: '0' });
  document.body.appendChild(frame);
  const cleanup = () => setTimeout(() => frame.remove(), 1000);
  frame.onload = async () => {
    const win = frame.contentWindow;
    try { await win.__fitInvoice(); } catch { /* print as is */ }
    win.addEventListener('afterprint', cleanup);
    win.focus();
    win.print();
    setTimeout(cleanup, 60000);
  };
  frame.srcdoc = html;
}
