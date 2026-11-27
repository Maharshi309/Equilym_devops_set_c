# Task 4 (Kubernetes) - NOT ATTEMPTED

This is a deliberate, declared omission, recorded here so that nothing in
this submission can be mistaken for work that was performed.

## What was not done

Graded task 4, "Kubernetes workload and rollout" (16 marks), was not
attempted. No manifests were authored and no cluster was used. Specifically,
the following were **not** produced or executed:

- `k8s/namespace.yaml`, `k8s/configmap.yaml`, `k8s/deployment.yaml`,
  `k8s/service.yaml`
- any `kubectl apply`, `kubectl get`, `kubectl describe`, `kubectl logs`,
  `kubectl port-forward`, `kubectl rollout status` or `kubectl rollout undo`
- any kind or minikube cluster

No Kubernetes output appears anywhere in `evidence/`. Nothing in this
repository claims a Kubernetes result.

## What was done instead

The assignment's "controlled operational incident" relies on `FAIL_MODE=1`
breaking the readiness endpoint. That mechanism is identical regardless of
the orchestrator, so the incident was exercised end to end on Docker Compose
and captured in `evidence/06-incident.txt`:

1. healthy baseline, `/readyz` 200
2. bad configuration change rolled out (`fail_mode=1` via Terraform)
3. detection: `/readyz` 503 while `/healthz` stays 200
4. diagnosis to root cause via container inspection, environment and logs
5. rollback to the last known-good configuration
6. verification that readiness and the business endpoint recovered

The readiness-versus-liveness analysis required by task 6 is written up in
`docs/monitoring-security.md`, including how the same failure would present
and be recovered on Kubernetes.

## Honest statement of impact

Task 4 is worth 16 of the 70 available marks, and one bullet of task 6 asks
specifically for `kubectl` rollout diagnosis. Those marks are forfeited. The
remaining tasks (1, 2, 3, 5, 6 in part, and 7) were completed and verified
with real command output.
