#!/usr/bin/env bash
set -euo pipefail

K3S_VERSION="${K3S_VERSION:-v1.37.3+k3s1}"
CERT_MANAGER_VERSION="${CERT_MANAGER_VERSION:-v1.21.3}"
POD_CIDR="${POD_CIDR:-10.42.0.0/16}"
RULES_FILE=/etc/iptables/rules.v4
HERE="$(cd "$(dirname "$0")" && pwd)"

if [ -f "$RULES_FILE" ] && ! sudo grep -q 'k3s pods' "$RULES_FILE"; then
  sudo cp --update=none "$RULES_FILE" "$RULES_FILE.orig"
  sudo sed -i \
    -e "/^-A INPUT -j REJECT/i -A INPUT -s ${POD_CIDR} -m comment --comment \"k3s pods to host\" -j ACCEPT" \
    -e "/^-A FORWARD -j REJECT/i -A FORWARD -s ${POD_CIDR} -m comment --comment \"k3s pods\" -j ACCEPT\n-A FORWARD -d ${POD_CIDR} -m comment --comment \"k3s pods\" -j ACCEPT" \
    "$RULES_FILE"
  sudo sh -c "iptables-restore < $RULES_FILE"
fi

if ! command -v k3s >/dev/null 2>&1; then
  sudo mkdir -p /etc/rancher/k3s
  printf 'secrets-encryption: true\nwrite-kubeconfig-mode: "0600"\n' | sudo tee /etc/rancher/k3s/config.yaml >/dev/null
  curl -sfL https://get.k3s.io -o /tmp/k3s-install.sh
  INSTALL_K3S_VERSION="$K3S_VERSION" sh /tmp/k3s-install.sh
  rm -f /tmp/k3s-install.sh
fi

mkdir -p "$HOME/.kube"
sudo cp /etc/rancher/k3s/k3s.yaml "$HOME/.kube/config"
sudo chown "$(id -u):$(id -g)" "$HOME/.kube/config"
chmod 600 "$HOME/.kube/config"
export KUBECONFIG="$HOME/.kube/config"

for _ in $(seq 1 60); do
  if [ -n "$(kubectl get nodes -o name 2>/dev/null)" ]; then
    break
  fi
  sleep 3
done
kubectl wait --for=condition=Ready node --all --timeout=180s
kubectl apply -f "$HERE/traefik-config.yaml"

kubectl apply -f "https://github.com/cert-manager/cert-manager/releases/download/${CERT_MANAGER_VERSION}/cert-manager.yaml"
for deployment in cert-manager cert-manager-cainjector cert-manager-webhook; do
  kubectl -n cert-manager rollout status "deployment/${deployment}" --timeout=300s
done

for _ in $(seq 1 30); do
  if kubectl apply -f "$HERE/cluster-issuer.yaml"; then
    break
  fi
  sleep 5
done
kubectl wait --for=condition=Ready clusterissuer/letsencrypt-prod --timeout=120s
