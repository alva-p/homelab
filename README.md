# homelab

[![ci](https://github.com/alva-p/homelab/actions/workflows/ci.yml/badge.svg)](https://github.com/alva-p/homelab/actions/workflows/ci.yml)
[![trivy](https://github.com/alva-p/homelab/actions/workflows/trivy.yml/badge.svg)](https://github.com/alva-p/homelab/actions/workflows/trivy.yml)

A single home server, run with the habits of a production environment: nothing exposed by accident, pinned images that are scanned every day, deploys that roll back, and backups on a timer.

Write-up of how its safety nets were tested (and the alert that had never fired): [The alert that never fired](https://www.alvaropineda.xyz/blog/en/homelab-alertas) · [en español](https://www.alvaropineda.xyz/blog/es/homelab-alertas).

This repo is a **sanitized reference** of the live box: same layout and patterns, with placeholders for IPs, domains and secrets (see [What differs from the live box](#what-differs-from-the-live-box)).

## The box

One machine (Ryzen 5 2400G, 14 GB RAM, 240 GB SSD + 1 TB HDD, Ubuntu 24.04 LTS) running about 30 containers ([INVENTORY.md](INVENTORY.md)).

![Homelab network and services](docs/homelab.svg)

The diagram is generated from [`docs/diagram/homelab.toml`](docs/diagram/homelab.toml): add a service there and run `python3 docs/diagram/render.py`.

## Rules the box follows

- **No inbound ports on the router.** Public traffic arrives through a Cloudflare Tunnel, and only to the hostnames listed in its config.
- **Public apps bind to `127.0.0.1`**, so the tunnel is the only way to reach them.
- **Private apps bind to the LAN IP and the Tailscale IP, never `0.0.0.0`**: same URL at home and away, invisible to anything else.
- **Secrets live in untracked `.env` files.** Each stack commits a `.env.example`, and CI fails if it misses a variable the stack requires.
- **Every image tag is pinned.** Dependabot proposes upgrades as PRs; nothing changes because `latest` moved.
- **Docker logs are capped** (`host/docker/daemon.json`), so a chatty container cannot fill the disk.

## Pipelines

| Pipeline | Where | When | What it does |
|---|---|---|---|
| [`ci`](.github/workflows/ci.yml) | GitHub Actions | every push / PR | calls [alva-p/pipelines](https://github.com/alva-p/pipelines): shellcheck, every compose file parsed with its `.env.example`, gitleaks over the history, CodeQL on the workflows |
| [`trivy`](.github/workflows/trivy.yml) | GitHub Actions | daily + when a stack changes | scans every image declared in `services/`, writes the report to the run summary, notifies Discord when something fixable shows up |
| [Dependabot](.github/dependabot.yml) | GitHub | weekly | PRs for new image tags and action versions; each PR goes through `ci` and `trivy` |
| [`image-deploy@`](host/scripts/image-deploy.sh) | host, systemd timer | every 5 min | pulls `:main` of each app from GHCR (built and Trivy-scanned by its own CI); recreates, waits for healthchecks, **rolls back** to the previous image and alerts Discord if they fail. End-to-end test: [`test-image-deploy.sh`](host/scripts/test-image-deploy.sh) |
| [`image-scan`](host/scripts/image-scan.sh) | host, systemd timer | daily 05:30 | Trivy over every image a running container uses, including ones built on the host; fixable HIGH/CRITICAL to Discord |
| [`weekly-backup`](host/scripts/weekly-backup.sh) | host, systemd timer | Sundays 03:00 | rsync snapshots with hardlinks (9 weeks), `pg_dump` for Postgres |
| [`restore-test`](host/scripts/restore-test.sh) | host, systemd timer | Mondays 08:00 | checks the newest snapshot finished and is under 8 days old, restores a random sample of files and compares them with the originals. A backup nobody restored is a hope, not a backup |
| [`notify-failure@`](host/scripts/notify-failure.sh) | host, `OnFailure=` | when backup, image-deploy or image-scan fails | posts the unit and the log of its failed run to Discord, at most once an hour per unit. A failed backup or deploy is never silent |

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

## Layout

```
services/<stack>/compose.yaml   one directory per stack, plus .env.example
services/edge/cloudflared/      tunnel ingress (example)
host/docker/daemon.json         log limits
host/scripts/                   image-deploy, image-scan, weekly-backup, restore-test, notify-failure
host/systemd/                   their timers
host/alerts.env.example         Discord webhook for every alert
.github/                        ci, trivy, dependabot
docs/diagram/                   homelab.toml + render.py -> docs/homelab.svg
```

## What differs from the live box

- IPs, domains, tunnel ID and secrets are placeholders.
- Stacks installed through CasaOS (Netdata, Portainer) are shown without CasaOS metadata, with ports tightened to what is actually used.
- Backups stay on the box by choice (no off-site copy). They cover deletions and bad updates; `/data/uploads` shares the data disk with its snapshots, so a dead disk takes both.
- ECOToken is updated by its own timer on the live box, outside this repo.
- Personal apps (finance, habits, bots) appear in the inventory only. Wazuh is upstream and only documented.

## Roadmap

- [x] Weekly automated restore test of the latest snapshot
- [x] Timer failures (`OnFailure=`) to Discord
- [ ] Netdata alerts to the same Discord channel
- [ ] Drift check: alert when a running container no longer matches its compose file
