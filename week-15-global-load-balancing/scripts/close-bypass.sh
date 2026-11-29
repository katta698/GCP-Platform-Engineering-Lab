#!/usr/bin/env bash
# Show that a WAF only protects the door it is standing in front of.
#
#   ./scripts/close-bypass.sh                  # measure, then reopen
#   ./scripts/close-bypass.sh --json out.json
#
# Cloud Armor "protects serverless NEGs when traffic is routed through a load
# balancer". A Cloud Run service also answers its own URL. So the same request
# can be refused at the load balancer and served at the backend, and the
# difference is not the request - it is which address it was sent to.
#
# Three stages, one variable:
#   open    ingress = all              LB blocks the attack, direct serves it
#   closed  ingress = internal-and-lb  LB unchanged, direct refused
#   open    restored
#
# Ingress is restored in a trap on every path out, so the service is left as
# it was found even on Ctrl-C or an exception.
set -uo pipefail

PROJECT="${PROJECT:-katta698-gcp-net-hub}"
REGION="${REGION:-us-central1}"
SERVICE="${SERVICE:-wk15-app}"
JSON=""
[[ "${1:-}" == "--json" ]] && JSON="${2:?--json needs a path}"

say() { printf '[%s] %s\n' "$(date -u +%H:%M:%S)" "$*"; }
g() { gcloud "$@" 2>/dev/null | tr -d '\r'; }

LB_IP="$(g compute addresses describe wk15-lb-ip --global --project="$PROJECT" --format='value(address)')"
RUN_URL="$(g run services describe "$SERVICE" --project="$PROJECT" --region="$REGION" --format='value(status.url)')"
[[ -n "$LB_IP" && -n "$RUN_URL" ]] || { echo "Could not resolve the LB address or the Cloud Run URL." >&2; exit 1; }
say "load balancer: http://${LB_IP}"
say "backend's own url: ${RUN_URL}"

# A request that the preconfigured SQL-injection ruleset should match. It is
# deliberately blatant: the point is whether the WAF is in the path, not how
# clever the signature is.
ATTACK="/?id=1%27%20OR%20%271%27%3D%271"

restore() {
  local cur
  cur="$(g run services describe "$SERVICE" --project="$PROJECT" --region="$REGION" --format='value(spec.template.metadata.annotations["run.googleapis.com/ingress"])')"
  if [[ "$cur" != "all" ]]; then
    say "restoring ingress to all"
    gcloud run services update "$SERVICE" --project="$PROJECT" --region="$REGION" \
      --ingress=all --quiet >/dev/null 2>&1 \
      && say "restored" || say "WARNING: could not restore ingress on ${SERVICE}"
  fi
}
trap restore EXIT INT TERM

code() {  # url -> http status, or 000 when the connection never completed
  curl -s -o /dev/null --max-time 15 -w '%{http_code}' "$1" 2>/dev/null || echo 000
}

both() {
  local label="$1" lb direct
  lb="$(code "http://${LB_IP}${ATTACK}")"
  direct="$(code "${RUN_URL}${ATTACK}")"
  say "${label}: via load balancer -> ${lb}   direct to backend -> ${direct}" >&2
  echo "${lb} ${direct}"
}

say "stage 1: ingress open"
read -r OPEN_LB OPEN_DIRECT <<<"$(both 'ingress open' | tail -1)"

if [[ "$OPEN_LB" != "403" ]]; then
  echo "ABORT: the load balancer returned ${OPEN_LB}, not 403. Cloud Armor is not" >&2
  echo "blocking the attack, so there is no protection to compare against." >&2
  exit 1
fi
if [[ "$OPEN_DIRECT" == "403" || "$OPEN_DIRECT" == "000" ]]; then
  echo "ABORT: the direct request returned ${OPEN_DIRECT}. If the backend is" >&2
  echo "already unreachable there is no bypass to close, and nothing to show." >&2
  exit 1
fi

say "stage 2: restricting ingress to internal and load balancer"
gcloud run services update "$SERVICE" --project="$PROJECT" --region="$REGION" \
  --ingress=internal-and-cloud-load-balancing --quiet >/dev/null 2>&1 \
  || { echo "could not change ingress" >&2; exit 1; }
# The change is not instant at the edge.
sleep 30
read -r SHUT_LB SHUT_DIRECT <<<"$(both 'ingress restricted' | tail -1)"

restore
sleep 20
read -r BACK_LB BACK_DIRECT <<<"$(both 'ingress reopened' | tail -1)"

echo
if [[ "$SHUT_LB" == "403" && "$SHUT_DIRECT" != "200" ]]; then
  echo "RESULT: with ingress open, the same request was refused at the load"
  echo "  balancer (${OPEN_LB}) and served by the backend (${OPEN_DIRECT}) - the WAF"
  echo "  guarded one of two doors. Restricting ingress left the load-balanced"
  echo "  path unchanged (${SHUT_LB}) and closed the direct one (${SHUT_DIRECT})."
  echo "  One setting, and the protection became load-bearing."
  RC=0
else
  echo "RESULT: NOT the expected outcome. open: lb=${OPEN_LB} direct=${OPEN_DIRECT};"
  echo "  restricted: lb=${SHUT_LB} direct=${SHUT_DIRECT}. This is a failed"
  echo "  measurement, not a finding - do not write it up as one."
  RC=1
fi

if [[ -n "$JSON" ]]; then
  cat > "$JSON" <<EOF
{
  "load_balancer": "http://${LB_IP}",
  "backend_url": "${RUN_URL}",
  "request": "${ATTACK}",
  "ingress_open":       { "via_lb": "${OPEN_LB}", "direct": "${OPEN_DIRECT}" },
  "ingress_restricted": { "via_lb": "${SHUT_LB}", "direct": "${SHUT_DIRECT}" },
  "ingress_reopened":   { "via_lb": "${BACK_LB}", "direct": "${BACK_DIRECT}" }
}
EOF
  say "written to ${JSON}"
fi
exit "$RC"
