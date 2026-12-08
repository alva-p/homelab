#!/usr/bin/env python3
"""Render docs/homelab.svg from docs/diagram/homelab.toml (stdlib only).

Icons are fetched once into docs/diagram/.icons/ (gitignored) and inlined as nested <svg>,
because GitHub shows SVGs as <img>, which cannot load external files.
"""
import html
import pathlib
import re
import tomllib
import urllib.request

HERE = pathlib.Path(__file__).resolve().parent
OUT = HERE.parent / "homelab.svg"
CACHE = HERE / ".icons"
SOURCES = {
    "di": "https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/{}.svg",
    "si": "https://cdn.jsdelivr.net/npm/simple-icons@latest/icons/{}.svg",
}
COLORS = {  # zone fill, zone border
    "orange": ("#fdebd3", "#e8912d"),
    "blue": ("#dcebfa", "#4c8bd6"),
    "purple": ("#ece1f5", "#8e5bb5"),
    "gray": ("#eeeeee", "#8a8a8a"),
    "green": ("#dff2e1", "#4fa35b"),
    "teal": ("#dcf2ef", "#2e9c91"),
    "slate": ("#f4f5f7", "#5b6270"),
}
INK, MUTED, FONT = "#1f2328", "#59636e", "Inter,Segoe UI,Helvetica,Arial,sans-serif"

# layout (px)
M, COL_W, GAP, SIDE_W, GUTTER = 30, 300, 16, 290, 70
ITEM_H, ZONE_HEAD, TOP, FOOTER = 34, 46, 250, 96
SRV_X = M + SIDE_W + GUTTER
SRV_W = 3 * COL_W + 4 * GAP
RIGHT_X = SRV_X + SRV_W + GUTTER
W = RIGHT_X + SIDE_W + M

esc = lambda s: html.escape(str(s), quote=True)


def icon_svg(spec, x, y, size):
    """'di:name' or 'si:slug#hex' -> inline <svg>, or None for a letter badge.

    Inline, not <image href="data:...">: raw.githubusercontent.com serves SVGs with CSP
    default-src 'none', which blocks data: images when the file is opened on its own.
    Ids and classes get a per-icon prefix so icons can't restyle each other (.st0, id="a").
    """
    if not spec:
        return None
    src, _, rest = spec.partition(":")
    name, _, color = rest.partition("#")
    path = CACHE / f"{src}-{name}.svg"
    if not path.exists():
        CACHE.mkdir(exist_ok=True)
        with urllib.request.urlopen(SOURCES[src].format(name), timeout=20) as r:
            path.write_bytes(r.read())
    svg = re.sub(r"<\?xml.*?\?>|<!--.*?-->|<!DOCTYPE.*?>|<title>.*?</title>", "", path.read_text(), flags=re.S)
    attrs, inner = re.search(r"<svg\b([^>]*)>(.*)</svg>", svg, re.S).groups()
    vb = re.search(r'viewBox="([^"]+)"', attrs)
    if vb:
        vb = vb.group(1)
    else:  # some icons only give width/height
        w, h = (re.search(rf'{k}="([\d.]+)', attrs).group(1) for k in ("width", "height"))
        vb = f"0 0 {w} {h}"
    p = re.sub(r"\W", "-", f"{src}-{name}")
    inner = re.sub(r'\bid="([^"]+)"', rf'id="{p}-\1"', inner)
    inner = re.sub(r"url\(#([^)]+)\)", rf"url(#{p}-\1)", inner)
    inner = re.sub(r'(?:xlink:)?href="#([^"]+)"', rf'href="#{p}-\1"', inner)
    inner = re.sub(r'\bclass="([^"]+)"', lambda m: 'class="' + " ".join(f"{p}-{c}" for c in m.group(1).split()) + '"', inner)
    inner = re.sub(r"<style[^>]*>(.*?)</style>",
                   lambda m: "<style>" + re.sub(r"\.([A-Za-z_][\w-]*)", rf".{p}-\1", m.group(1)) + "</style>", inner, flags=re.S)
    fill = f' fill="#{color}"' if color else (f' fill="{f.group(1)}"' if (f := re.search(r'\bfill="([^"]+)"', attrs)) else "")
    return f'<svg x="{x}" y="{y}" width="{size}" height="{size}" viewBox="{vb}"{fill}>{inner}</svg>'


def rect(x, y, w, h, fill="#fff", stroke=INK, sw=1.5, r=8, dash=None):
    d = f' stroke-dasharray="{dash}"' if dash else ""
    return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="{fill}" stroke="{stroke}" stroke-width="{sw}"{d}/>'


def text(x, y, s, size=13, color=INK, weight=400, anchor="start", italic=False, extra=""):
    st = ' font-style="italic"' if italic else ""
    return (f'<text x="{x}" y="{y}" font-size="{size}" fill="{color}" font-weight="{weight}" '
            f'text-anchor="{anchor}"{st}{extra}>{esc(s)}</text>')


def badge(x, y, spec, name, size=22):
    inline = icon_svg(spec, x, y, size)
    if inline:
        return inline
    c = size / 2
    return (f'<circle cx="{x + c}" cy="{y + c}" r="{c}" fill="#e6e8eb" stroke="#c4c9cf"/>'
            + text(x + c, y + c + 5, name[0].upper(), 14, MUTED, 700, "middle"))


def item(x, y, it):
    return (badge(x, y + 4, it.get("icon"), it["name"])
            + text(x + 32, y + 15, it["name"], 13.5, INK, 600)
            + text(x + 32, y + 29, it.get("sub", ""), 11, MUTED))


def zone_height(z):
    return ZONE_HEAD + len(z["items"]) * ITEM_H + 10


def zone(x, y, w, z):
    fill, border = COLORS[z["color"]]
    out = [rect(x, y, w, zone_height(z), fill, border, 2, 10, "7 5"),
           text(x + 14, y + 22, z["title"], 15, border, 700),
           text(x + 14, y + 38, z.get("note", ""), 11, MUTED, 400, italic=True)]
    for i, it in enumerate(z["items"]):
        out.append(item(x + 14, y + ZONE_HEAD + i * ITEM_H, it))
    return "".join(out)


def cloud(cx, cy, w, h, title, lines, spec, color):
    # union of circles: stroked pass, then a filled pass on top hides the inner strokes
    r = h * 0.42
    blobs = [(cx - w * 0.28, cy + h * 0.1, r * 0.8), (cx, cy - h * 0.12, r), (cx + w * 0.28, cy + h * 0.08, r * 0.85),
             (cx - w * 0.12, cy + h * 0.18, r * 0.8), (cx + w * 0.12, cy + h * 0.18, r * 0.8)]
    base = f'<rect x="{cx - w * 0.36}" y="{cy}" width="{w * 0.72}" height="{h * 0.42}" rx="{h * 0.2}"'
    out = [f'<circle cx="{a}" cy="{b}" r="{c}" fill="none" stroke="{color}" stroke-width="4"/>' for a, b, c in blobs]
    out.append(base + f' fill="none" stroke="{color}" stroke-width="4"/>')
    out += [f'<circle cx="{a}" cy="{b}" r="{c}" fill="#fff"/>' for a, b, c in blobs]
    out.append(base + ' fill="#fff"/>')
    out.append(badge(cx - 11, cy - h * 0.32, spec, title, 22) if spec else "")
    out.append(text(cx, cy + 8, title, 15, INK, 700, "middle"))
    for i, ln in enumerate(lines):
        out.append(text(cx, cy + 24 + i * 14, ln, 11, MUTED, 400, "middle"))
    return "".join(out)


def card(x, y, w, title, lines, spec=None, h=None):
    h = h or 30 + 16 * len(lines) + 12
    tx = x + 48 if spec else x + 16
    out = [rect(x, y, w, h, "#fff", INK, 1.5, 8), badge(x + 12, y + 12, spec, title, 26) if spec else "",
           text(tx, y + 26, title, 15, INK, 700)]
    out += [text(tx, y + 44 + i * 16, ln, 11.5, MUTED) for i, ln in enumerate(lines)]
    return "".join(out), h


def wire(points, style):
    d = "M" + " L".join(f"{x},{y}" for x, y in points)
    s = {
        "ethernet": [f'stroke="{INK}" stroke-width="2.6"'],
        "wifi": ['stroke="#7d8590" stroke-width="1.6"'],
        "tailscale": ['stroke="#8e5bb5" stroke-width="2" stroke-dasharray="8 5"'],
        "tunnel": ['stroke="#e8650d" stroke-width="7"', 'stroke="#fff" stroke-width="2.4"'],
        "pull": ['stroke="#7d8590" stroke-width="1.8" stroke-dasharray="2 4" stroke-linecap="round"'],
    }[style]
    return "".join(f'<path d="{d}" fill="none" stroke-linejoin="round" {a}/>' for a in s)


def label(x, y, s, color=MUTED, anchor="start"):
    return text(x, y, s, 11, color, 600, anchor, extra=' paint-order="stroke" stroke="#fff" stroke-width="4"')


def nic(x, y, name):
    return rect(x - 4, y - 11, 8, 22, "#fff", INK, 1.5, 2)


def render(cfg):
    zones = cfg["zone"]
    cols = {c: [z for z in zones if z["column"] == c] for c in (1, 2, 3)}
    col_h = {c: sum(zone_height(z) for z in zs) + GAP * (len(zs) - 1) for c, zs in cols.items()}
    srv_y = TOP
    srv_h = GAP + max(col_h.values()) + GAP + FOOTER
    H = srv_y + srv_h + M + 10
    body = []
    pos = {}

    # server box, zones, footer
    s = cfg["server"]
    body.append(rect(SRV_X, srv_y, SRV_W, srv_h, "#fff", INK, 2, 12))
    for c, zs in cols.items():
        x, y = SRV_X + GAP + (c - 1) * (COL_W + GAP), srv_y + GAP
        for z in zs:
            body.append(zone(x, y, COL_W, z))
            pos[z["id"]] = (x, y, COL_W, zone_height(z))
            y += zone_height(z) + GAP
    fy = srv_y + srv_h - FOOTER
    body.append(f'<line x1="{SRV_X}" y1="{fy}" x2="{SRV_X + SRV_W}" y2="{fy}" stroke="{INK}" stroke-width="1.5"/>')
    body.append(text(SRV_X + 22, fy + 70, s["name"], 64, "#e3e6ea", 700))
    body.append(text(SRV_X + 330, fy + 32, s["name"], 17, INK, 700, italic=True))
    body += [text(SRV_X + 330, fy + 52 + i * 16, ln, 12, MUTED) for i, ln in enumerate(s["lines"])]
    body.append(text(SRV_X + SRV_W - 172, fy + 60, s["stat"], 46, INK, 700, "end"))
    body.append(text(SRV_X + SRV_W - 166, fy + 60, s["stat_unit"], 14, MUTED, 400, italic=True))
    body.append(badge(SRV_X + SRV_W - 70, fy + 22, "di:docker", "docker", 48))

    # left column: router, devices
    rx, ry = M, srv_y + 10
    rc, rh = card(rx, ry, SIDE_W, cfg["router"]["name"], cfg["router"]["lines"], None)
    body.append(rc)
    dev = {"color": "teal", "title": "Devices", "note": "Wi-Fi at home · Tailscale anywhere", "items": cfg["devices"]}
    dy = ry + rh + 90
    body.append(zone(rx, dy, SIDE_W, dev))
    dh = zone_height(dev)

    # right column: github, discord, legend
    gx, gy = RIGHT_X, srv_y + 10
    gh = {"color": "slate", "title": "GitHub", "note": "public repo + CI", "items": cfg["github"]["items"]}
    body.append(zone(gx, gy, SIDE_W, gh))
    gh_h = zone_height(gh)
    dc = {"color": "slate", "title": "Alerts", "note": "webhook", "items": cfg["discord"]["items"]}
    ay = gy + gh_h + 70
    body.append(zone(gx, ay, SIDE_W, dc))

    # clouds along the top
    inet = (M + SIDE_W / 2, 105)
    cf = (SRV_X + COL_W / 2 + GAP, 105)
    ts = (SRV_X + SRV_W - COL_W / 2 - GAP, 105)
    clouds = [cloud(*inet, 210, 110, "Internet", ["ISP uplink"], None, "#1f2328"),
              cloud(*cf, 240, 110, cfg["cloudflare"]["name"], cfg["cloudflare"]["lines"], "di:cloudflare", "#e8650d"),
              cloud(*ts, 240, 110, cfg["tailnet"]["name"], cfg["tailnet"]["lines"], "di:tailscale", "#8e5bb5")]

    # wires (drawn under the boxes they end on)
    wires = []
    wires.append(wire([(inet[0], inet[1] + 40), (inet[0], ry)], "ethernet"))
    wires.append(label(inet[0] + 8, (inet[1] + 40 + ry) / 2, "WAN"))
    wires.append(wire([(inet[0] + 105, inet[1] + 10), (cf[0] - 120, cf[1] + 10)], "ethernet"))
    px, py, _, _ = pos["public"]
    tun_x = px + 120
    wires.append(wire([(tun_x, cf[1] + 50), (tun_x, py + ZONE_HEAD + 6)], "tunnel"))
    wires.append(label(tun_x + 10, srv_y - 40, "cloudflared tunnel · outbound only", "#c2560b"))
    lan_y = ry + rh / 2
    wires.append(wire([(rx + SIDE_W, lan_y), (SRV_X, lan_y)], "ethernet"))
    wires.append(label(rx + SIDE_W + 8, lan_y - 8, "LAN", INK) + label(rx + SIDE_W + 8, lan_y + 18, s["nic"].split(" ")[0]))
    wires.append(wire([(rx + SIDE_W / 2, ry + rh), (rx + SIDE_W / 2, dy)], "wifi"))
    wires.append(label(rx + SIDE_W / 2 + 8, ry + rh + 48, "Wi-Fi"))
    tsx, _, _, _ = pos["tsonly"]
    ts_srv_x = tsx + COL_W / 2
    wires.append(wire([(ts_srv_x, ts[1] + 50), (ts_srv_x, srv_y)], "tailscale"))
    lane_y = srv_y - 18
    lane_x = SRV_X - 12
    lane_y = srv_y - 62
    wires.append(wire([(ts_srv_x, lane_y), (lane_x, lane_y), (lane_x, dy + 60), (rx + SIDE_W, dy + 60)], "tailscale"))
    wires.append(f'<circle cx="{ts_srv_x}" cy="{lane_y}" r="3.5" fill="#8e5bb5"/>')
    hx, hy, hw, hh = pos["host"]
    pull_x = RIGHT_X - GUTTER / 2
    app_y = gy + ZONE_HEAD + 2 * ITEM_H + 17
    wires.append(wire([(hx + hw, hy + 70), (pull_x, hy + 70), (pull_x, app_y), (gx, app_y)], "pull"))
    wires.append(label(SRV_X + SRV_W + 6, hy + 62, "git pull"))
    act_y = gy + ZONE_HEAD + ITEM_H + 17
    wires.append(wire([(gx + SIDE_W - 20, act_y), (gx + SIDE_W - 20, ay + ZONE_HEAD + 17)], "pull"))
    wires.append(label(gx + SIDE_W - 28, ay - 20, "findings", MUTED, "end"))

    body = clouds + wires + body
    body.append(nic(SRV_X, lan_y, s["nic"]))
    body.append(rect(ts_srv_x - 11, srv_y - 4, 22, 8, "#fff", "#8e5bb5", 1.5, 2) + label(ts_srv_x + 16, srv_y - 8, s["tailscale"], "#8e5bb5"))

    # legend + title, bottom right
    lx, ly = RIGHT_X, ay + zone_height(dc) + 40
    keys = [("ethernet", "Ethernet / WAN"), ("wifi", "Wi-Fi"), ("tailscale", "Tailscale"),
            ("tunnel", "Cloudflare Tunnel"), ("pull", "git pull · alerts")]
    zone_keys = [("orange", "Public"), ("blue", "LAN + Tailscale"), ("purple", "Tailscale only"),
                 ("gray", "Outbound only"), ("green", "Host")]
    lh = 34 + 22 * len(keys)
    leg = [rect(lx, ly, SIDE_W, lh, "#fff", INK, 2, 8)]
    for i, (st, name) in enumerate(keys):
        y = ly + 24 + i * 22
        leg.append(wire([(lx + 16, y), (lx + 66, y)], st) + text(lx + 78, y + 4, name, 12))
    for i, (c, name) in enumerate(zone_keys):
        y = ly + 14 + i * 22
        leg.append(rect(lx + 180 - 4, y, 14, 14, COLORS[c][0], COLORS[c][1], 1.5, 3) + text(lx + 196, y + 11, name, 11.5))
    leg.append(text(lx + SIDE_W, ly + lh + 18, f"alva-p/homelab · version {cfg['version']}", 11, MUTED, 400, "end"))
    body += leg

    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}" '
            f'font-family="{FONT}" role="img" aria-label="Homelab network and services diagram">'
            f'<rect width="{W}" height="{H}" fill="#fff"/>{"".join(body)}</svg>')


if __name__ == "__main__":
    cfg = tomllib.loads((HERE / "homelab.toml").read_text())
    OUT.write_text(render(cfg))
    print(f"wrote {OUT.relative_to(HERE.parent.parent)}")
