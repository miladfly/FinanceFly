import { useMemo, useState } from 'react';
import { Link, useSearchParams } from 'react-router-dom';
import { api } from '../api.js';
import { Badge, Button, Card, Empty, Input, Loading, Money, PageHeader, Select, Tabs, refreshAll, useConfirm, useData, useToast } from '../components/ui.jsx';
import { PaymentModal } from '../components/forms.jsx';
import Icon from '../components/Icon.jsx';
import { useLookups } from '../App.jsx';
import { CHEQUE_STATUS, METHOD_LABEL, exportCsv, fmtDate, fmtMoney, periodLabel } from '../utils.js';

/** The invoices a payment actually paid: contract months by name, other invoices by number. */
function Applied({ items }) {
  if (!items.length) return <span className="muted small">—</span>;
  return (
    <span className="applied">
      {items.map((a, k) => (a.invoice_id
        ? <Link key={k} to={`/invoices/${a.invoice_id}`} title={`${a.number} · ${fmtMoney(a.amount)}`}>{a.period_key ? periodLabel(a.period_key) : <span className="mono">{a.number}</span>}</Link>
        : <span key={k} className="muted small" title={fmtMoney(a.amount)}>علی‌الحساب</span>))}
    </span>
  );
}

export default function Payments() {
  const [params, setParams] = useSearchParams();
  const dir = params.get('dir') || 'all';
  const { data } = useData('/payments');
  const { partners } = useLookups();
  const [q, setQ] = useState('');
  const [partner, setPartner] = useState('');
  const [modal, setModal] = useState(null);
  const confirm = useConfirm();
  const toast = useToast();
  const rows = useMemo(() => (data || []).filter((r) => (dir === 'all' || r.direction === dir) && (!partner || r.partner_id === Number(partner))
    && (!q || `${r.party_name} ${r.reference || ''} ${r.notes || ''} ${r.invoice_number || ''}`.toLowerCase().includes(q.toLowerCase()))), [data, dir, q, partner]);
  if (!data) return <Loading />;
  const valid = rows.filter((r) => !(r.method === 'cheque' && r.cheque_status === 'bounced'));
  const totalIn = valid.filter((r) => r.direction === 'in').reduce((s, r) => s + r.amount, 0);
  const totalOut = valid.filter((r) => r.direction === 'out').reduce((s, r) => s + r.amount, 0);
  const remove = async (r) => {
    if (!(await confirm({ title: 'حذف تراکنش', message: r.settlements_count ? 'این تراکنش و تسویه شرکای ثبت‌شده همراه آن حذف شوند؟' : 'این تراکنش حذف شود؟', danger: true, ok: 'حذف' }))) return;
    await api.del(`/payments/${r.id}`); toast('حذف شد'); refreshAll();
  };
  return (
    <div className="page">
      <PageHeader title="دریافت و پرداخت" subtitle="همه پول‌هایی که از شرکت‌ها گرفته‌اید یا به تامین‌کنندگان داده‌اید"
        actions={<>
          <Button variant="soft" icon="download" onClick={() => exportCsv('payments.csv', [
            { label: 'تاریخ', value: (r) => fmtDate(r.date) }, { label: 'نوع', value: (r) => (r.direction === 'in' ? 'دریافت' : 'پرداخت') }, { label: 'طرف حساب', value: (r) => r.party_name },
            { label: 'مبلغ', value: (r) => r.amount }, { label: 'روش', value: (r) => METHOD_LABEL[r.method] }, { label: 'حساب', value: (r) => r.partner_name }, { label: 'مرجع', value: (r) => r.reference }], rows)}>خروجی اکسل</Button>
          <Button variant="soft-red" icon="arrowOut" onClick={() => setModal({ direction: 'out' })}>ثبت پرداختی</Button>
          <Button variant="success" icon="arrowIn" onClick={() => setModal({ direction: 'in' })}>ثبت دریافتی</Button>
        </>} />
      <Tabs value={dir} onChange={(d) => setParams(d === 'all' ? {} : { dir: d })} items={[{ value: 'all', label: 'همه' }, { value: 'in', label: 'دریافتی‌ها' }, { value: 'out', label: 'پرداختی‌ها' }]} />
      <div className="mini-stats">
        <div><span>جمع دریافتی</span><Money value={totalIn} className="pos" /></div>
        <div><span>جمع پرداختی</span><Money value={totalOut} className="neg" /></div>
        <div><span>خالص</span><Money value={totalIn - totalOut} /></div>
        <div><span>تعداد</span><b>{rows.length}</b></div>
      </div>
      <Card>
        <div className="toolbar">
          <div className="search"><Icon name="search" size={17} /><Input placeholder="جستجو..." value={q} onChange={(e) => setQ(e.target.value)} /></div>
          <div className="w-200"><Select value={partner} onChange={setPartner} placeholder="واریز به حساب همه" options={partners.map((p) => ({ value: p.id, label: `حساب ${p.name}` }))} /></div>
        </div>
        {rows.length ? (
          <div className="table-wrap">
            <table className="table hover">
              <thead><tr><th /><th>تاریخ</th><th>طرف حساب</th><th className="num">مبلغ</th><th>روش</th><th>حساب</th><th>بابت</th><th /></tr></thead>
              <tbody>
                {rows.map((r) => (
                  <tr key={r.id} className={r.cheque_status === 'bounced' ? 'muted-row' : ''}>
                    <td><span className={`dir ${r.direction}`}><Icon name={r.direction === 'in' ? 'arrowIn' : 'arrowOut'} size={15} /></span></td>
                    <td>{fmtDate(r.date)}</td>
                    <td><Link to={`/parties/${r.party_id}`}><strong>{r.party_name}</strong></Link>{r.notes && <div className="muted small">{r.notes}</div>}</td>
                    <td className="num"><Money value={r.amount} currency={false} className={r.direction === 'in' ? 'pos' : 'neg'} /></td>
                    <td>{METHOD_LABEL[r.method]}{r.method === 'cheque' && <> <Badge tone={CHEQUE_STATUS[r.cheque_status]?.tone}>{CHEQUE_STATUS[r.cheque_status]?.label}</Badge></>}</td>
                    <td>{r.partner_name}{r.settlements_count > 0 && <> <Badge tone="violet">تسویه شد</Badge></>}</td>
                    <td><Applied items={r.applied || []} /></td>
                    <td className="actions">
                      <button className="icon-btn" title="ویرایش" onClick={() => setModal({ payment: r })}><Icon name="edit" size={16} /></button>
                      <button className="icon-btn" title="حذف" onClick={() => remove(r)}><Icon name="trash" size={16} /></button>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        ) : <Empty icon="wallet" title="تراکنشی پیدا نشد" />}
      </Card>
      {modal && <PaymentModal {...modal} direction={modal.payment?.direction || modal.direction} onClose={() => setModal(null)} />}
    </div>
  );
}
