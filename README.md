# homelab

[![ci](https://github.com/alva-p/homelab/actions/workflows/ci.yml/badge.svg)](https://github.com/alva-p/homelab/actions/workflows/ci.yml)
[![trivy](https://github.com/alva-p/homelab/actions/workflows/trivy.yml/badge.svg)](https://github.com/alva-p/homelab/actions/workflows/trivy.yml)

A single home server, run with the habits of a production environment: nothing exposed by accident, pinned images that are scanned every day, deploys that roll back, and backups on a timer.

Write-up of how its safety nets were tested (and the alert that had never fired): [The alert that never fired](https://www.alvaropineda.xyz/blog/en/homelab-alertas) · [en español](https://www.alvaropineda.xyz/blog/es/homelab-alertas).

This repo is a **sanitized reference** of the live box: same layout and patterns, with placeholders for IPs, domains and secrets (see [What differs from the live box](#what-differs-from-the-live-box)).

## The box

One machine (Ryzen 5 2400G, Radeon R7 360, 14 GB RAM, 240 GB SSD + 1 TB HDD, Ubuntu 24.04 LTS) running about 30 containers ([INVENTORY.md](INVENTORY.md)).

![Homelab network and services](docs/homelab.svg)

The diagram is generated from [`docs/diagram/homelab.toml`](docs/diagram/homelab.toml): add a service there and run `python3 docs/diagram/render.py`.

## Rules the box follows

- **No inbound ports on the router.** Public traffic arrives through a Cloudflare Tunnel, and only to the hostnames listed in its config.
- **Public apps bind to `127.0.0.1`**, so the tunnel is the only way to reach them.
- **Private apps bind to the LAN IP and the Tailscale IP, never `0.0.0.0`**: same URL at home and away, invisible to anything else. One exception: Homepage runs on the host network to health-check loopback-only apps, so it listens on every interface (`HOMEPAGE_ALLOWED_HOSTS` only rejects other hostnames; it is not a firewall).
- **Secrets live in untracked `.env` files.** Each stack commits a `.env.example`, and CI fails if it misses a variable the stack requires.
- **Every image tag is pinned.** Dependabot proposes upgrades as PRs; nothing changes because `latest` moved.
- **Docker logs are capped** (`host/docker/daemon.json`), so a chatty container cannot fill the disk.

## Pipelines

| Pipeline | Where | When | What it does |
|---|---|---|---|
| [`ci`](.github/workflows/ci.yml) | GitHub Actions | every push / PR | runs the alert tests ([`test-alerts.sh`](host/scripts/test-alerts.sh)), the deploy/rollback end-to-end test ([`test-image-deploy.sh`](host/scripts/test-image-deploy.sh)) and calls [alva-p/pipelines](https://github.com/alva-p/pipelines): shellcheck, every compose file parsed with its `.env.example`, gitleaks over the history, CodeQL on the workflows |
| [`trivy`](.github/workflows/trivy.yml) | GitHub Actions | daily + when a stack changes | scans every image declared in `services/`, writes the report to the run summary, notifies Discord when something fixable shows up |
| [Dependabot](.github/dependabot.yml) | GitHub | weekly | PRs for new image tags and action versions; each PR goes through `ci` and `trivy`. Patch bumps merge themselves once `ci` passes ([dependabot-auto-merge](https://github.com/alva-p/pipelines/blob/main/.github/workflows/dependabot-auto-merge.yml)); minor and major wait for a human |
| [`image-deploy@`](host/scripts/image-deploy.sh) | host, systemd timer | every 5 min | pulls `:main` of each app from GHCR (built and Trivy-scanned by its own CI) and rebuilds services with a `build:` section (images patched on the host); recreates, waits for healthchecks, **rolls back** to the previous image and alerts Discord if they fail. End-to-end test: [`test-image-deploy.sh`](host/scripts/test-image-deploy.sh) |
| [`image-scan`](host/scripts/image-scan.sh) | host, systemd timer | daily 05:30 | Trivy over every image a running container uses, including ones built on the host. Discord gets only what got worse since yesterday, plus the full table on Mondays, so the daily message is never the same wall |
| [`weekly-backup`](host/scripts/weekly-backup.sh) | host, systemd timer | Sundays 03:00 | rsync snapshots with hardlinks (9 weeks), `pg_dump` for Postgres |
| [`restore-test`](host/scripts/restore-test.sh) | host, systemd timer | Mondays 08:00 | checks the newest snapshot finished and is under 8 days old, restores a random sample of files and compares them with the originals, then loads the Postgres dump into a throwaway container ([`pg-restore-test`](host/scripts/pg-restore-test.sh)) and prints how long it took. A backup nobody restored is a hope, not a backup |
| [`notify-failure@`](host/scripts/notify-failure.sh) | host, `OnFailure=` | when any of these units fails | posts the unit and the log of its failed run to Discord (red embed), at most once an hour per unit. A failed backup or deploy is never silent |

### What else reaches Discord

Each check is a small script that posts through [`discord-notify`](host/scripts/discord-notify.sh), an embed coloured by urgency. All of them are tested with fake `docker`, `ss`, `curl`, `apt` and `journalctl` in [`test-alerts.sh`](host/scripts/test-alerts.sh), so the test never scans or posts anything.

| Check | Runs | Alerts when |
|---|---|---|
| [`ssh-login-alert`](host/scripts/ssh-login-alert.sh) | PAM, every SSH login ([line](host/config/pam-sshd.conf)) | a login succeeds from an IP that is not the LAN, Tailscale or Docker. Never blocks the login |
| [`port-watch`](host/scripts/port-watch.sh) | every 10 min | a new port listens outside loopback; each port alerts once |
| [`container-watch`](host/scripts/container-watch.sh) | every 5 min | a container turns unhealthy, restarts, or loops; and when it recovers |
| [`backup-check`](host/scripts/backup-check.sh) | daily 09:00 | the newest backup is stale, under half the size of the previous one, or `/data` is not mounted. A backup can "succeed" and be empty |
| [`boot-alert`](host/scripts/boot-alert.sh) | every boot | always; says whether the previous shutdown was clean or a power cut / hang |
| [`security-updates`](host/scripts/security-updates.sh) | Mondays 09:05 | packages are pending (security ones counted) or a reboot is needed to load a fix |
| [`smart-alert`](host/scripts/smart-alert.sh) | smartd ([line](host/config/smartd.conf)) | a disk reports SMART errors |
| [Wazuh](services/wazuh/integration/) | every alert | level 10+, SATA disk failure (5138) or new user (5902); one message per rule every 30 min |
| [Netdata](services/monitoring/netdata/health_alarm_notify.conf.example) | every alarm | an alarm turns CRITICAL |


Every alert reaches Discord as an embed coloured by urgency. Examples of each one: [docs/alerts](docs/alerts/).

[![Trivy weekly alert on Discord](docs/alerts/trivy-weekly.png)](docs/alerts/)

Already have your own units? Add the alert without touching them, as a drop-in (the live box does it this way):

```bash
sudo mkdir -p /etc/systemd/system/weekly-backup.service.d
printf '[Unit]\nOnFailure=notify-failure@%%n.service\n' | sudo tee /etc/systemd/system/weekly-backup.service.d/notify-failure.conf
sudo systemctl daemon-reload
```

An alert you never fired is not an alert (the live box had its webhook commented out, and nobody knew until this test). Test it end to end with a unit that fails on purpose:

```bash
sudo systemd-run --unit=test-alert -p OnFailure=notify-failure@test-alert.service.service sh -c 'echo test; exit 1'
sudo systemctl reset-failed test-alert   # after the message arrives
```

The webhook goes in `/etc/homelab/alerts.env` ([example](host/alerts.env.example)).

Why deploys are pull-based: a self-hosted runner on a public repo would run code from anyone's pull request on the home server, and push-based deploys need SSH keys or a VPN key in CI. Polling needs neither.

## Install on the host

```bash
git pull && sudo host/install.sh yt-jam deals-watch findings-crm   # stacks that get image-deploy@
```

Idempotent: run it after every merge. It copies scripts and units and enables the timers. It never touches
`/etc/homelab/` (secrets and the box's own lists) or a `daemon.json` that differs from the repo, and it never
overwrites a file edited on the box: anything whose content no commit of this repo ever had is skipped and
reported (exit 2), so a fix made live gets moved into the repo instead of lost. `FORCE=1` overrides.
Tested into a scratch root in CI ([`test-install.sh`](host/test-install.sh)).

What gets backed up is per box: [`/etc/homelab/backup.conf`](host/backup.conf.example) lists the directories,
the Docker volumes to skip and the series `backup-check` watches. Each snapshot records where every folder came
from (`.sources`), so `restore-test` compares each file with its real origin. The whole chain is tested in CI
([`test-backup.sh`](host/scripts/test-backup.sh)).

## Layout

```
services/<stack>/compose.yaml   one directory per stack, plus .env.example
services/edge/cloudflared/      tunnel ingress (example)
host/install.sh                 puts scripts, units and daemon.json on the host (idempotent)
host/docker/daemon.json         log limits
host/scripts/                   image-deploy, image-scan, weekly-backup, restore-test, notify-failure,
                                discord-notify and the Discord checks, with their tests
host/systemd/                   their timers
host/config/                    the PAM and smartd lines that call the alert scripts
host/alerts.env.example         Discord webhook and mentions for every alert
host/backup.conf.example        what this box backs up, and what backup-check watches
services/wazuh/integration/     Wazuh -> Discord integration
docs/alerts/                    what every alert looks like on Discord (render.py)
.github/                        ci, trivy, dependabot
docs/diagram/                   homelab.toml + render.py -> docs/homelab.svg
```

## What differs from the live box

- IPs, domains, tunnel ID and secrets are placeholders.
- The backup list (`/etc/homelab/backup.conf`) names personal apps, so only its [example](host/backup.conf.example) is here.
- Stacks installed through CasaOS (Netdata, Portainer) are shown without CasaOS metadata, with ports tightened to what is actually used.
- Backups stay on the box by choice (no off-site copy). They cover deletions and bad updates; `/data/uploads` shares the data disk with its snapshots, so a dead disk takes both.
- ECOToken is updated by its own timer on the live box, outside this repo.
- Personal apps (finance, habits, bots) appear in the inventory only. Wazuh is upstream and only documented.

## Roadmap

- [x] Weekly automated restore test of the latest snapshot
- [x] Timer failures (`OnFailure=`) to Discord
- [x] Netdata alerts to the same Discord channel
- [x] Security and anomaly checks to Discord (SSH logins, new ports, containers, backups, SMART, Wazuh)
- [ ] Second local disk for backups (today they share the data disk)
- [x] Weekly restore test of the Postgres dump into a throwaway container
- [ ] Drift check: alert when a running container no longer matches its compose file
