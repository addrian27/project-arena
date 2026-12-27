# Implementation Steps — Project Arena (Rivals-style FPS)

Executable companion to [`GAME_PLAN.md`](./GAME_PLAN.md). Every step is tagged:

- **[AGENT]** — I can do it autonomously from this workspace (code, config, tests, CLI builds, CI).
- **[YOU]** — requires your Roblox account, GUI, or approval (Studio editor, publishing, marketplace, purchases).

Each step lists **Output** (what exists after) and **Verify** (how we know it's done). Steps run top-to-bottom; a phase is complete when all its steps are.

Environment check (2026-12-28): `git` installed; rojo/rokit/lune/selkie/stylua and Roblox Studio **not installed** → Phase 0 covers installing them.

---

## Toolchain locations (this machine)

> **Reminder: the entire toolchain is installed inside the `roblox_game` folder** (project-local). Nothing goes into system directories or the global PATH, so the setup is self-contained and easy to relocate.

| What | Full path |
|---|---|
| Project root | `D:\temp\strata_projects\roblox_game` |
| Rokit (tool manager) | `D:\temp\strata_projects\roblox_game\bin\rokit.exe` |
| Tool binaries (rojo, selkie, stylua, lune) | `D:\temp\strata_projects\roblox_game\.rokit\bin\` |
| Pinned tool versions | `D:\temp\strata_projects\roblox_game\rokit.toml` |
| Rojo project mapping | `D:\temp\strata_projects\roblox_game\default.project.json` |
| Source code | `D:\temp\strata_projects\roblox_game\src\` |
| Tests | `D:\temp\strata_projects\roblox_game\tests\` |
| CI workflow | `D:\temp\strata_projects\roblox_game\.github\workflows\ci.yml` |
| Build output | `D:\temp\strata_projects\roblox_game\dev\build.rbxlx` |

**Switching machines:** the paths above are specific to this machine. On a new machine: (1) clone the git repo to any location, (2) update the paths in this table to the new root, (3) re-run Phase 0 step 1 (download `rokit.exe` into `<new root>\bin`) and `rokit install` — `rokit.toml` pins every tool version, so the toolchain rebuilds identically. The repo itself is portable; only these absolute paths need editing.

---

## Phase 0 — Toolchain & repo bootstrap (M0 start)

1. **[AGENT] Install the Luau toolchain.** Download `rokit` (GitHub release) into `<root>\bin`, then `rokit install` with pinned tools: `rojo`, `selkie`, `stylua`, `lune`. **All installed inside the `roblox_game` folder** (see Toolchain locations above) — no system-wide installs.
   - Output: working `rojo`, `selkie`, `stylua`, `lune` in `.rokit\bin`. Verify: `rojo --version`, `lune --version`.
2. **[AGENT] Initialize the repo** per GAME_PLAN §6.3: `git init`, `.gitignore`, `rokit.toml` (pinned versions), `default.project.json` (Rojo mapping: `src/repeatable`→ReplicatedStorage, `src/client`→StarterPlayerScripts, `src/server`→ServerScriptService, `tests/`, `dev/`).
   - Verify: `rojo build default.project.json -o dev/build.rbxlx` succeeds.
3. **[AGENT] Write shared foundation modules** in `src/repeatable/`: `Config/Weapons.lua` (first 10 weapons as data rows), `Config/Modes.lua` (Duel, Team Duel, FFA rules), `Config/Ranks.lua`, `Net/Contract.lua` (remote names + payload schemas), `Util/` (elo, vectors, rate-limiter token bucket).
   - Verify: `selkie src` passes; `stylua --check src` passes.
4. **[AGENT] Set up headless tests**: unit specs for pure logic (elo calc, rate limiter, economy idempotency, config validation) runnable via `lune run tests/run.lua` using a minimal TestEZ-style harness (modules are pure Luau with no Roblox API, so no mocks needed; TestEZ-in-Studio specs get added in Phase 1).
   - Verify: `lune run tests/run.lua` → all green.
5. **[AGENT] Create GitHub Actions CI** (`.github/workflows/ci.yml`): format check → selkie → tests → `rojo build`.
   - Output: CI runs on push. **[YOU]** optional: create the GitHub repo and give me push access (or run `git remote add` yourself).
6. **[YOU] Install Roblox Studio** (roblox.com/download) and log in. *(One-time; needed from Phase 1 for playtesting and map work.)*
7. **[YOU] Create the Roblox group + universe** (GAME_PLAN §10 items 1–2): group owns the experience; places `Hub`, `Match`. Note the place IDs.
   - Output: universe URL + place IDs recorded in `dev/places.json` (I'll wire them into the Rojo project).

**Phase gate:** toolchain installed, repo builds, CI green, tests pass.

---

## Phase 1 — Vertical slice: gun feel (M0)

8. **[AGENT] Client movement controller** (`src/client/Controller/`): sprint, jump, slide, slide-hop tuned to Roblox `LinearVelocity`; input abstraction (keyboard/mouse/touch/gamepad).
9. **[AGENT] Hitscan weapon system, client side**: fire input → viewmodel recoil, muzzle flash, tracer VFX, hitmarker preview, sound. Data-driven from `Config/Weapons.lua`.
10. **[AGENT] Server combat core** (`src/server/Combat/`): `ShotReport` remote handler → server raycast from replicated position, ammo/fire-rate/LOS validation, damage + kill events broadcast to both sides. Rate-limit every remote.
11. **[AGENT] Greybox arena**: I generate a simple multi-lane arena as a Rojo-managed `.rbxlx` (or guide you to block it out in Studio — your call; Studio gives better lighting/terrain).
    - Output: playable greybox map. Verify: `rojo build` + open in Studio, playtest.
12. **[YOU + AGENT] Feel test**: you play the slice in Studio (me + you, or solo test); I iterate movement/weapon numbers based on your feedback.
    - Verify: shooting feels responsive; a full 1v1 against a dummy/bot is fun. **This is the go/no-go gate from GAME_PLAN §12.**

**Phase gate:** one gun, one map, fun 1v1. No content beyond this until it feels good.

---

## Phase 2 — Core duel loop (M1)

13. **[AGENT] Match state machine** (`src/server/Match/`): warmup → round → intermission → match end; first-to-5 rounds; round-end broadcasts; results payload.
14. **[AGENT] Spawns & respawn logic**: spawn-point picking, anti-spawn-trap, mid-match join for FFA later.
15. **[AGENT] Persistence**: session-locked profile library (ProfileStore pattern: `UpdateAsync` + lock + retry) with the §5.1 schema; load on join, save on leave + periodic; schema `version` migrations.
    - Verify: TestEZ unit tests + a Studio playtest with API services enabled (you toggle: Game Settings → Security → Enable Studio Access to API Services).
16. **[AGENT] HUD & menus (v1)**: crosshair, ammo/health, killfeed, round timer, scoreboard, pause/settings; simple main menu (Play → Duel).
17. **[AGENT] 9 more weapons** (10 total) as data rows; loadout selection UI.
18. **[YOU] Playtest duel loop** in Studio; I fix feel/bugs from your notes.

**Phase gate:** complete 1v1 duel: queue-for-self → rounds → scoreboard → rewards saved → back to hub.

---

## Phase 3 — Modes, matchmaking, economy (M2)

19. **[AGENT] Queue system**: MemoryStore queues per mode+region, MMR pairing, party handling; `TeleportService:ReserveServer` + teleport players to match place with match config; hub server tracks waiting players.
20. **[AGENT] Team Duel (2v2–5v5)** and **FFA public mode** (8-min, 250 pts, 2/kill, mid-join) on top of the same state machine; wire Roblox Matchmaker API for public server selection.
21. **[AGENT] Economy server**: keys/XP grants keyed by match UUID (idempotent), level curve, daily/first-win bonuses; purchase receipt processing via `MarketplaceService` (`ProcessReceipt`, own-purchase checks).
22. **[AGENT] Cosmetics system**: owned skins/charms/emotes in profile; client applies viewmodel variants + emote animations.
23. **[AGENT] Monetization prompts**: dev products (key packs) + game passes (XP boost, season pass placeholder); shop UI.
    - **[YOU]** create the actual passes/products in Creator Hub and give me their IDs; I wire them into config. Test purchases on a low-stakes place first.
24. **[YOU] Multi-device playtest** (PC + mobile via Studio device simulator or a phone); I adjust UI scale/settings.

**Phase gate:** all three modes playable end-to-end with working economy and shop.

---

## Phase 4 — Ranked, pass, content, polish (M3)

25. **[AGENT] Ranked tiers**: MMR/Elo updates per match, tier thresholds from `Config/Ranks.lua`, season field + soft-reset logic; `OrderedDataStore` leaderboards (global + friends); leaderboard UI.
26. **[AGENT] Battle pass**: season pass tiers, free/premium tracks, XP→tier progress, claim logic (server-side, idempotent).
27. **[AGENT + YOU] Maps 2–3**: I build greybox/props via Rojo + Blender exports; **[YOU]** refine lighting/terrain/detail in Studio (or approve my programmatic version).
28. **[AGENT] Full VFX/SFX pass**: pooled tracers/impacts, hit feedback, kill effects, menu sounds; particle caps.
29. **[AGENT] Performance pass**: StreamingEnabled, collision groups, part-count audit, mobile low-settings preset.
    - Verify: Studio bot load test (100 clients) — I script the bots; you run it.
30. **[AGENT] Anti-cheat hardening** (GAME_PLAN §8): velocity sanity, remote rate limits audited, shot logging for ban review, idempotency audit of every economy path.
    - Verify: red-team pass — I write exploit-attempt scripts (fast-fire, ammo dupe, teleport) and confirm the server rejects them.

**Phase gate:** ranked ladder works, 3 maps, pass live, perf budget met, exploits blocked.

---

## Phase 5 — QA, publish, launch (M4)

31. **[AGENT] CI/CD deploy pipeline**: Rojo build → Open Cloud upload to **staging** universe on merge; release tag → manual-approval job publishes to **live**.
    - **[YOU]** create an Open Cloud API key (create.roblox.com → Cloud Services → API Access) with build/publish scopes and provide it as a CI secret. I never hardcode it.
32. **[AGENT] Pre-launch audit**: GAME_PLAN §10 checklist automated where possible (analytics events fired correctly — verified via Creator Hub test events; chat filtering on; report-abuse button present; no dark patterns in shop copy).
33. **[YOU] Publishing actions** (I prepare everything; these need your account):
    - Complete age-guidelines questionnaire; set price/free; write description/tags/icon (I produce icon + banner assets for approval).
    - Experience Guidelines review; enable DataStore/Messaging in live; set server sizes.
    - Flip universe to public.
34. **[AGENT] Launch support**: soft-launch monitoring plan (Creator Hub metrics to watch), hotfix pipeline dry run, season-1 content backlog prioritized.
35. **[YOU] Soft launch** → share with community/Discord → decide on Roblox Ads budget.

**Launch gate:** checklist §10 fully ticked, staging QA passed 48h, rollback build stored.

---

## Post-launch (recurring loop)

36. **[AGENT]** Weekly: balance tweaks from telemetry (weapon win/pick rates), bug triage, CI stays green.
37. **[YOU + AGENT]** Season cadence: new map/weapons/cosmetics per season (content steps 27–28 repeat, scoped smaller).

---

## What blocks on what

| Dependency | Owner | Needed before |
|---|---|---|
| Roblox Studio installed + login | YOU | Step 11 (first playtest) |
| Group + universe + place IDs | YOU | Step 17 (teleport wiring) |
| Pass/product IDs from Creator Hub | YOU | Step 23 |
| Open Cloud API key (CI secret) | YOU | Step 31 |
| GitHub repo access | YOU (optional) | Step 5 |
| Everything else | AGENT | — |

**Start now:** say "go" and I execute Phase 0 steps 1–4 immediately (toolchain install + repo + foundation modules + tests), then report back with what needs your input at step 6–7.