import { toJalaali, toGregorian, jalaaliMonthLength } from 'jalaali-js';

const pad = (n) => String(n).padStart(2, '0');

/** 'YYYY-MM-DD' (gregorian) -> {jy, jm, jd} */
export function isoToJ(iso) {
  const [y, m, d] = iso.split('-').map(Number);
  return toJalaali(y, m, d);
}

/** jalali -> 'YYYY-MM-DD' gregorian */
export function jToIso(jy, jm, jd) {
  const { gy, gm, gd } = toGregorian(jy, jm, jd);
  return `${gy}-${pad(gm)}-${pad(gd)}`;
}

export function todayIso() {
  const d = new Date();
  // use Tehran time for "today"
  const s = d.toLocaleString('en-CA', { timeZone: 'Asia/Tehran', year: 'numeric', month: '2-digit', day: '2-digit' });
  return s.slice(0, 10);
}

/** add n jalali months to (jy, jm) */
export function addJMonths(jy, jm, n) {
  const idx = jy * 12 + (jm - 1) + n;
  return { jy: Math.floor(idx / 12), jm: (idx % 12) + 1 };
}

/** clamp the day to the month length */
export function jDate(jy, jm, day) {
  return jToIso(jy, jm, Math.min(day, jaliMonthLen(jy, jm)));
}

export function jaliMonthLen(jy, jm) {
  return jalaaliMonthLength(jy, jm);
}

export const periodKey = (jy, jm) => `${jy}-${pad(jm)}`;

/** first and last gregorian iso date of a jalali month */
export function jMonthRange(jy, jm) {
  return { from: jToIso(jy, jm, 1), to: jToIso(jy, jm, jalaaliMonthLength(jy, jm)) };
}
