#!/usr/bin/env bash
# Weekly proof that the last backup can actually be restored. Checks that the newest snapshot
# finished (.ok) and is under 8 days old, then restores a random sample of files to a temp dir
# and compares each one with the original. Exits 1 on any problem, so OnFailure alerts.
#   restore-test     (BACKUP_DIR and ROOT override the paths, for testing)
set -euo pipefail
B=${BACKUP_DIR:-/data/backups} ROOT=${ROOT:-} SAMPLE=20  # files per dir
shopt -s nullglob

snaps=("$B"/[0-9][0-9][0-9][0-9]-W[0-9][0-9])
[ ${#snaps[@]} -gt 0 ] || { echo "no snapshots in $B" >&2; exit 1; }
snap=${snaps[-1]}  # glob is sorted: last = newest
[ -f "$snap/.ok" ] || { echo "$(basename "$snap") did not finish (no .ok)" >&2; exit 1; }
[ -n "$(find "$snap/.ok" -mtime -8)" ] || { echo "newest snapshot $(basename "$snap") is older than 8 days: is weekly-backup.timer running?" >&2; exit 1; }

tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
checked=0 bad=0 skipped=0
# weekly-backup writes .sources ("<subdir> <source dir>"); older snapshots get the fixed map they were made with
declare -A src
if [ -f "$snap/.sources" ]; then
  while read -r sub dir; do src[$sub]=$dir; done < "$snap/.sources"
else
  src=([uploads]=/data/uploads [home]=/home [etc]=/etc [opt]=/opt)
fi
while IFS= read -r -d '' f; do
  rel=${f#"$snap"/} live=""
  for sub in "${!src[@]}"; do [[ $rel == "$sub"/* ]] && { live=$ROOT${src[$sub]}/${rel#"$sub"/}; break; }; done
  # skip files deleted or changed since the snapshot: those are supposed to differ
  if [ -z "$live" ] || [ ! -f "$live" ] || [ "$live" -nt "$snap/.ok" ]; then skipped=$((skipped + 1)); continue; fi
  cp -p "$f" "$tmp/restored"
  if cmp -s "$tmp/restored" "$live"; then checked=$((checked + 1)); else
    echo "MISMATCH: $rel" >&2; bad=$((bad + 1))
  fi
# sampled per dir: /home has far more (and busier) files, and would crowd the photos out
done < <(for d in "${!src[@]}"; do find "$snap/$d" -type f -print0 2>/dev/null | shuf -z -n "$SAMPLE"; done)

echo "$(basename "$snap"): restored $checked files, $bad differ from the original, $skipped changed since (skipped)"
[ "$bad" -eq 0 ] && [ "$checked" -gt 0 ] || exit 1  # not the last line any more: set -e ignores a failed && list
[ -n "${SKIP_PG:-}" ] || PATH=$PATH:/usr/local/sbin pg-restore-test  # the database too, not just files
