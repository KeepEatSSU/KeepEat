#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

trap 'rm -f release/backend.env release/db.env release/deploy.env' EXIT
if [ -s release/deploy.env ]; then
  set -a
  . release/deploy.env
  set +a
fi

: "${IMAGE_TAG:?IMAGE_TAG is required}"
IMAGE_REPO="${IMAGE_REPO:-ghcr.io/keepeatssu/keepeat-backend}"
OVERLAY="${OVERLAY:-app}"
NAMESPACE="${NAMESPACE:-keepeat}"
ROLLOUT_TIMEOUT="${ROLLOUT_TIMEOUT:-420s}"
APP_LABEL="app.kubernetes.io/name=keepeat-backend"
export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/config}"

image="${IMAGE_REPO}:${IMAGE_TAG}"

if [ ! -f "${OVERLAY}/kustomization.yaml" ]; then
  echo "${OVERLAY} 구성이 없습니다" >&2
  exit 1
fi

for env_file in release/backend.env release/db.env; do
  if [ ! -s "$env_file" ]; then
    echo "$env_file 파일이 없습니다" >&2
    exit 1
  fi
done

if [ -n "${REGISTRY_USER:-}" ] && [ -n "${REGISTRY_TOKEN:-}" ]; then
  sudo k3s crictl pull --creds "${REGISTRY_USER}:${REGISTRY_TOKEN}" "$image"
fi

env_checksum="$(sha256sum release/backend.env | cut -d' ' -f1)"

cat > release/kustomization.yaml <<EOF
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
namespace: ${NAMESPACE}
resources:
  - ../${OVERLAY}
images:
  - name: ghcr.io/keepeatssu/keepeat-backend
    newName: ${IMAGE_REPO}
    newTag: ${IMAGE_TAG}
secretGenerator:
  - name: keepeat-backend-env
    envs:
      - backend.env
  - name: keepeat-db
    envs:
      - db.env
generatorOptions:
  disableNameSuffixHash: true
patches:
  - target:
      kind: Deployment
      name: keepeat-backend
    patch: |-
      - op: replace
        path: /spec/template/metadata/annotations/checksum~1env
        value: "${env_checksum}"
EOF

echo "배포 시작: ${image} (${OVERLAY})"
kubectl apply -k release
kubectl -n "$NAMESPACE" rollout status statefulset/postgres --timeout=300s
kubectl -n "$NAMESPACE" rollout status deployment/redis --timeout=300s

if ! kubectl -n "$NAMESPACE" rollout status deployment/keepeat-backend --timeout="$ROLLOUT_TIMEOUT"; then
  echo "새 버전이 준비되지 않았습니다. 이전 버전으로 되돌립니다" >&2
  kubectl -n "$NAMESPACE" get pods -o wide || true
  kubectl -n "$NAMESPACE" get events --sort-by=.lastTimestamp | tail -n 25 || true
  not_ready="$(kubectl -n "$NAMESPACE" get pods -l "$APP_LABEL" --no-headers | awk '{split($2, r, "/"); if (r[1] != r[2]) print $1}')"
  for pod in $not_ready; do
    kubectl -n "$NAMESPACE" logs "$pod" --all-containers --prefix --tail=120 || true
  done
  kubectl -n "$NAMESPACE" rollout undo deployment/keepeat-backend || true
  kubectl -n "$NAMESPACE" rollout status deployment/keepeat-backend --timeout=180s || true
  exit 1
fi

kubectl -n "$NAMESPACE" get deployment/keepeat-backend -o wide
echo "배포 완료: ${image}"
