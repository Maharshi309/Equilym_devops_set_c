# Parcel Tracking Status API — DevOps Assessment (Set C)

Packaging, automation and operation of the supplied Parcel Tracking Status
API. The application source (`app/server.py`) and its unit tests were
provided by the assessment and are **unmodified**.

> ### Scope declaration
>
> **Graded task 4 (Kubernetes, 16 marks) was NOT attempted.** No manifests
> were written, no cluster was used, and no `kubectl` output is claimed
> anywhere in this repository. See [`k8s/NOT_ATTEMPTED.md`](k8s/NOT_ATTEMPTED.md).
>
> The controlled operational incident required by task 6 was instead
> performed on Docker Compose using the identical `FAIL_MODE=1` failure
> mechanism, with real detection, diagnosis and rollback —
> [`evidence/06-incident.txt`](evidence/06-incident.txt).
>
> Everything else in this README was executed and the output captured.

---

## Contents

| Path | Purpose |
|---|---|
| `app/` | Provided application (unmodified) |
| `tests/` | Provided unit tests (unmodified) |
| `Dockerfile` | Non-root image with an HTTP `HEALTHCHECK` |
| `.dockerignore` | Keeps state, secrets and git history out of the build context |
| `compose.yaml` | Single service, loopback-bound, hardened |
| `.github/workflows/ci.yml` | Test-then-build pipeline |
| `infra/` | Terraform that renders `generated/service.env` |
| `scripts/analyze_logs.sh` | Access-log analyser |
| `docs/monitoring-security.md` | Alerting, security controls, incident runbook |
| `evidence/` | Captured command output for every executed step |
| `k8s/NOT_ATTEMPTED.md` | Declared omission |

---

## Prerequisites

| Tool | Version used | Notes |
|---|---|---|
| Linux or WSL2 | — | Verified on Linux x86_64 |
| Python | 3.10+ (3.13 used locally, 3.12 in CI and in the image) | Standard library only |
| Docker Engine | 29.9.3 | Daemon must be running |
| Docker Compose | v5.7.1 | `docker compose`, not `docker-compose` |
| Terraform CLI | 1.9.8 | `>= 1.5.0` required |
| Git | 2.43.0 | |

Check everything at once:

```bash
python3 --version && docker --version && docker compose version && terraform version && git --version
```

---

## Quickstart — the whole thing, in order

```bash
git clone <repository-url> && cd Set_C_parcel_tracking
```

```bash
cp infra/dev.tfvars.example infra/dev.tfvars
```

```bash
cd infra && terraform init && terraform apply -auto-approve -var-file=dev.tfvars && cd ..
```

```bash
docker compose up --build -d
```

```bash
curl -i http://127.0.0.1:8080/healthz
```

```bash
docker compose down -v
```

---

## 1. Local setup and tests (no Docker)

Run the provided unit tests:

```bash
python3 -m unittest discover -s tests -v
```

Run the server directly:

```bash
python3 -m app.server
```

In another terminal:

```bash
curl -i http://127.0.0.1:8080/healthz
```

```bash
curl -i 'http://127.0.0.1:8080/api/tracking?tracking_id=PKG-101'
```

### API reference

| Endpoint | Expected |
|---|---|
| `GET /healthz` | `200 {"status": "alive"}` |
| `GET /readyz` | `200 {"status": "ready"}`, or `503 {"status": "unavailable"}` when `FAIL_MODE=1` |
| `GET /info` | `200` with `APP_NAME` and `APP_ENV` |
| `GET /api/tracking?tracking_id=PKG-101` | `200 {"tracking_id": "PKG-101", "status": "in_transit"}` |
| `GET /api/tracking?tracking_id=<other>` | `404 {"error": "item_not_found"}` |
| `GET /unknown` | `404 {"error": "path_not_found"}` |

All six verified in [`evidence/02-docker.txt`](evidence/02-docker.txt).

---

## 2. Log analysis

The analyser takes the log path as an argument and exits non-zero if the
file is missing.

```bash
./scripts/analyze_logs.sh logs/access.log
```

Results from the supplied fixture:

| Metric | Value |
|---|---|
| Total requests | 24 |
| HTTP 2xx | 18 |
| HTTP 4xx | 4 (16.67%) |
| HTTP 5xx | 2 (8.33%) |
| Top 3 routes | `/healthz` (8), `/api/tracking` (6), `/readyz` (5) |

Routes are counted with query strings stripped, so
`/api/tracking?tracking_id=A` and `?tracking_id=B` are one route.

Error handling:

```bash
./scripts/analyze_logs.sh /does/not/exist.log; echo "exit=$?"   # exit=1
```

Evidence, including the raw `awk` one-liners: [`evidence/01-logs.txt`](evidence/01-logs.txt).

---

## 3. Terraform — generating the runtime configuration

Terraform renders `generated/service.env`, which Compose loads via
`env_file`. **Run Terraform before starting Compose.** All commands run from
`infra/`.

```bash
cp infra/dev.tfvars.example infra/dev.tfvars
```

```bash
cd infra
```

```bash
terraform fmt -recursive
```

```bash
terraform init
```

```bash
terraform validate
```

```bash
terraform plan -var-file=dev.tfvars
```

```bash
terraform apply -auto-approve -var-file=dev.tfvars
```

Produces `generated/service.env` with mode `0640`:

```
APP_NAME=parcel-tracking
APP_ENV=dev
LOG_LEVEL=INFO
PORT=8080
FAIL_MODE=0
```

### Inputs

| Variable | Type | Default | Validation |
|---|---|---|---|
| `app_name` | string | `parcel-tracking` | non-empty |
| `app_env` | string | `dev` | one of `dev`, `test`, `staging`, `prod` |
| `log_level` | string | `INFO` | one of `DEBUG`, `INFO`, `WARNING`, `ERROR` |
| `port` | number | `8080` | **1024–65535** |
| `fail_mode` | number | `0` | `0` or `1` |

The port rule is enforced at plan time:

```bash
terraform plan -var-file=dev.tfvars -var='port=80'   # exit 1, rejected
```

### Keeping state out of git

`.gitignore` excludes `*.tfstate*`, `.terraform/`, `*.tfvars` (re-including
only `*.tfvars.example`) and `generated/service.env`. `.terraform.lock.hcl`
is deliberately **committed** to pin provider versions and hashes.

State is plaintext and permanent once committed — deleting the file later
does not remove it from history. Evidence: [`evidence/05-terraform.txt`](evidence/05-terraform.txt).

---

## 4. Docker and Compose

```bash
docker compose up --build -d
```

```bash
docker compose ps
```

```bash
docker inspect -f '{{.State.Health.Status}}' parcel-tracking
```

```bash
curl -i http://127.0.0.1:8080/healthz
```

```bash
docker compose logs -f tracking-api
```

```bash
docker compose down -v
```

### Image design

- `python:3.12-slim` base; no third-party packages (standard library only).
- Dedicated non-root user `appuser`, UID 10001, `nologin` shell.
- `HEALTHCHECK` polls `/healthz` using the bundled interpreter — the slim
  image ships no `curl` or `wget`.
- Built image: **177 MB**.

### Compose hardening

| Setting | Effect |
|---|---|
| `ports: 127.0.0.1:8080:8080` | Loopback only — not exposed on external interfaces |
| `read_only: true` | Immutable root filesystem |
| `tmpfs: /tmp` | The only writable path, capped at 16 MB |
| `cap_drop: [ALL]` | No Linux capabilities |
| `security_opt: no-new-privileges:true` | Blocks setuid escalation |

Verify the hardening:

```bash
docker compose exec -T tracking-api id          # uid=10001(appuser)
```

```bash
docker compose exec -T tracking-api touch /app/x   # Read-only file system
```

Evidence: [`evidence/02-docker.txt`](evidence/02-docker.txt).

> **Note.** The published port in `compose.yaml` is fixed at `8080`. Compose
> cannot interpolate values from `env_file` into the `ports:` key, so if you
> change `port` in `dev.tfvars` you must change `compose.yaml` to match.

---

## 5. CI/CD

[`.github/workflows/ci.yml`](.github/workflows/ci.yml) runs on `push` and
`pull_request` with `permissions: contents: read`.

```
┌──────────────────────────────┐
│ job: test                    │
│  • python -m compileall      │
│  • bash -n analyze_logs.sh   │
│  • unittest discover (7)     │
│  • analyze_logs.sh smoke     │
└──────────────┬───────────────┘
               │ needs: test   ← the gate
┌──────────────▼───────────────┐
│ job: docker-build            │
│  • tag = SHA (first 7 chars) │
│  • docker build              │
│  • run + curl the endpoints  │
│  • assert user != root       │
└──────────────────────────────┘
```

The image tag is derived from the commit: `parcel-tracking:${GITHUB_SHA::7}`.
No registry push and no cloud credentials are required.

**The gate was verified.** A deliberate regression was introduced into
`tests/test_server.py`, the job order was replayed locally, the test job
exited 1 and the build stage never ran; the regression was then reverted and
all 7 tests pass again. Full transcript in
[`evidence/03-cicd.txt`](evidence/03-cicd.txt).

> **Not executed:** the workflow has not been run on GitHub's hosted
> runners, because this work was done without pushing to a GitHub remote.
> The YAML is valid and the job dependency was verified by parsing the
> workflow; the pass/fail behaviour was reproduced locally with the same
> commands. Push the branch to GitHub to produce live Actions runs.

---

## 6. Controlled incident, rollback and recovery

Full walkthrough: [`evidence/06-incident.txt`](evidence/06-incident.txt).
Analysis and runbook: [`docs/monitoring-security.md`](docs/monitoring-security.md).

Reproduce it:

```bash
cd infra && terraform apply -auto-approve -var-file=dev.tfvars -var='fail_mode=1' && cd ..
```

```bash
docker compose up -d --force-recreate
```

```bash
curl -s -o /dev/null -w 'readyz=%{http_code}\n' http://127.0.0.1:8080/readyz   # 503
```

```bash
curl -s -o /dev/null -w 'healthz=%{http_code}\n' http://127.0.0.1:8080/healthz  # 200
```

The split — `/readyz` 503 while `/healthz` stays 200 — is a **readiness**
failure, not a liveness failure. The process is fine; it is declining
traffic. Restarting would reload the same bad configuration.

Roll back:

```bash
cd infra && terraform apply -auto-approve -var-file=dev.tfvars && cd ..
```

```bash
docker compose up -d --force-recreate
```

```bash
curl -s http://127.0.0.1:8080/readyz   # {"status": "ready"}
```

### Alerting summary

Measured 5xx rate on the fixture: **8.33%**. Proposed alert: **>2% 5xx
sustained for 5 minutes**, paging. Reasoning, plus a secondary readiness
alert and why 4xx should not page, in
[`docs/monitoring-security.md`](docs/monitoring-security.md).

---

## 7. Cleanup

```bash
docker compose down -v
```

```bash
docker image rm parcel-tracking:local
```

```bash
cd infra && terraform destroy -auto-approve -var-file=dev.tfvars && cd ..
```

```bash
rm -rf infra/.terraform infra/terraform.tfstate* infra/dev.tfvars generated/service.env
```

---

## What was and was not verified

| Task | Status | Evidence |
|---|---|---|
| 1. Linux, troubleshooting, Git | **Executed** | `evidence/01-logs.txt`, `git log` |
| 2. Docker image and Compose | **Executed** | `evidence/02-docker.txt` |
| 3. CI/CD — YAML, gate behaviour | **Executed locally** | `evidence/03-cicd.txt` |
| 3. CI/CD — live GitHub Actions run | **Not executed** | no remote was pushed to |
| 4. Kubernetes | **Not attempted** | `k8s/NOT_ATTEMPTED.md` |
| 5. Terraform | **Executed** | `evidence/05-terraform.txt` |
| 6. Monitoring and security analysis | **Executed** | `docs/monitoring-security.md` |
| 6. Incident, diagnosis, rollback | **Executed on Compose, not Kubernetes** | `evidence/06-incident.txt` |
| 7. README and evidence | **Executed** | this file, `evidence/` |

No command output in `evidence/` was edited, invented or reconstructed.
