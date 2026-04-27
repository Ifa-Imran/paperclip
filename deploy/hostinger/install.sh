#!/usr/bin/env bash
#
# Paperclip + Hermes + Kimi bootstrap for Hostinger KVM 4 (Ubuntu 25.10).
# Idempotent: safe to re-run.
#
# Prerequisite:  /etc/paperclip/env exists with KIMI_API_KEY and PG_PASSWORD set.
#
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE=/etc/paperclip/env

if [[ ! -f "$ENV_FILE" ]]; then
  echo "FATAL: $ENV_FILE missing. Copy config/env.example there and fill the secrets first." >&2
  exit 1
fi

# shellcheck disable=SC1090
source "$ENV_FILE"

: "${KIMI_API_KEY:?KIMI_API_KEY must be set in $ENV_FILE}"
: "${PG_PASSWORD:?PG_PASSWORD must be set in $ENV_FILE}"

PAPERCLIP_FORK="${PAPERCLIP_FORK:-https://github.com/Ifa-Imran/paperclip.git}"
PAPERCLIP_BRANCH="${PAPERCLIP_BRANCH:-deploy/hostinger-kairodao}"

log() { printf '\n\033[1;36m[bootstrap]\033[0m %s\n' "$*"; }

### 1. System packages ########################################################
log "apt update + base packages"
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get -y install \
  ufw git curl ca-certificates build-essential python3-venv \
  postgresql-16 postgresql-contrib

### 2. Node.js 22 LTS #########################################################
if ! command -v node >/dev/null || [[ "$(node -v)" != v22* ]]; then
  log "Installing Node.js 22 LTS"
  curl -fsSL https://deb.nodesource.com/setup_22.x | bash -
  apt-get -y install nodejs
fi

### 3. UFW (host-level) — complements Hostinger firewall group ###############
log "UFW rules"
ufw allow 22/tcp   >/dev/null
ufw allow 3000/tcp >/dev/null
# 8787 stays localhost-only by default; uncomment to expose Hermes API:
# ufw allow 8787/tcp >/dev/null
yes | ufw enable >/dev/null || true

### 4. Dedicated paperclip system user #######################################
if ! id paperclip >/dev/null 2>&1; then
  log "Creating 'paperclip' system user"
  useradd --system --create-home --home-dir /var/lib/paperclip --shell /usr/sbin/nologin paperclip
fi

### 5. PostgreSQL role + database ############################################
log "Postgres role + db"
sudo -u postgres psql -v ON_ERROR_STOP=1 <<SQL
DO \$\$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='paperclip') THEN
    CREATE ROLE paperclip WITH LOGIN PASSWORD '${PG_PASSWORD}';
  ELSE
    ALTER ROLE paperclip WITH PASSWORD '${PG_PASSWORD}';
  END IF;
END \$\$;
SQL
if ! sudo -u postgres psql -tAc "SELECT 1 FROM pg_database WHERE datname='paperclip'" | grep -q 1; then
  sudo -u postgres createdb -O paperclip paperclip
fi

### 6. Clone / update Paperclip fork #########################################
if [[ ! -d /opt/paperclip/.git ]]; then
  log "Cloning Paperclip fork @ $PAPERCLIP_BRANCH"
  git clone -b "$PAPERCLIP_BRANCH" "$PAPERCLIP_FORK" /opt/paperclip
else
  log "Updating Paperclip checkout"
  git -C /opt/paperclip fetch origin
  git -C /opt/paperclip checkout "$PAPERCLIP_BRANCH"
  git -C /opt/paperclip pull --ff-only
fi
chown -R paperclip:paperclip /opt/paperclip

log "Paperclip install + build"
sudo -u paperclip -H bash -c "cd /opt/paperclip && npm ci && npm run build"

### 7. Hermes Agent ##########################################################
if ! command -v hermes >/dev/null; then
  log "Installing Hermes Agent"
  curl -fsSL https://hermes.nousresearch.com/install.sh | sh
fi

### 8. Hermes config #########################################################
log "Writing /var/lib/paperclip/.hermes/config.toml"
install -d -o paperclip -g paperclip -m 0700 /var/lib/paperclip/.hermes
install -o paperclip -g paperclip -m 0600 \
  "$HERE/config/hermes.config.toml" \
  /var/lib/paperclip/.hermes/config.toml

install -d -o paperclip -g paperclip /var/lib/hermes/sessions

### 9. Hermes Paperclip adapter (global npm) #################################
log "npm i -g @nousresearch/hermes-paperclip-adapter"
npm i -g @nousresearch/hermes-paperclip-adapter

### 10. systemd units ########################################################
log "Installing systemd units"
install -m 0644 "$HERE/systemd/paperclip.service" /etc/systemd/system/paperclip.service
install -m 0644 "$HERE/systemd/hermes.service"    /etc/systemd/system/hermes.service
systemctl daemon-reload

log "DONE. Next steps:"
cat <<EOF

  1. One-time onboarding:
       cd /opt/paperclip && sudo -u paperclip npx paperclip onboard

  2. Start services:
       systemctl enable --now paperclip hermes
       journalctl -u paperclip -u hermes -f

  3. Browse: http://148.230.66.58:3000
EOF
