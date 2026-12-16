# Inventory

What runs on the box, how it is reached, and whether it is backed up.
**Access**: `public` = Cloudflare Tunnel to a 127.0.0.1 bind · `LAN+TS` = home Wi-Fi and Tailscale · `TS` = Tailscale only.

| Service | What | Access | Backup | Watched by |
|---|---|---|---|---|
| Cloudflare Tunnel | Public ingress, no open ports | outbound only | config in `/etc` | Netdata |
| Homepage | Dashboard with health dots | LAN+TS | volume | itself |
| Netdata | Real-time metrics, disk alerts | LAN+TS | volume | container-watch |
| Portainer | Container management | LAN+TS | volume | Homepage |
| Cockpit | Host administration | LAN+TS | `/etc` | Homepage |
| Wazuh | SIEM, agent on the host | TS | config only (indexer rebuilt) | Homepage |
| Jellyfin | Media server | LAN+TS | volume (media read-only) | Homepage |
| Photos | Family photo storage (own app) | public | `/data/uploads` | Homepage |
| ECOToken API | NestJS + Postgres backend for a public dApp, updated by its own timer (not in this repo) | public | `pg_dump` + volume | healthcheck, Homepage |
| [yt-jam](https://github.com/alva-p/yt-jam) | Shared listening rooms, image from GHCR | public | stateless | healthcheck, image-deploy |
| [findings-crm](https://github.com/alva-p/findings-crm) | Findings tracker, image from GHCR | LAN+TS | browser storage | healthcheck, image-deploy |
| [deals-watch](https://github.com/alva-p/deals-watch) | Price watcher, image from GHCR | LAN+TS | `./data` | healthcheck, image-deploy |
| Security tooling | Local-LLM audit assistant | LAN+TS | volumes | Homepage |
| Personal apps | Finance, habits, TV dashboard | LAN+TS | volumes | Homepage |
| Bots | Discord and Telegram bots | outbound only | volumes | restart policy |
| Camera NVR | 24/7 recording from an old phone | TS | clips on `/data` | Homepage |

Host timers: `weekly-backup.timer` (Sun 03:00), `image-deploy@<app>.timer` (every 5 min), `image-scan.timer` (daily 05:30), `restore-test.timer` (Mon 08:00), `port-watch.timer` (every 10 min), `container-watch.timer` (every 5 min), `backup-check.timer` (daily 09:00), `security-updates.timer` (Mon 09:05), `boot-alert.service` (every boot), ECOToken's own update timer (every 5 min), unattended-upgrades (daily).
