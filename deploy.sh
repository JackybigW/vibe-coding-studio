#!/usr/bin/env bash
# =============================================================================
# deploy.sh — Reference deployment script for Vibe Coding Studio
#
# Usage:
#   DEPLOY_SERVER=user@your-server.example.com \
#   DEPLOY_REMOTE_PATH=/opt/vibe-coding-studio \
#   ./deploy.sh
#
# Optional environment variables:
#   DEPLOY_SERVICE      systemd service name (default: atoms-backend)
#   DEPLOY_HEALTH_URL   backend health check URL on remote host (default: http://127.0.0.1:8001/health)
#   DEPLOY_PUBLIC_URL   public URL printed after deployment (optional)
# =============================================================================

set -euo pipefail

SERVER="${DEPLOY_SERVER:-}"
SERVER_PATH="${DEPLOY_REMOTE_PATH:-/opt/vibe-coding-studio}"
SERVICE_NAME="${DEPLOY_SERVICE:-atoms-backend}"
HEALTH_URL="${DEPLOY_HEALTH_URL:-http://127.0.0.1:8001/health}"
PUBLIC_URL="${DEPLOY_PUBLIC_URL:-}"
LOCAL_PATH="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

log()  { echo ""; echo "==> $1"; }
ok()   { echo "    ✓ $1"; }
fail() { echo "    ✗ $1" >&2; exit 1; }

if [[ -z "$SERVER" ]]; then
  fail "DEPLOY_SERVER is required (e.g. DEPLOY_SERVER=ubuntu@your-server.example.com ./deploy.sh)"
fi

log "[1/3] Pre-flight checks..."

if ! git -C "$LOCAL_PATH" rev-parse --git-dir >/dev/null 2>&1; then
  fail "Not inside a git repository: $LOCAL_PATH"
fi

if ! ssh -o ConnectTimeout=5 -o BatchMode=yes "$SERVER" "exit" 2>/dev/null; then
  fail "SSH connection failed: $SERVER"
fi

ok "Git repository verified"
ok "SSH connectivity verified"

log "[2/3] Syncing repository files to $SERVER:$SERVER_PATH..."

rsync -az --delete \
  --exclude='.git' \
  --exclude='node_modules' \
  --exclude='__pycache__' \
  --exclude='*.pyc' \
  --exclude='.venv' \
  --exclude='.env' \
  --exclude='.env.*' \
  --exclude='dist' \
  --exclude='logs' \
  --exclude='*.db' \
  "$LOCAL_PATH/" \
  "$SERVER:$SERVER_PATH/"

ok "Files synced"

log "[3/3] Rebuilding frontend and restarting $SERVICE_NAME..."

ssh "$SERVER" bash -s -- "$SERVER_PATH" "$SERVICE_NAME" "$HEALTH_URL" << 'REMOTE'
  set -euo pipefail
  SERVER_PATH="$1"
  SERVICE_NAME="$2"
  HEALTH_URL="$3"

  echo "  -> Building frontend..."
  cd "$SERVER_PATH/app/frontend"
  pnpm run build 2>&1 | tail -5

  echo "  -> Restarting backend service ($SERVICE_NAME)..."
  systemctl restart "$SERVICE_NAME"
  sleep 2

  STATUS="$(systemctl is-active "$SERVICE_NAME")"
  if [[ "$STATUS" != "active" ]]; then
    echo "  -> Service status: $STATUS" >&2
    systemctl status "$SERVICE_NAME" --no-pager | tail -10 >&2
    exit 1
  fi
  echo "  -> Service status: active"

  HEALTH=""
  for _ in $(seq 1 10); do
    if HEALTH="$(curl -fsS "$HEALTH_URL" 2>/dev/null)"; then
      break
    fi
    sleep 1
  done

  if [[ -z "$HEALTH" ]]; then
    echo "  -> Health check failed: $HEALTH_URL" >&2
    journalctl -u "$SERVICE_NAME" --no-pager -n 20 >&2
    exit 1
  fi
  echo "  -> Health check passed: $HEALTH"
REMOTE

echo ""
echo "============================================="
echo "  Deployment complete"
echo "  Commit : $(git -C "$LOCAL_PATH" log --oneline -1)"
echo "  Target : $SERVER:$SERVER_PATH"
if [[ -n "$PUBLIC_URL" ]]; then
  echo "  URL    : $PUBLIC_URL"
fi
echo "============================================="
