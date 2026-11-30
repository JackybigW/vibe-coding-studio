# Self-Hosting & Deployment Guide

This guide describes how to deploy **Vibe Coding Studio** on a Linux host with Nginx, systemd, PostgreSQL, and Docker.

## Recommended Request Topology

```text
HTTPS Ingress (TLS Proxy / Cloudflare Tunnel)
  -> Nginx (:80 / :8000)
       ├── /          -> Static SPA (app/frontend/dist)
       ├── /api/      -> FastAPI Backend (127.0.0.1:8001, HTTP + WebSocket)
       └── /preview/  -> Preview Gateway (127.0.0.1:8001, HTTP + WebSocket)
```

## 1. Prerequisites

- Linux server with Docker Engine running
- Node.js 20+ and `pnpm`
- Python 3.11+ (or `uv`)
- Nginx
- PostgreSQL 15+ (recommended for production; SQLite works for single-node local testing)

## 2. Prepare Environment Configuration

Clone the repository onto your server (for example `/opt/vibe-coding-studio`), then copy `.env.example` to `.env`:

```bash
cp .env.example .env
```

Update at least:

- `DATABASE_URL`: PostgreSQL connection string (URL-encode special characters like `@` in passwords as `%40`)
- `JWT_SECRET_KEY`: cryptographically random string (64+ characters)
- `APP_AI_BASE_URL`, `APP_AI_KEY`, `APP_AI_DEFAULT_MODEL` (and optional `APP_AI_MIMO_*` / `APP_AI_DEEPSEEK_*`)
- `FRONTEND_URL` and `PYTHON_BACKEND_URL` matching your public domain
- `ENVIRONMENT=prod`
- Optional: `OIDC_*` for Google OIDC sign-in and `RESEND_API_KEY` / `EMAIL_FROM` for transactional verification emails

> **Note for systemd `EnvironmentFile`**: quote values containing spaces (for example `OIDC_SCOPE="openid email profile"`).

## 3. Build the Sandbox Docker Image

Every generated project runs inside an isolated container built from `docker/atoms-sandbox`:

```bash
docker build -t atoms-sandbox:latest docker/atoms-sandbox
```

If your host requires an outbound HTTP proxy during image builds, you can pass build args or use the retry helper script:

```bash
ATOMS_SANDBOX_IMAGE_TAG=atoms-sandbox:latest \
ATOMS_PROXY_URL=http://127.0.0.1:7890 \
scripts/build-atoms-sandbox.sh
```

If running containers also need an outbound proxy to reach package registries, set `ATOMS_SANDBOX_HTTP_PROXY`, `ATOMS_SANDBOX_HTTPS_PROXY`, `ATOMS_SANDBOX_ALL_PROXY`, and `ATOMS_SANDBOX_NO_PROXY` in `.env`.

## 4. Install Dependencies & Build Frontend

```bash
# Backend virtual environment
cd /opt/vibe-coding-studio/app/backend
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt

# Frontend production bundle
cd /opt/vibe-coding-studio/app/frontend
pnpm install --frozen-lockfile
pnpm run build
```

## 5. Configure systemd Service

Copy and adapt the template in [`deploy/atoms-backend.service`](../deploy/atoms-backend.service):

```bash
sudo cp deploy/atoms-backend.service /etc/systemd/system/atoms-backend.service
# Edit paths in /etc/systemd/system/atoms-backend.service if your install path differs
sudo systemctl daemon-reload
sudo systemctl enable --now atoms-backend
sudo systemctl status atoms-backend
```

Verify the backend health endpoint:

```bash
curl -fsS http://127.0.0.1:8001/health
```

## 6. Configure Nginx

Copy and adapt [`deploy/nginx-atoms.conf`](../deploy/nginx-atoms.conf):

```bash
sudo cp deploy/nginx-atoms.conf /etc/nginx/conf.d/vibe-coding-studio.conf
# Update `server_name` and `root` to match your domain and install directory
sudo nginx -t
sudo systemctl reload nginx
```

Key reverse proxy settings already included in the template:

- `proxy_http_version 1.1`, `Upgrade`, and `Connection "upgrade"` for WebSocket sessions (`/api/` and `/preview/`)
- `proxy_set_header Host $http_host;` to preserve ports for OAuth/OIDC callback URLs
- `proxy_buffering off;` for real-time streaming responses
- SPA fallback (`try_files $uri $uri/ /index.html;`) for React Router paths

## 7. Automated Redeployment Script

[`deploy.sh`](../deploy.sh) provides a reference SSH/rsync deployment script parameterized via environment variables:

```bash
DEPLOY_SERVER=ubuntu@your-server.example.com \
DEPLOY_REMOTE_PATH=/opt/vibe-coding-studio \
DEPLOY_PUBLIC_URL=https://your-domain.example.com \
./deploy.sh
```

The script syncs source files (excluding `.env`, `.git`, `node_modules`, `.venv`, and local databases), rebuilds the frontend bundle, restarts `atoms-backend`, and verifies `/health`.
