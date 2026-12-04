# Inventory

What runs on the box, how it is reached, and whether it is backed up.
**Access**: `public` = Cloudflare Tunnel to a 127.0.0.1 bind · `LAN+TS` = home Wi-Fi and Tailscale · `TS` = Tailscale only.

| Service | What | Access | Backup | Watched by |
|---|---|---|---|---|
| Cloudflare Tunnel | Public ingress, no open ports | outbound only | config in `/etc` | Netdata |
| Homepage | Dashboard with health dots | LAN+TS | volume | itself |
| Netdata | Real-time metrics, disk alerts | LAN+TS | volume | — |
| Portainer | Container management | LAN+TS | volume | Homepage |
| Cockpit | Host administration | LAN+TS | `/etc` | Homepage |
| Wazuh | SIEM, agent on the host | TS | config only (indexer rebuilt) | Homepage |
| Jellyfin | Media server | LAN+TS | volume (media read-only) | Homepage |
| Photos | Family photo storage (own app) | public | `/data/uploads` | Homepage |
| ECOToken API | NestJS + Postgres backend for a public dApp, pull-deployed | public | `pg_dump` + volume | healthcheck, Homepage |
| Music rooms | Shared listening rooms (own app) | public | stateless | Homepage |
| Security tooling | Findings tracker, local-LLM audit assistant | LAN+TS | volumes | Homepage |
| Personal apps | Finance, habits, TV dashboard, deals watcher | LAN+TS | volumes | Homepage |
| Bots | Discord and Telegram bots | outbound only | volumes | restart policy |
| Camera NVR | 24/7 recording from an old phone | TS | clips on `/data` | Homepage |

Host timers: `weekly-backup.timer` (Sun 03:00), `pull-deploy@ecotoken.timer` (every 5 min), unattended-upgrades (daily).
