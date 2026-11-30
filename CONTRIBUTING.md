# Contributing to Vibe Coding Studio

Thank you for your interest in contributing to **Vibe Coding Studio**!

## Development Setup

1. Fork the repository and create a feature branch from `main`:

   ```bash
   git checkout -b feat/your-feature-name
   ```

2. Copy `.env.example` to `.env` and configure your local environment variables (at minimum `JWT_SECRET_KEY` and an OpenAI-compatible LLM API key if testing live agent runs).

3. Set up the backend:

   ```bash
   cd app/backend
   python3 -m venv .venv
   source .venv/bin/activate
   pip install -r requirements.txt
   ```

4. Set up the frontend:

   ```bash
   cd app/frontend
   pnpm install
   ```

5. (Optional, required for live preview execution) Build the Docker sandbox image:

   ```bash
   docker build -t atoms-sandbox:latest docker/atoms-sandbox
   ```

## Running Checks Before Opening a PR

Please run the relevant test and lint suites locally before submitting your pull request:

### Backend

```bash
cd app/backend
pytest -k "not test_live_llm_provider_smoke"
```

### Frontend

```bash
cd app/frontend
npx tsc --noEmit
pnpm run lint
pnpm run test
pnpm run build
```

## Guidelines

- **Keep PRs focused**: Prefer small, self-contained pull requests that address one issue or feature.
- **Conventional commits**: Use clear commit prefixes such as `feat:`, `fix:`, `docs:`, `test:`, `refactor:`, or `chore:`.
- **Add tests**: Include unit or integration tests for new backend runtime behaviors, preview contracts, or frontend workspace interactions.
- **No secrets or local paths**: Never commit `.env` files, API keys, personal domains/IPs, or machine-specific absolute paths.
- **Respect sandbox boundaries**: Changes to agent tools or preview routing must preserve `/workspace` isolation and fail-closed smoke validation.

## Reporting Issues

- For bugs, include reproduction steps, expected vs. actual behavior, and relevant backend/frontend logs.
- For security vulnerabilities, please avoid posting live credentials or exploit details in public issues; contact the maintainer via GitHub.
