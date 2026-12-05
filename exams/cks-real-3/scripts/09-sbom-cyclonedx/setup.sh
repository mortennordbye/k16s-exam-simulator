#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=catalog
DIR=/opt/cks-cdx

mkdir -p $DIR/inventory
rm -f $DIR/redis.cdx.json $DIR/inventory/*

# SBOM inventory: CycloneDX files with the real package lists that trivy 0.76.2
# reports for these images (linux/arm64). Written offline, so the facts never change.
DATA=$(cat <<'SBOMDATA'
@ sbom-a nginx:1.27-alpine 3.21.3 sha256:65645c7bb6a0661892a8b03b89d0743208a18dd2f3f17a54ef4b76fb8e2f2a10
  alpine-baselayout-data=3.6.8-r1 alpine-baselayout=3.6.8-r1 alpine-keys=2.5-r0 alpine-release=3.21.3-r0
  aom-libs=3.11.0-r0 apk-tools=2.14.6-r3 brotli-libs=1.1.0-r2 busybox-binsh=1.37.0-r12 busybox=1.37.0-r12
  c-ares=1.34.5-r0 ca-certificates-bundle=20241121-r1 ca-certificates=20241121-r1 curl=8.12.1-r1
  fontconfig=2.15.0-r1 freetype=2.13.3-r0 geoip=1.6.12-r5 gettext-envsubst=0.22.5-r0 libavif=1.0.4-r0
  libbsd=0.12.2-r0 libbz2=1.0.8-r6 libcrypto3=3.3.3-r0 libcurl=8.12.1-r1 libdav1d=1.5.0-r0
  libedit=20240808.3.1-r0 libexpat=2.7.0-r0 libgcrypt=1.10.3-r1 libgd=2.3.3-r9 libgpg-error=1.51-r0
  libice=1.1.1-r6 libidn2=2.3.7-r0 libintl=0.22.5-r0 libjpeg-turbo=3.0.4-r0 libmd=1.1.0-r0
  libncursesw=6.5_p20241006-r3 libpng=1.6.47-r0 libpsl=0.21.5-r3 libsharpyuv=1.4.0-r0 libsm=1.2.4-r4
  libssl3=3.3.3-r0 libunistring=1.2-r0 libuuid=2.40.4-r1 libwebp=1.4.0-r0 libx11=1.8.10-r0 libxau=1.0.11-r4
  libxcb=1.16.1-r0 libxdmcp=1.1.5-r1 libxext=1.3.6-r2 libxml2=2.13.4-r5 libxpm=3.5.17-r0 libxslt=1.1.42-r2
  libxt=1.3.1-r0 musl-utils=1.2.5-r9 musl=1.2.5-r9 ncurses-terminfo-base=6.5_p20241006-r3 nghttp2-libs=1.64.0-r0
  nginx-module-geoip=1.27.5-r1 nginx-module-image-filter=1.27.5-r1 nginx-module-njs=1.27.5.0.8.10-r1
  nginx-module-xslt=1.27.5-r1 nginx=1.27.5-r1 pcre2=10.43-r0 scanelf=1.3.8-r1 ssl_client=1.37.0-r12
  tiff=4.7.0-r0 tzdata=2025b-r0 xz-libs=5.6.3-r1 zlib=1.3.1-r2 zstd-libs=1.5.6-r2
@ sbom-b alpine:3.18.6 3.18.6 sha256:11e21d7b981a59554b3f822c49f6e9f57b6068bb74f49c4cd5cc4c663c7e5160
  alpine-baselayout-data=3.4.3-r1 alpine-baselayout=3.4.3-r1 alpine-keys=2.4-r1 apk-tools=2.14.0-r2
  busybox-binsh=1.36.1-r5 busybox=1.36.1-r5 ca-certificates-bundle=20230506-r0 libc-utils=0.7.2-r5
  libcrypto3=3.1.4-r5 libssl3=3.1.4-r5 musl-utils=1.2.4-r2 musl=1.2.4-r2 scanelf=1.3.7-r1 ssl_client=1.36.1-r5
  zlib=1.2.13-r1
@ sbom-c alpine:3.20.3 3.20.3 sha256:1e42bbe2508154c9126d48c2b8a75420c3544343bf86fd041fb7527e017a4b4a
  alpine-baselayout-data=3.6.5-r0 alpine-baselayout=3.6.5-r0 alpine-keys=2.4-r1 apk-tools=2.14.4-r0
  busybox-binsh=1.36.1-r29 busybox=1.36.1-r29 ca-certificates-bundle=20240705-r0 libcrypto3=3.3.2-r0
  libssl3=3.3.2-r0 musl-utils=1.2.5-r0 musl=1.2.5-r0 scanelf=1.3.7-r2 ssl_client=1.36.1-r29 zlib=1.3.1-r1
@ sbom-d alpine:3.19.1 3.19.1 sha256:c5b1261d6d3e43071626931fc004f70149baeba2c8ec672bd4f27761f8e1ad6b
  alpine-baselayout-data=3.4.3-r2 alpine-baselayout=3.4.3-r2 alpine-keys=2.4-r1 apk-tools=2.14.0-r5
  busybox-binsh=1.36.1-r15 busybox=1.36.1-r15 ca-certificates-bundle=20230506-r0 libc-utils=0.7.2-r5
  libcrypto3=3.1.4-r5 libssl3=3.1.4-r5 musl-utils=1.2.4_git20230717-r4 musl=1.2.4_git20230717-r4
  scanelf=1.3.7-r2 ssl_client=1.36.1-r15 zlib=1.3.1-r0
SBOMDATA
)
python3 - "$DIR/inventory" "$DATA" <<'PY'
import json, sys, uuid
out, data = sys.argv[1], sys.argv[2]
boms, cur = [], None
for line in data.splitlines():
    f = line.split()
    if not f:
        continue
    if f[0] == "@":
        cur = {"file": f[1], "image": f[2], "os": f[3], "digest": f[4], "pkgs": []}
        boms.append(cur)
    else:
        cur["pkgs"] += [p.split("=", 1) for p in f]
for b in boms:
    repo, tag = b["image"].split(":")
    ref = "pkg:oci/%s@%s?arch=arm64&repository_url=index.docker.io%%2Flibrary%%2F%s" % (repo, b["digest"], repo)
    comps = [{"bom-ref": str(uuid.uuid5(uuid.NAMESPACE_URL, b["image"] + "/os")), "type": "operating-system",
              "name": "alpine", "version": b["os"]}]
    for name, ver in b["pkgs"]:
        purl = "pkg:apk/alpine/%s@%s?arch=aarch64&distro=%s" % (name, ver, b["os"])
        comps.append({"bom-ref": purl, "type": "library", "name": name, "version": ver, "purl": purl})
    doc = {
        "$schema": "http://cyclonedx.org/schema/bom-1.7.schema.json",
        "bomFormat": "CycloneDX", "specVersion": "1.7",
        "serialNumber": "urn:uuid:" + str(uuid.uuid5(uuid.NAMESPACE_URL, b["image"])), "version": 1,
        "metadata": {
            "timestamp": "2026-12-01T09:00:00+00:00",
            "tools": {"components": [{"type": "application", "group": "aquasecurity", "name": "trivy", "version": "0.76.2"}]},
            "component": {"bom-ref": ref, "type": "container", "name": b["image"], "purl": ref},
        },
        "components": comps,
        "dependencies": [{"ref": ref, "dependsOn": [comps[0]["bom-ref"]]},
                         {"ref": comps[0]["bom-ref"], "dependsOn": [c["bom-ref"] for c in comps[1:]]}],
    }
    with open("%s/%s.json" % (out, b["file"]), "w") as fh:
        json.dump(doc, fh, indent=2)
PY

kubectl create namespace $NS --dry-run=client -o yaml | kubectl apply -f -
for d in storefront:nginx:1.27-alpine billing:alpine:3.18.6 search:alpine:3.20.3 cart:alpine:3.19.1; do
  name=${d%%:*}; img=${d#*:}
  if [[ "$img" == nginx:* ]]; then cmd=(); else cmd=(-- sleep infinity); fi
  kubectl -n $NS create deployment "$name" --image="$img" --replicas=1 --dry-run=client -o yaml "${cmd[@]}" | kubectl apply -f -
  # apply keeps a scaled-down replica count from an earlier run: reset it
  kubectl -n $NS scale deployment "$name" --replicas=1 >/dev/null
done
echo "Environment ready: SBOM files in $DIR/inventory, deployments in namespace $NS"
