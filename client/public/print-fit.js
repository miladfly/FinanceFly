// window.__fitInvoice(): shrinks the invoice (down to 70%) to fit one A4 page; see client/src/print.js
window.__fitInvoice = async function () {
  try { await document.fonts.ready; } catch (e) {}
  await Promise.all(Array.from(document.images).map(function (img) {
    return img.complete ? null : new Promise(function (r) { img.onload = img.onerror = r; });
  }));
  var inv = document.querySelector('.inv');
  var sheet = document.querySelector('.print-sheet');
  if (!inv || !sheet) return true;
  var page = 1123, MIN = 0.7, z = 1;
  var height = function () { return sheet.getBoundingClientRect().height; };
  inv.style.zoom = '';
  document.documentElement.classList.remove('multi-page');
  for (var k = 0; k < 10 && height() > page; k++) {
    var avail = page - 2 * 30;
    var inner = height() - 2 * 30;
    z = Math.max(MIN, Math.floor(z * (avail / inner) * 0.995 * 1000) / 1000);
    inv.style.zoom = String(z);
    if (z === MIN) break;
  }
  if (height() <= page) return true;
  inv.style.zoom = '';
  document.documentElement.classList.add('multi-page');
  return false;
};
