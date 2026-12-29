import { createContext, useContext, useEffect, useState } from 'react';
import { NavLink, Route, Routes, useLocation, useNavigate } from 'react-router-dom';
import { api, exposeToNative, getServer, isNative, postNative, setToken, swiftApp } from './api.js';
import ServerSetup from './pages/ServerSetup.jsx';
import Icon from './components/Icon.jsx';
import { Loading, useData } from './components/ui.jsx';
import { PaymentModal } from './components/forms.jsx';
import { fmtDateLong, todayIso, weekdayName } from './utils.js';
import Login from './pages/Login.jsx';
import Dashboard from './pages/Dashboard.jsx';
import { DASHBOARDS, dashboardView } from './components/dash.jsx';
import Invoices from './pages/Invoices.jsx';
import InvoiceEditor from './pages/InvoiceEditor.jsx';
import InvoiceView from './pages/InvoiceView.jsx';
import Payments from './pages/Payments.jsx';
import Quotes from './pages/Quotes.jsx';
import QuoteView from './pages/QuoteView.jsx';
import Contracts from './pages/Contracts.jsx';
import Parties from './pages/Parties.jsx';
import PartyDetail from './pages/PartyDetail.jsx';
import Partners from './pages/Partners.jsx';
import Cheques from './pages/Cheques.jsx';
import Settings from './pages/Settings.jsx';

const LookupCtx = createContext({ parties: [], partners: [], settings: {} });
export const useLookups = () => useContext(LookupCtx);

const NAV = [
  ...DASHBOARDS.map((d) => ({ ...d, end: true })), // one entry per dashboard
  { to: '/contracts', icon: 'contract', label: 'قراردادهای IT' },
  { to: '/invoices', icon: 'invoice', label: 'فاکتورها' },
  { to: '/quotes', icon: 'quote', label: 'پیش‌فاکتورها' },
  { to: '/payments', icon: 'wallet', label: 'دریافت و پرداخت' },
  { to: '/parties', icon: 'building', label: 'مشتریان و تامین‌کنندگان' },
  { to: '/partners', icon: 'handshake', label: 'شرکا و تسهیم' },
  { to: '/cheques', icon: 'cheque', label: 'چک‌ها' },
  { to: '/settings', icon: 'settings', label: 'تنظیمات' },
];

export default function App() {
  const [auth, setAuth] = useState(null);
  const [needServer, setNeedServer] = useState(() => isNative() && !getServer());
  const [serverErr, setServerErr] = useState('');
  const check = () => api.get('/auth/status').then((a) => { setAuth(a); setServerErr(''); }).catch((e) => {
    if (isNative()) { setServerErr(`${e.message} (${getServer()})`); setNeedServer(true); } else setAuth({ user: null });
  });
  useEffect(() => { if (!needServer) check(); }, [needServer]);
  useEffect(() => {
    const h = () => setAuth((a) => ({ ...a, user: null }));
    window.addEventListener('ff-unauthorized', h);
    return () => window.removeEventListener('ff-unauthorized', h);
  }, []);
  if (needServer) return <ServerSetup error={serverErr} onDone={() => { setServerErr(''); setAuth(null); setNeedServer(false); }} />;
  if (!auth) return <div className="boot"><Loading /></div>;
  const changeServer = () => { setToken(null); setNeedServer(true); };
  if (!auth.user) return <Login needsSetup={auth.needsSetup} businessName={auth.business_name} onDone={check} onChangeServer={isNative() ? changeServer : swiftApp() ? () => window.FinanceFlyNative.changeServer() : null} />;
  const logout = () => { postNative({ action: 'loggedOut' }); api.post('/auth/logout').catch(() => {}).finally(() => { setToken(null); check(); }); };
  return <Shell user={auth.user} onLogout={logout} />;
}

function Shell({ user, onLogout }) {
  const parties = useData('/parties');
  const partners = useData('/partners');
  const settings = useData('/settings');
  const [menu, setMenu] = useState(false);
  const [theme, setTheme] = useState(() => document.documentElement.dataset.theme || 'light');
  const [quick, setQuick] = useState(null);
  const loc = useLocation();
  const nav = useNavigate();
  useEffect(() => { setMenu(false); postNative({ action: 'route', path: loc.pathname + loc.search }); }, [loc.pathname, loc.search]);
  useEffect(() => {
    postNative({ action: 'auth', loggedIn: true, username: user.username });
    exposeToNative({
      navigate: (path) => nav(path),
      quick: (dir) => setQuick(dir === 'out' ? 'out' : 'in'),
      setTheme: (t) => setTheme(t === 'dark' ? 'dark' : 'light'),
      logout: () => onLogout(),
    });
  }, []);
  useEffect(() => {
    document.documentElement.dataset.theme = theme;
    localStorage.setItem('ff-theme', theme);
    document.querySelector('meta[name="theme-color"]')?.setAttribute('content', theme === 'dark' ? '#191d2c' : '#ffffff');
    if (isNative()) import('@capacitor/status-bar').then(({ StatusBar, Style }) => StatusBar.setStyle({ style: Style.Dark })).catch(() => {});
  }, [theme]);
  if (settings.data) { window.__currency = settings.data.currency || 'تومان'; document.title = settings.data.business_name || 'FinanceFly'; }

  const today = todayIso();
  const lookups = {
    parties: parties.data || [], partners: partners.data || [], settings: settings.data || {},
    reload: () => { parties.reload(); partners.reload(); settings.reload(); },
  };
  return (
    <LookupCtx.Provider value={lookups}>
      <div className={`shell ${menu ? 'menu-open' : ''}`}>
        <aside className="sidebar">
          <div className="brand">
            <img src="/favicon.svg" alt="" />
            <div><strong>{settings.data?.business_name || 'FinanceFly'}</strong><span>مدیریت مالی خدمات IT</span></div>
          </div>
          <nav>
            {NAV.map((n) => {
              const other = n.view && n.view !== dashboardView(loc.search);
              return (
                <NavLink key={n.to} to={n.to} end={n.end} aria-current={other ? 'false' : 'page'} className={({ isActive }) => (isActive && !other ? 'active' : '')}>
                  <Icon name={n.icon} size={19} /><span>{n.label}</span>
                </NavLink>
              );
            })}
          </nav>
          <div className="sidebar-foot">
            <div className="user-chip"><span className="avatar">{user.username.slice(0, 1).toUpperCase()}</span><span>{user.username}</span></div>
            <button className="icon-btn" title="خروج" onClick={onLogout}><Icon name="logout" size={18} /></button>
          </div>
        </aside>
        <div className="scrim" onClick={() => setMenu(false)} />
        <main className="main">
          {swiftApp() ? (
          <header className="topbar app-bar">
            <div className="app-brand">
              <img src={settings.data?.logo || '/favicon.svg'} className={settings.data?.logo ? 'custom' : ''} alt="" />
              <div><strong>{settings.data?.business_name || 'FinanceFly'}</strong><span>{weekdayName(today)}، {fmtDateLong(today)}</span></div>
            </div>
          </header>
          ) : (
          <header className="topbar">
            <button className="icon-btn mobile-only" onClick={() => setMenu(true)} aria-label="منو"><Icon name="menu" /></button>
            <div className="today"><Icon name="calendar" size={17} /><span>{weekdayName(today)}، {fmtDateLong(today)}</span></div>
            <div className="top-actions">
              <button className="btn btn-soft-green btn-sm" onClick={() => setQuick('in')}><Icon name="arrowIn" size={16} /><span>ثبت دریافتی</span></button>
              <button className="btn btn-soft-red btn-sm hide-sm" onClick={() => setQuick('out')}><Icon name="arrowOut" size={16} /><span>ثبت پرداختی</span></button>
              <button className="btn btn-primary btn-sm" onClick={() => nav('/invoices/new?kind=sale')}><Icon name="plus" size={16} /><span className="hide-sm">فاکتور جدید</span></button>
              <button className="icon-btn" title="تغییر تم" onClick={() => setTheme(theme === 'dark' ? 'light' : 'dark')}>
                <Icon name={theme === 'dark' ? 'sun' : 'moon'} size={18} />
              </button>
            </div>
          </header>
          )}
          <div className="content" key={loc.pathname}>
            <Routes>
              <Route path="/" element={<Dashboard />} />
              <Route path="/contracts" element={<Contracts />} />
              <Route path="/invoices" element={<Invoices />} />
              <Route path="/invoices/new" element={<InvoiceEditor />} />
              <Route path="/invoices/:id" element={<InvoiceView />} />
              <Route path="/invoices/:id/edit" element={<InvoiceEditor />} />
              <Route path="/quotes" element={<Quotes />} />
              <Route path="/quotes/new" element={<InvoiceEditor />} />
              <Route path="/quotes/:id" element={<QuoteView />} />
              <Route path="/quotes/:id/edit" element={<InvoiceEditor />} />
              <Route path="/payments" element={<Payments />} />
              <Route path="/parties" element={<Parties />} />
              <Route path="/parties/:id" element={<PartyDetail />} />
              <Route path="/partners" element={<Partners />} />
              <Route path="/cheques" element={<Cheques />} />
              <Route path="/settings" element={<Settings />} />
              <Route path="*" element={<Dashboard />} />
            </Routes>
          </div>
        </main>
      </div>
      {quick && <PaymentModal direction={quick} onClose={() => setQuick(null)} />}
    </LookupCtx.Provider>
  );
}
