// The two sides of the business, reported apart on the two dashboards:
// IT contracts (contract and service bills) and buying/selling (sale and purchase invoices).
import { db, selfPartnerId } from './db.js';
import { splitShares } from './ledger.js';

const sum = (rows, f) => rows.reduce((s, x) => s + f(x), 0);

/** Open invoice amounts per company, the largest first. */
function perParty(rows) {
  const groups = new Map();
  for (const i of rows) {
    const g = groups.get(i.party_id) || { id: i.party_id, name: i.party_name, balance: 0, count: 0 };
    g.balance += i.remaining;
    g.count += 1;
    groups.set(i.party_id, g);
  }
  return [...groups.values()].sort((a, b) => b.balance - a.balance);
}

/**
 * invoices: every live invoice with its paid amount; open: the unpaid ones as the API returns them;
 * range: the selected month; months: the months of the chart, oldest first.
 */
export function sideFigures({ invoices, allocations, open, cheques, costs, range, months, today }) {
  const self = selfPartnerId();
  const byId = new Map(invoices.map((i) => [i.id, i]));
  const saleParties = new Set(invoices.filter((i) => i.kind === 'sale').map((i) => i.party_id));
  const contracts = db.prepare('SELECT * FROM contracts WHERE active = 1 ORDER BY id').all();
  const contractOf = new Map(contracts.map((c) => [c.party_id, c.id]));
  const sharesOf = db.prepare('SELECT partner_id, percent FROM contract_shares WHERE contract_id = ? ORDER BY id');
  const within = (r) => (d) => d >= r.from && d <= r.to;
  const inMonth = within(range);

  // A portion of a payment follows the invoice it pays. Money not matched to an invoice yet (an advance)
  // belongs to contracts when it was made for a contract bill, or comes from a company that has
  // a running contract and never bought anything.
  const sideOf = (a) => {
    const kind = a.invoice?.kind || (a.payment.direction === 'out' ? 'purchase' : byId.get(a.payment.invoice_id)?.kind);
    if (kind) return kind === 'service' ? 'contracts' : 'trade';
    return contractOf.has(a.payment.party_id) && !saleParties.has(a.payment.party_id) ? 'contracts' : 'trade';
  };
  // how much of a contract receipt is my own share
  const myPart = (a) => {
    let shares = null;
    if (a.invoice) {
      try { shares = JSON.parse(a.invoice.shares_json || 'null'); } catch { shares = null; }
    } else {
      const contract = byId.get(a.payment.invoice_id)?.contract_id || contractOf.get(a.payment.party_id);
      if (contract) shares = sharesOf.all(contract);
    }
    if (!shares?.length) return a.amount;
    return sum(splitShares(a.amount, shares).filter((s) => Number(s.partner_id) === self), (s) => s.part);
  };

  const receipts = allocations.filter((a) => a.payment.direction === 'in' && sideOf(a) === 'contracts')
    .map((a) => ({ date: a.payment.date, amount: a.amount, mine: myPart(a) }));

  // a cheque counts on the side that gets most of its money
  const weight = new Map();
  for (const a of allocations) weight.set(a.payment.id, (weight.get(a.payment.id) || 0) + (sideOf(a) === 'contracts' ? a.amount : -a.amount));
  const contractCheque = (c) => (weight.get(c.id) || 0) > 0;

  const overdue = (kind) => open.filter((i) => i.kind === kind && i.status.startsWith('overdue')).sort((a, b) => (a.due_date < b.due_date ? -1 : 1));
  const owed = (kind) => sum(open.filter((i) => i.kind === kind), (i) => i.remaining);
  const monthOf = (kind) => invoices.filter((i) => i.kind === kind && inMonth(i.date));
  const billed = (kind, r) => sum(invoices.filter((i) => i.kind === kind && within(r)(i.date)), (i) => i.total);

  const running = contracts.filter((c) => c.start_date <= today && (!c.end_date || c.end_date >= today));
  const sales = monthOf('sale');

  return {
    contracts: {
      receivable: owed('service'),
      running: running.length,
      monthly: Math.round(sum(running, (c) => c.amount / (c.interval_months || 1))),
      received: sum(receipts.filter((x) => inMonth(x.date)), (x) => x.amount),
      my_share: sum(receipts.filter((x) => inMonth(x.date)), (x) => x.mine),
      overdue: overdue('service'),
      cheques: cheques.filter(contractCheque),
      // same shape as the cash chart: in = money received for contracts, out = my share of it
      chart: months.map((m) => {
        const rows = receipts.filter((x) => within(m)(x.date));
        return { key: m.key, jy: m.jy, jm: m.jm, in: sum(rows, (x) => x.amount), out: sum(rows, (x) => x.mine) };
      }),
    },
    trade: {
      sales: sum(sales, (i) => i.total),
      collected: sum(sales, (i) => Math.min(i.paid, i.total)),
      purchases: sum(monthOf('purchase'), (i) => i.total),
      profit: sum(sales, (i) => i.total - Math.round(costs.get(i.id) || 0)),
      receivable: owed('sale'),
      payable: owed('purchase'),
      overdue: overdue('sale'),
      payables: open.filter((i) => i.kind === 'purchase').sort((a, b) => ((a.due_date || a.date) < (b.due_date || b.date) ? -1 : 1)),
      cheques: cheques.filter((c) => !contractCheque(c)),
      // in = sales, out = purchases
      chart: months.map((m) => ({ key: m.key, jy: m.jy, jm: m.jm, in: billed('sale', m), out: billed('purchase', m) })),
      debtors: perParty(open.filter((i) => i.kind === 'sale')),
      creditors: perParty(open.filter((i) => i.kind === 'purchase')),
    },
  };
}
