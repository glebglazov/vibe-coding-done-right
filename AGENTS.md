# AGENTS.md

Guidance for AI coding agents working on this repository. This file is an index — the actual content lives in [`docs/`](./docs/).

## Architecture

- [Project Overview](./docs/architecture/overview.md) — tech stack, build command, project structure
- [Architecture Rules](./docs/architecture/rules.md) — the 10 non-negotiable rules (no god objects, no singletons, no magic numbers, …). **Read this before writing code.**
- [Workflows, Permissions & Gotchas](./docs/architecture/workflows.md) — how to add a new action/provider/hotkey, required permissions, known timing pitfalls

## Flow

- Build a whole feature on one branch. Then land it once with the `land-on-main` skill: an agent that did not write it checks it and opens the PR.
- [Verify](./docs/verify.md) — which check covers what, and what nothing covers. **Read it before you check, land or release a change.**
- A landing runs only the checks that `python3 -I scripts/pick-checks` picks. `/green-main` runs all of them for one part (`ios`, `mac`, `server` or `site`) and marks the commit `good-to-ship/<part>`. Only the user starts it.
- After a landing that changes the `ios` part, run `make testflight LANDING=<PR>` right away. Ask nothing and show no risk report: the PR tells the risks under "What we release" (the `land-on-main` skill).
- **Any other upload to TestFlight, a release or a deploy needs the user's yes for that commit**, also when the commit has the mark. Show them the risks first: `python3 -I scripts/release_risks.py --part <part>`.

## Runtime

If you are in a folder /workspaces, most likely, you are in containerized environment. If it is so, use REAL_PWD env variable to work with path-based MCPs
