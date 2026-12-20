import { useState } from 'react';
import { Link, useNavigate, useParams } from 'react-router-dom';
import { api } from '../api.js';
import { Badge, Button, Card, Empty, Loading, Money, StatusBadge, refreshAll, useConfirm, useData, useToast } from '../components/ui.jsx';
import { ContractModal, PartyModal, PaymentModal } from '../components/forms.jsx';
import Icon from '../components/Icon.jsx';
import { METHOD_LABEL, PARTY_KIND, exportCsv, fmtDate, fmtMoney } from '../utils.js';

export default function PartyDetail() {
  const { id } = useParams();
  const { data: p } = useData(`/parties/${id}`);
  const [modal, setModal] = useState(null);
  const nav = useNavigate();
  const confirm = useConfirm();
  const toast = useToast();
  if (!p) return <Loading />;
  const isCustomer = p.kind !== 'supplier';
  const isSupplier = p.kind !== 'customer';
  const remove = async () => {
    if (!(await confirm({ title: 'حذف طرف حساب', danger: true, ok: 'حذف', message: 'اگر تراکنشی داشته باشد، بایگانی می‌شود؛ در غیر این صورت حذف می‌شود.' }))) return;
    const r = await api.del(`/parties/${id}`);
    toast(r.archived ? 'بایگانی شد' : 'حذف شد'); refreshAll(); nav('/parties');
  };
  const entries = [...p.entries].reverse();
  return (
    <div className="page">
      <Link to="/parties" className="back"><Icon name="chevronR" size={16} /> مشتریان و تامین‌کنندگان</Link>
      <div className="party-hero">
        <div className="row gap">
          <span className={`avatar xl kind-${p.kind}`}>{p.name.replace(/^شرکت\s+/, '').slice(0, 1)}</span>
          <div>
            <h1>{p.name} {p.archived ? <Badge tone="gray">بایگانی</Badge> : null}</h1>
            <div className="muted row gap-s wrap">
              <span>{PARTY_KIND[p.kind]}</span>
              {p.contact_person && <span>· {p.contact_person}</span>}
              {p.phone && <a href={`tel:${p.phone}`} className="ltr">· {p.phone}</a>}
              {p.credit_days > 0 && <span>· مهلت تسویه {p.credit_days} روز</span>}
            </div>
          </div>
        </div>
        <div className={`balance-box ${p.balance > 0 ? 'debtor' : p.balance < 0 ? 'creditor' : 'zero'}`}>
          <span>{p.balance > 0 ? 'بدهکار به شما' : p.balance < 0 ? 'شما بدهکارید (بستانکار)' : 'حساب تسویه است'}</span>
          <Money value={Math.abs(p.balance)} />
        </div>
      </div>
      <div className="action-bar">
        {isCustomer && <Button variant="success" icon="arrowIn" onClick={() => setModal({ type: 'pay', direction: 'in' })}>ثبت دریافت</Button>}
        {isSupplier && <Button variant="soft-red" icon="arrowOut" onClick={() => setModal({ type: 'pay', direction: 'out' })}>ثبت پرداخت</Button>}
        {isCustomer && <Button variant="soft" icon="invoice" onClick={() => nav(`/invoices/new?kind=sale&party=${p.id}`)}>فاکتور فروش</Button>}
        {isSupplier && <Button variant="soft" icon="truck" onClick={() => nav(`/invoices/new?kind=purchase&party=${p.id}`)}>فاکتور خرید</Button>}
        {isCustomer && <Button variant="soft" icon="contract" onClick={() => setModal({ type: 'contract' })}>قرارداد جدید</Button>}
        <span className="grow" />
        <Button variant="ghost" icon="print" onClick={() => window.print()}>چاپ صورتحساب</Button>
        <Button variant="ghost" icon="edit" onClick={() => setModal({ type: 'edit' })}>ویرایش</Button>
        <Button variant="ghost" icon="trash" onClick={remove} />
      </div>
      <div className="mini-stats">
        {isCustomer && <div><span>جمع فروش و خدمات</span><Money value={p.sold} /></div>}
        {isCustomer && <div><span>دریافت شده</span><Money value={p.received} className="pos" /></div>}
        {isSupplier && <div><span>جمع خرید</span><Money value={p.bought} /></div>}
        {isSupplier && <div><span>پرداخت شده</span><Money value={p.paid} className="neg" /></div>}
      </div>

      {p.contracts.length > 0 && (
        <Card title="قراردادها" icon="contract">
          <ul className="list">
            {p.contracts.map((c) => (
              <li key={c.id}>
                <div className="grow"><strong>{c.title}</strong><span className="muted small">سررسید {c.billing_day} ام · از {fmtDate(c.start_date)}</span></div>
                <Money value={c.amount} />
                {c.active ? <Badge tone="green" dot>فعال</Badge> : <Badge tone="gray">متوقف</Badge>}
              </li>
            ))}
          </ul>
        </Card>
      )}

      <Card title="گردش حساب" icon="file" subtitle="بدهکار: مبالغی که طرف حساب باید بپردازد · بستانکار: مبالغی که پرداخته"
        actions={<Button size="sm" variant="ghost" icon="download" onClick={() => exportCsv(`ledger-${p.name}.csv`, [
          { label: 'تاریخ', value: (e) => (e.type === 'opening' ? '' : fmtDate(e.date)) }, { label: 'شرح', value: (e) => e.title }, { label: 'بدهکار', value: (e) => e.debit },
          { label: 'بستانکار', value: (e) => e.credit }, { label: 'مانده', value: (e) => e.balance }], p.entries)}>اکسل</Button>}>
        {entries.length ? (
          <div className="table-wrap">
            <table className="table ledger">
              <thead><tr><th>تاریخ</th><th>شرح</th><th className="num">بدهکار</th><th className="num">بستانکار</th><th className="num">مانده</th><th>تشخیص</th></tr></thead>
              <tbody>
                {entries.map((e, i) => (
                  <tr key={i} className={e.bounced ? 'muted-row' : ''}>
                    <td>{e.type === 'opening' ? '—' : fmtDate(e.date)}</td>
                    <td>
                      {e.type === 'invoice' ? <Link to={`/invoices/${e.id}`}>{e.title}</Link> : e.title}
                      {e.type === 'payment' && <span className="muted small"> · {METHOD_LABEL[e.method]}{e.reference ? ` · ${e.reference}` : ''}</span>}
                      {e.status && <> <StatusBadge status={e.status} /></>}
                    </td>
                    <td className="num">{e.debit ? fmtMoney(e.debit) : ''}</td>
                    <td className="num">{e.credit ? fmtMoney(e.credit) : ''}</td>
                    <td className="num"><b>{fmtMoney(Math.abs(e.balance))}</b></td>
                    <td>{e.balance > 0 ? <span className="neg small">بد</span> : e.balance < 0 ? <span className="small amber">بس</span> : <span className="muted small">—</span>}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        ) : <Empty icon="file" title="هنوز گردشی ندارد" />}
      </Card>
      {p.notes && <Card title="یادداشت"><p className="pre">{p.notes}</p></Card>}

      {modal?.type === 'pay' && <PaymentModal direction={modal.direction} partyId={p.id} onClose={() => setModal(null)} />}
      {modal?.type === 'edit' && <PartyModal party={p} onClose={() => setModal(null)} />}
      {modal?.type === 'contract' && <ContractModal partyId={p.id} onClose={() => setModal(null)} />}
    </div>
  );
}
