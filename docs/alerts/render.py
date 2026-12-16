#!/usr/bin/env python3
# Renders the example alert messages as Discord-style PNGs into docs/alerts/.
# The payloads are the real ones the scripts build: the tests run with EXAMPLES_DIR and keep them.
#   EXAMPLES_OUT=<dir> EXAMPLE_HOST=homelab (optional: other folder, real hostname replaced)
#   python3 docs/alerts/render.py         (needs Chromium: CHROME=<path> or Playwright's, and ImageMagick)
import glob, html, json, os, re, shutil, socket, subprocess, sys, tempfile
from datetime import datetime, timezone

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.environ.get("EXAMPLES_OUT") or os.path.join(ROOT, "docs", "alerts")
BOT = "Captain Hook"
USERS = {"1": "you", "2": "teammate"}  # the tests ping <@1> <@2>
# the tests name the payloads in Spanish, like the messages
NAMES = {"trivy-semanal": "trivy-weekly", "trivy-diario": "trivy-daily", "ssh-externo": "ssh-external-login",
         "puerto-nuevo": "new-port", "contenedor-unhealthy": "container-unhealthy", "contenedor-recuperado": "container-recovered",
         "disco-smart": "disk-smart", "reinicio-inesperado": "unexpected-reboot", "actualizaciones": "updates", "notify-failure": "unit-failed"}
CSS = """
body { margin: 0; background: #313338; font-family: 'gg sans', 'Noto Sans', 'Helvetica Neue', Arial, sans-serif; color: #dbdee1; }
.msg { display: flex; gap: 16px; padding: 16px 20px; width: 680px; }
.avatar { width: 40px; height: 40px; border-radius: 50%; background: #5865f2; flex: none; display: flex; align-items: center; justify-content: center; font-size: 20px; }
.head { display: flex; align-items: center; gap: 6px; }
.name { color: #f2f3f5; font-weight: 600; font-size: 16px; }
.tag { background: #5865f2; color: #fff; font-size: 10px; font-weight: 700; padding: 1px 4px; border-radius: 3px; }
.time { color: #949ba4; font-size: 12px; margin-left: 4px; }
.content { margin: 2px 0 4px; font-size: 16px; }
.mention { background: rgba(88,101,242,.3); color: #c9cdfb; border-radius: 3px; padding: 0 2px; font-weight: 500; }
.embed { background: #2b2d31; border-left: 4px solid; border-radius: 4px; padding: 8px 16px 16px 12px; max-width: 520px; margin-top: 4px; }
.title { color: #f2f3f5; font-weight: 600; font-size: 16px; margin: 8px 0; }
.desc { font-size: 14px; line-height: 1.375; white-space: normal; }
pre { background: #1e1f22; border: 1px solid #1e1f22; border-radius: 4px; padding: 7px; margin: 6px 0; font: 12.5px/1.25 'Consolas', 'DejaVu Sans Mono', monospace; white-space: pre-wrap; word-break: break-all; color: #dbdee1; }
code { background: #1e1f22; border-radius: 3px; padding: 0 3px; font: 12.5px 'Consolas', 'DejaVu Sans Mono', monospace; }
.fields { display: flex; flex-wrap: wrap; gap: 8px 16px; margin-top: 8px; font-size: 14px; }
.field { min-width: 140px; } .field.full { flex-basis: 100%; }
.fname { font-weight: 600; color: #f2f3f5; margin-bottom: 2px; }
.footer { color: #b5bac1; font-size: 12px; margin-top: 8px; }
"""


def md(text):
    """The little Markdown the alerts use: ```blocks```, `code`, **bold**, *italic*, <@id>."""
    parts = re.split(r"```\n?(.*?)\n?```", text, flags=re.S)
    out = []
    for i, part in enumerate(parts):
        if i % 2:
            out.append(f"<pre>{html.escape(part)}</pre>")
            continue
        s = html.escape(part)
        s = re.sub(r"`([^`]+)`", r"<code>\1</code>", s)
        s = re.sub(r"\*\*(.+?)\*\*", r"<b>\1</b>", s)
        s = re.sub(r"\*(.+?)\*", r"<i>\1</i>", s)
        s = re.sub(r"&lt;@(\d+)&gt;", lambda m: f'<span class="mention">@{USERS.get(m[1], m[1])}</span>', s)
        out.append(s.strip("\n").replace("\n", "<br>"))
    return "".join(out)


def page(p):
    # the tests write under mktemp: show the paths as they are on the server
    p = json.loads(re.sub(r"/tmp/tmp\.\w+/", "/", json.dumps(p)))
    if os.environ.get("EXAMPLE_HOST"):  # public copies: hide the real hostname
        p = json.loads(json.dumps(p).replace(socket.gethostname(), os.environ["EXAMPLE_HOST"]))
    e = p["embeds"][0]
    ts = datetime.fromisoformat(e.get("timestamp", "2026-12-13T08:30:00Z").replace("Z", "+00:00")).astimezone()
    when = f"hoy a las {ts:%H:%M}"
    fields = "".join(
        f'<div class="field{"" if f.get("inline") else " full"}"><div class="fname">{html.escape(f["name"])}</div>{md(f["value"])}</div>'
        for f in e.get("fields", []))
    footer = " • ".join(x for x in (html.escape(e.get("footer", {}).get("text", "")), when) if x)
    return f"""<!DOCTYPE html><html><head><meta charset="utf-8"><style>{CSS}</style></head><body>
<div class="msg"><div class="avatar">🪝</div><div>
<div class="head"><span class="name">{BOT}</span><span class="tag">APP</span><span class="time">{when}</span></div>
<div class="content">{md(p.get("content", ""))}</div>
<div class="embed" style="border-color:#{e.get("color", 0):06x}">
<div class="title">{html.escape(e.get("title", ""))}</div>
<div class="desc">{md(e.get("description", ""))}</div>
{f'<div class="fields">{fields}</div>' if fields else ""}
<div class="footer">{footer}</div></div></div></div></body></html>"""


def chrome():
    if os.environ.get("CHROME"):
        return os.environ["CHROME"]
    found = sorted(glob.glob(os.path.expanduser("~/.cache/ms-playwright/chromium-*/chrome-linux*/chrome")))
    return found[-1] if found else shutil.which("chromium") or shutil.which("google-chrome") or sys.exit("no Chromium: set CHROME")


def main():
    os.makedirs(OUT, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        env = dict(os.environ, EXAMPLES_DIR=tmp)
        subprocess.run(["bash", os.path.join(ROOT, "host", "scripts", "test-alerts.sh")], env=env, check=True, stdout=subprocess.DEVNULL)
        subprocess.run([sys.executable, os.path.join(ROOT, "services", "wazuh", "integration", "test-custom-discord.py")], env=env, check=True, stdout=subprocess.DEVNULL)
        for path in sorted(glob.glob(os.path.join(tmp, "*.json"))):
            name = NAMES.get(os.path.basename(path)[:-5], os.path.basename(path)[:-5])
            html_path, png = os.path.join(tmp, name + ".html"), os.path.join(OUT, name + ".png")
            open(html_path, "w").write(page(json.load(open(path))))
            subprocess.run([chrome(), "--headless=new", "--disable-gpu", "--hide-scrollbars", "--force-device-scale-factor=2",
                            "--window-size=720,1400", f"--screenshot={png}", "file://" + html_path],
                           check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            # the window is taller than the message: trim the empty background, keep a margin
            subprocess.run(["convert", png, "-trim", "+repage", "-bordercolor", "#313338", "-border", "24", png], check=True)
            print(os.path.relpath(png, ROOT))


if __name__ == "__main__":
    main()
