#!/usr/bin/env bash
set -euo pipefail
export PATH=/usr/local/bin:/usr/bin:/bin
tag=${SSH_ORIGINAL_COMMAND:-}
k=(kubectl --kubeconfig=/home/diploma-deploy/.kube/config --request-timeout=12s -n diploma)
if [[ "$tag" == '@check' ]]; then
  "${k[@]}" get deployment diploma-app
  exit 0
fi
[[ "$tag" =~ ^[a-zA-Z0-9_][a-zA-Z0-9_.-]{0,127}$ ]] || exit 2
image="docker.io/splash63/diploma-app:$tag"
"${k[@]}" set image deployment/diploma-app "nginx=$image"
for attempt in {1..60}; do
  state=$("${k[@]}" get deployment diploma-app -o json)
  if jq -e --arg image "$image" '
    any(.spec.template.spec.containers[]; .name == "nginx" and .image == $image)
    and .status.observedGeneration == .metadata.generation
    and .spec.replicas == 3 and .status.updatedReplicas == 3
    and .status.availableReplicas == 3 and .status.replicas == 3
  ' <<<"$state" >/dev/null; then
    echo "Ready 3/3: $image"
    exit 0
  fi
  sleep 5
done
jq '.status' <<<"$state"
exit 1
