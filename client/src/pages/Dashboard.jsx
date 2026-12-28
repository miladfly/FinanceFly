import { useState } from 'react';
import { Link, useNavigate } from 'react-router-dom';
import { useLookups } from '../App.jsx';
import { Button, Loading, useData } from '../components/ui.jsx';
import { PaymentModal, SettlementModal } from '../components/forms.jsx';
import BarChart from '../components/BarChart.jsx';
import Icon from '../components/Icon.jsx';
import { KIND_LABEL, MONTHS, daysBetween, fmtCompact, isoToJ, periodLabel, todayIso, workMonths } from '../utils.js';

function shiftPeriod(key, n) {
  const [y, m] = key.split('-').map(Number);
  const idx = y * 12 + m - 1 + n;
  return `${Math.floor(idx / 12)}-${String((idx % 12) + 1).padStart(2, '0')}`;
}

const cur = () => window.__currency || 'تومان';
const monthName = (key) => MONTHS[Number(key.split('-')[1]) - 1];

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
  if (list.length === 1) return `${KIND_LABEL[list[0].kind]} ${list[0].number || ''}`;
  return `${list.length} فاکتور`;
}

const dueIn = (d) => (d === 0 ? 'سررسید امروز' : d > 0 ? `${d} روز تا سررسید` : `${-d} روز از سررسید گذشته`);

/** Group open invoices by company; the group is as urgent as its oldest due date. */
function byParty(list) {
  const groups = new Map();
  for (const i of list) {
    const g = groups.get(i.party_id) || { party_id: i.party_id, name: i.party_name, sum: 0, list: [], due: i.due_date };
    g.sum += i.remaining;
    g.list.push(i);
    if (i.due_date < g.due) g.due = i.due_date;
    groups.set(i.party_id, g);
  }
  return [...groups.values()];
}

/** What needs doing today, most urgent first: late customers, supplier bills and cheques coming due. */
function jobsFrom(data) {
  const { today } = data;
  const year = isoToJ(today).jy;
  const soon = (date, days) => daysBetween(today, date) <= days;
  const jobs = [];
  for (const g of byParty(data.overdue)) {
    jobs.push({
      key: `in-${g.party_id}`, due: g.due, tone: 'bad', tag: 'معوق', title: g.name, to: `/parties/${g.party_id}`, amount: g.sum,
      sub: `${billedFor(g.list, year)} · ${daysBetween(g.due, today)} روز تاخیر`,
      pay: {
        direction: 'in', partyId: g.party_id, amount: g.sum, invoiceId: g.list.length === 1 ? g.list[0].id : undefined,
        partnerId: data.contract_month.find((c) => c.party_id === g.party_id)?.receiver_id,
      },
    });
  }
  for (const g of byParty(data.payables.filter((p) => p.due_date && soon(p.due_date, 30)))) {
    const d = daysBetween(today, g.due);
    jobs.push({
      key: `out-${g.party_id}`, due: g.due, tone: d < 0 ? 'bad' : 'out', tag: d < 0 ? 'معوق' : 'پرداخت', title: g.name, to: `/parties/${g.party_id}`, amount: g.sum,
      sub: `پرداخت خرید · ${dueIn(d)}`,
      pay: { direction: 'out', partyId: g.party_id, amount: g.sum, invoiceId: g.list.length === 1 ? g.list[0].id : undefined },
    });
  }
  for (const c of data.cheques.filter((x) => x.cheque_due_date && soon(x.cheque_due_date, 14))) {
    const d = daysBetween(today, c.cheque_due_date);
    jobs.push({
      key: `cheque-${c.id}`, due: c.cheque_due_date, tone: d < 0 ? 'warn' : 'info', tag: 'چک', title: `چک ${c.party_name}`, to: `/parties/${c.party_id}`, amount: c.amount,
      sub: `${c.direction === 'in' ? 'دریافتی' : 'پرداختی'}${c.cheque_bank ? ` · بانک ${c.cheque_bank}` : ''} · ${dueIn(d)}`,
      cheque: true,
    });
  }
  return jobs.sort((a, b) => (a.due < b.due ? -1 : a.due > b.due ? 1 : 0));
}

function Ring({ pct }) {
  const r = 62;
  const c = 2 * Math.PI * r;
  return (
    <svg className="ring" viewBox="0 0 156 156" role="img" aria-label={pct === null ? 'سررسیدی نیست' : `${pct} درصد وصول شده`}>
      <circle className="track" cx="78" cy="78" r={r} />
      {pct > 0 && <circle className="fill" cx="78" cy="78" r={r} strokeDasharray={`${(c * pct) / 100} ${c}`} transform="rotate(-90 78 78)" />}
      <text className="pct" x="78" y="82" textAnchor="middle">{pct === null ? '—' : `${pct}٪`}</text>
      <text className="cap" x="78" y="104" textAnchor="middle">وصول شده</text>
    </svg>
  );
}

const JOBS_SHOWN = 6;

export default function Dashboard() {
  const t = isoToJ(todayIso());
  const current = `${t.jy}-${String(t.jm).padStart(2, '0')}`;
  const [period, setPeriod] = useState(current);
  const [all, setAll] = useState(false);
  const { data, loading } = useData(`/dashboard?period=${period}`);
  const { partners } = useLookups();
  const [pay, setPay] = useState(null);
  const [settle, setSettle] = useState(null);
  const nav = useNavigate();
  if (!data) return <Loading />;

  const self = partners.find((p) => p.is_self);
  const year = Number(period.split('-')[0]);
  const month = monthName(period);
  const cm = data.contract_month;
  const total = cm.reduce((s, c) => s + c.total, 0);
  const got = cm.reduce((s, c) => s + Math.min(c.paid, c.total), 0);
  const pct = total ? Math.round((got / total) * 100) : null;
  const paid = cm.filter((c) => c.status === 'paid');
  const upcoming = cm.filter((c) => c.status === 'upcoming').length;
  const others = data.partners.filter((p) => !p.is_self);
  const jobs = jobsFrom(data);
  const shown = all ? jobs : jobs.slice(0, JOBS_SHOWN);

  return (
    <div className={`page dashboard ${loading ? 'is-loading' : ''}`}>
      <section className="hero" aria-label="خلاصه ماه">
        <div className="hero-main">
          <Ring pct={pct} />
          <div className="hero-text">
            <p className="hero-label">وصول قراردادها · {periodLabel(period)}</p>
            {total ? (
              <>
                <b className="hero-amount">{fmtCompact(got)} <small>{cur()}</small></b>
                <span className="hero-sub">{got >= total ? `از ${fmtCompact(total)} · همه دریافت شد` : `از ${fmtCompact(total)} · ${fmtCompact(total - got)} مانده`}</span>
              </>
            ) : (
              <>
                <span className="hero-sub">این ماه سررسید قراردادی ندارد.</span>
                <Link className="btn btn-peach btn-sm hero-cta" to="/contracts"><Icon name="plus" size={16} /><span>قرارداد جدید</span></Link>
              </>
            )}
            <div className="period-switch">
              <button className="icon-btn" onClick={() => setPeriod(shiftPeriod(period, -1))} aria-label="ماه قبل"><Icon name="chevronR" size={17} /></button>
              <span>{periodLabel(period)}</span>
              <button className="icon-btn" onClick={() => setPeriod(shiftPeriod(period, 1))} aria-label="ماه بعد"><Icon name="chevronL" size={17} /></button>
              {period !== current && <button className="link-btn" onClick={() => setPeriod(current)}>ماه جاری</button>}
            </div>
          </div>
        </div>
        <div className="hero-stats">
          <Link to="/parties?filter=debtor"><span>طلب کل</span><b>{fmtCompact(data.totals.receivable)}</b></Link>
          <Link to="/parties?filter=creditor"><span>بدهی به تامین‌کننده</span><b>{fmtCompact(data.totals.payable)}</b></Link>
          <Link to="/invoices?kind=sale"><span>سود فروش {month}</span><b>{fmtCompact(data.totals.month_profit)}</b></Link>
        </div>
      </section>

      <div className="dash-cols">
        <div className="dash-main">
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
                    <div className="job-main"><Link to={j.to}>{j.title}</Link><span>{j.sub}</span></div>
                    <b className="job-amt">{fmtCompact(j.amount)}</b>
                    {j.cheque
                      ? <Button size="sm" variant="soft" onClick={() => nav('/cheques')}>وضعیت چک</Button>
                      : <Button size="sm" variant={j.pay.direction === 'in' ? 'peach' : 'soft'} onClick={() => setPay(j.pay)}>{j.pay.direction === 'in' ? 'ثبت دریافت' : 'ثبت پرداخت'}</Button>}
                  </li>
                ))}
              </ul>
            ) : (
              <div className="card all-clear"><div className="dash-empty"><Icon name="check" size={20} /><span>کار فوری‌ای ندارید: نه طلب معوقی، نه چک یا پرداختی که سررسیدش نزدیک باشد.</span></div></div>
            )}
            {jobs.length > JOBS_SHOWN && (
              <button className="link-btn job-more" onClick={() => setAll(!all)}>{all ? 'نمایش کمتر' : `نمایش همه (${jobs.length})`}</button>
            )}
          </section>

          <section className="card">
            <div className="dash-head"><h2>دریافت و پرداخت</h2><Link className="link-btn" to="/payments">۶ ماه اخیر</Link></div>
            {data.chart.slice(-6).some((c) => c.in || c.out)
              ? <BarChart height={190} data={data.chart.slice(-6)} series={[{ key: 'in', label: 'دریافتی', color: '--series-1' }, { key: 'out', label: 'پرداختی', color: '--series-2' }]} />
              : <div className="dash-empty"><Icon name="wallet" size={18} /><span>در این ۶ ماه دریافت یا پرداختی ثبت نشده.</span></div>}
          </section>
        </div>

        <div className="dash-side">
          <section className="card">
            <div className="dash-head"><h2>{period === current ? 'پرداخت‌شده‌های این ماه' : `پرداخت‌شده‌های ${month}`}</h2></div>
            {paid.length ? (
              <ul className="plain-list">
                {paid.map((c) => (
                  <li key={c.contract_id}>
                    <span className="tick"><Icon name="check" size={14} /></span>
                    <div className="grow"><Link to={`/parties/${c.party_id}`}>{c.party_name}</Link><span>بابت {workMonths(c.period_key, c.interval_months, year)}</span></div>
                    <b>{fmtCompact(c.total)}</b>
                  </li>
                ))}
              </ul>
            ) : (
              <div className="dash-empty"><Icon name="clock" size={18} /><span>{cm.length ? 'هنوز هیچ سررسیدی از این ماه کامل دریافت نشده.' : 'سررسیدی در این ماه نیست.'}</span></div>
            )}
            {upcoming > 0 && <p className="muted small mt">{upcoming} قرارداد دیگر هنوز سررسید نشده. <Link className="link-btn" to="/contracts">دیدن</Link></p>}
          </section>

          <section className="card">
            <div className="dash-head"><h2>تسویه شرکا</h2><Link className="link-btn" to="/partners">جزئیات</Link></div>
            {others.length ? (
              <ul className="plain-list">
                {others.map((p) => (
                  <li key={p.id}>
                    <span className="avatar" style={{ background: p.color || '#4e576f' }}>{p.name.slice(0, 1)}</span>
                    <div className="grow"><strong>{p.name}</strong><span>{p.net < 0 ? 'طلب دارد' : p.net > 0 ? 'باید پرداخت کند' : 'تسویه است'}</span></div>
                    {p.net !== 0 && <b>{fmtCompact(Math.abs(p.net))}</b>}
                    {p.net !== 0 && self && (
                      <Button size="sm" variant="ghost" onClick={() => setSettle(p.net > 0 ? { from: p.id, to: self.id, amount: p.net } : { from: self.id, to: p.id, amount: -p.net })}>تسویه</Button>
                    )}
                  </li>
                ))}
              </ul>
            ) : (
              <div className="dash-empty"><Icon name="handshake" size={18} /><span>شریکی ثبت نشده. <Link className="link-btn" to="/partners">افزودن شریک</Link></span></div>
            )}
          </section>
        </div>
      </div>
      {pay && <PaymentModal {...pay} onClose={() => setPay(null)} />}
      {settle && <SettlementModal {...settle} onClose={() => setSettle(null)} />}
    </div>
  );
}
