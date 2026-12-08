#!/usr/bin/env bash
# Pull-based deploy: the host polls an app repo and redeploys when the branch moves.
# Nothing has to reach the host from outside (no runner, no SSH keys in CI).
# If the new version does not become healthy, it goes back to the previous commit and exits 1,
# so systemd's OnFailure alerts (notify-failure).
#
# Settings come from the environment (see host/pull-deploy/*.env.example):
#   REPO_DIR       checkout of the app repo on the host
#   BRANCH         branch to follow (default: main)
#   COMPOSE_FILE   read by docker compose itself, relative to REPO_DIR
set -euo pipefail
: "${REPO_DIR:?}"
BRANCH=${BRANCH:-main}
cd "$REPO_DIR"

git fetch --quiet origin "$BRANCH"
old=$(git rev-parse HEAD)
new=$(git rev-parse "origin/$BRANCH")
if [ "$old" = "$new" ] && [ "${1:-}" != --force ]; then
  echo "up to date (${old:0:7})"
  exit 0
fi

echo "deploying ${old:0:7} -> ${new:0:7}"
git reset --hard --quiet "$new"  # untracked .env survives a hard reset
if docker compose up -d --build --remove-orphans --wait --wait-timeout 180; then
  docker image prune -f >/dev/null
  echo "deployed ${new:0:7}"
  exit 0
fi

git reset --hard --quiet "$old"
docker compose up -d --build --remove-orphans
# last line of the run, so it is what the alert's log tail ends with
echo "deploy of $(basename "$REPO_DIR") ${new:0:7} unhealthy, rolled back to ${old:0:7}" >&2
exit 1
