// Pieces shared by the two dashboards (contracts, invoices).
import { useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { Button } from './ui.jsx';
import Icon from './Icon.jsx';
import { KIND_LABEL, MONTHS, daysBetween, fmtCompact, isoToJ, periodLabel } from '../utils.js';

/** The two dashboards; both live at «/», the query tells them apart. */
export const DASHBOARDS = [
  { view: 'contracts', to: '/', icon: 'dashboard', label: 'داشبورد قراردادها' },
  { view: 'invoices', to: '/?view=invoices', icon: 'trend', label: 'داشبورد فاکتورها' },
];
export const dashboardView = (search) => (new URLSearchParams(search).get('view') === 'invoices' ? 'invoices' : 'contracts');

export function shiftPeriod(key, n) {
  const [y, m] = key.split('-').map(Number);
  const idx = y * 12 + m - 1 + n;
  return `${Math.floor(idx / 12)}-${String((idx % 12) + 1).padStart(2, '0')}`;
}

export const cur = () => window.__currency || 'تومان';
export const monthName = (key) => MONTHS[Number(key.split('-')[1]) - 1];

// keeps a number such as S-0002 from mixing with the digits around it in right-to-left text
const isolate = (text) => `\u2068${text}\u2069`;

/** «آبان و آذر», or «۲ فاکتور» when the list mixes contract months and other invoices. */
function billedFor(list, year) {
  const names = list.map((i) => {
    if (!i.period_key) return null;
    const [y] = i.period_key.split('-').map(Number);
    return y === year ? monthName(i.period_key) : `${monthName(i.period_key)} ${y}`;
  });
  if (names.every(Boolean)) {
    if (names.length > 3) return `بابت ${names.length} ماه (از ${names[0]})`;
    return `بابت ${names.length === 1 ? names[0] : `${names.slice(0, -1).join('، ')} و ${names[names.length - 1]}`}`;
  }
  if (list.length === 1) return `${KIND_LABEL[list[0].kind]} ${isolate(list[0].number || '')}`;
  return `${list.length} فاکتور`;
}

const dueIn = (d) => (d === 0 ? 'سررسید امروز' : d > 0 ? `${d} روز تا سررسید` : `${-d} روز از سررسید گذشته`);

/** Group open invoices by company; the group is as urgent as its oldest due date. */
function byParty(list) {
  const groups = new Map();
  for (const i of list) {
    const due = i.due_date || i.date;
    const g = groups.get(i.party_id) || { party_id: i.party_id, name: i.party_name, sum: 0, list: [], due, first: i };
    g.sum += i.remaining;
    g.list.push(i);
    if (due < g.due) g.due = due;
    if (i.date < g.first.date || (i.date === g.first.date && i.id < g.first.id)) g.first = i;
    groups.set(i.party_id, g);
  }
  return [...groups.values()];
}

// Receipts and supplier payments are linked to the oldest open invoice of the group,
// so the money stays on the dashboard's side (contracts or buying/selling).

/** Late customers. receiverOf(partyId) names who usually collects from that company. */
export function receiveJobs(overdue, today, receiverOf) {
  const year = isoToJ(today).jy;
  return byParty(overdue).map((g) => ({
    key: `in-${g.party_id}`, due: g.due, tone: 'bad', tag: 'معوق', title: g.name, to: `/parties/${g.party_id}`, amount: g.sum,
    sub: `${billedFor(g.list, year)} · ${daysBetween(g.due, today)} روز تاخیر`,
    pay: { direction: 'in', partyId: g.party_id, amount: g.sum, invoiceId: g.first.id, partnerId: receiverOf?.(g.party_id) },
  }));
}

/** Supplier bills due within 30 days. */
export function payJobs(payables, today) {
  return byParty(payables.filter((p) => p.due_date && daysBetween(today, p.due_date) <= 30)).map((g) => {
    const d = daysBetween(today, g.due);
    return {
      key: `out-${g.party_id}`, due: g.due, tone: d < 0 ? 'bad' : 'out', tag: d < 0 ? 'معوق' : 'پرداخت', title: g.name, to: `/parties/${g.party_id}`, amount: g.sum,
      sub: `پرداخت خرید · ${dueIn(d)}`,
      pay: { direction: 'out', partyId: g.party_id, amount: g.sum, invoiceId: g.first.id },
    };
  });
}

/** Cheques due within 14 days. */
export function chequeJobs(cheques, today) {
  return cheques.filter((c) => c.cheque_due_date && daysBetween(today, c.cheque_due_date) <= 14).map((c) => {
    const d = daysBetween(today, c.cheque_due_date);
    return {
      key: `cheque-${c.id}`, due: c.cheque_due_date, tone: d < 0 ? 'warn' : 'info', tag: 'چک', title: `چک ${c.party_name}`, to: `/parties/${c.party_id}`, amount: c.amount,
      sub: `${c.direction === 'in' ? 'دریافتی' : 'پرداختی'}${c.cheque_bank ? ` · ${c.cheque_bank.trim().startsWith('بانک') ? '' : 'بانک '}${c.cheque_bank}` : ''} · ${dueIn(d)}`,
      action: { label: 'وضعیت چک', path: '/cheques' },
    };
  });
}

/** Quotes the customer accepted that still have no invoice. */
export function quoteJobs(quotes) {
  return quotes.filter((q) => q.state === 'accepted').map((q) => ({
    key: `quote-${q.id}`, due: q.date, tone: 'info', tag: 'تأیید شده', title: q.party_name, to: `/quotes/${q.id}`, amount: q.total,
    sub: `پیش‌فاکتور ${isolate(q.number || '')} تأیید شده و هنوز فاکتور نشده`,
    action: { label: 'صدور فاکتور', path: `/quotes/${q.id}` },
  }));
}

export const sortJobs = (jobs) => [...jobs].sort((a, b) => (a.due < b.due ? -1 : a.due > b.due ? 1 : 0));

const JOBS_SHOWN = 6;

export function JobList({ jobs, empty, onPay }) {
  const [all, setAll] = useState(false);
  const nav = useNavigate();
  const shown = all ? jobs : jobs.slice(0, JOBS_SHOWN);
  return (
    <section aria-label="کارهای امروز">
      <div className="dash-head">
        <h2>کارهای امروز{jobs.length > 0 && <span className="count">{jobs.length}</span>}</h2>
        <span className="muted small">به ترتیب فوریت</span>
      </div>
      {jobs.length ? (
        <ul className="jobs">
          {shown.map((j) => (
            <li key={j.key} className={`job ${j.tone}`}>
              <span className="tag">{j.tag}</span>
              <div className="job-main"><a href={j.to} onClick={(e) => { e.preventDefault(); nav(j.to); }}>{j.title}</a><span>{j.sub}</span></div>
              <b className="job-amt">{fmtCompact(j.amount)}</b>
              {j.action
                ? <Button size="sm" variant="soft" onClick={() => nav(j.action.path)}>{j.action.label}</Button>
                : <Button size="sm" variant={j.pay.direction === 'in' ? 'peach' : 'soft'} onClick={() => onPay(j.pay)}>{j.pay.direction === 'in' ? 'ثبت دریافت' : 'ثبت پرداخت'}</Button>}
            </li>
          ))}
        </ul>
      ) : (
        <div className="card all-clear"><div className="dash-empty"><Icon name="check" size={20} /><span>{empty}</span></div></div>
      )}
      {jobs.length > JOBS_SHOWN && (
        <button className="link-btn job-more" onClick={() => setAll(!all)}>{all ? 'نمایش کمتر' : `نمایش همه (${jobs.length})`}</button>
      )}
    </section>
  );
}

export function Ring({ pct }) {
  const r = 62;
  const c = 2 * Math.PI * r;
  return (
    <svg className="ring" viewBox="0 0 156 156" role="img" aria-label={pct === null ? 'موردی نیست' : `${pct} درصد وصول شده`}>
      <circle className="track" cx="78" cy="78" r={r} />
      {pct > 0 && <circle className="fill" cx="78" cy="78" r={r} strokeDasharray={`${(c * pct) / 100} ${c}`} transform="rotate(-90 78 78)" />}
      <text className="pct" x="78" y="82" textAnchor="middle">{pct === null ? '—' : `${pct}٪`}</text>
      <text className="cap" x="78" y="104" textAnchor="middle">وصول شده</text>
    </svg>
  );
}

export function PeriodSwitch({ period, setPeriod, current }) {
  return (
    <div className="period-switch">
      <button className="icon-btn" onClick={() => setPeriod(shiftPeriod(period, -1))} aria-label="ماه قبل"><Icon name="chevronR" size={17} /></button>
      <span>{periodLabel(period)}</span>
      <button className="icon-btn" onClick={() => setPeriod(shiftPeriod(period, 1))} aria-label="ماه بعد"><Icon name="chevronL" size={17} /></button>
      {period !== current && <button className="link-btn" onClick={() => setPeriod(current)}>ماه جاری</button>}
    </div>
  );
}
