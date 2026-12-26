import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState } from 'react';
import { createPortal } from 'react-dom';
import Icon from './Icon.jsx';
import { api, postNative } from '../api.js';
import { MONTHS, WEEKDAYS, isoToJ, jToIso, monthLen, todayIso, fmtDate, fmtMoney, parseNumber, moneyWords, STATUS } from '../utils.js';

// ---------- data hook ----------
export function useData(url, deps = []) {
  const [data, setData] = useState(null);
  const [error, setError] = useState(null);
  const [loading, setLoading] = useState(true);
  const load = useCallback(() => {
    if (!url) return;
    setLoading(true);
    api.get(url).then((d) => { setData(d); setError(null); }).catch((e) => setError(e.message)).finally(() => setLoading(false));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [url, ...deps]);
  useEffect(() => { load(); }, [load]);
  useEffect(() => {
    const h = () => load();
    window.addEventListener('ff-refresh', h);
    return () => window.removeEventListener('ff-refresh', h);
  }, [load]);
  return { data, error, loading, reload: load, setData };
}
export const refreshAll = () => window.dispatchEvent(new Event('ff-refresh'));

// ---------- toast ----------
const ToastCtx = createContext(() => {});
export function ToastProvider({ children }) {
  const [items, setItems] = useState([]);
  const push = useCallback((msg, tone = 'success') => {
    const id = Math.random();
    setItems((x) => [...x, { id, msg, tone }]);
    setTimeout(() => setItems((x) => x.filter((t) => t.id !== id)), 3500);
  }, []);
  return (
    <ToastCtx.Provider value={push}>
      {children}
      <div className="toasts">
        {items.map((t) => (
          <div key={t.id} className={`toast toast-${t.tone}`}>
            <Icon name={t.tone === 'error' ? 'alert' : 'check'} size={18} />
            <span>{t.msg}</span>
          </div>
        ))}
      </div>
    </ToastCtx.Provider>
  );
}
export const useToast = () => useContext(ToastCtx);

// ---------- confirm ----------
const ConfirmCtx = createContext(async () => false);
export function ConfirmProvider({ children }) {
  const [state, setState] = useState(null);
  const confirm = useCallback((opts) => new Promise((resolve) => setState({ ...opts, resolve })), []);
  const close = (v) => { state?.resolve(v); setState(null); };
  return (
    <ConfirmCtx.Provider value={confirm}>
      {children}
      {state && (
        <Modal title={state.title || 'تایید'} onClose={() => close(false)} size="sm"
          footer={<>
            <Button variant="ghost" onClick={() => close(false)}>انصراف</Button>
            <Button variant={state.danger ? 'danger' : 'primary'} onClick={() => close(true)} autoFocus>{state.ok || 'تایید'}</Button>
          </>}>
          <p className="confirm-text">{state.message}</p>
        </Modal>
      )}
    </ConfirmCtx.Provider>
  );
}
export const useConfirm = () => useContext(ConfirmCtx);

// ---------- basics ----------
export function Button({ variant = 'primary', icon, children, className = '', size, loading, ...rest }) {
  return (
    <button className={`btn btn-${variant} ${size ? `btn-${size}` : ''} ${className}`} disabled={loading || rest.disabled} {...rest}>
      {loading ? <span className="spinner" /> : icon && <Icon name={icon} size={size === 'sm' ? 15 : 18} />}
      {children && <span>{children}</span>}
    </button>
  );
}
export function IconButton({ icon, title, tone = '', ...rest }) {
  return <button className={`icon-btn ${tone}`} title={title} aria-label={title} type="button" {...rest}><Icon name={icon} size={17} /></button>;
}
export function Badge({ tone = 'gray', children, dot }) {
  return <span className={`badge badge-${tone}`}>{dot && <i className="dot" />}{children}</span>;
}
export function StatusBadge({ status }) {
  const s = STATUS[status] || { label: status, tone: 'gray' };
  return <Badge tone={s.tone} dot>{s.label}</Badge>;
}
export function Money({ value, className = '', currency = true, signed }) {
  const v = Number(value || 0);
  return (
    <span className={`money ${className}`}>
      {signed && v > 0 ? '+' : ''}{fmtMoney(v)}{currency && <small> {window.__currency || 'تومان'}</small>}
    </span>
  );
}
export function Card({ title, actions, children, className = '', icon, subtitle }) {
  return (
    <section className={`card ${className}`}>
      {(title || actions) && (
        <header className="card-head">
          <div className="card-title">
            {icon && <span className="card-icon"><Icon name={icon} size={18} /></span>}
            <div><h3>{title}</h3>{subtitle && <p>{subtitle}</p>}</div>
          </div>
          {actions && <div className="card-actions">{actions}</div>}
        </header>
      )}
      {children}
    </section>
  );
}
export function PageHeader({ title, subtitle, actions }) {
  return (
    <div className="page-head">
      <div><h1>{title}</h1>{subtitle && <p>{subtitle}</p>}</div>
      {actions && <div className="page-actions">{actions}</div>}
    </div>
  );
}
export function Empty({ icon = 'sparkle', title, text, action }) {
  return (
    <div className="empty">
      <div className="empty-icon"><Icon name={icon} size={28} /></div>
      <h4>{title}</h4>
      {text && <p>{text}</p>}
      {action}
    </div>
  );
}
export function Loading() {
  return <div className="loading"><span className="spinner lg" /></div>;
}
export function Tabs({ value, onChange, items }) {
  return (
    <div className="tabs" role="tablist">
      {items.map((t) => (
        <button key={t.value} role="tab" aria-selected={value === t.value} className={value === t.value ? 'active' : ''} onClick={() => onChange(t.value)} type="button">
          {t.label}{t.count !== undefined && <span className="tab-count">{t.count}</span>}
        </button>
      ))}
    </div>
  );
}

// ---------- modal ----------
let openModals = 0;
export function Modal({ title, children, onClose, footer, size = 'md', subtitle }) {
  useEffect(() => {
    openModals += 1; postNative({ action: 'modal', open: true });
    return () => { openModals -= 1; if (openModals === 0) postNative({ action: 'modal', open: false }); };
  }, []);
  useEffect(() => {
    const h = (e) => e.key === 'Escape' && onClose?.();
    document.addEventListener('keydown', h);
    document.body.classList.add('no-scroll');
    return () => { document.removeEventListener('keydown', h); document.body.classList.remove('no-scroll'); };
  }, [onClose]);
  return createPortal(
    <div className="modal-backdrop" onMouseDown={(e) => e.target === e.currentTarget && onClose?.()}>
      <div className={`modal modal-${size}`} role="dialog" aria-modal="true">
        <header className="modal-head">
          <div><h3>{title}</h3>{subtitle && <p>{subtitle}</p>}</div>
          <IconButton icon="close" title="بستن" onClick={onClose} />
        </header>
        <div className="modal-body">{children}</div>
        {footer && <footer className="modal-foot">{footer}</footer>}
      </div>
    </div>,
    document.body,
  );
}

// ---------- form fields ----------
export function Field({ label, hint, children, error, className = '', span }) {
  return (
    <label className={`field ${span ? `span-${span}` : ''} ${className}`}>
      {label && <span className="field-label">{label}</span>}
      {children}
      {hint && <span className="field-hint">{hint}</span>}
      {error && <span className="field-error">{error}</span>}
    </label>
  );
}
export function Input(props) { return <input className="input" {...props} />; }
export function Textarea(props) { return <textarea className="input" rows={3} {...props} />; }
export function Select({ options, value, onChange, placeholder, ...rest }) {
  return (
    <div className="select-wrap">
      <select className="input" value={value ?? ''} onChange={(e) => onChange(e.target.value)} {...rest}>
        {placeholder !== undefined && <option value="">{placeholder}</option>}
        {options.map((o) => <option key={o.value} value={o.value}>{o.label}</option>)}
      </select>
      <Icon name="chevronD" size={16} className="select-caret" />
    </div>
  );
}

export function MoneyInput({ value, onChange, showWords = true, placeholder = '0', ...rest }) {
  const display = value === '' || value === null || value === undefined ? '' : fmtMoney(parseNumber(value));
  return (
    <div className="money-input">
      <input className="input ltr" inputMode="numeric" value={display} placeholder={placeholder}
        onChange={(e) => { const raw = e.target.value; onChange(raw.trim() === '' ? '' : parseNumber(raw)); }} {...rest} />
      <span className="money-unit">{window.__currency || 'تومان'}</span>
      {showWords && value ? <span className="money-words">{moneyWords(parseNumber(value))} {window.__currency || 'تومان'}</span> : null}
    </div>
  );
}

// floating popup position (escapes overflow of modals; flips up when needed)
function usePopStyle(ref, open, height = 360, minWidth = 0) {
  const [style, setStyle] = useState(null);
  useEffect(() => {
    if (!open) return;
    const place = () => {
      const r = ref.current?.getBoundingClientRect();
      if (!r) return;
      const below = window.innerHeight - r.bottom;
      const up = below < height && r.top > below;
      const width = Math.max(r.width, minWidth);
      let right = window.innerWidth - r.right;
      if (right + width > window.innerWidth - 8) right = Math.max(8, window.innerWidth - width - 8);
      setStyle({ position: 'fixed', right, width: minWidth ? undefined : width, minWidth: minWidth || undefined,
        ...(up ? { bottom: window.innerHeight - r.top + 6, top: 'auto' } : { top: r.bottom + 6 }), insetInlineStart: 'auto' });
    };
    place();
    window.addEventListener('resize', place);
    document.addEventListener('scroll', place, true);
    return () => { window.removeEventListener('resize', place); document.removeEventListener('scroll', place, true); };
  }, [open]);
  return style;
}

// ---------- Jalali date picker ----------
export function DatePicker({ value, onChange, placeholder = 'انتخاب تاریخ', clearable }) {
  const [open, setOpen] = useState(false);
  const ref = useRef(null);
  const base = isoToJ(value || todayIso());
  const [view, setView] = useState({ jy: base.jy, jm: base.jm });
  const [text, setText] = useState(value ? fmtDate(value) : '');
  useEffect(() => { setText(value ? fmtDate(value) : ''); if (value) { const j = isoToJ(value); setView({ jy: j.jy, jm: j.jm }); } }, [value]);
  useEffect(() => {
    if (!open) return;
    const h = (e) => { if (ref.current && !ref.current.contains(e.target)) setOpen(false); };
    document.addEventListener('mousedown', h);
    return () => document.removeEventListener('mousedown', h);
  }, [open]);

  const commitText = () => {
    const m = String(text).replace(/[۰-۹]/g, (d) => '۰۱۲۳۴۵۶۷۸۹'.indexOf(d)).match(/^(\d{4})[/\-.](\d{1,2})[/\-.](\d{1,2})$/);
    if (m) {
      const [jy, jm, jd] = [Number(m[1]), Number(m[2]), Number(m[3])];
      if (jm >= 1 && jm <= 12 && jd >= 1 && jd <= monthLen(jy, jm)) { onChange(jToIso(jy, jm, jd)); return; }
    }
    if (!text && clearable) { onChange(''); return; }
    setText(value ? fmtDate(value) : '');
  };

  const popStyle = usePopStyle(ref, open, 380, 290);
  const len = monthLen(view.jy, view.jm);
  const firstIso = jToIso(view.jy, view.jm, 1);
  const offset = (new Date(`${firstIso}T12:00:00Z`).getUTCDay() + 1) % 7; // Saturday = 0
  const today = todayIso();
  const cells = [];
  for (let i = 0; i < offset; i++) cells.push(null);
  for (let d = 1; d <= len; d++) cells.push(d);
  const shift = (n) => {
    let idx = view.jy * 12 + view.jm - 1 + n;
    setView({ jy: Math.floor(idx / 12), jm: (idx % 12) + 1 });
  };
  const years = [];
  for (let y = base.jy - 6; y <= base.jy + 4; y++) years.push(y);

  return (
    <div className="datepicker" ref={ref}>
      <div className="date-input">
        <Icon name="calendar" size={17} />
        <input className="input" value={text} placeholder={placeholder} onFocus={() => setOpen(true)}
          onChange={(e) => setText(e.target.value)} onBlur={commitText} onKeyDown={(e) => e.key === 'Enter' && (e.preventDefault(), commitText(), setOpen(false))} />
        {clearable && value && <button type="button" className="date-clear" onClick={() => onChange('')}><Icon name="close" size={14} /></button>}
      </div>
      {open && (
        <div className="dp-pop" style={popStyle || undefined}>
          <div className="dp-head">
            <button type="button" className="icon-btn" onClick={() => shift(-1)} aria-label="ماه قبل"><Icon name="chevronR" size={16} /></button>
            <div className="dp-title">
              <select value={view.jm} onChange={(e) => setView({ ...view, jm: Number(e.target.value) })}>
                {MONTHS.map((m, i) => <option key={m} value={i + 1}>{m}</option>)}
              </select>
              <select value={view.jy} onChange={(e) => setView({ ...view, jy: Number(e.target.value) })}>
                {years.map((y) => <option key={y} value={y}>{y}</option>)}
              </select>
            </div>
            <button type="button" className="icon-btn" onClick={() => shift(1)} aria-label="ماه بعد"><Icon name="chevronL" size={16} /></button>
          </div>
          <div className="dp-grid">
            {WEEKDAYS.map((w) => <span key={w} className="dp-wd">{w}</span>)}
            {cells.map((d, i) => {
              if (!d) return <span key={`e${i}`} />;
              const iso = jToIso(view.jy, view.jm, d);
              return (
                <button type="button" key={iso}
                  className={`dp-day ${iso === value ? 'sel' : ''} ${iso === today ? 'today' : ''} ${i % 7 === 6 ? 'fri' : ''}`}
                  onMouseDown={(e) => e.preventDefault()}
                  onClick={() => { onChange(iso); setOpen(false); }}>{d}</button>
              );
            })}
          </div>
          <div className="dp-foot">
            <button type="button" onMouseDown={(e) => e.preventDefault()} onClick={() => { onChange(today); setOpen(false); }}>امروز</button>
          </div>
        </div>
      )}
    </div>
  );
}

// ---------- searchable select (combobox) ----------
export function ComboBox({ options, value, onChange, placeholder = 'انتخاب کنید', onCreate, createLabel = 'افزودن' }) {
  const [open, setOpen] = useState(false);
  const [q, setQ] = useState('');
  const ref = useRef(null);
  const selected = options.find((o) => String(o.value) === String(value));
  useEffect(() => {
    if (!open) return;
    const h = (e) => { if (ref.current && !ref.current.contains(e.target)) setOpen(false); };
    document.addEventListener('mousedown', h);
    return () => document.removeEventListener('mousedown', h);
  }, [open]);
  const popStyle = usePopStyle(ref, open, 340);
  const filtered = useMemo(() => options.filter((o) => !q || o.label.toLowerCase().includes(q.toLowerCase())), [options, q]);
  return (
    <div className="combo" ref={ref}>
      <button type="button" className={`input combo-btn ${selected ? '' : 'placeholder'}`} onClick={() => setOpen(!open)}>
        <span>{selected ? selected.label : placeholder}</span>
        <Icon name="chevronD" size={16} />
      </button>
      {open && (
        <div className="combo-pop" style={popStyle || undefined}>
          <div className="combo-search"><Icon name="search" size={16} /><input autoFocus value={q} onChange={(e) => setQ(e.target.value)} placeholder="جستجو..." /></div>
          <div className="combo-list">
            {filtered.map((o) => (
              <button type="button" key={o.value} className={String(o.value) === String(value) ? 'sel' : ''} onClick={() => { onChange(o.value); setOpen(false); setQ(''); }}>
                <span>{o.label}</span>{o.hint && <small>{o.hint}</small>}
              </button>
            ))}
            {!filtered.length && <div className="combo-empty">موردی پیدا نشد</div>}
          </div>
          {onCreate && (
            <button type="button" className="combo-create" onClick={() => { setOpen(false); onCreate(q); setQ(''); }}>
              <Icon name="plus" size={16} /> {createLabel}{q && ` «${q}»`}
            </button>
          )}
        </div>
      )}
    </div>
  );
}

// ---------- form state helper ----------
export function useForm(initial) {
  const [values, setValues] = useState(initial);
  const set = useCallback((k, v) => setValues((s) => ({ ...s, [k]: v })), []);
  const bind = (k) => ({ value: values[k] ?? '', onChange: (e) => set(k, e?.target ? e.target.value : e) });
  return { values, set, setValues, bind };
}

export function Segmented({ value, onChange, items }) {
  return (
    <div className="segmented">
      {items.map((i) => (
        <button key={i.value} type="button" className={value === i.value ? `active ${i.tone || ''}` : ''} onClick={() => onChange(i.value)}>
          {i.icon && <Icon name={i.icon} size={16} />}{i.label}
        </button>
      ))}
    </div>
  );
}
