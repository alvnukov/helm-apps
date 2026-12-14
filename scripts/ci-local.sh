#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT_DIR}"

RUN_SNAPSHOT=1
RUN_CONTRACTS=1
RUN_API=1

usage() {
  cat <<'EOF'
Usage: scripts/ci-local.sh [options]

Runs local equivalent of .github/workflows/ci.yml:validate.

Options:
  --skip-snapshot   Skip snapshot checks (legacy tests snapshot and contracts snapshot).
  --skip-contracts  Skip contracts checks.
  --skip-api        Skip Kubernetes API compatibility checks.
  -h, --help        Show this help.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --skip-snapshot)
      RUN_SNAPSHOT=0
      shift
      ;;
    --skip-contracts)
      RUN_CONTRACTS=0
      shift
      ;;
    --skip-api)
      RUN_API=0
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage
      exit 2
      ;;
  esac
done

need_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "Missing required command: $1" >&2
    exit 1
  fi
}

need_cmd werf

if ! command -v kubeconform >/dev/null 2>&1; then
  echo "Missing required command: kubeconform" >&2
  echo "Install: https://github.com/yannh/kubeconform" >&2
  exit 1
fi

if [[ "${RUN_SNAPSHOT}" -eq 1 ]] && ! command -v zq >/dev/null 2>&1; then
  echo "Missing required command: zq" >&2
  exit 1
fi

APPS_VERSION_FILE="charts/helm-apps/templates/_apps-version.tpl"
TESTS_LOCK="tests/.helm/Chart.lock"
CONTRACTS_LOCK="tests/contracts/Chart.lock"

backup_file() {
  local file="$1"
  if [[ -f "${file}" ]]; then
    cp "${file}" "${file}.bak.ci-local"
  fi
}

restore_file() {
  local file="$1"
  if [[ -f "${file}.bak.ci-local" ]]; then
    mv "${file}.bak.ci-local" "${file}"
  fi
}

cleanup() {
  restore_file "${APPS_VERSION_FILE}"
  restore_file "${TESTS_LOCK}"
  restore_file "${CONTRACTS_LOCK}"
}
trap cleanup EXIT

backup_file "${APPS_VERSION_FILE}"
backup_file "${TESTS_LOCK}"
backup_file "${CONTRACTS_LOCK}"

echo "==> Set library version in ${APPS_VERSION_FILE}"
LIB_VERSION="$(sed -n '/version/{s/version: //;p;}' charts/helm-apps/Chart.yaml)"
sed -i.bak "s/_FLANT_APPS_LIBRARY_VERSION_/${LIB_VERSION}/" "${APPS_VERSION_FILE}"
rm -f "${APPS_VERSION_FILE}.bak"

echo "==> Update test chart dependencies"
werf helm dependency update tests/.helm

echo "==> Validate values schema"
werf helm lint tests/.helm --values tests/.helm/values.yaml

if [[ "${RUN_API}" -eq 1 ]]; then
  echo "==> Verify Kubernetes API compatibility"
  (cd tests && werf render --dev \
    --set "global._includes.apps-defaults.enabled=true" \
    --env=prod \
    --kube-version 1.29.0) > /tmp/tests_k8s_129.yaml
  grep -q '^apiVersion: policy/v1$' /tmp/tests_k8s_129.yaml
  grep -q '^apiVersion: batch/v1$' /tmp/tests_k8s_129.yaml
  grep -q '^apiVersion: autoscaling/v2$' /tmp/tests_k8s_129.yaml
  ! grep -q '^apiVersion: policy/v1beta1$' /tmp/tests_k8s_129.yaml
  ! grep -q '^apiVersion: batch/v1beta1$' /tmp/tests_k8s_129.yaml
  ! grep -q '^apiVersion: autoscaling/v2beta2$' /tmp/tests_k8s_129.yaml
  kubeconform -strict -summary -ignore-missing-schemas -kubernetes-version 1.29.0 /tmp/tests_k8s_129.yaml

  (cd tests && werf render --dev \
    --set "global._includes.apps-defaults.enabled=true" \
    --env=prod \
    --kube-version 1.20.15) > /tmp/tests_k8s_120.yaml
  grep -q '^apiVersion: policy/v1beta1$' /tmp/tests_k8s_120.yaml
  grep -q '^apiVersion: batch/v1beta1$' /tmp/tests_k8s_120.yaml
  grep -q '^apiVersion: autoscaling/v2beta2$' /tmp/tests_k8s_120.yaml
  ! grep -q '^apiVersion: autoscaling/v2$' /tmp/tests_k8s_120.yaml
  kubeconform -strict -summary -ignore-missing-schemas -kubernetes-version 1.20.15 /tmp/tests_k8s_120.yaml

  echo "==> Verify Kubernetes API gates across the compatibility range"
  helm dependency update tests/contracts >/dev/null
  for kube_version in 1.19.16 1.20.15 1.21.14 1.22.17 1.23.17 1.24.17 1.25.16 \
    1.26.15 1.27.16 1.28.15 1.29.0 1.30.0 1.31.0 1.34.0; do
    helm template contracts tests/contracts \
      --set global.env=production \
      --kube-version "${kube_version}" > "/tmp/contracts_gates_${kube_version}.yaml"
    ruby scripts/verify-kube-gates.rb \
      --file "/tmp/contracts_gates_${kube_version}.yaml" \
      --kube-version "${kube_version}"
    # Two fixture groups are excluded from schema validation:
    # - the envlike ones are deliberately invalid input shapes (CI disables them
    #   for server-side validation too);
    # - the raw escape hatches (podSpecExtra, extraFields, jobTemplateExtraSpec)
    #   pass through untouched by design, so they carry modern fields into old
    #   schemas on purpose.
    helm template contracts tests/contracts \
      --set global.env=production \
      --kube-version "${kube_version}" \
      --set "apps-stateless.compat-native-list-envlike-default.enabled=false" \
      --set "apps-stateless.compat-native-list-envlike-dev.enabled=false" \
      --set "apps-stateless.compat-service.podSpecExtra=null" \
      --set "apps-stateless.compat-service.containers.main.extraFields=null" \
      --set "apps-jobs.compat-job.jobTemplateExtraSpec=null" \
      | kubeconform -strict -summary -ignore-missing-schemas \
        -kubernetes-version "${kube_version}" -
  done
fi

if [[ "${RUN_SNAPSHOT}" -eq 1 ]]; then
  echo "==> Render snapshot check"
  (
    cd tests
    if source "$(werf ci-env github --as-file)" >/dev/null 2>&1; then
      echo "Using werf ci-env github context."
    else
      echo "Cannot load werf ci-env github context; using local context."
    fi

    ruby ../scripts/validate-yaml-stream.rb test_render.yaml
    werf render --dev --set "global._includes.apps-defaults.enabled=true" --env=prod | sed '/werf.io\//d' > test_render_check.yaml
    ruby ../scripts/validate-yaml-stream.rb test_render_check.yaml

    # These chart-level labels are volatile for this snapshot and are not part of library behavior contract.
    zq --input-format yaml --doc-mode all --output-format yaml \
      'del(.metadata.labels.app, .metadata.labels.chart, .metadata.labels.repo)' \
      test_render.yaml > /tmp/tests_snapshot_expected.normalized.yaml
    zq --input-format yaml --doc-mode all --output-format yaml \
      'del(.metadata.labels.app, .metadata.labels.chart, .metadata.labels.repo)' \
      test_render_check.yaml > /tmp/tests_snapshot_check.normalized.yaml

    ../scripts/semantic-yaml-diff-zq.sh \
      /tmp/tests_snapshot_expected.normalized.yaml \
      /tmp/tests_snapshot_check.normalized.yaml \
      "tests snapshot"
  )
fi

if [[ "${RUN_CONTRACTS}" -eq 1 ]]; then
  echo "==> Entity coverage checks"
  bash scripts/check-entity-coverage.sh

  echo "==> Contract checks"
  if [[ "${RUN_SNAPSHOT}" -eq 1 ]]; then
    bash scripts/check-contracts.sh
  else
    bash scripts/check-contracts.sh --skip-snapshot
  fi

  echo "==> Property-based fuzz checks"
  bash scripts/fuzz-contracts.sh --iterations 20 --seed 20260216

  echo "==> Review regression checks"
  bash scripts/check-regressions.sh
  ruby scripts/check-upgrade.rb
fi

echo "Local CI validate checks passed."
