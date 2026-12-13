#!/usr/bin/env bash
# shellcheck disable=SC2016  # backticks are Discord markdown (inline code), not commands
# smartd -M exec hook (/etc/smartd.conf): smartd found a disk problem (failing attribute, new errors in
# the error log, pending sectors). smartd passes the details in SMARTD_* variables.
set -euo pipefail
dev=${SMARTD_DEVICE:-?}
mnt=$(lsblk -nro MOUNTPOINTS "$dev" 2>/dev/null | grep . | paste -sd ' ' || true)
printf '**%s** (%s, montado en %s)\n```\n%s\n```\nVerificar: `sudo smartctl -a %s`. Si el disco tiene backups, copiar lo importante a otro disco.' \
  "$dev" "${SMARTD_FAILTYPE:-?}" "${mnt:-nada}" "${SMARTD_FULLMESSAGE:-${SMARTD_MESSAGE:-}}" "$dev" \
  | PATH=$PATH:/usr/local/sbin discord-notify red "💽 Problema de disco (SMART)"
