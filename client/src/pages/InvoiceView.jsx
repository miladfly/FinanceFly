import { useState } from 'react';
import { Link, useNavigate, useParams } from 'react-router-dom';
import { api } from '../api.js';
import { useLookups } from '../App.jsx';
import { Badge, Button, Card, Loading, Money, StatusBadge, refreshAll, useConfirm, useData, useToast } from '../components/ui.jsx';
import { PaymentModal } from '../components/forms.jsx';
import Icon from '../components/Icon.jsx';
import { KIND_LABEL, METHOD_LABEL, fmtDate, fmtMoney, moneyWords } from '../utils.js';

const TITLE = { sale: 'فاکتور فروش', purchase: 'فاکتور خرید', service: 'صورتحساب خدمات' };

export default function InvoiceView() {
  const { id } = useParams();
  const { data: inv, reload } = useData(`/invoices/${id}`);
  const { settings } = useLookups();
  const [pay, setPay] = useState(false);
  const confirm = useConfirm();
  const toast = useToast();
  const nav = useNavigate();
  if (!inv) return <Loading />;
  const isPurchase = inv.kind === 'purchase';
  const tax = inv.total - (inv.subtotal - inv.discount);
  const cost = inv.items.reduce((s, i) => s + i.quantity * i.unit_cost, 0);

  const remove = async () => {
    const ok = await confirm({ title: inv.contract_id ? 'لغو صورتحساب' : 'حذف فاکتور', danger: true, ok: inv.contract_id ? 'لغو کن' : 'حذف کن',
      message: inv.contract_id ? 'این صورتحساب قرارداد لغو می‌شود و دیگر در بدهی مشتری حساب نمی‌شود.' : 'فاکتور حذف شود؟ پرداخت‌های مرتبط باقی می‌مانند و به فاکتورهای دیگر تخصیص می‌یابند.' });
    if (!ok) return;
    await api.del(`/invoices/${id}`);
    toast(inv.contract_id ? 'صورتحساب لغو شد' : 'فاکتور حذف شد');
    refreshAll();
    if (inv.contract_id) reload(); else nav('/invoices');
  };

  return (
    <div className="page">
      <div className="page-head no-print">
        <div>
          <Link to="/invoices" className="back"><Icon name="chevronR" size={16} /> فاکتورها</Link>
          <h1>{TITLE[inv.kind]} {inv.number}</h1>
          <div className="row gap-s"><StatusBadge status={inv.status} />{inv.contract && <Badge tone="violet">{inv.contract.title}</Badge>}</div>
        </div>
        <div className="page-actions">
          {inv.cancelled ? (
            <Button variant="soft" icon="refresh" onClick={() => api.post(`/invoices/${id}/restore`).then(() => { refreshAll(); toast('بازگردانی شد'); })}>بازگردانی</Button>
          ) : <>
            {inv.remaining > 0 && <Button variant={isPurchase ? 'soft-red' : 'success'} icon={isPurchase ? 'arrowOut' : 'arrowIn'} onClick={() => setPay(true)}>{isPurchase ? 'ثبت پرداخت' : 'ثبت دریافت'}</Button>}
            <Button variant="soft" icon="print" onClick={() => window.print()}>چاپ / PDF</Button>
            <Button variant="soft" icon="edit" onClick={() => nav(`/invoices/${id}/edit`)}>ویرایش</Button>
            <Button variant="ghost" icon="trash" onClick={remove}>{inv.contract_id ? 'لغو' : 'حذف'}</Button>
          </>}
        </div>
      </div>

      <div className="invoice-layout">
        <article className="paper">
          <header className="paper-head">
            <div>
              <div className="paper-brand"><img src="/favicon.svg" alt="" width="40" /><div><h2>{settings.business_name || 'FinanceFly'}</h2>
                <p>{[settings.phone, settings.address].filter(Boolean).join(' · ')}</p>{settings.economic_code && <p>کد اقتصادی: {settings.economic_code}</p>}</div></div>
            </div>
            <div className="paper-meta">
              <h3>{TITLE[inv.kind]}</h3>
              <div><span>شماره:</span> <b className="mono">{inv.number}</b></div>
              <div><span>تاریخ:</span> <b>{fmtDate(inv.date)}</b></div>
              {inv.due_date && <div><span>سررسید:</span> <b>{fmtDate(inv.due_date)}</b></div>}
            </div>
          </header>
          <section className="paper-party">
            <span>{isPurchase ? 'فروشنده' : 'خریدار'}:</span>
            <Link to={`/parties/${inv.party_id}`}><b>{inv.party?.name}</b></Link>
            {inv.party?.national_id && <span>شناسه: {inv.party.national_id}</span>}
            {inv.party?.phone && <span>تلفن: {inv.party.phone}</span>}
            {inv.party?.address && <span>آدرس: {inv.party.address}</span>}
          </section>
          <table className="table paper-table">
            <thead><tr><th>#</th><th>شرح</th><th className="num">تعداد</th><th className="num">قیمت واحد</th><th className="num">مبلغ</th></tr></thead>
            <tbody>
              {inv.items.map((it, i) => (
                <tr key={it.id}><td>{i + 1}</td><td>{it.description}</td><td className="num">{it.quantity}</td><td className="num">{fmtMoney(it.unit_price)}</td><td className="num">{fmtMoney(it.quantity * it.unit_price)}</td></tr>
              ))}
            </tbody>
          </table>
          <div className="paper-totals">
            <div><span>جمع</span><b>{fmtMoney(inv.subtotal)}</b></div>
            {inv.discount > 0 && <div><span>تخفیف</span><b>{fmtMoney(inv.discount)}</b></div>}
            {tax > 0 && <div><span>مالیات ({inv.tax_percent}٪)</span><b>{fmtMoney(tax)}</b></div>}
            <div className="grand"><span>مبلغ کل ({settings.currency || 'تومان'})</span><b>{fmtMoney(inv.total)}</b></div>
            <div className="words">{moneyWords(inv.total)} {settings.currency || 'تومان'}</div>
          </div>
          {inv.notes && <p className="paper-notes">{inv.notes}</p>}
          {settings.invoice_footer && <p className="paper-footer">{settings.invoice_footer}</p>}
          <div className="signs"><div>امضای فروشنده</div><div>امضای خریدار</div></div>
        </article>

        <aside className="no-print side-stack">
          <Card title="وضعیت پرداخت" icon="wallet">
            <div className="pay-summary">
              <div><span>مبلغ کل</span><Money value={inv.total} /></div>
              <div><span>{isPurchase ? 'پرداخت شده' : 'دریافت شده'}</span><Money value={inv.paid} className="pos" /></div>
              <div><span>مانده</span><Money value={inv.remaining} className={inv.remaining ? 'neg' : ''} /></div>
            </div>
            <div className="progress"><span style={{ width: `${inv.total ? (inv.paid / inv.total) * 100 : 0}%` }} /></div>
            {inv.payments.length ? (
              <ul className="list compact">
                {inv.payments.map((p) => (
                  <li key={p.id}><div className="grow"><strong>{fmtDate(p.date)}</strong><span className="muted small">{METHOD_LABEL[p.method]}{p.reference ? ` · ${p.reference}` : ''}</span></div><Money value={p.allocated} /></li>
                ))}
              </ul>
            ) : <p className="muted small mt">هنوز پرداختی ثبت نشده.</p>}
          </Card>
          {inv.kind === 'sale' && cost > 0 && (
            <Card title="سود فروش" icon="trend">
              <div className="pay-summary">
                <div><span>بهای خرید</span><Money value={cost} /></div>
                <div><span>سود ناخالص</span><Money value={inv.subtotal - inv.discount - cost} className="pos" /></div>
                <div><span>حاشیه سود</span><b>{inv.subtotal ? Math.round(((inv.subtotal - inv.discount - cost) / (inv.subtotal - inv.discount)) * 100) : 0}٪</b></div>
              </div>
            </Card>
          )}
          {inv.kind === 'service' && inv.shares.length > 0 && (
            <Card title="سهم شرکا" icon="handshake" subtitle={inv.receiver_name ? `واریز به حساب: ${inv.receiver_name}` : undefined}>
              <ul className="list compact">
                {inv.shares.map((s) => <li key={s.partner_id}><div className="grow"><strong>{s.name}</strong><span className="muted small">{s.percent}٪</span></div><Money value={Math.round((inv.total * s.percent) / 100)} /></li>)}
              </ul>
            </Card>
          )}
        </aside>
      </div>
      {pay && <PaymentModal direction={isPurchase ? 'out' : 'in'} partyId={inv.party_id} invoiceId={inv.id} amount={inv.remaining} partnerId={isPurchase ? undefined : inv.receiver_partner_id} onClose={() => { setPay(false); reload(); }} />}
    </div>
  );
}
