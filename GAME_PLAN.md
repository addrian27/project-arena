# Rivals-Style FPS for Roblox — Complete Component & Toolchain Plan

> Working title: **"Project Arena"** (Rivals-like fast-paced arena shooter).
> Companion diagram: [`components.svg`](./components.svg)
> Reference target: **RIVALS** by Nosniy Games — released June 28, 2024; fast-paced first-person duels from 1v1 to 5v5, first to five rounds, with high-capacity public modes that allow mid-match joining ([Roblox Rivals Wiki](https://robloxrivals.fandom.com/wiki/Roblox_Rivals_Wiki), [Roblox Wiki](https://roblox.fandom.com/wiki/Nosniy_Games/RIVALS)).

---

## 1. Vision & Pillars

| Pillar | Meaning | Rivals benchmark |
|---|---|---|
| Fast matches | Rounds end in seconds; constant action | First-to-5 rounds, short respawns |
| Skill-forward | Movement tech + aim + weapon choice matter | Slide-hopping, weapon "techs", ranked tiers |
| Deep loadouts | Many weapons, unlockable tiers, cosmetics | 55+ weapons in 4 categories, 3 rarity tiers ([Weapons wiki](https://robloxrivals.fandom.com/wiki/Weapons)) |
| Social & competitive | Duels, parties, ranked ladders, leaderboards | Ranked keys & tier climb ([games.gg guide](https://games.gg/roblox/guides/roblox-rivals-guide-modes-loadouts-keys-ranks/)) |
| Live service | Seasons, weapon balance, events, drops | Frequent weapon/mode updates |

**Design rule #1 (non-negotiable): the server is authoritative.** Clients never decide hits, damage, currency, or unlocks — they only report intents. Everything exploitable is validated server-side.

---

## 2. Feature Breakdown (what "Rivals-like" means, componentized)

### 2.1 Game modes
- **Duel (1v1)** — ranked & casual; best-of-5 rounds; the core competitive mode.
- **Team Duel (2v2–5v5)** — teams, first to 5 rounds.
- **Deathmatch / Free-for-all (public server)** — high capacity, 8-minute rounds, point-based (e.g. 2 points per elimination, first to 250), **mid-match joining** supported (mirrors Rivals' high-capacity mode — [Gamemodes wiki](https://robloxrivals.fandom.com/wiki/Gamemodes)).
- **Party/Custom lobbies** — friend-organized rules, reserved private servers via `TeleportService`.
- Later: Gun Game, Hitman, zone control, 1HP rounds — mode plugins should be data-driven.

### 2.2 Weapons (mirror Rivals' taxonomy)
- **Categories:** Primary, Secondary, Melee, Utility ([Weapons wiki](https://robloxrivals.fandom.com/wiki/Weapons)).
- **Rarity/quality tiers:** Standard → Prime → Contraband (cosmetic/power-neutral or near-neutral; keep gameplay fair).
- **~40–55 weapons at launch** (Rivals has 55 incl. mode-exclusives), each defined as a **data row, not hardcoded code**: fire rate, damage curve, headshot multiplier, spread/recoil pattern, magazine, reload, mobility penalties, projectile vs hitscan, ADS behavior.
- Utility slot: grenades, flash, smoke, deployables — server-simulated with deterministic trajectories.

### 2.3 Progression & economy
- **Keys** (soft currency) earned per match → spend on weapon unlocks/cases (Rivals-style).
- **Ranked tiers** (e.g. Bronze → Rival → Legend) with MMR/Elo, season decay & soft resets.
- **XP / battle pass (season pass)** with free + premium tracks.
- **Cosmetics:** weapon skins/charms, player cards, emotes, sprays, kill effects.
- **Daily quests / first-win bonuses** for retention.

### 2.4 Social & meta
- Friends list integration, party invites into duels, spectate.
- End-of-match scoreboard with kill/death/accuracy, MVP.
- In-game chat filtered via `TextChatService`; report/abuse flow.
- Leaderboards (global + friends) via `OrderedDataStore`.

---

## 3. Component Architecture

See [`components.svg`](./components.svg) for the full diagram. Summary of every component:

### 3.1 Client components (LocalScripts / client Modules — run on the player's device)

| Component | Responsibility |
|---|---|
| **UI/HUD layer** | Crosshair, health/ammo, killfeed, scoreboard, round timer, minimap, menus (main, loadout, shop, settings, codex) |
| **Input / Camera / Aim** | Mouse/keyboard + touch + gamepad abstraction; FOV, sensitivity, recoil camera, hit-flash feedback |
| **Character controller** | Snappy FPS movement: sprint, slide, slide-hop, jump crouch; tuned for Roblox `Humanoid`/`LinearVelocity` feel |
| **Weapon feel (VFX/SFX)** | Viewmodels, muzzle flash, tracers, impacts, hitmarkers, kill sounds, screen shake — all *presentation only*, driven by server events |
| **Replication & prediction** | Smooth interpolation of remote players; client-side hit preview (hitmarker on fire) that is *confirmed or corrected* by server result |
| **Loadout & cosmetics UI** | Gun selection wheel, skin application, emotes |
| **Monetization prompts** | `MarketplaceService:PromptPurchase` (passes), `:PromptProductPurchase` (dev products, key packs) |
| **Telemetry client** | Fires funnel events (tapped shop, viewed pass, left match early) to `AnalyticsService` |

### 3.2 Server components (ServerScriptService — authoritative, one per match server)

| Component | Responsibility |
|---|---|
| **Match loop state machine** | Lobby warmup → round start → round end → intermission → match results; identical logic for all modes |
| **Round/score/win engine** | First-to-5 rounds for duels; point rules for public modes; overtime handling |
| **Hit detection & anti-cheat** | Server-side raycasts against replicated positions; fire-rate & ammo sanity checks; speed/teleport validation; distance & LOS verification |
| **Weapons & abilities logic** | Simulates fire, spread, damage, reload, projectile/utility trajectories; emits events to both sides |
| **Queue manager** | 1v1/2v2/FFA queues, MMR-based matchmaking, team balancing, party handling |
| **Server router** | Uses `TeleportService:ReserveServer`/`TeleportToPrivateServer` to move queued players into match instances; handles mid-match joins for public servers |
| **Rewards & economy** | Grants keys/XP/rank points post-match; idempotent grants (anti-dupe); processes purchase receipts from `MarketplaceService` |
| **Map/spawn director** | Map rotation, spawn point picking (anti spawn-trap), mid-join slot allocation |
| **Persistence agent** | Loads/saves player profiles via a session-locked data library (see §5) |

### 3.3 Shared modules (ReplicatedStorage)
- **Config tables:** weapon stats, map data, mode rules, rank thresholds — single source of truth used by client UI *and* server logic.
- **Networking contract:** shared enum of all Remote names + payload schemas (type-checked).
- **Math/util library:** vector helpers, elo calc, rounding rules.
- **Generated types:** `.luau` type definitions for the whole codebase (checked by `luau-analyze` in CI).

### 3.4 Roblox platform services used

| Service | Used for |
|---|---|
| `DataStoreService` | Persistent player profiles (unlocks, currency, rank, settings); `OrderedDataStore` for leaderboards |
| `MemoryStoreService` | Live matchmaking queues, global ephemeral state, cross-server rank cache |
| `MessagingService` | Cross-server pub/sub (global kill events, economy changes, queue sync) |
| **Matchmaker API** | Platform-native server selection for public high-capacity modes (scores eligible servers, filters full/private/reserved — [Matchmaker docs](https://create.roblox.com/docs/matchmaking)) |
| `TeleportService` | Private reserved servers for duels, party teleports, graceful rejoin after crashes |
| `MarketplaceService` | Game passes, developer products, receipt processing, ownership checks |
| `AnalyticsService` | Funnels, economy analytics, retention events |
| `TextChatService` / `SocialService` | Filtered chat, party/friends prompts |
| `SoundService` / spatial voice (optional) | Match audio; voice comms as a later feature |
| `RunService`, `UserInputService`, `ContextActionService`, `TweenService`, `CollectionService`, `PhysicsService` (collision groups) | Engine plumbing, input, UI tweening, tag-based systems, raycast filtering |

### 3.5 Live ecosystem components (outside the running game)
- **Creator Hub analytics** — DAU, retention, monetization dashboards.
- **Engagement-Based Payouts** — Robux earned from time Premium players spend in the game (replaced the old Premium Payout system on July 24, 2025 — [payouts docs](https://create.roblox.com/docs/production/monetization/engagement-based-payouts), [wiki](https://roblox.fandom.com/wiki/Engagement-Based_Payouts)).
- **DevEx** — converting earned Robux to real currency (eligibility thresholds apply).
- **Creator Rewards** programs — [docs](https://create.roblox.com/docs/creator-rewards).
- **Roblox Ads Manager** — paid user acquisition for launches & seasons.
- **UGC Program** — optional: sell in-experience avatar items/clothing on the Roblox marketplace.
- **Community** — Discord server, patch notes, code drops, tournament support.
- **QA test teams** — Roblox QA feature + internal playtest builds before each publish.

---

## 4. Match Flow (end-to-end)

1. Player joins the **Universe spawn place** (lobby/hub). Profile loads from DataStore via session-lock library.
2. Player opens **Queue UI** → picks mode (Duel 1v1 ranked / casual / FFA).
3. Client sends `QueueJoin` Remote → server validates (level, ban status, party) → player enters **MemoryStore queue** keyed by mode+region.
4. Queue daemon (a dedicated place or reserved server) pairs players by MMR → `TeleportService:ReserveServer` → teleports both parties to a **match place** with match config passed through teleport data.
5. Match server runs the **state machine**: warmup (loadout lock-in) → rounds → intermission → results.
6. All shots: client fires `ShotReport(origin, direction, timestamp)` → server raycasts from *server-replicated* positions, validates fire rate/ammo/LOS → broadcasts `HitConfirmed` (both sides) or nothing (miss).
7. Round end → scores replicated → next round or match end.
8. Results screen → server grants keys/XP/rank points **idempotently** (grant keyed by match UUID) → persists profile → teleports back to hub (or keeps in server for rematch).
9. Telemetry events fired at every funnel step (queue entered, matched, match completed, shop viewed, pass purchased).

---

## 5. Data & Networking Design

### 5.1 Player profile schema (DataStore, session-locked)
```lua
Profile = {
  version = 3,                 -- schema version for migrations
  keys = 1250,                 -- soft currency
  gems = 40,                   -- premium currency (from purchases only)
  xp = 15400, level = 27,
  rank = { tier = "Gold", mmr = 1420, season = 4 },
  ownedWeapons = { ["ar_karma"] = true, ... },
  equipped = { primary = "ar_karma", secondary = "pistol_snub", melee = "katana", utility = "flash" },
  cosmetics = { activeCard = "...", ownedCharms = {...} },
  pass = { owned = true, tier = 12, premiumTrack = true },
  stats = { kills, deaths, matches, winRate, bestStreak },
  settings = { sensitivity, fov, quality },
  questState = { daily = {...}, weekly = {...} },
  bans = { strikes = 0 },
}
```
Use a battle-tested session-locking profile library (e.g. **ProfileStore** or **ProfileService** pattern: `UpdateAsync` + lock keys + retry) to avoid data loss on server shutdown; never `SetIncrementAsync` currency without idempotency keys.

### 5.2 Networking contract
- `RemoteEvent` for fire-and-forget (shot reports, emotes, queue state).
- `RemoteFunction` only for request/response (load profile summary, buy cosmetics) with server-side timeouts.
- `UnreliableRemoteEvent` for high-frequency cosmetic sync (VFX triggers) — cheap packet loss is fine.
- All remote payloads validated server-side against shared schemas (type-check via `luau-analyze` in CI, runtime checks in dev builds).

---

## 6. Software Toolchain (everything needed to build & publish)

### 6.1 Core
| Tool | Purpose | Notes |
|---|---|---|
| **Roblox Studio** (free, Windows/macOS) | Build places, terrain, lighting, physics, Team Create, playtest, publish | The only official editor |
| **Git + GitHub** | Source of truth, branches, PRs, code review | Repo holds `.luau`, project files, configs, assets metadata |
| **Rojo 7** ([docs](https://create.roblox.com/docs/projects/rojo)) | Syncs disk files ⇄ Roblox Studio; enables external editors & CI | Choose *partially managed* (code in Git, art in Studio) or *fully managed* (everything incl. level layout via `rbx-merge`) ([partially managed](https://create.roblox.com/docs/projects/rojo/partially-managed), [fully managed](https://create.roblox.com/docs/projects/rojo/fully-managed)) |
| **Rokit** ([github](https://github.com/rojo-rbx/rokit)) | Toolchain manifest: pins rojo, stylua, lune, luau versions | `rokit.toml` in repo. Note: rokit's installer has a trust gate that silently skips untrusted tools in headless setups, so CI downloads the same pinned binaries directly |
| **VS Code + Roblox Luau LSP extension** | External coding with API autocomplete, go-to-definition, inline docs | Pair with Rojo for two-way workflow |
| **luau-analyze** ([luau-lang/luau](https://github.com/luau-lang/luau)) | Official Luau type-checker/linter | Runs in CI; catches remote-payload mismatches. Replaces Selkie, whose repo no longer exists on GitHub |
| **StyLua** | Code formatter | Enforced in CI (`stylua --check`) |
| **TestEZ + Lune** | Unit tests; Lune runs pure Luau headless (no Studio) | Template repos show headless testing with AI-generated Roblox API mocks for CI ([example](https://github.com/takoyakisoft/roblox-rojo-wally-template)) |
| **GitHub Actions** | CI pipeline: lint → typecheck → test → rojo build → deploy to staging/live place via Open Cloud | Deploy job gated by manual approval for live |

### 6.2 Content creation
| Tool | Purpose |
|---|---|
| **Roblox Studio built-ins** | Animation Editor, terrain, particle emitters, sound library |
| **Moon Animator 2** (paid plugin) | Industry-standard keyframe animation inside Studio (weapon inspect, reload, emotes, run cycles) |
| **Blender** (free) | Weapon viewmodels, map props, character meshes; FBX export |
| **Blockbench** (free) | Fast low-poly props/weapon blocking |
| **Figma** | UI/UX mockups, icon & button design, style guide |
| **Audacity** (free) | SFX editing; complement with Roblox Creator Store audio & [Creator Hub audio docs](https://create.roblox.com/docs) |
| **Roblox Creator Store** | Pre-made meshes, audio, UI kits (check licenses) |

### 6.3 Recommended repo layout (partially-managed Rojo)
```
roblox_game/
├── rokit.toml               # pinned tool versions
├── default.project.json     # Rojo project mapping
├── src/
│   ├── repeatable/          # synced to ReplicatedStorage (shared)
│   │   ├── Config/          # weapon/mode/rank tables
│   │   ├── Net/             # remote contract + schemas
│   │   └── Util/
│   ├── client/              # → StarterPlayer.StarterPlayerScripts
│   │   ├── UI/  Controller/  VFX/  Telemetry/
│   └── server/              # → ServerScriptService
│       ├── Match/  Combat/  Queue/  Economy/  Persistence/
├── dev/                     # Studio-only place files (Team Create)
├── tests/                   # TestEZ specs (run headless via Lune)
└── .github/workflows/ci.yml # format → types → tests → build → deploy
```

### 6.4 CI/CD pipeline
1. **PR:** StyLua check + luau-analyze typecheck + headless unit tests (lune; pure modules need no Roblox mocks).
2. **Merge to `main`:** Rojo builds place files; upload **staging universe** automatically via Open Cloud; QA test team plays for 48h.
3. **Release tag:** manual approval → publish to **live universe**; keep previous build as rollback target.
4. **Hotfix path:** patch branch → fast CI → hotfix deploy; all deploys logged.

---

## 7. Monetization Plan (Roblox ecosystem components)

| Component | What | Roblox mechanic |
|---|---|---|
| **Game passes** (one-time) | VIP lounge, +XP boost, extra loadout slot, season pass access | `Passes` — one-time Robux fee ([docs](https://create.roblox.com/docs/production/monetization/passes)) |
| **Developer products** (repeatable) | Key packs, gem packs, battle pass tiers, case opens | `Developer products` — repeatable purchases ([docs](https://create.roblox.com/docs/en-us/get-started/monetization.md)) |
| **Subscriptions** (optional) | Monthly gems + perks | Roblox subscriptions API |
| **Engagement-Based Payouts** | Earn from Premium players' playtime — passive revenue floor | [docs](https://create.roblox.com/docs/production/monetization/engagement-based-payouts) |
| **UGC avatar items** (phase 2) | Sell in-game-branded accessories/clothing on marketplace | UGC Program |
| **Group funds + DevEx** | Payout routing to team; cash out earned Robux | Group payouts, DevEx |

**Fairness rule:** nothing purchasable affects hitboxes or damage. Cosmetics + convenience + progression acceleration only (Rivals keeps weapon tiers cosmetic-ish).

---

## 8. Anti-Cheat & Exploit Resistance

- Server-authoritative everything (§1 design rule).
- Server re-simulates fire: ammo, fire rate, reload state, distance & LOS from server's own position copies.
- Velocity/teleport sanity checks; rubber-banding only on gross violation (keep it forgiving to avoid false bans).
- Idempotent economy grants keyed by match/purchase UUIDs.
- Rate-limit all Remotes per player (token bucket in a shared module).
- Never trust client-reported currency/ownership; profile is server-side only.
- Report + replay-ish telemetry (shot logs) for ban review; consider Roblox's platform anti-cheat signals where available.

---

## 9. Performance Budget (Roblox-specific)

- **StreamingEnabled + instance streaming** for maps; keep per-server part count within budget (target < 30k active parts, use `CollectionService` tagging).
- Collision groups to make raycasts cheap (character vs world vs prop layers).
- Client VFX pooled (tracers/impacts), capped concurrent particles.
- Server targets 30–60 Hz simulation; combat loop O(players) per tick.
- Mobile first-class: UI scaled for touch, lowest-settings preset, ≤ 30 FPS target device class.
- Load test with Roblox's **server + client simulators** (Studio: 100+ bot clients) before launch.

---

## 10. Publishing Checklist (Roblox ecosystem)

- [ ] Roblox **group** created (owns the experience; enables group payouts & shared assets).
- [ ] **Universe** created with places: `Hub/Lobby`, `Match (Duel)`, `Match (Public)`; publish settings per place.
- [ ] Experience **icon/thumbnail/banner** designed (biggest single CTR lever).
- [ ] **Age guidelines** questionnaire completed; content rated appropriately.
- [ ] **Experience Guidelines** compliance review (violence context is fine for shooters; check weapon realism rules).
- [ ] In-experience **purchase UX** passes Roblox commerce review (clear pricing, no dark patterns).
- [ ] Chat filtering on (`TextChatService`), report abuse button, privacy settings.
- [ ] **DataStore + MessagingService** enabled (Studio API access toggle) & tested with API services on.
- [ ] QA test run (private server, multi-device: PC/mobile/console input).
- [ ] Analytics events verified in Creator Hub before launch.
- [ ] Launch plan: soft launch → Discord/community seeding → Roblox Ads if budget allows.
- [ ] Post-launch: season 1 content locked 2 weeks before launch; hotfix pipeline tested.

---

## 11. Team & Milestones

| Role | Count | Notes |
|---|---|---|
| Game designer / lead | 1 | Modes, weapon stats, economy |
| Gameplay scripters | 2–3 | Combat, match loop, queue (Rojo/Luau) |
| UI/UX + client scripter | 1–2 | HUD, menus, monetization surfaces |
| 3D artists | 1–2 | Maps, weapon viewmodels, props (Blender) |
| Animator | 1 (can share) | Moon Animator 2 |
| VFX/sound | 1 (can share) | Particle + audio polish |
| QA / live ops | 1 (part-time) | Test builds, seasons, community |

**Milestones**
1. **M0 (2 wks):** Repo + toolchain (Rojo/Rokit/CI), greybox arena, placeholder movement & hitscan gun — *feel test*.
2. **M1 (6 wks):** Core loop: 1v1 duel with rounds, 10 weapons, hit VFX, profile persistence.
3. **M2 (10 wks):** Modes (team + FFA), queue/matchmaking, keys/economy, cosmetics, monetization prompts.
4. **M3 (14 wks):** Ranked tiers, leaderboards, battle pass, 3 maps, full VFX pass, mobile optimization.
5. **M4 (16 wks):** QA hardening, analytics verification, soft launch → live.

---

## 12. Risks & Mitigations

| Risk | Mitigation |
|---|---|
| Shooting feel is *the* product on Roblox (compare: Arsenal, Bad Business, Phantom Forces — [comparison](https://dungeonpath.com/posts/pillar/roblox-fps-games-compared/)) | Week-1 vertical slice with real gunfeel before any content build |
| Exploits/currency cheating | Server authority + idempotent grants + rate limits (§8) |
| Data loss on crashes | Session-locked profile library + retry/backoff (§5.1) |
| Matchmaking emptiness at low scale | Start with FFA public servers + bots; duels open when queue healthy |
| Scope creep (55 weapons) | Data-driven weapon table; ship 10–15, iterate live |
| Roblox policy changes (payouts changed 2025) | Track Creator Hub changelog; revenue diversified across passes/products/payouts |

---

## 13. Key References

- RIVALS overview — [Roblox Wiki](https://roblox.fandom.com/wiki/Nosniy_Games/RIVALS) · [Rivals Wiki](https://robloxrivals.fandom.com/wiki/Roblox_Rivals_Wiki)
- Rivals gamemodes (mid-join, 250-pt modes) — [Gamemodes wiki](https://robloxrivals.fandom.com/wiki/Gamemodes)
- Rivals weapons taxonomy (Primary/Secondary/Melee/Utility; Standard/Prime/Contraband; 55 weapons) — [Weapons wiki](https://robloxrivals.fandom.com/wiki/Weapons)
- Rivals modes/loadouts/keys/ranks guide — [games.gg](https://games.gg/roblox/guides/roblox-rivals-guide-modes-loadouts-keys-ranks/)
- Rojo & fully-managed Git workflow — [Rojo docs](https://create.roblox.com/docs/projects/rojo) · [fully managed](https://create.roblox.com/docs/projects/rojo/fully-managed) · [partially managed](https://create.roblox.com/docs/projects/rojo/partially-managed)
- Rokit toolchain manager — [github.com/rojo-rbx/rokit](https://github.com/rojo-rbx/rokit)
- Matchmaker API — [docs](https://create.roblox.com/docs/matchmaking) · TeleportService — [docs](https://create.roblox.com/docs/reference/engine/classes/TeleportService)
- Monetization: passes — [docs](https://create.roblox.com/docs/production/monetization/passes) · engagement-based payouts — [docs](https://create.roblox.com/docs/production/monetization/engagement-based-payouts) · Creator Rewards — [docs](https://create.roblox.com/docs/creator-rewards)
- Headless Luau testing pattern — [roblox-rojo-wally-template](https://github.com/takoyakisoft/roblox-rojo-wally-template)