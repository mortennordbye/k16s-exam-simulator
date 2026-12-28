# CKAD guide: where to find each task in the allowed docs

One section per task id (exams/ckad-real-*). guide.js shows the section with the same id.
Each `Ctrl+F` row belongs to the `Page` row above it. `dev/check-ckad-guide.py` opens every page and
checks that every search word is on it. Run it after each change of this file.

### 01-image-build-oci
| No docs page | kubernetes.io has no page for this. Use the help of the tool: it is on the exam host. |
| Command | `podman build --help` and `podman save --help \| grep -A2 format` |
| Trap | `podman save` writes `docker-archive` by default. OCI needs `--format oci-archive`. |

### 02-cronjob-manual-job
| Fast way | `kubectl create cronjob -h` has an example. Add `--dry-run=client -o yaml` and edit the file. |
| Search | `cronjob` |
| Page | https://kubernetes.io/docs/concepts/workloads/controllers/cron-jobs/ |
| Ctrl+F | `successfulJobsHistoryLimit` |
| Page | https://kubernetes.io/docs/concepts/workloads/controllers/job/ |
| Ctrl+F | `activeDeadlineSeconds` and `backoffLimit` |
| Trap | History limits go in the CronJob `spec`. `activeDeadlineSeconds` and `backoffLimit` go in `jobTemplate.spec`. |
| Not on the page | Start by hand: `kubectl create job <name> --from=cronjob/<cronjob>` (see `kubectl create job -h`). |

### 03-logging-sidecar
| Search | `sidecar containers` |
| Page | https://kubernetes.io/docs/concepts/workloads/pods/sidecar-containers/ |
| Ctrl+F | `kind: Deployment` (a full example with `emptyDir` and `tail -F`) |
| Trap 1 | Each word of a command is its own item: `["tail", "-F", "/path"]`. One long string gives `no such file or directory`. |
| Trap 2 | A sidecar in `initContainers` needs its own `restartPolicy: Always`. Without it the pod stays in `Init:0/1`. |
| Trap 3 | Both containers must mount the same volume. |

### 04-canary
| Search | `canary` |
| Page | https://kubernetes.io/docs/concepts/workloads/management/ |
| Ctrl+F | `Canary deployments` |
| Fast way | `kubectl get deployment <old> -o yaml > v2.yaml`, then change name, labels and replicas. |
| Trap | The share comes from the number of pods. The selector and the pod labels of the new Deployment must both have the new `version` label. |

### 05-rollout-undo
| Search | `deployment` |
| Page | https://kubernetes.io/docs/concepts/workloads/controllers/deployment/ |
| Ctrl+F | `--to-revision` for the rollback, `maxSurge` for the strategy |
| Trap | After a rollback the old revision number is gone: it gets a new number. Write the number down first. |

### 06-kustomize-overlay
| Search | `kustomize` |
| Page | https://kubernetes.io/docs/tasks/manage-kubernetes-objects/kustomization/ |
| Ctrl+F | `Bases and Overlays` for the base, `cross-cutting` for `namespace` and `labels`, `newTag` for the image |
| Not on the page | The `replicas` field. Same shape as `images`: a list with `- name: <deployment>` and `count: 3`. |
| Trap 1 | `resources`, `replicas`, `images` and `labels` are lists: each entry starts with `- `. |
| Trap 2 | `images.name` is the image name (`nginx`), not the container name. |
| Trap 3 | The overlay holds only the changes. Do not copy the Deployment into it. |
| Check | `kubectl kustomize <dir>` before `kubectl apply -k <dir>` |

### 07-helm-releases
| Page | https://helm.sh/docs/intro/using_helm/ |
| Ctrl+F | `helm upgrade`, `helm uninstall` and `--set` |
| Fast way | `helm upgrade -h` and `helm install -h` have examples. |
| Trap | Give `-n <namespace>` to every command. Order: `helm install <release> <chart>`. The chart can be a directory or a `.tgz` file. |

### 08-deprecated-api
| Search | `deprecated API migration guide` |
| Page | https://kubernetes.io/docs/reference/using-api/deprecation-guide/ |
| Ctrl+F | `extensions/v1beta1` (lists the fields that changed) |
| Page | https://kubernetes.io/docs/concepts/services-networking/ingress/ |
| Ctrl+F | `pathType: Prefix` (a full Ingress to copy the backend from) |
| Fast way | `kubectl api-resources \| grep -i ingress` shows the current version. |
| Trap | `apps/v1` needs `spec.selector`. Ingress `v1` needs `pathType` and `service.name` with `service.port.number`. |

### 09-probes
| Search | `liveness readiness` |
| Page | https://kubernetes.io/docs/tasks/configure-pod-container/configure-liveness-readiness-startup-probes/ |
| Ctrl+F | `httpGet` for the HTTP probe, `tcpSocket` for the TCP probe |
| Trap | Port and path must match what the app answers on. Test with `kubectl describe pod`. |

### 10-crashloop-logs
| Search | `debug running pods` |
| Page | https://kubernetes.io/docs/tasks/debug/debug-application/debug-running-pod/ |
| Ctrl+F | `--previous` |
| Page | https://kubernetes.io/docs/tasks/configure-pod-container/configure-pod-configmap/ |
| Ctrl+F | `mountPath` |
| Trap | A ConfigMap volume makes one file per key in `mountPath`. Compare that path with the path in the error. |

### 11-secret-env
| Search | `distribute credentials` |
| Page | https://kubernetes.io/docs/tasks/inject-data-application/distribute-credentials-secure/ |
| Ctrl+F | `secretKeyRef` |
| Page | https://kubernetes.io/docs/tasks/configure-pod-container/configure-pod-configmap/ |
| Ctrl+F | `configMapKeyRef` |
| Fast way | `kubectl create secret generic <name> --from-literal=key=value` |
| Trap | Remove the old `value:` line. `value` and `valueFrom` together are not valid. |

### 12-security-context
| Search | `security context` |
| Page | https://kubernetes.io/docs/tasks/configure-pod-container/security-context/ |
| Ctrl+F | `runAsGroup` for the pod level, `SYS_TIME` for the capabilities |
| Trap | `capabilities` and `allowPrivilegeEscalation` exist only at container level. Capability names have no `CAP_` prefix. |

### 13-sa-rbac-logs
| Search | `rbac` |
| Page | https://kubernetes.io/docs/reference/access-authn-authz/rbac/ |
| Ctrl+F | `kind: Role` for the YAML, `kubectl create rolebinding` for the command |
| Fast way | `kubectl set serviceaccount deployment <name> <sa>` |
| Trap | Different verbs for different resources need two rules. One `kubectl create role` with all of them gives too much access. |
| Check | `kubectl auth can-i list pods -n <ns> --as=system:serviceaccount:<ns>:<sa>` |

### 14-resource-quota
| Search | `resource quotas` |
| Page | https://kubernetes.io/docs/concepts/policy/resource-quotas/ |
| Ctrl+F | `requests.cpu` |
| Page | https://kubernetes.io/docs/concepts/configuration/manage-resources-containers/ |
| Ctrl+F | `limits:` |
| Fast way | `kubectl set resources -h` has examples for `--requests` and `--limits`. |
| Trap | No pods and no error on the Deployment: the reason is in the events of the ReplicaSet (`kubectl describe rs`). |

### 15-ingress-create
| Fast way | `kubectl create ingress -h`. A `*` at the end of the path gives pathType `Prefix`. |
| Search | `ingress` |
| Page | https://kubernetes.io/docs/concepts/services-networking/ingress/ |
| Ctrl+F | `ingressClassName` and `pathType: Prefix` |
| Trap | The backend port is the Service port, not the container port. |

### 16-ingress-service-fix
| Search | `service` |
| Page | https://kubernetes.io/docs/concepts/services-networking/service/ |
| Ctrl+F | `targetPort` for the ports, `nodePort:` for the NodePort |
| Page | https://kubernetes.io/docs/concepts/services-networking/ingress/ |
| Ctrl+F | `pathType: Prefix` |
| Order | Pod labels, then Service `selector` and `targetPort`, then endpoints, then the Ingress backend. |
| Trap | `kubectl expose` cannot set `nodePort`: add it in the YAML. |

### 17-netpol-labels
| Search | `network policies` |
| Page | https://kubernetes.io/docs/concepts/services-networking/network-policies/ |
| Ctrl+F | `podSelector` |
| Fast way | `kubectl describe networkpolicy` and `kubectl get pods --show-labels`, then `kubectl label pod <name> key=value`. |
| Trap | `spec.podSelector` is who the policy protects. `from.podSelector` is who may connect. |

### 01-image-build-tags
| No docs page | kubernetes.io has no page for this. Use the help of the tool: it is on the exam host. |
| Command | `podman build --help \| grep -E 'build-arg\|tag'` and `podman save --help` |
| Trap | `-t` can be given two times. The build argument goes in with `--build-arg KEY=value`. |

### 02-job-parallel
| Fast way | `kubectl create job -h`. Add `--dry-run=client -o yaml` and edit the file. |
| Search | `job` |
| Page | https://kubernetes.io/docs/concepts/workloads/controllers/job/ |
| Ctrl+F | `parallelism`, `backoffLimit` and `ttlSecondsAfterFinished` |
| Trap | All these fields go in the Job `spec`, not in the pod `spec`. |

### 03-init-container
| Search | `init containers` |
| Page | https://kubernetes.io/docs/tasks/configure-pod-container/configure-pod-initialization/ |
| Ctrl+F | `initContainers` (a full example with `emptyDir` and nginx) |
| Trap | Both containers mount the same volume. The init container must end, so do not give it `restartPolicy: Always`. |

### 04-pv-pvc
| Search | `persistentvolume storage` |
| Page | https://kubernetes.io/docs/tutorials/configuration/configure-persistent-volume-storage/ |
| Ctrl+F | `kind: PersistentVolume` and `claimName` |
| Page | https://kubernetes.io/docs/tasks/configure-pod-container/assign-pods-nodes/ |
| Ctrl+F | `nodeSelector` |
| Trap | `storageClassName` and `accessModes` must be the same in the PV and the claim. |

### 05-blue-green
| Search | `service` |
| Page | https://kubernetes.io/docs/concepts/services-networking/service/ |
| Ctrl+F | `selector:` |
| Fast way | `kubectl get deployment <blue> -o yaml > green.yaml`, change it, then `kubectl edit service <name>`. |
| Trap | `kubectl set selector` replaces the whole selector: give all labels. Switch only when the green pods are ready. |

### 06-rolling-update-percent
| Search | `deployment` |
| Page | https://kubernetes.io/docs/concepts/workloads/controllers/deployment/ |
| Ctrl+F | `maxUnavailable` |
| Trap | `kubectl set image` cannot rename a container. Use `kubectl edit` and change name and image together. |

### 07-helm-values-rollback
| Page | https://helm.sh/docs/intro/using_helm/ |
| Ctrl+F | `helm get values` and `helm rollback` |
| Fast way | `helm history <release> -n <ns>`, then `helm rollback <release> <revision> -n <ns>`. |
| Trap | `-f values.yaml` gives a file, `--set` gives one value. A rollback adds a new revision. |

### 08-kustomize-patch-generator
| Search | `kustomize` |
| Page | https://kubernetes.io/docs/tasks/manage-kubernetes-objects/kustomization/ |
| Ctrl+F | `configMapGenerator`, `literals` and `patches:` |
| Trap | A patch needs the `kind`, the `metadata.name` and the container `name` of the object that it changes. |
| Check | `kubectl kustomize <dir>`: the ConfigMap name gets a hash, and the Deployment uses the same name. |

### 09-startup-probe
| Search | `startup probe` |
| Page | https://kubernetes.io/docs/tasks/configure-pod-container/configure-liveness-readiness-startup-probes/ |
| Ctrl+F | `startupProbe` for the place, `exec:` for the command form |
| Trap | Time to start = `failureThreshold` x `periodSeconds`. Do not change the liveness probe. |

### 10-top-and-logs
| Search | `kubectl quick reference` |
| Page | https://kubernetes.io/docs/reference/kubectl/quick-reference/ |
| Ctrl+F | `kubectl top pod` and `kubectl logs` |
| Fast way | `kubectl top pod -n <ns> --sort-by=cpu` and `kubectl logs <pod> -c <container>` |
| Trap | Without `-c` you get the log of the default container. |

### 11-deprecated-cronjob-hpa
| Search | `deprecated API migration guide` |
| Page | https://kubernetes.io/docs/reference/using-api/deprecation-guide/ |
| Ctrl+F | `CronJob` and `HorizontalPodAutoscaler` |
| Fast way | `kubectl api-versions \| grep -E 'batch\|autoscaling'` |
| Trap | `autoscaling/v1` also works on the cluster, but it has no `metrics` list. Use `autoscaling/v2`. |

### 12-config-secret-volumes
| Search | `distribute credentials` |
| Page | https://kubernetes.io/docs/tasks/inject-data-application/distribute-credentials-secure/ |
| Ctrl+F | `defaultMode` and `items:` |
| Page | https://kubernetes.io/docs/tasks/configure-pod-container/configure-pod-configmap/ |
| Ctrl+F | `mountPath` |
| Trap | A Secret volume uses `secretName`, a ConfigMap volume uses `name`. `readOnly` goes in `volumeMounts`. |

### 13-sa-view-automount
| Search | `service accounts for pods` |
| Page | https://kubernetes.io/docs/tasks/configure-pod-container/configure-service-account/ |
| Ctrl+F | `automountServiceAccountToken` |
| Page | https://kubernetes.io/docs/reference/access-authn-authz/rbac/ |
| Ctrl+F | `kubectl create rolebinding` |
| Trap | `automountServiceAccountToken` is a top-level field of the ServiceAccount. Use `--clusterrole=view` with a RoleBinding, not a ClusterRoleBinding. |

### 14-requests-node-capacity
| Search | `reserve compute resources` |
| Page | https://kubernetes.io/docs/tasks/administer-cluster/reserve-compute-resources/ |
| Ctrl+F | `Allocatable` |
| Fast way | `kubectl describe node <node>`, then `kubectl set resources` and `kubectl scale`. |
| Trap | Use Allocatable, not Capacity. `Ki / 1024 = Mi`. |

### 15-readonly-nonroot
| Search | `security context` |
| Page | https://kubernetes.io/docs/tasks/configure-pod-container/security-context/ |
| Ctrl+F | `readOnlyRootFilesystem` |
| Page | https://kubernetes.io/docs/concepts/security/pod-security-standards/ |
| Ctrl+F | `runAsNonRoot` (the field name only, or use `kubectl explain pod.spec.containers.securityContext`) |
| Page | https://kubernetes.io/docs/concepts/storage/volumes/ |
| Ctrl+F | `emptyDir: ` |
| Trap | With a read-only root filesystem the app stops when it writes. Mount an `emptyDir` where it writes. The log shows the path. |

### 16-ingress-two-hosts
| Search | `ingress` |
| Page | https://kubernetes.io/docs/concepts/services-networking/ingress/ |
| Ctrl+F | `defaultBackend` and `Name based virtual hosting` |
| Trap | `Exact` matches only the path itself. `Prefix` also matches all paths below it. |

### 17-netpol-write
| Search | `network policies` |
| Page | https://kubernetes.io/docs/concepts/services-networking/network-policies/ |
| Ctrl+F | `namespaceSelector`, `kubernetes.io/metadata.name` and `egress:` |
| Trap 1 | Two list items (`- namespaceSelector` and `- podSelector`) are OR. One item with both is AND. |
| Trap 2 | An egress policy must also allow DNS: port `53`, UDP and TCP. |
