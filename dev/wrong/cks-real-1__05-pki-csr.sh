#!/usr/bin/env bash
# Wrong answer for cks-real-1/05-pki-csr: saves .status.certificate without base64 decoding it
export KUBECONFIG=/etc/kubernetes/admin.conf
cd /opt/cks-pki || exit 1
openssl req -new -key alice.key -out alice.csr -subj '/CN=alice/O=dev/O=ops'
kubectl delete csr alice --ignore-not-found
kubectl apply -f - <<Y
apiVersion: certificates.k8s.io/v1
kind: CertificateSigningRequest
metadata: {name: alice}
spec:
  request: $(base64 -w0 alice.csr)
  signerName: kubernetes.io/kube-apiserver-client
  usages: [client auth]
Y
kubectl certificate approve alice
for i in $(seq 1 20); do c=$(kubectl get csr alice -o jsonpath='{.status.certificate}'); [ -n "$c" ] && break; sleep 1; done
echo "$c" > /opt/cks-pki/alice.crt
