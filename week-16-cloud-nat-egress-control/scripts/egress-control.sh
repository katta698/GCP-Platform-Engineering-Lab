#!/usr/bin/env bash
# Show that a NAT gateway gives egress, and does not control it.
#
#   ./scripts/egress-control.sh                    # measure, then restore
#   ./scripts/egress-control.sh --json out.json
#
# Run from the probe's project, with the proxy already applied
# (enable_proxy = true). Every request below is made FROM the probe, which has
# no external IP of its own.
#
# Three stages. The one variable is which way out exists:
#
#   nat         direct egress via Cloud NAT          both hosts reachable
#   proxy       same two hosts through the proxy      policy decides
#   nat-gone    NAT deleted, proxy still up           what is left
#
# The third stage is the honest one. A proxy that sits beside an open NAT is
# advice, not a control - the same shape as Week 15's load balancer with a
# second door. Deleting the NAT is what makes the proxy the only way out.
#
# The NAT gateway is recreated in a trap on every path out, including Ctrl-C.
set -uo pipefail

PROJECT="${PROJECT:-katta698-gcp-net-hub}"
REGION="${REGION:-us-central1}"
ROUTER="${ROUTER:-wk16-router}"
NAT="${NAT:-wk16-nat}"
PROBE="${PROBE:-wk16-probe}"
ZONE="${ZONE:-${REGION}-a}"
SUBNET_LINK="${SUBNET_LINK:-}"
APPROVED="${APPROVED:-example.com}"
UNAPPROVED="${UNAPPROVED:-neverssl.com}"
JSON=""
[[ "${1:-}" == "--json" ]] && JSON="${2:?--json needs a path}"

say() { printf '[%s] %s\n' "$(date -u +%H:%M:%S)" "$*"; }
g() { gcloud "$@" 2>/dev/null | tr -d '\r'; }

SWP_IP="$(g network-services gateways describe wk16-swp --location="$REGION" \
          --project="$PROJECT" --format='value(addresses[0])')"
[[ -n "$SWP_IP" ]] || { echo "Could not resolve the Secure Web Proxy address. Is enable_proxy = true?" >&2; exit 1; }
[[ -n "$SUBNET_LINK" ]] || SUBNET_LINK="$(g compute networks subnets describe dev-us-central1 \
          --region="$REGION" --project="$PROJECT" --format='value(selfLink)')"
[[ -n "$SUBNET_LINK" ]] || { echo "Could not resolve the probe subnet self-link." >&2; exit 1; }
say "secure web proxy: ${SWP_IP}"
say "approved host:    ${APPROVED}"
say "unapproved host:  ${UNAPPROVED}"

# curl already prints 000 when the connection never opens. A `|| echo 000`
# fallback yields "000000" - Week 14 shipped that and it passed only because
# the comparison happened to be != "200". Take the last three characters.
#
# The command is built once and both echoed and executed from the same string,
# so what a reader sees cannot differ from what ran.
on_probe() {
  local cmd="$1" out
  out="$(g compute ssh "$PROBE" --zone="$ZONE" --project="$PROJECT" \
         --tunnel-through-iap --command="$cmd" 2>/dev/null)"
  printf '%s' "${out: -3}"
}

direct()  { on_probe "curl -s -o /dev/null --max-time 12 -w '%{http_code}' http://$1/"; }
viaproxy() { on_probe "curl -s -o /dev/null --max-time 12 -w '%{http_code}' --proxy http://${SWP_IP}:443 http://$1/"; }

nat_exists() {
  [[ -n "$(g compute routers nats list --router="$ROUTER" --region="$REGION" \
           --project="$PROJECT" --format='value(name)' | grep -x "$NAT")" ]]
}

restore_nat() {
  if ! nat_exists; then
    say "restoring ${NAT}"
    gcloud compute routers nats create "$NAT" --router="$ROUTER" --region="$REGION" \
      --project="$PROJECT" --nat-custom-subnet-ip-ranges="$SUBNET_LINK" \
      --auto-allocate-nat-external-ips --enable-logging --quiet >/dev/null 2>&1 \
      && say "restored" || say "WARNING: could not restore ${NAT} - do it by hand"
  fi
}
trap restore_nat EXIT INT TERM

# ---- stage 1: NAT only -----------------------------------------------------
say "stage 1: direct egress, Cloud NAT in place"
N_OK="$(direct "$APPROVED")"
N_BAD="$(direct "$UNAPPROVED")"
say "  approved -> ${N_OK}   unapproved -> ${N_BAD}"

if [[ "$N_OK" != "200" || "$N_BAD" != "200" ]]; then
  echo "ABORT: with NAT in place both hosts should be reachable (got ${N_OK} and ${N_BAD})." >&2
  echo "If egress is already restricted there is no gap to demonstrate, and the" >&2
  echo "rest of this script would be measuring something other than the claim." >&2
  exit 1
fi

# ---- stage 2: through the proxy -------------------------------------------
say "stage 2: same two hosts, through the proxy"
P_OK="$(viaproxy "$APPROVED")"
P_BAD="$(viaproxy "$UNAPPROVED")"
say "  approved -> ${P_OK}   unapproved -> ${P_BAD}"

# ---- stage 3: remove the NAT, leaving the proxy ---------------------------
say "stage 3: deleting ${NAT} so the proxy is the only way out"
gcloud compute routers nats delete "$NAT" --router="$ROUTER" --region="$REGION" \
  --project="$PROJECT" --quiet >/dev/null 2>&1 \
  || { echo "could not delete the NAT gateway" >&2; exit 1; }
sleep 30
G_DIRECT="$(direct "$APPROVED")"
G_PROXY="$(viaproxy "$APPROVED")"
say "  direct -> ${G_DIRECT}   via proxy -> ${G_PROXY}"

restore_nat
sleep 30
R_OK="$(direct "$APPROVED")"
say "stage 4: NAT restored, direct -> ${R_OK}"

echo
echo "RESULT"
echo "  With Cloud NAT in place the probe reached BOTH hosts (${N_OK}, ${N_BAD})."
echo "  A gateway that gives a workload the internet has not decided anything"
echo "  about where it may go."
echo "  Through the proxy the approved host answered ${P_OK} and the unapproved"
echo "  one ${P_BAD} - the policy, not the gateway, is the control."
echo "  With the NAT deleted, direct egress was ${G_DIRECT} and the proxy path"
echo "  was ${G_PROXY}."
if [[ "$G_DIRECT" != "200" && "$P_BAD" != "200" && "$P_OK" == "200" ]]; then
  echo "  So the control only becomes unavoidable once the open path is gone."
  RC=0
else
  echo "  NOT the expected shape. Do not write this up as a finding until the"
  echo "  numbers above are understood - an unexpected result is a question,"
  echo "  not a conclusion."
  RC=1
fi

if [[ -n "$JSON" ]]; then
  cat > "$JSON" <<EOF
{
  "proxy": "${SWP_IP}",
  "approved_host": "${APPROVED}",
  "unapproved_host": "${UNAPPROVED}",
  "nat_only":  { "approved": "${N_OK}",     "unapproved": "${N_BAD}" },
  "via_proxy": { "approved": "${P_OK}",     "unapproved": "${P_BAD}" },
  "nat_gone":  { "direct":   "${G_DIRECT}", "via_proxy":  "${G_PROXY}" },
  "restored":  { "direct":   "${R_OK}" }
}
EOF
  say "written to ${JSON}"
fi
exit "$RC"
