# Multi-stage Dockerfile audit — 2026-12-09

Skills used: `multi-stage-dockerfile` (image shape), `github-actions-hardening` (installed only; `.github/workflows/deploy.yml` was not edited). `shadcn`, `typesafe-ai`, and `playwright-cli` were installed for the template and were not applied to this change.

## Findings

The Dockerfile on `main` already had four stages (`web-builder`, `api`, `web`, `platform`) and the lean deploy contract:

- CI builds `target: platform`, context `.`, file `Dockerfile`.
- It pushes `ghcr.io/<owner>/<repo>:<full github.sha>`, plus `latest` on `main`.
- `update-gitops` rewrites one image line and commits `deploy(__PROJECT_NAME__): <sha>`.
- `platform` and `api` expose 8000 and run `uvicorn app.main:app` on `0.0.0.0:8000`.
- `server/app/main.py` serves `/app/static` at `/assets` with an SPA fallback.
- `/health` returns `{"status":"ok"}`.
- `api` and `web` are what `docker-compose.yml` builds. `web` listens on 3099.

What was weak:

- Base tags floated: `node:22-alpine`, `python:3.12-slim`, `nginx:alpine`.
- `api` and `platform` each ran their own `pip install`.
- No stage set `USER` or `HEALTHCHECK`.
- `.dockerignore` left `.github`, `.cursor`, `.agents`, docs, and compose metadata in the build context.
- `web-builder` runs `npm ci` with devDependencies present, which the Vite build needs.

## Planned changes

- Pin the base tags to the images those floating tags were on 2026-12-09.
- Share one `python-deps` stage between `api` and `platform`.
- Run `api` and `platform` as uid 10001 (`app`), with static files owned by that uid.
- Add a Python `HEALTHCHECK` for `http://127.0.0.1:8000/health` on `api` and `platform`.
- Tighten `.dockerignore` without dropping `server/`, `nginx/`, `client/`, or the frontend build inputs.
- Keep the stage names, the uvicorn command, port 8000, the `/app/static` copy, and every `__PROJECT_NAME__` placeholder.

## Decisions for Shaun

- **No image digests.** Exact tags match the skill examples. A digest pin would freeze security rebuilds of the same tag in every app cloned from this template.
- **Node tag is `node:22-alpine3.25`, not `node:22.23.5-alpine3.25`.** Today's `node:22-alpine` digest is `sha256:750acbd93d017727b50aec1285cbc6a2a0321a87163aefc5a4fe8d0b78d35735`, and that digest is also `node:22-alpine3.25` (published 2026-12-09). The container's Node binary is v22.23.5. The patch tag `node:22.23.5-alpine3.25` is a different image (`sha256:4e5e4d771c83a7427bf92fa7706b43a3bb0e0374ff2583319a4af2e46e05e694`, 2026-12-04). Pinning the patch tag would not match today's floating tag.
- **Python tag is `python:3.12.16-slim`.** Same digest as `python:3.12-slim` and `python:3.12.16-slim-trixie` (`sha256:5b5fe805d367f8f5a359ded6ab2652b7f9a206453ee6ee789c0045ba6ec15016`, Debian 13).
- **Nginx tag is `nginx:1.31.10-alpine`.** Same digest as `nginx:alpine` (`sha256:7fc0fb4af7bf006aeb31aea88069976060f8f0a0a86b667126742cc17f4e31ae`). That is the current mainline Alpine tag, not a stable line. Moving to stable would change the image this template builds today.
- **No distroless and no Alpine Python.** The contract needs `uvicorn` on `PATH` and a Python healthcheck. `python:3.12-slim` already drops the compiler toolchain.
- **No `NODE_ENV=production` before `npm ci`.** Vite and its plugins are devDependencies. Setting that env first would skip them and break the frontend build.
- **No `USER` on `web`.** Only `api` and `platform` drop privileges. The nginx stage keeps the image default so its pid and temp files still work.
- **`USER 10001` instead of `USER app`.** The account is still named `app` (uid/gid 10001, nologin shell). Numeric id and `COPY --chown=10001:10001` clear hadolint DL3066. `id` inside the running container is `uid=10001(app)`.
- **`PYTHONDONTWRITEBYTECODE=1` and `PYTHONUNBUFFERED=1`.** The non-root process does not need to write `.pyc` files. HTTP responses are unchanged.
- **`HEALTHCHECK` is Docker-only.** `api` and `platform` check `/health` with `python -c` and `urllib` (slim has no curl). Kubernetes probes are unchanged because `deploy.yml` was not edited.
- **Pre-existing lint failure left as-is.** `npm run lint` fails in `client/context/AuthContext.jsx:38` (`react-refresh/only-export-components`). `npm ci` and `npm run build` succeed. This change does not touch that file.

## Image sizes

`docker image ls` on this machine (arm64):

| Target | Before | After |
| --- | --- | --- |
| platform | 196MB | 188MB |
| api | 196MB | 188MB |
| web | 68.8MB | 68.8MB |

The platform pip layer is 51.1MB before and 43MB after. `web` is unchanged. `api` and `platform` now share the `python-deps` layer when both are built on the same machine.

## Validation

Before and after, the platform container was published on host port 18000 because something was already listening on 8000. The process inside still listens on 8000.

- `GET /health` returned `{"status":"ok"}` before and after.
- `GET /` returned HTTP 200 HTML titled `__PROJECT_NAME__`, with `/assets/...` script and stylesheet links, before and after.
- After the change, `docker exec` showed `uid=10001(app)` and the static files were readable. Docker's `HEALTHCHECK` reached `healthy`.
- `npm ci` and `npm run build` succeeded. `npm run lint` failed with the existing `AuthContext.jsx` error both times.
- hadolint reported nothing on the original Dockerfile (exit 0). The first draft failed DL3066 (info) on a non-numeric user. The final Dockerfile is exit 0.
- `.github/workflows/deploy.yml` was not modified. This branch was not used to run or dispatch that workflow.

## Changes made

- This audit.
- Installed `.agents/skills/` for `multi-stage-dockerfile`, `github-actions-hardening`, `shadcn`, `typesafe-ai`, and `playwright-cli`, with `skills-lock.json`. Local `main` already had the multi-stage skill in an unpushed commit; this branch adds the other four and lists all five in `AGENTS.md`.
- Updated `Dockerfile` and `.dockerignore` as described above. Stage names, the uvicorn command, port 8000, the static path, and `__PROJECT_NAME__` are unchanged.

## Left for Shaun

- Add digest pins if bit-for-bit builds matter more than picking up rebuilds of the same tag.
- Switch Node to `node:22.23.5-alpine3.25` only if that tag is republished onto digest `sha256:750acbd93d01...`, or accept that it is currently an older image.
- Move nginx off mainline `1.31.10` onto a stable tag if that is preferred.
- Fix the existing `AuthContext.jsx` react-refresh lint error.
- Run `github-actions-hardening` against `deploy.yml` in a separate change. This pass left the workflow alone so the wip branch cannot deploy.
