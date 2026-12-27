#!/usr/bin/env bash
# Starts Grafana, a Prometheus holding a week of made-up metrics, and a stand-in for Google's APIs.
# Needs Docker. Nothing leaves this machine. `up.sh down` removes it all.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
work="${LIVE_DIR:-$here/.live}"
net=tm-live
down() {
  docker rm -f tm-live-grafana tm-live-prometheus tm-live-google >/dev/null 2>&1 || true
  docker volume rm tm-live-tsdb >/dev/null 2>&1 || true
  docker network rm $net >/dev/null 2>&1 || true
}
down
[[ "${1:-}" == down ]] && exit 0

mkdir -p "$work/tls"
python3 "$here/seed.py" >"$work/metrics.txt"
openssl req -x509 -newkey rsa:2048 -nodes -days 2 -keyout "$work/tls/key.pem" -out "$work/tls/cert.pem" \
  -subj "/CN=googleapis.com" -addext "subjectAltName=DNS:*.googleapis.com" >/dev/null 2>&1
chmod 644 "$work/tls/key.pem"
printf 'global: {}\n' >"$work/prometheus.yml"

# 169.254.169.254 is where Google's client libraries look for the metadata server.
docker network create --subnet 169.254.169.0/24 $net >/dev/null
docker volume create tm-live-tsdb >/dev/null
docker run --rm --user 0 -v tm-live-tsdb:/prometheus -v "$work:/work:ro" --entrypoint sh prom/prometheus:latest \
  -c 'promtool tsdb create-blocks-from openmetrics /work/metrics.txt /prometheus >/dev/null && chown -R 65534:65534 /prometheus'
docker run -d --name tm-live-prometheus --network $net --network-alias prometheus -p 127.0.0.1:19090:9090 \
  -v tm-live-tsdb:/prometheus -v "$work/prometheus.yml:/etc/prometheus/prometheus.yml:ro" prom/prometheus:latest \
  --config.file=/etc/prometheus/prometheus.yml --storage.tsdb.path=/prometheus --storage.tsdb.retention.time=60d >/dev/null
docker run -d --name tm-live-google --network $net --ip 169.254.169.254 -p 127.0.0.1:18080:80 --network-alias metadata.google.internal \
  --network-alias monitoring.googleapis.com --network-alias cloudresourcemanager.googleapis.com \
  -v "$here/google.py:/google.py:ro" -v "$work/tls:/tls:ro" python:3.13-alpine python /google.py >/dev/null
docker run -d --name tm-live-grafana --network $net -p 127.0.0.1:13000:3000 \
  -v "$work/tls/cert.pem:/etc/ssl/certs/ca-certificates.crt:ro" \
  -e GF_AUTH_ANONYMOUS_ENABLED=true -e GF_AUTH_ANONYMOUS_ORG_ROLE=Admin \
  -e GF_ANALYTICS_REPORTING_ENABLED=false -e GF_ANALYTICS_CHECK_FOR_UPDATES=false \
  -e GF_PLUGINS_PREINSTALL_DISABLED=true grafana/grafana:latest >/dev/null
for _ in $(seq 60); do curl -sf http://127.0.0.1:13000/api/health >/dev/null && exit 0; sleep 1; done
echo "Grafana did not start" >&2
exit 1
