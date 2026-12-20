// Automatically creates the periodic invoices of IT contracts based on the Jalali calendar.
import { db, nextNumber, selfPartnerId } from './db.js';
import { isoToJ, addJMonths, jDate, periodKey, todayIso } from './jalali.js';

export function contractShares(contractId) {
  return db.prepare('SELECT partner_id, percent FROM contract_shares WHERE contract_id = ?').all(contractId)
    .map((r) => ({ partner_id: r.partner_id, percent: r.percent }));
}

/** Billing dates of a contract (iso strings) up to `until`, each with its Jalali period key. */
export function contractSchedule(c, until) {
  const out = [];
  const s = isoToJ(c.start_date);
  let first = null;
  // first billing date on/after start date
  for (let i = 0; i < 2; i++) {
    const { jy, jm } = addJMonths(s.jy, s.jm, i);
    const d = jDate(jy, jm, c.billing_day);
    if (d >= c.start_date) { first = { jy, jm }; break; }
  }
  if (!first) return out;
  for (let k = 0; k < 1200; k++) {
    const { jy, jm } = addJMonths(first.jy, first.jm, k * c.interval_months);
    const date = jDate(jy, jm, c.billing_day);
    if (date > until) break;
    if (c.end_date && date > c.end_date) break;
    out.push({ date, period_key: periodKey(jy, jm) });
  }
  return out;
}

const insertInvoice = () => db.prepare(`INSERT INTO invoices
  (kind, number, party_id, date, due_date, contract_id, period_key, shares_json, receiver_partner_id, subtotal, total, notes)
  VALUES ('service', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`);

export function generateContractInvoices(onlyContractId = null) {
  const today = todayIso();
  const contracts = onlyContractId
    ? db.prepare('SELECT * FROM contracts WHERE id = ? AND active = 1').all(onlyContractId)
    : db.prepare('SELECT * FROM contracts WHERE active = 1').all();
  const exists = db.prepare('SELECT 1 FROM invoices WHERE contract_id = ? AND period_key = ?');
  const ins = insertInvoice();
  const addItem = db.prepare('INSERT INTO invoice_items(invoice_id, description, quantity, unit_price) VALUES (?, ?, 1, ?)');
  let created = 0;
  for (const c of contracts) {
    const shares = JSON.stringify(contractShares(c.id));
    for (const p of contractSchedule(c, today)) {
      if (exists.get(c.id, p.period_key)) continue;
      const [jy, jm] = p.period_key.split('-');
      const r = ins.run(nextNumber('service'), c.party_id, p.date, p.date, c.id, p.period_key, shares,
        c.receiver_partner_id || selfPartnerId(), c.amount, c.amount, null);
      addItem.run(r.lastInsertRowid, `${c.title} — دوره ${jy}/${jm}`, c.amount);
      created++;
    }
  }
  return created;
}
