# -------- Web build stage --------
FROM node:22-alpine3.25 AS web-builder

WORKDIR /app

# Vite and its plugins are devDependencies, so this stage stays
# off NODE_ENV=production until after npm ci.
COPY package.json package-lock.json ./
RUN npm ci
COPY . .
RUN npm run build

# -------- Python dependencies shared by api and platform --------
FROM python:3.12.16-slim AS python-deps

WORKDIR /app

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1 \
    PIP_NO_CACHE_DIR=1

COPY server/requirements.txt ./
RUN pip install --no-cache-dir -r requirements.txt \
    && groupadd --gid 10001 app \
    && useradd --uid 10001 --gid app --create-home --shell /usr/sbin/nologin app

# -------- API image (FastAPI/Uvicorn) --------
FROM python-deps AS api

COPY --chown=10001:10001 server/app ./app

USER 10001

EXPOSE 8000

HEALTHCHECK --interval=30s --timeout=3s --start-period=10s --retries=3 \
    CMD ["python", "-c", "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/health')"]

CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]

# -------- Web image (Nginx serving Vite build) --------
FROM nginx:1.31.10-alpine AS web

# Copy built frontend into Nginx default html dir
COPY --from=web-builder /app/dist /usr/share/nginx/html

# Nginx config (expects to listen on 3099 and proxy /api to the 'backend' service)
COPY nginx/nginx.conf /etc/nginx/conf.d/default.conf

EXPOSE 3099

# -------- Platform image (single container for k8s) --------
FROM python-deps AS platform

COPY --chown=10001:10001 server/app ./app
COPY --from=web-builder --chown=10001:10001 /app/dist ./static

USER 10001

EXPOSE 8000

HEALTHCHECK --interval=30s --timeout=3s --start-period=10s --retries=3 \
    CMD ["python", "-c", "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/health')"]

CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
