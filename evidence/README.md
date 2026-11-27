# Evidence

Captured output from commands actually executed during this assessment.
Transcripts are unedited apart from stripping terminal colour escape codes.
No output here was reconstructed, invented or hand-written.

| File | Task | Contents |
|---|---|---|
| `01-logs.txt` | 1 | Raw `awk`/`wc` one-liners on the fixture, plus `analyze_logs.sh` happy path and all three error paths with exit codes |
| `02-docker.txt` | 2 | `docker compose up --build -d`, healthcheck reaching `healthy`, all six endpoints, non-root proof, read-only rootfs proof, effective env, image size, logs, clean teardown |
| `03-cicd.txt` | 3 | Workflow gate structure, 7 passing unit tests, deliberate regression proving the build stage is blocked, revert, commit-SHA-tagged build and its verification |
| `05-terraform.txt` | 5 | `fmt`/`init`/`validate`/`plan`/`apply`, the generated `service.env`, and both variable-validation rejections |
| `06-incident.txt` | 6 | Controlled `FAIL_MODE=1` incident: baseline, injection, detection, diagnosis to root cause, rollback, recovery verification |
| `07-git-security.txt` | 1, 6 | Branch and commit history, tracked-file list, ignored-file list, five hygiene assertions, secret scan across all commits |

## Not executed

- **Kubernetes (task 4).** Not attempted — see `../k8s/NOT_ATTEMPTED.md`.
  No `kubectl` output appears in any file here.
- **Live GitHub Actions run (task 3).** The workflow was not run on hosted
  runners; no remote was pushed to. The pipeline's gate behaviour was
  reproduced locally with identical commands and is labelled as such in
  `03-cicd.txt`.

Nothing in these transcripts contains credentials, tokens or private data.
