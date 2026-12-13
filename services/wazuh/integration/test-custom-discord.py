#!/usr/bin/env python3
# Checks custom-discord.py against a local HTTP listener: payload shape, mentions, timestamp, dedupe.
#   EXAMPLES_DIR=<dir> also keeps the payload as wazuh.json, for docs/render-ejemplos.py
import http.server, json, os, subprocess, sys, tempfile, threading

script = os.path.join(os.path.dirname(os.path.abspath(__file__)), "custom-discord.py")
got = {}
class H(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        got["body"] = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        got["ua"] = self.headers["User-Agent"]
        self.send_response(204); self.end_headers()
    def log_message(self, *a): pass

srv = http.server.HTTPServer(("127.0.0.1", 0), H)
threading.Thread(target=srv.handle_request).start()
alert = {"timestamp": "2026-12-13T14:16:33.137+0000",
         "rule": {"id": "5712", "level": 10, "description": "sshd: brute force trying to get access to the system. Authentication failed.",
                  "groups": ["syslog", "sshd", "authentication_failures"]},
         "agent": {"id": "001", "name": "homelab"}, "data": {"srcip": "45.155.205.17"},
         "full_log": "Dec 13 11:16:31 homelab sshd[88213]: Connection closed by authenticating user root 45.155.205.17 port 50122 [preauth]"}
stamp = "/tmp/custom-discord-5712-001"
with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False) as f:
    json.dump(alert, f)
try:
    os.path.exists(stamp) and os.remove(stamp)
    subprocess.run([sys.executable, script, f.name, "1,2", f"http://127.0.0.1:{srv.server_port}"], check=True)
    body = got["body"]; e = body["embeds"][0]
    assert body["content"] == "<@1> <@2>", body["content"]
    assert e["timestamp"] == "2026-12-13T14:16:33.137+00:00", e["timestamp"]
    assert e["color"] == 15105570 and got["ua"] == "homelab-wazuh"
    assert {"name": "IP origen", "value": "45.155.205.17", "inline": True} in e["fields"]
    # second alert within 30 min: no request at all (port 1 would refuse and fail the run)
    subprocess.run([sys.executable, script, f.name, "1,2", "http://127.0.0.1:1"], check=True)
    if os.environ.get("EXAMPLES_DIR"):
        json.dump(body, open(os.path.join(os.environ["EXAMPLES_DIR"], "wazuh.json"), "w"), ensure_ascii=False)
finally:
    os.remove(f.name); os.path.exists(stamp) and os.remove(stamp)
print("ok   wazuh integration")
