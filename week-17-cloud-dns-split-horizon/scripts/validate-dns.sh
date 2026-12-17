#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")"
: "${TF_VAR_project_id:?Set the verified hub project}"
[[ ${1:-} =~ ^[1-7]$ ]] || exit 2
status=0
for side in producer consumer; do
  gcloud compute ssh "wk17-$side" --zone=us-central1-a --project="$TF_VAR_project_id" \
    --tunnel-through-iap --command="python3 - $1 $side" < probe.py || status=1
done
exit "$status"
