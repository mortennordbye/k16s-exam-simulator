#!/usr/bin/env bash
# Reference solution for ckad-real-2/11-deprecated-cronjob-hpa
export KUBECONFIG=/etc/kubernetes/admin.conf
F=/opt/course/11/archive.yaml
sed -i 's#^apiVersion: batch/v1beta1$#apiVersion: batch/v1#; s#^apiVersion: autoscaling/v2beta2$#apiVersion: autoscaling/v2#' "$F"
kubectl apply -f "$F"
kubectl -n archive get cronjob,hpa,deploy
