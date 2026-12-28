// In the browser the API lives on the same site (/api).
// In the iOS app (Capacitor) the user enters the server address once; it is kept on the device.
export const isNative = () => !!window.Capacitor?.isNativePlatform?.();

const SERVER_KEY = 'ff-server';
const TOKEN_KEY = 'ff-token';

export function getServer() { return isNative() ? localStorage.getItem(SERVER_KEY) || '' : ''; }
export function normalizeServer(url) {
  let u = String(url || '').trim().replace(/[۰-۹]/g, (d) => '۰۱۲۳۴۵۶۷۸۹'.indexOf(d));
  if (!u) return '';
  if (!/^https?:\/\//i.test(u)) u = `https://${u}`;
  return u.replace(/\/+$/, '').replace(/\/api$/i, '');
}
export function setServer(url) { localStorage.setItem(SERVER_KEY, normalizeServer(url)); }
export function clearServer() { localStorage.removeItem(SERVER_KEY); localStorage.removeItem(TOKEN_KEY); }
export function setToken(t) { if (isNative()) { if (t) localStorage.setItem(TOKEN_KEY, t); else localStorage.removeItem(TOKEN_KEY); } }
const getToken = () => (isNative() ? localStorage.getItem(TOKEN_KEY) : null);

/** Absolute URL of an API path (for downloads/links). */
export const apiUrl = (u) => `${getServer()}/api${u}`;

/** Checks that a server address answers like a FinanceFly server. */
export async function probeServer(url) {
  const base = normalizeServer(url);
  const ctrl = new AbortController();
  const t = setTimeout(() => ctrl.abort(), 8000);
  try {
    const r = await fetch(`${base}/api/auth/status`, { signal: ctrl.signal });
    const d = await r.json();
    if (!('needsSetup' in d)) throw new Error();
    return d;
  } catch {
    throw new Error('سرور پاسخ نداد. آدرس، اینترنت و روشن بودن سرور را بررسی کنید.');
  } finally { clearTimeout(t); }
}

async function request(method, url, body) {
  const headers = {};
  if (body) headers['Content-Type'] = 'application/json';
  const tok = getToken();
  if (tok) headers.Authorization = `Bearer ${tok}`;
  let res;
  try {
    res = await fetch(apiUrl(url), { method, headers, body: body ? JSON.stringify(body) : undefined, credentials: isNative() ? 'omit' : 'same-origin' });
  } catch {
    throw new Error('اتصال به سرور برقرار نشد');
  }
  let data = null;
  try { data = await res.json(); } catch { /* empty */ }
  if (res.status === 401 && !url.startsWith('/auth')) { window.dispatchEvent(new Event('ff-unauthorized')); }
  if (!res.ok) throw new Error(data?.error || 'خطا در ارتباط با سرور');
  if (data?.token) setToken(data.token);
  return data;
}
export const api = {
  get: (u) => request('GET', u),
  post: (u, b) => request('POST', u, b || {}),
  put: (u, b) => request('PUT', u, b),
  patch: (u, b) => request('PATCH', u, b),
  del: (u) => request('DELETE', u),
};

/** The Swift iOS app (ios-native) injects window.FinanceFlyNative into the page. */
export const swiftApp = () => typeof window !== 'undefined' && !!window.FinanceFlyNative;

/** Send a message to the Swift app (no-op in a normal browser). */
export const postNative = (msg) => {
  try {
    const ff = window.webkit?.messageHandlers?.ff;
    if (ff) ff.postMessage(msg);
    else window.FinanceFlyNative?.post?.(JSON.stringify(msg)); // the Android app, before its page script is in
  } catch { /* not in the app */ }
};
/** The Android app (android-native): same bridge, its user agent says which one. */
export const androidApp = () => swiftApp() && /FinanceFlyAndroid/.test(navigator.userAgent);
/** Functions the Swift app can call: window.FinanceFlyApp.navigate('/x'), .quick('in'), ... */
export const exposeToNative = (fns) => { window.FinanceFlyApp = { ...(window.FinanceFlyApp || {}), ...fns }; };
if (swiftApp()) document.documentElement.classList.add('swift-app');
