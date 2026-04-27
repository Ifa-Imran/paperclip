# Paperclip + Hermes + Kimi — Hostinger KVM 4 Deploy

One-shot deployment artifacts for the VPS at `148.230.66.58` (hostname `kairodao.com`, Ubuntu 25.10, KVM 4).

## What this deploys

| Component | Source | Install path | Port |
|---|---|---|---|
| PostgreSQL 16 | apt | system | 5432 (localhost only) |
| Paperclip | `Ifa-Imran/paperclip` @ `deploy/hostinger-kairodao` | `/opt/paperclip` | 3000 (public) |
| Hermes Agent | `hermes.nousresearch.com/install.sh` | `/usr/local/bin/hermes` | 8787 (localhost only by default) |
| Hermes Paperclip Adapter | `@nousresearch/hermes-paperclip-adapter` (npm -g) | `/usr/lib/node_modules/...` | — |

LLM backend: **Moonshot Kimi** over OpenAI-compatible API (`https://api.moonshot.ai/v1`, model `kimi-k2-0711-preview`).

## Pinned upstream commits

Forks and branches (branched `2026-04-27`):

- `https://github.com/Ifa-Imran/hermes-agent` @ `deploy/hostinger-kairodao` (parent SHA `ee1a07f9e99f4046e35f66998d876b1747f32c97`)
- `https://github.com/Ifa-Imran/hermes-paperclip-adapter` @ `deploy/hostinger-kairodao` (parent SHA `937ea71a34f5efcaa3834b11fdd08cfc1c99cb2c`)
- `https://github.com/Ifa-Imran/paperclip` @ `deploy/hostinger-kairodao` (parent SHA `d2cbe2cb238deb685765942b93e67c9b1e835223`)

## How to deploy

### 1. Upload this folder to the VPS

From your local machine:

```powershell
# From e:\Github
scp -r .\deploy-hostinger-kairodao root@148.230.66.58:/root/
```

### 2. Populate the secrets file

SSH in and create `/etc/paperclip/env` with real values (Kimi key, Postgres password):

```bash
ssh root@148.230.66.58
mkdir -p /etc/paperclip
cp /root/deploy-hostinger-kairodao/config/env.example /etc/paperclip/env
chmod 600 /etc/paperclip/env
nano /etc/paperclip/env       # fill KIMI_API_KEY and PG_PASSWORD
```

### 3. Run the bootstrap

```bash
bash /root/deploy-hostinger-kairodao/install.sh
```

The script is **idempotent** — re-running it only applies deltas.

### 4. Onboard Paperclip (one-time, interactive)

```bash
cd /opt/paperclip
sudo -u paperclip npx paperclip onboard
```

Create your admin account and seed the first company.

### 5. Start services

```bash
systemctl enable --now paperclip hermes
journalctl -u paperclip -u hermes -f
```

### 6. Configure the Hermes agent in the Paperclip UI

Browse to `http://148.230.66.58:3000`, then:

1. Sign in with the onboarding admin.
2. **Agents** → `+` → **Advanced Agent**.
3. Fill:
   - Name: `hermes-kimi`
   - Type: `hermes`
   - Command: `/usr/local/bin/hermes`
   - Approval: `manual`
4. Save. Assign it a test issue (e.g. "write a one-page landing for Kimi K2 and save it to `/home/paperclip/research/`").

## Tyr / security notes

- Hermes approval mode is `manual` — every tool call in the Paperclip-assigned task needs explicit approval in the Hermes session log (or via the Paperclip UI if your adapter version supports passthrough approvals).
- `tyr.enabled = true` keeps Hermes's built-in sandbox on. Do **not** set `YOLO` or `off` on a public IP.
- Kimi API key is stored in `/etc/paperclip/env` with `chmod 600`, loaded by systemd via `EnvironmentFile=`.

## Rollback

A VPS snapshot was taken before first deploy (Hostinger MCP, 2026-04-27). To restore:

```
Hostinger MCP → VPS_restoreSnapshotV1 { virtualMachineId: 1558058, snapshotId: 91172354 }
```
