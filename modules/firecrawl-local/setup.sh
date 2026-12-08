#!/usr/bin/env bash
# Run the self-hosted Firecrawl stack on 127.0.0.1:3002. Safe to re-run.
#   --check  exit 0 if it already answers (read-only)    --down  stop the kit's stack
set -u
FILE="$(cd "$(dirname "$0")" && pwd)/docker-compose.yaml"
URL=http://127.0.0.1:3002
APP_BIN=${CLAUDE_KIT_DOCKER_BIN-/Applications/Docker.app/Contents/Resources/bin}
# Always: docker can be on PATH while its credential helper only exists inside Docker.app.
PATH="$PATH:$APP_BIN"
die() { echo "error: $*" >&2; exit 1; }
# A half-started engine can block docker forever, so every probe has a time limit.
docker_up() { perl -e 'alarm shift; exec @ARGV; exit 127' "${DOCKER_PROBE:-15}" docker info "$@" 2>/dev/null; }
is_firecrawl() { curl -fsS -m 5 "$URL/" 2>/dev/null | grep -q '"Firecrawl API"'; }

# Run a command with a time limit.
limit() { perl -e 'alarm shift; exec @ARGV; exit 127' "$@"; }
STARTED=0
start_docker() {
  docker_up >/dev/null && return 0
  command -v docker >/dev/null || die "Docker is not installed. Install Docker Desktop, then re-run."
  echo "Starting Docker. On first launch, accept the agreement in the Docker Desktop window."
  open -a Docker >/dev/null 2>&1 &
  end=$((SECONDS + ${DOCKER_WAIT:-600}))
  until docker_up >/dev/null; do
    [ "$SECONDS" -ge "$end" ] && die "Docker did not start. Open Docker Desktop, finish its setup, then re-run."
    sleep 3
  done
  STARTED=1
}
use_existing() {
  is_firecrawl && { echo "Firecrawl already running on $URL."; exit 0; }
  curl -s -m 5 -o /dev/null "$URL/" && die "port 3002 is used by something that is not Firecrawl. Stop it, then re-run."
  return 0
}

case "${1:-}" in
  --check) is_firecrawl; exit ;;
  --down) command -v docker >/dev/null || exit 0 # Docker removed: nothing left running
          start_docker
          limit 300 docker compose -f "$FILE" down -v
          exit ;;
esac

use_existing
start_docker
# A just-started engine brings back restart-policy containers, possibly the user's own Firecrawl.
if [ "$STARTED" = 1 ]; then sleep "${DOCKER_SETTLE:-20}"; use_existing; fi
mem=$(docker_up --format '{{.MemTotal}}')
case "$mem" in *[!0-9]* | "") ;; *) [ "$mem" -lt 5500000000 ] && echo "warning: Docker has under 6 GB of memory; raise it in Docker Desktop > Settings > Resources if scrapes fail." ;; esac

echo "Starting Firecrawl (the first run downloads several GB)..."
limit "${COMPOSE_WAIT:-1800}" docker compose -f "$FILE" up -d || die "docker compose failed or timed out (above). Re-run to resume the download."
end=$((SECONDS + ${FIRECRAWL_WAIT:-300}))
until curl -fsS -m "${SCRAPE_WAIT:-60}" -X POST "$URL/v2/scrape" -H 'Content-Type: application/json' \
  -d '{"url":"https://example.com"}' 2>/dev/null | grep -q '"success":true'; do
  if [ "$SECONDS" -ge "$end" ]; then
    limit 60 docker compose -f "$FILE" logs --tail 30
    die "Firecrawl did not answer a test scrape (logs above)."
  fi
  sleep 3
done
echo "Firecrawl is working on $URL."
