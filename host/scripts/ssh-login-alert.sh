#!/usr/bin/env bash
# shellcheck disable=SC2016  # backticks are Discord markdown (inline code), not commands
# pam_exec hook (session, optional) in /etc/pam.d/sshd: pings Discord when an SSH login succeeds from
# outside the LAN, Tailscale or Docker. Those are hundreds a week and expected; one from a public IP is not.
# It never blocks or delays the login: the post runs detached.
[ "${PAM_TYPE:-}" = open_session ] || exit 0
ip=${PAM_RHOST:-}
case $ip in ''|127.*|::1|192.168.*|10.*|fd7a:115c:a1e0:*) exit 0 ;; esac
if [[ $ip =~ ^100\.([0-9]+)\. ]] && (( BASH_REMATCH[1] >= 64 && BASH_REMATCH[1] <= 127 )); then exit 0; fi  # Tailscale CGNAT
if [[ $ip =~ ^172\.([0-9]+)\. ]] && (( BASH_REMATCH[1] >= 16 && BASH_REMATCH[1] <= 31 )); then exit 0; fi   # Docker
printf 'Usuario **%s** entró por SSH desde **%s**, que no es LAN ni Tailscale.\nSi no fuiste vos: `sudo pkill -KILL -u %s` y revisá `~/.ssh/authorized_keys`.' \
  "${PAM_USER:-?}" "$ip" "${PAM_USER:-?}" \
  | PATH=$PATH:/usr/local/sbin setsid -f discord-notify red "🔑 Login SSH desde una IP externa" >/dev/null 2>&1
exit 0
