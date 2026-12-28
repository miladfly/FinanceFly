import { useState } from 'react';
import { Link, useNavigate, useParams } from 'react-router-dom';
import { androidApp, api, isNative, swiftApp } from '../api.js';
import { useLookups } from '../App.jsx';
import { Button, Card, Loading, Money, Segmented, refreshAll, useConfirm, useData, useToast } from '../components/ui.jsx';
import Icon from '../components/Icon.jsx';
import { fmtDate } from '../utils.js';
import { printInvoice, usePrintFit } from '../print.js';
import { InvoicePaper } from './InvoiceView.jsx';
import { QuoteBadge } from './Quotes.jsx';

export default function QuoteView() {
  const { id } = useParams();
  const { data: q, reload } = useData(`/quotes/${id}`);
  const { settings } = useLookups();
  const toast = useToast();
  const confirm = useConfirm();
  const nav = useNavigate();
  const [busy, setBusy] = useState(false);
  usePrintFit(q && settings ? `${q.id}-${q.items?.length}-${settings.logo ? 1 : 0}` : null);
  if (!q) return <Loading />;
  const cost = q.items.reduce((s, i) => s + i.quantity * i.unit_cost, 0);
  const converted = !!q.invoice;

  const print = () => printInvoice(`پیش‌فاکتور ${q.number || ''} - ${q.party?.name || ''}`);
  const setStatus = (status) => api.patch(`/quotes/${id}/status`, { status }).then(() => { reload(); refreshAll(); }).catch((e) => toast(e.message, 'error'));
  const convert = async () => {
    if (!(await confirm({ title: 'صدور فاکتور فروش', message: `از روی پیش‌فاکتور ${q.number} یک فاکتور فروش با تاریخ امروز صادر می‌شود و مبلغ آن به بدهی ${q.party?.name} اضافه می‌شود.`, ok: 'صدور فاکتور' }))) return;
    setBusy(true);
    try {
      const r = await api.post(`/quotes/${id}/convert`, {});
      toast('فاکتور فروش صادر شد');
      refreshAll();
      nav(`/invoices/${r.invoice_id}`);
    } catch (e) { toast(e.message, 'error'); } finally { setBusy(false); }
  };
  const remove = async () => {
    if (!(await confirm({ title: 'حذف پیش‌فاکتور', message: converted ? 'فقط پیش‌فاکتور حذف می‌شود؛ فاکتور صادرشده سر جایش می‌ماند.' : 'این پیش‌فاکتور حذف می‌شود.', ok: 'حذف', danger: true }))) return;
    await api.delete(`/quotes/${id}`);
    toast('حذف شد');
    refreshAll();
    nav('/quotes');
  };

  return (
    <div className="page">
      <div className="page-head no-print">
        <div>
          <Link to="/quotes" className="back"><Icon name="chevronR" size={16} /> پیش‌فاکتورها</Link>
          <h1>پیش‌فاکتور <bdi>{q.number}</bdi></h1>
          <div className="row gap-s"><QuoteBadge state={q.state} /></div>
        </div>
        <div className="page-actions">
          {!converted && <Button variant="success" icon="check" loading={busy} onClick={convert}>تبدیل به فاکتور فروش</Button>}
          {!isNative() && <Button icon="print" onClick={print}>چاپ / ذخیره PDF</Button>}
          {!converted && <Button variant="soft" icon="edit" onClick={() => nav(`/quotes/${id}/edit`)}>ویرایش</Button>}
          <Button variant="soft-danger" icon="trash" onClick={remove}>حذف</Button>
        </div>
      </div>

      <div className="invoice-layout">
        <div className="paper-wrap">
          <InvoicePaper inv={q} settings={settings} />
          <p className="muted small no-print print-tip"><Icon name="sparkle" size={14} /> {androidApp()
            ? 'در پنجره چاپ، چاپگر را انتخاب کنید یا «Save as PDF» را بزنید و فایل PDF پیش‌فاکتور را برای مشتری بفرستید.'
            : swiftApp()
            ? 'در پنجره چاپ می‌توانید با AirPrint چاپ کنید، یا با دکمه اشتراک‌گذاری، PDF پیش‌فاکتور را برای مشتری بفرستید.'
            : 'برای فایل PDF، در پنجره چاپ گزینه «Save as PDF» یا «Microsoft Print to PDF» را انتخاب کنید.'}</p>
        </div>

        <aside className="no-print side-stack">
          <Card title="پاسخ مشتری" icon="handshake">
            {converted ? (
              <div className="row gap-s wrap">
                <p className="muted small">این پیش‌فاکتور تأیید و به فاکتور فروش تبدیل شده است.</p>
                <Link className="btn btn-soft block" to={`/invoices/${q.invoice.id}`}><Icon name="invoice" size={16} /> مشاهده فاکتور <bdi>{q.invoice.number}</bdi></Link>
              </div>
            ) : (
              <>
                <Segmented value={q.status} onChange={setStatus} items={[
                  { value: 'sent', label: 'در انتظار' }, { value: 'accepted', label: 'تأیید', tone: 'green' }, { value: 'rejected', label: 'رد', tone: 'red' }]} />
                {q.state === 'expired' && <p className="muted small mt"><Icon name="clock" size={14} /> مهلت اعتبار ({fmtDate(q.valid_until)}) گذشته است. برای قیمت جدید، تاریخ «اعتبار تا» را ویرایش کنید.</p>}
                {q.status === 'accepted' && <p className="muted small mt">مشتری تأیید کرده؛ با «تبدیل به فاکتور فروش» فاکتور نهایی را صادر کنید.</p>}
              </>
            )}
          </Card>
          {cost > 0 && (
            <Card title="سود پیش‌بینی‌شده" icon="trend" subtitle="فقط برای شما؛ در چاپ نمایش داده نمی‌شود">
              <div className="pay-summary">
                <div><span>بهای خرید</span><Money value={cost} /></div>
                <div><span>سود ناخالص</span><Money value={q.subtotal - q.discount - cost} className="pos" /></div>
                <div><span>حاشیه سود</span><b>{q.subtotal - q.discount ? Math.round(((q.subtotal - q.discount - cost) / (q.subtotal - q.discount)) * 100) : 0}٪</b></div>
              </div>
            </Card>
          )}
          <Card title="یادآوری" icon="sparkle">
            <p className="muted small">پیش‌فاکتور در مانده حساب‌ها، داشبورد و سود اثری ندارد. فقط بعد از تبدیل به فاکتور، مشتری بدهکار می‌شود.</p>
          </Card>
        </aside>
      </div>
    </div>
  );
}
