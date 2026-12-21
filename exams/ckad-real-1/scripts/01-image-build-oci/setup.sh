#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
DIR=/opt/course/1
STATE=/var/lib/k16s-ckad

# podman in the rootless store of user candidate (only when that store exists).
cand_podman() {
  local uid env
  uid=$(id -u candidate 2>/dev/null) || return 0
  [[ -d /home/candidate/.local/share/containers/storage ]] || return 0
  env=(HOME=/home/candidate)
  [[ -d /run/user/$uid ]] && env+=("XDG_RUNTIME_DIR=/run/user/$uid")
  (cd / && timeout 30 runuser -u candidate -- env "${env[@]}" podman "$@")
}

# Remove an earlier attempt from the root store and from the store of candidate.
timeout 30 podman rm -f -i api-v2 >/dev/null 2>&1 || true
cand_podman rm -f -i api-v2 >/dev/null 2>&1 || true
for img in ckad/api:v2 ckad/api:v1 ckad/api:latest; do
  timeout 30 podman rmi -f -i "$img" >/dev/null 2>&1 || true
  cand_podman rmi -f -i "$img" >/dev/null 2>&1 || true
done

rm -rf "$DIR"
mkdir -p "$DIR/image" "$STATE"
cat > "$DIR/image/Dockerfile" <<'EOF'
FROM docker.io/library/busybox:1.37
ENV APP_VERSION=v1
CMD ["sh", "-c", "echo \"app version $APP_VERSION\"; while true; do sleep 3600; done"]
EOF
cp "$DIR/image/Dockerfile" "$STATE/1-Dockerfile.orig"
chown -R candidate:candidate "$DIR"
echo "Environment ready: /opt/course/1/image/Dockerfile (APP_VERSION=v1), no image ckad/api and no container api-v2"
