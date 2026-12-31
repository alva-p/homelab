#!/usr/bin/env bash
# End-to-end check of image-deploy.sh against a throwaway local registry:
# first deploy, no-op run, unhealthy image rolled back, the same bad image skipped, a good image deployed.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
W=$(mktemp -d)
REG=127.0.0.1:5055
cleanup() {
  (cd "$W/stack" && docker compose down >/dev/null 2>&1) || true
  docker rm -f idtest-registry >/dev/null 2>&1 || true
  docker image rm -f "$REG/idtest:main" "$REG/idtest:main-prev" idtest-patched:local idtest-patched:local-prev >/dev/null 2>&1 || true
  rm -rf "$W"
}
trap cleanup EXIT

docker run -d --name idtest-registry -p "$REG:5000" registry:2 >/dev/null
until curl -fs "http://$REG/v2/" >/dev/null; do sleep 1; done

publish() { # publish <version> <healthy:true|false>
  mkdir -p "$W/$1"
  printf 'FROM busybox:1.37\nRUN echo %s > /v\nHEALTHCHECK --interval=2s --retries=2 CMD ["%s"]\nCMD ["sleep", "3600"]\n' "$1" "$2" > "$W/$1/Dockerfile"
  docker build -q -t "$REG/idtest:main" "$W/$1" >/dev/null
  docker push -q "$REG/idtest:main" >/dev/null
}
deploy() { local out; out=$(bash "$HERE/image-deploy.sh" "$W/stack" 2>&1) || { echo "$out" | grep -vE "Pulling|Pulled" | tail -6 >&2; return 1; }; }
version() { docker exec idtest-app-1 cat /v; }
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected $3, got $2"; exit 1; fi; }

mkdir -p "$W/stack"
printf 'name: idtest\nservices:\n  app:\n    image: %s/idtest:main\n' "$REG" > "$W/stack/compose.yaml"

publish v1 true
deploy && check "first deploy starts v1 (image already present locally)" "$(version)" v1
deploy && check "no-op when nothing changed" "$(version)" v1
publish v2 false
if deploy; then check "unhealthy v2 must fail" pass fail; fi
check "unhealthy v2 rolled back to v1" "$(version)" v1
deploy && check "known-bad v2 is skipped, v1 keeps running" "$(version)" v1
publish v3 true
deploy && check "healthy v3 deploys" "$(version)" v3

# a service with build: (an image patched on the host) is rebuilt and redeployed when its Dockerfile changes
mkdir -p "$W/stack/patched"
printf '  patched:\n    image: idtest-patched:local\n    build: ./patched\n' >> "$W/stack/compose.yaml"
printf 'FROM busybox:1.37\nRUN echo p1 > /v\nCMD ["sleep", "3600"]\n' > "$W/stack/patched/Dockerfile"
deploy && check "buildable service is built and started" "$(docker exec idtest-patched-1 cat /v)" p1
sed -i 's/p1/p2/' "$W/stack/patched/Dockerfile"
deploy && check "changed Dockerfile is rebuilt and redeployed" "$(docker exec idtest-patched-1 cat /v)" p2
check "published service untouched by the rebuild" "$(version)" v3
