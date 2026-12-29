import { useState } from 'react';
import { Link } from 'react-router-dom';
import { useLookups } from '../App.jsx';
import { Button } from '../components/ui.jsx';
import { SettlementModal } from '../components/forms.jsx';
import BarChart from '../components/BarChart.jsx';
import Icon from '../components/Icon.jsx';
import { JobList, PeriodSwitch, Ring, chequeJobs, cur, monthName, receiveJobs, sortJobs } from '../components/dash.jsx';
import { fmtCompact, periodLabel, workMonths } from '../utils.js';

/** IT contracts only: what was collected this month, who is late, and the partners' shares. */
export default function ContractsDashboard({ data, period, setPeriod, current, onPay }) {
  const { partners } = useLookups();
  const [settle, setSettle] = useState(null);
  const side = data.contracts;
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
  const chart = side.chart.slice(-6);
  const series = [{ key: 'in', label: 'دریافتی', color: '--series-1' }, ...(others.length ? [{ key: 'out', label: 'سهم من', color: '--series-2' }] : [])];
  const jobs = sortJobs([
    ...receiveJobs(side.overdue, data.today, (party) => cm.find((c) => c.party_id === party)?.receiver_id),
    ...chequeJobs(side.cheques, data.today),
  ]);

  return (
    <>
      <section className="hero" aria-label="خلاصه قراردادها">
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
            <PeriodSwitch period={period} setPeriod={setPeriod} current={current} />
          </div>
        </div>
        <div className="hero-stats">
          <Link to="/invoices?kind=service"><span>طلب از قراردادها</span><b>{fmtCompact(side.receivable)}</b><small>همه ماه‌های باز</small></Link>
          <Link to="/partners"><span>سهم من در {month}</span><b>{fmtCompact(side.my_share)}</b><small>از {fmtCompact(side.received)} دریافتی</small></Link>
          <Link to="/contracts"><span>درآمد ماهانه</span><b>{fmtCompact(side.monthly)}</b><small>{side.running} قرارداد فعال</small></Link>
        </div>
      </section>

      <div className="dash-cols">
        <div className="dash-main">
          <JobList jobs={jobs} onPay={onPay} empty="کار فوری‌ای ندارید: نه طلب معوق قراردادی، نه چکی که سررسیدش نزدیک باشد." />

          <section className="card">
            <div className="dash-head"><h2>{others.length ? 'دریافتی قراردادها و سهم من' : 'دریافتی قراردادها'}</h2><span className="muted small">۶ ماه اخیر</span></div>
            {chart.some((c) => c.in || c.out)
              ? <BarChart height={190} data={chart} series={series} />
              : <div className="dash-empty"><Icon name="wallet" size={18} /><span>در این ۶ ماه دریافتی از قراردادها ثبت نشده.</span></div>}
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
      {settle && <SettlementModal {...settle} onClose={() => setSettle(null)} />}
    </>
  );
}
