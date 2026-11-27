# syntax=docker/dockerfile:1
#
# Parcel Tracking Status API
# The application is Python standard library only, so there is nothing to
# pip-install and no build stage is required. The image stays small and the
# attack surface stays minimal.

FROM python:3.12-slim

# Fail fast, no .pyc clutter, unbuffered logs so `docker logs` is live.
ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PORT=8080

WORKDIR /app

# Dedicated unprivileged account. Fixed high UID so the numeric identity is
# stable if the filesystem is ever inspected from the host.
RUN useradd --system --create-home --uid 10001 --shell /usr/sbin/nologin appuser

# Only the application package is copied in; tests, logs, infra and git
# metadata are excluded by .dockerignore.
COPY --chown=appuser:appuser app/ ./app/

USER appuser

EXPOSE 8080

# Container-native health signal. python:3.12-slim ships no curl or wget, so
# the probe uses the interpreter that is already present.
HEALTHCHECK --interval=15s --timeout=3s --start-period=5s --retries=3 \
    CMD python -c "import os,sys,urllib.request; sys.exit(0 if urllib.request.urlopen('http://127.0.0.1:'+os.environ.get('PORT','8080')+'/healthz', timeout=2).status==200 else 1)"

CMD ["python", "-m", "app.server"]
