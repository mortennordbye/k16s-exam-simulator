#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
DIR=/opt/course/1

# podman in the root store or in the rootless store of user candidate.
pm() {
  local store=$1 uid env
  shift
  if [[ $store == root ]]; then
    timeout 8 podman "$@"
    return
  fi
  uid=$(id -u candidate 2>/dev/null) || return 1
  [[ -d /home/candidate/.local/share/containers/storage ]] || return 1
  env=(HOME=/home/candidate)
  [[ -d /run/user/$uid ]] && env+=("XDG_RUNTIME_DIR=/run/user/$uid")
  (cd / && timeout 8 runuser -u candidate -- env "${env[@]}" podman "$@")
}

# Collect the facts from both stores first. The image ID is the digest of the image config.
IDS=""
ENV_OK=no
TAGS_OK=no
for s in root candidate; do
  id=$(pm "$s" image inspect --format '{{.Id}}' ckad/web:2.1 2>/dev/null | head -n1)
  [[ -n "$id" ]] || continue
  IDS="$IDS $id"
  env_json=$(pm "$s" image inspect --format '{{json .Config.Env}}' ckad/web:2.1 2>/dev/null)
  grep -q '"APP_ENV=staging"' <<< "$env_json" && ENV_OK=yes
  id2=$(pm "$s" image inspect --format '{{.Id}}' ckad/web:latest-staging 2>/dev/null | head -n1)
  [[ "$id2" == "$id" ]] && TAGS_OK=yes
done

if ! python3 -c '
import sys
new = [" ".join(l.split()) for l in open(sys.argv[1]).read().splitlines() if l.strip()]
old = [" ".join(l.split()) for l in open(sys.argv[2]).read().splitlines() if l.strip()]
assert new == old
' "$DIR/build/Dockerfile" /var/lib/k16s-ckad/m2-1-Dockerfile.orig 2>/dev/null; then
  echo "FAIL: /opt/course/1/build/Dockerfile was changed or removed"
  exit 1
fi

if [[ -z "$IDS" || $ENV_OK != yes ]]; then
  echo "FAIL: image ckad/web:2.1 does not exist (root or candidate store) or was not built with APP_ENV=staging"
  exit 1
fi

if [[ $TAGS_OK != yes ]]; then
  echo "FAIL: tag ckad/web:latest-staging does not exist or is not the same image ID as ckad/web:2.1"
  exit 1
fi

if ! python3 -c '
import sys, json, tarfile
path = sys.argv[1]
names = {"ckad/web:2.1", "localhost/ckad/web:2.1", "docker.io/ckad/web:2.1", "docker.io/library/ckad/web:2.1"}
t = tarfile.open(path)
mem = {}
for m in t.getmembers():
    n = m.name[2:] if m.name.startswith("./") else m.name
    mem[n] = m
def read(n):
    return t.extractfile(mem[n]).read()
ok = False
for e in json.loads(read("manifest.json")):
    if not set(e.get("RepoTags") or []) & names:
        continue
    cfg = json.loads(read(e["Config"]))
    if "APP_ENV=staging" in ((cfg.get("config") or {}).get("Env") or []):
        ok = True
assert ok
' "$DIR/web-2.1.tar" 2>/dev/null; then
  echo "FAIL: /opt/course/1/web-2.1.tar is not a docker-archive (manifest.json) that holds image ckad/web:2.1 built with APP_ENV=staging"
  exit 1
fi

echo "PASS: image ckad/web:2.1 = ckad/web:latest-staging, built with APP_ENV=staging and saved as docker-archive"
