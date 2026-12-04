# homelab

[![ci](https://github.com/alva-p/homelab/actions/workflows/ci.yml/badge.svg)](https://github.com/alva-p/homelab/actions/workflows/ci.yml)
[![trivy](https://github.com/alva-p/homelab/actions/workflows/trivy.yml/badge.svg)](https://github.com/alva-p/homelab/actions/workflows/trivy.yml)

A single home server, run with the habits of a production environment: nothing exposed by accident, pinned images that are scanned every day, deploys that roll back, and backups on a timer.

This repo is a **sanitized reference** of the live box: same layout and patterns, with placeholders for IPs, domains and secrets (see [What differs from the live box](#what-differs-from-the-live-box)).

## The box

One machine, Ubuntu 24.04 LTS, 14 GB RAM, a 220 GB system SSD and a 1 TB data disk. About 30 containers ([INVENTORY.md](INVENTORY.md)).

```mermaid
flowchart LR
  internet((Internet)) --> cf[Cloudflare edge]
  cf == "tunnel, dialed from inside<br/>only listed hostnames" ==> cfd
  wifi((Home Wi-Fi)) --> priv
  ts((Tailscale devices)) --> priv
  subgraph host [Home server]
    cfd[cloudflared] --> pub[Public apps<br/>bound to 127.0.0.1]
    priv[Private apps<br/>bound to LAN + Tailscale IPs]
    timers[systemd timers<br/>backup · pull-deploy]
  end
  subgraph github [GitHub]
    repo[(this repo)] --> actions[Actions<br/>ci · daily trivy · dependabot]
    apprepo[(app repos)]
  end
  timers -. "git fetch every 5 min<br/>rollback if unhealthy" .-> apprepo
  actions -. findings .-> discord([Discord])
```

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
| [`ci`](.github/workflows/ci.yml) | GitHub Actions | every push / PR | gitleaks over the tree, `docker compose config` on every stack with its `.env.example`, shellcheck on host scripts |
| [`trivy`](.github/workflows/trivy.yml) | GitHub Actions | daily + when a stack changes | scans every image declared in `services/`, writes the report to the run summary, notifies Discord when something fixable shows up |
| [Dependabot](.github/dependabot.yml) | GitHub | weekly | PRs for new image tags and action versions; each PR goes through `ci` and `trivy` |
| [`pull-deploy@`](host/scripts/pull-deploy.sh) | host, systemd timer | every 5 min | `git fetch` on an app repo; on new commits rebuilds, waits for healthchecks and **rolls back** to the previous commit if they fail |
| [`weekly-backup`](host/scripts/weekly-backup.sh) | host, systemd timer | Sundays 03:00 | rsync snapshots with hardlinks (9 weeks), `pg_dump` for Postgres |

Why deploys are pull-based: a self-hosted runner on a public repo would run code from anyone's pull request on the home server, and push-based deploys need SSH keys or a VPN key in CI. Polling needs neither.

## Layout

```
services/<stack>/compose.yaml   one directory per stack, plus .env.example
services/edge/cloudflared/      tunnel ingress (example)
host/docker/daemon.json         log limits
host/scripts/                   pull-deploy, weekly-backup
host/systemd/                   their timers
host/pull-deploy/               one env file per app deployed by pull
.github/                        ci, trivy, dependabot
```

## What differs from the live box

- IPs, domains, tunnel ID and secrets are placeholders.
- Stacks installed through CasaOS (Netdata, Portainer) are shown without CasaOS metadata, with ports tightened to what is actually used.
- Personal apps (finance, habits, bots) appear in the inventory only. Wazuh is upstream and only documented.

## Roadmap

- [ ] Weekly automated restore test of the latest snapshot in a throwaway container
- [ ] Encrypted off-site copy (restic)
- [ ] Netdata and timer failures (`OnFailure=`) to the same Discord channel
- [ ] Drift check: alert when a running container no longer matches its compose file
