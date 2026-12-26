import express from 'express';
import cookieParser from 'cookie-parser';
import path from 'node:path';
import fs from 'node:fs';
import { fileURLToPath } from 'node:url';
import { api } from './api.js';
import { generateContractInvoices } from './generator.js';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const app = express();
app.set('trust proxy', 1);
app.disable('x-powered-by');
app.use(express.json({ limit: '50mb' }));
app.use(cookieParser());
app.use((req, res, next) => {
  res.setHeader('X-Content-Type-Options', 'nosniff');
  res.setHeader('X-Frame-Options', 'SAMEORIGIN');
  res.setHeader('Referrer-Policy', 'same-origin');
  next();
});

// CORS for the iOS app (its pages are served from capacitor://localhost and call this server)
const ALLOWED_ORIGINS = new Set(['capacitor://localhost', 'ionic://localhost', 'http://localhost', 'https://localhost',
  ...String(process.env.CORS_ORIGINS || '').split(',').map((x) => x.trim()).filter(Boolean)]);
app.use('/api', (req, res, next) => {
  const origin = req.headers.origin;
  if (origin && ALLOWED_ORIGINS.has(origin)) {
    res.setHeader('Access-Control-Allow-Origin', origin);
    res.setHeader('Vary', 'Origin');
    res.setHeader('Access-Control-Allow-Headers', 'Content-Type, Authorization');
    res.setHeader('Access-Control-Allow-Methods', 'GET, POST, PUT, PATCH, DELETE, OPTIONS');
    res.setHeader('Access-Control-Max-Age', '86400');
  }
  if (req.method === 'OPTIONS') return res.sendStatus(204);
  next();
});

app.use('/api', api);

const dist = path.resolve(__dirname, '../client/dist');

// Optional custom font (e.g. licensed IRANSans): font files dropped into client/public/fonts are
// picked up automatically; the weight comes from the file name. No files -> empty CSS (Vazirmatn stays).
const FONT_WEIGHTS = [[/ultra.?light|thin/i, 200], [/light/i, 300], [/medium/i, 500], [/demi.?bold|semi.?bold/i, 600], [/extra.?bold|black|heavy/i, 900], [/bold/i, 700]];
function appFontsCss() {
  const dir = path.join(dist, 'fonts');
  let files = [];
  try { files = fs.readdirSync(dir).filter((f) => /iran.?sans/i.test(f) && /\.(woff2?|ttf|otf)$/i.test(f)); } catch { return ''; }
  if (!files.length) return '';
  const faces = new Map(); // weight -> [{file, format}]
  const fmt = { woff2: 'woff2', woff: 'woff', ttf: 'truetype', otf: 'opentype' };
  const rank = { woff2: 0, woff: 1, ttf: 2, otf: 3 };
  for (const f of files) {
    const ext = f.split('.').pop().toLowerCase();
    const weight = (FONT_WEIGHTS.find(([re]) => re.test(f.replace(/\.[^.]+$/, ''))) || [null, 400])[1];
    if (!faces.has(weight)) faces.set(weight, []);
    faces.get(weight).push({ f, ext });
  }
  let css = '';
  // Files without "FaNum" draw English digits, so they skip 0-9; those digits then come from a FaNum
  // face of the same weight, or from Vazirmatn FD (Persian digits) next in the font stack.
  const NO_ASCII_DIGITS = 'U+0000-002F, U+003A-10FFFF';
  for (const [weight, list] of faces) {
    for (const fanum of [false, true]) {
      const group = list.filter(({ f }) => /fa.?num/i.test(f) === fanum);
      if (!group.length) continue;
      const src = group.sort((a, b) => rank[a.ext] - rank[b.ext]).map(({ f, ext }) => `url('/fonts/${encodeURIComponent(f)}') format('${fmt[ext]}')`).join(', ');
      css += `@font-face { font-family: 'IRANSans'; font-style: normal; font-weight: ${weight}; font-display: swap; src: ${src};${fanum ? '' : ` unicode-range: ${NO_ASCII_DIGITS};`} }\n`;
    }
  }
  return `${css}html:root { --font: 'IRANSans', 'Vazirmatn FD', 'Vazirmatn', system-ui, sans-serif; }\n`;
}
app.get('/fonts/app-fonts.css', (req, res) => {
  res.type('text/css').setHeader('Cache-Control', 'no-cache');
  res.send(appFontsCss());
});

if (fs.existsSync(dist)) {
  app.use(express.static(dist, { index: false, maxAge: '7d', setHeaders: (res, p) => { if (p.endsWith('.html')) res.setHeader('Cache-Control', 'no-cache'); } }));
  app.get(/^(?!\/api).*/, (req, res) => res.sendFile(path.join(dist, 'index.html')));
}

// generate contract invoices at startup and every hour (Jalali calendar)
const run = () => { try { const n = generateContractInvoices(); if (n) console.log(`generated ${n} contract invoice(s)`); } catch (e) { console.error(e); } };
run();
setInterval(run, 60 * 60 * 1000);

const PORT = Number(process.env.PORT || 3000);
app.listen(PORT, () => console.log(`FinanceFly running on http://localhost:${PORT}`));
