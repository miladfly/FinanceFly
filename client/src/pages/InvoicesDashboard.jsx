import { Link } from 'react-router-dom';
import { StatusBadge } from '../components/ui.jsx';
import BarChart from '../components/BarChart.jsx';
import Icon from '../components/Icon.jsx';
import { JobList, PeriodSwitch, Ring, chequeJobs, cur, monthName, payJobs, quoteJobs, receiveJobs, sortJobs } from '../components/dash.jsx';
import { KIND_LABEL, fmtCompact, fmtDate, periodLabel } from '../utils.js';

const LIST_SHOWN = 5;

function Balances({ title, rows, empty, sub }) {
  return (
    <section className="card">
      <div className="dash-head"><h2>{title}</h2>{rows.length > LIST_SHOWN && <Link className="link-btn" to="/parties">همه ({rows.length})</Link>}</div>
      {rows.length ? (
        <ul className="plain-list">
          {rows.slice(0, LIST_SHOWN).map((r) => (
            <li key={r.id}>
              <div className="grow"><Link to={`/parties/${r.id}`}>{r.name}</Link><span>{r.count} {sub}</span></div>
              <b>{fmtCompact(r.balance)}</b>
            </li>
          ))}
        </ul>
      ) : (
        <div className="dash-empty"><Icon name="check" size={18} /><span>{empty}</span></div>
      )}
    </section>
  );
}

/** Buying and selling only: sale and purchase invoices, debtors, creditors and quotes. */
export default function InvoicesDashboard({ data, period, setPeriod, current, onPay }) {
  const side = data.trade;
  const month = monthName(period);
  const pct = side.sales ? Math.round((side.collected / side.sales) * 100) : null;
  const chart = side.chart.slice(-6);
  const waiting = side.quotes.filter((q) => q.state !== 'accepted');
  const { opening } = data;
  const jobs = sortJobs([
    ...receiveJobs(side.overdue, data.today),
    ...payJobs(side.payables, data.today),
    ...chequeJobs(side.cheques, data.today),
    ...quoteJobs(side.quotes),
  ]);

  return (
    <>
      <section className="hero" aria-label="خلاصه فاکتورها">
        <div className="hero-main">
          <Ring pct={pct} />
          <div className="hero-text">
            <p className="hero-label">وصول فروش · {periodLabel(period)}</p>
            {side.sales ? (
              <>
                <b className="hero-amount">{fmtCompact(side.collected)} <small>{cur()}</small></b>
                <span className="hero-sub">{side.collected >= side.sales ? `از ${fmtCompact(side.sales)} · همه دریافت شد` : `از ${fmtCompact(side.sales)} · ${fmtCompact(side.sales - side.collected)} مانده`}</span>
              </>
            ) : (
              <>
                <span className="hero-sub">در این ماه فاکتور فروشی نیست.</span>
                <Link className="btn btn-peach btn-sm hero-cta" to="/invoices/new?kind=sale"><Icon name="plus" size={16} /><span>فاکتور فروش جدید</span></Link>
              </>
            )}
            <PeriodSwitch period={period} setPeriod={setPeriod} current={current} />
          </div>
        </div>
        <div className="hero-stats">
          <Link to="/invoices?kind=sale"><span>طلب از مشتریان</span><b>{fmtCompact(side.receivable)}</b><small>فاکتورهای فروش باز</small></Link>
          <Link to="/invoices?kind=purchase"><span>بدهی به تامین‌کننده</span><b>{fmtCompact(side.payable)}</b><small>خریدهای باز</small></Link>
          <Link to="/invoices?kind=sale"><span>سود فروش {month}</span><b>{fmtCompact(side.profit)}</b><small>خرید ماه: {fmtCompact(side.purchases)}</small></Link>
        </div>
      </section>

      <div className="dash-cols">
        <div className="dash-main">
          <JobList jobs={jobs} onPay={onPay} empty="کار فوری‌ای ندارید: نه طلب معوق فروش، نه خرید یا چکی که سررسیدش نزدیک باشد." />

          <section className="card">
            <div className="dash-head"><h2>فروش و خرید</h2><span className="muted small">۶ ماه اخیر</span></div>
            {chart.some((c) => c.in || c.out)
              ? <BarChart height={190} data={chart} series={[{ key: 'in', label: 'فروش', color: '--series-1' }, { key: 'out', label: 'خرید', color: '--series-2' }]} />
              : <div className="dash-empty"><Icon name="invoice" size={18} /><span>در این ۶ ماه فاکتوری ثبت نشده.</span></div>}
          </section>
        </div>

        <div className="dash-side">
          <Balances title="بدهکارها" rows={side.debtors} empty="طلب بازی از فروش ندارید." sub="فاکتور باز" />
          <Balances title="بستانکارها" rows={side.creditors} empty="بدهی بازی به تامین‌کننده ندارید." sub="خرید باز" />

          <section className="card">
            <div className="dash-head"><h2>پیش‌فاکتورهای منتظر پاسخ</h2><Link className="link-btn" to="/quotes">همه</Link></div>
            {waiting.length ? (
              <ul className="plain-list">
                {waiting.slice(0, LIST_SHOWN).map((q) => (
                  <li key={q.id}>
                    <div className="grow"><Link to={`/quotes/${q.id}`}>{q.party_name}</Link><span><bdi>{q.number}</bdi>{q.valid_until ? <> · اعتبار تا <bdi>{fmtDate(q.valid_until)}</bdi></> : null}</span></div>
                    <b>{fmtCompact(q.total)}</b>
                  </li>
                ))}
              </ul>
            ) : (
              <div className="dash-empty"><Icon name="quote" size={18} /><span>پیش‌فاکتوری منتظر پاسخ نیست.</span></div>
            )}
          </section>

          {(opening.receivable > 0 || opening.payable > 0) && (
            <p className="muted small">
              «مانده از قبل» طرف حساب‌ها در این ارقام نیست
              {opening.receivable > 0 ? ` · طلب ${fmtCompact(opening.receivable)}` : ''}{opening.payable > 0 ? ` · بدهی ${fmtCompact(opening.payable)}` : ''}.{' '}
              <Link className="link-btn" to="/parties">دیدن</Link>
            </p>
          )}
        </div>
      </div>

      <section className="card">
        <div className="dash-head"><h2>آخرین فاکتورها</h2><Link className="link-btn" to="/invoices">همه فاکتورها</Link></div>
        {side.recent.length ? (
          <ul className="plain-list">
            {side.recent.map((r) => (
              <li key={r.id}>
                <div className="grow"><Link to={`/invoices/${r.id}`}>{r.party_name}</Link><span>{KIND_LABEL[r.kind]} <bdi>{r.number}</bdi> · <bdi>{fmtDate(r.date)}</bdi></span></div>
                <StatusBadge status={r.status} />
                <b>{fmtCompact(r.total)}</b>
              </li>
            ))}
          </ul>
        ) : (
          <div className="dash-empty"><Icon name="invoice" size={18} /><span>هنوز فاکتوری ثبت نشده.</span></div>
        )}
      </section>
    </>
  );
}
