# Instructions for coding agents

- Work in poteto-mode (skills on the Windows VM in `C:\Tools\pstack\skills\`). Run unslop on every piece of prose you write.
- Use only models included in the subscription (Codex: `gpt-6.1-sol`). No paid APIs or services.
- Merging to `main` makes the live in-game computers pull the new code. Put new behaviour behind a config flag that defaults to off, unless it is a pure server-side addition that is safe by itself.
- Never touch, deploy to or test against the live Minecraft server or its RCON. Keep its address in an untracked local config file or env var, never in the repo.
- Do not merge your own PR. The orchestrator merges after it has checked the evidence.
- A change is done only when both gates pass with saved evidence: Gate A (CraftOS-PC sandbox and mock suite) and Gate B (a real run on a local test Minecraft server with the real mods). If a gate cannot be met for real (DirectGPU or AR shots that need a real client), say so in the PR. Do not fake evidence.
- A failing check gets at most 3 fix rounds. Then stop and ask the maintainer for a decision, with what failed, where, and the evidence.
- Never retry a flaky test or sleep around it. Find the root cause, or delete the test and explain why in the commit.
- A PR never modifies the checks or rules that judge it. The merge gate reads REVIEW.md and its config from the base branch, never from the PR head.
