# Architecture Guide

This document describes the runtime architecture of **Vibe Coding Studio**, covering authentication and tenant isolation, the Engineer Agent runtime, tool guardrails, context compaction, Docker sandboxes, and the preview/smoke verification pipeline.

## System Overview

Vibe Coding Studio separates responsibilities into three layers:

1. **Product Layer (`app/frontend`)**: React + TypeScript workspace providing project management, real-time agent chat, Monaco code editor, task checklist, terminal stream, and live application preview.
2. **Control Layer (`app/backend`)**: FastAPI service managing authentication, persistence, WebSocket agent sessions, tool guardrails, sandbox lifecycle, preview reverse proxy, smoke checks, and telemetry.
3. **Execution Layer (`docker/atoms-sandbox`)**: Per-project Docker containers that isolate generated application dependencies, dev servers, and shell commands from the host system.

```mermaid
flowchart LR
    User["Browser"] --> Frontend["React / TypeScript UI"]
    Frontend --> API["FastAPI Backend"]
    Frontend <--> WS["WebSocket Control Plane"]
    WS --> API

    API --> Auth["Auth Service<br/>JWT / Email / Google OIDC"]
    API --> DB["SQLAlchemy Async<br/>SQLite / PostgreSQL"]
    API --> Agent["Engineer Runtime<br/>OpenAI-Compatible LLM + Tools"]
    API --> Preview["Preview Gateway<br/>Same-origin Reverse Proxy"]

    Agent --> Tools["Guarded Tools<br/>bash / editor / plan / todo / task / skill"]
    Tools --> Workspace["Isolated Project Workspace<br/>{ATOMS_WORKSPACES_ROOT}/{user}/{project}"]
    Workspace --> Docker["Docker Sandbox<br/>/workspace bind mount"]
    Docker --> GenFE["Generated Frontend<br/>Vite :3000"]
    Docker --> GenBE["Generated Backend<br/>FastAPI :8000"]
    Preview --> GenFE
    Preview --> GenBE

    API --> Telemetry["Run Logs & Telemetry"]
```

## Authentication & Data Isolation

Core files:

- `app/backend/models/auth.py`
- `app/backend/services/auth.py`
- `app/backend/services/email_service.py`
- `app/backend/routers/auth.py`
- `app/frontend/src/contexts/AuthContext.tsx`

### Email / Password Flow

- Passwords are hashed with `bcrypt` (never stored in plaintext).
- Email accounts use `email|{uuid}` IDs to separate them cleanly from OIDC identities.
- New accounts start with `is_verified=false` and receive a 24-hour `EmailVerificationToken` (dispatched via Resend when `RESEND_API_KEY` is configured).
- Password resets use single-use 1-hour `PasswordResetToken` records.

### Google OIDC Flow

- Implements OIDC Authorization Code + PKCE (`/api/v1/auth/login` -> `/api/v1/auth/callback`).
- `state`, `nonce`, `code_verifier`, and `code_challenge` are persisted in `oidc_states` to protect against CSRF and replay attacks.
- ID tokens are verified against provider JWKS (signature, issuer, audience, nonce, expiration) before issuing a Vibe Coding Studio JWT.

### Workspace & Tenant Isolation

- Primary project, file, message, and task routes authenticate via `get_current_user` and filter by `user_id`.
- `projects` enforces a `(user_id, project_number)` unique constraint per user.
- Project files are stored in the database (`project_files`) and materialized onto the host at `{ATOMS_WORKSPACES_ROOT}/{user_id}/{project_id}` (default `/tmp/atoms_workspaces/...`).
- Each project's Docker container bind-mounts only its own workspace directory at `/workspace`, preventing cross-project or host filesystem access.

## Engineer Agent Runtime

Core files:

- `app/backend/openmanus_runtime/llm.py`
- `app/backend/openmanus_runtime/config.py`
- `app/backend/openmanus_runtime/agent/base.py`
- `app/backend/openmanus_runtime/agent/toolcall.py`
- `app/backend/services/engineer_runtime.py`
- `app/backend/services/approval_gate.py`
- `app/backend/services/agent_task_store.py`
- `app/backend/services/runtime_telemetry.py`

### Multi-Provider LLM Support

The runtime uses an OpenAI-compatible chat completions client supporting multiple model providers configurable via environment variables (`APP_AI_*`, `APP_AI_MIMO_*`, `APP_AI_DEEPSEEK_*`, or `OPENMANUS_*`).

- Reasoning content is normalized across providers (`<think>...</think>` blocks and `reasoning_content` fields) so thinking output and user-facing replies remain cleanly separated.
- Tool calls use non-streaming completion requests to receive structured `tool_calls`, while the control plane streams assistant replies, progress updates, terminal logs, file changes, and task updates over WebSocket.
- Retry policies distinguish transient errors (408/409/429/5xx) from deterministic 400 errors; malformed tool JSON is fed back to the active agent for self-repair instead of failing blindly.
- Token counting prefers `tiktoken` and falls back to character-based estimation if tokenizer encodings are unavailable offline.

### Two-Layer Prompting & Runtime Gates

1. **Base SWE Prompt (`app/backend/openmanus_runtime/prompt/swe.py`)**: Establishes software engineering discipline and tool-first execution.
2. **Project Runtime Prompt (`app/backend/services/engineer_runtime.py`)**: Injects workspace boundaries, preview contracts, smoke check requirements, and verification commands.

Rather than relying on prompts alone, the runtime enforces hard gates:

| Tool / Gate | Responsibility |
| --- | --- |
| `draft_plan` + `approval_gate` | Blocks implementation writes until a 3–7 step plan is drafted and approved by the user |
| `str_replace_editor` | Scoped strictly inside `/workspace`; rejects host path escapes |
| `bash` | Runs commands inside workspace/sandbox context; blocks risky inline file-write shortcuts and rewrites common install commands through `atoms-deps-cache` |
| `todo_write` / `task_update` | Persists up to 8 checklist tasks with at most one `in_progress` task at a time; prevents skipping blocked tasks |
| `load_skill` | Loads domain skill documents on demand to keep the base system prompt compact |
| `terminate` | Explicitly completes a run after verification checks pass |

### Memory & Context Compaction

- **Persistent project memory**: `messages`, `project_files`, and `agent_tasks` tables restore conversation history, workspace files, and checklist state across sessions.
- **Run memory & telemetry**: Active runs track conversation messages in `Memory` and write structured artifacts (`latest.json`, `latest.jsonl`, `latest_metrics.jsonl`).
- **Two-tier compaction**:
  - *Micro-compact* replaces older verbose tool outputs with brief placeholders while keeping recent tool outputs and key file reads intact.
  - *Auto-compact* triggers around ~50k estimated tokens, summarizing middle history into a compact state summary (completed work, decisions, constraints, remaining steps) while preserving the initial task and recent turns.

## Docker Sandbox, Preview Gateway & Smoke Gate

Core files:

- `docker/atoms-sandbox/Dockerfile`
- `docker/atoms-sandbox/start-preview`
- `docker/atoms-sandbox/start-dev`
- `docker/atoms-sandbox/atoms-deps-cache`
- `app/backend/services/sandbox_runtime.py`
- `app/backend/routers/preview_gateway.py`

### Sandbox Lifecycle

1. Each project runs in a dedicated container built from `atoms-sandbox:latest` (Node 20, Python 3, `pnpm`, `uv`).
2. Containers run idle (`sleep infinity`) and execute `start-preview` on demand.
3. Container ports (`3000` for frontend, `8000` for backend) are bound to random host ports to prevent collisions; clients never connect to container ports directly.
4. `atoms-deps-cache` caches frontend `node_modules` and backend `.venv` directories by manifest/lockfile hash to avoid redundant installs across preview restarts.

### Preview Contract & Smoke Verification

Generated applications provide `.atoms/preview.json` describing how to start frontend and backend services. During `start-preview`:

1. Frontend and backend dependencies are installed or restored from cache.
2. Runtime base-path variables (`ATOMS_PREVIEW_FRONTEND_BASE`, `ATOMS_PREVIEW_BACKEND_BASE`, `VITE_ATOMS_PREVIEW_BACKEND_BASE`) are injected so assets and API calls resolve through the same-origin gateway:
   - `/preview/{session_key}/frontend/`
   - `/preview/{session_key}/backend/`
3. Backend health checks verify service readiness (`/health`).
4. If the generated backend exposes business endpoints beyond `/health` in its OpenAPI schema, the smoke gate requires `.atoms/smoke.json` and executes the contract checks (failing closed on OpenAPI parse errors, non-200 responses, or schema/binary assertions).
5. Only after health and smoke checks pass does the backend emit `preview_ready` to the frontend.

## Additional Design Documents

- [App Preview Technical Spec](./app-preview-spec.md)
- [Full-Stack App View Preview Design](./design/2026-04-21-app-view-full-stack-preview-design.md)
- [Realtime Workspace Orchestration Design](./design/2026-04-21-leader-engineer-realtime-orchestration-design.md)
- [Engineer Orchestration Layer Design](./design/2026-04-22-alex-orchestration-design.md)
- [Chat Streaming & Stop Control Design](./design/2026-04-23-chat-streaming-and-stop-design.md)
- [Preview Runtime Stability Design](./design/2026-04-23-preview-runtime-stability-design.md)
