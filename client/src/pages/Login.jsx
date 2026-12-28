import { useEffect, useState } from 'react';
import { androidApp, api, exposeToNative, getServer, postNative, swiftApp } from '../api.js';
import { Button, Field, Input } from '../components/ui.jsx';
import Icon from '../components/Icon.jsx';

export default function Login({ needsSetup, businessName, onDone, onChangeServer }) {
  const [v, setV] = useState({ username: '', password: '', owner_name: '', business_name: '' });
  const [err, setErr] = useState('');
  const [busy, setBusy] = useState(false);
  const [face, setFace] = useState(null); // "Face ID" when the iPhone app has a saved login
  const set = (k) => (e) => setV({ ...v, [k]: e.target.value });
  const submit = async (e) => {
    e.preventDefault();
    setErr(''); setBusy(true);
    try {
      await api.post(needsSetup ? '/auth/setup' : '/auth/login', v);
      postNative({ action: 'loggedIn', username: v.username, password: v.password });
      onDone();
    } catch (x) { setErr(x.message); } finally { setBusy(false); }
  };
  useEffect(() => {
    if (!swiftApp() || needsSetup) return;
    exposeToNative({
      showFaceLogin: (name) => setFace(name || 'Face ID'),
      login: async (creds) => {
        setErr(''); setBusy(true);
        try { await api.post('/auth/login', creds); onDone(); } catch (x) {
          setFace(null); setErr('ورود خودکار ناموفق بود؛ رمز را دوباره وارد کنید.');
          postNative({ action: 'faceLoginFailed' });
        } finally { setBusy(false); }
      },
    });
    postNative({ action: 'loginPage' });
  }, [needsSetup]);
  return (
    <div className="auth">
      <div className="auth-art">
        <div className="auth-art-inner">
          <img className="mark" src="/favicon.svg" alt="" width="56" height="56" />
          <h2>هر ماه دقیق بدانید کدام شرکت پرداخت کرده و کدام نه.</h2>
          <ul>
            <li><Icon name="contract" size={18} /> صورتحساب خودکار قراردادها با تقویم شمسی</li>
            <li><Icon name="handshake" size={18} /> تقسیم سهم بین شرکا و تسویه</li>
            <li><Icon name="invoice" size={18} /> فاکتور خرید و فروش و محاسبه سود</li>
            <li><Icon name="truck" size={18} /> بدهی‌های اعتباری به تامین‌کنندگان</li>
          </ul>
        </div>
        <MonthArt />
      </div>
      <form className="auth-card" onSubmit={submit}>
        <h1>{needsSetup ? 'راه‌اندازی اولیه' : `ورود به ${businessName || 'FinanceFly'}`}</h1>
        <p className="muted">{needsSetup ? 'یک حساب مدیر برای خودتان بسازید.' : 'نام کاربری و رمز عبورتان را وارد کنید.'}</p>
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
        {face && !needsSetup && (
          <button type="button" className="face-login" onClick={() => postNative({ action: 'faceLogin' })} disabled={busy}>
            <Icon name={androidApp() ? 'fingerprint' : 'faceid'} size={20} /> ورود با {face}
          </button>
        )}
        {onChangeServer && (
          <div className="server-chip"><Icon name="building" size={15} /><span className="ltr">{getServer() || window.location.host}</span>
            <button type="button" className="link-btn" onClick={onChangeServer}>تغییر سرور</button></div>
        )}
      </form>
    </div>
  );
}

/** A week of the month strip, as on the dashboard: paid, waiting and one overdue day. */
function MonthArt() {
  const days = [
    [1, 'p'], [2], [3, 'p'], [4], [5, 'u'], [6], [7, 'o'], [8], [9, 'p'], [10, 'u'],
  ];
  return (
    <svg className="auth-cal" viewBox="0 0 400 92" aria-hidden="true">
      {days.map(([d, m], i) => {
        const x = 380 - i * 40;
        return (
          <g key={d}>
            <text x={x} y="22" textAnchor="middle">{d.toLocaleString('fa-IR')}</text>
            {m === 'p' && <circle className="p" cx={x} cy="56" r="8" />}
            {m === 'u' && <circle className="u" cx={x} cy="56" r="7" />}
            {m === 'o' && <rect className="o" x={x - 7} y="49" width="14" height="14" rx="2" transform={`rotate(45 ${x} 56)`} />}
          </g>
        );
      })}
      <line x1="0" x2="400" y1="88" y2="88" stroke="currentColor" strokeOpacity=".2" />
    </svg>
  );
}
