import { useState } from 'react';
import { api, getServer } from '../api.js';
import { Button, Field, Input } from '../components/ui.jsx';
import Icon from '../components/Icon.jsx';

export default function Login({ needsSetup, businessName, onDone, onChangeServer }) {
  const [v, setV] = useState({ username: '', password: '', owner_name: '', business_name: '' });
  const [err, setErr] = useState('');
  const [busy, setBusy] = useState(false);
  const set = (k) => (e) => setV({ ...v, [k]: e.target.value });
  const submit = async (e) => {
    e.preventDefault();
    setErr(''); setBusy(true);
    try { await api.post(needsSetup ? '/auth/setup' : '/auth/login', v); onDone(); } catch (x) { setErr(x.message); } finally { setBusy(false); }
  };
  return (
    <div className="auth">
      <div className="auth-art">
        <div className="auth-art-inner">
          <img src="/favicon.svg" alt="" width="56" />
          <h2>حساب‌وکتاب کارهای IT،<br />بدون دردسر.</h2>
          <ul>
            <li><Icon name="contract" size={18} /> صورتحساب خودکار قراردادها با تقویم شمسی</li>
            <li><Icon name="handshake" size={18} /> تقسیم سهم بین شرکا و تسویه</li>
            <li><Icon name="invoice" size={18} /> فاکتور خرید و فروش و محاسبه سود</li>
            <li><Icon name="truck" size={18} /> بدهی‌های اعتباری به تامین‌کنندگان</li>
          </ul>
        </div>
      </div>
      <form className="auth-card" onSubmit={submit}>
        <h1>{needsSetup ? 'راه‌اندازی اولیه' : `ورود به ${businessName || 'FinanceFly'}`}</h1>
        <p className="muted">{needsSetup ? 'یک حساب مدیر برای خودتان بسازید.' : 'خوش برگشتید 👋'}</p>
        {needsSetup && (
          <>
            <Field label="نام شما"><Input value={v.owner_name} onChange={set('owner_name')} placeholder="مثلاً میلاد" /></Field>
            <Field label="نام کسب‌وکار"><Input value={v.business_name} onChange={set('business_name')} placeholder="مثلاً خدمات شبکه میلاد" /></Field>
          </>
        )}
        <Field label="نام کاربری"><Input className="input ltr" value={v.username} onChange={set('username')} autoFocus autoComplete="username" required /></Field>
        <Field label="رمز عبور"><Input className="input ltr" type="password" value={v.password} onChange={set('password')} autoComplete={needsSetup ? 'new-password' : 'current-password'} required /></Field>
        {err && <div className="alert-box"><Icon name="alert" size={16} /> {err}</div>}
        <Button type="submit" loading={busy} className="block">{needsSetup ? 'ساخت حساب و ورود' : 'ورود'}</Button>
        {onChangeServer && (
          <div className="server-chip"><Icon name="building" size={15} /><span className="ltr">{getServer() || window.location.host}</span>
            <button type="button" className="link-btn" onClick={onChangeServer}>تغییر سرور</button></div>
        )}
      </form>
    </div>
  );
}
