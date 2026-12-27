#!/usr/bin/env bash
# Runs the production image with PostgreSQL and Redis on this machine and measures it.
# Used by .github/workflows/load-test.yml. Never point it at the live site.
set -uo pipefail
cd "$(dirname "$0")"

CPUS="${CPUS:-2}"
BASE=http://127.0.0.1:8080
section() { printf '\n===== %s =====\n' "$*"; }
app() { docker exec -i pindo "$@"; }

docker pull -q postgres:16-alpine >/dev/null; docker pull -q redis:7-alpine >/dev/null; docker pull -q grafana/k6:latest >/dev/null
docker network create load >/dev/null
docker run -d --name pg --network load -e POSTGRES_PASSWORD=test -e POSTGRES_DB=pindo postgres:16-alpine >/dev/null
docker run -d --name redis --network load redis:7-alpine >/dev/null
until docker exec pg pg_isready -q -U postgres -d pindo; do sleep 1; done

docker run -d --name pindo --network load -p 8080:8080 --cpus "$CPUS" --memory 4g \
  -e APP_NAME=Pindo -e APP_ENV=staging -e APP_DEBUG=false -e APP_URL="$BASE" \
  -e APP_KEY="base64:$(openssl rand -base64 32)" \
  -e DB_CONNECTION=pgsql -e DB_HOST=pg -e DB_DATABASE=pindo -e DB_USERNAME=postgres -e DB_PASSWORD=test \
  -e REDIS_CLIENT=phpredis -e REDIS_HOST=redis -e CACHE_STORE=redis -e QUEUE_CONNECTION=redis -e SESSION_DRIVER=redis \
  -e LOG_CHANNEL=stderr -e LOG_LEVEL=warning -e FILESYSTEM_DISK=public -e RECORDINGS_DISK=public \
  -e LIVEKIT_URL=wss://livekit.invalid -e LIVEKIT_API_KEY=loadtest -e LIVEKIT_API_SECRET="$(openssl rand -hex 24)" \
  -e ADMIN_EMAIL=root@loadtest.local -e ADMIN_PASSWORD="$(openssl rand -hex 12)" \
  pindo:test >/dev/null

for i in $(seq 1 90); do curl -sf -o /dev/null "$BASE/api/v1/health" && break; sleep 1; done
section "Server"; curl -sI "$BASE/" | grep -i '^server\|^x-powered\|^http'; echo "cpus=$CPUS of $(lscpu | sed -n 's/^Model name: *//p' | head -1)"

app php artisan pindo:seed-loadtest --students=6000 --parents=1500 --cohorts=200 --storm-size=320 --tokens=320 --force-staging 2>&1 | cut -c1-300 | tail -3
docker cp fixtures.php pindo:/tmp/fixtures.php
app php /tmp/fixtures.php > /tmp/fixtures.json || { cat /tmp/fixtures.json; docker logs pindo | tail -50; exit 1; }
docker cp pindo:/var/www/storage/app/private/loadtest_manifest.json /tmp/manifest.json || exit 1; chmod a+r /tmp/manifest.json
docker exec pg psql -qU postgres -d pindo -c 'vacuum analyze'

section "1. One request at a time (ms, queries are warm)"
python3 probe.py single "$BASE" /tmp/manifest.json /tmp/fixtures.json

section "2. Is the site alive while 16 slow phones download a video?"
python3 probe.py downloads "$BASE" /tmp/manifest.json /tmp/fixtures.json

section "3. Is the site alive while 16 slow phones upload?"
python3 probe.py uploads "$BASE" /tmp/manifest.json /tmp/fixtures.json

section "4. The same request sent 12 times at once"
python3 probe.py races "$BASE" /tmp/manifest.json /tmp/fixtures.json

for level in ${LEVELS:-300 1000 2500}; do
  section "5. $level people using the app together"
  docker run --rm --network host -v "$PWD:/k6:ro" -v /tmp/manifest.json:/manifest.json:ro \
    -e MANIFEST_PATH=/manifest.json -e PINDO_BASE_URL="$BASE" -e PEOPLE="$level" \
    grafana/k6:latest run --quiet --no-color --summary-trend-stats 'med,p(95),max' /k6/people.js 2>&1 | grep -vE '^\s*$|level=warning' | head -60
  docker stats --no-stream --format '{{.Name}} cpu={{.CPUPerc}} mem={{.MemUsage}}'
done

section "6. Errors written by the server"
docker logs pindo 2>&1 | grep -E 'ERROR|CRITICAL|Fatal|emerg|worker_connections|max_children' | cut -c1-260 | sed 's/^\[[^]]*\]//' | sort | uniq -c | sort -rn | head -15
