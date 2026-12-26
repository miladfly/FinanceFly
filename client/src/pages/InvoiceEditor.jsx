import { useEffect, useMemo, useState } from 'react';
import { useLocation, useNavigate, useParams, useSearchParams } from 'react-router-dom';
import { api } from '../api.js';
import { useLookups } from '../App.jsx';
import { Button, Card, DatePicker, Field, Input, Loading, Money, MoneyInput, PageHeader, Segmented, Select, Textarea, refreshAll, useToast } from '../components/ui.jsx';
import { PartnerSelect, PartyPicker } from '../components/forms.jsx';
import Icon from '../components/Icon.jsx';
import { METHOD_LABEL, addDays, fmtMoney, parseNumber, todayIso } from '../utils.js';

const emptyItem = () => ({ description: '', quantity: 1, unit_price: '', unit_cost: '' });

export default function InvoiceEditor() {
  const { id } = useParams();
  const [params] = useSearchParams();
  const nav = useNavigate();
  const toast = useToast();
  const { parties, partners } = useLookups();
  const self = partners.find((p) => p.is_self);
  const [v, setV] = useState(null);
  const [busy, setBusy] = useState(false);
  const [dueTouched, setDueTouched] = useState(false);
  const isQuote = useLocation().pathname.startsWith('/quotes');
  const base = isQuote ? '/quotes' : '/invoices';

  useEffect(() => {
    if (id) {
      api.get(`${base}/${id}`).then((inv) => { setV({ ...inv, items: inv.items.length ? inv.items : [emptyItem()] }); setDueTouched(true); });
    } else if (isQuote) {
      // a pro-forma invoice is valid for one week by default
      setV({ kind: 'quote', party_id: params.get('party') || '', date: todayIso(), due_date: addDays(todayIso(), 7), items: [emptyItem()], discount: '', tax_percent: 0, notes: '' });
      setDueTouched(true);
    } else {
      setV({ kind: params.get('kind') || 'sale', party_id: params.get('party') || '', date: todayIso(), due_date: '', items: [emptyItem()], discount: '', tax_percent: 0, notes: '',
        pay_now: '', pay_method: 'transfer', receiver_partner_id: '' });
    }
  }, [id, isQuote]);
  useEffect(() => { if (v && !v.receiver_partner_id && self) setV((s) => ({ ...s, receiver_partner_id: self.id })); }, [self, v?.kind]);

  // credit purchases: auto due date from supplier credit days
  useEffect(() => {
    if (!v || dueTouched || !v.party_id) return;
    const p = parties.find((x) => x.id === Number(v.party_id));
    if (p?.credit_days) setV((s) => ({ ...s, due_date: addDays(s.date, Number(p.credit_days)) }));
  }, [v?.party_id, v?.date, parties]);

  const totals = useMemo(() => {
    if (!v) return {};
    const subtotal = v.items.reduce((s, it) => s + Number(it.quantity || 0) * parseNumber(it.unit_price), 0);
    const cost = v.items.reduce((s, it) => s + Number(it.quantity || 0) * parseNumber(it.unit_cost), 0);
    const discount = parseNumber(v.discount);
    const tax = Math.round((subtotal - discount) * (Number(v.tax_percent || 0) / 100));
    const total = Math.round(subtotal - discount + tax);
    return { subtotal, cost, discount, tax, total, profit: total - tax - cost };
  }, [v]);

  if (!v) return <Loading />;
  const set = (k, val) => setV((s) => ({ ...s, [k]: val }));
  const setItem = (i, k, val) => setV((s) => ({ ...s, items: s.items.map((it, idx) => (idx === i ? { ...it, [k]: val } : it)) }));
  const isSale = v.kind === 'sale' || isQuote;
  const isPurchase = v.kind === 'purchase';

  const save = async (e) => {
    e.preventDefault();
    setBusy(true);
    try {
      const r = id ? await api.put(`${base}/${id}`, v) : await api.post(base, v);
      toast(isQuote ? 'پیش‌فاکتور ذخیره شد' : 'فاکتور ذخیره شد');
      refreshAll();
      nav(`${base}/${id || r.id}`, { replace: true });
    } catch (x) { toast(x.message, 'error'); } finally { setBusy(false); }
  };

  return (
    <form className="page" onSubmit={save}>
      <PageHeader title={isQuote ? (id ? `ویرایش پیش‌فاکتور ${v.number || ''}` : 'پیش‌فاکتور جدید') : id ? `ویرایش فاکتور ${v.number || ''}` : 'فاکتور جدید'}
        subtitle={isQuote ? 'قیمت پیشنهادی برای مشتری؛ تا وقتی به فاکتور تبدیل نشود، در حساب‌ها اثری ندارد' : isPurchase ? 'خرید قطعه/کالا از تامین‌کننده (نقدی یا اعتباری)' : isSale ? 'فروش قطعه/کالا یا خدمات به مشتری' : 'صورتحساب خدمات / قرارداد'}
        actions={<><Button variant="ghost" type="button" onClick={() => nav(-1)}>انصراف</Button><Button type="submit" icon="check" loading={busy}>{isQuote ? 'ذخیره پیش‌فاکتور' : 'ذخیره فاکتور'}</Button></>} />
      <div className="editor">
        <div className="editor-main">
          <Card>
            <div className="form-grid">
              {!id && !isQuote && (
                <Field label="نوع فاکتور" span={2}>
                  <Segmented value={v.kind} onChange={(x) => set('kind', x)} items={[
                    { value: 'sale', label: 'فروش', icon: 'arrowIn', tone: 'green' }, { value: 'purchase', label: 'خرید', icon: 'arrowOut', tone: 'red' }, { value: 'service', label: 'خدمات / قرارداد', icon: 'contract' }]} />
                </Field>
              )}
              <Field label={isPurchase ? 'تامین‌کننده *' : 'مشتری *'} span={2}>
                <PartyPicker value={v.party_id} onChange={(x) => set('party_id', x)} kinds={isPurchase ? ['supplier', 'both'] : ['customer', 'both']} defaultKind={isPurchase ? 'supplier' : 'customer'} />
              </Field>
              <Field label="تاریخ *"><DatePicker value={v.date} onChange={(x) => set('date', x)} /></Field>
              <Field label={isQuote ? 'اعتبار تا' : isPurchase ? 'سررسید پرداخت (اعتباری)' : 'مهلت پرداخت'} hint={isQuote ? 'قیمت‌ها تا این تاریخ معتبر است' : isPurchase ? 'برای خرید اعتباری؛ در داشبورد یادآوری می‌شود' : undefined}>
                <DatePicker value={v.due_date} onChange={(x) => { setDueTouched(true); set('due_date', x); }} clearable placeholder="ندارد" />
              </Field>
              <Field label={isQuote ? 'شماره پیش‌فاکتور' : 'شماره فاکتور'} hint="خالی = خودکار"><Input className="input ltr" value={v.number || ''} onChange={(e) => set('number', e.target.value)} /></Field>
              {!isPurchase && !isQuote && (
                <Field label="پول به حساب چه کسی واریز می‌شود؟"><PartnerSelect value={v.receiver_partner_id} onChange={(x) => set('receiver_partner_id', x)} /></Field>
              )}
            </div>
          </Card>

          <Card title="اقلام" icon="box">
            <div className="items">
              <div className={`item-row head ${isSale ? 'with-cost' : ''}`}>
                <span>#</span><span>شرح کالا / خدمات</span><span>تعداد</span><span>{isPurchase ? 'قیمت خرید واحد' : 'قیمت واحد'}</span>
                {isSale && <span>قیمت خرید واحد</span>}<span>جمع</span><span />
              </div>
              {v.items.map((it, i) => (
                <div className={`item-row ${isSale ? 'with-cost' : ''}`} key={i}>
                  <span className="idx">{i + 1}</span>
                  <input className="input" placeholder="مثلاً سوییچ سیسکو ۲۴ پورت" value={it.description} onChange={(e) => setItem(i, 'description', e.target.value)} />
                  <input className="input ltr" type="number" min="0" step="any" title="تعداد" placeholder="تعداد" value={it.quantity} onChange={(e) => setItem(i, 'quantity', e.target.value)} />
                  <MoneyInput value={it.unit_price} onChange={(x) => setItem(i, 'unit_price', x)} showWords={false} placeholder={isPurchase ? 'قیمت خرید' : 'قیمت واحد'} />
                  {isSale && <MoneyInput value={it.unit_cost} onChange={(x) => setItem(i, 'unit_cost', x)} showWords={false} placeholder="قیمت خرید (برای سود)" />}
                  <span className="line-total">{fmtMoney(Number(it.quantity || 0) * parseNumber(it.unit_price))}</span>
                  <button type="button" className="icon-btn" disabled={v.items.length === 1} onClick={() => set('items', v.items.filter((_, idx) => idx !== i))}><Icon name="trash" size={15} /></button>
                </div>
              ))}
              <button type="button" className="add-row" onClick={() => set('items', [...v.items, emptyItem()])}><Icon name="plus" size={16} /> افزودن ردیف</button>
            </div>
          </Card>
          <Card><Field label="توضیحات"><Textarea value={v.notes || ''} onChange={(e) => set('notes', e.target.value)} /></Field></Card>
        </div>

        <aside className="editor-side">
          <Card title={isQuote ? 'جمع پیش‌فاکتور' : 'جمع فاکتور'} className="sticky">
            <div className="sum-lines">
              <div><span>جمع اقلام</span><Money value={totals.subtotal} /></div>
              <div className="inline-field"><span>تخفیف</span><MoneyInput value={v.discount} onChange={(x) => set('discount', x)} showWords={false} /></div>
              <div className="inline-field"><span>مالیات/ارزش افزوده ٪</span><input className="input ltr" type="number" min="0" step="0.5" value={v.tax_percent} onChange={(e) => set('tax_percent', e.target.value)} /></div>
              {totals.tax > 0 && <div><span>مبلغ مالیات</span><Money value={totals.tax} /></div>}
              <div className="grand"><span>مبلغ قابل پرداخت</span><Money value={totals.total} /></div>
              {isSale && totals.cost > 0 && (
                <div className={`profit ${totals.profit >= 0 ? 'pos' : 'neg'}`}><span>{isQuote ? 'سود پیش‌بینی‌شده' : 'سود این فاکتور'}</span><Money value={totals.profit} /></div>
              )}
            </div>
            {!id && !isQuote && (
              <div className="sub-panel">
                <div className="sub-title"><Icon name="wallet" size={16} /> {isPurchase ? 'پرداخت همزمان' : 'دریافت همزمان'}</div>
                <p className="muted small">اگر بخشی یا همه مبلغ همین الان {isPurchase ? 'پرداخت' : 'دریافت'} شده وارد کنید؛ وگرنه {isPurchase ? 'اعتباری (بدهی شما)' : 'نسیه (طلب شما)'} ثبت می‌شود.</p>
                <div className="row gap-s wrap">
                  <button type="button" className="chip" onClick={() => set('pay_now', totals.total)}>کل مبلغ</button>
                  <button type="button" className="chip" onClick={() => set('pay_now', '')}>هیچ</button>
                </div>
                <MoneyInput value={v.pay_now} onChange={(x) => set('pay_now', x)} />
                {Number(v.pay_now) > 0 && <Select value={v.pay_method} onChange={(x) => set('pay_method', x)} options={Object.entries(METHOD_LABEL).filter(([k]) => k !== 'cheque').map(([value, label]) => ({ value, label }))} />}
              </div>
            )}
          </Card>
        </aside>
      </div>
    </form>
  );
}
