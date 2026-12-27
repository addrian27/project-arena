# Implementation Steps — Project Arena (Rivals-style FPS)

Executable companion to [`GAME_PLAN.md`](./GAME_PLAN.md). Every step is tagged:

- **[AGENT]** — I can do it autonomously from this workspace (code, config, tests, CLI builds, CI).
- **[YOU]** — requires your Roblox account, GUI, or approval (Studio editor, publishing, marketplace, purchases).

Each step lists **Output** (what exists after) and **Verify** (how we know it's done). Steps run top-to-bottom; a phase is complete when all its steps are.

> **Status (2026-12-28):** Phase 0 steps 1–5 **complete** — see the Execution log at the bottom. Waiting on your steps 6–7 (Roblox Studio + group/universe/place IDs) before Phase 1 can be playtested.

---

## Toolchain locations (this machine)

> **Reminder: the entire toolchain is installed inside the `roblox_game` folder** (project-local). Nothing goes into system directories or the global PATH, so the setup is self-contained and easy to relocate.

| What | Full path |
|---|---|
| Project root | `D:\temp\strata_projects\roblox_game` |
| Rokit (version manifest tool) | `D:\temp\strata_projects\roblox_game\bin\rokit.exe` |
| Tool binaries (rojo, stylua, lune, luau, luau-analyze) | `D:\temp\strata_projects\roblox_game\.rokit\bin\` |
| Pinned tool versions | `D:\temp\strata_projects\roblox_game\rokit.toml` |
| Rojo project mapping | `D:\temp\strata_projects\roblox_game\default.project.json` |
| Source code | `D:\temp\strata_projects\roblox_game\src\` |
| Tests | `D:\temp\strata_projects\roblox_game\tests\` |
| CI workflow | `D:\temp\strata_projects\roblox_game\.github\workflows\ci.yml` |
| Build output | `D:\temp\strata_projects\roblox_game\dev\build.rbxlx` |

**Installed versions:** Rojo 7.8.1 · StyLua 2.7.0 · Lune 0.11.2 · Luau 0.751 (`luau` + `luau-analyze`) · rokit 1.2.0 (manifest only).

**Two deviations from the original plan (verified, not guesses):**
1. **Selkie no longer exists on GitHub** (repo deleted/renamed; API and web both 404). Type checking uses the official **`luau-analyze`** from luau-lang/luau instead — same job, Roblox-maintained.
2. **rokit's installer is unreliable here**: it silently skips tools that aren't marked trusted (trust gate), and `rokit.toml` must be BOM-free or it parses as empty. So `rokit.toml` stays as the pinned-version manifest, but the actual binaries were downloaded directly from pinned GitHub release assets into `.rokit\bin`. CI does the same thing (see `ci.yml`).

**Switching machines:** the paths above are specific to this machine. On a new machine: (1) clone the git repo to any location, (2) update the paths in this table to the new root, (3) re-run the downloads listed in `.github/workflows/ci.yml` (same pinned URLs/versions, Linux/macOS assets) into `<new root>\.rokit\bin`. `rokit.toml` records the exact pins either way. The repo itself is portable; only these absolute paths need editing.

---

## Phase 0 — Toolchain & repo bootstrap (M0 start)

1. ✅ **[AGENT] Install the Luau toolchain.** Downloaded `rokit.exe` into `<root>\bin` (v1.2.0). Because of rokit's trust gate (see deviations above), the tool binaries were fetched directly as pinned release assets into `.rokit\bin`: **rojo 7.8.1, stylua 2.7.0, lune 0.11.2, luau 0.751** (includes `luau-analyze`). Selkie replaced by luau-analyze. **Everything is inside the `roblox_game` folder** — no system-wide installs, no PATH changes.
   - Verify ✅: `rojo --version` → 7.8.1; `stylua --version` → 2.7.0; `lune --version` → 0.11.2; `luau-analyze` runs clean on `src`.
2. ✅ **[AGENT] Initialize the repo** per GAME_PLAN §6.3: `git init` (branch `main`), `.gitignore`, `rokit.toml` (BOM-free, pinned), `default.project.json` (Rojo mapping: `src/repeatable`→ReplicatedStorage, `src/client`→StarterPlayerScripts, `src/server`→ServerScriptService, `tests/`, `dev/`), `dev/places.json` placeholders.
   - Verify ✅: `rojo build default.project.json -o dev/build.rbxlx` succeeds (15 KB rbxlx, 7 ModuleScripts, 0 plain Scripts — plain `.luau` files map to ModuleScript as intended).
3. ✅ **[AGENT] Write shared foundation modules** in `src/repeatable/` (all `.luau`, all pure — no Roblox APIs): `Config/Weapons.luau` (10 weapons as data rows + `validate`/`validateAll`), `Config/Modes.luau` (Duel, Team Duel, FFA rules), `Config/Ranks.luau` (7 tiers + MMR lookup), `Net/Contract.luau` (remote names + shot-report payload validators), `Util/Elo.luau`, `Util/RateLimiter.luau` (token bucket, injected clock), `Util/Grants.luau` (idempotent grant keys).
   - Verify ✅: `luau-analyze src` exits 0; `stylua --check src tests` exits 0.
4. ✅ **[AGENT] Set up headless tests**: 30 specs across 7 files (`tests/EloSpec`, `RateLimiterSpec`, `GrantsSpec`, `WeaponsSpec`, `RanksSpec`, `ModesSpec`, `ContractSpec`) using a minimal TestEZ-style harness (`tests/harness.luau`), run via `lune run tests/run.luau`. Note: lune 0.11 removed the `@lune/*` stdlib aliases, so the runner uses none of them (failure exits non-zero via a raised error — verified).
   - Verify ✅: `lune run tests/run.luau` → **30 passed, 0 failed**.
5. ✅ **[AGENT] Create GitHub Actions CI** (`.github/workflows/ci.yml`): pinned tool downloads (Linux assets) → StyLua `--check` → `luau-analyze` → lune tests → `rojo build` → artifact upload.
   - Output: CI ready to run on first push. **[YOU]** optional: create the GitHub repo and give me push access (or run `git remote add` yourself).
6. ⬜ **[YOU] Install Roblox Studio** (roblox.com/download) and log in. *(One-time; needed from Phase 1 for playtesting and map work.)*
7. ⬜ **[YOU] Create the Roblox group + universe** (GAME_PLAN §10 items 1–2): group owns the experience; places `Hub`, `Match`. Note the place IDs.
   - Output: universe URL + place IDs recorded in `dev/places.json` (I'll wire them into the Rojo project).

**Phase gate:** toolchain installed ✅, repo builds ✅, CI defined ✅ (runs on first push), tests pass ✅. Remaining: your steps 6–7.

---

## Phase 1 — Vertical slice: gun feel (M0)

8. **[AGENT] Client movement controller** (`src/client/Controller/`): sprint, jump, slide, slide-hop tuned to Roblox `LinearVelocity`; input abstraction (keyboard/mouse/touch/gamepad).
9. **[AGENT] Hitscan weapon system, client side**: fire input → viewmodel recoil, muzzle flash, tracer VFX, hitmarker preview, sound. Data-driven from `Config/Weapons.luau`.
10. **[AGENT] Server combat core** (`src/server/Combat/`): `ShotReport` remote handler → server raycast from replicated position, ammo/fire-rate/LOS validation, damage + kill events broadcast to both sides. Rate-limit every remote (reuse `Util/RateLimiter`).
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
17. **[AGENT] 9 more weapons** (10 total — the data rows already exist in `Config/Weapons.luau`; this step is loadout UI + balance pass) ; loadout selection UI.
18. **[YOU] Playtest duel loop** in Studio; I fix feel/bugs from your notes.

**Phase gate:** complete 1v1 duel: queue-for-self → rounds → scoreboard → rewards saved → back to hub.

---

## Phase 3 — Modes, matchmaking, economy (M2)

19. **[AGENT] Queue system**: MemoryStore queues per mode+region, MMR pairing, party handling; `TeleportService:ReserveServer` + teleport players to match place with match config; hub server tracks waiting players.
20. **[AGENT] Team Duel (2v2–5v5)** and **FFA public mode** (8-min, 250 pts, 2/kill, mid-join) on top of the same state machine; wire Roblox Matchmaker API for public server selection.
21. **[AGENT] Economy server**: keys/XP grants keyed by match UUID (idempotent — `Util/Grants`), level curve, daily/first-win bonuses; purchase receipt processing via `MarketplaceService` (`ProcessReceipt`, own-purchase checks).
22. **[AGENT] Cosmetics system**: owned skins/charms/emotes in profile; client applies viewmodel variants + emote animations.
23. **[AGENT] Monetization prompts**: dev products (key packs) + game passes (XP boost, season pass placeholder); shop UI.
    - **[YOU]** create the actual passes/products in Creator Hub and give me their IDs; I wire them into config. Test purchases on a low-stakes place first.
24. **[YOU] Multi-device playtest** (PC + mobile via Studio device simulator or a phone); I adjust UI scale/settings.

**Phase gate:** all three modes playable end-to-end with working economy and shop.

---

## Phase 4 — Ranked, pass, content, polish (M3)

25. **[AGENT] Ranked tiers**: MMR/Elo updates per match (`Util/Elo`), tier thresholds from `Config/Ranks.luau`, season field + soft-reset logic; `OrderedDataStore` leaderboards (global + friends); leaderboard UI.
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
| GitHub repo access | YOU (optional) | Step 5 (CI actually runs) |
| Everything else | AGENT | — |

---

## Execution log

### 2026-12-28 — Phase 0 complete (commit `07fd7de`, branch `main`)

**Toolchain (all project-local, `roblox_game\.rokit\bin`):**

| Tool | Version | Installed as |
|---|---|---|
| rokit | 1.2.0 | `bin\rokit.exe` (manifest tool only) |
| Rojo | 7.8.1 | `.rokit\bin\rojo.exe` |
| StyLua | 2.7.0 | `.rokit\bin\stylua.exe` |
| Lune | 0.11.2 | `.rokit\bin\lune.exe` |
| Luau / luau-analyze | 0.751 | `.rokit\bin\luau.exe`, `.rokit\bin\luau-analyze.exe` |

**What happened, including dead ends (so we don't repeat them):**
- rokit does not support version ranges (`^7.4` etc.) — exact pins required.
- rokit silently installs nothing unless tools are trusted (`rokit trust`); its store also lives in `~/.rokit` (outside the project), which conflicts with the project-local requirement → binaries downloaded directly from pinned release assets instead. `~/.rokit` was cleaned up after probing.
- `rokit.toml` written with a UTF-8 BOM parses as empty — must be BOM-free.
- **Selkie is gone from GitHub** (404 on API and web under every candidate org) → replaced with official `luau-analyze` (luau-lang/luau 0.751). GAME_PLAN, this file, and components.svg updated accordingly.
- Lune moved to `lune-org/lune` (not `lune-lang/lune`); lune 0.11 removed the `@lune/*` stdlib aliases → tests use zero lune stdlib (exit code on failure verified = 1 via raised error).
- One test bug found and fixed during the run: the rate-limiter "capacity cap" spec originally miscounted post-idle refills (bucket correctly refills *to* capacity, so 2 consumes are allowed, not 1). Rewritten to assert `successes == capacity`.

**Verification results (all on this machine):**
- `stylua --check src tests` → exit 0
- `luau-analyze` on all `src/**/*.luau` → exit 0
- `lune run tests/run.luau` → **30 passed, 0 failed**
- `rojo build default.project.json -o dev/build.rbxlx` → success; rbxlx contains 7 ModuleScripts, 0 plain Scripts
- git: repo initialized on `main`, initial commit `07fd7de` (26 files, 1644 insertions)

**Not done / next:**
- CI has not executed yet (needs the GitHub repo — your optional step, or I can push once you give me a remote).
- Steps 6–7 need you: Roblox Studio install + login, then group/universe/place IDs for `dev/places.json`.
- Phase 1 (movement controller, hitscan client, server combat core) can start immediately after — nothing in it is blocked on you until the step 11/12 playtest.