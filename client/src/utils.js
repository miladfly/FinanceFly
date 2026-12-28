import { toJalaali, toGregorian, jalaaliMonthLength } from 'jalaali-js';

export const MONTHS = ['فروردین', 'اردیبهشت', 'خرداد', 'تیر', 'مرداد', 'شهریور', 'مهر', 'آبان', 'آذر', 'دی', 'بهمن', 'اسفند'];
export const WEEKDAYS = ['ش', 'ی', 'د', 'س', 'چ', 'پ', 'ج'];
const pad = (n) => String(n).padStart(2, '0');

export function isoToJ(iso) {
  if (!iso) return null;
  const [y, m, d] = iso.split('-').map(Number);
  return toJalaali(y, m, d);
}
export function jToIso(jy, jm, jd) {
  const { gy, gm, gd } = toGregorian(jy, jm, jd);
  return `${gy}-${pad(gm)}-${pad(gd)}`;
}
export const monthLen = jalaaliMonthLength;

export function todayIso() {
  return new Date().toLocaleString('en-CA', { timeZone: 'Asia/Tehran', year: 'numeric', month: '2-digit', day: '2-digit' }).slice(0, 10);
}
export function addDays(iso, n) {
  const d = new Date(`${iso}T12:00:00Z`);
  d.setUTCDate(d.getUTCDate() + n);
  return d.toISOString().slice(0, 10);
}
export function daysBetween(a, b) {
  return Math.round((new Date(`${b}T12:00:00Z`) - new Date(`${a}T12:00:00Z`)) / 86400000);
}

/** 1405/09/01 */
export function fmtDate(iso) {
  const j = isoToJ(iso);
  if (!j) return '—';
  return `${j.jy}/${pad(j.jm)}/${pad(j.jd)}`;
}
/** ۱ آذر ۱۴۰۵ */
export function fmtDateLong(iso) {
  const j = isoToJ(iso);
  if (!j) return '—';
  return `${j.jd} ${MONTHS[j.jm - 1]} ${j.jy}`;
}
export function weekdayName(iso) {
  const names = ['یکشنبه', 'دوشنبه', 'سه‌شنبه', 'چهارشنبه', 'پنجشنبه', 'جمعه', 'شنبه'];
  return names[new Date(`${iso}T12:00:00Z`).getUTCDay()];
}
export function periodLabel(key) {
  const [y, m] = key.split('-').map(Number);
  return `${MONTHS[m - 1]} ${y}`;
}
export function addJMonths(jy, jm, n) {
  const idx = jy * 12 + jm - 1 + n;
  return { jy: Math.floor(idx / 12), jm: (idx % 12) + 1 };
}
/** The months a contract bill pays for: «آبان», or «مهر تا آذر» for longer periods. */
export function workMonths(key, interval = 1, thisYear) {
  const [jy, jm] = key.split('-').map(Number);
  const name = (x) => (x.jy === thisYear ? MONTHS[x.jm - 1] : `${MONTHS[x.jm - 1]} ${x.jy}`);
  const last = addJMonths(jy, jm, interval - 1);
  return interval > 1 ? `${name({ jy, jm })} تا ${name(last)}` : name({ jy, jm });
}
/** Same rule as the server (generator.js): work period `k` of a contract and the day it is billed. */
export function contractBill(start, billingDay, interval, k = 0) {
  const s = isoToJ(start);
  const work = addJMonths(s.jy, s.jm, k * interval);
  const pay = addJMonths(work.jy, work.jm, interval);
  return {
    period_key: `${work.jy}-${pad(work.jm)}`,
    from: jToIso(work.jy, work.jm, Math.min(s.jd, monthLen(work.jy, work.jm))),
    date: jToIso(pay.jy, pay.jm, Math.min(billingDay, monthLen(pay.jy, pay.jm))),
  };
}

export function fmtMoney(n) {
  if (n === null || n === undefined || Number.isNaN(n)) return '—';
  return Math.round(n).toLocaleString('en-US');
}
/** compact: 12.5 م (million) */
export function fmtCompact(n) {
  const a = Math.abs(n);
  if (a >= 1e9) return `${+(n / 1e9).toFixed(1)} میلیارد`;
  if (a >= 1e6) return `${+(n / 1e6).toFixed(1)} میلیون`;
  if (a >= 1e3) return `${+(n / 1e3).toFixed(0)} هزار`;
  return String(Math.round(n));
}

/** convert persian/arabic digits to latin and strip separators */
export function parseNumber(s) {
  if (typeof s === 'number') return s;
  const latin = String(s || '').replace(/[۰-۹]/g, (d) => '۰۱۲۳۴۵۶۷۸۹'.indexOf(d)).replace(/[٠-٩]/g, (d) => '٠١٢٣٤٥٦٧٨٩'.indexOf(d));
  const clean = latin.replace(/[^\d.-]/g, '');
  return clean === '' || clean === '-' ? 0 : Number(clean);
}

/** words for a toman amount, e.g. "۱۲ میلیون و ۵۰۰ هزار" */
export function moneyWords(n) {
  n = Math.round(Math.abs(n));
  if (!n) return '';
  const parts = [];
  const units = [[1e9, 'میلیارد'], [1e6, 'میلیون'], [1e3, 'هزار']];
  for (const [v, w] of units) {
    if (n >= v) { parts.push(`${Math.floor(n / v).toLocaleString('en-US')} ${w}`); n %= v; }
  }
  if (n) parts.push(n.toLocaleString('en-US'));
  return parts.join(' و ');
}

export const KIND_LABEL = { sale: 'فروش', purchase: 'خرید', service: 'قرارداد' };
export const PARTY_KIND = { customer: 'مشتری', supplier: 'تامین‌کننده', both: 'مشتری و تامین‌کننده' };
export const METHOD_LABEL = { transfer: 'کارت به کارت / انتقال', cash: 'نقدی', card: 'واریز به حساب', pos: 'کارتخوان', cheque: 'چک', other: 'سایر' };
export const STATUS = {
  paid: { label: 'تسویه شده', tone: 'green' },
  partial: { label: 'پرداخت ناقص', tone: 'blue' },
  unpaid: { label: 'پرداخت نشده', tone: 'gray' },
  overdue: { label: 'معوق', tone: 'red' },
  overdue_partial: { label: 'معوق (ناقص)', tone: 'red' },
  cancelled: { label: 'لغو شده', tone: 'gray' },
  upcoming: { label: 'هنوز سررسید نشده', tone: 'amber' },
};
export const QUOTE_STATE = {
  draft: { label: 'پیش‌نویس', tone: 'gray' },
  sent: { label: 'ارسال شده', tone: 'blue' },
  accepted: { label: 'تأیید مشتری', tone: 'green' },
  rejected: { label: 'رد شده', tone: 'red' },
  expired: { label: 'منقضی', tone: 'amber' },
  converted: { label: 'تبدیل به فاکتور', tone: 'violet' },
};
export const CHEQUE_STATUS = { pending: { label: 'در انتظار وصول', tone: 'amber' }, cleared: { label: 'وصول شد', tone: 'green' }, bounced: { label: 'برگشتی', tone: 'red' } };

export function exportCsv(filename, columns, rows) {
  const esc = (v) => `"${String(v ?? '').replace(/"/g, '""')}"`;
  const csv = [columns.map((c) => esc(c.label)).join(','), ...rows.map((r) => columns.map((c) => esc(c.value(r))).join(','))].join('\n');
  const blob = new Blob(['\ufeff' + csv], { type: 'text/csv;charset=utf-8' });
  const file = typeof File !== 'undefined' ? new File([blob], filename, { type: 'text/csv' }) : null;
  if (window.Capacitor?.isNativePlatform?.() && file && navigator.canShare?.({ files: [file] })) {
    navigator.share({ files: [file], title: filename }).catch(() => {});
    return;
  }
  const a = document.createElement('a');
  a.href = URL.createObjectURL(blob);
  a.download = filename;
  a.click();
  URL.revokeObjectURL(a.href);
}
