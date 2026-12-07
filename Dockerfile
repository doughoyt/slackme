## ---- Builder stage: compiles wheels, never shipped in the final image ----
FROM python:3.15-alpine AS builder

ARG VERSION
ENV SETUPTOOLS_SCM_PRETEND_VERSION=${VERSION}

WORKDIR /app

# Copy only what's needed to resolve and build dependencies
COPY pyproject.toml pyproject.toml
COPY app.py app.py

# Build dependencies (gcc/headers) needed on Alpine/musl to compile wheels
# such as cryptography/cffi that slack-sdk pulls in transitively. These
# tools stay in this stage and are never copied into the runtime image.
RUN apk add --no-cache gcc musl-dev libffi-dev openssl-dev

# Create a virtual environment and install into it
RUN python -m venv /opt/venv
ENV PATH="/opt/venv/bin:$PATH"

RUN pip install --no-cache-dir --upgrade pip setuptools wheel \
    && pip install --no-cache-dir --use-pep517 .

## ---- Runtime stage: slim, no compiler, non-root ----
FROM python:3.15-alpine AS runtime

WORKDIR /app

# Dedicated unprivileged user/group to run the app as
RUN addgroup -S slackme && adduser -S slackme -G slackme

# Bring in only the built venv and app source, no build tools
COPY --from=builder /opt/venv /opt/venv
COPY app.py app.py

ENV PATH="/opt/venv/bin:$PATH"

USER slackme

EXPOSE 5000

# Baked-in health state: every run of this image reports healthy/unhealthy
# with no per-container flags. Probe runs as the unprivileged user; busybox
# wget is in the alpine base. Non-2xx (e.g. /health on bad config) = exit 1.
HEALTHCHECK --interval=30s --timeout=3s --start-period=10s --retries=3 \
    CMD wget -qO- http://127.0.0.1:5000/health >/dev/null 2>&1 || exit 1

# Run with gunicorn instead of the Flask development server
CMD ["gunicorn", "--bind=0.0.0.0:5000", "app:app"]