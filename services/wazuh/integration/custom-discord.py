#!/usr/bin/env python3
# Wazuh integration: posts an alert to Discord as an embed. Wazuh calls it as
#   custom-discord <alert.json> <api_key> <hook_url>
# api_key carries the Discord user IDs to ping, comma-separated (an XML file can't hold "<@id>" cleanly).
# Installed in the manager's integrations volume, next to "custom-discord" (a copy of the stock slack wrapper).
import json, os, sys, time, urllib.request

alert = json.load(open(sys.argv[1]))
ids, hook = sys.argv[2], sys.argv[3]
rule, agent = alert.get("rule", {}), alert.get("agent", {})

# A brute force fires the same rule dozens of times a minute: one message per rule and agent every 30 min.
stamp = f"/tmp/custom-discord-{rule.get('id')}-{agent.get('id')}"
if os.path.exists(stamp) and time.time() - os.path.getmtime(stamp) < 1800:
    sys.exit(0)
open(stamp, "w").close()

level = int(rule.get("level", 0))
ts = alert.get("timestamp", "")
if len(ts) > 5 and ts[-5] in "+-":  # 2026-12-13T14:16:33.137+0000 -> +00:00, Discord wants ISO 8601
    ts = ts[:-2] + ":" + ts[-2:]
src = alert.get("data", {}).get("srcip")
log = alert.get("full_log", "")[:1500].replace("```", "'''")
fields = [{"name": "Agente", "value": agent.get("name", "?"), "inline": True},
          {"name": "Regla", "value": f"{rule.get('id')} (nivel {level})", "inline": True}]
if src:
    fields.append({"name": "IP origen", "value": src, "inline": True})
if rule.get("groups"):
    fields.append({"name": "Grupos", "value": ", ".join(rule["groups"])[:1000]})
embed = {"title": f"🚨 Wazuh: {rule.get('description', '?')}"[:256],
         "description": f"```\n{log}\n```" if log else "",
         "color": 15158332 if level >= 12 else 15105570,
         "fields": fields, "footer": {"text": "Wazuh, se repite como máximo cada 30 min"}}
if ts:
    embed["timestamp"] = ts
body = {"content": " ".join(f"<@{i.strip()}>" for i in ids.split(",") if i.strip()), "embeds": [embed]}
req = urllib.request.Request(hook, data=json.dumps(body).encode(), method="POST",
                             headers={"Content-Type": "application/json", "User-Agent": "homelab-wazuh"})
urllib.request.urlopen(req, timeout=10)
