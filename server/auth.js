import crypto from 'node:crypto';
import { db, getSetting } from './db.js';

const COOKIE = 'ff_session';
const MAX_AGE = 30 * 24 * 3600 * 1000;
export const MIN_PASSWORD = 8;

export function hashPassword(pw) {
  const salt = crypto.randomBytes(16).toString('hex');
  const hash = crypto.scryptSync(pw, salt, 64).toString('hex');
  return `${salt}:${hash}`;
}
export function verifyPassword(pw, stored) {
  const [salt, hash] = String(stored || '').split(':');
  if (!salt || !hash) return false;
  const test = crypto.scryptSync(pw, salt, 64);
  const want = Buffer.from(hash, 'hex');
  return want.length === test.length && crypto.timingSafeEqual(test, want);
}
// compared against when the username does not exist, so a wrong name takes as long as a wrong password
const DUMMY_HASH = hashPassword(crypto.randomBytes(16).toString('hex'));
export function checkLogin(username, password) {
  const u = db.prepare('SELECT * FROM users WHERE username = ?').get(String(username || '').trim());
  const ok = verifyPassword(String(password || ''), u ? u.password_hash : DUMMY_HASH);
  return ok && u ? u : null;
}

const sign = (data) => crypto.createHmac('sha256', getSetting('secret')).update(data).digest('base64url');
const isHttps = (req) => process.env.COOKIE_SECURE === 'true' || req.secure;

/**
 * Sets the session cookie (web) and returns the same token for the mobile app (Authorization: Bearer).
 * The token carries the user's session version: changing the password or "sign out everywhere"
 * bumps it, which ends every older session at once.
 */
export function issue(req, res, userId) {
  const { session_version: sv = 0 } = db.prepare('SELECT session_version FROM users WHERE id = ?').get(userId) || {};
  const payload = Buffer.from(JSON.stringify({ uid: userId, sv, exp: Date.now() + MAX_AGE })).toString('base64url');
  const token = `${payload}.${sign(payload)}`;
  res.cookie(COOKIE, token, { httpOnly: true, sameSite: 'lax', maxAge: MAX_AGE, path: '/', secure: isHttps(req) });
  return token;
}
export function clear(req, res) { res.clearCookie(COOKIE, { httpOnly: true, sameSite: 'lax', path: '/', secure: isHttps(req) }); }

export function currentUser(req) {
  const auth = req.headers.authorization || '';
  const tok = auth.startsWith('Bearer ') ? auth.slice(7).trim() : req.cookies?.[COOKIE];
  if (!tok || tok.length > 1000) return null;
  const [payload, sig] = tok.split('.');
  if (!payload || !sig) return null;
  const expected = sign(payload);
  if (sig.length !== expected.length || !crypto.timingSafeEqual(Buffer.from(sig), Buffer.from(expected))) return null;
  try {
    const { uid, sv = 0, exp } = JSON.parse(Buffer.from(payload, 'base64url').toString());
    if (!(exp > Date.now())) return null;
    const u = db.prepare('SELECT id, username, session_version FROM users WHERE id = ?').get(uid);
    if (!u || u.session_version !== sv) return null;
    return { id: u.id, username: u.username };
  } catch { return null; }
}

export function requireAuth(req, res, next) {
  const u = currentUser(req);
  if (!u) return res.status(401).json({ error: 'ابتدا وارد شوید' });
  req.user = u;
  next();
}

/** Ends every session of the user (all browsers and phones). */
export function revokeSessions(userId) {
  db.prepare('UPDATE users SET session_version = session_version + 1 WHERE id = ?').run(userId);
}

// brute-force protection: per 15 minutes at most 10 failed logins from one IP, and 30 for one
// username from anywhere (higher, so someone guessing cannot easily lock the owner out)
const WINDOW = 15 * 60 * 1000;
const LIMITS = { ip: 10, user: 30 };
const fails = new Map();
const recent = (key, now) => (fails.get(key) || []).filter((t) => now - t < WINDOW);
const keysFor = (req) => [`ip:${req.ip}`, `user:${String(req.body?.username || '').trim().toLowerCase()}`];
export function loginThrottle(req, res, next) {
  const now = Date.now();
  if (keysFor(req).some((k) => recent(k, now).length >= LIMITS[k.split(':')[0]])) {
    res.setHeader('Retry-After', String(WINDOW / 1000));
    return res.status(429).json({ error: 'تعداد تلاش‌های ناموفق زیاد است؛ ۱۵ دقیقه دیگر امتحان کنید' });
  }
  next();
}
export function loginFailed(req) {
  const now = Date.now();
  for (const k of keysFor(req)) fails.set(k, [...recent(k, now), now]);
  if (fails.size > 10000) for (const [k] of fails) { if (!recent(k, now).length) fails.delete(k); }
}
export function loginSucceeded(req) { for (const k of keysFor(req)) fails.delete(k); }
