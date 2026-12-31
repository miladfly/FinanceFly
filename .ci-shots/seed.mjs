// CI only: fills a fresh server with made-up data for the screenshots.
const base = process.env.BASE || 'http://127.0.0.1:3999';
let token = null;
async function call(method, path, body) {
  const headers = {};
  if (token) headers.Authorization = `Bearer ${token}`;
  if (body) headers['Content-Type'] = 'application/json';
  const r = await fetch(`${base}/api${path}`, { method, headers, body: body ? JSON.stringify(body) : undefined });
  const data = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(`${method} ${path}: ${r.status} ${data.error || ''}`);
  return data;
}
const day = (n) => new Date(Date.now() + n * 86400000).toISOString().slice(0, 10);

token = (await call('POST', '/auth/setup', { username: 'demo', password: 'demo-12345', owner_name: 'آرمان', business_name: 'شرکت نمونه شبکه' })).token;
await call('PUT', '/settings', {
  tagline: 'خدمات شبکه، سرور و تجهیزات', phone: '021-00000000', website: 'example.com', address: 'تهران، خیابان نمونه، پلاک ۱',
  bank_info: 'شماره کارت: 6037-0000-0000-0000\nشبا: IR12 0000 0000 0000 0000 0000 01\nتماس واریز 021-88881234\nبه نام: آرمان', invoice_footer: 'تجهیزات دارای ۶ ماه ضمانت است.',
});
const nima = (await call('POST', '/partners', { name: 'نیما', color: '#b96a35', phone: '09120000000' })).id;
const paria = (await call('POST', '/partners', { name: 'پریا', color: '#0f7a78' })).id;
const me = (await call('GET', '/partners')).find((p) => p.is_self).id;
const party = async (name, kind, extra = {}) => (await call('POST', '/parties', { name, kind, ...extra })).id;
const sepidar = await party('بازرگانی سپیدار', 'customer', { contact_person: 'آقای نمونه', phone: '021-11111111' });
const mehr = await party('کلینیک مهرگان', 'customer', { address: 'تهران، خیابان دوم', national_id: '10100000000' });
const kavosh = await party('فنی‌مهندسی کاوش', 'customer');
const dana = await party('هلدینگ دانا', 'customer');
const supplier = await party('تامین قطعه نوین', 'supplier', { credit_days: 30, phone: '021-22222222' });

const contract = (party_id, title, amount, shares, receiver, start = '2026-09-23') => call('POST', '/contracts', {
  party_id, title, amount, interval_months: 1, billing_day: 1, start_date: start, receiver_partner_id: receiver, active: true,
  shares: shares.map(([partner_id, percent]) => ({ partner_id, percent })),
});
await contract(sepidar, 'پشتیبانی شبکه و سرور', 55000000, [[me, 50], [nima, 50]], me);
await contract(mehr, 'نگهداری سرور', 20000000, [[me, 40], [nima, 30], [paria, 30]], nima);
await contract(kavosh, 'پشتیبانی شبکه', 12000000, [[me, 100]], me);
await contract(dana, 'مدیریت زیرساخت', 45000000, [[me, 50], [paria, 50]], paria, '2026-10-23');

const pay = (party_id, amount, partner_id, extra = {}) => call('POST', '/payments', {
  direction: 'in', party_id, amount, date: day(-3), method: 'transfer', partner_id, ...extra,
});
await pay(sepidar, 55000000, me);
await pay(mehr, 40000000, nima);
await pay(dana, 45000000, paria, { date: day(-20) });
await pay(kavosh, 12000000, me, { method: 'cheque', cheque_number: '123456', cheque_bank: 'بانک نمونه', cheque_due_date: day(5), cheque_status: 'pending' });
await call('POST', '/settlements', { from_partner_id: nima, to_partner_id: me, amount: 6000000, date: day(-1), notes: 'بخشی از سهم مهرگان' });

await call('POST', '/invoices', {
  kind: 'sale', party_id: mehr, date: day(-10), due_date: day(5), receiver_partner_id: me, discount: 1000000, tax_percent: 10,
  notes: 'نصب و راه‌اندازی در محل انجام می‌شود.',
  items: [
    { description: 'سوییچ ۲۴ پورت گیگابیت مدیریتی', quantity: 2, unit_price: 18500000, unit_cost: 15000000 },
    { description: 'کابل شبکه CAT6 (متر)', quantity: 150, unit_price: 45000, unit_cost: 30000 },
    { description: 'رک دیواری ۹ یونیت', quantity: 1, unit_price: 6200000, unit_cost: 4800000 },
  ],
});
await call('POST', '/invoices', {
  kind: 'purchase', party_id: supplier, date: day(-20), due_date: day(10),
  items: [{ description: 'هارد سرور SAS 1.2TB', quantity: 4, unit_price: 9800000 }],
});
await call('POST', '/quotes', {
  party_id: dana, date: day(-2), due_date: day(5), tax_percent: 10, status: 'sent',
  items: [
    { description: 'سرور رک‌مونت 2U', quantity: 1, unit_price: 320000000, unit_cost: 280000000 },
    { description: 'یو‌پی‌اس 3KVA', quantity: 1, unit_price: 48000000, unit_cost: 40000000 },
  ],
});
// sales that are late, a late supplier bill, an accepted quote and an advance for a contract
await call('POST', '/invoices', { kind: 'sale', party_id: kavosh, date: day(-40), due_date: day(-9), receiver_partner_id: me,
  items: [{ description: 'اکسس پوینت', quantity: 3, unit_price: 6500000, unit_cost: 5200000 }] });
await call('POST', '/invoices', { kind: 'sale', party_id: sepidar, date: day(-25), due_date: day(-2), receiver_partner_id: me,
  items: [{ description: 'فایروال', quantity: 1, unit_price: 28000000, unit_cost: 23000000 }] });
const sup2 = await party('بازرگانی آریا رایانه', 'supplier', { credit_days: 15 });
await call('POST', '/invoices', { kind: 'purchase', party_id: sup2, date: day(-20), due_date: day(-5),
  items: [{ description: 'مودم و سوییچ', quantity: 5, unit_price: 2400000 }] });
const q = await call('POST', '/quotes', { party_id: sepidar, date: day(-6), due_date: day(2), status: 'sent',
  items: [{ description: 'دوربین مداربسته', quantity: 8, unit_price: 3900000, unit_cost: 3100000 }] });
await call('PATCH', `/quotes/${q.id}/status`, { status: 'accepted' });
await call('POST', '/invoices', { kind: 'sale', party_id: mehr, date: day(-2), due_date: day(12), receiver_partner_id: me, pay_now: 5000000,
  items: [{ description: 'مانیتور ۲۴ اینچ', quantity: 2, unit_price: 9500000, unit_cost: 8200000 }] });
await call('POST', '/invoices', { kind: 'purchase', party_id: supplier, date: day(-2), due_date: day(28),
  items: [{ description: 'مانیتور ۲۴ اینچ', quantity: 2, unit_price: 8200000 }] });
console.log('seeded');
