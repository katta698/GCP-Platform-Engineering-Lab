#!/usr/bin/env bash
set -euo pipefail
: "${TF_VAR_project_id:?Set the verified lab project}"
project=$TF_VAR_project_id
[[ $(gcloud projects describe "$project" --format='value(projectId)') == "$project" ]]
[[ $(gcloud compute networks describe hub --project="$project" --format='value(name)') == hub ]]
failed=0
for resource in 'dns managed-zones' 'compute instances' 'compute disks' 'compute addresses' 'compute firewall-rules' 'compute networks subnets' 'compute networks'; do
  read -ra args <<< "$resource"
  names=$(gcloud "${args[@]}" list --project="$project" --format='value(name)')
  if grep -q '^wk17-' <<< "$names"; then
    echo "Found Week 17 resources in $resource"
    failed=1
  else
    echo "No wk17- names in $resource"
  fi
done
exit "$failed"
