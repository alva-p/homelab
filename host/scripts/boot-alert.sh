#!/usr/bin/env bash
# Once per boot: says the server came back and whether the previous run shut down cleanly.
# A clean shutdown leaves systemd "Stopping ..." lines at the end of the previous boot's journal;
# a power cut or a hang leaves none.
set -euo pipefail
last=$(journalctl -b -1 -n 1 -o short-iso --no-pager 2>/dev/null | awk '{print $1}' || true)
if grep -qE '^(Stopping|Reached target .*(Shutdown|Power-Off|Reboot))' < <(journalctl -b -1 _PID=1 -n 200 -o cat --no-pager 2>/dev/null); then  # not a pipe: under pipefail, grep -q exiting early can fail journalctl
  color=blue; how="Apagado anterior: **limpio** (reinicio o apagado pedido)."
else
  color=red; how="Apagado anterior: **inesperado** (corte de luz, cuelgue o reset). Último log: ${last:-?}"
fi
printf '%s\nKernel %s.' "$how" "$(uname -r)" | discord-notify "$color" "🔌 El servidor arrancó"
