import { useState } from 'react';
import { Link } from 'react-router-dom';
import { useLookups } from '../App.jsx';
import { Button, Loading, Money, useData } from '../components/ui.jsx';
import { PaymentModal, SettlementModal } from '../components/forms.jsx';
import BarChart from '../components/BarChart.jsx';
import Icon from '../components/Icon.jsx';
import { CHEQUE_STATUS, KIND_LABEL, METHOD_LABEL, MONTHS, daysBetween, fmtCompact, fmtDate, fmtMoney, isoToJ, jToIso, monthLen, periodLabel, todayIso, workMonths } from '../utils.js';

function shiftPeriod(key, n) {
  const [y, m] = key.split('-').map(Number);
  const idx = y * 12 + m - 1 + n;
  return `${Math.floor(idx / 12)}-${String((idx % 12) + 1).padStart(2, '0')}`;
}

const cur = () => window.__currency || 'تومان';
const short = (n) => `${fmtCompact(n)} ${cur()}`;
const OPEN = ['unpaid', 'partial', 'overdue', 'overdue_partial'];

/** «آبان و آذر» — the contract's earlier unpaid months (year only when it differs from the selected one). */
function monthsText(list, year) {
  const names = list.map((x) => {
    const [y, m] = x.period_key.split('-').map(Number);
    return y === year ? MONTHS[m - 1] : `${MONTHS[m - 1]} ${y}`;
  });
  if (names.length > 3) return `${names.length} ماه (از ${names[0]})`;
  return names.length === 1 ? names[0] : `${names.slice(0, -1).join('، ')} و ${names[names.length - 1]}`;
}

/** One sentence that says what matters most this month, worked out from the numbers. */
function finding(data, period, isCurrent) {
  const month = MONTHS[Number(period.split('-')[1]) - 1];
  const cm = data.contract_month;
  // this month's bills pay for work already done: name that work when it is the same for all of them
  const works = new Set(cm.map((c) => (c.interval_months === 1 ? c.period_key : 'mixed')));
  const what = works.size === 1 && !works.has('mixed') ? `کارکرد ${MONTHS[Number(cm[0].period_key.split('-')[1]) - 1]}` : `سررسید ${month}`;
  const open = cm.filter((c) => OPEN.includes(c.status));
  const late = cm.filter((c) => c.status.startsWith('overdue'));
  const upcoming = cm.filter((c) => c.status === 'upcoming');
  const total = cm.reduce((s, c) => s + c.total, 0);
  const left = cm.reduce((s, c) => s + Math.max(0, c.total - c.paid), 0);
  const overdueSum = data.overdue.reduce((s, i) => s + i.remaining, 0);
  const back = cm.reduce((s, c) => s + (c.arrears_total || 0), 0);
  const backWho = cm.filter((c) => c.arrears_total > 0).length;
  const backNote = back ? `؛ ${short(back)} هم از ماه‌های قبل مانده است` : '';

  if (cm.length && open.length) {
    const who = open.length === 1 ? `${open[0].party_name} هنوز` : `${open.length} شرکت هنوز`;
    const verb = open.length === 1 ? 'پرداخت نکرده است' : 'پرداخت نکرده‌اند';
    let sub = `${short(left)} از ${short(total)} سررسیدهای ${month} مانده است`;
    if (late.length === open.length) sub += open.length === 1 ? '؛ سررسیدش هم گذشته است' : '؛ سررسید همه گذشته است';
    else if (late.length) sub += `؛ سررسید ${late.length} مورد گذشته است`;
    if (upcoming.length) sub += `؛ ${upcoming.length} قرارداد دیگر هم تا آخر ماه سررسید می‌شود`;
    sub += backNote;
    return { title: `${who} مبلغ ${what} را ${verb}`, sub: `${sub}.`, tone: late.length ? 'bad' : '' };
  }
  if (cm.length && upcoming.length === cm.length) {
    const next = upcoming[0];
    return {
      title: `${cm.length} قرارداد در ${month} سررسید می‌شود؛ جمعاً ${short(total)}`,
      sub: `اولین سررسید: ${next.party_name}، ${fmtDate(next.date)}${backNote}.`,
      tone: back ? 'bad' : '',
    };
  }
  if (cm.length && upcoming.length) {
    const paid = cm.length - upcoming.length;
    return {
      title: `${paid} از ${cm.length} شرکت پرداخت ${what} را انجام داده‌اند`,
      sub: `بقیه هنوز سررسید نشده‌اند؛ سررسید بعدی: ${upcoming[0].party_name}، ${fmtDate(upcoming[0].date)}${backNote}.`,
      tone: back ? 'bad' : '',
    };
  }
  if (cm.length) {
    return {
      title: `همه ${cm.length} شرکت مبلغ ${what} را پرداخت کرده‌اند`,
      sub: back ? `ولی ${backWho === 1 ? 'یک شرکت' : `${backWho} شرکت`} هنوز ${short(back)} از ماه‌های قبل بدهکار است.`
        : data.overdue.length ? `ولی ${data.overdue.length} فاکتور معوق از قبل مانده است: ${short(overdueSum)}.` : `${short(total)} کامل دریافت شد.`,
      tone: back ? 'bad' : '',
    };
  }
  if (data.overdue.length) {
    return {
      title: `${data.overdue.length} فاکتور از سررسید گذشته و هنوز پرداخت نشده`,
      sub: `جمعاً ${short(overdueSum)}؛ قدیمی‌ترین: ${data.overdue[0].party_name}.`, tone: 'bad',
    };
  }
  const t = data.totals;
  return {
    title: isCurrent ? `در ${month} هیچ پرداخت معوقی ندارید` : `${month}: ${short(t.month_in)} دریافت شد`,
    sub: `دریافتی این ماه ${short(t.month_in)} و پرداختی ${short(t.month_out)} بوده است.`,
  };
}

function statusText(c, today) {
  if (c.status === 'paid') return 'پرداخت شد';
  if (c.status === 'upcoming') {
    const d = daysBetween(today, c.date);
    return d <= 0 ? 'امروز صادر می‌شود' : `${d} روز مانده`;
  }
  if (c.status.startsWith('overdue')) return `${daysBetween(c.date, today)} روز تاخیر`;
  if (c.status === 'partial') return `${short(c.total - c.paid)} مانده`;
  return 'پرداخت نشده';
}

export default function Dashboard() {
  const t = isoToJ(todayIso());
  const current = `${t.jy}-${String(t.jm).padStart(2, '0')}`;
  const [period, setPeriod] = useState(current);
  const { data, loading } = useData(`/dashboard?period=${period}`);
  const { partners: partnerList } = useLookups();
  const [pay, setPay] = useState(null);
  const [settle, setSettle] = useState(null);
  if (!data) return <Loading />;
  const self = partnerList.find((p) => p.is_self);
  const t0 = data.totals;
  const cm = data.contract_month;
  const paidCount = cm.filter((c) => c.status === 'paid').length;
  const cmTotal = cm.reduce((s, c) => s + c.total, 0);
  const cmPaid = cm.reduce((s, c) => s + Math.min(c.paid, c.total), 0);
  const others = data.partners.filter((p) => !p.is_self);
  const owing = others.filter((p) => p.net !== 0);
  const f = finding(data, period, period === current);
  const month = MONTHS[Number(period.split('-')[1]) - 1];
  const overdueSum = data.overdue.reduce((s, i) => s + i.remaining, 0);
  const payableSum = data.payables.reduce((s, i) => s + i.remaining, 0);

  return (
    <div className={`page dashboard ${loading ? 'is-loading' : ''}`}>
      <section className="dash-band" aria-label="خلاصه ماه">
        <div className="band-row">
          <span className="dash-hello">{self ? `سلام ${self.name}؛ ` : ''}گزارش {periodLabel(period)}</span>
          <div className="period-switch">
            <button className="icon-btn" onClick={() => setPeriod(shiftPeriod(period, -1))} aria-label="ماه قبل"><Icon name="chevronR" /></button>
            <span>{periodLabel(period)}</span>
            <button className="icon-btn" onClick={() => setPeriod(shiftPeriod(period, 1))} aria-label="ماه بعد"><Icon name="chevronL" /></button>
            {period !== current && <button className="link-btn" onClick={() => setPeriod(current)}>ماه جاری</button>}
          </div>
        </div>
        <h1 className={`finding ${f.tone || ''}`}>{f.title}</h1>
        <p className="finding-sub">{f.sub}</p>
        <BarChart height={190} data={data.chart} series={[{ key: 'in', label: 'دریافتی', color: '--series-1' }, { key: 'out', label: 'پرداختی', color: '--series-2' }]} />
        <div className="figures">
          <Figure to="/parties?filter=debtor" label="طلب از مشتریان" value={t0.receivable} note="جمع بدهی مشتری‌ها به شما" />
          <Figure to="/parties?filter=creditor" label="بدهی به تامین‌کنندگان" value={t0.payable} note="خریدهای اعتباری پرداخت‌نشده" />
          <Figure to="/payments?dir=in" label={`دریافتی ${month}`} value={t0.month_in} note={`پرداختی: ${fmtMoney(t0.month_out)}`} />
          <Figure to="/invoices?kind=sale" label={`سود فروش ${month}`} value={t0.month_profit} note={`فروش: ${fmtMoney(t0.month_sales)}`} />
        </div>
      </section>

      <div className="dash-grid">
        <section className="dash-sec wide">
          <div className="sec-head">
            <h2>سررسیدهای {month}</h2>
            <Link className="link-btn" to="/contracts">همه قراردادها</Link>
          </div>
          {cm.length ? (
            <>
              <p className="sec-note">{paidCount} از {cm.length} شرکت پرداخت کرده‌اند · {fmtMoney(cmPaid)} از {fmtMoney(cmTotal)} {cur()}</p>
              <MonthStrip period={period} today={data.today} contracts={cm} cheques={data.cheques} payables={data.payables} />
              <ul className="crows">
                {cm.map((c) => (
                  <li key={c.contract_id} className={`crow st-${c.status}`}>
                    <span className={`mk st-${c.status}`} aria-hidden="true" />
                    <div className="crow-main">
                      <Link to={`/parties/${c.party_id}`}>{c.party_name}</Link>
                      <span>{c.title} · بابت {workMonths(c.period_key, c.interval_months, Number(period.split('-')[0]))} · سررسید {fmtDate(c.date)}{c.receiver ? ` · واریز به ${c.receiver}` : ''}</span>
                      {c.arrears?.length > 0 && (
                        <span className="crow-back">مانده از قبل: کارکرد {monthsText(c.arrears, Number(period.split('-')[0]))} · {fmtMoney(c.arrears_total)} {cur()}</span>
                      )}
                    </div>
                    <div className="crow-amt"><Money value={c.total} /><small>{statusText(c, data.today)}</small></div>
                    <div className="crow-act">
                      {c.pay_invoice_id && (
                        <Button size="sm" variant="soft" onClick={() => setPay({ partyId: c.party_id, invoiceId: c.pay_invoice_id, amount: c.pay_amount, partnerId: c.receiver_id })}>ثبت دریافت</Button>
                      )}
                    </div>
                  </li>
                ))}
              </ul>
            </>
          ) : (
            <div className="sec-empty"><Icon name="contract" size={18} />
              <span>در {month} سررسید قراردادی نیست. <Link className="link-btn" to="/contracts">ثبت قرارداد</Link></span>
            </div>
          )}
        </section>

        <section className="dash-sec">
          <div className="sec-head"><h2>شرکا</h2><Link className="link-btn" to="/partners">جزئیات</Link></div>
          {others.length ? (
            <>
              <p className="sec-note">{owing.length ? `${owing.length} حساب باید تسویه شود` : 'همه حساب‌ها تسویه است'}</p>
              {others.map((p) => (
                <div key={p.id} className="prow">
                  <span className="avatar" style={{ background: p.color || '#4a5e58' }}>{p.name.slice(0, 1)}</span>
                  <div className="grow">
                    <strong>{p.name}</strong>
                    {p.net > 0 ? <span className="say owes">باید <Money value={p.net} /> پرداخت کند</span>
                      : p.net < 0 ? <span className="say owed"><Money value={-p.net} /> طلب دارد</span>
                        : <span className="say">تسویه است</span>}
                  </div>
                  {p.net !== 0 && self && (
                    <button className="icon-btn" title="ثبت تسویه" aria-label={`ثبت تسویه با ${p.name}`}
                      onClick={() => setSettle(p.net > 0 ? { from: p.id, to: self.id, amount: p.net } : { from: self.id, to: p.id, amount: -p.net })}>
                      <Icon name="swap" size={17} />
                    </button>
                  )}
                </div>
              ))}
            </>
          ) : (
            <div className="sec-empty"><Icon name="handshake" size={18} /><span>شریکی ثبت نشده. <Link className="link-btn" to="/partners">افزودن شریک</Link></span></div>
          )}
        </section>

        <section className="dash-sec">
          <div className="sec-head"><h2>مطالبات معوق</h2></div>
          {data.overdue.length ? (
            <>
              <p className="sec-note neg">{data.overdue.length} فاکتور · جمعاً {fmtMoney(overdueSum)} {cur()}</p>
              <ul className="list">
                {data.overdue.slice(0, 6).map((i) => (
                  <li key={i.id}>
                    <Link to={`/invoices/${i.id}`} className="grow">
                      <strong>{i.party_name}</strong>
                      <span className="muted small">{i.period_key ? `کارکرد ${periodLabel(i.period_key)}` : <>{KIND_LABEL[i.kind]} <bdi>{i.number}</bdi></>} · {daysBetween(i.due_date, data.today)} روز تاخیر</span>
                    </Link>
                    <Money value={i.remaining} className="neg" />
                    <button className="icon-btn" title="ثبت دریافت" aria-label={`ثبت دریافت از ${i.party_name}`} onClick={() => setPay({ partyId: i.party_id, invoiceId: i.id, amount: i.remaining })}><Icon name="arrowIn" size={16} /></button>
                  </li>
                ))}
              </ul>
            </>
          ) : <div className="sec-empty"><Icon name="check" size={18} /><span>هیچ فاکتوری از سررسیدش نگذشته است.</span></div>}
        </section>

        <section className="dash-sec">
          <div className="sec-head"><h2>بدهی به تامین‌کنندگان</h2></div>
          {data.payables.length ? (
            <>
              <p className="sec-note">{data.payables.length} فاکتور خرید · جمعاً {fmtMoney(payableSum)} {cur()}</p>
              <ul className="list">
                {data.payables.slice(0, 6).map((i) => {
                  const d = i.due_date ? daysBetween(data.today, i.due_date) : null;
                  return (
                    <li key={i.id}>
                      <Link to={`/invoices/${i.id}`} className="grow">
                        <strong>{i.party_name}</strong>
                        <span className={`small ${d !== null && d < 0 ? 'neg' : 'muted'}`}><bdi>{i.number}</bdi> · {i.due_date ? (d < 0 ? `${-d} روز از سررسید گذشته` : d === 0 ? 'سررسید امروز' : `${d} روز تا سررسید`) : 'بدون سررسید'}</span>
                      </Link>
                      <Money value={i.remaining} />
                    </li>
                  );
                })}
              </ul>
            </>
          ) : <div className="sec-empty"><Icon name="check" size={18} /><span>بدهی به تامین‌کننده ندارید.</span></div>}
        </section>

        <section className="dash-sec">
          <div className="sec-head"><h2>چک‌های در جریان</h2><Link className="link-btn" to="/cheques">همه</Link></div>
          {data.cheques.length ? (
            <>
              <p className="sec-note">نزدیک‌ترین سررسید: {fmtDate(data.cheques[0].cheque_due_date)}</p>
              <ul className="list">
                {data.cheques.slice(0, 6).map((c) => (
                  <li key={c.id}>
                    <span className={`dir ${c.direction}`}><Icon name={c.direction === 'in' ? 'arrowIn' : 'arrowOut'} size={15} /></span>
                    <div className="grow"><strong>{c.party_name}</strong><span className="muted small">سررسید {fmtDate(c.cheque_due_date)}{c.cheque_bank ? ` · ${c.cheque_bank}` : ''} · {CHEQUE_STATUS[c.cheque_status].label}</span></div>
                    <Money value={c.amount} />
                  </li>
                ))}
              </ul>
            </>
          ) : <div className="sec-empty"><Icon name="cheque" size={18} /><span>چک در جریانی ندارید.</span></div>}
        </section>

        <section className="dash-sec full">
          <div className="sec-head"><h2>آخرین تراکنش‌ها</h2><Link className="link-btn" to="/payments">همه</Link></div>
          {data.recent.length ? (
            <div className="table-wrap">
              <table className="table">
                <thead><tr><th>تاریخ</th><th>طرف حساب</th><th className="hide-sm">روش</th><th className="hide-sm">حساب</th><th className="num">مبلغ</th></tr></thead>
                <tbody>
                  {data.recent.map((p) => (
                    <tr key={p.id}>
                      <td className="muted">{fmtDate(p.date)}</td>
                      <td><span className="row gap-s"><span className={`dir ${p.direction}`}><Icon name={p.direction === 'in' ? 'arrowIn' : 'arrowOut'} size={14} /></span><strong>{p.party_name}</strong></span></td>
                      <td className="hide-sm muted">{METHOD_LABEL[p.method]}</td>
                      <td className="hide-sm muted">{p.partner_name || '—'}</td>
                      <td className="num"><Money value={p.amount} className={p.direction === 'in' ? 'pos' : 'neg'} /></td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          ) : (
            <div className="sec-empty"><Icon name="wallet" size={18} /><span>هنوز تراکنشی ثبت نشده.</span>
              <Button size="sm" variant="soft" icon="arrowIn" onClick={() => setPay({})}>ثبت اولین دریافتی</Button></div>
          )}
        </section>
      </div>
      {pay && <PaymentModal direction="in" {...pay} onClose={() => setPay(null)} />}
      {settle && <SettlementModal {...settle} onClose={() => setSettle(null)} />}
    </div>
  );
}

function Figure({ to, label, value, note }) {
  return (
    <Link className="figure" to={to}>
      <span className="figure-label">{label}</span>
      <Money value={value} />
      {note && <span className="figure-note">{note}</span>}
    </Link>
  );
}

/** Every day of the Jalali month on one line, with what falls due on it. */
function MonthStrip({ period, today, contracts, cheques, payables }) {
  const [jy, jm] = period.split('-').map(Number);
  const n = monthLen(jy, jm);
  const from = jToIso(jy, jm, 1);
  const to = jToIso(jy, jm, n);
  const day = (iso) => (iso && iso >= from && iso <= to ? isoToJ(iso).jd : null);
  const byDay = Array.from({ length: n + 1 }, () => []);
  for (const c of contracts) { const d = day(c.date); if (d) byDay[d].push({ kind: `st-${c.status}`, text: `${c.party_name}: ${fmtMoney(c.total)} — ${statusText(c, today)}` }); }
  for (const c of cheques) { const d = day(c.cheque_due_date); if (d) byDay[d].push({ kind: 'cheque', text: `چک ${c.party_name}: ${fmtMoney(c.amount)}` }); }
  for (const p of payables) { const d = day(p.due_date); if (d) byDay[d].push({ kind: 'payable', text: `سررسید خرید از ${p.party_name}: ${fmtMoney(p.remaining)}` }); }
  const tj = isoToJ(today);
  const isToday = (d) => tj.jy === jy && tj.jm === jm && tj.jd === d;
  const hasCheques = byDay.some((x) => x.some((m) => m.kind === 'cheque'));
  const hasPayables = byDay.some((x) => x.some((m) => m.kind === 'payable'));
  return (
    <>
      <div className="mstrip" style={{ '--n': n }} role="list" aria-label={`روزهای ${MONTHS[jm - 1]}`}>
        {Array.from({ length: n }, (_, i) => i + 1).map((d) => {
          const marks = byDay[d];
          const fri = new Date(`${jToIso(jy, jm, d)}T12:00:00`).getDay() === 5;
          const label = `${d} ${MONTHS[jm - 1]}${marks.length ? `\n${marks.map((m) => m.text).join('\n')}` : ''}`;
          return (
            <div key={d} role="listitem" title={label} aria-label={label.replace(/\n/g, '، ')}
              className={`mday ${fri ? 'fri' : ''} ${marks.length ? 'has' : ''} ${isToday(d) ? 'today' : ''}`}>
              <span>{d}</span>
              {marks.length > 0 && (
                <span className="marks">
                  {marks.slice(0, 3).map((m, i) => <i key={i} className={`mk ${m.kind}`} />)}
                  {marks.length > 3 && <b>+{marks.length - 3}</b>}
                </span>
              )}
            </div>
          );
        })}
      </div>
      <div className="mstrip-legend" aria-hidden="true">
        <span><i className="mk st-paid" />پرداخت شد</span>
        <span><i className="mk st-partial" />ناقص</span>
        <span><i className="mk st-upcoming" />در انتظار</span>
        <span><i className="mk st-overdue" />معوق</span>
        {hasCheques && <span><i className="mk cheque" />چک</span>}
        {hasPayables && <span><i className="mk payable" />سررسید خرید</span>}
      </div>
    </>
  );
}
