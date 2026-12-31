#!/usr/bin/env bash
# Puts this repo's host side on the box: scripts, systemd units, Docker log limits. Idempotent:
# run it again after every merge (or `git pull`) and only what changed is rewritten.
#   sudo host/install.sh [stack ...]   stacks get image-deploy@<stack>.timer (dirs in /srv/stacks)
# Never touches secrets (/etc/homelab/*.conf, *.env) or a daemon.json that differs: it says so instead.
# A script or unit edited on the box (content no commit of this repo ever had) is skipped, not
# overwritten: review the diff it prints, move the change into the repo, or rerun with FORCE=1.
# ROOT=<dir> installs into a scratch tree and skips systemctl (tests).
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=${ROOT:-}
[ -n "$ROOT" ] || [ "$(id -u)" = 0 ] || { echo "run as root (sudo)" >&2; exit 1; }

skipped=""
# every blob this repo's history has had: a file matching one is an old copy, safe to replace
known=$(git -C "$HERE" log --all --format= --raw --no-abbrev -- . 2>/dev/null | awk '{print $3; print $4}' | sort -u)
put() { # put <mode> <src> <dst>
  if [ -f "$3" ] && ! cmp -s "$2" "$3" && [ -z "${FORCE:-}" ] && ! grep -qx "$(git hash-object "$3")" <<<"$known"; then
    echo "SKIP $3 has local changes. Review: diff $3 $2  (move them into the repo, or FORCE=1)" >&2
    skipped+="$3 "; return 0
  fi
  install -m "$1" "$2" "$3"
}

# unit ExecStart paths decide where each script goes
mkdir -p "$ROOT/usr/local/sbin" "$ROOT/usr/local/bin" "$ROOT/etc/systemd/system" "$ROOT/etc/docker"
for f in "$HERE"/scripts/*.sh; do
  name=$(basename "$f" .sh)
  case $name in test-*) continue ;; image-scan|image-deploy) dir=/usr/local/bin ;; *) dir=/usr/local/sbin ;; esac
  put 0755 "$f" "$ROOT$dir/$name"
done
for u in "$HERE"/systemd/*.service "$HERE"/systemd/*.timer; do put 0644 "$u" "$ROOT/etc/systemd/system/$(basename "$u")"; done

daemon=$ROOT/etc/docker/daemon.json
if [ ! -f "$daemon" ]; then
  install -m 0644 "$HERE/docker/daemon.json" "$daemon"
  echo "daemon.json installed: restart docker when convenient to apply the log limits"
elif ! cmp -s "$HERE/docker/daemon.json" "$daemon"; then
  echo "WARN $daemon differs from the repo, left as is:" >&2
  diff "$daemon" "$HERE/docker/daemon.json" >&2 || true
fi

[ -f "$ROOT/etc/homelab/alerts.env" ] || echo "WARN /etc/homelab/alerts.env missing: every alert will fail (see host/alerts.env.example)" >&2
grep -qs ssh-login-alert "$ROOT/etc/pam.d/sshd" || echo "TODO add to /etc/pam.d/sshd: $(grep -v '^#' "$HERE/config/pam-sshd.conf")"
grep -qs smart-alert "$ROOT/etc/smartd.conf" || echo "TODO in /etc/smartd.conf: $(grep -v '^#' "$HERE/config/smartd.conf")"

units=()
for t in "$HERE"/systemd/*.timer; do case $t in *@.timer) ;; *) units+=("$(basename "$t")") ;; esac; done
for s in "$@"; do units+=("image-deploy@$s.timer"); done
if [ -n "$ROOT" ]; then
  printf '%s\n' boot-alert.service "${units[@]}" > "$ROOT/enabled-units"
else
  systemctl daemon-reload
  systemctl enable boot-alert.service  # no --now: it would post a reboot alert on every install
  systemctl enable --now "${units[@]}"
  echo "installed; enabled: boot-alert.service ${units[*]}"
fi
[ -z "$skipped" ] || { echo "skipped (local changes): $skipped" >&2; exit 2; }
