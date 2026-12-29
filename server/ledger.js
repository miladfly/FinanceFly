// Core accounting: invoice settlement (FIFO), party balances and partner positions.
import { db, selfPartnerId } from './db.js';
import { todayIso } from './jalali.js';

const valid = (p) => !(p.method === 'cheque' && p.cheque_status === 'bounced');

/**
 * Allocates payments to invoices. A payment linked to an invoice is applied to it first;
 * a payment linked to any month of a contract pays that contract's months in order, oldest
 * first (a customer who pays one month pays the oldest month they owe, whichever month's
 * button was used). Whatever is left (and unlinked payments) is applied FIFO to the oldest
 * open invoices of the same party and direction; money meant for one side of the business
 * (a sale invoice, or a contract bill) pays that side first.
 * Returns { invoices: Map(id -> {paid}), allocations: [{payment, invoice|null, amount}] }
 */
export function computeAllocations() {
  const invoices = db.prepare('SELECT * FROM invoices WHERE cancelled = 0 ORDER BY date, id').all();
  const payments = db.prepare('SELECT * FROM payments ORDER BY date, id').all().filter(valid);
  const inv = new Map(invoices.map((i) => [i.id, { ...i, paid: 0 }]));
  const months = new Map(); // contract id -> its invoices, oldest first
  for (const i of inv.values()) {
    if (!i.contract_id) continue;
    if (!months.has(i.contract_id)) months.set(i.contract_id, []);
    months.get(i.contract_id).push(i);
  }
  const allocations = [];
  const leftovers = [];
  for (const p of payments) {
    let rest = p.amount;
    const target = p.invoice_id && inv.get(p.invoice_id);
    if (target) {
      for (const t of target.contract_id ? months.get(target.contract_id) : [target]) {
        if (rest <= 0) break;
        const amt = Math.min(rest, Math.max(t.total - t.paid, 0));
        if (amt > 0) { t.paid += amt; rest -= amt; allocations.push({ payment: p, invoice: t, amount: amt }); }
      }
    }
    if (rest > 0) leftovers.push({ p, rest });
  }
  for (const l of leftovers) {
    const dirKinds = l.p.direction === 'in' ? ['sale', 'service'] : ['purchase'];
    const meant = inv.get(l.p.invoice_id)?.kind;
    const order = meant ? [...inv.values()].sort((a, b) => (a.kind !== meant) - (b.kind !== meant)) : inv.values();
    for (const i of order) {
      if (l.rest <= 0) break;
      if (i.party_id !== l.p.party_id || !dirKinds.includes(i.kind)) continue;
      const amt = Math.min(l.rest, i.total - i.paid);
      if (amt <= 0) continue;
      i.paid += amt; l.rest -= amt;
      allocations.push({ payment: l.p, invoice: i, amount: amt });
    }
    if (l.rest > 0) allocations.push({ payment: l.p, invoice: null, amount: l.rest });
  }
  return { invoices: inv, allocations };
}

export function invoiceStatus(i, today = todayIso()) {
  if (i.cancelled) return 'cancelled';
  if (i.paid >= i.total) return 'paid';
  if (i.due_date && i.due_date < today) return i.paid > 0 ? 'overdue_partial' : 'overdue';
  return i.paid > 0 ? 'partial' : 'unpaid';
}

/** Balance per party. positive = they owe me (بدهکار), negative = I owe them (بستانکار). */
export function partyBalances() {
  const rows = db.prepare(`
    SELECT p.id, p.opening_balance,
      COALESCE((SELECT SUM(total) FROM invoices WHERE party_id = p.id AND cancelled = 0 AND kind IN ('sale','service')), 0) AS sold,
      COALESCE((SELECT SUM(total) FROM invoices WHERE party_id = p.id AND cancelled = 0 AND kind = 'purchase'), 0) AS bought,
      COALESCE((SELECT SUM(amount) FROM payments WHERE party_id = p.id AND direction = 'in'
        AND NOT (method = 'cheque' AND cheque_status = 'bounced')), 0) AS received,
      COALESCE((SELECT SUM(amount) FROM payments WHERE party_id = p.id AND direction = 'out'
        AND NOT (method = 'cheque' AND cheque_status = 'bounced')), 0) AS paid
    FROM parties p`).all();
  const map = new Map();
  for (const r of rows) {
    map.set(r.id, { ...r, balance: r.opening_balance + r.sold - r.received - r.bought + r.paid });
  }
  return map;
}

/** Splits an amount by share percents; the last partner takes the rounding remainder. */
export function splitShares(amount, shares) {
  const totalPct = shares.reduce((s, x) => s + Number(x.percent), 0) || 100;
  let given = 0;
  return shares.map((s, idx) => {
    const part = idx === shares.length - 1 ? amount - given : Math.round((amount * s.percent) / totalPct);
    given += part;
    return { partner_id: s.partner_id, part };
  });
}

/**
 * Partner positions. For each received payment portion that is allocated to a contract
 * (service) invoice, the money is split by the invoice's share snapshot. Everything else
 * belongs entirely to "self". The holder of the money is whoever received the payment.
 * net > 0 => this partner holds money that belongs to others (must pay out).
 */
export function partnerPositions(allocs = computeAllocations().allocations) {
  const self = selfPartnerId();
  const partners = db.prepare('SELECT * FROM partners ORDER BY is_self DESC, id').all();
  const pos = new Map(partners.map((p) => [p.id, { ...p, held: 0, entitled: 0, settled_out: 0, settled_in: 0 }]));
  const get = (id) => pos.get(id) || pos.get(self);
  for (const a of allocs) {
    if (a.payment.direction !== 'in') continue;
    const holder = a.payment.partner_id || self;
    get(holder).held += a.amount;
    let shares = null;
    if (a.invoice && a.invoice.kind === 'service' && a.invoice.shares_json) {
      try { shares = JSON.parse(a.invoice.shares_json); } catch { shares = null; }
    }
    if (!shares || !shares.length) { get(self).entitled += a.amount; continue; }
    for (const s of splitShares(a.amount, shares)) get(s.partner_id).entitled += s.part;
  }
  for (const s of db.prepare('SELECT * FROM settlements').all()) {
    get(s.from_partner_id).settled_out += s.amount;
    get(s.to_partner_id).settled_in += s.amount;
  }
  return [...pos.values()].map((p) => ({
    ...p,
    net: p.held - p.entitled - p.settled_out + p.settled_in,
  }));
}
