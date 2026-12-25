#!/usr/bin/env bash
set -euo pipefail
umask 077
cd "$(dirname "$0")"
host=155.212.128.141
key="$HOME/.ssh/diploma_actions"
remote=(ssh -o StrictHostKeyChecking=yes -o IdentitiesOnly=yes "root@$host")
k=(kubectl --kubeconfig="$HOME/.kube/config" --context=diploma-k8s -n diploma)
cluster=$("${k[@]}" config view --minify -o jsonpath='{.contexts[0].context.cluster}')
[[ "$cluster" == yc-managed-k8s-cat0eru26c0tp01sb733 ]] || exit 1
"${k[@]}" get deployment diploma-app
"${remote[@]}" 'set -e
command -v kubectl
command -v jq
systemctl is-active k8s-tunnel
if ! id diploma-deploy >/dev/null 2>&1; then
  useradd --create-home --shell /bin/bash --comment diploma-actions diploma-deploy
fi
test "$(getent passwd diploma-deploy | cut -d: -f5,6)" = "diploma-actions:/home/diploma-deploy"
install -d -m 700 -o diploma-deploy -g diploma-deploy /home/diploma-deploy/{.ssh,.kube}'
if [[ ! -e "$key" ]]; then
  ssh-keygen -q -t ed25519 -N '' -f "$key" -C diploma-actions
fi
"${k[@]}" apply -f rbac.yaml
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
"${k[@]}" config view --minify --flatten --raw -o jsonpath='{.clusters[0].cluster.certificate-authority-data}' | base64 -d > "$tmp/ca.crt"
kubectl --kubeconfig="$tmp/config" config set-cluster diploma --server=https://127.0.0.1:26443 --tls-server-name=192.168.10.8 --certificate-authority="$tmp/ca.crt" --embed-certs=true
kubectl --kubeconfig="$tmp/config" config set-context diploma --cluster=diploma --user=deploy --namespace=diploma
kubectl --kubeconfig="$tmp/config" config use-context diploma
"${k[@]}" create token diploma-deploy --duration=24h > "$tmp/token"
kubectl --kubeconfig="$tmp/config" config view --raw -o json | jq --rawfile token "$tmp/token" '.users=[{"name":"deploy","user":{"token":($token|rtrimstr("\n"))}}]' > "$tmp/deploy.json"
"${remote[@]}" 'install -m 755 /dev/stdin /usr/local/bin/diploma-release' < deploy.sh
"${remote[@]}" 'install -m 600 -o diploma-deploy -g diploma-deploy /dev/stdin /home/diploma-deploy/.kube/config' < "$tmp/deploy.json"
printf 'restrict,command="/usr/local/bin/diploma-release" %s\n' "$(cat "$key.pub")" |
  "${remote[@]}" 'install -m 600 -o diploma-deploy -g diploma-deploy /dev/stdin /home/diploma-deploy/.ssh/authorized_keys'
"${remote[@]}" 'cat /etc/ssh/ssh_host_ed25519_key.pub' | awk -v host="$host" '{print host, $1, $2}' > "$key.known_hosts"
ssh -T -i "$key" -o BatchMode=yes -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile="$key.known_hosts" "diploma-deploy@$host" @check
