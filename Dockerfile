# syntax=docker/dockerfile:1
# --- build stage: install dependencies into a virtualenv ---
FROM python:3.15-slim AS build
# requirements.txt (all drivers, local compose) or requirements.aws-mysql.txt (cloud image)
ARG REQUIREMENTS=requirements.txt
WORKDIR /build
RUN python -m venv /venv
COPY requirements*.txt ./
RUN /venv/bin/pip install --no-cache-dir -r "$REQUIREMENTS" \
 && /venv/bin/pip uninstall -y pip \
 && find /venv -name '__pycache__' -type d -prune -exec rm -rf {} +

# --- runtime stage: only the venv + the app, running as non-root ---
FROM python:3.15-slim
ARG APP_VERSION=dev
ARG GIT_SHA=unknown
LABEL org.opencontainers.image.title="robotics-parts-inventory" \
      org.opencontainers.image.version="${APP_VERSION}" \
      org.opencontainers.image.revision="${GIT_SHA}"
# pick up Debian security fixes newer than the base image (keeps Trivy green)
# --error-on=any: a failed index refresh must fail the build, not ship an unpatched image
RUN apt-get update --error-on=any && apt-get upgrade -y && rm -rf /var/lib/apt/lists/*
ENV PATH="/venv/bin:$PATH" \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    APP_VERSION=${APP_VERSION} \
    GIT_SHA=${GIT_SHA}
RUN useradd --create-home --uid 10001 app
WORKDIR /app
COPY --from=build /venv /venv
COPY app ./app
RUN mkdir -p /app/data/uploads && chown -R app:app /app/data
USER app
EXPOSE 8000
HEALTHCHECK --interval=15s --timeout=3s --start-period=20s --retries=3 \
  CMD python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/healthz', timeout=2)" || exit 1
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000", "--timeout-graceful-shutdown", "10"]
