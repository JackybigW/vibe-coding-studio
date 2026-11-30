# Vibe Coding Studio

**English** | [简体中文](./README.zh-CN.md)

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](./LICENSE)

**Vibe Coding Studio** is an open-source AI full-stack coding workspace where an Engineer Agent plans, implements, verifies, and previews web applications inside isolated per-project Docker sandboxes.

Describe what you want to build in natural language: the agent drafts an execution plan for approval, writes frontend and backend code into a project-scoped workspace, verifies builds and API contracts through automated health and smoke checks, and serves the running app via a same-origin preview gateway.

## Key Features

- **Plan-First Engineer Agent**: Enforces a `draft_plan` approval gate before writing implementation code, persists structured checklists (`todo_write` / `task_update`), and streams assistant replies, progress, terminal logs, and file updates over WebSocket.
- **Multi-Provider OpenAI-Compatible Runtime**: Works with OpenAI-compatible chat completion APIs (configured out of the box for MiniMax, MiMo, and DeepSeek) with unified reasoning extraction, retry policies, tool JSON self-repair, and two-tier context compaction.
- **Isolated Docker Sandboxes**: Runs each project in a dedicated `atoms-sandbox` container with `/workspace` bind mounting, random host port allocation, and hash-based dependency caching (`atoms-deps-cache`) for `pnpm` and `uv`.
- **Same-Origin Preview & Fail-Closed Smoke Gate**: Proxies generated frontend (`:3000`) and backend (`:8000`) services through `/preview/{session_key}/{frontend|backend}/` and validates `/health` plus `.atoms/smoke.json` API contracts before reporting preview readiness.
- **Integrated Web Workspace**: React + TypeScript interface featuring project management, Monaco code editor with live file tree updates, resizable panels, responsive App Viewer, and English/Chinese UI toggle.
- **Authentication & Tenant Isolation**: Email/password registration with bcrypt + Resend verification, Google OIDC (Authorization Code + PKCE), JWT sessions, and per-user project/workspace isolation.

## Architecture Overview

```mermaid
flowchart LR
    User["Browser"] --> Frontend["React / TypeScript Workspace"]
    Frontend --> API["FastAPI Backend"]
    Frontend <--> WS["WebSocket Control Plane"]
    WS --> API

    API --> Auth["Auth Service<br/>JWT / Email / Google OIDC"]
    API --> DB["Database<br/>SQLite / PostgreSQL"]
    API --> Agent["Engineer Runtime<br/>OpenAI-Compatible LLM + Guarded Tools"]
    API --> Preview["Preview Gateway<br/>Same-origin Reverse Proxy"]

    Agent --> Workspace["Project Workspace<br/>{ATOMS_WORKSPACES_ROOT}/{user}/{project}"]
    Workspace --> Docker["Docker Sandbox<br/>/workspace"]
    Docker --> GenFE["Generated Frontend (:3000)"]
    Docker --> GenBE["Generated Backend (:8000)"]
    Preview --> GenFE
    Preview --> GenBE
```

### End-to-End Execution Flow

```mermaid
sequenceDiagram
    participant U as User
    participant FE as Frontend
    participant BE as FastAPI Backend
    participant AG as Engineer Agent
    participant FS as Workspace
    participant DK as Docker Sandbox
    participant SM as Smoke Gate

    U->>FE: Submit prompt
    FE->>BE: Create message + realtime session ticket
    FE->>BE: Connect WebSocket
    BE->>AG: Inject workspace context & runtime contracts
    AG->>U: draft_plan (3-7 steps)
    U->>AG: Approve plan
    AG->>FS: Write docs/plans/*.md & application code
    AG->>BE: Stream file changes, terminal logs & task updates
    BE->>DK: Run start-preview (cached deps + dev servers)
    BE->>DK: Health check (/health)
    BE->>SM: Execute .atoms/smoke.json contract checks
    SM->>BE: Pass / fail
    BE->>FE: preview_ready / preview_failed
```

For a deep dive into tool guardrails, context compaction, data isolation, and preview/smoke verification, see [docs/architecture.md](./docs/architecture.md).

## Tech Stack

| Layer | Technologies |
| --- | --- |
| Frontend | React 18, TypeScript, Vite, Tailwind CSS, Radix UI / shadcn-ui, Monaco Editor, Vitest |
| Backend | FastAPI, SQLAlchemy (async), Pydantic v2, Starlette WebSockets, Pytest |
| Database | SQLite (local development), PostgreSQL + asyncpg (production) |
| Authentication | JWT (`python-jose`), `bcrypt`, Google OIDC (PKCE), Resend |
| LLM Runtime | OpenAI-compatible Python SDK, tool calling, `tiktoken`, `tenacity` |
| Sandbox | Docker, Node.js 20, Python 3, `pnpm`, `uv`, `atoms-deps-cache` |

## Quick Start

### Prerequisites

- **Python** 3.11+ (or [`uv`](https://docs.astral.sh/uv/))
- **Node.js** 20+ and **pnpm**
- **Docker** (required to run per-project preview sandboxes)

### 1. Clone & Configure Environment

```bash
git clone https://github.com/JackybigW/vibe-coding-studio.git
cd vibe-coding-studio
cp .env.example .env
```

Edit `.env` and set at least:

- `JWT_SECRET_KEY` — random secret string (e.g. `openssl rand -hex 32`)
- `APP_AI_BASE_URL`, `APP_AI_KEY`, `APP_AI_DEFAULT_MODEL` — credentials for your OpenAI-compatible LLM provider

### 2. Build the Sandbox Image

```bash
docker build -t atoms-sandbox:latest docker/atoms-sandbox
```

### 3. Start the Backend

```bash
cd app/backend
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
uvicorn main:app --reload --host 0.0.0.0 --port 8000
```

Verify the backend is healthy:

```bash
curl http://localhost:8000/health
# {"status":"healthy"}
```

### 4. Start the Frontend

In a second terminal:

```bash
cd app/frontend
pnpm install
pnpm run dev
```

Open `http://localhost:3000` in your browser. Vite proxies `/api` and `/preview` requests to `http://localhost:8000` during local development.

## Configuration

See [`.env.example`](./.env.example) for the complete template. Key environment variables:

| Variable | Required | Description |
| --- | --- | --- |
| `DATABASE_URL` | Yes | SQLAlchemy database URL (`sqlite:///./atoms.db` for local dev, `postgresql://...` for production) |
| `JWT_SECRET_KEY` | Yes | Signing key for JWT authentication tokens |
| `APP_AI_BASE_URL` | Yes | Base URL for the default OpenAI-compatible LLM endpoint |
| `APP_AI_KEY` | Yes | API key for the default LLM provider |
| `APP_AI_DEFAULT_MODEL` | Yes | Default model name (e.g. `mimo-v2.5-pro`, `MiniMax-M2.7`, `deepseek-v4-pro`) |
| `APP_AI_MIMO_*` / `APP_AI_DEEPSEEK_*` | No | Optional additional providers selectable inside the workspace |
| `OIDC_ISSUER_URL`, `OIDC_CLIENT_ID`, `OIDC_CLIENT_SECRET` | No | Enable Google / OIDC login |
| `RESEND_API_KEY`, `EMAIL_FROM` | No | Enable verification and password-reset emails via Resend |
| `ATOMS_WORKSPACES_ROOT` | No | Host directory for materialized workspaces (default: `/tmp/atoms_workspaces`) |
| `ATOMS_SANDBOX_HTTP_PROXY` / `HTTPS_PROXY` | No | Outbound proxy injected into sandbox containers if needed |
| `FRONTEND_URL` / `PYTHON_BACKEND_URL` | No | Public URLs used for OIDC callbacks and email links |

## Development & Testing

### Backend

```bash
cd app/backend
# Run unit and integration tests (excluding live LLM provider smoke test)
pytest -k "not test_live_llm_provider_smoke"
```

### Frontend

```bash
cd app/frontend
npx tsc --noEmit   # TypeScript typecheck
pnpm run lint      # ESLint
pnpm run test      # Vitest unit tests
pnpm run build     # Production Vite build
```

## Project Structure

```text
vibe-coding-studio/
├── app/
│   ├── backend/                # FastAPI API, WebSocket control plane, OpenManus runtime, tests
│   └── frontend/               # React + TypeScript workspace, Monaco editor, App Viewer, tests
├── deploy/                     # Reference Nginx and systemd templates
├── docker/atoms-sandbox/       # Sandbox Dockerfile, start-preview, start-dev, atoms-deps-cache
├── docs/
│   ├── architecture.md         # System architecture, runtime gates, compaction & sandbox design
│   ├── deployment.md           # Self-hosting guide (Nginx, systemd, PostgreSQL, Docker)
│   ├── app-preview-spec.md     # App Preview technical specification
│   └── design/                 # Feature design specifications
├── scripts/                    # Sandbox image build helper script
├── skills/                     # On-demand agent skill prompts
└── .env.example                # Environment variable template
```

## Roadmap & Known Boundaries

Vibe Coding Studio is under active development. Planned improvements include:

- **Starter Templates**: Ship curated React + Vite and FastAPI starter templates with pre-wired preview and smoke contracts to reduce zero-shot variance.
- **Multi-Agent Orchestration**: Expand from a single Engineer Agent to coordinated Leader, Engineer, Reviewer, and Debugger roles over the existing WebSocket control plane.
- **Automated Eval Suite & Security Hardening**: Add regression benchmarks for generated full-stack apps and tighten/retire legacy generic CRUD `/all` endpoints alongside stricter RBAC boundaries.

## Contributing

Contributions are welcome! Please read [CONTRIBUTING.md](./CONTRIBUTING.md) before opening a pull request.

## License

This project is licensed under the [MIT License](./LICENSE).
