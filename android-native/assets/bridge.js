// Added by the Android app to every page it loads. window.FinanceFlyNative already exists (a Java object, so the
// web app knows it runs inside the app); this adds what the web app expects from the iPhone app as well.
(function () {
  var native = window.FinanceFlyNative;
  if (window.__ffAndroid || !native || !native.post) return;
  window.__ffAndroid = true;

  function post(msg) {
    try { native.post(JSON.stringify(msg)); } catch (e) {}
  }
  window.webkit = window.webkit || {};
  window.webkit.messageHandlers = window.webkit.messageHandlers || {};
  window.webkit.messageHandlers.ff = { postMessage: post };
  window.print = function () { post({ action: 'print', title: document.title || 'FinanceFly' }); };

  // keep the native bars in step with the page's light / dark theme
  function sendTheme() {
    var meta = document.querySelector('meta[name="theme-color"]');
    post({ action: 'theme', value: document.documentElement.getAttribute('data-theme') || 'light', bar: meta ? meta.getAttribute('content') : '' });
  }
  function watchTheme() {
    sendTheme();
    new MutationObserver(sendTheme).observe(document.documentElement, { attributes: true, attributeFilter: ['data-theme'] });
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', watchTheme);
  else watchTheme();

  // downloads: the WebView can't save blob: links (Excel export) or attachment links by itself
  var blobs = {};
  var createObjectURL = URL.createObjectURL;
  URL.createObjectURL = function (obj) {
    var url = createObjectURL.call(URL, obj);
    if (obj instanceof Blob) blobs[url] = obj;
    return url;
  };
  function mine(href) {
    return href.indexOf('blob:') === 0 || href.indexOf(location.origin + '/') === 0;
  }
  function save(href, name) {
    var file = blobs[href]
      ? Promise.resolve({ blob: blobs[href], name: name })
      : fetch(href, { credentials: 'same-origin' }).then(function (r) {
        if (!r.ok) throw new Error(r.status);
        var m = /filename\*?=(?:UTF-8'')?"?([^";]+)"?/i.exec(r.headers.get('content-disposition') || '');
        return r.blob().then(function (b) { return { blob: b, name: name || (m ? decodeURIComponent(m[1]) : '') }; });
      });
    file.then(function (f) {
      var reader = new FileReader();
      reader.onload = function () {
        native.saveFile(f.name || 'financefly', f.blob.type || 'application/octet-stream', String(reader.result).split(',')[1] || '');
      };
      reader.readAsDataURL(f.blob);
    }).catch(function () { post({ action: 'downloadFailed' }); });
  }
  function isDownload(a) {
    return !!a && a.hasAttribute('download') && !!a.href && mine(a.href);
  }
  var click = HTMLAnchorElement.prototype.click;
  HTMLAnchorElement.prototype.click = function () {
    // links that are not in the page never reach the listener below
    if (!this.isConnected && isDownload(this)) { save(this.href, this.getAttribute('download')); return undefined; }
    return click.call(this);
  };
  document.addEventListener('click', function (e) {
    var a = e.target && e.target.closest ? e.target.closest('a[download]') : null;
    if (isDownload(a)) { e.preventDefault(); save(a.href, a.getAttribute('download')); }
  }, true);
  window.__ffDownload = function (href) { if (mine(href)) save(href, ''); };

  // if the page was already up before this ran, its first messages went nowhere: send the state again
  if (document.querySelector('.shell')) {
    post({ action: 'route', path: location.pathname + location.search });
    fetch('/api/auth/status', { credentials: 'same-origin' })
      .then(function (r) { return r.json(); })
      .then(function (d) { if (d.user) post({ action: 'auth', loggedIn: true, username: d.user.username }); })
      .catch(function () {});
  } else if (document.querySelector('form.auth-card')) {
    post({ action: 'loginPage' });
  }
})();
