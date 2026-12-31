#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2012  # fakes are written with literal $vars; payload names are plain numbers
# Checks the Discord alert scripts with fake docker/ss/curl/journalctl: nothing is scanned or posted.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
mkdir -p "$W/bin" "$W/out"; ln -s "$HERE/discord-notify.sh" "$W/bin/discord-notify"
export BACKUP_CONF=/nonexistent PATH="$W/bin:$PATH" HOMELAB_STATE="$W/state" DISCORD_WEBHOOK=http://fake DISCORD_MENTION='<@1> <@2>' OUT="$W/out"
# fake curl: keeps each payload as out/N.json
printf '#!/bin/bash\nn=$(ls "$OUT" | wc -l); cat > "$OUT/$n.json"\n' > "$W/bin/curl"
fake() { printf '#!/bin/bash\n%s\n' "$2" > "$W/bin/$1"; chmod +x "$W/bin/$1"; }
sent() { ls "$OUT" | wc -l; }
last() { jq -r "$1" "$OUT/$(( $(sent) - 1 )).json"; }
# EXAMPLES_DIR=<dir>: also keep the payload of each kind of message, for docs/render-ejemplos.py
keep() { [ -z "${EXAMPLES_DIR:-}" ] || cp "$OUT/$(( $(sent) - 1 )).json" "$EXAMPLES_DIR/$1.json"; }
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; exit 1; fi; }
chmod +x "$W/bin/curl"

# image-scan: first run posts the full table; a run with no change posts nothing; an increase posts the delta
fake docker 'if [ "$1" = ps ]; then printf "nginx:alpine\nwazuh/wazuh-manager:4.14.11\npostgres:16-alpine\n"; exit; fi
case "${@: -1}" in nginx*) c=0 h=$(cat "$OUT/../nginx");; wazuh*) c=10 h=168;; *) c=1 h=25;; esac
jq -n --argjson c "$c" --argjson h "$h" "{Results:[{Vulnerabilities:(([range(\$c)]|map({Severity:\"CRITICAL\"})) + ([range(\$h)]|map({Severity:\"HIGH\"})))}]}"'
echo 10 > "$W/nginx"
bash "$HERE/image-scan.sh" >/dev/null
check "trivy: first run posts the full table" "$(last '.embeds[0].description' | grep -c TOTAL)" 1
keep trivy-semanal
check "trivy: both mentions ping" "$(last .content)" '<@1> <@2>'
n=$(sent); bash "$HERE/image-scan.sh" >/dev/null
if [ "$(date +%u)" != 1 ]; then
  check "trivy: no change, no message" "$(sent)" "$n"
  echo 13 > "$W/nginx"; bash "$HERE/image-scan.sh" >/dev/null
  check "trivy: increase shows the delta" "$(last '.embeds[0].description' | grep -c 'nginx:alpine.*+3')" 1
  check "trivy: only HIGH went up, orange" "$(last '.embeds[0].color')" 15105570
  keep trivy-diario
fi
fake docker 'if [ "$1" = ps ]; then echo broken:1; exit; fi; exit 1'
fails() { if "$@" >/dev/null 2>&1; then return 1; fi; }
if fails bash "$HERE/image-scan.sh"; then echo "ok   trivy: a failed scan fails the unit"; else check "trivy: a failed scan fails the unit" pass fail; fi

# port-watch: first run is a silent baseline, a new port alerts once, then it is known
fake ss 'cat "$OUT/../ss"'
printf 'tcp LISTEN 0 0 0.0.0.0:22 0.0.0.0:* users:(("sshd",pid=1))\nudp UNCONN 0 0 0.0.0.0:44098 0.0.0.0:* users:(("avahi",pid=2))\n' > "$W/ss"
n=$(sent); bash "$HERE/port-watch.sh" >/dev/null
check "ports: baseline is silent" "$(sent)" "$n"
printf 'tcp LISTEN 0 0 127.0.0.1:9999 0.0.0.0:* users:(("x",pid=3))\nudp UNCONN 0 0 0.0.0.0:50000 0.0.0.0:* users:(("y",pid=4))\n' >> "$W/ss"
bash "$HERE/port-watch.sh" >/dev/null
check "ports: loopback and UDP ephemeral ignored" "$(sent)" "$n"
printf 'tcp LISTEN 0 0 0.0.0.0:6379 0.0.0.0:* users:(("redis",pid=5))\n' >> "$W/ss"
bash "$HERE/port-watch.sh" >/dev/null
check "ports: new port alerts" "$(last '.embeds[0].description' | grep -c '0.0.0.0:6379 redis')" 1
keep puerto-nuevo
n=$(sent); bash "$HERE/port-watch.sh" >/dev/null
check "ports: known port does not re-alert" "$(sent)" "$n"
printf 'tcp LISTEN 0 0 0.0.0.0:8080 0.0.0.0:* users:(("dev",pid=6))\n' >> "$W/ss"
if fails env DISCORD_WEBHOOK= bash "$HERE/port-watch.sh"; then echo "ok   ports: no webhook fails instead of passing quietly"; else check "ports: no webhook must fail" pass fail; fi
bash "$HERE/port-watch.sh" >/dev/null
check "ports: a post that failed is retried next run" "$(last '.embeds[0].description' | grep -c '0.0.0.0:8080 dev')" 1

# container-watch: unhealthy, restart, recovery
fake docker 'case $1 in ps) echo a;; inspect) cat "$OUT/../ct";; esac'
echo 'kojin-bot 0 healthy running' > "$W/ct"; n=$(sent); bash "$HERE/container-watch.sh" >/dev/null
check "containers: first run is silent" "$(sent)" "$n"
echo 'kojin-bot 2 unhealthy running' > "$W/ct"; bash "$HERE/container-watch.sh" >/dev/null
check "containers: unhealthy and restarts reported" "$(last '.embeds[0].description' | grep -cE 'unhealthy|reinició 2')" 2
keep contenedor-unhealthy
echo 'kojin-bot 2 healthy running' > "$W/ct"; bash "$HERE/container-watch.sh" >/dev/null
check "containers: recovery is green" "$(last '.embeds[0].color')" 3066993
keep contenedor-recuperado
echo 'kojin-bot 2 healthy exited 137' > "$W/ct"; bash "$HERE/container-watch.sh" >/dev/null
check "containers: stopped with an error is reported" "$(last '.embeds[0].description' | grep -c 'se detuvo con error (exit 137)')" 1

# ssh-login-alert: LAN, Tailscale and Docker are quiet, a public IP alerts
for ip in 192.168.1.20 100.101.102.103 172.18.0.2 127.0.0.1; do
  n=$(sent); PAM_TYPE=open_session PAM_RHOST=$ip PAM_USER=admin bash "$HERE/ssh-login-alert.sh"; sleep 0.3
  check "ssh: $ip is quiet" "$(sent)" "$n"
done
PAM_TYPE=open_session PAM_RHOST=100.1.2.3 PAM_USER=admin bash "$HERE/ssh-login-alert.sh"; sleep 0.5
check "ssh: public 100.1.2.3 (not CGNAT) alerts" "$(last '.embeds[0].description' | grep -c '100.1.2.3')" 1
keep ssh-externo

# boot-alert: previous boot without "Stopping" lines is an unexpected shutdown
fake journalctl 'echo "2026-12-11T17:51:29-03:00 homelab systemd[1]: Started cloudflared.service."'
bash "$HERE/boot-alert.sh" >/dev/null
check "boot: no clean-shutdown marks is red" "$(last '.embeds[0].color')" 15158332
keep reinicio-inesperado

# smart-alert: smartd's variables end up in the message
fake lsblk 'echo /data'
SMARTD_DEVICE=/dev/sdb SMARTD_FAILTYPE=ErrorCount SMARTD_FULLMESSAGE='Device: /dev/sdb [SAT], ATA error count increased from 0 to 1' \
  bash "$HERE/smart-alert.sh" >/dev/null
check "smart: device and message reported" "$(last '.embeds[0].description' | grep -c 'ErrorCount, montado en /data')" 1
keep disco-smart

# security-updates: security packages are counted and listed, orange
fake apt 'printf "Listing...\nopenssl/noble-security 3.0.13-0ubuntu3.9 amd64 [upgradable from: 3.0.13-0ubuntu3.8]\nlibssl3t64/noble-security 3.0.13-0ubuntu3.9 amd64 [upgradable from: 3.0.13-0ubuntu3.8]\nvim/noble-updates 2:9.1.0016-1ubuntu7.9 amd64 [upgradable from: 2:9.1.0016-1ubuntu7.8]\n"'
bash "$HERE/security-updates.sh" >/dev/null
check "updates: 3 packages, 2 security" "$(last '.embeds[0].description' | grep -c '3 paquetes para actualizar, \*\*2 de seguridad')" 1
keep actualizaciones
fake apt 'printf "Listing...\nvim/noble-updates 2:9.1.0016-1ubuntu7.9 amd64 [upgradable from: 2:9.1.0016-1ubuntu7.8]\n"'
bash "$HERE/security-updates.sh" >/dev/null
check "updates: no security packages still posts, blue" "$(last '.embeds[0].description' | grep -c '1 paquetes para actualizar, \*\*0 de seguridad') $(last '.embeds[0].color')" "1 3447003"

# backup-check: a stale series and one that shrank by more than half
fake mountpoint 'exit 0'  # the runner has no /data
B="$W/data/backups"; mkdir -p "$B/ecotoken" "$B/brujula"
head -c 59894 /dev/zero > "$B/ecotoken/ecotoken-2026-12-12.sql.gz"; touch -d '-1 day' "$B/ecotoken/ecotoken-2026-12-12.sql.gz"
head -c 20480 /dev/zero > "$B/ecotoken/ecotoken-2026-12-13.sql.gz"
head -c 143360 /dev/zero > "$B/brujula/brujula-2026-12-11.sqlite3"; touch -d '-30 hours' "$B/brujula/brujula-2026-12-11.sqlite3"
BACKUP_SERIES="$B/ecotoken/ecotoken-*.sql.gz 26
$B/brujula/brujula-*.sqlite3 26" bash "$HERE/backup-check.sh" >/dev/null
check "backups: shrunken and stale both reported" "$(last '.embeds[0].description' | grep -cE 'bajó más de la mitad|dejó de correr')" 2
keep backups
touch "$B/brujula/brujula-2026-12-11.sqlite3"; n=$(sent)
BACKUP_SERIES="$B/brujula/brujula-*.sqlite3 26" bash "$HERE/backup-check.sh" >/dev/null
check "backups: fresh single file is OK" "$(sent)" "$n"

# notify-failure: a failed unit posts its log as a red embed, once per hour
fake systemctl 'echo inv-1'
fake journalctl 'echo "rsync: connection unexpectedly closed"'
n=$(sent); RUNTIME_DIRECTORY="$W" bash "$HERE/notify-failure.sh" weekly-backup.service >/dev/null
check "notify-failure: posts once" "$(sent)" "$((n + 1))"
check "notify-failure: red, with the log" "$(last '.embeds[0].color') $(last '.embeds[0].description' | grep -c 'rsync: connection')" "15158332 1"
keep notify-failure
RUNTIME_DIRECTORY="$W" bash "$HERE/notify-failure.sh" weekly-backup.service >/dev/null
check "notify-failure: second failure within the hour is not sent" "$(sent)" "$((n + 1))"

echo "all ok"
