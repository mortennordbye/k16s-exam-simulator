#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
DIR=/opt/course/1
IMG=ckad/api:v2

# podman in the root store or in the rootless store of user candidate.
pm() {
  local store=$1 uid env
  shift
  if [[ $store == root ]]; then
    timeout 30 podman "$@"
    return
  fi
  uid=$(id -u candidate 2>/dev/null) || return 1
  [[ -d /home/candidate/.local/share/containers/storage ]] || return 1
  env=(HOME=/home/candidate)
  [[ -d /run/user/$uid ]] && env+=("XDG_RUNTIME_DIR=/run/user/$uid")
  (cd / && timeout 30 runuser -u candidate -- env "${env[@]}" podman "$@")
}

# Collect the facts from both stores first. The image ID is the digest of the image config.
IDS=""
ENV_OK=no
RUN_OK=no
for s in root candidate; do
  id=$(pm "$s" image inspect --format '{{.Id}}' "$IMG" 2>/dev/null | head -n1)
  [[ -n "$id" ]] || continue
  IDS="$IDS $id"
  env_json=$(pm "$s" image inspect --format '{{json .Config.Env}}' "$IMG" 2>/dev/null)
  grep -q '"APP_VERSION=v2"' <<< "$env_json" && ENV_OK=yes
  c=$(pm "$s" container inspect --format '{{.State.Running}} {{.Image}}' api-v2 2>/dev/null)
  if [[ "$c" == "true $id" ]]; then
    logs=$(pm "$s" logs api-v2 2>&1)
    grep -q 'app version v2' <<< "$logs" && RUN_OK=yes
  fi
done

if ! python3 -c '
import sys, re
new = open(sys.argv[1]).read().splitlines()
old = open(sys.argv[2]).read().splitlines()
def other(ls):
    return [" ".join(l.split()) for l in ls if l.strip() and not re.match(r"\s*ENV\s", l, re.I)]
assert other(new) == other(old)
env = [l for l in new if re.match(r"\s*ENV\s", l, re.I)]
assert len(env) == 1
assert re.fullmatch(r"\s*ENV\s+APP_VERSION(=|\s+)([\"\x27]?)v2\2\s*", env[0], re.I)
' "$DIR/image/Dockerfile" /var/lib/k16s-ckad/1-Dockerfile.orig 2>/dev/null; then
  echo "FAIL: /opt/course/1/image/Dockerfile must set APP_VERSION to v2 and keep all other lines"
  exit 1
fi

if [[ -z "$IDS" || $ENV_OK != yes ]]; then
  echo "FAIL: image ckad/api:v2 does not exist (root or candidate store) or was not built with APP_VERSION=v2"
  exit 1
fi

if ! python3 -c '
import sys, json, tarfile
path, ids = sys.argv[1], sys.argv[2].split()
names = {"v2", "ckad/api:v2", "localhost/ckad/api:v2", "docker.io/ckad/api:v2", "docker.io/library/ckad/api:v2"}
t = tarfile.open(path)
mem = {}
for m in t.getmembers():
    n = m.name[2:] if m.name.startswith("./") else m.name
    mem[n] = m
def read(n):
    return t.extractfile(mem[n]).read()
def blob(desc):
    algo, hexd = desc["digest"].split(":", 1)
    return json.loads(read("blobs/%s/%s" % (algo, hexd)))
assert "oci-layout" in mem and "index.json" in mem
def manifests(desc):
    b = blob(desc)
    if "manifests" in b:
        for d in b["manifests"]:
            yield from manifests(d)
    else:
        yield b
ok = False
for d in json.loads(read("index.json")).get("manifests") or []:
    ref = (d.get("annotations") or {}).get("org.opencontainers.image.ref.name", "")
    for man in manifests(d):
        cfg_desc = man.get("config") or {}
        env = (blob(cfg_desc).get("config") or {}).get("Env") or []
        same = cfg_desc.get("digest", "").split(":")[-1] in ids or ref in names
        if same and "APP_VERSION=v2" in env:
            ok = True
assert ok
' "$DIR/api-v2.tar" "$IDS" 2>/dev/null; then
  echo "FAIL: /opt/course/1/api-v2.tar is not an OCI archive (oci-layout and index.json) that holds image ckad/api:v2"
  exit 1
fi

if [[ $RUN_OK != yes ]]; then
  echo "FAIL: container api-v2 does not run from image ckad/api:v2, or its logs do not show app version v2"
  exit 1
fi

echo "PASS: image ckad/api:v2 is built with APP_VERSION=v2, saved as OCI archive and runs as container api-v2"
