#!/usr/bin/env bash
# install.sh into a scratch root: every unit's ExecStart exists and is executable, nothing else is touched.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
R=$(mktemp -d); trap 'rm -rf "$R"' EXIT
ROOT=$R bash "$HERE/install.sh" yt-jam >/dev/null 2>&1
for u in "$R"/etc/systemd/system/*.service; do
  bin=$(sed -n 's/^ExecStart=\([^ ]*\).*/\1/p' "$u")
  [ -x "$R$bin" ] || { echo "FAIL $(basename "$u"): $bin not installed"; exit 1; }
done
[ ! -e "$R/usr/local/sbin/test-alerts" ] || { echo "FAIL tests were installed"; exit 1; }
grep -qx 'image-deploy@yt-jam.timer' "$R/enabled-units" || { echo "FAIL stack timer not enabled"; exit 1; }
echo '{"log-opts":{}}' > "$R/etc/docker/daemon.json"
out=$(ROOT=$R bash "$HERE/install.sh" 2>&1); grep -q "differs from the repo" <<<"$out" || { echo "FAIL changed daemon.json not reported"; exit 1; }
[ "$(cat "$R/etc/docker/daemon.json")" = '{"log-opts":{}}' ] || { echo "FAIL daemon.json overwritten"; exit 1; }
echo "ok   install: every ExecStart installed, stack timer enabled, daemon.json left alone"
