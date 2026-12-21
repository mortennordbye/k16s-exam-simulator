#!/usr/bin/env bash
# Reference solution for ckad-real-1/01-image-build-oci
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
cd /opt/course/1/image
sed -i 's/^ENV APP_VERSION=v1$/ENV APP_VERSION=v2/' Dockerfile
podman build -t ckad/api:v2 .
rm -f /opt/course/1/api-v2.tar
podman save --format oci-archive -o /opt/course/1/api-v2.tar ckad/api:v2
podman rm -f -i api-v2
podman run -d --name api-v2 ckad/api:v2
sleep 2
podman logs api-v2
