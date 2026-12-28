import { useState } from 'react';
import { Link } from 'react-router-dom';
import { api } from '../api.js';
import { Badge, Button, Empty, Loading, Money, PageHeader, StatusBadge, Tabs, refreshAll, useConfirm, useData, useToast } from '../components/ui.jsx';
import { ContractModal, DeleteContractModal } from '../components/forms.jsx';
import Icon from '../components/Icon.jsx';
import { useLookups } from '../App.jsx';
import { fmtDate, fmtMoney, isoToJ, todayIso, workMonths } from '../utils.js';

const INTERVAL = { 1: 'ماهانه', 2: 'هر ۲ ماه', 3: 'سه‌ماهه', 6: 'شش‌ماهه', 12: 'سالانه' };

export default function Contracts() {
  const { data } = useData('/contracts');
  const { partners } = useLookups();
  const [modal, setModal] = useState(null);
  const [tab, setTab] = useState('active');
  const [del, setDel] = useState(null);
  const confirm = useConfirm();
  const toast = useToast();
  if (!data) return <Loading />;
  const self = partners.find((p) => p.is_self);
  const active = data.filter((c) => c.active);
  const rows = data.filter((c) => (tab === 'active' ? c.active : !c.active));
  const monthly = active.reduce((s, c) => s + c.monthly, 0);
  const myMonthly = active.reduce((s, c) => s + (c.monthly * (c.shares.find((x) => x.partner_id === self?.id)?.percent || 0)) / 100, 0);
  const outstanding = data.reduce((s, c) => s + c.outstanding, 0);

  const remove = async (c) => {
    if (c.invoices_count || c.running) { setDel(c); return; } // stop it, or delete it with its invoices
    const ok = await confirm({ title: 'حذف قرارداد', danger: true, ok: 'حذف', message: 'قرارداد حذف شود؟' });
    if (!ok) return;
    await api.del(`/contracts/${c.id}`);
    toast('انجام شد'); refreshAll();
  };

  return (
    <div className="page">
      <PageHeader title="قراردادهای IT" subtitle="اول کار انجام می‌شود، بعد صورتحساب: هر دوره در روز سررسیدِ بعد از آن خودکار صادر و شرکت بدهکار می‌شود"
        actions={<Button icon="plus" onClick={() => setModal({})}>قرارداد جدید</Button>} />
      <div className="mini-stats">
        <div><span>قرارداد فعال</span><b>{active.length}</b></div>
        <div><span>درآمد ماهانه کل</span><Money value={monthly} /></div>
        <div><span>سهم ماهانه خودم</span><Money value={Math.round(myMonthly)} className="pos" /></div>
        <div><span>مانده وصول‌نشده</span><Money value={outstanding} className="neg" /></div>
      </div>
      <Tabs value={tab} onChange={setTab} items={[{ value: 'active', label: 'فعال', count: active.length }, { value: 'inactive', label: 'متوقف', count: data.length - active.length }]} />
      {rows.length ? (
        <div className="contract-grid">
          {rows.map((c) => (
            <article key={c.id} className={`contract-card ${c.active ? '' : 'inactive'}`}>
              <header>
                <div>
                  <Link to={`/parties/${c.party_id}`} className="c-party">{c.party_name}</Link>
                  <div className="muted small">{c.title}</div>
                </div>
                <div className="row gap-xs">
                  <button className="icon-btn" title="ویرایش" onClick={() => setModal({ contract: c })}><Icon name="edit" size={16} /></button>
                  <button className="icon-btn" title="حذف / توقف" onClick={() => remove(c)}><Icon name="trash" size={16} /></button>
                </div>
              </header>
              <div className="c-amount"><Money value={c.amount} /><span className="muted small"> / {INTERVAL[c.interval_months]}</span></div>
              <div className="c-meta">
                <span><Icon name="calendar" size={14} /> سررسید: {c.billing_day} امِ ماهِ بعد از {c.interval_months === 1 ? 'کار' : 'هر دوره'}</span>
                <span><Icon name="wallet" size={14} /> واریز به: {c.receiver_name || '—'}</span>
                <span><Icon name="clock" size={14} /> از {fmtDate(c.start_date)}{c.end_date ? ` تا ${fmtDate(c.end_date)}` : ''}</span>
              </div>
              <div className="share-bar">{c.shares.map((s) => <span key={s.partner_id} title={`${s.name} ${s.percent}%`} style={{ width: `${s.percent}%`, background: s.color || '#94a3b8' }} />)}</div>
              <div className="share-legend">
                {c.shares.map((s) => <span key={s.partner_id}><i style={{ background: s.color || '#94a3b8' }} />{s.name} {s.percent}٪ <small>({fmtMoney((c.amount * s.percent) / 100)})</small></span>)}
              </div>
              <footer>
                <div>
                  {c.current_status ? <StatusBadge status={c.current_status} /> : <Badge tone="gray">این ماه سررسیدی ندارد</Badge>}
                  {c.next_date && <div className="muted small mt-xs">سررسید بعدی: {fmtDate(c.next_date)} · بابت {workMonths(c.next_period, c.interval_months, isoToJ(todayIso()).jy)}</div>}
                </div>
                <div className="c-due">
                  {c.outstanding > 0 ? <><small>{c.unpaid_count} دوره باز</small><Money value={c.outstanding} className="neg" /></> : <Badge tone="green" dot>بدون بدهی</Badge>}
                </div>
              </footer>
              <Link className="c-link" to={`/invoices?kind=service&contract=${c.id}`}>{c.invoices_count} صورتحساب صادر شده</Link>
            </article>
          ))}
        </div>
      ) : (
        <Empty icon="contract" title={tab === 'active' ? 'قرارداد فعالی ندارید' : 'قرارداد متوقفی نیست'}
          text="برای هر شرکت مبلغ، روز سررسید و سهم شرکا را تعریف کنید." action={tab === 'active' && <Button icon="plus" onClick={() => setModal({})}>ثبت اولین قرارداد</Button>} />
      )}
      {modal && <ContractModal {...modal} onClose={() => setModal(null)} />}
      {del && <DeleteContractModal contract={del} onClose={() => setDel(null)} />}
    </div>
  );
}
