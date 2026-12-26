import { useEffect, useMemo, useRef, useState } from 'react';
import { fmtCompact, fmtMoney, MONTHS } from '../utils.js';

/**
 * Grouped monthly bars (received vs paid). Series colors come from CSS vars --series-1/2.
 * The drawing is as wide as its box in real pixels, so labels keep their size on every screen;
 * a narrow box shows only the last 6 months.
 */
export default function BarChart({ data: all, series, height = 230 }) {
  const [hover, setHover] = useState(null);
  const box = useRef(null);
  const [W, setW] = useState(900);
  useEffect(() => {
    const el = box.current;
    if (!el) return undefined;
    const ro = new ResizeObserver(([e]) => setW(Math.max(280, Math.round(e.contentRect.width))));
    ro.observe(el);
    return () => ro.disconnect();
  }, []);
  const data = W < 560 ? all.slice(-6) : all;
  const H = height, padL = 4, padR = 74, padT = 12, padB = 30;
  const max = useMemo(() => {
    const m = Math.max(1, ...data.flatMap((d) => series.map((s) => d[s.key])));
    const step = 10 ** Math.floor(Math.log10(m));
    return Math.ceil(m / step) * step;
  }, [data, series]);
  const plotW = W - padL - padR, plotH = H - padT - padB;
  const groupW = plotW / data.length;
  const barW = Math.min(16, (groupW - 12) / series.length);
  const y = (v) => padT + plotH - (v / max) * plotH;
  const ticks = [0, 0.25, 0.5, 0.75, 1].map((t) => t * max);
  // RTL: newest month at the left end, oldest on the right
  const x = (i) => padL + plotW - (i + 1) * groupW;

  return (
    <div className="chart">
      <div className="legend">
        {series.map((s) => <span key={s.key}><i style={{ background: `var(${s.color})` }} />{s.label}</span>)}
      </div>
      <div className="chart-box" ref={box}>
        <svg viewBox={`0 0 ${W} ${H}`} role="img" aria-label="نمودار ماهانه">
          {ticks.map((t) => (
            <g key={t}>
              <line x1={padL} x2={padL + plotW} y1={y(t)} y2={y(t)} className="grid" />
              <text x={W - 2} y={y(t) + 4} className="axis" textAnchor="start">{t ? fmtCompact(t) : '۰'}</text>
            </g>
          ))}
          {data.map((d, i) => {
            const gx = x(i);
            const total = series.length * barW + (series.length - 1) * 2;
            const start = gx + (groupW - total) / 2;
            return (
              <g key={d.key} onMouseEnter={() => setHover(i)} onMouseLeave={() => setHover(null)}>
                <rect x={gx} y={padT} width={groupW} height={plotH} className={`hit ${hover === i ? 'on' : ''}`} />
                {series.map((s, si) => {
                  const v = d[s.key];
                  const h = Math.max(v ? 2 : 0, (v / max) * plotH);
                  const bx = start + si * (barW + 2);
                  const by = padT + plotH - h;
                  const r = Math.min(4, h, barW / 2);
                  return h > 0 ? (
                    <path key={s.key} fill={`var(${s.color})`}
                      d={`M${bx},${padT + plotH} V${by + r} Q${bx},${by} ${bx + r},${by} H${bx + barW - r} Q${bx + barW},${by} ${bx + barW},${by + r} V${padT + plotH} Z`} />
                  ) : null;
                })}
                <text x={gx + groupW / 2} y={H - 8} textAnchor="middle" className="axis">{MONTHS[d.jm - 1]}</text>
              </g>
            );
          })}
          <line x1={padL} x2={padL + plotW} y1={padT + plotH} y2={padT + plotH} className="baseline" />
        </svg>
        {hover !== null && (
          <div className="tooltip" style={{ left: `${((x(hover) + groupW / 2) / W) * 100}%` }}>
            <strong>{MONTHS[data[hover].jm - 1]} {data[hover].jy}</strong>
            {series.map((s) => (
              <div key={s.key}><i style={{ background: `var(${s.color})` }} />{s.label}: <b>{fmtMoney(data[hover][s.key])}</b></div>
            ))}
          </div>
        )}
      </div>
      <details className="table-view">
        <summary>نمایش جدولی</summary>
        <table className="table compact">
          <thead><tr><th>ماه</th>{series.map((s) => <th key={s.key}>{s.label}</th>)}</tr></thead>
          <tbody>{data.map((d) => <tr key={d.key}><td>{MONTHS[d.jm - 1]} {d.jy}</td>{series.map((s) => <td key={s.key}>{fmtMoney(d[s.key])}</td>)}</tr>)}</tbody>
        </table>
      </details>
    </div>
  );
}
