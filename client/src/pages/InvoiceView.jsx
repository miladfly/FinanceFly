import { useState } from 'react';
import { Link, useNavigate, useParams } from 'react-router-dom';
import { androidApp, api, isNative, swiftApp } from '../api.js';
import { useLookups } from '../App.jsx';
import { Badge, Button, Card, Loading, Money, StatusBadge, refreshAll, useData, useToast } from '../components/ui.jsx';
import { DeleteInvoiceModal, PaymentModal } from '../components/forms.jsx';
import Icon from '../components/Icon.jsx';
import { METHOD_LABEL, fmtDate, fmtDateLong, fmtMoney, moneyWords } from '../utils.js';
import { printInvoice, usePrintFit } from '../print.js';

export const TITLE = { sale: 'فاکتور فروش', purchase: 'فاکتور خرید', service: 'صورتحساب خدمات', quote: 'پیش‌فاکتور' };
const EN = { sale: 'SALES INVOICE', purchase: 'PURCHASE INVOICE', service: 'SERVICE INVOICE', quote: 'PROFORMA INVOICE' };

export default function InvoiceView() {
  const { id } = useParams();
  const { data: inv, reload } = useData(`/invoices/${id}`);
  const { settings } = useLookups();
  const [pay, setPay] = useState(false);
  const [del, setDel] = useState(false);
  usePrintFit(inv && settings ? `${inv.id}-${inv.items?.length}-${settings.logo ? 1 : 0}` : null);
  const toast = useToast();
  const nav = useNavigate();
  if (!inv) return <Loading />;
  const isPurchase = inv.kind === 'purchase';
  const cost = inv.items.reduce((s, i) => s + i.quantity * i.unit_cost, 0);

  const print = () => printInvoice(`${TITLE[inv.kind]} ${inv.number || ''} - ${inv.party?.name || ''}`);

  return (
    <div className="page">
      <div className="page-head no-print">
        <div>
          <Link to="/invoices" className="back"><Icon name="chevronR" size={16} /> فاکتورها</Link>
          <h1>{TITLE[inv.kind]} <bdi>{inv.number}</bdi></h1>
          <div className="row gap-s"><StatusBadge status={inv.status} />{inv.contract && <Badge tone="violet">{inv.contract.title}</Badge>}</div>
        </div>
        <div className="page-actions">
          {inv.cancelled ? (
            <Button variant="soft" icon="refresh" onClick={() => api.post(`/invoices/${id}/restore`).then(() => { refreshAll(); toast('بازگردانی شد'); })}>بازگردانی</Button>
          ) : <>
            {inv.remaining > 0 && <Button variant={isPurchase ? 'soft-red' : 'success'} icon={isPurchase ? 'arrowOut' : 'arrowIn'} onClick={() => setPay(true)}>{isPurchase ? 'ثبت پرداخت' : 'ثبت دریافت'}</Button>}
            {!isNative() && <Button icon="print" onClick={print}>چاپ / ذخیره PDF</Button>}
            <Button variant="soft" icon="edit" onClick={() => nav(`/invoices/${id}/edit`)}>ویرایش</Button>
            <Button variant="soft-danger" icon="trash" onClick={() => setDel(true)}>{inv.contract_id ? 'لغو' : 'حذف'}</Button>
          </>}
        </div>
      </div>

      <div className="invoice-layout">
        <div className="paper-wrap">
          <InvoicePaper inv={inv} settings={settings} />
          {isNative() ? <p className="muted small no-print print-tip"><Icon name="sparkle" size={14} /> برای چاپ یا PDF این فاکتور، آن را در نسخه وب (کامپیوتر یا Safari) باز کنید.</p> : (swiftApp()
            ? <p className="muted small no-print print-tip"><Icon name="sparkle" size={14} /> {androidApp()
              ? 'در پنجره چاپ، چاپگر را انتخاب کنید یا «Save as PDF» را بزنید و فایل PDF فاکتور را برای مشتری بفرستید.'
              : 'در پنجره چاپ می‌توانید با AirPrint چاپ کنید، یا با دکمه اشتراک‌گذاری، PDF فاکتور را برای مشتری بفرستید.'}</p>
            : <p className="muted small no-print print-tip"><Icon name="sparkle" size={14} /> برای فایل PDF، در پنجره چاپ گزینه «Save as PDF» یا «Microsoft Print to PDF» را انتخاب کنید.</p>)}
        </div>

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
                  <li key={`${p.id}-${p.allocated}`}><div className="grow"><strong>{fmtDate(p.date)}</strong><span className="muted small">{METHOD_LABEL[p.method]}{p.reference ? ` · ${p.reference}` : ''}</span></div><Money value={p.allocated} /></li>
                ))}
              </ul>
            ) : <p className="muted small mt">هنوز پرداختی ثبت نشده.</p>}
          </Card>
          {inv.kind === 'sale' && cost > 0 && (
            <Card title="سود فروش" icon="trend" subtitle="فقط برای شما؛ در چاپ نمایش داده نمی‌شود">
              <div className="pay-summary">
                <div><span>بهای خرید</span><Money value={cost} /></div>
                <div><span>سود ناخالص</span><Money value={inv.subtotal - inv.discount - cost} className="pos" /></div>
                <div><span>حاشیه سود</span><b>{inv.subtotal - inv.discount ? Math.round(((inv.subtotal - inv.discount - cost) / (inv.subtotal - inv.discount)) * 100) : 0}٪</b></div>
              </div>
            </Card>
          )}
          {inv.kind === 'service' && inv.shares.length > 0 && (
            <Card title="سهم شرکا" icon="handshake" subtitle={inv.receiver_name ? `واریز به حساب: ${inv.receiver_name}` : undefined}>
              <ul className="list compact">
                {inv.shares.map((s) => <li key={s.partner_id}><div className="grow"><strong>{s.name}</strong><span className="muted small">{+Number(s.percent).toFixed(2)}٪</span></div><Money value={Math.round((inv.total * s.percent) / 100)} /></li>)}
              </ul>
            </Card>
          )}
          {!settings.logo && (
            <Card title="فاکتور حرفه‌ای‌تر" icon="sparkle">
              <p className="muted small">در <Link to="/settings" className="link-btn">تنظیمات</Link> لوگو، شعار، شماره کارت/شبا و متن پایین فاکتور را وارد کنید تا روی فاکتور چاپی بیاید.</p>
            </Card>
          )}
        </aside>
      </div>
      {pay && <PaymentModal direction={isPurchase ? 'out' : 'in'} partyId={inv.party_id} invoiceId={inv.id} amount={inv.remaining} partnerId={isPurchase ? undefined : inv.receiver_partner_id} onClose={() => { setPay(false); reload(); }} />}
      {del && <DeleteInvoiceModal invoice={inv} onClose={() => setDel(false)} onDone={() => (inv.contract_id ? reload() : nav('/invoices'))} />}
    </div>
  );
}

export function InvoicePaper({ inv, settings }) {
  const isPurchase = inv.kind === 'purchase';
  const isQuote = inv.kind === 'quote';
  const cur = settings.currency || 'تومان';
  const tax = inv.total - (inv.subtotal - inv.discount);
  const biz = settings.business_name || 'FinanceFly';
  const me = { title: isPurchase ? 'خریدار' : 'فروشنده', name: biz, lines: [
    settings.economic_code && ['شناسه / کد اقتصادی', settings.economic_code], settings.phone && ['تلفن', settings.phone],
    settings.email && ['ایمیل', settings.email], settings.address && ['آدرس', settings.address]].filter(Boolean) };
  const p = inv.party || {};
  const them = { title: isPurchase ? 'فروشنده' : 'خریدار', name: p.name, lines: [
    p.contact_person && ['رابط', p.contact_person], p.national_id && ['شناسه / کد اقتصادی', p.national_id], p.phone && ['تلفن', p.phone],
    p.email && ['ایمیل', p.email], p.address && ['آدرس', p.address]].filter(Boolean) };
  const parties = isPurchase ? [them, me] : [me, them];
  const paidFull = !isQuote && !inv.cancelled && inv.total > 0 && inv.paid >= inv.total;

  return (
    <article className={`inv inv-${inv.kind}`}>
      {paidFull && <div className="inv-stamp">پرداخت شد</div>}
      {inv.cancelled ? <div className="inv-stamp void">لغو شده</div> : null}
      <header className="inv-top">
        <div className="inv-brand">
          {settings.logo ? <img src={settings.logo} alt="" className="inv-logo" /> : <img src="/favicon.svg" alt="" className="inv-logo" />}
          <div>
            <h2>{biz}</h2>
            {settings.tagline && <p>{settings.tagline}</p>}
            {settings.website && <p className="ltr-inline">{settings.website}</p>}
          </div>
        </div>
        <div className="inv-title">
          <h1>{TITLE[inv.kind]}</h1>
          <span>{EN[inv.kind]}</span>
        </div>
      </header>

      <section className="inv-meta">
        <div><span>شماره</span><b><bdi>{inv.number || '—'}</bdi></b></div>
        <div><span>تاریخ صدور</span><b>{fmtDate(inv.date)}</b><small>{fmtDateLong(inv.date)}</small></div>
        <div><span>{inv.due_date ? (isQuote ? 'اعتبار تا' : 'مهلت پرداخت') : 'نوع'}</span><b>{inv.due_date ? fmtDate(inv.due_date) : inv.kind === 'service' ? 'خدمات' : 'کالا و خدمات'}</b></div>
        <div className="accent"><span>{isQuote ? 'مبلغ کل' : 'مبلغ قابل پرداخت'}</span><b>{fmtMoney(inv.total)}</b><small>{cur}</small></div>
      </section>

      <section className="inv-parties">
        {parties.map((x) => (
          <div key={x.title} className="inv-party">
            <span className="inv-label">{x.title}</span>
            <strong>{x.name || '—'}</strong>
            {x.lines.map(([k, v]) => <div key={k} className="inv-line"><span>{k}:</span> <bdi>{v}</bdi></div>)}
          </div>
        ))}
      </section>

      <table className="inv-table">
        <thead><tr><th className="c">ردیف</th><th>شرح کالا / خدمات</th><th className="n">تعداد</th><th className="n">قیمت واحد ({cur})</th><th className="n">مبلغ ({cur})</th></tr></thead>
        <tbody>
          {inv.items.map((it, i) => (
            <tr key={it.id}>
              <td className="c">{i + 1}</td>
              <td>{it.description}</td>
              <td className="n">{+it.quantity}</td>
              <td className="n">{fmtMoney(it.unit_price)}</td>
              <td className="n"><b>{fmtMoney(it.quantity * it.unit_price)}</b></td>
            </tr>
          ))}
        </tbody>
      </table>

      <section className="inv-bottom">
        <div className="inv-info">
          {settings.bank_info && (
            <div className="inv-box">
              <span className="inv-label">اطلاعات پرداخت</span>
              <BidiLines text={settings.bank_info} />
            </div>
          )}
          {isQuote && (
            <div className="inv-box">
              <span className="inv-label">شرایط</span>
              <div className="inv-line">این سند پیش‌فاکتور است و فاکتور نهایی پس از تأیید شما صادر می‌شود.</div>
              {inv.due_date && <div className="inv-line">قیمت‌ها تا تاریخ <b>{fmtDate(inv.due_date)}</b> معتبر است.</div>}
            </div>
          )}
          {inv.notes && (
            <div className="inv-box">
              <span className="inv-label">توضیحات</span>
              <BidiLines text={inv.notes} />
            </div>
          )}
          {inv.paid > 0 && !paidFull && (
            <div className="inv-box">
              <span className="inv-label">وضعیت پرداخت</span>
              <div className="inv-line"><span>پرداخت شده:</span> <b>{fmtMoney(inv.paid)}</b> {cur}</div>
              <div className="inv-line"><span>مانده:</span> <b>{fmtMoney(inv.remaining)}</b> {cur}</div>
            </div>
          )}
        </div>
        <div className="inv-totals">
          <div><span>جمع اقلام</span><b>{fmtMoney(inv.subtotal)}</b></div>
          {inv.discount > 0 && <div><span>تخفیف</span><b>− {fmtMoney(inv.discount)}</b></div>}
          {tax > 0 && <div><span>مالیات و عوارض ({+inv.tax_percent}٪)</span><b>{fmtMoney(tax)}</b></div>}
          <div className="grand"><span>مبلغ کل</span><b>{fmtMoney(inv.total)} <small>{cur}</small></b></div>
          <div className="words">به حروف: {moneyWords(inv.total) || 'صفر'} {cur}</div>
        </div>
      </section>

      <section className="inv-signs">
        <div><span>مهر و امضای فروشنده</span></div>
        <div><span>{isQuote ? 'تأیید و امضای خریدار' : 'امضای خریدار'}</span></div>
      </section>

      <footer className="inv-foot">
        {settings.invoice_footer && <BidiLines text={settings.invoice_footer} />}
        <div className="inv-foot-line">
          <span>{biz}</span>
          {settings.phone && <span><bdi>{settings.phone}</bdi></span>}
          <span>با سپاس از اعتماد شما</span>
        </div>
      </footer>
    </article>
  );
}

// card, account and phone numbers written in groups stay left-to-right inside Persian lines
const isolateNumbers = (s) => s.replace(/(?:[A-Za-z]{2} ?)?[0-9۰-۹]+(?:[ \-–][0-9۰-۹]+)+/g, (found) => {
  const digits = found.replace(/[^0-9۰-۹]/g, '').length;
  const groups = found.split(/[ \-–]/).filter(Boolean).length;
  const phone = /^[0۰]/.test(found) && digits >= 7;
  return groups >= 3 || digits >= 9 || phone ? `\u2066${found}\u2069` : found;
});

// keeps numbers like card numbers / IBAN in the right order inside RTL lines ("label: value")
function BidiLines({ text }) {
  return (
    <div className="bidi-lines">
      {String(text).split('\n').map((raw, i) => {
        const line = isolateNumbers(raw);
        const m = line.match(/^([^:：]*[:：])\s*(.*)$/);
        return m ? <div key={i}>{m[1]} <bdi dir="auto">{m[2]}</bdi></div> : <div key={i}><bdi dir="auto">{line || '\u00a0'}</bdi></div>;
      })}
    </div>
  );
}
