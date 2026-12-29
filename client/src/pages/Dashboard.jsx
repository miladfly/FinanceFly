import { useState } from 'react';
import { Link, useSearchParams } from 'react-router-dom';
import { Loading, useData } from '../components/ui.jsx';
import { PaymentModal } from '../components/forms.jsx';
import Icon from '../components/Icon.jsx';
import { DASHBOARDS, dashboardView } from '../components/dash.jsx';
import ContractsDashboard from './ContractsDashboard.jsx';
import InvoicesDashboard from './InvoicesDashboard.jsx';
import { isoToJ, todayIso } from '../utils.js';

/** Two separate dashboards: IT contracts, and buying/selling invoices. */
export default function Dashboard() {
  const [params] = useSearchParams();
  const view = dashboardView(params.toString());
  const t = isoToJ(todayIso());
  const current = `${t.jy}-${String(t.jm).padStart(2, '0')}`;
  const [period, setPeriod] = useState(current);
  const { data, loading } = useData(`/dashboard?period=${period}`);
  const [pay, setPay] = useState(null);
  if (!data) return <Loading />;
  const props = { data, period, setPeriod, current, onPay: setPay };

  return (
    <div className={`page dashboard ${loading ? 'is-loading' : ''}`}>
      <nav className="dash-switch" aria-label="انتخاب داشبورد">
        {DASHBOARDS.map((d) => (
          <Link key={d.view} to={d.to} replace className={view === d.view ? 'active' : ''} aria-current={view === d.view ? 'page' : undefined}>
            <Icon name={d.icon} size={18} /><span>{d.label}</span>
          </Link>
        ))}
      </nav>
      {view === 'invoices' ? <InvoicesDashboard {...props} /> : <ContractsDashboard {...props} />}
      {pay && <PaymentModal {...pay} onClose={() => setPay(null)} />}
    </div>
  );
}
