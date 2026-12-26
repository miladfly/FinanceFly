#!/bin/bash
# Server hardening for a FinanceFly VPS (Ubuntu / Debian). Safe to run more than once.
#   sudo bash deploy/harden.sh
# - automatic security updates
# - firewall: only SSH, HTTP and HTTPS
# - fail2ban: blocks IPs that keep guessing the SSH password
# - SSH: password login is turned off ONLY if an SSH key is already installed (so you cannot be locked out)
# - daily database backup (deploy/backup.sh), kept 14 days
set -euo pipefail
[ "$(id -u)" = "0" ] || { echo "Run as root: sudo bash deploy/harden.sh"; exit 1; }
HERE="$(cd "$(dirname "$0")" && pwd)"
green() { printf '\033[32m%s\033[0m\n' "$*"; }
yellow() { printf '\033[33m%s\033[0m\n' "$*"; }

green "[1/5] Packages and automatic security updates"
export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -y -q ufw fail2ban unattended-upgrades
cat > /etc/apt/apt.conf.d/20auto-upgrades <<'CONF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
APT::Periodic::AutocleanInterval "7";
CONF
systemctl enable --now unattended-upgrades >/dev/null 2>&1 || true

green "[2/5] Firewall (SSH, 80, 443)"
SSH_PORT="$(sshd -T 2>/dev/null | awk '/^port /{print $2; exit}')"; SSH_PORT="${SSH_PORT:-22}"
ufw allow "${SSH_PORT}/tcp" comment 'ssh' >/dev/null
ufw allow 80/tcp comment 'http' >/dev/null
ufw allow 443/tcp comment 'https' >/dev/null
ufw allow 443/udp comment 'http3' >/dev/null
ufw default deny incoming >/dev/null
ufw default allow outgoing >/dev/null
ufw --force enable >/dev/null
ufw status | sed 's/^/    /'

green "[3/5] fail2ban for SSH"
cat > /etc/fail2ban/jail.d/financefly-sshd.local <<CONF
[sshd]
enabled = true
port = ${SSH_PORT}
backend = systemd
maxretry = 5
findtime = 10m
bantime = 1h
CONF
systemctl enable fail2ban >/dev/null 2>&1 || true
systemctl restart fail2ban

green "[4/5] SSH"
# the 00- file wins over later files such as 50-cloud-init.conf (sshd keeps the first value it reads)
CONF_FILE=/etc/ssh/sshd_config.d/00-financefly-hardening.conf
mkdir -p /etc/ssh/sshd_config.d
if ! grep -qiE '^\s*Include\s+/etc/ssh/sshd_config.d/' /etc/ssh/sshd_config; then
  yellow "    sshd_config does not read sshd_config.d; SSH settings left unchanged"
else
  if [ -s /root/.ssh/authorized_keys ] && grep -qE '^(ssh-|ecdsa-|sk-)' /root/.ssh/authorized_keys; then
    cat > "$CONF_FILE" <<'CONF'
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin prohibit-password
PubkeyAuthentication yes
MaxAuthTries 3
LoginGraceTime 30
X11Forwarding no
CONF
    MSG="password login turned off (SSH key only)"
  else
    cat > "$CONF_FILE" <<'CONF'
MaxAuthTries 3
LoginGraceTime 30
X11Forwarding no
CONF
    MSG="no SSH key found in /root/.ssh/authorized_keys: password login stays ON. Add a key, then run this again."
  fi
  if sshd -t; then
    systemctl reload ssh 2>/dev/null || systemctl reload sshd 2>/dev/null || true
    if [[ "$MSG" == no* ]]; then yellow "    $MSG"; else green "    $MSG"; fi
  else
    rm -f "$CONF_FILE"; yellow "    sshd rejected the settings; nothing changed"
  fi
fi

green "[5/5] Daily database backup (03:30)"
install -m 755 "$HERE/backup.sh" /usr/local/bin/financefly-backup
cat > /etc/cron.d/financefly-backup <<'CONF'
30 3 * * * root /usr/local/bin/financefly-backup >> /var/log/financefly-backup.log 2>&1
CONF
if /usr/local/bin/financefly-backup; then green "    first backup made"; else yellow "    backup failed (is the app running?)"; fi

green "Done."
