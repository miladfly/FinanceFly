// Automatically creates the periodic invoices of IT contracts based on the Jalali calendar.
// The work is done first and paid for afterwards: the work of Mehr is billed in Aban.
import fs from 'node:fs';
import { db, DB_PATH, getSetting, setSetting, nextNumber, selfPartnerId, tx } from './db.js';
import { isoToJ, addJMonths, jDate, periodKey, todayIso } from './jalali.js';

export function contractShares(contractId) {
  return db.prepare('SELECT partner_id, percent FROM contract_shares WHERE contract_id = ?').all(contractId)
    .map((r) => ({ partner_id: r.partner_id, percent: r.percent }));
}

/** When the work period that starts in Jalali month (jy, jm) is billed: the billing day of the month after it. */
function billDate(c, jy, jm) {
  const pay = addJMonths(jy, jm, c.interval_months);
  return jDate(pay.jy, pay.jm, c.billing_day);
}

/** The k-th work period: its first day, the day it is billed and the month that names it. */
function workPeriod(c, k) {
  const s = isoToJ(c.start_date);
  const { jy, jm } = addJMonths(s.jy, s.jm, k * c.interval_months);
  return { from: jDate(jy, jm, s.jd), date: billDate(c, jy, jm), period_key: periodKey(jy, jm) };
}

/** Work periods of a contract whose bill falls due by `until`. */
export function contractSchedule(c, until) {
  const out = [];
  if (!c.active && !c.bill_until) return out; // stopped: nothing more to bill
  // no work after the end date, nor after the day a contract was stopped
  const cut = [c.end_date, c.active ? null : c.bill_until].filter(Boolean).sort()[0];
  for (let k = 0; k < 1200; k++) {
    const p = workPeriod(c, k);
    if (p.date > until || (cut && p.from >= cut)) break;
    out.push(p);
  }
  return out;
}

/** The period being worked on today, if its bill is still to come. */
export function runningPeriod(c, today = todayIso()) {
  if (c.end_date && today >= c.end_date) return null;
  for (let k = 0; k < 1200; k++) {
    const p = workPeriod(c, k);
    if (p.from > today) return null;
    const next = workPeriod(c, k + 1).from;
    if (next > today) return p.date > today ? { ...p, next } : null;
  }
  return null;
}

/** Stop a contract. Work already finished is still billed; the running period only if asked. */
export function stopContract(c, withCurrent = false) {
  const today = todayIso();
  const running = runningPeriod(c, today);
  const until = running ? (withCurrent ? running.next : running.from) : today;
  db.prepare('UPDATE contracts SET active = 0, bill_until = ? WHERE id = ?').run(until, c.id);
}

/**
 * One-time move from billing in advance to billing after the work. Invoices already issued keep
 * their month and get the date on which that month's work is now paid for. Those whose date has
 * not come yet are removed (they are issued again on that day); a payment recorded on one of them
 * goes to the contract's oldest remaining invoice.
 */
function moveBillsAfterWork(today) {
  if (getSetting('contract_billing') === 'after_work') return;
  const rows = db.prepare(`SELECT i.id, i.contract_id, i.period_key, i.date, i.due_date, i.cancelled, c.interval_months, c.billing_day, c.active
    FROM invoices i JOIN contracts c ON c.id = i.contract_id WHERE i.period_key IS NOT NULL`).all();
  // keep a copy of the data as it was before the change
  const copy = `${DB_PATH}.before-billing-change`;
  if (rows.length && !fs.existsSync(copy)) db.exec(`VACUUM INTO '${copy.replaceAll("'", "''")}'`);
  const early = [];
  tx(() => {
    const move = db.prepare('UPDATE invoices SET date = ?, due_date = ? WHERE id = ?');
    for (const r of rows) {
      const [jy, jm] = r.period_key.split('-').map(Number);
      const date = billDate(r, jy, jm);
      if (date > today && r.active && !r.cancelled) early.push(r);
      // a later payment deadline typed by hand is kept
      else move.run(date, r.due_date > r.date && r.due_date > date ? r.due_date : date, r.id);
    }
    const removed = new Set(early.map((r) => r.id));
    for (const r of early) {
      const keep = db.prepare('SELECT id FROM invoices WHERE contract_id = ? AND cancelled = 0 ORDER BY date, id').all(r.contract_id)
        .find((x) => !removed.has(x.id));
      db.prepare('UPDATE payments SET invoice_id = ? WHERE invoice_id = ?').run(keep?.id ?? null, r.id);
      db.prepare('DELETE FROM invoices WHERE id = ?').run(r.id);
    }
    setSetting('contract_billing', 'after_work');
  });
  if (rows.length) console.log(`contracts are now billed after the work: ${rows.length - early.length} invoice(s) re-dated, ${early.length} not yet due removed`);
}

export function generateContractInvoices(onlyContractId = null) {
  const today = todayIso();
  moveBillsAfterWork(today);
  const contracts = onlyContractId
    ? db.prepare('SELECT * FROM contracts WHERE id = ?').all(onlyContractId)
    : db.prepare('SELECT * FROM contracts WHERE active = 1 OR bill_until IS NOT NULL').all();
  const exists = db.prepare('SELECT 1 FROM invoices WHERE contract_id = ? AND period_key = ?');
  const ins = db.prepare(`INSERT INTO invoices
    (kind, number, party_id, date, due_date, contract_id, period_key, shares_json, receiver_partner_id, subtotal, total, notes)
    VALUES ('service', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`);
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
