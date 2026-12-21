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
for img in ckad/web:2.1 ckad/web:latest-staging ckad/web:latest; do
  timeout 30 podman rmi -f -i "$img" >/dev/null 2>&1 || true
  cand_podman rmi -f -i "$img" >/dev/null 2>&1 || true
done

rm -rf "$DIR"
mkdir -p "$DIR/build" "$STATE"
cat > "$DIR/build/Dockerfile" <<'DOCKERFILE'
FROM docker.io/library/busybox:1.37
ARG APP_ENV
ENV APP_ENV=$APP_ENV
CMD ["sh", "-c", "echo \"env $APP_ENV\"; while true; do sleep 3600; done"]
DOCKERFILE
cp "$DIR/build/Dockerfile" "$STATE/m2-1-Dockerfile.orig"
chown -R candidate:candidate "$DIR"
echo "Environment ready: /opt/course/1/build/Dockerfile (ARG APP_ENV), no image ckad/web and no file web-2.1.tar"
