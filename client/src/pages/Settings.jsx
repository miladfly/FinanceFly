import { useEffect, useRef, useState } from 'react';
import { api, getServer, isNative, postNative, setToken, swiftApp } from '../api.js';
import { useLookups } from '../App.jsx';
import { Button, Card, Field, Input, PageHeader, Textarea, refreshAll, useConfirm, useToast, Select } from '../components/ui.jsx';

export default function Settings() {
  const { settings, reload } = useLookups();
  const [v, setV] = useState(settings);
  const [pw, setPw] = useState({ current: '', next: '', again: '' });
  const [user, setUser] = useState(null);
  useEffect(() => { api.get('/auth/status').then((a) => setUser(a.user)).catch(() => {}); }, []);
  const toast = useToast();
  const confirm = useConfirm();
  const file = useRef(null);
  const logoFile = useRef(null);
  // shrink the logo to max 320px and store it as a data URL
  const pickLogo = (f) => {
    if (!f) return;
    const img = new Image();
    img.onload = () => {
      const k = Math.min(1, 320 / Math.max(img.width, img.height));
      const c = document.createElement('canvas');
      c.width = Math.round(img.width * k); c.height = Math.round(img.height * k);
      c.getContext('2d').drawImage(img, 0, 0, c.width, c.height);
      setV((x) => ({ ...x, logo: c.toDataURL('image/png') }));
      URL.revokeObjectURL(img.src);
    };
    img.onerror = () => toast('فایل تصویر قابل خواندن نیست', 'error');
    img.src = URL.createObjectURL(f);
  };
  useEffect(() => setV(settings), [settings]);
  const set = (k) => (e) => setV({ ...v, [k]: e.target.value });
  const save = async (e) => { e.preventDefault(); try { await api.put('/settings', v); toast('تنظیمات ذخیره شد'); reload(); } catch (x) { toast(x.message, 'error'); } };
  const changePw = async (e) => {
    e.preventDefault();
    if (pw.next.length < 8) { toast('رمز جدید باید حداقل ۸ کاراکتر باشد', 'error'); return; }
    if (pw.next !== pw.again) { toast('تکرار رمز جدید یکسان نیست', 'error'); return; }
    try {
      await api.post('/auth/password', { current: pw.current, next: pw.next });
      // the iPhone app keeps the saved Face ID login in step with the new password
      postNative({ action: 'loggedIn', username: user?.username, password: pw.next });
      toast('رمز عبور تغییر کرد؛ بقیه دستگاه‌ها از حساب خارج شدند');
      setPw({ current: '', next: '', again: '' });
    } catch (x) { toast(x.message, 'error'); }
  };
  const logoutAll = async () => {
    if (!(await confirm({ title: 'خروج از همه دستگاه‌ها', danger: true, ok: 'خروج از همه', message: 'همه مرورگرها و گوشی‌هایی که وارد حساب شده‌اند، از جمله همین دستگاه، خارج می‌شوند. ادامه می‌دهید؟' }))) return;
    try {
      postNative({ action: 'loggedOut' });
      await api.post('/auth/logout-all');
      setToken(null);
      window.location.reload();
    } catch (x) { toast(x.message, 'error'); }
  };
  const restore = async (f) => {
    if (!f) return;
    if (!(await confirm({ title: 'بازیابی پشتیبان', danger: true, ok: 'بازیابی', message: 'همه اطلاعات فعلی با محتوای فایل پشتیبان جایگزین می‌شود. ادامه می‌دهید؟' }))) return;
    let data;
    try { data = JSON.parse(await f.text()); } catch { toast('فایل پشتیبان نامعتبر است', 'error'); return; }
    try { await api.post('/restore', data); toast('بازیابی انجام شد؛ دوباره وارد شوید'); refreshAll(); setTimeout(() => window.location.reload(), 900); } catch (x) { toast(x.message, 'error'); }
  };
  return (
    <div className="page narrow">
      <PageHeader title="تنظیمات" />
      <Card title="اطلاعات کسب‌وکار" subtitle="در سربرگ فاکتورها نمایش داده می‌شود">
        <form className="form-grid" onSubmit={save}>
          <Field label="لوگو" span={2} hint="بعد از انتخاب، «ذخیره» را بزنید">
            <div className="logo-pick">
              <div className="logo-preview">{v.logo ? <img src={v.logo} alt="" /> : <span className="muted small">بدون لوگو</span>}</div>
              <Button type="button" variant="soft" icon="upload" onClick={() => logoFile.current?.click()}>انتخاب تصویر</Button>
              {v.logo && <Button type="button" variant="ghost" icon="trash" onClick={() => setV({ ...v, logo: '' })}>حذف</Button>}
              <input ref={logoFile} type="file" accept="image/*" hidden onChange={(e) => { pickLogo(e.target.files[0]); e.target.value = ''; }} />
            </div>
          </Field>
          <Field label="نام کسب‌وکار"><Input value={v.business_name || ''} onChange={set('business_name')} /></Field>
          <Field label="شعار / زمینه کاری" hint="زیر نام در سربرگ فاکتور"><Input value={v.tagline || ''} onChange={set('tagline')} placeholder="خدمات شبکه، سرور و تجهیزات IT" /></Field>
          <Field label="ایمیل"><Input className="input ltr" value={v.email || ''} onChange={set('email')} /></Field>
          <Field label="وب‌سایت"><Input className="input ltr" value={v.website || ''} onChange={set('website')} /></Field>
          <Field label="واحد پول" hint="فقط نام واحد عوض می‌شود؛ مبلغ‌های ثبت‌شده تبدیل نمی‌شوند">
            <Select value={v.currency || 'تومان'} onChange={(currency) => setV({ ...v, currency })}
              options={[...new Set(['تومان', 'ریال', 'دلار', v.currency || 'تومان'])].map((c) => ({ value: c, label: c }))} />
          </Field>
          <Field label="تلفن"><Input className="input ltr" value={v.phone || ''} onChange={set('phone')} /></Field>
          <Field label="کد اقتصادی / شناسه ملی"><Input className="input ltr" value={v.economic_code || ''} onChange={set('economic_code')} /></Field>
          <Field label="آدرس" span={2}><Input value={v.address || ''} onChange={set('address')} /></Field>
          <Field label="اطلاعات پرداخت" span={2} hint="روی فاکتور در کادر «اطلاعات پرداخت» می‌آید">
            <Textarea value={v.bank_info || ''} onChange={set('bank_info')} placeholder={'شماره کارت: ...\nشبا: IR...\nبه نام: ...'} />
          </Field>
          <Field label="متن پایین فاکتور" span={2} hint="مثلاً شرایط گارانتی یا تشکر"><Textarea value={v.invoice_footer || ''} onChange={set('invoice_footer')} /></Field>
          <div className="span-2"><Button type="submit" icon="check">ذخیره</Button></div>
        </form>
      </Card>
      <Card title="تغییر رمز عبور">
        <form className="form-grid" onSubmit={changePw}>
          <Field label="رمز فعلی"><Input type="password" className="input ltr" value={pw.current} onChange={(e) => setPw({ ...pw, current: e.target.value })} /></Field>
          <Field label="رمز جدید" hint="حداقل ۸ کاراکتر"><Input type="password" className="input ltr" autoComplete="new-password" value={pw.next} onChange={(e) => setPw({ ...pw, next: e.target.value })} /></Field>
          <Field label="تکرار رمز جدید"><Input type="password" className="input ltr" autoComplete="new-password" value={pw.again} onChange={(e) => setPw({ ...pw, again: e.target.value })} /></Field>
          <div className="span-2 row gap-s wrap">
            <Button type="submit" variant="soft">تغییر رمز</Button>
            <Button type="button" variant="ghost" icon="logout" onClick={logoutAll}>خروج از همه دستگاه‌ها</Button>
          </div>
        </form>
        <p className="muted small" style={{ marginTop: 10 }}>با تغییر رمز، همه دستگاه‌های دیگر خودکار از حساب خارج می‌شوند.</p>
      </Card>
      {(isNative() || swiftApp()) && (
        <Card title="سرور" subtitle="این اپ اطلاعات را از این آدرس می‌گیرد">
          <div className="row gap-s wrap">
            <span className="server-chip"><span className="ltr">{swiftApp() ? window.location.origin : getServer()}</span></span>
            <Button variant="soft" icon="refresh" onClick={async () => {
              if (!(await confirm({ title: 'تغییر سرور', message: 'از حساب خارج می‌شوید و آدرس سرور جدید را وارد می‌کنید. ادامه می‌دهید؟', ok: 'ادامه' }))) return;
              if (swiftApp()) { window.FinanceFlyNative.changeServer(); return; }
              localStorage.removeItem('ff-server'); localStorage.removeItem('ff-token'); window.location.reload();
            }}>تغییر آدرس سرور</Button>
          </div>
        </Card>
      )}
      <Card title="پشتیبان‌گیری" subtitle={isNative() ? 'دانلود فایل پشتیبان از نسخه وب (کامپیوتر) انجام می‌شود' : 'به‌طور منظم از اطلاعات خود نسخه پشتیبان بگیرید'}>
        {!isNative() && <div className="row gap-s wrap">
          <a className="btn btn-primary" href="/api/backup" download>دانلود فایل پشتیبان</a>
          <Button variant="soft" icon="upload" onClick={() => file.current?.click()}>بازیابی از فایل</Button>
          <input ref={file} type="file" accept="application/json" hidden onChange={(e) => { restore(e.target.files[0]); e.target.value = ''; }} />
        </div>}
      </Card>
    </div>
  );
}
