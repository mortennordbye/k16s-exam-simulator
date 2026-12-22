#!/usr/bin/env bash
# Wrong answer for ckad-real-2/01-image-build-tags: APP_ENV set as a shell variable, not with --build-arg.
# The image gets an empty APP_ENV.
# Expected: checks 2 and 4 fail (image env, archive content).
export KUBECONFIG=/etc/kubernetes/admin.conf
cd /opt/course/1/build || exit 1
APP_ENV=staging podman build -t ckad/web:2.1 -t ckad/web:latest-staging .
rm -f /opt/course/1/web-2.1.tar
podman save -o /opt/course/1/web-2.1.tar ckad/web:2.1
