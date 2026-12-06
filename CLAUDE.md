# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

SlackMe is a Flask-based webhook service that forwards SMS messages to Slack. Created to work around Anveo VoIP SMS limitations, it receives incoming SMS messages via GET requests and posts them to a Slack channel using the Slack Web API.

## Architecture

**Single-file application** (`app.py`):
- Flask web server with ProxyFix middleware for reverse proxy deployment
- Slack SDK integration via `slackAlert()` helper function
- Query parameter-based authentication using pre-shared token
- Environment variable configuration via python-dotenv

**Authentication flow**: GET request → validate auth token → validate required params → format Slack blocks → send to #Alerts channel

**Key limitation**: Uses GET requests with query parameters (not POST) because the sending service doesn't support POST or custom headers. Relies on HTTPS and periodic token rotation for security.

## Development Commands

**Setup environment**:
```bash
python -m venv .venv
source .venv/bin/activate  # On Windows: .venv\Scripts\activate
pip install -e ".[dev]"
```
- Dependencies (runtime and dev/test) are declared in `pyproject.toml`, not separate `requirements.txt` files — `requirements.txt`/`dev-requirements.txt` no longer exist. The `dev` extra includes `pytest` and `pytest-mock`.

**Run tests**:
```bash
pytest                    # Run all tests
pytest test_app.py        # Run specific test file
pytest -v                 # Verbose output
pytest -k test_name       # Run specific test by name
```

**Run locally**:
```bash
python app.py             # Runs on port 5000
# or
flask run                 # Alternative using Flask CLI
```

**Docker**:
```bash
docker build --build-arg VERSION=0.0.1 -t slackme .
docker run -p 5000:5000 -e SLACK_BOT_TOKEN=xxx -e AUTH_TOKEN=xxx slackme
```
- The `VERSION` build-arg (mapped to `SETUPTOOLS_SCM_PRETEND_VERSION`) is required unless building from a fully intact git checkout — `setuptools_scm` can't infer a version from a shallow/tarball build context otherwise.

## Required Environment Variables

- `SLACK_BOT_TOKEN`: Slack bot OAuth token for posting messages
- `AUTH_TOKEN`: Pre-shared secret for authenticating incoming requests

Create a `.env` file in the project root for local development (already gitignored).

## Testing

Tests use pytest with pytest-mock for Slack API mocking. The test suite in `test_app.py` covers:
- Auth token validation (missing, incorrect)
- Required parameter validation (from, message)
- Successful message handling with mocked Slack calls
- `/health` endpoint: 200 when both tokens are set, 500 when either is missing

Mock the `slackAlert` function to prevent actual Slack API calls during tests.

## Code Patterns

- **Error handling**: Uses Flask's `abort()` with HTTP status codes and descriptions
- **Slack message format**: Messages use Block Kit with sections and dividers
- **Channel targeting**: Currently hard-coded to `#Alerts` in app.py:72
- **WSGI configuration**: ProxyFix configured for x-for, x-host, x-prefix, x-proto headers

## Docker Image

The `Dockerfile` uses a **multi-stage build** on `python:3.15-alpine`:

- **`builder` stage**: Installs `gcc musl-dev libffi-dev openssl-dev` via apk and compiles the app + dependencies into a venv at `/opt/venv`. These build tools exist only in this stage.
  - Needed because `slack-sdk` pulls in `cryptography`/`cffi`, and Alpine's musl libc has no pre-built PyPI wheels for those — pip must compile them from C source. The project's own package also builds via PEP 517 (`setuptools` + `setuptools_scm`), requiring `pip install setuptools wheel`.
- **`runtime` stage**: Fresh `python:3.15-alpine` base; only `/opt/venv` and `app.py` are copied in. No compiler or build headers are present in the final image (verified: `gcc`/`cc` absent, only the `libgcc` runtime lib remains).
- Runs as a dedicated non-root user (`slackme`), not root.
- `CMD` uses `gunicorn` (added as a pyproject.toml dependency) instead of the Flask development server (`flask run`), which isn't meant for production use.

When modifying dependencies or the build, keep build-only tools (compilers, dev headers) confined to the `builder` stage — never add them to the `runtime` stage.
