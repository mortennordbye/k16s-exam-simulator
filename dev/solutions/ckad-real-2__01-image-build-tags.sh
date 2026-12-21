#!/usr/bin/env bash
# Reference solution for ckad-real-2/01-image-build-tags
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
cd /opt/course/1/build
podman build --build-arg APP_ENV=staging -t ckad/web:2.1 -t ckad/web:latest-staging .
rm -f /opt/course/1/web-2.1.tar
podman save -o /opt/course/1/web-2.1.tar ckad/web:2.1
podman images ckad/web
