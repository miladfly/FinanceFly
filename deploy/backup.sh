#!/bin/bash
# Daily database backup for FinanceFly running in Docker.
# Makes a consistent copy (SQLite "VACUUM INTO", safe while the app runs) into data/backups
# and keeps the last 14 days. Installed as a daily job by deploy/harden.sh.
set -euo pipefail
CONTAINER="${FF_CONTAINER:-$(docker ps --format '{{.Names}}' | grep -E 'financefly-financefly|financefly_financefly' | head -n1)}"
KEEP_DAYS="${FF_KEEP_DAYS:-14}"
if [ -z "$CONTAINER" ]; then echo "FinanceFly container not found" >&2; exit 1; fi
STAMP="$(date +%F-%H%M)"
docker exec -u node "$CONTAINER" node --disable-warning=ExperimentalWarning -e "
  const { DatabaseSync } = require('node:sqlite');
  const fs = require('node:fs');
  const dir = (process.env.DATA_DIR || '/app/data') + '/backups';
  fs.mkdirSync(dir, { recursive: true });
  const db = new DatabaseSync((process.env.DATA_DIR || '/app/data') + '/financefly.db');
  db.exec(\"VACUUM INTO '\" + dir + '/financefly-$STAMP.db' + \"'\");
  for (const f of fs.readdirSync(dir)) {
    const p = dir + '/' + f;
    if (/^financefly-.*\.db$/.test(f) && Date.now() - fs.statSync(p).mtimeMs > $KEEP_DAYS * 864e5) fs.unlinkSync(p);
  }
  console.log('backup ok: ' + dir + '/financefly-$STAMP.db');
"
