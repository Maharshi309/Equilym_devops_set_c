# Monitoring, security and recovery

Task 6 of the Set C assessment. All figures below are derived from the
supplied fixture `logs/access.log`; the commands that produce them are in
`evidence/01-logs.txt`.

---

## 1. Error-rate analysis and alert threshold

### Measured baseline

| Metric | Value |
|---|---|
| Total requests | 24 |
| HTTP 2xx | 18 (75.00%) |
| HTTP 4xx | 4 (16.67%) |
| HTTP 5xx | 2 (8.33%) |
| **HTTP 5xx rate** | **8.33%** |

Both 5xx responses are HTTP 503, and both fall at the very end of the
window (`09:02:12Z` on `/readyz`, `09:02:18Z` on `/api/tracking`). This is
not a scattering of random faults — it is the signature of a service that
entered a bad state and stayed there. The `/readyz` 503 is exactly the
`FAIL_MODE=1` behaviour described in the assignment.

### Proposed alert

```
ALERT  ParcelTrackingHigh5xxRate
EXPR   rate(5xx responses) / rate(all responses) > 0.02   # 2%
FOR    5m
SEVERITY  page
```

**Threshold: 2% of requests returning 5xx, sustained for 5 minutes.**

Justification:

- **Why not 8.33%?** That is the *observed failure*, not a healthy baseline.
  Setting the threshold at the number you measured during an incident
  guarantees the alert never fires for that incident again.
- **Why not 0%?** A single transient 503 during a restart would page
  someone at 03:00. Health endpoints are polled constantly, so one bad
  response in a small window is noise.
- **Why 2%?** A correctly functioning deployment of this service should sit
  at essentially 0% 5xx — every 5xx here is server-side. 2% is comfortably
  above single-request jitter yet is crossed immediately by any real fault;
  the observed incident ran at 8.33%, which is 4x the threshold.
- **Why `FOR 5m`?** It suppresses rolling-deploy blips while still catching
  a genuine outage quickly. A stuck readiness failure never self-clears, so
  five minutes costs little detection time and removes most false pages.

A second, lower-severity rule is worth having alongside it:

```
ALERT  ParcelTrackingReadinessDegraded
EXPR   up{endpoint="/readyz"} == 0
FOR    2m
SEVERITY  ticket
```

This catches the specific failure mode of this application — readiness
dropping while the process stays alive — which a pure 5xx-rate alert will
under-report if traffic is low.

### A note on the 4xx rate

16.67% 4xx is high in absolute terms, but all four are `/unknown` and an
unknown `tracking_id`, i.e. client-side mistakes the service handled
correctly. 4xx should be dashboarded, **not** paged on: a caller sending bad
input is not an outage. Paging on 4xx hands your alerting to your clients.

---

## 2. Readiness failure vs liveness failure

These answer two different questions, and confusing them causes outages.

| | Readiness (`/readyz`) | Liveness (`/healthz`) |
|---|---|---|
| Question | "Should traffic be sent here *right now*?" | "Is this process beyond saving?" |
| Failure action | Remove the pod from Service endpoints | Kill and restart the container |
| Pod restarted? | **No** | **Yes** |
| Pod stays running? | Yes, just unrouted | No, replaced |
| Typical cause | Dependency down, warming up, config flag, drained for maintenance | Deadlock, hung event loop, unrecoverable memory state |
| Self-heals by restart? | Usually not | Usually yes |

In this application the distinction is explicit:

- `/healthz` **always** returns 200 while the process is serving.
- `/readyz` returns 503 when `FAIL_MODE=1`, while `/healthz` stays 200.

That is precisely what `evidence/06-incident.txt` captures at step 2:

```
readyz=503
healthz=200
```

**Why this matters operationally.** The fault is configuration, so a restart
reloads the same bad configuration and fails again. Had `FAIL_MODE=1` been
wired to the *liveness* probe instead, the orchestrator would have killed and
restarted the container repeatedly, producing a `CrashLoopBackOff`, burning
the restart budget, and obscuring the real cause behind restart noise.
Because it is wired to *readiness*, the container stays up and inspectable —
you can exec in and read its environment, which is exactly how root cause was
confirmed — while traffic is withheld from it.

**Rule of thumb:** if a restart cannot plausibly fix it, it belongs on the
readiness probe, not the liveness probe.

---

## 3. Incident diagnosis and recovery

Full transcript: `evidence/06-incident.txt`.

> **Scope note.** The assignment specifies this incident on Kubernetes. This
> submission did not attempt task 4 — see `k8s/NOT_ATTEMPTED.md`. The
> incident below was performed on Docker Compose with the same failure
> mechanism. The Kubernetes column is written out for comparison but was
> **not executed**; no Kubernetes output is claimed anywhere.

### What was executed (Docker Compose)

| Phase | Command | Result |
|---|---|---|
| Detect | `curl -s -o /dev/null -w '%{http_code}' .../readyz` | `503` |
| Detect | `curl ... /healthz` | `200` — process alive |
| Diagnose | `docker compose ps` | container Up, not crashed |
| Diagnose | `docker inspect -f '{{.State.Health.Status}}'` | container health still passing — proves the container HEALTHCHECK cannot see a readiness fault |
| Diagnose | `docker compose exec -T tracking-api env \| grep FAIL_MODE` | `FAIL_MODE=1` — **root cause** |
| Diagnose | `docker compose logs --tail=5` | repeated `GET /readyz ... 503` |
| Recover | `terraform apply -var-file=dev.tfvars` | regenerates `service.env` with `fail_mode=0` |
| Recover | `docker compose up -d --force-recreate` | rolls the good configuration |
| Verify | `curl .../readyz` | `200 {"status": "ready"}` |
| Verify | `curl '.../api/tracking?tracking_id=PKG-101'` | `200` |
| Verify | `docker compose ps` | `Up (healthy)` |

### The equivalent Kubernetes path (NOT executed)

For completeness, the same incident on Kubernetes would be handled as:

```bash
kubectl -n devops-assessment get pods          # READY column shows 1/2 or 0/2
kubectl -n devops-assessment describe pod <p>  # "Readiness probe failed: HTTP 503"
kubectl -n devops-assessment logs <pod>        # repeated 503s on /readyz
kubectl -n devops-assessment rollout status deploy/parcel-tracking
kubectl -n devops-assessment rollout history deploy/parcel-tracking
kubectl -n devops-assessment rollout undo deploy/parcel-tracking
kubectl -n devops-assessment rollout status deploy/parcel-tracking   # verify
```

The key difference is that Kubernetes makes the failure *safe*: with a
readiness probe configured and a rolling update strategy, the new unready
pods are never added to the Service endpoints, so the old healthy replicas
keep serving and the bad rollout stalls rather than causing an outage.

---

## 4. Security checks

### Check 1 — The container does not run as root

**Control.** The image creates a dedicated system account and switches to it
before the application starts:

```dockerfile
RUN useradd --system --create-home --uid 10001 --shell /usr/sbin/nologin appuser
USER appuser
```

**Verified** (`evidence/02-docker.txt`):

```
$ docker compose exec -T tracking-api id
uid=10001(appuser) gid=999(appuser) groups=999(appuser)
$ docker inspect -f '{{.Config.User}}' parcel-tracking
appuser
```

**Why.** A container escape, or any remote-code-execution bug in the HTTP
handler, inherits the process's privileges. Running as UID 0 means an
attacker starts as root inside the container and is one kernel or
misconfiguration bug away from root on the host. A non-root UID removes the
easy path. It is also enforced in CI — the `docker-build` job fails the
pipeline if `id -un` returns `root`, so the control cannot silently regress.

Supporting hardening in `compose.yaml`:

- `read_only: true` — immutable root filesystem. **Verified**: `touch /app/x`
  returns `Read-only file system`, exit 1. An attacker cannot drop a
  webshell or modify application code on disk.
- `cap_drop: [ALL]` — the service needs no Linux capabilities.
- `no-new-privileges:true` — blocks setuid-based privilege escalation.
- `tmpfs: /tmp` — the single writable path, size-capped at 16 MB.

### Check 2 — No credentials or generated state in version control

**Control.** `.gitignore` excludes Terraform state (`*.tfstate*`), the
provider cache (`.terraform/`), real variable files (`*.tfvars`, with
`!*.tfvars.example` re-including only the sanitized example) and the
generated runtime configuration (`generated/service.env`, `.env`, `*.env`).
`.dockerignore` keeps the same material out of the image build context, so
it cannot be baked into a layer either.

**Verified**: `git status --porcelain` shows no `generated/service.env`, no
`*.tfstate`, no `infra/dev.tfvars`; `git log --stat` contains none of them.

**Why.** Terraform state is the classic leak: it records resolved values in
plaintext, and once a secret is committed it is in the history permanently —
deleting the file later does not remove it. The generated env file is the
natural place a real `DB_PASSWORD` or API token would eventually be added,
so it must be ignored *before* anyone is tempted to put one there.
Re-including only `*.tfvars.example` gives a reviewer the shape of the
configuration without any real values.

### Additional controls applied

- **Loopback-only port binding.** `127.0.0.1:8080:8080` rather than
  `8080:8080`. The default form binds `0.0.0.0` and, because Docker writes
  its own iptables rules, can expose the service past a host firewall. The
  explicit loopback binding keeps it unreachable from the network.
- **Least-privilege CI.** `permissions: contents: read` at workflow level.
  The default `GITHUB_TOKEN` is write-capable; a compromised third-party
  action in a write-scoped workflow can push commits or publish packages.
- **Minimal image surface.** `.dockerignore` excludes `.git`, `infra/`,
  `tests/`, `evidence/` and `logs/`, so git history and infrastructure code
  never enter the image. The application is standard-library only, so there
  are no third-party packages and no dependency supply chain to audit.

---

## 5. Incident runbook — readiness failure

**Alert:** `ParcelTrackingHigh5xxRate` or `ParcelTrackingReadinessDegraded`
**Severity:** page
**Expected time to recovery:** under 5 minutes

### Step 1 — Classify (target: 60 seconds)

```bash
curl -s -o /dev/null -w 'healthz=%{http_code}\n' http://127.0.0.1:8080/healthz
curl -s -o /dev/null -w 'readyz=%{http_code}\n'  http://127.0.0.1:8080/readyz
```

| Observation | Meaning | Go to |
|---|---|---|
| `healthz=200`, `readyz=503` | Readiness failure. Process healthy, declining traffic. | Step 2 |
| `healthz` fails / no response | Liveness failure or process down. | Step 5 |
| Both 200 | Service recovered, or the alert is misfiring. | Step 6 |

### Step 2 — Find the root cause (target: 2 minutes)

```bash
docker compose ps                                      # is it up at all?
docker compose exec -T tracking-api env | grep FAIL_MODE
docker compose logs --tail=50 tracking-api
cat generated/service.env
```

`FAIL_MODE=1` confirms a bad configuration rollout. **Do not restart the
container** — it will reload the same configuration and fail identically.

### Step 3 — Recover (target: 2 minutes)

```bash
cd infra && terraform apply -auto-approve -var-file=dev.tfvars   # fail_mode = 0
cd .. && docker compose up -d --force-recreate
```

### Step 4 — Verify before standing down

```bash
curl -s http://127.0.0.1:8080/readyz                              # expect 200 "ready"
curl -s 'http://127.0.0.1:8080/api/tracking?tracking_id=PKG-101'  # expect 200 in_transit
docker compose ps                                                 # expect Up (healthy)
docker compose exec -T tracking-api env | grep FAIL_MODE          # expect FAIL_MODE=0
```

Do not close the incident until the **business** endpoint is confirmed, not
just the health endpoints. A service can be "ready" and still be wrong.

### Step 5 — Liveness failure path

```bash
docker compose logs --tail=100 tracking-api   # capture BEFORE restarting
docker compose restart tracking-api
docker compose ps
```

If it crash-loops, the problem is not transient — stop restarting, preserve
the logs, and escalate.

### Step 6 — After the incident

1. Record the start time, detection time and recovery time.
2. Confirm no secrets appeared in any captured output before sharing it.
3. If the alert fired without a real fault, tune the threshold — do not
   silence the alert.
4. Ask how the bad configuration reached the environment at all. The fix for
   this class of incident is a validation gate in the pipeline, not a faster
   rollback.
