# Wazuh (SIEM)

Upstream [single-node deployment](https://github.com/wazuh/wazuh-docker/tree/v4.14.10/single-node), version 4.14.10, not vendored here.
Local changes on top of upstream:

- The dashboard publishes on the Tailscale IP only (`${TS_IP}:443:5601`). It is the one admin UI that is not on the LAN.
- The manager's agent port (1514) binds to `127.0.0.1`: the only agent is the host itself (`wazuh-agent` package).
- A `wazuh-stack.service` unit starts the stack after `docker.service` **and** `tailscaled.service`, because a port bound to a Tailscale IP fails if that IP does not exist yet.
- The indexer is the heaviest container on the box (~2-3 GB RAM). Its data is excluded from the weekly backup on purpose: alerts are rebuilt, not restored.
