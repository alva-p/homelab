# Wazuh (SIEM)

Upstream [single-node deployment](https://github.com/wazuh/wazuh-docker/tree/v4.14.11/single-node), version 4.14.11, not vendored here.
Local changes on top of upstream:

- The dashboard publishes on the Tailscale IP only (`${TS_IP}:443:5601`). It is the one admin UI that is not on the LAN.
- The manager's agent port (1514) binds to `127.0.0.1`: the only agent is the host itself (`wazuh-agent` package).
- A `wazuh-stack.service` unit starts the stack after `docker.service` **and** `tailscaled.service`, because a port bound to a Tailscale IP fails if that IP does not exist yet.
- The indexer is the heaviest container on the box (~2-3 GB RAM). Its data is excluded from the weekly backup on purpose: alerts are rebuilt, not restored.

## Alerts to Discord

[`integration/`](integration/) holds a custom integration that posts alerts as Discord embeds.

- **What it sends:** level 10 or more, plus SATA disk failure (rule 5138) and new user (rule 5902), with at most one message per rule and agent every 30 min.
- **Install it:**
  1. Copy `custom-discord.py` into the `wazuh_integrations` volume, next to a copy of the stock `slack` wrapper named `custom-discord` (root:wazuh, 750).
  2. Paste [`ossec-integration.xml`](integration/ossec-integration.xml) into `wazuh_manager.conf`.
- **Watch out:** the image copies `wazuh_manager.conf` into `/var/ossec/etc/ossec.conf` only on first start. After editing it, copy it by hand and run `wazuh-control restart` inside the manager.
- **Test:** `python3 integration/test-custom-discord.py` runs it against a local HTTP listener.
