import { useMemo, useState } from 'react';
import { Link } from 'react-router-dom';
import { api } from '../api.js';
import { Badge, Card, Empty, Loading, Money, PageHeader, Tabs, refreshAll, useData, useToast } from '../components/ui.jsx';
import Icon from '../components/Icon.jsx';
import { CHEQUE_STATUS, daysBetween, fmtDate, todayIso } from '../utils.js';

export default function Cheques() {
  const { data } = useData('/payments?method=cheque');
  const [tab, setTab] = useState('pending');
  const toast = useToast();
  const rows = useMemo(() => (data || []).filter((r) => tab === 'all' || r.cheque_status === tab)
    .sort((a, b) => ((a.cheque_due_date || a.date) < (b.cheque_due_date || b.date) ? -1 : 1)), [data, tab]);
  if (!data) return <Loading />;
  const today = todayIso();
  const setStatus = async (r, status) => { await api.patch(`/payments/${r.id}/cheque`, { status }); toast('وضعیت چک به‌روز شد'); refreshAll(); };
  const pending = data.filter((r) => r.cheque_status === 'pending');
  return (
    <div className="page">
      <PageHeader title="چک‌ها" subtitle="چک‌های دریافتی از مشتریان و چک‌های پرداختی به تامین‌کنندگان" />
      <div className="mini-stats">
        <div><span>چک‌های دریافتی در جریان</span><Money value={pending.filter((r) => r.direction === 'in').reduce((s, r) => s + r.amount, 0)} className="pos" /></div>
        <div><span>چک‌های پرداختی در جریان</span><Money value={pending.filter((r) => r.direction === 'out').reduce((s, r) => s + r.amount, 0)} className="neg" /></div>
      </div>
      <Tabs value={tab} onChange={setTab} items={[{ value: 'pending', label: 'در جریان', count: pending.length }, { value: 'cleared', label: 'وصول شده' }, { value: 'bounced', label: 'برگشتی' }, { value: 'all', label: 'همه' }]} />
      <Card>
        {rows.length ? (
          <div className="table-wrap">
            <table className="table">
              <thead><tr><th /><th>سررسید</th><th>طرف حساب</th><th className="num">مبلغ</th><th>شماره / بانک</th><th>وضعیت</th><th>تغییر وضعیت</th></tr></thead>
              <tbody>
                {rows.map((r) => {
                  const d = r.cheque_due_date ? daysBetween(today, r.cheque_due_date) : null;
                  return (
                    <tr key={r.id}>
                      <td><span className={`dir ${r.direction}`}><Icon name={r.direction === 'in' ? 'arrowIn' : 'arrowOut'} size={15} /></span></td>
                      <td>{fmtDate(r.cheque_due_date)}{r.cheque_status === 'pending' && d !== null && <div className={`small ${d < 0 ? 'neg' : 'muted'}`}>{d < 0 ? `${-d} روز گذشته` : d === 0 ? 'امروز' : `${d} روز مانده`}</div>}</td>
                      <td><Link to={`/parties/${r.party_id}`}><strong>{r.party_name}</strong></Link></td>
                      <td className="num"><Money value={r.amount} currency={false} /></td>
                      <td className="mono">{r.cheque_number || '—'} <span className="muted small">{r.cheque_bank}</span></td>
                      <td><Badge tone={CHEQUE_STATUS[r.cheque_status]?.tone} dot>{CHEQUE_STATUS[r.cheque_status]?.label}</Badge></td>
                      <td className="row gap-s">
                        {r.cheque_status !== 'cleared' && <button className="btn btn-soft-green btn-sm" onClick={() => setStatus(r, 'cleared')}>وصول شد</button>}
                        {r.cheque_status !== 'bounced' && <button className="btn btn-soft-red btn-sm" onClick={() => setStatus(r, 'bounced')}>برگشت خورد</button>}
                        {r.cheque_status !== 'pending' && <button className="btn btn-ghost btn-sm" onClick={() => setStatus(r, 'pending')}>در جریان</button>}
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        ) : <Empty icon="cheque" title="چکی در این بخش نیست" text="هنگام ثبت دریافت یا پرداخت، روش «چک» را انتخاب کنید." />}
      </Card>
    </div>
  );
}
