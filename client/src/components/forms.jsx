import { useEffect, useMemo, useRef, useState } from 'react';
import { api } from '../api.js';
import { useLookups } from '../App.jsx';
import { Button, ComboBox, DatePicker, Field, Input, Modal, MoneyInput, Segmented, Select, Textarea, refreshAll, useConfirm, useForm, useToast, Money } from './ui.jsx';
import Icon from './Icon.jsx';
import { METHOD_LABEL, PARTY_KIND, fmtDate, fmtMoney, periodLabel, todayIso, KIND_LABEL, contractBill, workMonths } from '../utils.js';

const PALETTE = ['#3b4a78', '#2f6fb5', '#b96a35', '#7a3e6d', '#0f7a78', '#4f6b3a', '#9a6a00', '#5b6478'];

function useSubmit(onClose) {
  const toast = useToast();
  const [busy, setBusy] = useState(false);
  const inFlight = useRef(false); // a second tap while the first save is still on its way does nothing
  const run = async (fn, msg) => {
    if (inFlight.current) return undefined;
    inFlight.current = true;
    setBusy(true);
    try {
      const r = await fn();
      toast(msg);
      refreshAll();
      onClose?.(r);
      return r;
    } catch (e) { toast(e.message, 'error'); } finally { inFlight.current = false; setBusy(false); }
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
  const byAge = (a, b) => (a.date < b.date ? -1 : a.date > b.date ? 1 : a.id - b.id);
  const byOldest = useMemo(() => [...openInvoices].sort(byAge), [openInvoices]);
  const owedAll = byOldest.reduce((s, i) => s + i.remaining, 0);

  // What this amount pays, the way the server applies it: the chosen invoice (for a contract, its months
  // oldest first), then the party's other open invoices oldest first (those of the same kind before the rest);
  // anything left is a credit.
  const plan = useMemo(() => {
    let rest = Number(v.amount) || 0;
    if (payment || rest <= 0) return [];
    const open = byOldest.filter((i) => i.remaining > 0);
    const sel = open.find((i) => i.id === Number(v.invoice_id));
    const order = sel ? [...(sel.contract_id ? open.filter((i) => i.contract_id === sel.contract_id) : [sel]),
      ...open.filter((i) => i.kind === sel.kind), ...open] : open;
    const out = [];
    const seen = new Set();
    for (const i of order) {
      if (rest <= 0) break;
      if (seen.has(i.id)) continue;
      seen.add(i.id);
      const amt = Math.min(rest, i.remaining);
      out.push({ inv: i, amount: amt });
      rest -= amt;
    }
    if (rest > 0) out.push({ inv: null, amount: rest });
    return out;
  }, [byOldest, v.invoice_id, v.amount, payment]);

  // ---- settle partner shares together with this receipt ----
  // the invoice whose shares apply: the first one this amount pays, otherwise the chosen or the oldest open one
  const shareInv = plan[0]?.inv || selectedInv || byOldest.find((i) => i.remaining > 0);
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
        <Field label="بابت فاکتور" span={2} hint="اگر خالی بماند، به قدیمی‌ترین بدهی‌ها می‌خورد. ماه‌های یک قرارداد همیشه به ترتیب، از قدیمی‌ترین، تسویه می‌شوند.">
          <Select value={v.invoice_id} onChange={(x) => { set('invoice_id', x); const inv = openInvoices.find((i) => i.id === Number(x)); if (inv && !v.amount) set('amount', inv.remaining); if (inv?.receiver_partner_id && v.direction === 'in') set('partner_id', inv.receiver_partner_id); }}
            placeholder="— تخصیص خودکار —"
            options={byOldest.map((i) => ({ value: i.id, label: `${i.period_key ? `کارکرد ${periodLabel(i.period_key)} — ${i.contract_title || KIND_LABEL[i.kind]}` : `${KIND_LABEL[i.kind]} ${i.number || ''} — ${fmtDate(i.date)}`} — مانده ${fmtMoney(i.remaining)}` }))} />
        </Field>
        <Field label="مبلغ *" span={2}>
          <MoneyInput value={v.amount} onChange={(x) => set('amount', x)} />
          <div className="amount-picks">
            {selectedInv && selectedInv.remaining > 0 && Number(v.amount) !== selectedInv.remaining && (
              <button type="button" className="link-btn" onClick={() => set('amount', selectedInv.remaining)}>مانده همین مورد: {fmtMoney(selectedInv.remaining)}</button>
            )}
            {!payment && byOldest.length > 1 && owedAll > 0 && Number(v.amount) !== owedAll && (
              <button type="button" className="link-btn" onClick={() => set('amount', owedAll)}>کل بدهی: {fmtMoney(owedAll)}</button>
            )}
          </div>
          {plan.length > 0 && (
            <p className="alloc-plan">
              <span>این مبلغ بابت</span>
              {plan.map((x, k) => (
                <span key={k} className={`alloc ${x.inv ? '' : 'credit'}`}>
                  {x.inv ? (x.inv.period_key ? periodLabel(x.inv.period_key) : `${KIND_LABEL[x.inv.kind]} ${x.inv.number}`) : 'علی‌الحساب'} <b>{fmtMoney(x.amount)}</b>
                </span>
              ))}
            </p>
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
  const confirm = useConfirm();
  const checking = useRef(false);
  const save = async (e) => {
    e.preventDefault();
    if (checking.current || busy) return;
    const body = { ...v, apply_to_open: applyOpen };
    if (!contract) {
      // the same contract twice means two invoices every month: ask before saving a second one
      checking.current = true;
      try {
        const same = (await api.get('/contracts')).find((c) => c.active && c.party_id === Number(v.party_id)
          && c.title.trim() === String(v.title || '').trim() && Number(c.amount) === Number(v.amount));
        if (same && !(await confirm({ title: 'این قرارداد قبلاً ثبت شده', ok: 'قرارداد دوم را بساز', danger: true,
          message: `${same.party_name} همین حالا قرارداد «${same.title}» با مبلغ ${fmtMoney(same.amount)} از ${fmtDate(same.start_date)} دارد. قرارداد دوم یعنی هر ماه دو صورتحساب. اگر می‌خواهید تاریخ شروع یا مبلغ را عوض کنید، همان قرارداد قبلی را ویرایش کنید.` }))) return;
      } catch { /* the check is only a courtesy: save anyway */ } finally { checking.current = false; }
    }
    run(() => (contract ? api.put(`/contracts/${contract.id}`, body) : api.post('/contracts', body)), 'قرارداد ذخیره شد');
  };
  const amount = Number(v.amount || 0);
  // what saving will do: the first bill, and for a new contract how many are already due
  const bill = (k) => contractBill(v.start_date, v.billing_day, v.interval_months, k);
  const first = v.start_date ? bill(0) : null;
  const ended = (b) => v.end_date && b.from >= v.end_date;
  let dueNow = 0;
  if (first && !contract && v.active) {
    while (dueNow < 1200 && bill(dueNow).date <= todayIso() && !ended(bill(dueNow))) dueNow++;
  }
  return (
    <Modal size="lg" title={contract ? 'ویرایش قرارداد' : 'قرارداد جدید'} subtitle="هر دوره بعد از انجام کار، در روز سررسید (تقویم شمسی) خودکار صورتحساب می‌شود" onClose={onClose}
      footer={<><Button variant="ghost" onClick={onClose}>انصراف</Button><Button form="contract-form" type="submit" loading={busy} icon="check">ذخیره قرارداد</Button></>}>
      <form id="contract-form" className="form-grid" onSubmit={save}>
        <Field label="شرکت (کارفرما) *"><PartyPicker value={v.party_id} onChange={(x) => set('party_id', x)} kinds={['customer', 'both']} /></Field>
        <Field label="عنوان قرارداد *"><Input {...bind('title')} required /></Field>
        <Field label="مبلغ هر دوره *" span={2}><MoneyInput value={v.amount} onChange={(x) => set('amount', x)} /></Field>
        <Field label="دوره پرداخت"><Select value={v.interval_months} onChange={(x) => set('interval_months', Number(x))} options={INTERVALS} /></Field>
        <Field label="روز سررسید در ماه" hint="مثلاً ۱ یعنی اولِ ماهِ بعد از کار">
          <Select value={v.billing_day} onChange={(x) => set('billing_day', Number(x))} options={Array.from({ length: 31 }, (_, i) => ({ value: i + 1, label: `${i + 1} ام` }))} />
        </Field>
        <Field label="تاریخ شروع *"><DatePicker value={v.start_date} onChange={(x) => set('start_date', x)} /></Field>
        <Field label="تاریخ پایان" hint="خالی = نامحدود"><DatePicker value={v.end_date} onChange={(x) => set('end_date', x)} clearable placeholder="نامحدود" /></Field>
        {first && (
          <p className="bill-preview span-2">
            <Icon name="calendar" size={16} />
            {ended(first) ? <span>با این تاریخ پایان، صورتحسابی صادر نمی‌شود.</span> : (
              <span>اولین سررسید <b>{fmtDate(first.date)}</b> است، بابت کارکرد {workMonths(first.period_key, v.interval_months)}.
                {dueNow > 0 && <> تا امروز <b>{dueNow}</b> صورتحساب صادر می‌شود.</>}</span>
            )}
          </p>
        )}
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
/** Stop a contract (keep its invoices) or, for one made by mistake, delete it with all its invoices. */
export function DeleteContractModal({ contract: c, onClose }) {
  const toast = useToast();
  const [mode, setMode] = useState(c.active ? 'stop' : 'purge');
  const [withCurrent, setWithCurrent] = useState(false);
  const [busy, setBusy] = useState(false);
  const go = async () => {
    setBusy(true);
    try {
      const r = await api.del(`/contracts/${c.id}${mode === 'purge' ? '?purge=1' : withCurrent ? '?with_current=1' : ''}`);
      toast(mode === 'purge' ? `قرارداد و ${r.invoices || 0} صورتحساب آن حذف شد` : 'قرارداد متوقف شد');
      refreshAll();
      onClose();
    } catch (e) { toast(e.message, 'error'); } finally { setBusy(false); }
  };
  return (
    <Modal size="sm" title={`قرارداد ${c.party_name}`} subtitle={`${c.title} · ${fmtMoney(c.amount)} · از ${fmtDate(c.start_date)}`} onClose={onClose}
      footer={<><Button variant="ghost" onClick={onClose}>انصراف</Button>
        <Button variant="danger" icon="trash" loading={busy} onClick={go}>{mode === 'purge' ? 'کامل حذف کن' : 'متوقف کن'}</Button></>}>
      <div className="form-grid one">
        {c.active ? (
          <label className={`choice ${mode === 'stop' ? 'on' : ''}`}>
            <input type="radio" name="contract-del" checked={mode === 'stop'} onChange={() => setMode('stop')} />
            <span><strong>متوقف شود</strong>
              <span className="muted small">{c.invoices_count ? `${c.invoices_count} صورتحساب صادرشده و بدهی‌ها می‌مانند. ` : ''}برای ماه‌های بعد صورتحسابی صادر نمی‌شود.</span></span>
          </label>
        ) : null}
        {mode === 'stop' && c.running && (
          <label className="check"><input type="checkbox" checked={withCurrent} onChange={(e) => setWithCurrent(e.target.checked)} />
            کارکرد {workMonths(c.running.period_key, c.interval_months)} که هنوز تمام نشده هم حساب شود (سررسید {fmtDate(c.running.date)})</label>
        )}
        <label className={`choice ${mode === 'purge' ? 'on' : ''}`}>
          <input type="radio" name="contract-del" checked={mode === 'purge'} onChange={() => setMode('purge')} />
          <span><strong>کامل حذف شود؛ اشتباهی یا تکراری ساخته شده</strong>
            <span className="muted small">{c.invoices_count ? `قرارداد و ${c.invoices_count} صورتحساب آن پاک می‌شود.` : 'قرارداد پاک می‌شود.'}
              {c.paid_total > 0 ? ` ${fmtMoney(c.paid_total)} دریافتی که برایش ثبت شده حذف نمی‌شود و خودکار بابت قدیمی‌ترین بدهی باز ${c.party_name} حساب می‌شود.` : ''}</span></span>
        </label>
      </div>
    </Modal>
  );
}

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
