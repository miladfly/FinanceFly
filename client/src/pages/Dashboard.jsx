import { useState } from 'react';
import { Link, useNavigate } from 'react-router-dom';
import { useLookups } from '../App.jsx';
import { Badge, Button, Card, Empty, Loading, Money, StatusBadge, useData } from '../components/ui.jsx';
import { PaymentModal, SettlementModal } from '../components/forms.jsx';
import BarChart from '../components/BarChart.jsx';
import Icon from '../components/Icon.jsx';
import { CHEQUE_STATUS, KIND_LABEL, METHOD_LABEL, daysBetween, fmtDate, fmtMoney, isoToJ, periodLabel, todayIso } from '../utils.js';

function shiftPeriod(key, n) {
  const [y, m] = key.split('-').map(Number);
  const idx = y * 12 + m - 1 + n;
  return `${Math.floor(idx / 12)}-${String((idx % 12) + 1).padStart(2, '0')}`;
}

export default function Dashboard() {
  const t = isoToJ(todayIso());
  const current = `${t.jy}-${String(t.jm).padStart(2, '0')}`;
  const [period, setPeriod] = useState(current);
  const { data, loading } = useData(`/dashboard?period=${period}`);
  const { partners: partnerList } = useLookups();
  const [pay, setPay] = useState(null);
  const [settle, setSettle] = useState(null);
  const nav = useNavigate();
  if (!data) return <Loading />;
  const self = partnerList.find((p) => p.is_self);
  const t0 = data.totals;
  const cm = data.contract_month;
  const paidCount = cm.filter((c) => c.status === 'paid').length;
  const due = cm.filter((c) => c.status !== 'upcoming');
  const cmTotal = cm.reduce((s, c) => s + c.total, 0);
  const cmPaid = cm.reduce((s, c) => s + c.paid, 0);
  const others = data.partners.filter((p) => !p.is_self);

  return (
    <div className={`page dashboard ${loading ? 'is-loading' : ''}`}>
      <div className="hero">
        <div>
          <h1>سلام{self ? `، ${self.name}` : ''} 👋</h1>
          <p>خلاصه وضعیت مالی شما در <b>{periodLabel(period)}</b></p>
        </div>
        <div className="period-switch">
          <button className="icon-btn" onClick={() => setPeriod(shiftPeriod(period, -1))} aria-label="ماه قبل"><Icon name="chevronR" /></button>
          <span>{periodLabel(period)}</span>
          <button className="icon-btn" onClick={() => setPeriod(shiftPeriod(period, 1))} aria-label="ماه بعد"><Icon name="chevronL" /></button>
          {period !== current && <button className="link-btn" onClick={() => setPeriod(current)}>ماه جاری</button>}
        </div>
      </div>

      <div className="stats">
        <Stat tone="indigo" icon="trend" label="طلب از مشتریان" value={t0.receivable} note="جمع بدهکاری مشتریان به شما" onClick={() => nav('/parties?filter=debtor')} />
        <Stat tone="rose" icon="truck" label="بدهی به تامین‌کنندگان" value={t0.payable} note="خریدهای اعتباری پرداخت‌نشده" onClick={() => nav('/parties?filter=creditor')} />
        <Stat tone="emerald" icon="arrowIn" label="دریافتی این ماه" value={t0.month_in} note={`پرداختی: ${fmtMoney(t0.month_out)}`} />
        <Stat tone="amber" icon="box" label="سود فروش قطعات" value={t0.month_profit} note={`فروش ماه: ${fmtMoney(t0.month_sales)}`} />
      </div>

      <div className="grid-2">
        <Card className="span-2 contracts-card" icon="contract" title={`قراردادهای ${periodLabel(period)}`}
          subtitle={cm.length ? `${paidCount} از ${cm.length} شرکت پرداخت کرده‌اند — ${fmtMoney(cmPaid)} از ${fmtMoney(cmTotal)}` : 'قراردادی برای این ماه وجود ندارد'}
          actions={<Link className="btn btn-ghost btn-sm" to="/contracts">همه قراردادها</Link>}>
          {cm.length ? (
            <>
              <div className="progress big"><span style={{ width: `${cmTotal ? (cmPaid / cmTotal) * 100 : 0}%` }} /></div>
              <div className="company-grid">
                {cm.map((c) => (
                  <div key={c.contract_id} className={`company-tile st-${c.status}`}>
                    <div className="tile-top">
                      <Link to={`/parties/${c.party_id}`} className="tile-name">{c.party_name}</Link>
                      <StatusBadge status={c.status} />
                    </div>
                    <div className="tile-sub">{c.title} · سررسید {fmtDate(c.date)}</div>
                    <div className="tile-amount"><Money value={c.total} /></div>
                    <div className="progress"><span style={{ width: `${c.total ? Math.min(100, (c.paid / c.total) * 100) : 0}%` }} /></div>
                    <div className="tile-foot">
                      <span className="muted small">{c.receiver ? `واریز به: ${c.receiver}` : ''}</span>
                      {c.status !== 'paid' && c.invoice_id && (
                        <button className="link-btn" onClick={() => setPay({ partyId: c.party_id, invoiceId: c.invoice_id, amount: c.total - c.paid, partnerId: c.receiver_id })}>ثبت دریافت</button>
                      )}
                    </div>
                  </div>
                ))}
              </div>
              {due.length > 0 && <p className="muted small mt">قراردادهایی که سررسیدشان نرسیده با برچسب زرد نمایش داده می‌شوند.</p>}
            </>
          ) : (
            <Empty icon="contract" title="هنوز قراردادی ثبت نکرده‌اید" text="قراردادهای ماهانه شرکت‌ها را ثبت کنید تا صورتحساب‌ها خودکار صادر شوند."
              action={<Link to="/contracts" className="btn btn-primary btn-sm">ثبت قرارداد</Link>} />
          )}
        </Card>

        <Card className="span-2" icon="trend" title="جریان نقدی ۱۲ ماه اخیر" subtitle="مجموع دریافتی‌ها و پرداختی‌ها در هر ماه شمسی">
          <BarChart data={data.chart} series={[{ key: 'in', label: 'دریافتی', color: '--series-1' }, { key: 'out', label: 'پرداختی', color: '--series-2' }]} />
        </Card>

        <Card icon="handshake" title="وضعیت شرکا" subtitle="چه کسی پول چه کسی را دارد" actions={<Link className="btn btn-ghost btn-sm" to="/partners">جزئیات</Link>}>
          {others.length ? (
            <div className="partner-list">
              {others.map((p) => (
                <div key={p.id} className="partner-row">
                  <span className="avatar" style={{ background: p.color || '#64748b' }}>{p.name.slice(0, 1)}</span>
                  <div className="grow">
                    <strong>{p.name}</strong>
                    <div className="muted small">سهم: {fmtMoney(p.entitled)} · دریافت کرده: {fmtMoney(p.held)}</div>
                  </div>
                  {p.net > 0 ? (
                    <div className="partner-net pos"><small>باید پرداخت کند</small><Money value={p.net} /></div>
                  ) : p.net < 0 ? (
                    <div className="partner-net neg"><small>طلبکار است</small><Money value={-p.net} /></div>
                  ) : <Badge tone="green">تسویه</Badge>}
                  {p.net !== 0 && self && (
                    <button className="icon-btn" title="ثبت تسویه" onClick={() => setSettle(p.net > 0 ? { from: p.id, to: self.id, amount: p.net } : { from: self.id, to: p.id, amount: -p.net })}>
                      <Icon name="swap" size={16} />
                    </button>
                  )}
                </div>
              ))}
            </div>
          ) : <Empty icon="handshake" title="شریکی ثبت نشده" text="علی، کیوان و سایر شرکا را اضافه کنید." action={<Link to="/partners" className="btn btn-soft btn-sm">افزودن شریک</Link>} />}
        </Card>

        <Card icon="alert" title="مطالبات معوق" subtitle="فاکتورهای سررسید گذشته و پرداخت‌نشده">
          {data.overdue.length ? (
            <ul className="list">
              {data.overdue.slice(0, 7).map((i) => (
                <li key={i.id}>
                  <Link to={`/invoices/${i.id}`} className="grow">
                    <strong>{i.party_name}</strong>
                    <span className="muted small">{KIND_LABEL[i.kind]} <bdi>{i.number}</bdi> · {daysBetween(i.due_date, data.today)} روز تاخیر</span>
                  </Link>
                  <Money value={i.remaining} className="neg" />
                  <button className="icon-btn" title="ثبت دریافت" onClick={() => setPay({ partyId: i.party_id, invoiceId: i.id, amount: i.remaining })}><Icon name="arrowIn" size={16} /></button>
                </li>
              ))}
            </ul>
          ) : <Empty icon="check" title="عالی! معوقی ندارید" />}
        </Card>

        <Card icon="truck" title="بدهی به تامین‌کنندگان" subtitle="خریدهای اعتباری به ترتیب سررسید">
          {data.payables.length ? (
            <ul className="list">
              {data.payables.slice(0, 7).map((i) => {
                const d = i.due_date ? daysBetween(data.today, i.due_date) : null;
                return (
                  <li key={i.id}>
                    <Link to={`/invoices/${i.id}`} className="grow">
                      <strong>{i.party_name}</strong>
                      <span className="muted small"><bdi>{i.number}</bdi> · {i.due_date ? (d < 0 ? `${-d} روز گذشته` : d === 0 ? 'امروز' : `${d} روز مانده`) : 'بدون سررسید'}</span>
                    </Link>
                    <Money value={i.remaining} />
                    {d !== null && d < 0 && <Badge tone="red">سررسید گذشته</Badge>}
                  </li>
                );
              })}
            </ul>
          ) : <Empty icon="check" title="بدهی به تامین‌کننده ندارید" />}
        </Card>

        <Card icon="cheque" title="چک‌های در جریان" actions={<Link className="btn btn-ghost btn-sm" to="/cheques">همه</Link>}>
          {data.cheques.length ? (
            <ul className="list">
              {data.cheques.slice(0, 6).map((c) => (
                <li key={c.id}>
                  <span className={`dir ${c.direction}`}><Icon name={c.direction === 'in' ? 'arrowIn' : 'arrowOut'} size={15} /></span>
                  <div className="grow"><strong>{c.party_name}</strong><span className="muted small">سررسید {fmtDate(c.cheque_due_date)} {c.cheque_bank ? `· ${c.cheque_bank}` : ''}</span></div>
                  <Money value={c.amount} />
                  <Badge tone={CHEQUE_STATUS[c.cheque_status].tone}>{CHEQUE_STATUS[c.cheque_status].label}</Badge>
                </li>
              ))}
            </ul>
          ) : <Empty icon="cheque" title="چک در جریانی ندارید" />}
        </Card>

        <Card icon="wallet" title="آخرین تراکنش‌ها" actions={<Link className="btn btn-ghost btn-sm" to="/payments">همه</Link>}>
          {data.recent.length ? (
            <ul className="list">
              {data.recent.map((p) => (
                <li key={p.id}>
                  <span className={`dir ${p.direction}`}><Icon name={p.direction === 'in' ? 'arrowIn' : 'arrowOut'} size={15} /></span>
                  <div className="grow"><strong>{p.party_name}</strong><span className="muted small">{fmtDate(p.date)} · {METHOD_LABEL[p.method]}{p.partner_name ? ` · ${p.partner_name}` : ''}</span></div>
                  <Money value={p.amount} className={p.direction === 'in' ? 'pos' : 'neg'} />
                </li>
              ))}
            </ul>
          ) : <Empty icon="wallet" title="هنوز تراکنشی ثبت نشده" action={<Button size="sm" variant="soft" icon="arrowIn" onClick={() => setPay({})}>ثبت اولین دریافتی</Button>} />}
        </Card>
      </div>
      {pay && <PaymentModal direction="in" {...pay} onClose={() => setPay(null)} />}
      {settle && <SettlementModal {...settle} onClose={() => setSettle(null)} />}
    </div>
  );
}

function Stat({ tone, icon, label, value, note, onClick }) {
  return (
    <button type="button" className={`stat stat-${tone}`} onClick={onClick} disabled={!onClick}>
      <span className="stat-icon"><Icon name={icon} size={20} /></span>
      <span className="stat-label">{label}</span>
      <span className="stat-value"><Money value={value} /></span>
      {note && <span className="stat-note">{note}</span>}
    </button>
  );
}
