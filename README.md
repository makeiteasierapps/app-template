# App Template

GitHub template repository for full-stack apps deployed on the platform. Use this as the starting point for every new application.

## Stack

- **Frontend**: React 19 + Vite 7, Tailwind CSS v4, shadcn/ui components, React Router
- **Backend**: FastAPI (Python 3.12), Uvicorn
- **Database**: MongoDB via Motor (opt-in)
- **Deployment**: Docker → GHCR → GitOps (FluxCD) → Kubernetes
- **CI/CD**: GitHub Actions (build on push to `main` or `workflow_dispatch` on `main`, update gitops image tag). `.github/dependabot.yml` groups weekly minor and patch bumps for actions and base images (semver majors ignored). npm and pip stay on their ranges.

---

## Quick Start

### 1. Create a new repo from this template

Click **"Use this template"** on GitHub → name your repo (e.g., `my-app`).

```bash
git clone https://github.com/makeiteasierapps/my-app.git
cd my-app
```

### 2. Initialize the project

```bash
./init.sh my-app
```

This replaces `__PROJECT_NAME__` across all files with your app name.

### 3. Local development

**Without Docker:**

```bash
# Frontend (terminal 1)
npm install
npm run dev          # → http://localhost:3000

# Backend (terminal 2)
cd server
python -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
cp .env.example .env
uvicorn app.main:app --reload --port 8000
```

The Vite dev server proxies `/api` requests to the backend automatically.

**With Docker:**

```bash
docker compose up --build
```

- Frontend: http://localhost:3099 (nginx + Vite build)
- Backend: proxied at `/api` from the frontend container

---

## Deploying to the Platform

Kubernetes runs one container: the `platform` image, listening on port 8000.

### One-time setup (per app)

1. **Create the app in Observatory** (Deploy UI):
   - Generates Kubernetes manifests in the gitops repo (`apps/<app-name>/`)
   - Commits an age-encrypted env Secret at `clusters/primary/apps/secrets/<app-name>-env.yaml`
   - Creates the DNS record pointing to the cluster ingress
2. **Store `GITOPS_TOKEN`** on the app repo’s GitHub Actions environment named `production`. Limit that environment’s deployment branches to `main`. The token is a fine-grained PAT for `makeiteasierapps/gitops` only, with Contents read and write.

### Ongoing deploys

A push to `main`, or a `workflow_dispatch` run on `main`, builds the `platform` Dockerfile target, pushes `ghcr.io/makeiteasierapps/<app>:<full-commit-sha>` to GHCR, and updates only that image line in `gitops/apps/<app>/deployment.yaml`. Flux rolls out the new image within about a minute. Pull requests do not build the image or update gitops.

The first push to `main` publishes the GHCR image cleanly even before Observatory creates the gitops manifests. If `gitops/apps/<app>/deployment.yaml` is not there yet, the workflow prints a notice and skips the gitops update instead of failing. After Observatory Deploy creates that file, later pushes update the image line as usual.

The same push also publishes `latest` on GHCR. The tag written to gitops is the full commit SHA.

---

## Project Structure

```
├── .github/workflows/
│   └── deploy.yml              # CI/CD: build + push GHCR + update gitops
├── client/
│   ├── App.jsx                 # Root React component
│   ├── index.css               # Tailwind v4 + shadcn theme
│   └── main.jsx                # React entry point with Router
├── server/
│   ├── app/
│   │   ├── __init__.py
│   │   ├── main.py             # FastAPI app + static file serving
│   │   ├── db.py               # MongoDB client (opt-in)
│   │   └── routes/
│   │       └── items.py        # Sample CRUD routes (opt-in)
│   ├── .env.example
│   └── requirements.txt
├── nginx/
│   └── nginx.conf              # Local dev: proxies /api to backend
├── .dockerignore
├── .gitignore
├── components.json             # shadcn/ui config
├── docker-compose.yml          # Local dev (frontend + backend + MongoDB)
├── Dockerfile                  # Multi-target: api, web, platform
├── eslint.config.js
├── index.html
├── init.sh                     # One-time placeholder replacement
├── jsconfig.json
├── package.json
├── vite.config.js
└── README.md
```

### Dockerfile targets

| Target | Purpose | Used by |
|--------|---------|---------|
| `web-builder` | Builds the Vite frontend | Internal stage |
| `api` | FastAPI backend only | `docker-compose` (local dev) |
| `web` | Nginx serving built frontend | `docker-compose` (local dev) |
| `platform` | Single container: FastAPI + built frontend | CI/CD → Kubernetes |

---

## MongoDB (Opt-in)

The template includes MongoDB support that's disabled by default.

### Enable MongoDB

1. **Uncomment** `motor>=3.3.0` in `server/requirements.txt`
2. **Uncomment** the MongoDB env vars in `server/.env.example` (and your `.env`)
3. **Uncomment** the router import in `server/app/main.py`:
   ```python
   from app.routes.items import router as items_router
   app.include_router(items_router, prefix="/api")
   ```

### Local dev database

**Local dev always uses a local database.** The `docker-compose.yml` includes a MongoDB 8.0 service with dev-only credentials (`dev`/`dev`). Never use production credentials locally.

```bash
cp server/.env.example server/.env   # Already has local MongoDB credentials
docker compose up -d mongodb         # Start just MongoDB, or `docker compose up --build` for everything
```

### Environment separation

The same three env vars are used everywhere — only the values differ:

| Environment | `MONGO_URI` | `MONGO_USERNAME` / `MONGO_PASSWORD` | Source |
|-------------|-------------|-------------------------------------|--------|
| Local dev | `mongodb://localhost:27017` | `dev` / `dev` | `server/.env` |
| Production | `mongodb://mongo-svc.mongodb.svc.cluster.local:27017/admin` | app name / dedicated Secret | Deployment env plus the age-encrypted password Secret |

When deploying via Observatory, check **"Needs MongoDB"**. `MONGO_USERNAME` is the app name. `MONGO_PASSWORD` is a new random value in the age-encrypted env Secret. The MongoDB user for the app still has to be added before the app can authenticate.

---

## Environment Variables

Production env vars are age-encrypted in gitops and applied by Flux:

1. **Secret file**: `clusters/primary/apps/secrets/<app-name>-env.yaml`
2. **Applied by Flux** as the Kubernetes Secret `<app-name>-env`
3. **Injected into the pod** via `envFrom` in the Deployment manifest

Set them in Observatory → **Apps** → the app → **Settings** → **Environment Variables**. **Save & apply** commits the encrypted Secret and rolls the pods.

---

## Secrets Flow

```
Age-encrypted Secret (clusters/primary/apps/secrets/<app>-env.yaml)
    ↓ Flux decrypts and applies
Kubernetes Secret (<app>-env)
    ↓ envFrom
Pod environment variables
```
