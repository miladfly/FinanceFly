import { useMemo, useState } from 'react';
import { Link, useNavigate, useSearchParams } from 'react-router-dom';
import { Button, Card, Empty, Input, Loading, Money, PageHeader, Select, StatusBadge, Tabs, useData } from '../components/ui.jsx';
import Icon from '../components/Icon.jsx';
import { DeleteInvoiceModal } from '../components/forms.jsx';
import { KIND_LABEL, STATUS, exportCsv, fmtDate, fmtMoney } from '../utils.js';

export default function Invoices() {
  const [params, setParams] = useSearchParams();
  const kind = params.get('kind') || 'all';
  const contract = params.get('contract');
  const { data } = useData('/invoices');
  const [q, setQ] = useState('');
  const [status, setStatus] = useState('');
  const [del, setDel] = useState(null);
  const nav = useNavigate();
  const rows = useMemo(() => (data || []).filter((r) => (kind === 'all' || r.kind === kind) && (!contract || String(r.contract_id) === contract)
    && (!status || (status === 'open' ? r.remaining > 0 && !r.cancelled : status === 'overdue' ? r.status.startsWith('overdue') : r.status === status))
    && (!q || `${r.number} ${r.party_name} ${r.contract_title || ''} ${r.notes || ''}`.toLowerCase().includes(q.toLowerCase()))), [data, kind, status, q, contract]);
  if (!data) return <Loading />;
  const count = (k) => data.filter((r) => k === 'all' || r.kind === k).length;
  const live = rows.filter((r) => !r.cancelled);
  const sum = (f) => live.reduce((s, r) => s + f(r), 0);

  return (
    <div className="page">
      <PageHeader title="فاکتورها" subtitle="فاکتورهای فروش قطعات، خرید از تامین‌کنندگان و صورتحساب قراردادها"
        actions={<>
          <Button variant="soft" icon="download" onClick={() => exportCsv('invoices.csv', [
            { label: 'شماره', value: (r) => r.number }, { label: 'نوع', value: (r) => KIND_LABEL[r.kind] }, { label: 'تاریخ', value: (r) => fmtDate(r.date) },
            { label: 'طرف حساب', value: (r) => r.party_name }, { label: 'مبلغ', value: (r) => r.total }, { label: 'پرداخت شده', value: (r) => r.paid },
            { label: 'مانده', value: (r) => r.remaining }, { label: 'وضعیت', value: (r) => STATUS[r.status]?.label }], rows)}>خروجی اکسل</Button>
          <Button variant="soft" icon="quote" onClick={() => nav('/quotes')}>پیش‌فاکتورها</Button>
          <Button variant="soft-red" icon="truck" onClick={() => nav('/invoices/new?kind=purchase')}>فاکتور خرید</Button>
          <Button icon="plus" onClick={() => nav('/invoices/new?kind=sale')}>فاکتور فروش</Button>
        </>} />
      <Tabs value={kind} onChange={(k) => setParams(k === 'all' ? {} : { kind: k })} items={[
        { value: 'all', label: 'همه', count: count('all') }, { value: 'sale', label: 'فروش', count: count('sale') },
        { value: 'purchase', label: 'خرید', count: count('purchase') }, { value: 'service', label: 'قراردادها', count: count('service') }]} />
      <div className="mini-stats">
        <div><span>جمع مبلغ</span><Money value={sum((r) => r.total)} /></div>
        <div><span>پرداخت شده</span><Money value={sum((r) => r.paid)} className="pos" /></div>
        <div><span>مانده</span><Money value={sum((r) => r.remaining)} className="neg" /></div>
        {(kind === 'sale' || kind === 'all') && <div><span>سود فروش</span><Money value={live.filter((r) => r.kind === 'sale').reduce((s, r) => s + r.total - r.cost, 0)} /></div>}
      </div>
      <Card>
        <div className="toolbar">
          <div className="search"><Icon name="search" size={17} /><Input placeholder="جستجو در شماره، نام، قرارداد..." value={q} onChange={(e) => setQ(e.target.value)} /></div>
          <div className="w-200"><Select value={status} onChange={setStatus} placeholder="همه وضعیت‌ها" options={[
            { value: 'open', label: 'باز (مانده‌دار)' }, { value: 'overdue', label: 'معوق' }, { value: 'paid', label: 'تسویه شده' }, { value: 'partial', label: 'پرداخت ناقص' }, { value: 'unpaid', label: 'پرداخت نشده' }, { value: 'cancelled', label: 'لغو شده' }]} /></div>
        </div>
        {rows.length ? (
          <div className="table-wrap">
            <table className="table hover">
              <thead><tr><th>شماره</th><th>تاریخ</th><th>طرف حساب</th><th>نوع</th><th className="num">مبلغ کل</th><th className="num">مانده</th><th>وضعیت</th><th /></tr></thead>
              <tbody>
                {rows.map((r) => (
                  <tr key={r.id} onClick={() => nav(`/invoices/${r.id}`)} className={r.cancelled ? 'muted-row' : ''}>
                    <td className="mono">{r.number}</td>
                    <td>{fmtDate(r.date)}</td>
                    <td><strong>{r.party_name}</strong>{r.contract_title && <div className="muted small">{r.contract_title}</div>}</td>
                    <td><span className={`kind kind-${r.kind}`}>{KIND_LABEL[r.kind]}</span></td>
                    <td className="num"><Money value={r.total} currency={false} /></td>
                    <td className="num">{r.remaining ? <Money value={r.remaining} currency={false} className={r.status.startsWith('overdue') ? 'neg' : ''} /> : '—'}</td>
                    <td><StatusBadge status={r.status} /></td>
                    <td className="actions" onClick={(e) => e.stopPropagation()}>
                      <Link className="icon-btn" to={`/invoices/${r.id}`} title="چاپ / مشاهده"><Icon name="print" size={16} /></Link>
                      <Link className="icon-btn" to={`/invoices/${r.id}/edit`} title="ویرایش"><Icon name="edit" size={16} /></Link>
                      {!r.cancelled && <button className="icon-btn danger" title={r.contract_id ? 'لغو' : 'حذف'} onClick={() => setDel(r)}><Icon name="trash" size={16} /></button>}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        ) : <Empty icon="invoice" title="فاکتوری پیدا نشد" text={data.length ? 'فیلترها را تغییر دهید.' : 'اولین فاکتور خود را بسازید.'} />}
      </Card>
      {del && <DeleteInvoiceModal invoice={del} onClose={() => setDel(null)} />}
    </div>
  );
}
