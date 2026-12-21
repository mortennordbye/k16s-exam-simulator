#!/usr/bin/env bash
# CKAD extras: tools that the CKAD mocks (exams/ckad-real-*) use.
# - podman, plus podman-docker so that "docker" works too (real exam reports name both).
#   Not docker-ce: dockerd changes the iptables FORWARD policy, which can break pod traffic.
# - podman pulls Docker Hub images through mirror.gcr.io, like containerd (registry-mirror.sh).
# - Traefik as the Ingress controller, IngressClass "traefik", HTTP on NodePort 30080,
#   so that "curl through the Ingress" checks work.
# Idempotent. The cks profile runs this script, so the CKS lab has both.
set -euo pipefail
source "$(dirname "$0")/../lib.sh"

log_step "CKAD profile extras"
export KUBECONFIG=/etc/kubernetes/admin.conf

# ── podman + docker command ────────────────────────────────────────────────
# apt_install uses --no-install-recommends, so name what podman needs for rootless use
# (uidmap, slirp4netns) and for container networks (netavark, aardvark-dns).
PODMAN_PKGS=(podman podman-docker uidmap slirp4netns netavark aardvark-dns)
if ! dpkg -s "${PODMAN_PKGS[@]}" >/dev/null 2>&1; then
  apt_install "${PODMAN_PKGS[@]}"
  log_ok "podman $(podman --version | awk '{print $3}') and podman-docker installed"
else
  log_skip "podman"
fi
# No "emulate Docker CLI" notice on each docker command.
mkdir -p /etc/containers && touch /etc/containers/nodocker

if [[ ! -f /etc/containers/registries.conf.d/50-k16s-mirror.conf ]]; then
  mkdir -p /etc/containers/registries.conf.d
  cat > /etc/containers/registries.conf.d/50-k16s-mirror.conf <<'EOF'
unqualified-search-registries = ["docker.io"]

[[registry]]
prefix = "docker.io"
location = "registry-1.docker.io"

[[registry.mirror]]
location = "mirror.gcr.io"
EOF
  log_ok "podman uses mirror.gcr.io for Docker Hub"
else
  log_skip "podman registry mirror"
fi

# ── Traefik Ingress controller ─────────────────────────────────────────────
# Chart 43.3.1 = Traefik v3.8.2. Pinned: chart value names change between majors.
TRAEFIK_CHART_VERSION="43.3.1"
if ! helm status traefik -n traefik >/dev/null 2>&1; then
  helm repo add traefik https://traefik.github.io/charts >/dev/null 2>&1 || true
  helm repo update traefik >/dev/null
  helm upgrade --install traefik traefik/traefik --version "${TRAEFIK_CHART_VERSION}" -n traefik --create-namespace \
    --set ingressClass.enabled=true \
    --set ingressClass.name=traefik \
    --set ingressClass.isDefaultClass=false \
    --set service.spec.type=NodePort \
    --set ports.web.nodePort=30080 \
    --set ports.websecure.nodePort=30443 \
    --wait --timeout 5m >/dev/null
  log_ok "Traefik installed (IngressClass traefik, http://<node>:30080)"
else
  log_skip "Traefik"
fi

log_ok "CKAD profile configured"
