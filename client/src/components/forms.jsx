import { useEffect, useMemo, useState } from 'react';
import { api } from '../api.js';
import { useLookups } from '../App.jsx';
import { Button, ComboBox, DatePicker, Field, Input, Modal, MoneyInput, Segmented, Select, Textarea, refreshAll, useForm, useToast, Money } from './ui.jsx';
import Icon from './Icon.jsx';
import { METHOD_LABEL, PARTY_KIND, fmtDate, fmtMoney, todayIso, KIND_LABEL } from '../utils.js';

const PALETTE = ['#6366f1', '#10b981', '#f59e0b', '#ec4899', '#06b6d4', '#8b5cf6', '#ef4444', '#84cc16'];

function useSubmit(onClose) {
  const toast = useToast();
  const [busy, setBusy] = useState(false);
  const run = async (fn, msg) => {
    setBusy(true);
    try {
      const r = await fn();
      toast(msg);
      refreshAll();
      onClose?.(r);
      return r;
    } catch (e) { toast(e.message, 'error'); } finally { setBusy(false); }
  };
  return [busy, run];
}

// ---------------- Party ----------------
export function PartyModal({ party, defaultKind = 'customer', initialName = '', onClose, onSaved }) {
  const { values: v, set, bind } = useForm(party || { name: initialName, kind: defaultKind, opening_balance: 0, credit_days: 0 });
  const [busy, run] = useSubmit((r) => { onSaved?.(r); onClose(); });
  const save = (e) => {
    e.preventDefault();
    run(() => (party ? api.put(`/parties/${party.id}`, v).then(() => ({ id: party.id })) : api.post('/parties', v)), 'ذخیره شد');
  };
  return (
    <Modal title={party ? 'ویرایش طرف حساب' : 'طرف حساب جدید'} onClose={onClose}
      footer={<><Button variant="ghost" onClick={onClose}>انصراف</Button><Button form="party-form" type="submit" loading={busy} icon="check">ذخیره</Button></>}>
      <form id="party-form" className="form-grid" onSubmit={save}>
        <Field label="نوع" span={2}>
          <Segmented value={v.kind} onChange={(x) => set('kind', x)} items={Object.entries(PARTY_KIND).map(([value, label]) => ({ value, label }))} />
        </Field>
        <Field label="نام شرکت / شخص *" span={2}><Input autoFocus {...bind('name')} required /></Field>
        <Field label="رابط / مسئول"><Input {...bind('contact_person')} /></Field>
        <Field label="تلفن"><Input className="input ltr" {...bind('phone')} /></Field>
        <Field label="ایمیل"><Input className="input ltr" {...bind('email')} /></Field>
        <Field label="شناسه ملی / کد اقتصادی"><Input className="input ltr" {...bind('national_id')} /></Field>
        <Field label="آدرس" span={2}><Input {...bind('address')} /></Field>
        <Field label="مانده از قبل" hint="مثبت یعنی او به شما بدهکار است؛ منفی یعنی شما بدهکارید">
          <MoneyInput value={v.opening_balance} onChange={(x) => set('opening_balance', x)} showWords={false} />
        </Field>
        <Field label="مهلت تسویه (روز)" hint="برای فاکتورهای اعتباری؛ سررسید خودکار">
          <Input type="number" min="0" className="input ltr" {...bind('credit_days')} />
        </Field>
        <Field label="یادداشت" span={2}><Textarea {...bind('notes')} /></Field>
      </form>
    </Modal>
  );
}

export function PartyPicker({ value, onChange, kinds = ['customer', 'supplier', 'both'], defaultKind }) {
  const { parties, reload } = useLookups();
  const [creating, setCreating] = useState(null);
  const options = parties.filter((p) => kinds.includes(p.kind) && (!p.archived || String(p.id) === String(value)))
    .map((p) => ({ value: p.id, label: p.name, hint: p.balance ? `${p.balance > 0 ? 'بدهکار' : 'بستانکار'} ${fmtMoney(Math.abs(p.balance))}` : '' }));
  return (
    <>
      <ComboBox options={options} value={value} onChange={onChange} placeholder="انتخاب طرف حساب" onCreate={(q) => setCreating(q)} createLabel="طرف حساب جدید" />
      {creating !== null && (
        <PartyModal initialName={creating} defaultKind={defaultKind || kinds[0]} onClose={() => setCreating(null)}
          onSaved={(r) => { reload(); if (r?.id) onChange(r.id); }} />
      )}
    </>
  );
}

export function PartnerSelect({ value, onChange, label }) {
  const { partners } = useLookups();
  return <Select value={value} onChange={(x) => onChange(x ? Number(x) : '')} placeholder={value ? undefined : '— انتخاب —'} options={partners.map((p) => ({ value: p.id, label: p.is_self ? `${p.name} (خودم)` : p.name }))} aria-label={label} />;
}

// ---------------- Payment ----------------
export function PaymentModal({ payment, direction = 'in', partyId, invoiceId, amount, partnerId, onClose }) {
  const { partners } = useLookups();
  const self = partners.find((p) => p.is_self)?.id;
  const { values: v, set, bind } = useForm(payment || {
    direction, party_id: partyId || '', invoice_id: invoiceId || '', amount: amount || '', date: todayIso(), method: 'transfer', partner_id: partnerId || self || '', cheque_status: 'pending',
  });
  const [openInvoices, setOpenInvoices] = useState([]);
  useEffect(() => {
    if (!v.party_id) { setOpenInvoices([]); return; }
    api.get(`/invoices?party_id=${v.party_id}`).then((rows) => setOpenInvoices(rows.filter((r) => !r.cancelled && (r.remaining > 0 || r.id === Number(v.invoice_id))
      && (v.direction === 'in' ? r.kind !== 'purchase' : r.kind === 'purchase'))));
  }, [v.party_id, v.direction]);
  useEffect(() => { if (!v.partner_id && self) set('partner_id', self); }, [self]);
  const [busy, run] = useSubmit(onClose);
  const selectedInv = openInvoices.find((i) => i.id === Number(v.invoice_id));

  // ---- settle partner shares together with this receipt ----
  // the invoice whose shares apply: the chosen one, otherwise the oldest open one (that is where auto-allocation goes first)
  const shareInv = selectedInv || [...openInvoices].filter((i) => i.remaining > 0).sort((a, b) => (a.date < b.date ? -1 : a.date > b.date ? 1 : a.id - b.id))[0];
  const shares = useMemo(() => { try { return JSON.parse(shareInv?.shares_json || '[]'); } catch { return []; } }, [shareInv?.id]);
  const holder = Number(v.partner_id);
  const pname = (id) => partners.find((p) => p.id === Number(id))?.name || '—';
  const proposed = useMemo(() => {
    const total = shares.reduce((x, y) => x + Number(y.percent), 0) || 100;
    return shares.filter((sh) => Number(sh.partner_id) !== holder && Number(sh.percent) > 0)
      .map((sh) => ({ from_partner_id: holder, to_partner_id: Number(sh.partner_id), amount: Math.round((Number(v.amount || 0) * Number(sh.percent)) / total), percent: sh.percent }));
  }, [shares, holder, v.amount]);
  const [settleOn, setSettleOn] = useState(false);
  const [settleRows, setSettleRows] = useState([]);
  useEffect(() => { setSettleRows(proposed.map((r) => ({ ...r, on: true }))); }, [proposed]);
  const canSettle = !payment && v.direction === 'in' && proposed.length > 0;
  const save = (e) => {
    e.preventDefault();
    const body = canSettle && settleOn ? { ...v, settlements: settleRows.filter((r) => r.on && Number(r.amount) > 0) } : v;
    const msg = v.direction === 'in' ? (body.settlements?.length ? 'دریافتی و تسویه شرکا ثبت شد' : 'دریافتی ثبت شد') : 'پرداختی ثبت شد';
    run(() => (payment ? api.put(`/payments/${payment.id}`, v) : api.post('/payments', body)), msg);
  };
  const isIn = v.direction === 'in';
  return (
    <Modal title={payment ? 'ویرایش تراکنش' : isIn ? 'ثبت دریافتی' : 'ثبت پرداختی'} subtitle={isIn ? 'پولی که از مشتری گرفته شده' : 'پولی که به تامین‌کننده پرداخت شده'} onClose={onClose}
      footer={<><Button variant="ghost" onClick={onClose}>انصراف</Button><Button form="pay-form" type="submit" loading={busy} icon="check" variant={isIn ? 'success' : 'danger'}>ذخیره</Button></>}>
      <form id="pay-form" className="form-grid" onSubmit={save}>
        <Field span={2}>
          <Segmented value={v.direction} onChange={(x) => { set('direction', x); set('invoice_id', ''); }} items={[
            { value: 'in', label: 'دریافت از مشتری', icon: 'arrowIn', tone: 'green' }, { value: 'out', label: 'پرداخت به تامین‌کننده', icon: 'arrowOut', tone: 'red' }]} />
        </Field>
        <Field label={isIn ? 'از طرف *' : 'به *'} span={2}>
          <PartyPicker value={v.party_id} onChange={(x) => { set('party_id', x); set('invoice_id', ''); }}
            kinds={isIn ? ['customer', 'both'] : ['supplier', 'both']} defaultKind={isIn ? 'customer' : 'supplier'} />
        </Field>
        <Field label="بابت فاکتور" span={2} hint="اگر خالی بماند، به‌صورت خودکار به قدیمی‌ترین فاکتورهای باز تخصیص داده می‌شود">
          <Select value={v.invoice_id} onChange={(x) => { set('invoice_id', x); const inv = openInvoices.find((i) => i.id === Number(x)); if (inv && !v.amount) set('amount', inv.remaining); if (inv?.receiver_partner_id && v.direction === 'in') set('partner_id', inv.receiver_partner_id); }}
            placeholder="— تخصیص خودکار —"
            options={openInvoices.map((i) => ({ value: i.id, label: `${KIND_LABEL[i.kind]} ${i.number || ''} — ${fmtDate(i.date)} — مانده ${fmtMoney(i.remaining)}${i.contract_title ? ` — ${i.contract_title}` : ''}` }))} />
        </Field>
        <Field label="مبلغ *" span={2}>
          <MoneyInput value={v.amount} onChange={(x) => set('amount', x)} />
          {selectedInv && selectedInv.remaining > 0 && Number(v.amount) !== selectedInv.remaining && (
            <button type="button" className="link-btn" onClick={() => set('amount', selectedInv.remaining)}>کل مانده: {fmtMoney(selectedInv.remaining)}</button>
          )}
        </Field>
        <Field label="تاریخ *"><DatePicker value={v.date} onChange={(x) => set('date', x)} /></Field>
        <Field label="روش"><Select value={v.method} onChange={(x) => set('method', x)} options={Object.entries(METHOD_LABEL).map(([value, label]) => ({ value, label }))} /></Field>
        <Field label={isIn ? 'به حساب چه کسی واریز شد؟' : 'چه کسی پرداخت کرد؟'} hint={isIn ? 'برای محاسبه سهم شرکا مهم است' : undefined}>
          <PartnerSelect value={v.partner_id} onChange={(x) => set('partner_id', x)} />
        </Field>
        <Field label="شماره پیگیری / مرجع"><Input className="input ltr" {...bind('reference')} /></Field>
        {canSettle && (
          <div className={`sub-panel span-2 settle-panel ${settleOn ? 'on' : ''}`}>
            <label className="check strong">
              <input type="checkbox" checked={settleOn} onChange={(e) => setSettleOn(e.target.checked)} />
              <Icon name="swap" size={16} /> تسویه سهم شرکا همزمان ثبت شود
            </label>
            {!settleOn && <p className="muted small">پول به حساب {pname(holder)} واریز شده؛ با زدن این تیک، سهم بقیه طبق درصد قرارداد{shareInv?.number ? ` (${shareInv.number})` : ''} همین الان تسویه‌شده ثبت می‌شود.</p>}
            {settleOn && (
              <div className="settle-rows">
                {settleRows.map((r, i) => {
                  const self = partners.find((p) => p.is_self)?.id;
                  const label = r.to_partner_id === self ? `${pname(r.from_partner_id)} سهم شما را پرداخت کرد`
                    : r.from_partner_id === self ? `پرداخت سهم ${pname(r.to_partner_id)}` : `${pname(r.from_partner_id)} سهم ${pname(r.to_partner_id)} را پرداخت کرد`;
                  return (
                    <div key={r.to_partner_id} className={`settle-row ${r.on ? '' : 'off'}`}>
                      <input type="checkbox" checked={r.on} onChange={(e) => setSettleRows(settleRows.map((x, j) => (j === i ? { ...x, on: e.target.checked } : x)))} />
                      <div className="grow"><strong>{label}</strong><span className="muted small">{pname(r.from_partner_id)} ← {pname(r.to_partner_id)} · {+Number(r.percent).toFixed(2)}٪</span></div>
                      <div className="settle-amt"><MoneyInput value={r.amount} showWords={false} disabled={!r.on}
                        onChange={(x) => setSettleRows(settleRows.map((y, j) => (j === i ? { ...y, amount: x } : y)))} /></div>
                    </div>
                  );
                })}
                {!selectedInv && <p className="muted small">درصدها از قدیمی‌ترین صورتحساب باز این شرکت{shareInv?.number ? ` (${shareInv.number})` : ''} گرفته شده است.</p>}
              </div>
            )}
          </div>
        )}
        {v.method === 'cheque' && (
          <div className="sub-panel span-2">
            <div className="sub-title"><Icon name="cheque" size={16} /> اطلاعات چک</div>
            <div className="form-grid">
              <Field label="شماره چک"><Input className="input ltr" {...bind('cheque_number')} /></Field>
              <Field label="بانک"><Input {...bind('cheque_bank')} /></Field>
              <Field label="تاریخ سررسید چک"><DatePicker value={v.cheque_due_date} onChange={(x) => set('cheque_due_date', x)} /></Field>
              <Field label="وضعیت"><Select value={v.cheque_status} onChange={(x) => set('cheque_status', x)} options={[{ value: 'pending', label: 'در انتظار وصول' }, { value: 'cleared', label: 'وصول شد' }, { value: 'bounced', label: 'برگشتی' }]} /></Field>
            </div>
          </div>
        )}
        <Field label="توضیحات" span={2}><Textarea {...bind('notes')} rows={2} /></Field>
      </form>
    </Modal>
  );
}

// ---------------- Contract ----------------
const INTERVALS = [{ value: 1, label: 'ماهانه' }, { value: 2, label: 'هر ۲ ماه' }, { value: 3, label: 'سه‌ماهه' }, { value: 6, label: 'شش‌ماهه' }, { value: 12, label: 'سالانه' }];

export function ContractModal({ contract, partyId, onClose }) {
  const { partners } = useLookups();
  const self = partners.find((p) => p.is_self);
  const { values: v, set, bind } = useForm(contract ? { ...contract, shares: contract.shares.map((s) => ({ partner_id: s.partner_id, percent: s.percent })) } : {
    party_id: partyId || '', title: 'پشتیبانی شبکه و سرور', amount: '', interval_months: 1, billing_day: 1, start_date: todayIso(), end_date: '',
    receiver_partner_id: self?.id || '', active: 1, shares: self ? [{ partner_id: self.id, percent: 100 }] : [],
  });
  const [applyOpen, setApplyOpen] = useState(false);
  const [busy, run] = useSubmit(onClose);
  const sum = v.shares.reduce((s, x) => s + Number(x.percent || 0), 0);
  const setShare = (i, k, val) => set('shares', v.shares.map((s, idx) => (idx === i ? { ...s, [k]: val } : s)));
  const round4 = (x) => Math.round(x * 1e8) / 1e8; // high precision so typed amounts stay exact
  // set a share's percent; with exactly two partners the other one gets the remainder
  const setPercent = (i, pct) => set('shares', v.shares.map((s, idx) => {
    if (idx === i) return { ...s, percent: pct };
    if (v.shares.length === 2 && pct !== '') return { ...s, percent: round4(Math.max(0, 100 - Number(pct))) };
    return s;
  }));
  // amount typed by hand -> percent is calculated from the contract amount
  const setShareAmount = (i, amt) => {
    const total = Number(v.amount || 0);
    if (!total) return;
    setPercent(i, amt === '' ? 0 : round4((Math.min(Number(amt), total) / total) * 100));
  };
  const equalize = () => {
    const n = v.shares.length;
    if (!n) return;
    const base = Math.floor((100 / n) * 100) / 100;
    set('shares', v.shares.map((s, i) => ({ ...s, percent: i === n - 1 ? Math.round((100 - base * (n - 1)) * 100) / 100 : base })));
  };
  const addShare = () => {
    const used = v.shares.map((s) => Number(s.partner_id));
    const next = partners.find((p) => !used.includes(p.id));
    if (next) set('shares', [...v.shares, { partner_id: next.id, percent: 0 }]);
  };
  const save = (e) => {
    e.preventDefault();
    const body = { ...v, apply_to_open: applyOpen };
    run(() => (contract ? api.put(`/contracts/${contract.id}`, body) : api.post('/contracts', body)), 'قرارداد ذخیره شد');
  };
  const amount = Number(v.amount || 0);
  return (
    <Modal size="lg" title={contract ? 'ویرایش قرارداد' : 'قرارداد جدید'} subtitle="صورتحساب هر دوره در روز سررسید (تقویم شمسی) به‌طور خودکار صادر می‌شود" onClose={onClose}
      footer={<><Button variant="ghost" onClick={onClose}>انصراف</Button><Button form="contract-form" type="submit" loading={busy} icon="check">ذخیره قرارداد</Button></>}>
      <form id="contract-form" className="form-grid" onSubmit={save}>
        <Field label="شرکت (کارفرما) *"><PartyPicker value={v.party_id} onChange={(x) => set('party_id', x)} kinds={['customer', 'both']} /></Field>
        <Field label="عنوان قرارداد *"><Input {...bind('title')} required /></Field>
        <Field label="مبلغ هر دوره *" span={2}><MoneyInput value={v.amount} onChange={(x) => set('amount', x)} /></Field>
        <Field label="دوره پرداخت"><Select value={v.interval_months} onChange={(x) => set('interval_months', Number(x))} options={INTERVALS} /></Field>
        <Field label="روز سررسید در ماه" hint="مثلاً ۱ یعنی اول هر ماه شمسی">
          <Select value={v.billing_day} onChange={(x) => set('billing_day', Number(x))} options={Array.from({ length: 31 }, (_, i) => ({ value: i + 1, label: `${i + 1} ام` }))} />
        </Field>
        <Field label="تاریخ شروع *"><DatePicker value={v.start_date} onChange={(x) => set('start_date', x)} /></Field>
        <Field label="تاریخ پایان" hint="خالی = نامحدود"><DatePicker value={v.end_date} onChange={(x) => set('end_date', x)} clearable placeholder="نامحدود" /></Field>
        <Field label="پول به حساب چه کسی واریز می‌شود؟" hint="پیش‌فرض دریافت‌کننده در ثبت دریافتی‌ها">
          <PartnerSelect value={v.receiver_partner_id} onChange={(x) => set('receiver_partner_id', x)} />
        </Field>
        <Field label="وضعیت">
          <Segmented value={v.active ? 1 : 0} onChange={(x) => set('active', x)} items={[{ value: 1, label: 'فعال', tone: 'green' }, { value: 0, label: 'متوقف' }]} />
        </Field>

        <div className="sub-panel span-2">
          <div className="sub-title between">
            <span><Icon name="handshake" size={16} /> تقسیم سهم بین شرکا</span>
            <span className="row gap-s">
              <button type="button" className="link-btn" onClick={equalize}>تقسیم مساوی</button>
              {v.shares.length < partners.length && <button type="button" className="link-btn" onClick={addShare}>+ افزودن شریک</button>}
            </span>
          </div>
          <div className="shares">
            {v.shares.map((s, i) => {
              const p = partners.find((x) => x.id === Number(s.partner_id));
              return (
                <div className="share-row" key={i}>
                  <span className="share-dot" style={{ background: p?.color || '#94a3b8' }} />
                  <div className="grow"><PartnerSelect value={s.partner_id} onChange={(x) => setShare(i, 'partner_id', x)} /></div>
                  <div className="pct"><input className="input ltr" type="number" step="0.01" min="0" max="100" value={typeof s.percent === 'number' ? +s.percent.toFixed(2) : s.percent} onChange={(e) => setPercent(i, e.target.value)} /><span>٪</span></div>
                  <div className="share-amt" title={amount ? 'مبلغ را وارد کنید تا درصد خودکار حساب شود' : 'اول مبلغ قرارداد را وارد کنید'}>
                    <MoneyInput value={amount ? Math.round((amount * Number(s.percent || 0)) / 100) : ''} onChange={(x) => setShareAmount(i, x)}
                      showWords={false} disabled={!amount} placeholder="مبلغ سهم" />
                  </div>
                  {v.shares.length > 1 && <button type="button" className="icon-btn" onClick={() => set('shares', v.shares.filter((_, idx) => idx !== i))}><Icon name="trash" size={15} /></button>}
                </div>
              );
            })}
          </div>
          <div className="share-bar">
            {v.shares.map((s, i) => {
              const p = partners.find((x) => x.id === Number(s.partner_id));
              return <span key={i} style={{ width: `${Math.min(Number(s.percent || 0), 100)}%`, background: p?.color || '#94a3b8' }} />;
            })}
          </div>
          <div className={`share-sum ${Math.abs(sum - 100) > 0.01 ? 'bad' : 'ok'}`}>جمع: {Math.round(sum * 100) / 100}٪ {Math.abs(sum - 100) > 0.01 ? '— باید ۱۰۰ باشد' : '✓'}</div>
          {partners.length < 2 && <p className="muted small">برای افزودن علی، کیوان یا سایر شرکا به بخش «شرکا و تسهیم» بروید.</p>}
          {contract && (
            <label className="check"><input type="checkbox" checked={applyOpen} onChange={(e) => setApplyOpen(e.target.checked)} /> سهم‌ها و دریافت‌کننده جدید روی صورتحساب‌های قبلی این قرارداد هم اعمال شود</label>
          )}
        </div>
        <Field label="یادداشت" span={2}><Textarea {...bind('notes')} rows={2} /></Field>
      </form>
    </Modal>
  );
}

// ---------------- Partner ----------------
export function PartnerModal({ partner, onClose }) {
  const { values: v, set, bind } = useForm(partner || { name: '', color: PALETTE[Math.floor(Math.random() * PALETTE.length)] });
  const [busy, run] = useSubmit(onClose);
  const save = (e) => { e.preventDefault(); run(() => (partner ? api.put(`/partners/${partner.id}`, v) : api.post('/partners', v)), 'ذخیره شد'); };
  return (
    <Modal size="sm" title={partner ? 'ویرایش شریک' : 'شریک جدید'} onClose={onClose}
      footer={<><Button variant="ghost" onClick={onClose}>انصراف</Button><Button form="partner-form" type="submit" loading={busy} icon="check">ذخیره</Button></>}>
      <form id="partner-form" className="form-grid one" onSubmit={save}>
        <Field label="نام *"><Input autoFocus {...bind('name')} required /></Field>
        <Field label="تلفن"><Input className="input ltr" {...bind('phone')} /></Field>
        <Field label="شماره کارت / شبا"><Input className="input ltr" {...bind('card_number')} /></Field>
        <Field label="رنگ">
          <div className="swatches">{PALETTE.map((c) => <button type="button" key={c} className={v.color === c ? 'sel' : ''} style={{ background: c }} onClick={() => set('color', c)} aria-label={c} />)}</div>
        </Field>
        <Field label="یادداشت"><Textarea {...bind('notes')} rows={2} /></Field>
      </form>
    </Modal>
  );
}

// ---------------- Settlement ----------------
export function SettlementModal({ from, to, amount, onClose }) {
  const { values: v, set, bind } = useForm({ from_partner_id: from || '', to_partner_id: to || '', amount: amount || '', date: todayIso(), notes: '' });
  const [busy, run] = useSubmit(onClose);
  const save = (e) => { e.preventDefault(); run(() => api.post('/settlements', v), 'تسویه ثبت شد'); };
  return (
    <Modal size="sm" title="ثبت تسویه بین شرکا" subtitle="وقتی یکی از شرکا سهم دیگری را به او پرداخت می‌کند" onClose={onClose}
      footer={<><Button variant="ghost" onClick={onClose}>انصراف</Button><Button form="settle-form" type="submit" loading={busy} icon="check">ثبت</Button></>}>
      <form id="settle-form" className="form-grid one" onSubmit={save}>
        <Field label="پرداخت‌کننده"><PartnerSelect value={v.from_partner_id} onChange={(x) => set('from_partner_id', x)} /></Field>
        <Field label="دریافت‌کننده"><PartnerSelect value={v.to_partner_id} onChange={(x) => set('to_partner_id', x)} /></Field>
        <Field label="مبلغ"><MoneyInput value={v.amount} onChange={(x) => set('amount', x)} /></Field>
        <Field label="تاریخ"><DatePicker value={v.date} onChange={(x) => set('date', x)} /></Field>
        <Field label="توضیحات"><Input {...bind('notes')} /></Field>
      </form>
    </Modal>
  );
}

// ---------------- Delete invoice ----------------
export function DeleteInvoiceModal({ invoice, onClose, onDone }) {
  const toast = useToast();
  const [detail, setDetail] = useState(null);
  const [withPayments, setWithPayments] = useState(true);
  const [busy, setBusy] = useState(false);
  useEffect(() => { api.get(`/invoices/${invoice.id}`).then(setDetail).catch(() => setDetail({ payments: [] })); }, [invoice.id]);
  const isContract = !!invoice.contract_id;
  const linked = (detail?.payments || []).filter((p) => p.invoice_id === invoice.id);
  const linkedSum = linked.reduce((s, p) => s + p.amount, 0);
  const go = async () => {
    setBusy(true);
    try {
      await api.del(`/invoices/${invoice.id}${!isContract && withPayments && linked.length ? '?with_payments=1' : ''}`);
      toast(isContract ? 'صورتحساب لغو شد' : 'فاکتور حذف شد');
      refreshAll();
      onDone?.();
      onClose();
    } catch (e) { toast(e.message, 'error'); } finally { setBusy(false); }
  };
  return (
    <Modal size="sm" title={isContract ? 'لغو صورتحساب قرارداد' : `حذف فاکتور ${invoice.number || ''}`} onClose={onClose}
      footer={<><Button variant="ghost" onClick={onClose}>انصراف</Button><Button variant="danger" icon="trash" loading={busy || !detail} onClick={go}>{isContract ? 'لغو کن' : 'حذف کن'}</Button></>}>
      {isContract ? (
        <p className="confirm-text">این صورتحساب لغو می‌شود و دیگر در بدهی مشتری حساب نمی‌شود. بعداً از صفحه فاکتور قابل بازگردانی است.</p>
      ) : (
        <div className="form-grid one">
          <p className="confirm-text">فاکتور {invoice.number} ({invoice.party_name || detail?.party?.name}) به مبلغ <b>{fmtMoney(invoice.total)}</b> برای همیشه حذف می‌شود.</p>
          {linked.length > 0 && (
            <div className="sub-panel">
              <label className="check strong">
                <input type="checkbox" checked={withPayments} onChange={(e) => setWithPayments(e.target.checked)} />
                {linked.length} {invoice.kind === 'purchase' ? 'پرداخت' : 'دریافت'} ثبت‌شده برای این فاکتور ({fmtMoney(linkedSum)}) هم حذف شود
              </label>
              <p className="muted small">{withPayments ? 'پیشنهادی: وقتی فاکتور اشتباه ثبت شده و پولی هم جابه‌جا نشده.' : 'پرداخت‌ها می‌مانند و به‌عنوان مانده به‌نفع طرف حساب (علی‌الحساب) حساب می‌شوند.'}</p>
            </div>
          )}
        </div>
      )}
    </Modal>
  );
}
