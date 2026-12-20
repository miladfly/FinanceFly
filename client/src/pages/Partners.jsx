import { useState } from 'react';
import { api } from '../api.js';
import { Badge, Button, Card, Empty, Loading, Money, PageHeader, refreshAll, useConfirm, useData, useToast } from '../components/ui.jsx';
import { PartnerModal, SettlementModal } from '../components/forms.jsx';
import Icon from '../components/Icon.jsx';
import { fmtDate } from '../utils.js';

export default function Partners() {
  const { data } = useData('/partners');
  const { data: settlements } = useData('/settlements');
  const [modal, setModal] = useState(null);
  const confirm = useConfirm();
  const toast = useToast();
  if (!data) return <Loading />;
  const self = data.find((p) => p.is_self);
  const removeSettlement = async (s) => {
    if (!(await confirm({ title: 'حذف تسویه', message: 'این تسویه حذف شود؟', danger: true, ok: 'حذف' }))) return;
    await api.del(`/settlements/${s.id}`); toast('حذف شد'); refreshAll();
  };
  const removePartner = async (p) => {
    if (!(await confirm({ title: 'حذف شریک', message: `«${p.name}» حذف شود؟`, danger: true, ok: 'حذف' }))) return;
    try { await api.del(`/partners/${p.id}`); toast('حذف شد'); refreshAll(); } catch (e) { toast(e.message, 'error'); }
  };
  return (
    <div className="page">
      <PageHeader title="شرکا و تسهیم" subtitle="سهم هر شریک از دریافتی قراردادها و اینکه پول دست چه کسی است"
        actions={<>
          <Button variant="soft" icon="swap" onClick={() => setModal({ type: 'settle' })}>ثبت تسویه</Button>
          <Button icon="plus" onClick={() => setModal({ type: 'partner' })}>شریک جدید</Button>
        </>} />
      <div className="explain">
        <Icon name="sparkle" size={18} />
        <p>وقتی شرکتی پول قرارداد را به حساب یکی از شما (مثلاً علی) واریز می‌کند، سهم هر شریک طبق درصد قرارداد حساب می‌شود.
          اگر کسی بیشتر از سهمش پول دریافت کرده باشد، باید مابه‌التفاوت را به بقیه بدهد. بعد از جابه‌جایی پول، «ثبت تسویه» بزنید.</p>
      </div>
      <div className="partner-cards">
        {data.map((p) => (
          <Card key={p.id} className="partner-card">
            <div className="row gap">
              <span className="avatar lg" style={{ background: p.color || '#64748b' }}>{p.name.slice(0, 1)}</span>
              <div className="grow">
                <h3>{p.name} {p.is_self ? <Badge tone="indigo">خودم</Badge> : null}</h3>
                <div className="muted small">{p.contracts} قرارداد فعال{p.phone ? ` · ${p.phone}` : ''}</div>
              </div>
              <button className="icon-btn" title="ویرایش" onClick={() => setModal({ type: 'partner', partner: p })}><Icon name="edit" size={16} /></button>
              {!p.is_self && <button className="icon-btn" title="حذف" onClick={() => removePartner(p)}><Icon name="trash" size={16} /></button>}
            </div>
            <div className="pc-lines">
              <div><span>سهم از دریافتی‌ها</span><Money value={p.entitled} /></div>
              <div><span>پولی که به حسابش واریز شده</span><Money value={p.held} /></div>
              <div><span>تسویه پرداختی / دریافتی</span><span><Money value={p.settled_out} currency={false} /> / <Money value={p.settled_in} currency={false} /></span></div>
            </div>
            <div className={`pc-net ${p.net > 0 ? 'owes' : p.net < 0 ? 'owed' : 'even'}`}>
              {p.net > 0 ? <><span>باید به بقیه بدهد</span><Money value={p.net} /></>
                : p.net < 0 ? <><span>از بقیه طلب دارد</span><Money value={-p.net} /></>
                : <span>حسابش صاف است ✓</span>}
            </div>
            {!p.is_self && p.net !== 0 && self && (
              <Button size="sm" variant="soft" icon="swap" className="block"
                onClick={() => setModal({ type: 'settle', ...(p.net > 0 ? { from: p.id, to: self.id, amount: Math.min(p.net, Math.max(-self.net, 0)) || p.net } : { from: self.id, to: p.id, amount: -p.net }) })}>
                {p.net > 0 ? `ثبت دریافت سهم از ${p.name}` : `ثبت پرداخت سهم به ${p.name}`}
              </Button>
            )}
          </Card>
        ))}
      </div>
      <Card title="تاریخچه تسویه‌ها" icon="swap">
        {settlements?.length ? (
          <ul className="list">
            {settlements.map((s) => (
              <li key={s.id}>
                <div className="grow"><strong>{s.from_name} ← {s.to_name}</strong><span className="muted small">{fmtDate(s.date)}{s.notes ? ` · ${s.notes}` : ''}</span></div>
                <Money value={s.amount} />
                <button className="icon-btn" onClick={() => removeSettlement(s)} title="حذف"><Icon name="trash" size={15} /></button>
              </li>
            ))}
          </ul>
        ) : <Empty icon="swap" title="هنوز تسویه‌ای ثبت نشده" />}
      </Card>
      {modal?.type === 'partner' && <PartnerModal partner={modal.partner} onClose={() => setModal(null)} />}
      {modal?.type === 'settle' && <SettlementModal {...modal} onClose={() => setModal(null)} />}
    </div>
  );
}
