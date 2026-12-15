---
name: verify
description: Run computercraft-scripts for real (mock CC runtime, plus the CraftOS-PC sandbox where available) and check a change end-to-end before committing or opening a PR
---

# Verify computercraft-scripts

"Verified" means the changed script loads and the changed behaviour was seen working in a CC runtime that is not the live game. Put the evidence from the exact commit being pushed in the PR body, and which behaviour was not exercised (mining physics, radio range, chunk loading, real goggles).

## Never

- Never connect to, deploy to, or test against the live Minecraft server, its RCON, or live in-game computers. Merging to `main` is what makes live computers pull code, so never push to `main`.
- Never put server addresses, RCON details or API keys (e.g. the Buddy `api.key` file) in the repo, logs or PR text.
- Never run `install.lua reset` or `update.lua` against anything but a throwaway sandbox disk: both delete or overwrite files and `update.lua` downloads from `main`.
- No paid APIs (Buddy's model server calls are not part of verify).
- Never write "verified" for a part that did not run, and never claim in-game behaviour works without an in-game check by the owner.
- Stop only a process whose PID you captured at spawn, never by name or pattern. Stashes are shared with other worktrees: drop only your own.
