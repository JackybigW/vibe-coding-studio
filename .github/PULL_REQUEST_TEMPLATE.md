## Summary

<!-- Briefly describe what this pull request changes and why. -->

## Changes

-
-

## Verification

<!-- List the exact commands you ran and their outcomes. -->

- [ ] Backend tests: `cd app/backend && pytest -k "not test_live_llm_provider_smoke"`
- [ ] Frontend typecheck: `cd app/frontend && npx tsc --noEmit`
- [ ] Frontend lint: `cd app/frontend && pnpm run lint`
- [ ] Frontend unit tests: `cd app/frontend && pnpm run test`
- [ ] Frontend build: `cd app/frontend && pnpm run build`

## Checklist

- [ ] No `.env` files, API keys, personal domains/IPs, or machine-specific paths are included
- [ ] Relevant documentation (`README.md`, `docs/`, `.env.example`) has been updated if needed
- [ ] New or updated behavior is covered by tests
