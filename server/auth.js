import crypto from 'node:crypto';
import { db, getSetting } from './db.js';

const COOKIE = 'ff_session';
const MAX_AGE = 30 * 24 * 3600 * 1000;

export function hashPassword(pw) {
  const salt = crypto.randomBytes(16).toString('hex');
  const hash = crypto.scryptSync(pw, salt, 64).toString('hex');
  return `${salt}:${hash}`;
}
export function verifyPassword(pw, stored) {
  const [salt, hash] = stored.split(':');
  const test = crypto.scryptSync(pw, salt, 64);
  return crypto.timingSafeEqual(test, Buffer.from(hash, 'hex'));
}

const sign = (data) => crypto.createHmac('sha256', getSetting('secret')).update(data).digest('base64url');

/** Sets the session cookie (web) and returns the same token for the mobile app (Authorization: Bearer). */
export function issue(res, userId) {
  const payload = Buffer.from(JSON.stringify({ uid: userId, exp: Date.now() + MAX_AGE })).toString('base64url');
  const token = `${payload}.${sign(payload)}`;
  res.cookie(COOKIE, token, {
    httpOnly: true, sameSite: 'lax', maxAge: MAX_AGE,
    secure: process.env.COOKIE_SECURE === 'true',
  });
  return token;
}
export function clear(res) { res.clearCookie(COOKIE); }

export function currentUser(req) {
  const auth = req.headers.authorization || '';
  const tok = auth.startsWith('Bearer ') ? auth.slice(7).trim() : req.cookies?.[COOKIE];
  if (!tok) return null;
  const [payload, sig] = tok.split('.');
  if (!payload || !sig) return null;
  const expected = sign(payload);
  if (sig.length !== expected.length || !crypto.timingSafeEqual(Buffer.from(sig), Buffer.from(expected))) return null;
  try {
    const { uid, exp } = JSON.parse(Buffer.from(payload, 'base64url').toString());
    if (exp < Date.now()) return null;
    return db.prepare('SELECT id, username FROM users WHERE id = ?').get(uid) || null;
  } catch { return null; }
}

export function requireAuth(req, res, next) {
  const u = currentUser(req);
  if (!u) return res.status(401).json({ error: 'ابتدا وارد شوید' });
  req.user = u;
  next();
}

// tiny in-memory brute force protection
const attempts = new Map();
export function loginThrottle(req, res, next) {
  const key = req.ip;
  const now = Date.now();
  const a = (attempts.get(key) || []).filter((t) => now - t < 15 * 60 * 1000);
  if (a.length >= 10) return res.status(429).json({ error: 'تعداد تلاش‌ها زیاد است؛ ۱۵ دقیقه دیگر امتحان کنید' });
  a.push(now);
  attempts.set(key, a);
  next();
}
export function resetThrottle(req) { attempts.delete(req.ip); }
