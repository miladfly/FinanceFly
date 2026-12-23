import { useState } from 'react';
import { getServer, normalizeServer, probeServer, setServer } from '../api.js';
import { Button, Field, Input } from '../components/ui.jsx';
import Icon from '../components/Icon.jsx';

/** First screen of the iOS app: where is the FinanceFly server? */
export default function ServerSetup({ error, onDone }) {
  const [url, setUrl] = useState(getServer());
  const [err, setErr] = useState(error || '');
  const [busy, setBusy] = useState(false);
  const submit = async (e) => {
    e.preventDefault();
    setErr(''); setBusy(true);
    try {
      await probeServer(url);
      setServer(url);
      onDone();
    } catch (x) { setErr(x.message); } finally { setBusy(false); }
  };
  return (
    <div className="auth server-setup">
      <form className="auth-card" onSubmit={submit}>
        <img src="/favicon.svg" alt="" width="64" className="setup-logo" />
        <h1>اتصال به سرور</h1>
        <p className="muted">آدرس سایتی را وارد کنید که FinanceFly روی آن نصب شده است. فقط یک بار لازم است.</p>
        <Field label="آدرس سرور" hint="مثلاً finance.example.com یا برای تست در شبکه خانه http://192.168.1.10:3000">
          <Input className="input ltr" value={url} onChange={(e) => setUrl(e.target.value)} placeholder="https://finance.example.com"
            autoCapitalize="off" autoCorrect="off" spellCheck={false} inputMode="url" autoFocus required />
        </Field>
        {url && <p className="muted small ltr">{normalizeServer(url)}</p>}
        {err && <div className="alert-box"><Icon name="alert" size={16} /> {err}</div>}
        <Button type="submit" loading={busy} className="block" icon="check">اتصال</Button>
      </form>
    </div>
  );
}
