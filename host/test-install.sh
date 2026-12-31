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

# an old copy from the repo's history is replaced; one edited on the box is kept, and the run says so
old=$(git -C "$HERE" log --format=%H -1 --skip=1 -- scripts/port-watch.sh)
git -C "$HERE" show "$old:./scripts/port-watch.sh" > "$R/usr/local/sbin/port-watch"
echo "# edited on the box" >> "$R/usr/local/sbin/container-watch"
rc=0; out=$(ROOT=$R bash "$HERE/install.sh" 2>&1) || rc=$?
cmp -s "$HERE/scripts/port-watch.sh" "$R/usr/local/sbin/port-watch" || { echo "FAIL old repo copy not replaced"; exit 1; }
grep -q "edited on the box" < <(tail -1 "$R/usr/local/sbin/container-watch") || { echo "FAIL local edit overwritten"; exit 1; }
if [ "$rc" != 2 ] || ! grep -q "SKIP $R/usr/local/sbin/container-watch" <<<"$out"; then echo "FAIL skip not reported (rc=$rc)"; exit 1; fi
FORCE=1 ROOT=$R bash "$HERE/install.sh" >/dev/null 2>&1
cmp -s "$HERE/scripts/container-watch.sh" "$R/usr/local/sbin/container-watch" || { echo "FAIL FORCE=1 did not overwrite"; exit 1; }
echo "ok   install: old copies replaced, local edits kept (exit 2) unless FORCE=1"
