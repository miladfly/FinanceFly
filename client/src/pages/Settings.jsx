import { useEffect, useRef, useState } from 'react';
import { api } from '../api.js';
import { useLookups } from '../App.jsx';
import { Button, Card, Field, Input, PageHeader, Textarea, refreshAll, useConfirm, useToast } from '../components/ui.jsx';

export default function Settings() {
  const { settings, reload } = useLookups();
  const [v, setV] = useState(settings);
  const [pw, setPw] = useState({ current: '', next: '' });
  const toast = useToast();
  const confirm = useConfirm();
  const file = useRef(null);
  useEffect(() => setV(settings), [settings]);
  const set = (k) => (e) => setV({ ...v, [k]: e.target.value });
  const save = async (e) => { e.preventDefault(); try { await api.put('/settings', v); toast('تنظیمات ذخیره شد'); reload(); } catch (x) { toast(x.message, 'error'); } };
  const changePw = async (e) => { e.preventDefault(); try { await api.post('/auth/password', pw); toast('رمز عبور تغییر کرد'); setPw({ current: '', next: '' }); } catch (x) { toast(x.message, 'error'); } };
  const restore = async (f) => {
    if (!f) return;
    if (!(await confirm({ title: 'بازیابی پشتیبان', danger: true, ok: 'بازیابی', message: 'همه اطلاعات فعلی با محتوای فایل پشتیبان جایگزین می‌شود. ادامه می‌دهید؟' }))) return;
    try { await api.post('/restore', JSON.parse(await f.text())); toast('بازیابی انجام شد'); refreshAll(); setTimeout(() => window.location.reload(), 600); } catch (x) { toast(x.message, 'error'); }
  };
  return (
    <div className="page narrow">
      <PageHeader title="تنظیمات" />
      <Card title="اطلاعات کسب‌وکار" subtitle="در سربرگ فاکتورها نمایش داده می‌شود">
        <form className="form-grid" onSubmit={save}>
          <Field label="نام کسب‌وکار"><Input value={v.business_name || ''} onChange={set('business_name')} /></Field>
          <Field label="واحد پول"><Input value={v.currency || ''} onChange={set('currency')} placeholder="تومان" /></Field>
          <Field label="تلفن"><Input className="input ltr" value={v.phone || ''} onChange={set('phone')} /></Field>
          <Field label="کد اقتصادی / شناسه ملی"><Input className="input ltr" value={v.economic_code || ''} onChange={set('economic_code')} /></Field>
          <Field label="آدرس" span={2}><Input value={v.address || ''} onChange={set('address')} /></Field>
          <Field label="متن پایین فاکتور" span={2} hint="مثلاً شماره کارت یا شرایط گارانتی"><Textarea value={v.invoice_footer || ''} onChange={set('invoice_footer')} /></Field>
          <div className="span-2"><Button type="submit" icon="check">ذخیره</Button></div>
        </form>
      </Card>
      <Card title="تغییر رمز عبور">
        <form className="form-grid" onSubmit={changePw}>
          <Field label="رمز فعلی"><Input type="password" className="input ltr" value={pw.current} onChange={(e) => setPw({ ...pw, current: e.target.value })} /></Field>
          <Field label="رمز جدید"><Input type="password" className="input ltr" value={pw.next} onChange={(e) => setPw({ ...pw, next: e.target.value })} /></Field>
          <div className="span-2"><Button type="submit" variant="soft">تغییر رمز</Button></div>
        </form>
      </Card>
      <Card title="پشتیبان‌گیری" subtitle="به‌طور منظم از اطلاعات خود نسخه پشتیبان بگیرید">
        <div className="row gap-s wrap">
          <a className="btn btn-primary" href="/api/backup" download>دانلود فایل پشتیبان</a>
          <Button variant="soft" icon="upload" onClick={() => file.current?.click()}>بازیابی از فایل</Button>
          <input ref={file} type="file" accept="application/json" hidden onChange={(e) => restore(e.target.files[0])} />
        </div>
      </Card>
    </div>
  );
}
