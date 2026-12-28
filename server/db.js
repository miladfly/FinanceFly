import { DatabaseSync } from 'node:sqlite';
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';

const DATA_DIR = process.env.DATA_DIR || path.resolve('data');
fs.mkdirSync(DATA_DIR, { recursive: true });
export const DB_PATH = path.join(DATA_DIR, 'financefly.db');

export const db = new DatabaseSync(DB_PATH);
db.exec('PRAGMA journal_mode = WAL; PRAGMA foreign_keys = ON;');

db.exec(`
CREATE TABLE IF NOT EXISTS settings (key TEXT PRIMARY KEY, value TEXT);

CREATE TABLE IF NOT EXISTS users (
  id INTEGER PRIMARY KEY,
  username TEXT UNIQUE NOT NULL,
  password_hash TEXT NOT NULL,
  created_at TEXT DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS parties (
  id INTEGER PRIMARY KEY,
  name TEXT NOT NULL,
  kind TEXT NOT NULL DEFAULT 'customer' CHECK (kind IN ('customer','supplier','both')),
  contact_person TEXT, phone TEXT, email TEXT, address TEXT, national_id TEXT, notes TEXT,
  opening_balance INTEGER NOT NULL DEFAULT 0,
  credit_days INTEGER NOT NULL DEFAULT 0,
  archived INTEGER NOT NULL DEFAULT 0,
  created_at TEXT DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS partners (
  id INTEGER PRIMARY KEY,
  name TEXT NOT NULL,
  is_self INTEGER NOT NULL DEFAULT 0,
  phone TEXT, card_number TEXT, notes TEXT,
  color TEXT,
  created_at TEXT DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS contracts (
  id INTEGER PRIMARY KEY,
  party_id INTEGER NOT NULL REFERENCES parties(id),
  title TEXT NOT NULL,
  amount INTEGER NOT NULL,
  interval_months INTEGER NOT NULL DEFAULT 1,
  billing_day INTEGER NOT NULL DEFAULT 1,
  start_date TEXT NOT NULL,
  end_date TEXT,
  receiver_partner_id INTEGER REFERENCES partners(id),
  active INTEGER NOT NULL DEFAULT 1,
  notes TEXT,
  created_at TEXT DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS contract_shares (
  id INTEGER PRIMARY KEY,
  contract_id INTEGER NOT NULL REFERENCES contracts(id) ON DELETE CASCADE,
  partner_id INTEGER NOT NULL REFERENCES partners(id),
  percent REAL NOT NULL
);

CREATE TABLE IF NOT EXISTS invoices (
  id INTEGER PRIMARY KEY,
  kind TEXT NOT NULL CHECK (kind IN ('sale','purchase','service')),
  number TEXT,
  party_id INTEGER NOT NULL REFERENCES parties(id),
  date TEXT NOT NULL,
  due_date TEXT,
  contract_id INTEGER REFERENCES contracts(id) ON DELETE SET NULL,
  period_key TEXT,
  shares_json TEXT,
  receiver_partner_id INTEGER REFERENCES partners(id),
  discount INTEGER NOT NULL DEFAULT 0,
  tax_percent REAL NOT NULL DEFAULT 0,
  subtotal INTEGER NOT NULL DEFAULT 0,
  total INTEGER NOT NULL DEFAULT 0,
  cancelled INTEGER NOT NULL DEFAULT 0,
  notes TEXT,
  created_at TEXT DEFAULT CURRENT_TIMESTAMP
);
CREATE UNIQUE INDEX IF NOT EXISTS ux_invoice_period ON invoices(contract_id, period_key) WHERE contract_id IS NOT NULL;

CREATE TABLE IF NOT EXISTS invoice_items (
  id INTEGER PRIMARY KEY,
  invoice_id INTEGER NOT NULL REFERENCES invoices(id) ON DELETE CASCADE,
  description TEXT NOT NULL,
  quantity REAL NOT NULL DEFAULT 1,
  unit_price INTEGER NOT NULL DEFAULT 0,
  unit_cost INTEGER NOT NULL DEFAULT 0
);

-- pro-forma invoices (پیش‌فاکتور): no effect on balances until converted to a sale invoice
CREATE TABLE IF NOT EXISTS quotes (
  id INTEGER PRIMARY KEY,
  number TEXT,
  party_id INTEGER NOT NULL REFERENCES parties(id),
  date TEXT NOT NULL,
  valid_until TEXT,
  status TEXT NOT NULL DEFAULT 'sent' CHECK (status IN ('draft','sent','accepted','rejected')),
  discount INTEGER NOT NULL DEFAULT 0,
  tax_percent REAL NOT NULL DEFAULT 0,
  subtotal INTEGER NOT NULL DEFAULT 0,
  total INTEGER NOT NULL DEFAULT 0,
  notes TEXT,
  invoice_id INTEGER REFERENCES invoices(id) ON DELETE SET NULL,
  created_at TEXT DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS quote_items (
  id INTEGER PRIMARY KEY,
  quote_id INTEGER NOT NULL REFERENCES quotes(id) ON DELETE CASCADE,
  description TEXT NOT NULL,
  quantity REAL NOT NULL DEFAULT 1,
  unit_price INTEGER NOT NULL DEFAULT 0,
  unit_cost INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS payments (
  id INTEGER PRIMARY KEY,
  direction TEXT NOT NULL CHECK (direction IN ('in','out')),
  party_id INTEGER NOT NULL REFERENCES parties(id),
  invoice_id INTEGER REFERENCES invoices(id) ON DELETE SET NULL,
  amount INTEGER NOT NULL,
  date TEXT NOT NULL,
  method TEXT NOT NULL DEFAULT 'transfer',
  reference TEXT,
  partner_id INTEGER REFERENCES partners(id),
  cheque_number TEXT, cheque_bank TEXT, cheque_due_date TEXT,
  cheque_status TEXT,
  notes TEXT,
  created_at TEXT DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS settlements (
  id INTEGER PRIMARY KEY,
  from_partner_id INTEGER NOT NULL REFERENCES partners(id),
  to_partner_id INTEGER NOT NULL REFERENCES partners(id),
  amount INTEGER NOT NULL,
  date TEXT NOT NULL,
  notes TEXT,
  created_at TEXT DEFAULT CURRENT_TIMESTAMP
);
`);

// migration: session version (bumped on password change / sign out everywhere)
if (!db.prepare('PRAGMA table_info(users)').all().some((c) => c.name === 'session_version')) {
  db.exec('ALTER TABLE users ADD COLUMN session_version INTEGER NOT NULL DEFAULT 0');
}

// migration: settlements recorded together with a received payment
if (!db.prepare('PRAGMA table_info(settlements)').all().some((c) => c.name === 'payment_id')) {
  db.exec('ALTER TABLE settlements ADD COLUMN payment_id INTEGER REFERENCES payments(id) ON DELETE CASCADE');
}

// migration: a stopped contract remembers up to which day its work is still billed
if (!db.prepare('PRAGMA table_info(contracts)').all().some((c) => c.name === 'bill_until')) {
  db.exec('ALTER TABLE contracts ADD COLUMN bill_until TEXT');
}

export function getSetting(key, fallback = null) {
  const row = db.prepare('SELECT value FROM settings WHERE key = ?').get(key);
  return row ? row.value : fallback;
}
export function setSetting(key, value) {
  db.prepare('INSERT INTO settings(key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value').run(key, String(value));
}

if (!getSetting('secret')) setSetting('secret', crypto.randomBytes(32).toString('hex'));
if (!getSetting('business_name')) setSetting('business_name', 'FinanceFly');
if (!getSetting('currency')) setSetting('currency', 'تومان');

// Make sure there is always a "self" partner (the owner of the app)
if (!db.prepare('SELECT id FROM partners WHERE is_self = 1').get()) {
  db.prepare("INSERT INTO partners(name, is_self, color) VALUES ('خودم', 1, '#3b4a78')").run();
}
// the owner's colour follows the theme (indigo, then green, now navy) unless it was changed by hand
db.prepare("UPDATE partners SET color = '#3b4a78' WHERE is_self = 1 AND lower(color) IN ('#6366f1', '#00463c')").run();

export function selfPartnerId() {
  return db.prepare('SELECT id FROM partners WHERE is_self = 1').get().id;
}

export function nextNumber(kind) {
  const key = `seq_${kind}`;
  const n = Number(getSetting(key, '0')) + 1;
  setSetting(key, n);
  const prefix = { sale: 'S', purchase: 'P', service: 'C', quote: 'PF' }[kind];
  return `${prefix}-${String(n).padStart(4, '0')}`;
}

export function tx(fn) {
  db.exec('BEGIN');
  try {
    const r = fn();
    db.exec('COMMIT');
    return r;
  } catch (e) {
    db.exec('ROLLBACK');
    throw e;
  }
}
