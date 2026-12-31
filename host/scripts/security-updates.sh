#!/usr/bin/env bash
# shellcheck disable=SC2016  # backticks are Discord markdown (inline code), not commands
# Weekly: pending package updates (unattended-upgrades installs security ones on its own; this catches
# what it held back) and whether a reboot is pending to load an already-installed fix (kernel, libc).
set -euo pipefail
up=$(apt list --upgradable 2>/dev/null | sed -n 's#^\([^/]*\)/\([^ ]*\).*#\1 \2#p')
sec=$(grep -c -- '-security' <<<"$up" || true)
msg=""
[ -z "$up" ] || msg+="📦 $(wc -l <<<"$up") paquetes para actualizar, **$sec de seguridad**:"$'\n```\n'"$( { grep -- '-security' <<<"$up" || true; } | head -25 | awk '{print $1}')"$'\n```\n'
[ -f /var/run/reboot-required ] && msg+="🔁 **Reinicio pendiente** por: $(sort -u /var/run/reboot-required.pkgs 2>/dev/null | head -10 | tr '\n' ' ')"$'\n'
[ -n "$msg" ] || { echo "nada pendiente"; exit 0; }
color=blue; [ "$sec" -gt 0 ] && color=orange
printf '%sPara aplicar: `sudo apt upgrade`' "$msg" | discord-notify "$color" "🧩 Actualizaciones del sistema"
