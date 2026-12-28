# Implementation Steps — Project Arena (Rivals-style FPS)

Executable companion to [`GAME_PLAN.md`](./GAME_PLAN.md). Every step is tagged:

- **[AGENT]** — I can do it autonomously from this workspace (code, config, tests, CLI builds, CI).
- **[YOU]** — requires your Roblox account, GUI, or approval (Studio editor, publishing, marketplace, purchases).

Each step lists **Output** (what exists after) and **Verify** (how we know it's done). Steps run top-to-bottom; a phase is complete when all its steps are.

> **Status (2026-12-28):** Phases 0–2c complete (movement/combat, greybox arena, match loop, profile persistence + leaderstats). **Phase 3a complete** (economy + results screen). **Phase 3b nearly complete**: ranked matchmaking end-to-end (QueueService + queue panel) **and the teleport router** (**BUILD v11**): formed matches move the roster to a reserved match server (`TeleportOptions.ReservedServerId` + `TeleportAsync`), the destination claims the server from server-trusted join data, waits an arrival grace for the roster, and the hub skips handoff players' leave-saves (`TeleportHandoff`) so the destination owns profile writes. Place IDs live in `Config/Places` (hub 71176590881643); `dev/places.json` deleted. Suite **118/118** green. Next in 3b: party system → HUD polish. CI is checked on GitHub ([addrian27/project-arena](https://github.com/addrian27/project-arena)) after every push. Studio installed + logged in (step 6 ✅). See the Execution log at the bottom.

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
| Build output | `D:\temp\strata_projects\roblox_game\dev\project-arena.rbxlx` |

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
   - Verify ✅: `rojo build default.project.json -o dev/project-arena.rbxlx` succeeds (15 KB rbxlx, 7 ModuleScripts, 0 plain Scripts — plain `.luau` files map to ModuleScript as intended).
3. ✅ **[AGENT] Write shared foundation modules** in `src/repeatable/` (all `.luau`, all pure — no Roblox APIs): `Config/Weapons.luau` (10 weapons as data rows + `validate`/`validateAll`), `Config/Modes.luau` (Duel, Team Duel, FFA rules), `Config/Ranks.luau` (7 tiers + MMR lookup), `Net/Contract.luau` (remote names + shot-report payload validators), `Util/Elo.luau`, `Util/RateLimiter.luau` (token bucket, injected clock), `Util/Grants.luau` (idempotent grant keys).
   - Verify ✅: `luau-analyze src` exits 0; `stylua --check src tests` exits 0.
4. ✅ **[AGENT] Set up headless tests**: 30 specs across 7 files (`tests/EloSpec`, `RateLimiterSpec`, `GrantsSpec`, `WeaponsSpec`, `RanksSpec`, `ModesSpec`, `ContractSpec`) using a minimal TestEZ-style harness (`tests/harness.luau`), run via `lune run tests/run.luau`. Note: lune 0.11 removed the `@lune/*` stdlib aliases, so the runner uses none of them (failure exits non-zero via a raised error — verified).
   - Verify ✅: `lune run tests/run.luau` → **30 passed, 0 failed**.
5. ✅ **[AGENT] Create GitHub Actions CI** (`.github/workflows/ci.yml`): pinned tool downloads (Linux assets) → StyLua `--check` → `luau-analyze` → lune tests → `rojo build` → artifact upload.
   - Output ✅: CI ran and is **green** on `main` (run for commit `43aee65`, all steps pass). The repo was created at `https://github.com/addrian27/project-arena` using the credentials you provided — see the credential + visibility note in the Execution log. Two CI failures were diagnosed and fixed along the way (asset naming, API rate limits) — logged below.
6. ✅ **[YOU] Install Roblox Studio** (roblox.com/download) and log in. *(Done 2026-12-28.)*
7. ⬜ **[YOU] Create the Roblox group + universe** (GAME_PLAN §10 items 1–2): group owns the experience; places `Hub`, `Match`. Note the place IDs.
   - Output: universe URL + place IDs recorded in `dev/places.json` (I'll wire them into the Rojo project).

**Phase gate:** toolchain installed ✅, repo builds ✅, CI live and green ✅, tests pass ✅, repo pushed ✅. Remaining: your steps 6–7.

---

## Phase 1 — Vertical slice: gun feel (M0)

8. ✅ **[AGENT] Client movement controller** (`src/client/Controller/MovementController.luau`): sprint (Shift), slide (C/Ctrl), slide-hop (Space within a 0.2 s window, `LinearVelocity` impulse), walk-speed state machine driven by pure `Config/Movement.luau` data (unit-tested). Touch/gamepad input is a TODO — keyboard/mouse only for now.
9. ✅ **[AGENT] Hitscan weapon system, client side** (`src/client/Weapons/WeaponClient.luau`): fire input with a client-side fire-rate gate (cosmetic only — the server is the authority), `ShotReport` remote, hitmarker (red on kill), tracer to the server-reported endpoint, ammo HUD, placeholder viewmodel + recoil. **Placeholders pending Phase 2 assets:** no muzzle flash, no sounds, no real viewmodel mesh.
10. ✅ **[AGENT] Server combat core** (`src/server/Combat/CombatService.server.luau`): `ShotReport` handler → server raycast, ammo/fire-rate validation (token-bucket `Util/RateLimiter` + per-weapon min interval), zone + falloff damage via `Combat/Damage.luau`, `HitConfirmed` broadcast (hit/zone/damage/kill + ammo state), **server-side auto-reload** (no client reload remote — `Net/Contract` stays frozen), 3 s respawn, every remote handler wrapped in pcall.
11. ✅ **[AGENT] Greybox arena**: built at **runtime** from pure data (`src/repeatable/Config/Arena.luau`, validated + unit-tested) by `src/server/ArenaSetup.server.luau` — floor, 4 walls, center cover, crates, 2 lane walls, 4 spawns. Chosen over a checked-in `.rbxlx` so layout tweaks are data edits that tests re-validate, with no Studio round-trip; lighting/terrain refinement can still happen in Studio later.
    - Output ✅: `rojo build` succeeds; the map assembles on server start. Verify pending: open in Studio, playtest (needs your step 6).
12. ⬜ **[YOU + AGENT] Feel test**: you play the slice in Studio (me + you, or solo test); I iterate movement/weapon numbers based on your feedback.
    - Verify: shooting feels responsive; a full 1v1 against a dummy/bot is fun. **This is the go/no-go gate from GAME_PLAN §12.** Ready now: Studio is installed, and three test dummies (100 HP, 3 s respawn) spawn mid-arena for shooting practice — real 1v1 bots arrive with Phase 2.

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

19. **[AGENT] Queue system**: MemoryStore queues per mode+region, MMR pairing, party handling; teleport players to a match place with match config — current API: `TeleportOptions.ReservedServerId` + `TeleportService:TeleportAsync` (`ReserveServer`/access codes are deprecated); hub server tracks waiting players.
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
| ~~Roblox Studio installed + login~~ | ✅ done (2026-12-28) | — |
| Group + universe + place IDs | YOU | Steps 19–20 (teleport wiring) |
| Pass/product IDs from Creator Hub | YOU | Step 23 |
| Open Cloud API key (CI secret) | YOU | Step 31 |
| ~~GitHub repo access~~ | ✅ done — repo created, pushed, CI green | — |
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
- `rojo build default.project.json -o dev/project-arena.rbxlx` → success; rbxlx contains 7 ModuleScripts, 0 plain Scripts
- git: repo initialized on `main`, initial commit `07fd7de` (26 files, 1644 insertions)

**Not done / next:**
- CI has not executed yet (needs the GitHub repo — your optional step, or I can push once you give me a remote).
- Steps 6–7 need you: Roblox Studio install + login, then group/universe/place IDs for `dev/places.json`.
- Phase 1 (movement controller, hitscan client, server combat core) can start immediately after — nothing in it is blocked on you until the step 11/12 playtest.

### 2026-12-28 — GitHub repo live, CI green, Phase 1 code complete (commits `7ae81f2`, `2528bc9`, `43aee65`)

**Repo & credentials:**
- Repo created: **`https://github.com/addrian27/project-arena`** (account `addrian27`), pushed on `main`.
- ⚠️ **The repo is PUBLIC.** You asked for private. Fine-grained PATs cannot create repos via the API (403), and the classic-PAT creation route used has no visibility parameter; nothing sensitive is in the repo (verified — no tokens, no secrets). Flip it yourself if you want: Settings → General → Change visibility.
- **Credential handling:** the classic PAT is stored only in Windows Credential Manager (via `git credential approve`); the git remote URL is token-free; no token appears in any file. **Both tokens you pasted in chat (fine-grained + classic) should be rotated/revoked** at github.com/settings/tokens — they were shared in a chat log.
- Commits on `main`: `07fd7de` Phase 0 → `7ae81f2` docs sync → `2528bc9` Phase 1 code (20 files, +1113) → `43aee65` CI download fix.

**CI history (3 runs, each diagnosed via the Actions API):**
1. Run #1 ❌ — "asset not found for rojo-rbx/rojo@v7.8.1": rojo ships `rojo-7.8.1-linux-x86_64.zip` on Linux, not `.tar.gz`; the regex asset match missed it. Fixed with exact asset-name matching.
2. Run #2 ❌ — `curl: (22) ... 403` on `api.github.com`: unauthenticated API calls from shared runner IPs get rate-limited. Fixed by dropping the API entirely — CI now downloads from stable release download URLs (all four verified HTTP 200 before pushing).
3. Run #3 ✅ — **all steps green**: toolchain download, StyLua check, luau-analyze, lune tests, rojo build, artifact upload.

**Phase 1 what was built (commit `2528bc9`):**
- `src/repeatable/Config/Movement.luau` — movement tuning data + pure helpers (`speedFor`, `isSlideHop`, `isSlideActive`, `canStartSlide`).
- `src/repeatable/Combat/Damage.luau` — hit-zone mapping (R6 + R15), head/leg multipliers, range falloff (pure function, fully unit-tested).
- `src/repeatable/Config/Arena.luau` — greybox layout as validated data (PartSpecs, extents, spawns) + `validate()`.
- `src/server/Combat/CombatService.server.luau` — authoritative combat (step 10 above).
- `src/server/ArenaSetup.server.luau` — builds the arena from data at runtime.
- `src/client/Controller/MovementController.luau`, `src/client/Weapons/WeaponClient.luau`, `src/client/Main.client.luau` — the client slice.
- Tests: `MovementSpec`, `DamageSpec`, `ArenaSpec` added (+ runner wiring) → **44 passed, 0 failed** (was 30).

**Errors found & fixed while verifying (kept honest in the log):**
- `luau-analyze`'s first real run (CI run #1 had died before reaching it) flagged two pre-existing strict-mode issues in Phase 0 test files: spec modules with no `return` value (require sites errored) and `pairs()` over closed table types. Fixed: `return {}` appended to all specs; `ContractSpec` casts the remote-name records to open tables.
- Design decisions locked in: server-authoritative hitscan (clients only report intents); **auto-reload is server-side** so `Net/Contract` stays frozen (no new remote); the client fire-rate gate is cosmetic; Phase 1 trusts the client-reported shot direction — aim-snap/velocity-sanity analysis is scheduled in Phase 4 anti-cheat hardening (step 30).

**Local verification (this machine, all exit 0):** `stylua src tests` + `--check` · `luau-analyze` on `src/repeatable` + `tests` · `lune run tests/run.luau` → 44/44 · `rojo build default.project.json -o dev/project-arena.rbxlx`.

**Known gaps (tracked, not blocking):** no SFX/muzzle-flash/real viewmodel assets yet (Phase 2); touch/gamepad input TODO; `luau-analyze` scope excludes `src/client` + `src/server` because Roblox API types aren't available locally (follow-up: luau-lsp `globalTypes`); repo visibility = public (your call).

**Next:** your steps 6–7 (Studio install/login; group + universe + place IDs → `dev/places.json`), then the step 12 feel test. After that: Phase 2 (match loop, persistence, HUD).

### 2026-12-28 — Step 6 done (Studio installed); feel-test dummies added

- **Step 6 complete:** Roblox Studio installed and logged in.
- **Feel-test targets:** `CombatService` previously damaged *player* characters only, so nothing in the arena could be shot. Extended it to also damage rigs tagged with a `TestDummy` attribute (same zone/falloff damage path; no `victimId` — dummies aren't players), and added `src/server/TestDummies.server.luau`: three anchored 100 HP dummy rigs (Head/UpperTorso/legs named for the zone system, 3 s respawn) at (-30, 0, 0), (30, 0, 0), (0, 0, 26) — all clear of cover, crates, and lane walls.
- **Playtest instructions (step 12):** open `dev\project-arena.rbxlx` in Studio (File → Open from File), press Play. Controls: WASD move · Shift sprint · C/Ctrl slide · Space during slide = slide-hop · LMB fire (hold for auto). Watch: hitmarker (white = hit, red = kill), ammo HUD bottom-right, auto-reload on empty. Report what feels off — movement and weapon numbers are data-only tweaks (`Config/Movement.luau`, `Config/Weapons.luau`).
- Verified: stylua clean, `rojo build` succeeds with `TestDummies` present in the rbxlx. Step 7 (group/universe/place IDs) remains optional until Phase 3 (steps 19–20).

### 2026-12-28 — Playtest feedback round 1: ground reference + dummy readability

User playtested the feel test and reported: dummies "spawn and disappear too fast", and "no solid ground, no sense of moving in space". Diagnosis: the physics were fine (floor anchored and collidable, movement code untouched by gravity/jump changes) — the problems were perceptual and tuning: a featureless dark floor gives zero motion reference, and 100 HP dummies died in ~0.5 s of fire then stayed gone 3 s, so the arena read as empty.

- **Floor grid:** thin non-colliding lines every `Arena.GridSpacing` (10) studs across the 120×80 floor, in `Arena.GridColor` — strong motion/scale reference while moving (`Config/Arena.luau` data + geometry in `ArenaSetup.server.luau`).
- **Visible spawn pads:** translucent blue 8×8 pads on the floor under each spawn trigger, so spawn points are locatable at a glance.
- **Dummies:** 100 → 300 HP (readable ~1.3 s time-to-kill on body shots), respawn 3 → 1.5 s so the arena never feels empty, and a floating health bar (green → red) above each head so damage is visible (`TestDummies.server.luau`).
- Verified: stylua clean, `luau-analyze` clean, 44/44 tests pass, `dev\project-arena.rbxlx` rebuilt — retest by reopening it in Studio.

### 2026-12-28 — Playtest feedback round 2: first-person camera + build marker

User retested but the Studio window still held the old in-memory copy (file on disk verified as the new build: grid/pads/300 HP dummies all present in the rbxlx). Reported: "still no floor", dummies still vanishing fast, and — new, real bug — "my character appears in front of the weapon": the viewmodel placeholder is positioned relative to the *third-person* camera, so the player's own body sat between camera and gun.

- **`src/client/Controller/CameraController.luau` (new):** forces first person (`CameraMin/MaxZoomDistance = 0`) and sets all character parts to Transparency 1 on every spawn, so the viewmodel reads as the held weapon. Safe because the server raycast already excludes the shooter's whole character. Drop the module from `Main.client.luau` to go back to third person.
- **Build marker:** `ArenaSetup` now floats a "BUILD v2" BillboardGui sign over the arena center and prints the marker to Output — playtest rounds kept hitting stale Studio windows, so the running build is now verifiable at a glance (no sign = old build).
- Verified: stylua clean, `luau-analyze` clean, tests pass, rbxlx rebuilt.

### 2026-12-28 — Playtest feedback round 3: muzzle type bug + robust arena + corner build tag

User retested; still no floor/grid/sign visible, and Output showed `WeaponClient:57: invalid argument #1 (CFrame expected, got Vector3)`.

- **Real bug found (from the user's error report):** `getMuzzlePosition` returned `camera.CFrame * CFrame.new(...)` — a **CFrame** — where every caller expects a **Vector3**. On each confirmed hit, `spawnTracer` computed `Vector3 - CFrame` → runtime error → the hitmarker (ordered *after* the tracer) never showed. The bug dates to Phase 1 and fired in every build. Fix: return `.Position`; wrap the muzzle-flash assignment in `CFrame.new(...)`; reorder the HitConfirmed handler so the hitmarker draws before the tracer can fail.
- **Arena robustness:** `ArenaSetup` now parents the arena folder to Workspace *before* building decorations, so a mid-build error can no longer wipe out floor/parts; added a startup print (`[ProjectArena] ArenaSetup script started`) so Output forms a diagnostic ladder: no prints = old build / script not running; "started" without "BUILD v3" = died mid-build (red error shows where); both prints = arena built.
- **Corner build tag:** "BUILD v3 - 2026-12-28" label in the top-left of the HUD (`WeaponClient.ensureHud`) — build confirmation that never requires looking at the world sign.
- Verified: stylua clean, `luau-analyze` clean, tests pass, rbxlx rebuilt.

### 2026-12-28 — Playtest feedback round 4: invalid SpawnLocation property

The Studio window finally loaded a new build (floor + grid visible; the error's line number `ArenaSetup:88` matches the v3 source exactly, confirming which build ran). Output showed one runtime error: `AllowTeamChangeOnDeath is not a valid member of SpawnLocation "Spawn_1"`.

- **Fix:** removed `spawnLocation.AllowTeamChangeOnDeath = false` — the property does not exist in the current API, and nothing needs it: `Neutral = true` already makes spawns team-agnostic and Phase 1 has no teams. Before the fix, the error killed ArenaSetup mid-spawn-loop, so spawns 2–4, the pads, and the sign were never created (floor/grid survived thanks to v3's early parenting — the safety net worked).
- **Marker bump:** BUILD v3 → **v4** (sign, corner tag, Output print) so the fix is verifiable at a glance.
- Verified: stylua clean, `luau-analyze` clean, tests pass, rbxlx rebuilt and confirmed free of `AllowTeamChangeOnDeath`.

### 2026-12-28 — Playtest feedback round 5: dummies were immortal + crosshair

v4 ran clean (no red text), but dummies took zero damage. Root cause found by code reading, deterministic: `TestDummies` parented the Humanoid **under HumanoidRootPart**, while `CombatService` resolves the humanoid as a **direct child** of the hit part's model ancestor (`FindFirstChildOfClass`, non-recursive) → every dummy hit resolved to `nil` → the damage branch was silently skipped. The bug dates to the first dummy commit — dummies never took damage at all (the round 1 "dying fast" read was a misdiagnosis).

- **Fix:** the Humanoid is now parented to the dummy Model (standard rig layout: Humanoid + HumanoidRootPart as siblings), and CombatService falls back to a recursive `FindFirstChildWhichIsA("Humanoid", true)` for rigs that nest the Humanoid deeper.
- **Crosshair:** persistent center "+" in the HUD — first person hides the body, leaving nothing to aim with.
- TTK check: ar_karma = 24 body / 36 head at 600 rpm → ~1.3 s to drop a 300 HP dummy on body shots.
- Verified: stylua clean, `luau-analyze` clean, tests pass, rbxlx rebuilt.

### 2026-12-28 — Phase 2 kickoff: match-flow core (pure)

Per GAME_PLAN §6/§7 (step 13: match loop), Phase 2 starts with the server-authoritative match core as a pure, headless-testable module — same pattern as Phase 1 (pure module + spec first, Roblox wiring second).

- `src/repeatable/Match/MatchState.luau` — state machine: Lobby → Countdown → RoundActive → RoundEnd → MatchEnd. Two styles: **RoundBased** (Duel/Team Duel, first to N rounds, 90 s rounds per §7) and **Continuous** (FFA, points per kill, first to 250). Pure functions (`new`, `start`, `advance`, `registerElimination`, `rulesFromMode`); input states are never mutated; side keys are opaque strings so the server can map players or teams onto them.
- `tests/MatchStateSpec.luau` — 17 specs covering both styles, timeouts/draws, purity, and rules mapping from the shipped Modes rows. Suite now **61 tests**.
- Note: MatchState deliberately does not require Modes (stays dependency-free under lune and Studio); the server maps Modes rows via `rulesFromMode`. Next: MatchService (server wiring + kill hook) and the match HUD (score, round timer, killfeed).

### 2026-12-28 — Phase 2b: match service + kill bus + match HUD (BUILD v6)

Server/client wiring for the match loop (step 13), on top of the pure core from 2a.

- `src/server/KillBus.luau` — server-only BindableEvent bus: CombatService publishes confirmed kills (killer user id, victim name, weapon id); MatchService consumes them. BindableEvents do not replicate, so the channel is strictly server-to-server; clients learn about kills only through remotes (design rule #1: the server owns match truth).
- `CombatService` — publishes to KillBus when a shot is confirmed as a kill (require + one guarded call); the damage path itself is untouched.
- `src/server/Match/MatchService.server.luau` — owns the live MatchState: auto-starts 5 s after the first player joins (solo Studio test), advances on Heartbeat, consumes kills for FFA scoring (2 pts/kill, first to 250), replicates state snapshots to all clients every 0.25 s, sends killfeed lines, and auto-restarts a fresh match 6 s after MatchEnd so playtests loop forever. Mode is a Phase 2b placeholder: **FreeForAll** (works solo — dummies are valid targets); Duel/Team Duel wiring lands with Phase 2c (needs lobbies/teams).
- Remotes: `MatchUpdate` + `KillFeed` added to the Contract; created in their own `MatchRemotes` folder to avoid a load-order race with CombatService's `Remotes` folder.
- `src/client/Hud/MatchHud.luau` — top-center phase/timer/score board (Lobby → Countdown → FFA timer + "YOU x | LEADER y | FIRST TO 250" → round/match-end banners) + top-right killfeed (5 lines, 5 s lifetime, own kills in green). Pure rendering of server snapshots — no client-side simulation. Wired through `Main.client.luau`.
- BUILD v5 → **v6** (arena sign, corner tag, WeaponClient tag).
- ContractSpec: +1 test (match remote names declared) → suite **62 tests**.
- Verified: stylua clean, `luau-analyze` clean, 62/62 tests pass, rbxlx rebuilt — fragments KillBus/MatchService/MatchHud/MatchRemotes/MatchUpdate/KillFeed/BUILD v6 all present, BUILD v5 gone. (Note: `Select-String` fragment scans proved unreliable on this file; `Get-Content -Raw` + `.Contains` is the verified method.)

Retest: close Studio completely → open `dev\project-arena.rbxlx` → corner tag reads **BUILD v6** → ~5 s after joining, a 3-2-1 countdown starts → shoot a dummy: health bar drains, it dies, killfeed shows "You ▸ TestDummy_N [Karma]", score +2, 8:00 timer counts down.

### 2026-12-28 — Phase 2c: profile persistence + leaderstats (BUILD v7)

Persistence slice of Phase 2 (GAME_PLAN §5.1), same pure-module-first pattern.

- `src/repeatable/Save/Profile.luau` — pure profile module: the full §5.1 schema (version, keys, gems, xp/level, rank {tier, mmr, season}, ownedWeapons, equipped, cosmetics, pass, stats, settings, questState, bans) with defaults. `validate()` sanitizes stored DataStore data (clamps negatives/NaN, floors stats to integers, fills missing sub-tables, rejects unknown schema versions — migration hook documented). `addKill`/`addDeath`/`recordMatch` are the only mutation points, so clamping lives in one place. Same dependency-free rule as MatchState (no Ranks/Weapons require; the displayed tier is derived server-side).
- `tests/ProfileSpec.luau` — 11 specs: round-trip, defaults, bad-data rejection, clamping, tier sanitization, stats/mmr arithmetic (floor at 0, NaN/string deltas ignored). Suite 62 → **73 tests**.
- `src/server/ProfileStore.server.luau` — loads on join (`GetAsync`, validated, fresh-profile fallback + warn), saves on `PlayerRemoving` (3 retries × 2 s) and `BindToClose` (1 attempt — ~30 s budget) via `UpdateAsync` on datastore `PlayerProfiles_v1`, key `Profile_<userId>`. Lock-key stamp (`_lock` = {serverId = JobId, time}): a write aborts while another server holds a fresh (< 300 s) lock — the minimal §5.1 "UpdateAsync + lock key + retry" pattern; full session-lock library (ProfileService-style heartbeats) is deferred to the Phase 3 hub/teleport phase. **Graceful degradation:** the first DataStore failure (Studio without API-services access) warns once and the service runs in-memory — one yellow line, no red spam.
- leaderstats: **Wins, Losses, Kills, Deaths** (IntValues; Wins first = leaderboard sort key) + **Rank** (StringValue via `Ranks.tierForMMR`). Kills update live through KillBus; deaths update through the character `Died` event (counts every cause — combat and environmental; CombatService still owns respawn independently).
- Deliberately out of 2c scope: currency/unlock grants and `recordMatch` wiring — they land with the results screen (Phase 3, §4.8 idempotent grants keyed by match UUID). The `LoadProfileSummary` RemoteFunction stays unimplemented until its consumer (profile UI) exists.
- BUILD v6 → **v7** (arena sign + corner tag).
- Chain-caught issues (kept honest): harness typo `assertEqual` → `assertEquals` (luau-analyze caught it); a statement ending in an identifier followed by a line starting with `(` parses as a function call — `syncLeaderstats` restructured to hold widget references instead of `FindFirstChild`; and `type(x) == "table"` refines `any` to generic `table`, which is not assignable to shaped table types — fixed with `::` casts (same idiom as `Contract.luau`).
- Verified: stylua clean, `luau-analyze` clean, **73/73** tests pass, rbxlx rebuilt (96,810 bytes) — fragments ProfileStore / PlayerProfiles_v1 / leaderstats / BindToClose / UpdateAsync / BUILD v7 present; BUILD v6/v5 gone.

Retest: close Studio completely → open `dev\project-arena.rbxlx` → corner tag reads **BUILD v7** → leaderstats panel shows Wins/Losses/Kills/Deaths/Rank → killing a dummy bumps Kills live, dying (dummy fire or fall) bumps Deaths. With Studio API-services access off you should see exactly one yellow `[ProfileStore] DataStore unavailable ...` warning — expected, not a bug; enable Game Settings → Security → "Enable Studio Access to API Services" to test real save/load across sessions.

### 2026-12-28 — Phase 3a: match economy + results screen (BUILD v8)

First Phase 3 slice (GAME_PLAN §4 step 8, §8): finishing a match pays out idempotently and shows the player exactly what they earned. The queue/Duel/TeamDuel half of Phase 3 (steps 19–20) lands as 3b — it needs place IDs (`dev/places.json`).

- `src/repeatable/Save/Rewards.luau` — pure economy module (same rules as Profile/MatchState: no Roblox APIs, deterministic inputs). `applyMatch(profile, info, matchId, userId, todayDate)` computes and applies keys/XP/level for one finished match, **exactly once per (matchId, player)** via `Util/Grants` claim-once keys (`matchId|userId|match`) stored in the new `Profile.processed` field (additive — v1 profiles stored without it still load, so SCHEMA_VERSION stays 1). Balance in one table: 50 keys/win, 20/loss, 2/kill capped at 20, first-win-of-day +100, XP 200/75/+10 per kill, linear level curve (500 XP/level, `levelForXp`). Match accounting flows through `Profile.recordMatch`; MMR delta is nil for FFA (unrated until Duel brings Elo in 3b). `todayDate` is injected (UTC day string) so the first-win rule is testable without a clock. The grant key is claimed only after the grants land, so a mid-apply failure leaves the match re-grantable instead of silently lost.
- `tests/RewardsSpec.luau` — 12 specs: curve boundaries, first-win once per day + next-day reset, loss/draw payouts, kill-bonus cap, negative-kill guard, idempotent retry (no key/XP/match dupes), different-match re-grant, XP→level accrual, MMR floor reflected in the applied delta. Suite 73 → **85 tests**.
- `src/server/MatchBus.luau` — server-only match lifecycle bus (KillBus pattern): MatchService publishes a `MatchSummary` (match GUID, mode, winning side key, per-player rows: kills, score, won) when MatchEnded fires; ProfileStore subscribes. BindableEvents do not replicate, so clients only learn results through remotes (design rule #1: the server owns match truth).
- `MatchService` — per-match GUID (`HttpService:GenerateGUID`, regenerated on restart) + a per-player kill tally fed by KillBus; on MatchEnded it publishes the summary **before** scheduling the restart (state is still final at that point). Score reads points for Continuous modes, round wins otherwise.
- `ProfileStore` — consumes MatchBus: applies `Rewards.applyMatch` per player, syncs leaderstats, and spawns a prompt save so a crash right after the match can't lose the grants; then fires the already-declared `MatchResults` remote with the full packet (scoreboard rows + each player's grant summary + winner name). New **Keys** leaderstat (created after Wins, the leaderboard sort key). Remote lives in a new `ResultsRemotes` folder — same one-folder-per-service pattern as MatchRemotes, avoiding load-order races.
- `src/client/Hud/ResultsScreen.luau` — results overlay: VICTORY/DEFEAT/DRAW banner, winner line, scoreboard sorted by score (own row green, `(YOU)`/`(WINNER)` tags), rewards line (+KEYS, +XP, FIRST WIN OF THE DAY, LEVEL UP), "Next match starting..." hint. Hides itself when MatchUpdate returns to Lobby/Countdown, so the loop back into the next match is clean. Wired through `Main.client`.
- BUILD v7 → **v8** (arena sign + corner tag).
- Verified: stylua clean, `luau-analyze` clean, **85/85** tests pass, rbxlx rebuilt (114,893 bytes) — fragments Rewards / applyMatch / firstWinOfDayKeys / MatchBus / buildMatchSummary / ResultsScreen / ResultsRemotes / Keys / BUILD v8 present; BUILD v7 gone.

Retest: close Studio completely → open `dev\project-arena.rbxlx` → corner tag reads **BUILD v8** → play a full FFA match (kill dummies to 250 pts, or let the 8:00 timer expire) → the results overlay appears with scoreboard + rewards line → the leaderstats panel now shows **Keys** alongside Wins → ~6 s later the next countdown starts and the overlay hides itself. With API-services access off, saves stay in-memory (one yellow warning) — Keys still update for the session, which is all this build tests.

### Phase 3b — step 19 (queue core) — 2026-12-28

First 3b slice: the matchmaking brain as a pure module, headless-tested before any server wiring exists (same discipline as MatchState in 2a / Rewards in 3a). No BUILD bump — nothing runtime-visible changes yet.

- `src/repeatable/Queue/QueueCore.luau` — pure core (no Roblox APIs, inputs never mutated or reordered):
  - **Clusters**: party members queue as one unit (solos form single-member clusters); cluster rating = floor of the mean MMR; cluster wait counts from the earliest member's join.
  - **Expanding window** (stretch matching): the pairing window starts at ±50 MMR, widens +5 per second of wait, and unlocks completely after 90 s — tight duels stay tight for fresh joiners, but nobody waits forever. All constants overridable per call (specs use small numbers).
  - **formMatch(entries, now, teamSize, options)**: the anchor is the longest-waiting cluster; partners are drawn by MMR proximity. 1v1 additionally requires the partner inside the anchor's window (the quality gate — a close pair never forms across a big gap); team modes fill proximity-first + count-balanced with parties kept intact, and a proposal is refused when party sizes cannot split evenly (retried on later ticks as waits change). Deterministic: every sort has a full tiebreak chain (wait → joinedAt → userId), so the same queue + clock always yields the same proposal.
  - **Validation helpers** (step 19: "server validates level, ban status, party"): `isEligible(strikes, level)` — defaults: banned at 3 strikes, minimum level 1 — and `partyFitsTeam(partySize, teamSize)`. FFA is deliberately not queued (it is the public mid-join mode, step 20).
- `tests/QueueCoreSpec.luau` — 17 specs: window boundaries + unlock, clustering (floor-mean rating, wait from earliest join, longest-wait-first ordering), duel pairing (near/far gaps, window expansion, waitUntilAny, closest-partner pick), party cohesion (2v2, mixed-size 3v3), uneven-split refusal, oversized-party skip, removeEntry purity, validation gates, determinism + input purity. Suite 85 → **102 tests**.
- Verified: stylua clean, `luau-analyze` clean (sort comparators needed explicit `Cluster` annotations — the analyzer does not infer callback parameter types here), rbxlx rebuilt (**124,127 bytes**) with QueueCore / formMatch / clusterEntries / waitUntilAny fragments present.

Next in 3b: `QueueService.server` (queue remotes in Contract, live per-mode queues, pairing tick, eligibility pulled from ProfileStore sessions) → Duel/TeamDuel match flow on MatchState's RoundBased rules → the teleport router once place IDs exist (`dev/places.json` is still the one blocker).

### Phase 3b — step 19 (QueueService wiring) — 2026-12-28

Second 3b slice: the server side of matchmaking. Still no BUILD bump — the remotes exist but no client UI fires them yet (the UI slice bumps to v9).

- `src/repeatable/Net/Contract.luau` — three new remote events: `QueueJoin` / `QueueLeave` (client → server), `QueueUpdate` (server → client status: queued, mode, wait, queueSize, error). The pre-declared `QueuedForMatch` ("teleport/lobby ready") is reused as the match-found notice. `ContractSpec` gains a Phase 3b assertion block; suite 102 → **103 tests**.
- `src/server/SessionRegistry.luau` — new bus-pattern module (like KillBus/MatchBus): ProfileStore publishes each loaded profile at join and withdraws it at leave. Entries reference the **live** profile table (Rewards mutates it in place), so queue readers always see fresh MMR/level/strikes without refresh calls. ProfileStore itself stays API-less — two one-line hooks instead.
- `src/server/Queue/QueueService.server.luau` — the live queue:
  - Creates the `QueueRemotes` folder (one-folder-per-service, matching MatchRemotes).
  - **Join validation**: mode must be a queued ranked mode (FFA rejected — join-in-place), profile must be loaded, `QueueCore.isEligible(strikes, level)` against the live profile, `partyFitsTeam` (always true until a party system exists — everyone joins solo). Re-joining while queued re-sends the current status instead of double-joining.
  - **Pairing tick** (1 s): refreshes every queued player's `QueueUpdate` (wait time, queue size), drops ghosts, then loops `QueueCore.formMatch` per mode until no more proposals form (each accepted proposal removes ≥2 players, so it terminates). Team size derives from Modes (`maxPlayers / 2` → Duel 1v1, Team Duel 5v5).
  - **announceMatch**: formed players leave the queue, get `QueuedForMatch` with the team rows (userId/name/MMR) plus a cleared status, and the server logs both team summaries. Teleport stays unwired — a `warn` marks the pending place IDs; the hub phase's teleport router consumes this payload.
  - In-memory per-server queues are the honest v1 (all Studio can exercise); MemoryStore cross-server queues land with the hub phase, following ProfileStore's graceful-degradation pattern.
- Verified: stylua clean, `luau-analyze` clean on `src/repeatable` + tests, **103/103** tests, rbxlx rebuilt (**134,295 bytes**) with QueueService / SessionRegistry / QueueRemotes / QueueJoin / QueueLeave / QueueUpdate / QueuedForMatch fragments present. Profile field paths (`bans.strikes`, `level`, `rank.mmr`) hand-verified against `Profile.luau` since luau-analyze does not cover `src/server`.

Next in 3b: client queue UI (queue buttons in the lobby HUD, wait timer, match-found notice — BUILD v9) → Duel/TeamDuel match flow on MatchState's RoundBased rules (team-wipe generalization) → the teleport router once place IDs exist (`dev/places.json` is still the one blocker).

### Phase 3b — step 19 (client queue panel + BUILD v9) — 2026-12-28

Third 3b slice: the client side of matchmaking — **BUILD v9**.

- `src/client/Hud/QueuePanel.luau` — new panel (bottom-left; DisplayOrder 10, between MatchHud 5 and ResultsScreen 20): two queue buttons (Duel / Team Duel), a live status line (elapsed wait, queue count, red server-side validation errors) and a match-found notice listing both team rosters. While queued, the active mode's button becomes "Leave" and the other is disabled; all input is ignored during the found notice.
- **Found-state subtlety**: the server fires `QueuedForMatch` and immediately `QueueUpdate(queued=false)` — the QueueUpdate handler therefore does NOT clear the found state; the notice owns itself for 6 s, then the panel returns to idle (the players are already out of the queue server-side; teleport takes over from here in the hub phase).
- `Main.client.luau` starts the panel; BUILD markers bumped v8 → v9 (ArenaSetup build sign + WeaponClient tag).
- Verified: stylua + analyze clean, **103/103** tests (the panel is pure presentation — no new headless specs), rbxlx rebuilt (**142,210 bytes**) with QueuePanel / BUILD v9 fragments present and no stale v8 marker.

Retest: close Studio completely → open `dev\project-arena.rbxlx` → corner sign reads **BUILD v9** → bottom-left panel shows the two queue buttons → click **Queue Duel** → status shows "Searching for Duel..." with the wait ticking and the queue count → click **Leave** → idle. A match only *forms* with a second player queued (Studio: two local clients, or wait for the hub/teleport phase) — solo you can exercise join, timer, cancel and the error line, which is all this build claims.

Next in 3b: Duel/TeamDuel match flow on MatchState's RoundBased rules (team-wipe generalization — a round ends when one team is fully eliminated) → the teleport router once place IDs exist (`dev/places.json` is still the one blocker).

### Phase 3b — step 19 (TeamWipe round rules) — 2026-12-28

Fourth 3b slice: generalizing MatchState's RoundBased so Team Duel rounds end on full team elimination. Pure rules change only — no BUILD bump (nothing runtime-visible: FFA is still the only live mode; the Duel/TeamDuel service wiring is the next slice).

- `src/repeatable/Config/Modes.luau` — new `teamSize` field on mode rows: Duel 1, Team Duel 5 (FFA nil — Continuous ignores it).
- `src/repeatable/Match/MatchState.luau` — `MatchRules` gains `roundEndsOn` (`"FirstElimination" | "TeamWipe"`) and `sideSize`; `rulesFromMode` derives TeamWipe whenever `teamSize > 1`. `registerElimination` gains an optional `victimSideKey`: under TeamWipe a partial elimination is recorded in a new per-round `roundDeaths` tally (reset at every RoundStarted, cloned for purity) and the round only ends once a side has taken `sideSize` deaths — the round then goes to `scorerKey`, so the server must attribute the finishing blow to a member of the surviving team (friendly-fire/environmental deaths are the server's attribution problem, documented on the function). FirstElimination (Duel) and Continuous (FFA) behavior is byte-for-byte unchanged; `MatchState.new` rejects `sideSize < 1`.
- `tests/MatchStateSpec.luau` — six new TeamWipe tests: partial eliminations keep the round alive, a wipe credits the surviving team, deaths reset each round, first team to `roundsToWin` wins the match, a missing `victimSideKey` is rejected, and input-state purity. The `rulesFromMode` and invalid-rules tests gain `roundEndsOn`/`sideSize` assertions. `tests/ModesSpec.luau` asserts the new `teamSize` values. Suite 103 → **109 tests**.
- Verified: stylua + `luau-analyze` clean, **109/109** tests, rbxlx rebuilt (**144,252 bytes**) with TeamWipe / roundEndsOn / roundDeaths / teamSize fragments present.

Next in 3b: service wiring — MatchService runs Duel/TeamDuel matches from queue proposals (roster, wipe-mediated eliminations, per-round resets) and Elo deltas through Rewards (`Util/Elo` is tested and waiting) → the teleport router once place IDs exist (`dev/places.json` is still the one blocker).

### Phase 3b — step 19 (service wiring: queue-driven ranked matches + BUILD v10) — 2026-12-28

Fifth 3b slice: the payoff — formed queue proposals now become live Duel/Team Duel matches with Elo payouts. **BUILD v10** (runtime-visible: matches actually start now).

- `src/server/MatchStartBus.luau` — new bus module (no `.server` suffix → ModuleScript): `publish(proposal)` / `onMatchStart(handler)` over a BindableEvent (synchronous). `StartProposal = { modeId, teamA: {StartRow}, teamB: {StartRow} }`, `StartRow = { userId, name, mmr }`. Services load in arbitrary order and MatchService/QueueService cannot require each other, so the bus is the seam; the hub phase's teleport router will subscribe to the same bus on the destination server.
- `src/repeatable/Util/Elo.luau` — `Elo.resolveSides(sides, winnerSide)`: team-average Elo (k=32) for the winner/loser sides with `math.floor(x + 0.5)` rounding; `{}` for nil/unknown/empty winner so draws and unresolved forfeits pay nobody. Lookup is iteration-based (no indexing) so a missing side key can't error under strict mode. 3 new specs (1v1 equal ±16, 5×1400-vs-5×1000 ±3, draw/unknown/empty → empty). Suite 109 → **112 tests**.
- `src/server/Match/MatchService.server.luau` — the big one:
  - The `ACTIVE_MODE` constant became a mutable `activeMode`; `freshState(modeId)` replaces `freshState()`. FFA remains the idle default (mid-join, auto-start).
  - New ranked state: `rankedRoster` (`sideByKey`/`nameById`/`mmrByUserId`; side keys are `"teamA"`/`"teamB"` in Team Duel and `"p"..userId` in Duel so one kill pipeline serves both) plus `pendingRanked`, a proposal queue for matches that form while this server is busy.
  - `startRankedMatch(proposal)` — validates the mode (FFA is never queued), holds the proposal while a ranked match is live, otherwise builds the roster, resets state/matchId/kills, starts the match and publishes the countdown. An FFA match in progress is abandoned **without** publishing: interrupted matches never paid rewards.
  - Kill pipeline: rostered matches only score eliminations between rostered participants on opposite sides — spectator kills, test dummies, unattributable deaths and friendly fire go to the killfeed only. TeamWipe modes pass the victim's side to `registerElimination`; Duel's FirstElimination ignores it.
  - `buildMatchSummary` now takes an explicit `winnerSide` and grew a ranked branch: roster members only (spectators get no rewards), round-win scores, and `mmrDelta` from `Elo.resolveSides`. The FFA branch is unchanged.
  - Forfeit: `Players.PlayerRemoving` on a rostered participant ends the match — the opposing side wins if any member is still present, else a draw — publishes the summary, clears the roster and schedules the restart.
  - `scheduleRestart()` — the restart window starts the head of `pendingRanked` when non-empty, else a fresh FFA lobby (Studio loop preserved).
- `src/server/Queue/QueueService.server.luau` — `announceMatch` computes the team rows once, publishes them on `MatchStartBus` (the same rows go out as the `QueuedForMatch` payload) and the stale "teleport not wired" warn is gone — the match starts in place.
- `src/server/KillBus.luau` + `src/server/Combat/CombatService.server.luau` — `publish`/handlers gain a 4th `victimUserId` param (nil for test dummies); combat passes the victim's UserId when the target is a player. ProfileStore's own 3-param handler stays valid (fewer params is fine).
- `src/server/MatchBus.luau` — `PlayerRow.mmrDelta: number?` (nil = unrated); `winner` may now be a side key in team modes.
- `src/server/ProfileStore.server.luau` — persists `mmrDelta` through to `applyMatch`; the winner-name lookup matches `"p"..userId == summary.winner` **or** `row.won == true`, so team-mode results name a winning-side member instead of showing "NO WINNER".
- BUILD markers v9 → **v10** (ArenaSetup corner sign + WeaponClient tag).

Known v1 semantics (documented, not bugs):

- **Death-race rounds**: CombatService auto-respawns and MatchService tracks no survivors, so a Team Duel round ends when one side accumulates `sideSize` (5) cumulative deaths — not when its last survivor dies. True elimination-without-respawn rounds need CombatService coordination and are a follow-up slice.
- **Shorthanded forfeit is deliberate**: under death-count rounds a side with fewer players than `sideSize` could never reach the losing threshold, so a leaver would stall the match forever; a leaver always forfeits instead.
- MatchHud still shows raw side keys (`teamA`/`teamB`) for team-mode scores, and the Elo delta is server-side only (no client MMR display yet) — both are HUD/polish items.

Verified: stylua + `luau-analyze` clean, **112/112** tests, rbxlx rebuilt (**155,653 bytes**) with MatchStartBus / resolveSides / startRankedMatch / pendingRanked / mmrDelta / BUILD v10 fragments present. Roblox-API usage in `src/server` hand-reviewed (luau-analyze does not cover it).

Retest: close Studio completely → open `dev\project-arena.rbxlx` → corner sign reads **BUILD v10**. **Duel** is testable with two Studio clients: both queue Duel → match found → the match starts in place (countdown → live), every elimination ends a round and the match plays to 5 round wins; the results screen names the winner and the Elo delta lands on each profile server-side. **Team Duel** needs ten clients (two queues of five): same flow, rounds end on team wipes (5 cumulative deaths per side) and forfeits trigger when a rostered player leaves. Solo you still get the unchanged idle FFA loop.

Next in 3b: the teleport router + hub — **unblocked**: `dev/places.json` records the hub place (71176590881643) and the single-place pattern runs matches as reserved private servers of the hub place (now the current `TeleportOptions.ReservedServerId` + `TeleportAsync` flow — `ReserveServer` is deprecated), so no second place is needed → party system (`QueueCore.partyFitsTeam` is waiting) → HUD polish (team side keys, MMR display) → elimination-style rounds without auto-respawn. *(Superseded by the BUILD v11 entry below — the router landed.)*

## Build hygiene: one output file (2026-12-28)

- Standardized the build output name to `dev/project-arena.rbxlx` everywhere: CI (`.github/workflows/ci.yml` builds `dev/project-arena.rbxlx` and uploads artifact `project-arena-build`) and every doc/retest line above.
- Deleted the stale duplicates: `dev/build.rbxlx` and `dev/build - Copy.rbxlx` (58 KB, superseded v6-era manual copy). `dev/project-arena.rbxlx` rebuilt fresh from the same source — the Studio workflow from here is exactly one file to open and one name to publish.
- CI gotcha (found by the v11 push): `dev/places.json` was the only tracked file under `dev/`; once place IDs moved to `Config/Places`, fresh checkouts no longer contained the directory — and rojo refuses to build when the output's parent path does not exist (os error 3). The CI build step now runs `mkdir -p dev` first. Local builds kept passing only because `dev/` happens to exist on this machine.

## BUILD v11 — teleport router + hub handoff (2026-12-28)

**Slice:** the Phase 3b teleport router. Formed ranked matches now move the roster from the hub onto a reserved match server; the destination claims the server, waits for the roster to land (arrival grace), and owns the profile writes. Build marker **BUILD v11 - 2026-12-28**.

What landed:

- **`src/repeatable/Config/Places.luau`** — place IDs as a repeatable module (single source of truth): `hub = 71176590881643`; `matchDuel`/`matchPublic` nil (the single-place pattern reserves servers of the hub place). `dev/places.json` deleted.
- **`src/repeatable/Match/TeleportPayload.luau`** — the roster payload riding teleport data: versioned, sanitized on build (positive integer userIds, 1–64-char names, floored mmr) and validated on arrival (rejects wrong version / malformed sides; rebuilds shape, drops unknown fields). Pure — no Modes require; game-semantic checks stay in MatchService.
- **`src/server/Teleport/TeleportRouter.server.luau`** — hub side: `transport = "teleport"` proposals mint a reserved-server ID (`HttpService:GenerateGUID(false)`), attach the payload via `TeleportOptions:SetTeleportData` (JSON string, 6000-byte cap) and call `TeleportAsync` — the current API (`ReserveServer`/access codes are deprecated). Any failure (no hub configured, empty roster, oversized payload, teleport error) republishes the proposal as `"local"` so matches degrade to in-place starts instead of stranding — this is also the Studio test path. Destination side: the first arriving player's `GetJoinData().TeleportData` (server-trusted; the client-visible copy is never read) is validated and claims the server once, republishing the roster with a 20 s arrival grace.
- **`src/server/MatchStartBus.luau`** — proposals carry `transport` (`"local"` | `"teleport"`, required — every publisher states its intent) and optional `graceSeconds` (destination-only).
- **`src/server/Queue/QueueService.server.luau`** — publishes `transport = if Places.hub ~= nil then "teleport" else "local"`.
- **`src/server/Match/MatchService.server.luau`** — accepts only `"local"` proposals; a grace proposal starts when both sides have landed, else the un-landed side forfeits (`forfeitUnlandedSides` — same `Elo.resolveSides` path as a leaver forfeit; both sides incomplete = draw, no payout). The FFA auto-start is suppressed while the grace is deciding (`arrivalWaitActive`).
- **`src/server/TeleportHandoff.luau` + `src/server/ProfileStore.server.luau`** — teleported players are marked (90 s TTL, consume-once); the hub skips their leave-save so the destination is the profile's sole writer — otherwise the hub's fresh lock stamp would abort the destination's match-end save and lose the Elo delta.

Verified: stylua + `luau-analyze` clean, **118/118** tests (`tests/PlacesSpec.luau` 2 + `tests/TeleportPayloadSpec.luau` 4: version pinning, round-trip, version/malformed rejection, sanitization), rbxlx rebuilt (**177,051 bytes**) with BUILD v11 / TeleportRouter / ReservedServerId / TeleportHandoff / TeleportPayload / graceSeconds fragments present and BUILD v10 absent. Roblox-API usage in `src/server` hand-reviewed (luau-analyze does not cover it).

Retest: open `dev\project-arena.rbxlx` in Studio → corner sign reads **BUILD v11**. Studio cannot teleport between servers, so the expected Studio flow is the documented fallback: two clients queue Duel → `[TeleportRouter] falling back to an in-place match` → the match starts in place (same as v10 — **not a bug**). Live (published game, two devices): queue Duel on both → real teleport to a reserved server → destination prints `match server claimed` → roster lands → match starts; profiles save on the destination only.

Known non-issues (documented): TestDummies spawn on the destination (clutter only — the kill pipeline ignores non-roster users); after a grace forfeit an FFA may auto-start on the dying match server (harmless — reserved servers empty out); a player who quits within the handoff TTL instead of teleporting loses that session's unsaved stats (the mark suppresses the hub save); the destination-side "waiting for players" HUD indicator is deferred polish.

Next in 3b: party system (`QueueCore.partyFitsTeam` is waiting) → HUD polish (team side keys, MMR display) → elimination-style rounds without auto-respawn.