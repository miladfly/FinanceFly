import { useMemo, useState } from 'react';
import { Link, useNavigate } from 'react-router-dom';
import { Badge, Button, Card, Empty, Input, Loading, Money, PageHeader, Tabs, useData } from '../components/ui.jsx';
import Icon from '../components/Icon.jsx';
import { QUOTE_STATE, exportCsv, fmtDate } from '../utils.js';

export function QuoteBadge({ state }) {
  const s = QUOTE_STATE[state] || { label: state, tone: 'gray' };
  return <Badge tone={s.tone} dot>{s.label}</Badge>;
}

const TABS = [
  { value: 'all', label: 'همه' },
  { value: 'open', label: 'در انتظار پاسخ', match: (r) => r.state === 'sent' || r.state === 'draft' },
  { value: 'accepted', label: 'تأیید شده', match: (r) => r.state === 'accepted' || r.state === 'converted' },
  { value: 'closed', label: 'رد یا منقضی', match: (r) => r.state === 'rejected' || r.state === 'expired' },
];

export default function Quotes() {
  const { data } = useData('/quotes');
  const [tab, setTab] = useState('all');
  const [q, setQ] = useState('');
  const nav = useNavigate();
  const rows = useMemo(() => {
    const t = TABS.find((x) => x.value === tab);
    return (data || []).filter((r) => (!t?.match || t.match(r))
      && (!q || `${r.number} ${r.party_name} ${r.notes || ''}`.toLowerCase().includes(q.toLowerCase())));
  }, [data, tab, q]);
  if (!data) return <Loading />;
  const open = data.filter(TABS[1].match);
  const won = data.filter(TABS[2].match);
  const decided = data.filter((r) => r.state !== 'sent' && r.state !== 'draft');

  return (
    <div className="page">
      <PageHeader title="پیش‌فاکتورها" subtitle="قیمت پیشنهادی برای مشتری؛ بعد از تأیید با یک دکمه به فاکتور فروش تبدیل می‌شود"
        actions={<>
          <Button variant="soft" icon="download" onClick={() => exportCsv('quotes.csv', [
            { label: 'شماره', value: (r) => r.number }, { label: 'تاریخ', value: (r) => fmtDate(r.date) }, { label: 'مشتری', value: (r) => r.party_name },
            { label: 'اعتبار تا', value: (r) => (r.valid_until ? fmtDate(r.valid_until) : '') }, { label: 'مبلغ', value: (r) => r.total },
            { label: 'وضعیت', value: (r) => QUOTE_STATE[r.state]?.label }, { label: 'فاکتور', value: (r) => r.invoice_number || '' }], rows)}>خروجی اکسل</Button>
          <Button icon="plus" onClick={() => nav('/quotes/new')}>پیش‌فاکتور جدید</Button>
        </>} />
      <div className="mini-stats">
        <div><span>در انتظار پاسخ</span><Money value={open.reduce((s, r) => s + r.total, 0)} /></div>
        <div><span>تأیید شده</span><Money value={won.reduce((s, r) => s + r.total, 0)} className="pos" /></div>
        <div><span>نرخ تأیید</span><b>{decided.length ? Math.round((won.length / decided.length) * 100) : 0}٪</b></div>
      </div>
      <Tabs value={tab} onChange={setTab} items={TABS.map((t) => ({ value: t.value, label: t.label, count: t.match ? data.filter(t.match).length : data.length }))} />
      <Card>
        <div className="toolbar">
          <div className="search"><Icon name="search" size={17} /><Input placeholder="جستجو در شماره، مشتری..." value={q} onChange={(e) => setQ(e.target.value)} /></div>
        </div>
        {rows.length ? (
          <div className="table-wrap">
            <table className="table hover">
              <thead><tr><th>شماره</th><th>تاریخ</th><th>مشتری</th><th>اعتبار تا</th><th className="num">مبلغ کل</th><th>وضعیت</th><th /></tr></thead>
              <tbody>
                {rows.map((r) => (
                  <tr key={r.id} onClick={() => nav(`/quotes/${r.id}`)}>
                    <td className="mono">{r.number}</td>
                    <td>{fmtDate(r.date)}</td>
                    <td><strong>{r.party_name}</strong>{r.invoice_number && <div className="muted small">فاکتور <bdi>{r.invoice_number}</bdi></div>}</td>
                    <td>{r.valid_until ? fmtDate(r.valid_until) : '—'}</td>
                    <td className="num"><Money value={r.total} currency={false} /></td>
                    <td><QuoteBadge state={r.state} /></td>
                    <td className="actions" onClick={(e) => e.stopPropagation()}>
                      <Link className="icon-btn" to={`/quotes/${r.id}`} title="چاپ / مشاهده"><Icon name="print" size={16} /></Link>
                      {!r.invoice_id && <Link className="icon-btn" to={`/quotes/${r.id}/edit`} title="ویرایش"><Icon name="edit" size={16} /></Link>}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        ) : <Empty icon="quote" title="پیش‌فاکتوری پیدا نشد" text={data.length ? 'فیلتر را تغییر دهید.' : 'برای مشتری قیمت بدهید؛ بعد از تأیید، با یک دکمه فاکتور فروش صادر می‌شود.'}
          action={!data.length && <Button icon="plus" onClick={() => nav('/quotes/new')}>پیش‌فاکتور جدید</Button>} />}
      </Card>
    </div>
  );
}
