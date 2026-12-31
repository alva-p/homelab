#!/usr/bin/env bash
# Pull/build deploy for a stack with named images: published ones (ghcr.io/<owner>/<app>:main) are pulled,
# services with a build: section (e.g. an upstream image patched locally) are rebuilt on a fresh base.
# Pulls, then compares each service's image with the one its container is running. If it changed,
# recreates the service and waits for its healthcheck. If that fails, puts the previous image back
# under the same tag, recreates, remembers the bad image so the next run doesn't retry it, and
# exits 1 so systemd's OnFailure alerts (notify-failure). The image that was running is tagged
# <ref>-prev before the pull: the last known good one, kept from being garbage-collected once the
# pull moves the tag.
#   image-deploy <stack-dir>
set -euo pipefail
cd "${1:?usage: image-deploy <stack-dir>}"
stack=$(basename "$PWD")

id_of() { docker image inspect -f '{{.Id}}' "$1" 2>/dev/null || true; }
running() { docker inspect -f '{{.Image}}' "$(docker compose ps -q "$1")" 2>/dev/null || true; }

cfg=$(docker compose config --format json)
mapfile -t services < <(jq -r '.services | to_entries[] | select(.value.image) | .key' <<<"$cfg")
declare -A ref old
for s in "${services[@]}"; do
  ref[$s]=$(jq -r --arg s "$s" '.services[$s].image' <<<"$cfg")
  old[$s]=$(running "$s")
  # tag what runs now BEFORE pulling: an untagged image can be deleted even while a container uses it
  [ -z "${old[$s]}" ] || docker tag "${old[$s]}" "${ref[$s]}-prev"
done
docker compose pull --quiet --ignore-buildable
docker compose build --pull --quiet

changed=()
for s in "${services[@]}"; do
  new=$(id_of "${ref[$s]}")
  [ "$new" = "${old[$s]}" ] && continue
  if grep -qxF "$new" .image-deploy-failed 2>/dev/null; then  # known bad: keep the running one
    [ -z "${old[$s]}" ] || docker tag "${ref[$s]}-prev" "${ref[$s]}"
    continue
  fi
  changed+=("$s")
done
if [ ${#changed[@]} -eq 0 ]; then
  echo "$stack: up to date"
  exit 0
fi

if docker compose up -d --wait --wait-timeout 180 "${changed[@]}"; then
  docker image prune -f >/dev/null
  echo "$stack: deployed ${changed[*]}"
  exit 0
fi

for s in "${changed[@]}"; do
  id_of "${ref[$s]}" >> .image-deploy-failed
  [ -z "${old[$s]}" ] || docker tag "${ref[$s]}-prev" "${ref[$s]}"
done
if docker compose up -d --force-recreate --wait --wait-timeout 180 "${changed[@]}"; then
  echo "image-deploy: $stack: ${changed[*]} unhealthy after the new image, rolled back to the previous one" >&2
else
  echo "image-deploy: $stack: ${changed[*]} still unhealthy after rolling back (or no previous image): needs a human" >&2
fi
exit 1
