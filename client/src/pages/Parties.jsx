import { useMemo, useState } from 'react';
import { useNavigate, useSearchParams } from 'react-router-dom';
import { Badge, Button, Card, Empty, Input, Loading, Money, PageHeader, Tabs } from '../components/ui.jsx';
import { PartyModal } from '../components/forms.jsx';
import Icon from '../components/Icon.jsx';
import { useLookups } from '../App.jsx';
import { PARTY_KIND, exportCsv } from '../utils.js';

export default function Parties() {
  const { parties } = useLookups();
  const [params, setParams] = useSearchParams();
  const filter = params.get('filter') || 'all';
  const [q, setQ] = useState('');
  const [modal, setModal] = useState(null);
  const nav = useNavigate();
  const rows = useMemo(() => parties.filter((p) => {
    if (filter === 'archived') { if (!p.archived) return false; } else if (p.archived) return false;
    if (filter === 'customer' && p.kind === 'supplier') return false;
    if (filter === 'supplier' && p.kind === 'customer') return false;
    if (filter === 'debtor' && p.balance <= 0) return false;
    if (filter === 'creditor' && p.balance >= 0) return false;
    return !q || `${p.name} ${p.contact_person || ''} ${p.phone || ''}`.toLowerCase().includes(q.toLowerCase());
  }), [parties, filter, q]);
  if (!parties) return <Loading />;
  return (
    <div className="page">
      <PageHeader title="مشتریان و تامین‌کنندگان" subtitle="شرکت‌های طرف قرارداد، مشتریان فروش و تامین‌کنندگان قطعات"
        actions={<>
          <Button variant="soft" icon="download" onClick={() => exportCsv('parties.csv', [{ label: 'نام', value: (r) => r.name }, { label: 'نوع', value: (r) => PARTY_KIND[r.kind] },
            { label: 'تلفن', value: (r) => r.phone }, { label: 'مانده', value: (r) => r.balance }, { label: 'وضعیت', value: (r) => (r.balance > 0 ? 'بدهکار' : r.balance < 0 ? 'بستانکار' : 'تسویه') }], rows)}>خروجی اکسل</Button>
          <Button icon="plus" onClick={() => setModal({ party: null })}>طرف حساب جدید</Button>
        </>} />
      <Tabs value={filter} onChange={(f) => setParams(f === 'all' ? {} : { filter: f })} items={[
        { value: 'all', label: 'همه' }, { value: 'customer', label: 'مشتریان' }, { value: 'supplier', label: 'تامین‌کنندگان' },
        { value: 'debtor', label: 'بدهکاران' }, { value: 'creditor', label: 'بستانکاران' }, { value: 'archived', label: 'بایگانی' }]} />
      <Card>
        <div className="toolbar"><div className="search"><Icon name="search" size={17} /><Input placeholder="جستجوی نام، تلفن..." value={q} onChange={(e) => setQ(e.target.value)} /></div></div>
        {rows.length ? (
          <div className="party-grid">
            {rows.map((p) => (
              <button key={p.id} className="party-card" onClick={() => nav(`/parties/${p.id}`)}>
                <div className="party-top">
                  <span className={`avatar kind-${p.kind}`}>{p.name.replace(/^شرکت\s+/, '').slice(0, 1)}</span>
                  <div className="grow">
                    <strong>{p.name}</strong>
                    <div className="muted small">{PARTY_KIND[p.kind]}{p.active_contracts ? ` · ${p.active_contracts} قرارداد فعال` : ''}</div>
                  </div>
                </div>
                <div className="party-bal">
                  {p.balance > 0 ? <><Badge tone="red">بدهکار</Badge><Money value={p.balance} className="neg" /></>
                    : p.balance < 0 ? <><Badge tone="amber">بستانکار</Badge><Money value={-p.balance} /></>
                    : <Badge tone="green" dot>تسویه</Badge>}
                </div>
              </button>
            ))}
          </div>
        ) : <Empty icon="building" title="موردی پیدا نشد" action={<Button size="sm" icon="plus" onClick={() => setModal({ party: null })}>افزودن</Button>} />}
      </Card>
      {modal && <PartyModal party={modal.party} defaultKind={filter === 'supplier' ? 'supplier' : 'customer'} onClose={() => setModal(null)} />}
    </div>
  );
}
