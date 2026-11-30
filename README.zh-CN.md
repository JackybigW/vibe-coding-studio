# Vibe Coding Studio

[English](./README.md) | **简体中文**

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](./LICENSE)

**Vibe Coding Studio** 是一个开源的 AI 全栈应用开发工作台：用户用自然语言描述需求，Engineer Agent 在隔离的项目工作区中完成规划、编码与验证，系统通过独立 Docker 沙箱启动应用，并经过健康检查与冒烟校验后通过同源预览网关实时呈现。

## 核心特性

- **先规划、后执行的 Engineer Agent**：内置 `draft_plan` 审批门禁，先生成 3–7 步执行计划待用户确认后再写代码；通过 `todo_write` / `task_update` 持久化任务清单，并经由 WebSocket 实时推送回复、进度、终端日志与文件变更。
- **多模型 OpenAI 兼容运行时**：支持 OpenAI 兼容接口（开箱支持 MiniMax、MiMo、DeepSeek 等模型），统一拆分思考过程（`<think>` / `reasoning_content`）与可见回复，具备分级重试、工具 JSON 自愈与两级上下文自动压缩能力。
- **项目级隔离 Docker 沙箱**：每个项目运行在独立 `atoms-sandbox` 容器中，仅挂载自身 `/workspace` 目录，宿主机随机映射端口，并通过 `atoms-deps-cache` 按 lockfile / 依赖清单 hash 缓存 `pnpm` 与 `uv` 依赖。
- **同源预览与 Fail-Closed 冒烟门禁**：通过 `/preview/{session_key}/{frontend|backend}/` 同源反向代理暴露生成的前端（`:3000`）与后端（`:8000`）；在标记预览就绪前自动执行 `/health` 健康检查与 `.atoms/smoke.json` 接口冒烟验证。
- **一体化 Web 工作台**：基于 React + TypeScript 构建，集成项目管理、Monaco 代码编辑器、实时文件树、可拖拽分栏、响应式 App Viewer 以及中英文界面切换。
- **完整认证与租户隔离**：支持邮箱/密码注册登录（bcrypt + Resend 邮件验证）、Google OIDC（Authorization Code + PKCE）、JWT 会话鉴权及按用户隔离的项目与工作区存储。

## 架构概览

```mermaid
flowchart LR
    User["浏览器"] --> Frontend["React / TypeScript 工作台"]
    Frontend --> API["FastAPI 后端"]
    Frontend <--> WS["WebSocket 控制面"]
    WS --> API

    API --> Auth["认证服务<br/>JWT / 邮箱 / Google OIDC"]
    API --> DB["数据库<br/>SQLite / PostgreSQL"]
    API --> Agent["Engineer 运行时<br/>OpenAI 兼容 LLM + 受约束工具"]
    API --> Preview["预览网关<br/>同源反向代理"]

    Agent --> Workspace["项目工作区<br/>{ATOMS_WORKSPACES_ROOT}/{user}/{project}"]
    Workspace --> Docker["Docker 沙箱<br/>/workspace"]
    Docker --> GenFE["生成前端 (:3000)"]
    Docker --> GenBE["生成后端 (:8000)"]
    Preview --> GenFE
    Preview --> GenBE
```

### 端到端执行流程

```mermaid
sequenceDiagram
    participant U as 用户
    participant FE as 前端工作台
    participant BE as FastAPI 后端
    participant AG as Engineer Agent
    participant FS as 项目工作区
    participant DK as Docker 沙箱
    participant SM as Smoke Gate

    U->>FE: 输入需求
    FE->>BE: 创建消息与实时会话 ticket
    FE->>BE: 建立 WebSocket 连接
    BE->>AG: 注入项目上下文与运行契约
    AG->>U: 调用 draft_plan 生成计划
    U->>AG: 确认批准计划
    AG->>FS: 写入 docs/plans/*.md 与应用代码
    AG->>BE: 实时推送文件变更、终端日志与任务状态
    BE->>DK: 执行 start-preview（复用缓存依赖并启动服务）
    BE->>DK: 检查 /health 健康状态
    BE->>SM: 执行 .atoms/smoke.json 冒烟测试
    SM->>BE: 通过 / 失败
    BE->>FE: 推送 preview_ready / preview_failed
```

更深入的工程设计（工具安全门禁、长上下文压缩策略、租户隔离与预览/冒烟契约）请参阅 [docs/architecture.md](./docs/architecture.md)。

## 技术栈

| 模块 | 技术选型 |
| --- | --- |
| 前端 | React 18, TypeScript, Vite, Tailwind CSS, Radix UI / shadcn-ui, Monaco Editor, Vitest |
| 后端 | FastAPI, SQLAlchemy (async), Pydantic v2, Starlette WebSockets, Pytest |
| 数据库 | SQLite（本地开发）、PostgreSQL + asyncpg（生产部署） |
| 认证 | JWT (`python-jose`), `bcrypt`, Google OIDC (PKCE), Resend |
| LLM 运行时 | OpenAI 兼容 Python SDK, Tool Calling, `tiktoken`, `tenacity` |
| 沙箱 | Docker, Node.js 20, Python 3, `pnpm`, `uv`, `atoms-deps-cache` |

## 快速开始

### 环境要求

- **Python** 3.11+（或 [`uv`](https://docs.astral.sh/uv/)）
- **Node.js** 20+ 与 **pnpm**
- **Docker**（用于运行项目级预览沙箱）

### 1. 克隆仓库并配置环境变量

```bash
git clone https://github.com/JackybigW/vibe-coding-studio.git
cd vibe-coding-studio
cp .env.example .env
```

编辑 `.env`，至少配置以下核心变量：

- `JWT_SECRET_KEY`：随机密钥（例如 `openssl rand -hex 32`）
- `APP_AI_BASE_URL`、`APP_AI_KEY`、`APP_AI_DEFAULT_MODEL`：OpenAI 兼容大模型接口地址、密钥与默认模型

### 2. 构建沙箱镜像

```bash
docker build -t atoms-sandbox:latest docker/atoms-sandbox
```

### 3. 启动后端服务

```bash
cd app/backend
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
uvicorn main:app --reload --host 0.0.0.0 --port 8000
```

验证后端健康检查：

```bash
curl http://localhost:8000/health
# {"status":"healthy"}
```

### 4. 启动前端开发服务器

打开另一个终端窗口：

```bash
cd app/frontend
pnpm install
pnpm run dev
```

浏览器访问 `http://localhost:3000`。本地开发时 Vite 会自动将 `/api` 和 `/preview` 代理至 `http://localhost:8000`。

## 环境变量说明

完整配置模板见 [`.env.example`](./.env.example)，主要配置项如下：

| 变量名 | 必填 | 说明 |
| --- | --- | --- |
| `DATABASE_URL` | 是 | 数据库连接串（本地默认 `sqlite:///./atoms.db`，生产推荐 PostgreSQL） |
| `JWT_SECRET_KEY` | 是 | JWT 签名密钥 |
| `APP_AI_BASE_URL` | 是 | 默认 OpenAI 兼容大模型 API 地址 |
| `APP_AI_KEY` | 是 | 默认大模型 API 密钥 |
| `APP_AI_DEFAULT_MODEL` | 是 | 默认模型名称（如 `mimo-v2.5-pro`、`MiniMax-M2.7`、`deepseek-v4-pro`） |
| `APP_AI_MIMO_*` / `APP_AI_DEEPSEEK_*` | 否 | 可选扩展模型供应商配置，可在工作台内切换 |
| `OIDC_ISSUER_URL` / `OIDC_CLIENT_ID` / `OIDC_CLIENT_SECRET` | 否 | 开启 Google / OIDC 登录 |
| `RESEND_API_KEY` / `EMAIL_FROM` | 否 | 通过 Resend 发送注册验证与密码重置邮件 |
| `ATOMS_WORKSPACES_ROOT` | 否 | 宿主机项目工作区根目录（默认 `/tmp/atoms_workspaces`） |
| `ATOMS_SANDBOX_HTTP_PROXY` / `HTTPS_PROXY` | 否 | 可选注入沙箱容器的出站代理变量 |
| `FRONTEND_URL` / `PYTHON_BACKEND_URL` | 否 | OIDC 回调与邮件链接使用的站点地址 |

## 开发与测试

### 后端测试

```bash
cd app/backend
# 运行单元与集成测试（跳过需要真实 API Key 的在线模型冒烟用例）
pytest -k "not test_live_llm_provider_smoke"
```

### 前端校验

```bash
cd app/frontend
npx tsc --noEmit   # TypeScript 类型检查
pnpm run lint      # ESLint 代码规范检查
pnpm run test      # Vitest 单元测试
pnpm run build     # Vite 生产构建
```

## 目录结构

```text
vibe-coding-studio/
├── app/
│   ├── backend/                # FastAPI 接口、WebSocket 控制面、OpenManus 运行时与测试
│   └── frontend/               # React + TypeScript 工作台、Monaco 编辑器、预览器与测试
├── deploy/                     # Nginx 与 systemd 部署参考模板
├── docker/atoms-sandbox/       # 沙箱 Dockerfile、start-preview、start-dev、依赖缓存包装器
├── docs/
│   ├── architecture.md         # 系统架构、工具门禁、上下文压缩与沙箱设计说明
│   ├── deployment.md           # 自托管部署指南（Nginx、systemd、PostgreSQL、Docker）
│   ├── app-preview-spec.md     # App Preview 技术规格说明
│   └── design/                 # 专项特性设计文档
├── scripts/                    # 沙箱镜像构建辅助脚本
├── skills/                     # 按需加载的 Agent 技能文档
└── .env.example                # 环境变量配置模板
```

## 路线图与已知边界

项目仍在持续演进，后续重点方向包括：

- **内置工程模板**：提供预置预览与冒烟契约的 React + Vite、FastAPI 标准模板，提升首次生成稳定性。
- **多 Agent 协作**：在现有 WebSocket 控制面之上扩展 Leader、Engineer、Reviewer、Debugger 分工协作。
- **系统化评测与权限收敛**：建设全栈应用生成回归基准集，并进一步收紧或下线早期通用 CRUD `/all` 接口以强化权限边界。

## 参与贡献

欢迎提交 Issue 与 Pull Request，参与前请先阅读 [CONTRIBUTING.md](./CONTRIBUTING.md)。

## 开源协议

本项目基于 [MIT License](./LICENSE) 开源。
