#!/usr/bin/env bash
# Provision the SSH target and create its key pair without executing a Harness pipeline.
set +x
set -euo pipefail
umask 077

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NAMESPACE="${KUBE_NAMESPACE:-iacm-ansible-tidbit}"
CONTEXT="${KUBE_CONTEXT:-}"
KEY_DIR="${KEY_DIR:-${ROOT_DIR}/.secrets}"
PRIVATE_KEY="${KEY_DIR}/iacm_ansible_target"
PUBLIC_KEY="${PRIVATE_KEY}.pub"
TARGET=iacm-ansible-target

fail() { printf 'error: %s\n' "$*" >&2; exit 1; }

for tool in kubectl ssh-keygen; do
  command -v "${tool}" >/dev/null || fail "${tool} is required on PATH."
done
[[ "${NAMESPACE}" =~ ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ ]] || fail 'Invalid Kubernetes namespace.'

KUBE=(kubectl)
if [[ -n "${CONTEXT}" ]]; then
  KUBE+=(--context "${CONTEXT}")
fi
KUBE+=(--namespace "${NAMESPACE}")

# Verify the namespace before creating any local key material.
"${KUBE[@]}" get namespace "${NAMESPACE}" -o name >/dev/null ||
  fail "Namespace ${NAMESPACE} must exist and be accessible from the selected kubectl context."

mkdir -p "${KEY_DIR}"
chmod 700 "${KEY_DIR}"
if [[ -e "${PRIVATE_KEY}" ]]; then
  [[ -f "${PRIVATE_KEY}" ]] || fail "${PRIVATE_KEY} exists but is not a regular file."
  chmod 600 "${PRIVATE_KEY}"
  if [[ ! -e "${PUBLIC_KEY}" ]]; then
    ssh-keygen -y -f "${PRIVATE_KEY}" >"${PUBLIC_KEY}"
  fi
  [[ -f "${PUBLIC_KEY}" ]] || fail "${PUBLIC_KEY} exists but is not a regular file."
  printf 'Reusing the existing SSH key pair in %s.\n' "${KEY_DIR}"
else
  [[ ! -e "${PUBLIC_KEY}" ]] || fail "${PUBLIC_KEY} exists without its private key; move it away and retry."
  ssh-keygen -q -t ed25519 -N '' -C iacm-ansible-tidbit -f "${PRIVATE_KEY}"
  printf 'Created a new SSH key pair in %s.\n' "${KEY_DIR}"
fi

# Only the public key is sent to Kubernetes. The private key remains local
# until the user uploads it to Harness as a File secret.
sed -e "s|__SSH_PUBLIC_KEY__|$(<"${PUBLIC_KEY}")|" "${ROOT_DIR}/k8s/target.yaml" | "${KUBE[@]}" apply -f -
"${KUBE[@]}" rollout status "deployment/${TARGET}" --timeout=180s

cat <<EOF

Target ready.
  Host address: ${TARGET}.${NAMESPACE}.svc
  SSH user: ansible
  SSH port: 2222
  Private key: ${PRIVATE_KEY}

Upload the private key as a Harness File secret, then reference it from the
ansible_ssh_private_key_file secret variable on your IaCM inventory.
Do not commit or print the private key.
EOF
