import express from 'express';
import { db, tx, getSetting, setSetting, nextNumber, selfPartnerId } from './db.js';
import { hashPassword, verifyPassword, checkLogin, issue, clear, currentUser, requireAuth, revokeSessions, loginThrottle, loginFailed, loginSucceeded, MIN_PASSWORD } from './auth.js';
import { computeAllocations, invoiceStatus, partyBalances, partnerPositions } from './ledger.js';
import { sideFigures } from './sides.js';
import { generateContractInvoices, contractShares, contractSchedule, runningPeriod, stopContract } from './generator.js';
import { isoToJ, jMonthRange, addJMonths, periodKey, todayIso } from './jalali.js';

export const api = express.Router();

// ---------- helpers ----------
class HttpError extends Error { constructor(status, msg) { super(msg); this.status = status; } }
const bad = (msg) => { throw new HttpError(400, msg); };
const int = (v, def = 0) => {
  if (v === undefined || v === null || v === '') return def;
  const n = Math.round(Number(String(v).replace(/[,،\s]/g, '')));
  if (!Number.isFinite(n)) bad('عدد نامعتبر است');
  return n;
};
const str = (v) => (v === undefined || v === null || String(v).trim() === '' ? null : String(v).trim());
const isDate = (v) => typeof v === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(v);
const reqDate = (v, label = 'تاریخ') => { if (!isDate(v)) bad(`${label} نامعتبر است`); return v; };
const optDate = (v) => (v ? reqDate(v) : null);
const wrap = (fn) => (req, res, next) => { try { const r = fn(req, res); if (r !== undefined) res.json(r); } catch (e) { next(e); } };
const KINDS = ['sale', 'purchase', 'service'];
const METHODS = ['cash', 'transfer', 'card', 'cheque', 'pos', 'other'];

// ---------- auth ----------
api.get('/auth/status', wrap((req) => {
  const needsSetup = db.prepare('SELECT COUNT(*) c FROM users').get().c === 0;
  return { needsSetup, user: currentUser(req), business_name: getSetting('business_name') };
}));

api.post('/auth/setup', wrap((req, res) => {
  if (db.prepare('SELECT COUNT(*) c FROM users').get().c > 0) bad('راه‌اندازی قبلاً انجام شده است');
  const { username, password, owner_name, business_name } = req.body;
  if (!str(username) || typeof password !== 'string' || password.length < MIN_PASSWORD) bad('نام کاربری و رمز (حداقل ۸ کاراکتر) لازم است');
  if (str(username).length > 60 || password.length > 200) bad('نام کاربری یا رمز خیلی طولانی است');
  const r = db.prepare('INSERT INTO users(username, password_hash) VALUES (?, ?)').run(str(username), hashPassword(password));
  if (str(owner_name)) db.prepare('UPDATE partners SET name = ? WHERE is_self = 1').run(str(owner_name));
  if (str(business_name)) setSetting('business_name', str(business_name));
  const token = issue(req, res, r.lastInsertRowid);
  return { ok: true, token };
}));

api.post('/auth/login', loginThrottle, wrap((req, res) => {
  const { username, password } = req.body;
  const u = checkLogin(username, password);
  if (!u) { loginFailed(req); throw new HttpError(401, 'نام کاربری یا رمز عبور اشتباه است'); }
  loginSucceeded(req);
  const token = issue(req, res, u.id);
  return { ok: true, token };
}));

api.post('/auth/logout', wrap((req, res) => { clear(req, res); return { ok: true }; }));

api.use(requireAuth);

api.post('/auth/password', wrap((req, res) => {
  const { current, next } = req.body;
  const u = db.prepare('SELECT * FROM users WHERE id = ?').get(req.user.id);
  if (!verifyPassword(String(current || ''), u.password_hash)) bad('رمز فعلی اشتباه است');
  if (typeof next !== 'string' || next.length < MIN_PASSWORD) bad('رمز جدید باید حداقل ۸ کاراکتر باشد');
  if (next.length > 200) bad('رمز جدید خیلی طولانی است');
  db.prepare('UPDATE users SET password_hash = ? WHERE id = ?').run(hashPassword(next), u.id);
  revokeSessions(u.id); // other browsers and phones must sign in with the new password
  const token = issue(req, res, u.id);
  return { ok: true, token };
}));

api.post('/auth/logout-all', wrap((req, res) => {
  revokeSessions(req.user.id);
  clear(req, res);
  return { ok: true };
}));

// ---------- settings ----------
const SETTING_KEYS = ['business_name', 'currency', 'phone', 'address', 'invoice_footer', 'economic_code', 'logo', 'bank_info', 'tagline', 'email', 'website'];
api.get('/settings', wrap(() => Object.fromEntries(SETTING_KEYS.map((k) => [k, getSetting(k, '')]))));
api.put('/settings', wrap((req) => {
  if (req.body.logo && (!String(req.body.logo).startsWith('data:image/') || String(req.body.logo).length > 1_500_000)) bad('فایل لوگو نامعتبر یا خیلی بزرگ است');
  for (const k of SETTING_KEYS) if (k in req.body) setSetting(k, req.body[k] ?? '');
  return { ok: true };
}));

// ---------- parties (customers & suppliers) ----------
function partyPayload(b) {
  if (!str(b.name)) bad('نام الزامی است');
  if (!['customer', 'supplier', 'both'].includes(b.kind)) bad('نوع نامعتبر است');
  return [str(b.name), b.kind, str(b.contact_person), str(b.phone), str(b.email), str(b.address), str(b.national_id),
    str(b.notes), int(b.opening_balance), int(b.credit_days), b.archived ? 1 : 0];
}

api.get('/parties', wrap((req) => {
  const balances = partyBalances();
  const counts = new Map(db.prepare("SELECT party_id, COUNT(*) c FROM contracts WHERE active = 1 GROUP BY party_id").all().map((r) => [r.party_id, r.c]));
  return db.prepare('SELECT * FROM parties ORDER BY archived, name').all().map((p) => ({
    ...p, ...pick(balances.get(p.id), ['balance', 'sold', 'bought', 'received', 'paid']), active_contracts: counts.get(p.id) || 0,
  }));
}));
const pick = (o, keys) => Object.fromEntries(keys.map((k) => [k, o?.[k] ?? 0]));

api.get('/parties/:id', wrap((req) => {
  const p = db.prepare('SELECT * FROM parties WHERE id = ?').get(req.params.id);
  if (!p) throw new HttpError(404, 'یافت نشد');
  const { invoices } = computeAllocations();
  const entries = [];
  if (p.opening_balance) entries.push({ type: 'opening', date: '0000-00-00', title: 'مانده از قبل', debit: Math.max(p.opening_balance, 0), credit: Math.max(-p.opening_balance, 0) });
  for (const i of invoices.values()) {
    if (i.party_id !== p.id) continue;
    const isSale = i.kind !== 'purchase';
    entries.push({ type: 'invoice', id: i.id, kind: i.kind, date: i.date, number: i.number,
      title: { sale: 'فاکتور فروش', purchase: 'فاکتور خرید', service: 'صورتحساب قرارداد' }[i.kind] + ` ${i.number || ''}`,
      debit: isSale ? i.total : 0, credit: isSale ? 0 : i.total, status: invoiceStatus(i) });
  }
  for (const pay of db.prepare('SELECT * FROM payments WHERE party_id = ?').all(p.id)) {
    const bounced = pay.method === 'cheque' && pay.cheque_status === 'bounced';
    entries.push({ type: 'payment', id: pay.id, date: pay.date, method: pay.method, bounced,
      title: (pay.direction === 'in' ? 'دریافت' : 'پرداخت') + (bounced ? ' (چک برگشتی)' : ''),
      debit: pay.direction === 'out' && !bounced ? pay.amount : 0, credit: pay.direction === 'in' && !bounced ? pay.amount : 0,
      reference: pay.reference });
  }
  entries.sort((a, b) => (a.date === b.date ? (a.type === 'invoice' ? -1 : 1) : a.date < b.date ? -1 : 1));
  let run = 0;
  for (const e of entries) { run += e.debit - e.credit; e.balance = run; }
  const contracts = db.prepare('SELECT * FROM contracts WHERE party_id = ? ORDER BY active DESC, id DESC').all(p.id);
  return { ...p, ...partyBalances().get(p.id), entries, contracts };
}));

api.post('/parties', wrap((req) => {
  const r = db.prepare(`INSERT INTO parties(name, kind, contact_person, phone, email, address, national_id, notes, opening_balance, credit_days, archived)
    VALUES (?,?,?,?,?,?,?,?,?,?,?)`).run(...partyPayload(req.body));
  return { id: Number(r.lastInsertRowid) };
}));
api.put('/parties/:id', wrap((req) => {
  db.prepare(`UPDATE parties SET name=?, kind=?, contact_person=?, phone=?, email=?, address=?, national_id=?, notes=?, opening_balance=?, credit_days=?, archived=? WHERE id=?`)
    .run(...partyPayload(req.body), req.params.id);
  return { ok: true };
}));
api.delete('/parties/:id', wrap((req) => {
  const id = req.params.id;
  const used = db.prepare('SELECT (SELECT COUNT(*) FROM invoices WHERE party_id=?) + (SELECT COUNT(*) FROM payments WHERE party_id=?) + (SELECT COUNT(*) FROM contracts WHERE party_id=?) + (SELECT COUNT(*) FROM quotes WHERE party_id=?) c').get(id, id, id, id).c;
  if (used) { db.prepare('UPDATE parties SET archived = 1 WHERE id = ?').run(id); return { archived: true }; }
  db.prepare('DELETE FROM parties WHERE id = ?').run(id);
  return { deleted: true };
}));

// ---------- partners ----------
api.get('/partners', wrap(() => {
  const positions = partnerPositions();
  const contracts = db.prepare(`SELECT cs.partner_id, COUNT(*) c FROM contract_shares cs JOIN contracts c ON c.id = cs.contract_id WHERE c.active = 1 GROUP BY cs.partner_id`).all();
  const cmap = new Map(contracts.map((r) => [r.partner_id, r.c]));
  return positions.map((p) => ({ ...p, contracts: cmap.get(p.id) || 0 }));
}));
api.post('/partners', wrap((req) => {
  if (!str(req.body.name)) bad('نام الزامی است');
  const r = db.prepare('INSERT INTO partners(name, phone, card_number, notes, color) VALUES (?,?,?,?,?)')
    .run(str(req.body.name), str(req.body.phone), str(req.body.card_number), str(req.body.notes), str(req.body.color));
  return { id: Number(r.lastInsertRowid) };
}));
api.put('/partners/:id', wrap((req) => {
  if (!str(req.body.name)) bad('نام الزامی است');
  db.prepare('UPDATE partners SET name=?, phone=?, card_number=?, notes=?, color=? WHERE id=?')
    .run(str(req.body.name), str(req.body.phone), str(req.body.card_number), str(req.body.notes), str(req.body.color), req.params.id);
  return { ok: true };
}));
api.delete('/partners/:id', wrap((req) => {
  const id = req.params.id;
  const p = db.prepare('SELECT * FROM partners WHERE id = ?').get(id);
  if (!p || p.is_self) bad('این شخص قابل حذف نیست');
  const used = db.prepare(`SELECT (SELECT COUNT(*) FROM contract_shares WHERE partner_id=?) + (SELECT COUNT(*) FROM payments WHERE partner_id=?)
    + (SELECT COUNT(*) FROM settlements WHERE from_partner_id=? OR to_partner_id=?) + (SELECT COUNT(*) FROM contracts WHERE receiver_partner_id=?) c`).get(id, id, id, id, id).c;
  if (used) bad('این شریک در قراردادها یا تراکنش‌ها استفاده شده و قابل حذف نیست');
  db.prepare('DELETE FROM partners WHERE id = ?').run(id);
  return { ok: true };
}));

api.get('/settlements', wrap(() => db.prepare(`SELECT s.*, f.name from_name, t.name to_name FROM settlements s
  JOIN partners f ON f.id = s.from_partner_id JOIN partners t ON t.id = s.to_partner_id ORDER BY s.date DESC, s.id DESC`).all()));
api.post('/settlements', wrap((req) => {
  const b = req.body;
  if (!b.from_partner_id || !b.to_partner_id || b.from_partner_id == b.to_partner_id) bad('پرداخت‌کننده و دریافت‌کننده را مشخص کنید');
  if (int(b.amount) <= 0) bad('مبلغ نامعتبر است');
  const r = db.prepare('INSERT INTO settlements(from_partner_id, to_partner_id, amount, date, notes) VALUES (?,?,?,?,?)')
    .run(b.from_partner_id, b.to_partner_id, int(b.amount), reqDate(b.date), str(b.notes));
  return { id: Number(r.lastInsertRowid) };
}));
api.delete('/settlements/:id', wrap((req) => { db.prepare('DELETE FROM settlements WHERE id = ?').run(req.params.id); return { ok: true }; }));

// ---------- contracts ----------
function contractPayload(b) {
  if (!b.party_id) bad('شرکت را انتخاب کنید');
  if (!str(b.title)) bad('عنوان قرارداد الزامی است');
  const amount = int(b.amount);
  if (amount <= 0) bad('مبلغ قرارداد نامعتبر است');
  const day = int(b.billing_day, 1);
  if (day < 1 || day > 31) bad('روز سررسید باید بین ۱ تا ۳۱ باشد');
  const interval = int(b.interval_months, 1);
  if (![1, 2, 3, 6, 12].includes(interval)) bad('دوره پرداخت نامعتبر است');
  const shares = (b.shares || []).filter((s) => s.partner_id && Number(s.percent) > 0);
  if (!shares.length) bad('حداقل یک سهم‌بر مشخص کنید');
  const sum = shares.reduce((s, x) => s + Number(x.percent), 0);
  if (Math.abs(sum - 100) > 0.01) bad(`جمع درصدها باید ۱۰۰ باشد (الان ${Math.round(sum * 100) / 100})`);
  return { fields: [b.party_id, str(b.title), amount, interval, day, reqDate(b.start_date, 'تاریخ شروع'), optDate(b.end_date),
    b.receiver_partner_id || selfPartnerId(), b.active === false || b.active === 0 ? 0 : 1, str(b.notes)], shares };
}
const saveShares = (id, shares) => {
  db.prepare('DELETE FROM contract_shares WHERE contract_id = ?').run(id);
  const ins = db.prepare('INSERT INTO contract_shares(contract_id, partner_id, percent) VALUES (?,?,?)');
  for (const s of shares) ins.run(id, s.partner_id, Number(s.percent));
};

api.get('/contracts', wrap(() => {
  const { invoices } = computeAllocations();
  const today = todayIso();
  const t = isoToJ(today);
  const month = jMonthRange(t.jy, t.jm);
  const horizon = jMonthRange(...Object.values(addJMonths(t.jy, t.jm, 13))).to;
  const partners = new Map(db.prepare('SELECT id, name, color FROM partners').all().map((p) => [p.id, p]));
  const issued = db.prepare('SELECT period_key FROM invoices WHERE contract_id = ?'); // cancelled ones too
  return db.prepare('SELECT c.*, p.name party_name FROM contracts c JOIN parties p ON p.id = c.party_id ORDER BY c.active DESC, p.name').all().map((c) => {
    const invs = [...invoices.values()].filter((i) => i.contract_id === c.id);
    const outstanding = invs.reduce((s, i) => s + (i.total - i.paid), 0);
    const unpaidCount = invs.filter((i) => i.paid < i.total).length;
    const current = invs.find((i) => i.date >= month.from && i.date <= month.to); // the bill due this month
    const billed = new Set(issued.all(c.id).map((r) => r.period_key));
    const upcoming = contractSchedule(c, horizon).find((x) => x.date > today && !billed.has(x.period_key));
    const running = c.active ? runningPeriod(c, today) : null;
    return {
      ...c, shares: contractShares(c.id).map((s) => ({ ...s, name: partners.get(s.partner_id)?.name, color: partners.get(s.partner_id)?.color })),
      receiver_name: partners.get(c.receiver_partner_id)?.name, outstanding, unpaid_count: unpaidCount, invoices_count: invs.length,
      paid_total: invs.reduce((s, i) => s + i.paid, 0),
      current_status: current ? invoiceStatus(current, today) : null,
      next_date: upcoming?.date || null, next_period: upcoming?.period_key || null,
      running: running ? { period_key: running.period_key, date: running.date } : null,
      monthly: Math.round(c.amount / c.interval_months),
    };
  });
}));

api.post('/contracts', wrap((req) => {
  const { fields, shares } = contractPayload(req.body);
  const id = tx(() => {
    const r = db.prepare(`INSERT INTO contracts(party_id, title, amount, interval_months, billing_day, start_date, end_date, receiver_partner_id, active, notes)
      VALUES (?,?,?,?,?,?,?,?,?,?)`).run(...fields);
    saveShares(r.lastInsertRowid, shares);
    return Number(r.lastInsertRowid);
  });
  const created = generateContractInvoices(id);
  return { id, created };
}));

api.put('/contracts/:id', wrap((req) => {
  const { fields, shares } = contractPayload(req.body);
  const id = Number(req.params.id);
  const old = db.prepare('SELECT * FROM contracts WHERE id = ?').get(id);
  if (!old) throw new HttpError(404, 'یافت نشد');
  tx(() => {
    db.prepare(`UPDATE contracts SET party_id=?, title=?, amount=?, interval_months=?, billing_day=?, start_date=?, end_date=?, receiver_partner_id=?, active=?, notes=? WHERE id=?`)
      .run(...fields, id);
    saveShares(id, shares);
    if (req.body.apply_to_open) {
      // update share snapshot / receiver of invoices that are still open is done by the client choice
      db.prepare('UPDATE invoices SET shares_json = ?, receiver_partner_id = ? WHERE contract_id = ?')
        .run(JSON.stringify(contractShares(id)), fields[7], id);
    }
    const now = db.prepare('SELECT * FROM contracts WHERE id = ?').get(id);
    if (now.active) db.prepare('UPDATE contracts SET bill_until = NULL WHERE id = ?').run(id);
    else if (old.active) stopContract(now);
  });
  const created = generateContractInvoices(id);
  return { ok: true, created };
}));

api.delete('/contracts/:id', wrap((req) => {
  const id = req.params.id;
  if (req.query.purge) {
    // A contract made by mistake (e.g. saved twice): remove it with every invoice it issued. Payments recorded
    // against those invoices are kept; their link is cleared (ON DELETE SET NULL), so they go to the
    // customer's oldest open invoices instead.
    const removed = tx(() => {
      const r = db.prepare('DELETE FROM invoices WHERE contract_id = ?').run(id);
      db.prepare('DELETE FROM contracts WHERE id = ?').run(id);
      return r.changes;
    });
    return { deleted: true, invoices: removed };
  }
  const c = db.prepare('SELECT * FROM contracts WHERE id = ?').get(id);
  if (!c) throw new HttpError(404, 'یافت نشد');
  const n = db.prepare('SELECT COUNT(*) c FROM invoices WHERE contract_id = ? AND cancelled = 0').get(id).c;
  const withCurrent = !!req.query.with_current;
  // once work has started the contract is kept (stopped), so that work can still be billed
  if (!req.query.force && (n || withCurrent || c.start_date < todayIso())) {
    if (c.active) stopContract(c, withCurrent);
    return { deactivated: true };
  }
  tx(() => {
    db.prepare('UPDATE invoices SET contract_id = NULL WHERE contract_id = ? AND cancelled = 0').run(id);
    db.prepare('DELETE FROM invoices WHERE contract_id = ? AND cancelled = 1').run(id);
    db.prepare('DELETE FROM contracts WHERE id = ?').run(id);
  });
  return { deleted: true };
}));

// ---------- invoices ----------
function decorate(i, today, names) {
  return { ...i, status: invoiceStatus(i, today), remaining: Math.max(i.total - i.paid, 0), party_name: names.get(i.party_id) };
}

api.get('/invoices', wrap((req) => {
  const { invoices } = computeAllocations();
  const all = db.prepare('SELECT * FROM invoices ORDER BY date DESC, id DESC').all();
  const names = new Map(db.prepare('SELECT id, name FROM parties').all().map((p) => [p.id, p.name]));
  const contracts = new Map(db.prepare('SELECT id, title FROM contracts').all().map((c) => [c.id, c.title]));
  const today = todayIso();
  const profit = new Map(db.prepare('SELECT invoice_id, SUM(quantity * unit_cost) cost FROM invoice_items GROUP BY invoice_id').all().map((r) => [r.invoice_id, r.cost]));
  let rows = all.map((i) => decorate({ ...i, paid: invoices.get(i.id)?.paid || 0 }, today, names))
    .map((i) => ({ ...i, contract_title: contracts.get(i.contract_id) || null, cost: Math.round(profit.get(i.id) || 0) }));
  const q = req.query;
  if (q.kind) rows = rows.filter((r) => q.kind.split(',').includes(r.kind));
  if (q.party_id) rows = rows.filter((r) => r.party_id == q.party_id);
  if (q.contract_id) rows = rows.filter((r) => r.contract_id == q.contract_id);
  if (q.open) rows = rows.filter((r) => r.remaining > 0 && !r.cancelled);
  return rows;
}));

api.get('/invoices/:id', wrap((req) => {
  const { invoices, allocations } = computeAllocations();
  const i = db.prepare('SELECT * FROM invoices WHERE id = ?').get(req.params.id);
  if (!i) throw new HttpError(404, 'یافت نشد');
  const names = new Map(db.prepare('SELECT id, name FROM parties').all().map((p) => [p.id, p.name]));
  const items = db.prepare('SELECT * FROM invoice_items WHERE invoice_id = ? ORDER BY id').all(i.id);
  const party = db.prepare('SELECT * FROM parties WHERE id = ?').get(i.party_id);
  const payments = allocations.filter((a) => a.invoice?.id === i.id).map((a) => ({ ...a.payment, allocated: a.amount }));
  const partners = new Map(db.prepare('SELECT id, name FROM partners').all().map((p) => [p.id, p.name]));
  let shares = [];
  try { shares = JSON.parse(i.shares_json || '[]').map((s) => ({ ...s, name: partners.get(s.partner_id) })); } catch { /* ignore */ }
  const contract = i.contract_id ? db.prepare('SELECT id, title FROM contracts WHERE id = ?').get(i.contract_id) : null;
  return { ...decorate({ ...i, paid: invoices.get(i.id)?.paid || 0 }, todayIso(), names), items, party, payments, shares, contract,
    receiver_name: partners.get(i.receiver_partner_id) || null };
}));

function invoicePayload(b) {
  if (!KINDS.includes(b.kind)) bad('نوع فاکتور نامعتبر است');
  if (!b.party_id) bad('طرف حساب را انتخاب کنید');
  const items = (b.items || []).filter((x) => str(x.description) || int(x.unit_price));
  if (!items.length) bad('حداقل یک ردیف وارد کنید');
  for (const it of items) { if (!str(it.description)) bad('شرح همه ردیف‌ها را وارد کنید'); if (!(Number(it.quantity) > 0)) bad('تعداد باید بیشتر از صفر باشد'); }
  const subtotal = Math.round(items.reduce((s, it) => s + Number(it.quantity) * int(it.unit_price), 0));
  const discount = int(b.discount);
  const tax = Number(b.tax_percent || 0);
  const total = Math.round((subtotal - discount) * (1 + tax / 100));
  if (total < 0) bad('مبلغ کل منفی شده است');
  return { items, subtotal, discount, tax, total, date: reqDate(b.date), due: optDate(b.due_date) };
}
const saveItems = (id, items) => {
  db.prepare('DELETE FROM invoice_items WHERE invoice_id = ?').run(id);
  const ins = db.prepare('INSERT INTO invoice_items(invoice_id, description, quantity, unit_price, unit_cost) VALUES (?,?,?,?,?)');
  for (const it of items) ins.run(id, str(it.description), Number(it.quantity), int(it.unit_price), int(it.unit_cost));
};

api.post('/invoices', wrap((req) => {
  const b = req.body;
  const v = invoicePayload(b);
  let shares = null;
  if (b.kind === 'service') {
    shares = b.contract_id ? JSON.stringify(contractShares(b.contract_id)) : JSON.stringify(b.shares?.length ? b.shares : [{ partner_id: selfPartnerId(), percent: 100 }]);
  }
  const id = tx(() => {
    const r = db.prepare(`INSERT INTO invoices(kind, number, party_id, date, due_date, contract_id, shares_json, receiver_partner_id, discount, tax_percent, subtotal, total, notes)
      VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)`).run(b.kind, str(b.number) || nextNumber(b.kind), b.party_id, v.date, v.due, b.contract_id || null, shares,
      b.receiver_partner_id || null, v.discount, v.tax, v.subtotal, v.total, str(b.notes));
    saveItems(r.lastInsertRowid, v.items);
    const id = Number(r.lastInsertRowid);
    // optional instant payment (e.g. cash sale / cash purchase)
    const pay = int(b.pay_now);
    if (pay > 0) {
      db.prepare(`INSERT INTO payments(direction, party_id, invoice_id, amount, date, method, partner_id) VALUES (?,?,?,?,?,?,?)`)
        .run(b.kind === 'purchase' ? 'out' : 'in', b.party_id, id, pay, v.date, METHODS.includes(b.pay_method) ? b.pay_method : 'transfer', b.receiver_partner_id || selfPartnerId());
    }
    return id;
  });
  return { id };
}));

api.put('/invoices/:id', wrap((req) => {
  const b = req.body;
  const cur = db.prepare('SELECT * FROM invoices WHERE id = ?').get(req.params.id);
  if (!cur) throw new HttpError(404, 'یافت نشد');
  const v = invoicePayload({ ...b, kind: cur.kind });
  let shares = cur.shares_json;
  if (cur.kind === 'service' && !cur.contract_id && b.shares?.length) shares = JSON.stringify(b.shares);
  tx(() => {
    db.prepare(`UPDATE invoices SET number=?, party_id=?, date=?, due_date=?, shares_json=?, receiver_partner_id=?, discount=?, tax_percent=?, subtotal=?, total=?, notes=? WHERE id=?`)
      .run(str(b.number) || cur.number, b.party_id, v.date, v.due, shares, b.receiver_partner_id || cur.receiver_partner_id, v.discount, v.tax, v.subtotal, v.total, str(b.notes), cur.id);
    saveItems(cur.id, v.items);
  });
  return { ok: true };
}));

api.delete('/invoices/:id', wrap((req) => {
  const cur = db.prepare('SELECT * FROM invoices WHERE id = ?').get(req.params.id);
  if (!cur) throw new HttpError(404, 'یافت نشد');
  if (cur.contract_id) {
    // keep a cancelled record so the generator does not recreate it
    db.prepare('UPDATE invoices SET cancelled = 1 WHERE id = ?').run(cur.id);
    db.prepare('UPDATE payments SET invoice_id = NULL WHERE invoice_id = ?').run(cur.id);
    return { cancelled: true };
  }
  tx(() => {
    // optionally remove the payments recorded for this invoice (e.g. "paid now" of a cash sale)
    if (req.query.with_payments) db.prepare('DELETE FROM payments WHERE invoice_id = ?').run(cur.id);
    db.prepare('DELETE FROM invoices WHERE id = ?').run(cur.id);
  });
  return { deleted: true };
}));
api.post('/invoices/:id/restore', wrap((req) => { db.prepare('UPDATE invoices SET cancelled = 0 WHERE id = ?').run(req.params.id); return { ok: true }; }));

// ---------- pro-forma invoices (quotes) ----------
const addDaysIso = (iso, n) => { const d = new Date(`${iso}T00:00:00Z`); d.setUTCDate(d.getUTCDate() + Number(n)); return d.toISOString().slice(0, 10); };
const QUOTE_STATUSES = ['draft', 'sent', 'accepted', 'rejected'];
function quoteState(q, today) {
  if (q.invoice_id) return 'converted';
  if ((q.status === 'sent' || q.status === 'draft') && q.valid_until && q.valid_until < today) return 'expired';
  return q.status;
}
function decorateQuote(q, today, names) {
  return { ...q, kind: 'quote', due_date: q.valid_until, state: quoteState(q, today), party_name: names.get(q.party_id), paid: 0, remaining: 0 };
}

api.get('/quotes', wrap((req) => {
  const names = new Map(db.prepare('SELECT id, name FROM parties').all().map((p) => [p.id, p.name]));
  const cost = new Map(db.prepare('SELECT quote_id, SUM(quantity * unit_cost) cost FROM quote_items GROUP BY quote_id').all().map((r) => [r.quote_id, r.cost]));
  const invNo = new Map(db.prepare('SELECT id, number FROM invoices').all().map((i) => [i.id, i.number]));
  const today = todayIso();
  let rows = db.prepare('SELECT * FROM quotes ORDER BY date DESC, id DESC').all()
    .map((q) => ({ ...decorateQuote(q, today, names), cost: Math.round(cost.get(q.id) || 0), invoice_number: invNo.get(q.invoice_id) || null }));
  if (req.query.party_id) rows = rows.filter((r) => r.party_id == req.query.party_id);
  return rows;
}));

api.get('/quotes/:id', wrap((req) => {
  const q = db.prepare('SELECT * FROM quotes WHERE id = ?').get(req.params.id);
  if (!q) throw new HttpError(404, 'یافت نشد');
  const names = new Map(db.prepare('SELECT id, name FROM parties').all().map((p) => [p.id, p.name]));
  const items = db.prepare('SELECT * FROM quote_items WHERE quote_id = ? ORDER BY id').all(q.id);
  const party = db.prepare('SELECT * FROM parties WHERE id = ?').get(q.party_id);
  const invoice = q.invoice_id ? db.prepare('SELECT id, number FROM invoices WHERE id = ?').get(q.invoice_id) : null;
  return { ...decorateQuote(q, todayIso(), names), items, party, invoice, payments: [], shares: [] };
}));

const saveQuoteItems = (id, items) => {
  db.prepare('DELETE FROM quote_items WHERE quote_id = ?').run(id);
  const ins = db.prepare('INSERT INTO quote_items(quote_id, description, quantity, unit_price, unit_cost) VALUES (?,?,?,?,?)');
  for (const it of items) ins.run(id, str(it.description), Number(it.quantity), int(it.unit_price), int(it.unit_cost));
};

api.post('/quotes', wrap((req) => {
  const b = req.body;
  const v = invoicePayload({ ...b, kind: 'sale' });
  const status = QUOTE_STATUSES.includes(b.status) ? b.status : 'sent';
  const id = tx(() => {
    const r = db.prepare(`INSERT INTO quotes(number, party_id, date, valid_until, status, discount, tax_percent, subtotal, total, notes)
      VALUES (?,?,?,?,?,?,?,?,?,?)`).run(str(b.number) || nextNumber('quote'), b.party_id, v.date, v.due, status, v.discount, v.tax, v.subtotal, v.total, str(b.notes));
    saveQuoteItems(r.lastInsertRowid, v.items);
    return Number(r.lastInsertRowid);
  });
  return { id };
}));

api.put('/quotes/:id', wrap((req) => {
  const b = req.body;
  const cur = db.prepare('SELECT * FROM quotes WHERE id = ?').get(req.params.id);
  if (!cur) throw new HttpError(404, 'یافت نشد');
  const v = invoicePayload({ ...b, kind: 'sale' });
  tx(() => {
    db.prepare('UPDATE quotes SET number=?, party_id=?, date=?, valid_until=?, discount=?, tax_percent=?, subtotal=?, total=?, notes=? WHERE id=?')
      .run(str(b.number) || cur.number, b.party_id, v.date, v.due, v.discount, v.tax, v.subtotal, v.total, str(b.notes), cur.id);
    saveQuoteItems(cur.id, v.items);
  });
  return { ok: true };
}));

api.patch('/quotes/:id/status', wrap((req) => {
  if (!QUOTE_STATUSES.includes(req.body.status)) bad('وضعیت نامعتبر است');
  const r = db.prepare('UPDATE quotes SET status = ? WHERE id = ?').run(req.body.status, req.params.id);
  if (!r.changes) throw new HttpError(404, 'یافت نشد');
  return { ok: true };
}));

api.delete('/quotes/:id', wrap((req) => {
  const r = db.prepare('DELETE FROM quotes WHERE id = ?').run(req.params.id);
  if (!r.changes) throw new HttpError(404, 'یافت نشد');
  return { deleted: true };
}));

// the customer accepted: turn the quote into a real sale invoice (this is when the customer becomes a debtor)
api.post('/quotes/:id/convert', wrap((req) => {
  const q = db.prepare('SELECT * FROM quotes WHERE id = ?').get(req.params.id);
  if (!q) throw new HttpError(404, 'یافت نشد');
  if (q.invoice_id && db.prepare('SELECT id FROM invoices WHERE id = ?').get(q.invoice_id)) bad('این پیش‌فاکتور قبلاً به فاکتور تبدیل شده است');
  const items = db.prepare('SELECT * FROM quote_items WHERE quote_id = ? ORDER BY id').all(q.id);
  const date = reqDate(req.body?.date || todayIso());
  const party = db.prepare('SELECT credit_days FROM parties WHERE id = ?').get(q.party_id);
  const due = party?.credit_days ? addDaysIso(date, party.credit_days) : null;
  const id = tx(() => {
    const note = [str(q.notes), `بر اساس پیش‌فاکتور ${q.number}`].filter(Boolean).join('\n');
    const r = db.prepare(`INSERT INTO invoices(kind, number, party_id, date, due_date, receiver_partner_id, discount, tax_percent, subtotal, total, notes)
      VALUES ('sale',?,?,?,?,?,?,?,?,?,?)`).run(nextNumber('sale'), q.party_id, date, due, selfPartnerId(), q.discount, q.tax_percent, q.subtotal, q.total, note);
    const invId = Number(r.lastInsertRowid);
    saveItems(invId, items);
    db.prepare("UPDATE quotes SET invoice_id = ?, status = 'accepted' WHERE id = ?").run(invId, q.id);
    return invId;
  });
  return { invoice_id: id };
}));

// ---------- payments ----------
function paymentPayload(b) {
  if (!['in', 'out'].includes(b.direction)) bad('نوع تراکنش نامعتبر است');
  if (!b.party_id) bad('طرف حساب را انتخاب کنید');
  const amount = int(b.amount);
  if (amount <= 0) bad('مبلغ باید بیشتر از صفر باشد');
  const method = METHODS.includes(b.method) ? b.method : 'transfer';
  const cheque = method === 'cheque';
  return [b.direction, b.party_id, b.invoice_id || null, amount, reqDate(b.date), method, str(b.reference),
    b.partner_id || selfPartnerId(), cheque ? str(b.cheque_number) : null, cheque ? str(b.cheque_bank) : null,
    cheque ? optDate(b.cheque_due_date) : null, cheque ? (['pending', 'cleared', 'bounced'].includes(b.cheque_status) ? b.cheque_status : 'pending') : null,
    str(b.notes)];
}

api.get('/payments', wrap((req) => {
  const q = req.query;
  // what each payment actually paid (contract payments go to the oldest open month, leftovers FIFO)
  const applied = new Map();
  for (const a of computeAllocations().allocations) {
    if (!applied.has(a.payment.id)) applied.set(a.payment.id, []);
    applied.get(a.payment.id).push(a.invoice
      ? { invoice_id: a.invoice.id, number: a.invoice.number, period_key: a.invoice.period_key, amount: a.amount }
      : { invoice_id: null, amount: a.amount });
  }
  const rows = db.prepare(`SELECT pay.*, p.name party_name, i.number invoice_number, pr.name partner_name,
    (SELECT COUNT(*) FROM settlements s WHERE s.payment_id = pay.id) settlements_count
    FROM payments pay JOIN parties p ON p.id = pay.party_id LEFT JOIN invoices i ON i.id = pay.invoice_id
    LEFT JOIN partners pr ON pr.id = pay.partner_id ORDER BY pay.date DESC, pay.id DESC`).all();
  return rows.filter((r) => (!q.direction || r.direction === q.direction) && (!q.party_id || r.party_id == q.party_id)
    && (!q.method || r.method === q.method)).map((r) => ({ ...r, applied: applied.get(r.id) || [] }));
}));
api.post('/payments', wrap((req) => {
  const fields = paymentPayload(req.body);
  const settles = (Array.isArray(req.body.settlements) ? req.body.settlements : [])
    .map((x) => ({ from: Number(x.from_partner_id), to: Number(x.to_partner_id), amount: int(x.amount) }))
    .filter((x) => x.from && x.to && x.from !== x.to && x.amount > 0);
  if (settles.length && fields[0] !== 'in') bad('تسویه همزمان فقط برای دریافتی‌ها است');
  const id = tx(() => {
    const r = db.prepare(`INSERT INTO payments(direction, party_id, invoice_id, amount, date, method, reference, partner_id, cheque_number, cheque_bank, cheque_due_date, cheque_status, notes)
      VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)`).run(...fields);
    const pid = Number(r.lastInsertRowid);
    const party = db.prepare('SELECT name FROM parties WHERE id = ?').get(fields[1])?.name || '';
    const ins = db.prepare('INSERT INTO settlements(from_partner_id, to_partner_id, amount, date, notes, payment_id) VALUES (?,?,?,?,?,?)');
    for (const x of settles) ins.run(x.from, x.to, x.amount, fields[4], `سهم از دریافتی ${party}`, pid);
    return pid;
  });
  return { id, settlements: settles.length };
}));
api.put('/payments/:id', wrap((req) => {
  db.prepare(`UPDATE payments SET direction=?, party_id=?, invoice_id=?, amount=?, date=?, method=?, reference=?, partner_id=?, cheque_number=?, cheque_bank=?, cheque_due_date=?, cheque_status=?, notes=? WHERE id=?`)
    .run(...paymentPayload(req.body), req.params.id);
  return { ok: true };
}));
api.patch('/payments/:id/cheque', wrap((req) => {
  if (!['pending', 'cleared', 'bounced'].includes(req.body.status)) bad('وضعیت نامعتبر است');
  db.prepare("UPDATE payments SET cheque_status = ? WHERE id = ? AND method = 'cheque'").run(req.body.status, req.params.id);
  return { ok: true };
}));
api.delete('/payments/:id', wrap((req) => { db.prepare('DELETE FROM payments WHERE id = ?').run(req.params.id); return { ok: true }; }));

// ---------- dashboard ----------
api.get('/dashboard', wrap((req) => {
  generateContractInvoices();
  const today = todayIso();
  const t = isoToJ(today);
  let [jy, jm] = [t.jy, t.jm];
  if (/^\d{4}-\d{2}$/.test(req.query.period || '')) [jy, jm] = req.query.period.split('-').map(Number);
  const key = periodKey(jy, jm);
  const range = jMonthRange(jy, jm);
  const inRange = (d) => d >= range.from && d <= range.to;

  const { invoices, allocations } = computeAllocations();
  const names = new Map(db.prepare('SELECT id, name FROM parties').all().map((p) => [p.id, p.name]));
  const partnerNames = new Map(db.prepare('SELECT id, name, color FROM partners').all().map((p) => [p.id, p]));
  const balances = [...partyBalances().values()];
  const payments = db.prepare('SELECT * FROM payments').all().filter((p) => !(p.method === 'cheque' && p.cheque_status === 'bounced'));
  const costs = new Map(db.prepare('SELECT invoice_id, SUM(quantity * unit_cost) cost FROM invoice_items GROUP BY invoice_id').all().map((r) => [r.invoice_id, r.cost]));
  const invList = [...invoices.values()];

  const sum = (arr, f) => arr.reduce((s, x) => s + f(x), 0);
  const monthSales = invList.filter((i) => i.kind === 'sale' && inRange(i.date));
  const totals = {
    receivable: sum(balances.filter((b) => b.balance > 0), (b) => b.balance),
    payable: sum(balances.filter((b) => b.balance < 0), (b) => -b.balance),
    month_in: sum(payments.filter((p) => p.direction === 'in' && inRange(p.date)), (p) => p.amount),
    month_out: sum(payments.filter((p) => p.direction === 'out' && inRange(p.date)), (p) => p.amount),
    month_sales: sum(monthSales, (i) => i.total),
    month_profit: sum(monthSales, (i) => i.total - Math.round(costs.get(i.id) || 0)),
    month_service: sum(invList.filter((i) => i.kind === 'service' && inRange(i.date)), (i) => i.total),
    month_purchases: sum(invList.filter((i) => i.kind === 'purchase' && inRange(i.date)), (i) => i.total),
  };

  // Contracts of the selected month: who paid, who didn't
  const contracts = db.prepare('SELECT c.*, p.name party_name FROM contracts c JOIN parties p ON p.id = c.party_id').all();
  const issued = db.prepare('SELECT period_key FROM invoices WHERE contract_id = ?'); // cancelled ones too
  const contractMonth = [];
  for (const c of contracts) {
    // unpaid bills due up to the end of the selected month, oldest first: a payment settles them in this order
    const open = invList.filter((i) => i.contract_id === c.id && i.paid < i.total && i.date <= range.to);
    const arrears = open.filter((i) => i.date < range.from).map((i) => ({ invoice_id: i.id, period_key: i.period_key, remaining: i.total - i.paid }));
    const owed = {
      interval_months: c.interval_months, arrears, arrears_total: arrears.reduce((s, x) => s + x.remaining, 0),
      pay_invoice_id: open[0]?.id || null, pay_amount: open[0] ? open[0].total - open[0].paid : 0,
    };
    const inv = invList.find((i) => i.contract_id === c.id && inRange(i.date));
    if (!inv) {
      const billed = new Set(issued.all(c.id).map((r) => r.period_key));
      const sched = contractSchedule(c, range.to).find((s) => inRange(s.date) && !billed.has(s.period_key));
      if (!sched) continue;
      contractMonth.push({ contract_id: c.id, title: c.title, party_id: c.party_id, party_name: c.party_name, date: sched.date, period_key: sched.period_key,
        total: c.amount, paid: 0, status: 'upcoming', receiver: partnerNames.get(c.receiver_partner_id)?.name,
        receiver_id: c.receiver_partner_id, ...owed });
      continue;
    }
    contractMonth.push({ contract_id: c.id, invoice_id: inv.id, title: c.title, party_id: c.party_id, party_name: c.party_name,
      date: inv.date, period_key: inv.period_key, total: inv.total, paid: inv.paid, status: invoiceStatus(inv, today), receiver: partnerNames.get(inv.receiver_partner_id || c.receiver_partner_id)?.name,
      receiver_id: inv.receiver_partner_id || c.receiver_partner_id, ...owed });
  }
  contractMonth.sort((a, b) => (a.date < b.date ? -1 : 1));

  const open = invList.filter((i) => i.paid < i.total).map((i) => ({ id: i.id, kind: i.kind, number: i.number, party_id: i.party_id,
    party_name: names.get(i.party_id), date: i.date, due_date: i.due_date, period_key: i.period_key, total: i.total, remaining: i.total - i.paid, status: invoiceStatus(i, today) }));
  const overdue = open.filter((i) => i.kind !== 'purchase' && i.status.startsWith('overdue')).sort((a, b) => (a.due_date < b.due_date ? -1 : 1));
  const payables = open.filter((i) => i.kind === 'purchase').sort((a, b) => ((a.due_date || a.date) < (b.due_date || b.date) ? -1 : 1));

  const cheques = db.prepare(`SELECT pay.*, p.name party_name FROM payments pay JOIN parties p ON p.id = pay.party_id
    WHERE method = 'cheque' AND cheque_status = 'pending' ORDER BY cheque_due_date`).all();

  // last 12 months chart
  const chart = [];
  for (let k = 11; k >= 0; k--) {
    const m = addJMonths(jy, jm, -k);
    const r = jMonthRange(m.jy, m.jm);
    const within = (d) => d >= r.from && d <= r.to;
    chart.push({ key: periodKey(m.jy, m.jm), jy: m.jy, jm: m.jm,
      in: sum(payments.filter((p) => p.direction === 'in' && within(p.date)), (p) => p.amount),
      out: sum(payments.filter((p) => p.direction === 'out' && within(p.date)), (p) => p.amount),
      income: sum(invList.filter((i) => i.kind !== 'purchase' && within(i.date)), (i) => i.total),
    });
  }

  const debtors = balances.filter((b) => b.balance > 0).sort((a, b) => b.balance - a.balance).slice(0, 8)
    .map((b) => ({ id: b.id, name: names.get(b.id), balance: b.balance }));
  const creditors = balances.filter((b) => b.balance < 0).sort((a, b) => a.balance - b.balance).slice(0, 8)
    .map((b) => ({ id: b.id, name: names.get(b.id), balance: -b.balance }));

  const recent = db.prepare(`SELECT pay.*, p.name party_name, pr.name partner_name FROM payments pay JOIN parties p ON p.id = pay.party_id
    LEFT JOIN partners pr ON pr.id = pay.partner_id ORDER BY pay.date DESC, pay.id DESC LIMIT 8`).all();

  // the two dashboards: contracts and buying/selling, each with its own figures
  const sides = sideFigures({ invoices: invList, allocations, open, cheques, costs, range, today,
    months: chart.map((m) => ({ ...m, ...jMonthRange(m.jy, m.jm) })) });
  // quotes still waiting: for the customer's answer, or for being turned into an invoice
  sides.trade.quotes = db.prepare('SELECT * FROM quotes WHERE invoice_id IS NULL ORDER BY date DESC, id DESC').all()
    .map((q) => ({ id: q.id, number: q.number, party_id: q.party_id, party_name: names.get(q.party_id), date: q.date,
      valid_until: q.valid_until, total: q.total, state: quoteState(q, today) }))
    .filter((q) => ['draft', 'sent', 'accepted'].includes(q.state));
  sides.trade.recent = invList.filter((i) => i.kind !== 'service').sort((a, b) => (a.date < b.date ? 1 : a.date > b.date ? -1 : b.id - a.id)).slice(0, 6)
    .map((i) => ({ id: i.id, kind: i.kind, number: i.number, party_id: i.party_id, party_name: names.get(i.party_id), date: i.date,
      total: i.total, remaining: i.total - i.paid, status: invoiceStatus(i, today) }));
  // balances brought over from before the app belong to neither side
  sides.opening = {
    receivable: sum(balances.filter((b) => b.opening_balance > 0), (b) => b.opening_balance),
    payable: sum(balances.filter((b) => b.opening_balance < 0), (b) => -b.opening_balance),
  };

  return { period: key, today, totals, contract_month: contractMonth, overdue, payables, cheques, chart, debtors, creditors,
    partners: partnerPositions(allocations), recent, ...sides };
}));

// ---------- backup ----------
const PRIVATE_SETTINGS = ['secret'];
const TABLES = ['settings', 'users', 'parties', 'partners', 'contracts', 'contract_shares', 'invoices', 'invoice_items', 'payments', 'settlements', 'quotes', 'quote_items'];
api.get('/backup', wrap((req, res) => {
  const data = { app: 'financefly', version: 1, exported_at: new Date().toISOString() };
  for (const t of TABLES) data[t] = db.prepare(`SELECT * FROM ${t}`).all();
  // the session signing key never leaves the server: a leaked backup must not let anyone forge a login
  data.settings = data.settings.filter((r) => !PRIVATE_SETTINGS.includes(r.key));
  res.setHeader('Content-Disposition', `attachment; filename="financefly-backup-${todayIso()}.json"`);
  res.json(data);
}));
api.post('/restore', wrap((req) => {
  const data = req.body;
  if (data?.app !== 'financefly' || typeof data !== 'object') bad('فایل پشتیبان نامعتبر است');
  for (const t of TABLES) if (data[t] !== undefined && !Array.isArray(data[t])) bad('فایل پشتیبان نامعتبر است');
  if (!Array.isArray(data.users) || !data.users.length) bad('فایل پشتیبان کاربری ندارد');
  const keep = Object.fromEntries(PRIVATE_SETTINGS.map((k) => [k, getSetting(k)]));
  tx(() => {
    db.exec('PRAGMA defer_foreign_keys = ON');
    for (const t of [...TABLES].reverse()) db.prepare(`DELETE FROM ${t}`).run();
    for (const t of TABLES) {
      // only real columns of the table: keys of the file are never put into the SQL text
      const allowed = new Set(db.prepare(`PRAGMA table_info(${t})`).all().map((c) => c.name));
      for (const row of data[t] || []) {
        if (!row || typeof row !== 'object' || Array.isArray(row)) bad('فایل پشتیبان نامعتبر است');
        if (t === 'settings' && PRIVATE_SETTINGS.includes(row.key)) continue;
        const cols = Object.keys(row).filter((c) => allowed.has(c));
        if (!cols.length) continue;
        const vals = cols.map((c) => {
          const v = row[c];
          if (v === null || typeof v === 'number' || typeof v === 'string') return v;
          if (typeof v === 'boolean') return v ? 1 : 0;
          bad('فایل پشتیبان نامعتبر است');
        });
        db.prepare(`INSERT INTO ${t} (${cols.map((c) => `"${c}"`).join(',')}) VALUES (${cols.map(() => '?').join(',')})`).run(...vals);
      }
    }
    for (const [k, v] of Object.entries(keep)) if (v) setSetting(k, v);
    // sessions of the restored users start fresh
    db.prepare('UPDATE users SET session_version = session_version + 1').run();
  });
  generateContractInvoices();
  return { ok: true };
}));

// ---------- errors ----------
api.use((err, req, res, _next) => {
  const status = err.status || 500;
  if (status === 500) console.error(err);
  res.status(status).json({ error: status === 500 ? 'خطای داخلی سرور' : err.message });
});
