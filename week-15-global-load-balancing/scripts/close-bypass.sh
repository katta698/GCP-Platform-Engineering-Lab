#!/usr/bin/env bash
# Show that a WAF only protects the door it stands in front of.
#
#   ./scripts/close-bypass.sh                  # measure, then reopen
#   ./scripts/close-bypass.sh --json out.json
#
# Cloud Armor is attached to the backend SERVICE, so it sees traffic that
# arrives through the load balancer and nothing else. The backend VM also has
# an external address. The same request therefore gets two different answers
# depending only on where it was sent.
#
# Three stages, one variable - the firewall rule's source ranges:
#   open    0.0.0.0/0                      LB refuses the attack, the VM serves it
#   closed  Google's LB and health ranges  LB unchanged, direct unreachable
#   open    restored
#
# 130.211.0.0/22 and 35.191.0.0/16 are the ranges Google's load balancer and
# health checks come from. Narrowing to those is what "only reachable through
# the load balancer" means in practice.
#
# The rule is widened again in a trap on every path out, including Ctrl-C.
set -uo pipefail

PROJECT="${PROJECT:-katta698-gcp-net-hub}"
REGION="${REGION:-us-central1}"
RULE="${RULE:-wk15-allow-http}"
LB_PROXY_RANGES="130.211.0.0/22,35.191.0.0/16"
OPEN_RANGES="0.0.0.0/0"
ATTACK="/?id=1%27%20OR%20%271%27%3D%271"
JSON=""
[[ "${1:-}" == "--json" ]] && JSON="${2:?--json needs a path}"

say() { printf '[%s] %s\n' "$(date -u +%H:%M:%S)" "$*"; }
g() { gcloud "$@" 2>/dev/null | tr -d '\r'; }

LB_IP="$(g compute addresses describe wk15-lb-ip --global --project="$PROJECT" --format='value(address)')"
VM_IP="$(g compute instances list --project="$PROJECT" --filter='name~^wk15-app' --format='value(EXTERNAL_IP)' | head -1)"
[[ -n "$LB_IP" && -n "$VM_IP" ]] || { echo "Could not resolve the LB address or the backend's external IP." >&2; exit 1; }
say "load balancer: http://${LB_IP}"
say "backend's own address: http://${VM_IP}"

widen() {
  local cur
  cur="$(g compute firewall-rules describe "$RULE" --project="$PROJECT" --format='value(sourceRanges)')"
  if [[ "$cur" != *"0.0.0.0/0"* ]]; then
    say "restoring ${RULE} to ${OPEN_RANGES}"
    gcloud compute firewall-rules update "$RULE" --project="$PROJECT" \
      --source-ranges="$OPEN_RANGES" --quiet >/dev/null 2>&1 \
      && say "restored" || say "WARNING: could not restore ${RULE}"
  fi
}
trap widen EXIT INT TERM

# curl already prints 000 when the connection never opens AND exits non-zero.
# A `|| echo 000` fallback therefore yields "000000", which Week 14's script
# did too - it passed only because the comparison happened to be != "200".
# Take the last three characters and the two cases collapse correctly.
code() {
  local out
  out="$(curl -s -o /dev/null --max-time 15 -w '%{http_code}' "$1" 2>/dev/null)"
  printf '%s' "${out: -3}"
}

three() {
  local label="$1" lb_attack lb_ok direct
  lb_attack="$(code "http://${LB_IP}${ATTACK}")"
  lb_ok="$(code "http://${LB_IP}/")"
  direct="$(code "http://${VM_IP}${ATTACK}")"
  # To stderr: the caller captures stdout for the values, so a log line here
  # would be swallowed and the per-stage numbers would survive nowhere.
  say "${label}: LB+attack -> ${lb_attack}   LB normal -> ${lb_ok}   direct -> ${direct}" >&2
  echo "${lb_attack} ${lb_ok} ${direct}"
}

say "stage 1: firewall open to the world"
read -r O_ATT O_OK O_DIR <<<"$(three 'open' | tail -1)"

if [[ "$O_ATT" != "403" ]]; then
  echo "ABORT: the load balancer returned ${O_ATT} for the attack, not 403." >&2
  echo "Cloud Armor is not blocking, so there is no protection to compare." >&2
  exit 1
fi
if [[ "$O_DIR" != "200" ]]; then
  echo "ABORT: the direct request returned ${O_DIR}, not 200. If the backend is" >&2
  echo "already unreachable there is no bypass to close." >&2
  exit 1
fi

say "stage 2: narrowing ${RULE} to Google's load balancer ranges"
gcloud compute firewall-rules update "$RULE" --project="$PROJECT" \
  --source-ranges="$LB_PROXY_RANGES" --quiet >/dev/null 2>&1 \
  || { echo "could not narrow the firewall rule" >&2; exit 1; }
sleep 25
read -r C_ATT C_OK C_DIR <<<"$(three 'closed' | tail -1)"

widen
sleep 25
read -r R_ATT R_OK R_DIR <<<"$(three 'reopened' | tail -1)"

echo
if [[ "$C_DIR" != "200" && "$C_ATT" == "403" && "$C_OK" == "200" ]]; then
  echo "RESULT: with the firewall open, the same request was refused at the load"
  echo "  balancer (${O_ATT}) and served by the backend's own address (${O_DIR})."
  echo "  The WAF guarded one of two doors. Narrowing the firewall to Google's"
  echo "  load balancer ranges left the load-balanced paths unchanged"
  echo "  (attack ${C_ATT}, normal ${C_OK}) and closed the direct one (${C_DIR})."
  echo "  One rule, and the protection became unavoidable."
  RC=0
else
  echo "RESULT: NOT the expected outcome. open: attack=${O_ATT} normal=${O_OK} direct=${O_DIR};"
  echo "  closed: attack=${C_ATT} normal=${C_OK} direct=${C_DIR}. This is a failed"
  echo "  measurement, not a finding - do not write it up as one."
  RC=1
fi

if [[ -n "$JSON" ]]; then
  cat > "$JSON" <<EOF
{
  "load_balancer": "http://${LB_IP}",
  "backend_address": "http://${VM_IP}",
  "request": "${ATTACK}",
  "firewall_rule": "${RULE}",
  "open":     { "lb_attack": "${O_ATT}", "lb_normal": "${O_OK}", "direct": "${O_DIR}" },
  "narrowed": { "lb_attack": "${C_ATT}", "lb_normal": "${C_OK}", "direct": "${C_DIR}" },
  "reopened": { "lb_attack": "${R_ATT}", "lb_normal": "${R_OK}", "direct": "${R_DIR}" }
}
EOF
  say "written to ${JSON}"
fi
exit "$RC"
