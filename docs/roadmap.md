# BroWarz — Roadmap

This project is released under the [Unlicense](https://unlicense.org).

## Status

**v0.2.1** is the latest release: the deferred-resolution pass (D1–D11 below) shipped on top of v0.2.0 — code-quality quick wins with enforced GDScript lint, map-editor completion, cost-aware pathing, unit separation, timed construction, per-turn fog caching, tick-scheduled network commands, manual WebRTC signaling, campaign mode, a JSON mod loader, and a headless dedicated server. **v0.2.0**: all ten post-v0.1.4 gap-analysis steps below are shipped (local-team selection + networked rally/cancel/ping, economy integrity, tier/strategic integrity with the AI advanced-builder chain, targeted attack + remappable attack-move, shift-queued orders + multi-point patrol, building footprint lifecycle, combat integrity, strong tick-tagged checksum + seeded RNG, save fidelity + atomic writes, and tutorial/Unit Inspector/tooltips). **v0.1.4** shipped the graphics performance & quality overhaul, Map Editor UX Phases 2–4, combined-arms formations, patrol/guard orders, nuclear early-warning window, in-match chat/surrender, dropped-peer AI takeover, WebRTC ICE configuration, live in-scene replays & victory telemetry, and full command/build hotkey remapping.

Verification gates are `make check` / `make ci` (GUT suite, post-run orphan guard, layout/deadcode checks, 100% Python coverage, asset checks, `markdownlint`, and workflow lint via `actionlint` when installed), headless Godot LSP audit (`0 errors, 0 warnings`), and headless Godot import. Web export is a separate `make build-web` gate.

## Verified milestones (checklist retired)

- **v0.1.0 foundation:** secure P2P/lobby/lockstep with a deterministic 4-peer soak harness, 128×128 hex maps with per-terrain modifiers and drifting clouds, the combined-arms roster and tiered factories, plus ambient wildlife, sapper fortifications, texture caching and spatial-hash LOD.
- **v0.1.1 co-op, spectator and diplomacy:** host-pinned two-player co-op vs AI, view-only AI-vs-AI spectator mode, per-team AI/faction context, save/load parity with corrupt-context rejection, host-authoritative diplomacy documentation, and a secure host pipeline for all human gameplay commands (not just AI and diplomacy).
- **v0.1.2 menu and map polish:** grouped two-column main menu, full-viewport camo with readability scrim, and a single camera clamp path shared by spawning, panning, zooming, minimap jumps and viewport resizes.
- **v0.1.3 NPC factions, tactics, inspector, lockstep & audio:** HQ-only opening with scout escort, corvette sonar buoys and powered radar sweeps, top-center minimap, four AI-only NPC factions (Vesper Ascendancy, Thalassa Dominion, Gravebound Legion, Lumen Cabal) with 12 native units/banners/themes, overhauled combined-arms AI tactics, dedicated Building Inspector panel, live Lockstep Soak & P2P checksum sync, and 24 procedural per-weapon SFX & robotic voice-bark clips with toggleable subtitles.

## Post-v0.1.3 Gap Analysis & v0.1.4 Shipped Improvements

### Graphics & Rendering

- [x] **High-resolution `PackedByteArray` terrain synthesis (`UnitVisual.build_terrain_map_image`):** Upgraded battlefield terrain rendering to `8×8` sub-tile detail (`1024×1024` on High quality) written directly via `PackedByteArray` with shoreline foam/depth gradients, directional NW-lit mountain/hill shading, connected road lane markings, bridge girders, urban rooftops/windows, swamp bog pools, desert dune ripples, and cracked wasteland fissures.
- [x] **Batched GPU canopy `MultiMeshInstance2D` foliage (`game.gd` + `UnitVisual.get_canopy_texture`):** Replaced flat untextured tree quads and hundreds of per-frame `_draw()` shrub circles with a single textured GPU `MultiMeshInstance2D` rendering lush, shaded circular tree and shrub canopies.
- [x] **Fast throttled linear Fog of War & minimap (`game.gd`, `minimap.gd`, `UnitVisual.fog_rgba_bytes`):** Replaced per-frame 16,384-pixel GDScript `set_pixel()` loops with reusable `PackedByteArray` uploads throttled to 10 Hz, enabled smooth linear GPU filtering (`TEXTURE_FILTER_LINEAR`) for atmospheric fog transitions, throttled minimap redraws to 15 Hz, and fixed undetected cloaked/submerged unit blip leaks on the minimap.
- [x] **Camera viewport frustum culling & VFX caps (`game.gd`, `UnitVisual.camera_world_rect`):** Culled off-screen deposits, blast craters, sonar buoys, wildlife, tracers, VFX, and clouds in `_draw()`, and enforced per-quality caps on live tracers and VFX.
- [x] **Dirty-tracked unit & building rendering (`unit.gd`, `building.gd`):** Eliminated redundant per-tick texture lookups, string allocations, and idle `queue_redraw()` calls for stationary units and idle structures.
- [x] **Battlefield visual polish & graphics settings (`unit.gd`, `building.gd`, `game.gd`, `SettingsManager`, `SettingsDialog`):** Added altitude-offset drop shadows for aerial craft and grounded contact shadows for ground/naval units and buildings, dual-core glowing tracers, layered blast craters, distinct iconic resource node visuals, dynamic green/amber/red health bars, and persisted **Graphics Quality** (`Low` / `Medium` / `High`) and **Reduced Motion** controls in Settings.
- [x] **GPU-instanced unit batching at far zoom (`game.gd:unit_lod_multimesh`, `unit.gd`, `UnitVisual.get_unit_lod_texture`):** Zoomed-out (`zoom < 0.65`) or massive (`300+` unit) battles automatically switch unit rendering to a single textured `MultiMeshInstance2D` of directional faction-tinted tactical badges while preserving fog visibility and selection rings.
- [x] **Subtle animated water & weather shaders (`game.gd:terrain_shader_mat`, `UnitVisual.water_shimmer_shader_code`):** Attached a lightweight Compatibility/WebGL2-safe `CanvasItem` terrain shader with animated water shimmer and subtle atmospheric weather tinting gated by `graphics_quality` and `reduced_motion`.
- [x] **Pooled hit-spark & smoke particle layer (`game.gd:particle_pool`):** Added a fixed 160-slot preallocated particle ring buffer with zero per-frame allocations for weapon impact sparks, explosion embers, and rising smoke on damaged vehicles and buildings (`< 50%` HP).
- [x] **Automated 500-unit performance benchmark test (`tests/unit/test_unit_visual.gd`):** Added a headless GUT timing/budget regression test exercising 500-unit spatial-hash queries, 128×128 `FogOfWar` buffer updates, and 64×64 terrain image synthesis.

### Map Editor UX (Phases 2–4 of [`map_editor_ui_plan.md`](map_editor_ui_plan.md))

- [x] **Three-pane `HSplitContainer` workspace (`scripts/game/map_editor.gd`):** Split the editor into a compact top action bar, left scrollable Tool Rail (Terrain Brush, Flood Fill, HQ/Deposit/Erase markers, Brush 1–4 slider, Mirror-X/Mirror-Y symmetry, Grid Overlay, Zoom controls), transparent click-through center zoomable canvas (`0.45×`–`2.0×`), and right Inspector pane.
- [x] **Safer file workflows (`scripts/game/map_editor.gd`, `SettingsManager`):** Added native `FileDialog` (`Save As…` / `Browse…` filtered to `*.bwm`), unsaved-changes dirty indicator (`*`), `ConfirmationDialog` guards for discarding unsaved edits (`New`) or overwriting files, and a persisted **Recent Maps** picker.
- [x] **Persistent validation checklist & undo/redo (`scripts/game/map_editor.gd`):** Added a live `ValidationPanel` checklist (dimensions, land tiles, spawns, hex path connectivity, deposit balance) and a 30-step `Ctrl+Z` / `Ctrl+Shift+Z` (`Ctrl+Y`) terrain and marker undo/redo history stack.

### Gameplay, Commands & Formations

- [x] **Patrol & guard commands (`unit.gd`, `game.gd`, `command.gd`, `net_security.gd`):** Wired multi-point `patrol` loops (`Y`) and 240 px leashed `guard` stance (`J`) through the host-authoritative command pipeline and HUD.
- [x] **Combined-arms tactical formations (`scripts/core/formation.gd`, `game.gd`):** Extended `Formation` with `tactical_offsets()` supporting **Grid**, **Wedge**, **Line**, and **Echelon** templates (`Q` cycle) that orient along move headings and place vanguard/armor forward, anti-air/infantry on flanks, and standoff artillery/workers in the rear.
- [x] **Nuclear launch early-warning window (`scripts/core/strategic.gd`, `game.gd`, `minimap.gd`):** Added a `5.0 s` launch-to-impact flight timer (`Strategic.NUKE_WARNING_SECONDS`) with HUD warning alert, pulsing battlefield countdown reticle, and flashing minimap warning ring so defenders can scatter forces before impact.

### Multiplayer, Replays & Accessibility

- [x] **In-match team chat & surrender vote (`game.gd`, `net_security.gd`, `command.gd`):** Added a host-relayed toggleable Chat & Comms drawer (`Enter`) with `All` / `Team` scopes and a team surrender-vote command that cleanly concedes matches when teammates agree.
- [x] **Dropped-peer AI takeover (`lobby_state.gd`, `network_manager.gd`, `game_manager.gd`, `game.gd`):** Upgraded `LobbyState.sweep_detailed()` and `NetworkManager._host_watchdog()` so teams left with zero human players after the 30 s disconnect grace window are automatically handed over to the skirmish AI (`peer_ai_takeover` signal + HUD/chat notification).
- [x] **WebRTC ICE/signaling configuration UI (`lobby.gd`, `network_manager.gd`, `net_security.gd`, `settings_dialog.gd`):** Added fail-closed `stun:`/`turn:`/`turns:` URL validation (`NetSecurity.is_valid_ice_url`), wired `iceServers` initialization into `WebRTCPeerConnection`, and exposed host-editable STUN/TURN & signaling diagnostics in the multiplayer lobby and Settings dialog.
- [x] **Live in-scene replay playback & victory telemetry (`replay_viewer.gd`, `game.gd`):** Added playback speed multipliers (`0.5×`–`4×`), timeline scrub slider, and **Play Live in Match** command injection into `game.tscn`, plus per-team telemetry breakdown (units trained/lost, buildings built/lost, damage dealt, resources harvested) on the post-match Victory/Defeat panel.
- [x] **Full command & build hotkey remapping (`settings_manager.gd`, `settings_dialog.gd`, `game.gd`):** Extended key remapping beyond the four camera pan keys to cover 19 unit command, formation, strategic weapon, and build hotkeys persisted in `user://settings.cfg`.

## Post-v0.1.4 Gap Analysis & v0.2.0 Planned Improvements (10 steps)

Deep audit of v0.1.4 (gameplay, architecture, net/AI/perf) found the game feature-rich but with correctness holes the existing 327-test suite does not cover (tests call internal functions directly, so input/host-pipeline paths were never exercised). The ten steps below are ordered so each is independently committable and keeps `make check` green: one commit per step, roadmap checkbox flipped in the same commit.

### Multiplayer & command pipeline

- [x] **1. Local-team selection + networked rally/cancel/ping (`game.gd`, `command.gd`, `net_security.gd`):** Selection, double-click select-all-of-type, box select, and the rally gate hardcode `team == 0` (`game.gd:1341,1363,1365,1378,1384`), so P2P teams 1–3 cannot select anything (co-op masks it: both humans are team 0). Replace with `GameManager.local_team`. Rally (`game.gd:1342`), queue cancel (`:1913`), and minimap ping (`:1310-1312`, `:963`) mutate local state directly and bypass the host pipeline, desyncing peers and replays. Append `RALLY`, `CANCEL_QUEUE`, `PING` to `Command.Type` (end only — preserves replay numbering), add sanitize branches in `NetSecurity` (building resolved host-side by footprint-aware lookup, index/coords clamped), and record them in replay like every other command.
- [x] **2. Economy integrity — refunds, population cap, extractor bonus (`production.gd`, `game.gd`, `unit_stats.gd`, `economy.gd`):** Training spends immediately but queue items store no cost (`production.gd:11`), so cancel refunds nothing (design §11 promises refunds). Store cost in the queue item (optional key; old saves fall back to registry lookup) and refund queued 100% / in-progress proportionally. The pop cap is display-only (`game.gd:4088`): add `UnitStats.pop_cost`, enforce `alive + queued < cap` in training, and recompute caps from building counts instead of incremental drift. Extractor flat bonuses (`game.gd:1958`) pay any nearby deposit type forever, even after depletion, stacking per extractor; restrict to the matched deposit's single resource and revoke on depletion (the +8 test in `test_roadmap_wiring.gd:330` must keep passing for the live case).

### Production, tiers & strategic weapons

- [x] **3. Tier integrity + AI builder chain + strategic-building gates (`unit_registry.gd`, `ai.gd`, `game.gd`):** Legacy aliases (`factory`, `shipyard`, `aeries_1`) are producers for apex units (`unit_registry.gd:115-128`), making the tier chain optional; `silo`/`orbital_uplink` are buildable but never required — laser/nuke check only the `strategic_uplinks` tech. Meanwhile the AI can never satisfy tier-3 construction: `AI.select_next_building` returns only legacy ids and `adv_engineerbot` appears nowhere in `ai.gd`/`game.gd`. Strip apex alias producers (aliases keep their documented tier-1/2 outputs), teach the AI to build `mech_factory_2` → train `adv_engineerbot` → build canonical tier-2/3 buildings, gate laser on a live `orbital_uplink` and nuke on a live `silo` (or ballistic sub) for humans and AI alike, and drive AI production affordability from `UnitRegistry` costs instead of the drifted magic numbers in `AI.choose_production_unit` (e.g. AI `aa_vehicle` geo/food `75/140` vs registry `20/20`; fallback must stop returning unaffordable `riflebot` unconditionally).

### Orders & input

- [x] **4. Targeted attack + remappable attack-move (`game.gd`, `unit.gd`, `settings_manager.gd`, `net_security.gd`):** `Command.Type.ATTACK` exists but no player input ever sends it — RMB on an enemy issues a ground formation move, and `Unit.focus_target` is only ever cleared. Resolve RMB clicks against visible enemies first and send a sanitized `attack` command that sets `focus_target`. Attack-move is hardcoded to `KEY_A` (`game.gd:961,1344`), which is also the default camera-left key; move it to a remappable `cmd_attack_move` hotkey. `stop_command` must also clear `hold_position` (Stop-after-Hold currently stays Hold).
- [x] **5. Shift-queued orders + multi-point patrol (`unit.gd`, `game.gd`, `net_security.gd`):** `Unit.move_to` always replaces orders; design §14 promises multi-point patrols but `patrol_to` builds exactly `[current, destination]`. Add an `order_queue` on units (append on Shift-move/attack-move/patrol, popped at path completion before the patrol branch), thread a clamped `queue` flag through sanitize/`apply_command`, and keep target-mode pending while Shift is held (Shift-click selection uses the same modifier — document the split).

### Buildings & combat rules

- [x] **6. Building footprint lifecycle (`game.gd`, `placement.gd`):** `Placement.free_footprint` is never called, so destroyed/demolished buildings block their tiles forever; starting-base and quickload occupancy compute origin from the footprint *center*, shifting occupancy by `footprint/2` (`game.gd:1095,3047` vs spawn `:2265`). One `_building_origin()` helper used at all sites, footprint freed in `on_building_destroyed`. (Full timed construction phase remains deferred — see below.)
- [x] **7. Combat integrity (`unit_stats.gd`, `unit_registry.gd`, `unit.gd`, `building.gd`, `game.gd`):** Every unit fires on a universal 0.8 s cooldown (`unit.gd:26`) — artillery/snipers fire like rifles. Add per-unit `cooldown` to `UnitStats` (default preserves current behaviour) with role-appropriate values (artillery/siege slowest, scouts fastest). Kinetic-vs-submerged immunity (0.0× matrix) is defeated by the damage floor of 1 in `take_damage` (`unit.gd:799`, `building.gd:194`) and turrets bypass the matrix with hardcoded damage (`building.gd:156`): early-return on non-positive damage and route turret hits through `Damage`. Repair auto-behaviour runs only for `sapperbot` (`unit.gd:374`) despite engineer/medic/adv bots being documented repairers — broaden via `UnitRegistry.is_worker_unit` with per-role rates. Cap orbital-laser damage scaling (`game.gd:2401`) so hoarded geothermal cannot scale unboundedly.

### Determinism & saves

- [x] **8. Strong checksum + seeded sim RNG (`game_state.gd`, `game.gd`, `network_manager.gd`):** `GameState.checksum` is a commutative sum that ignores resource keys, positions, teams, `net_id`, and cooldowns — swapping oil↔iron or moving every unit is invisible; broadcasts carry no tick and receivers compare against *current* local state, guaranteeing false desyncs. Hash canonically (sorted by `net_id`, include team/faction/type, quantized position, HP, per-key resources, building queues/cooldowns), tag broadcasts with tick and compare equal-tick hashes, and add mutation-sensitivity tests (move a unit, swap resources, change type). Replace sim-path global RNG (hovercraft eel `randf()` per frame `game.gd:3178`, spawn offsets `building.gd:179`) with seeded/deterministic streams so identical inputs stay identical.
- [x] **9. Save fidelity + atomic writes + `net_id` safety (`game.gd`, `save_game.gd`):** Quicksave stores only id/team/pos/hp/faction/net_id per unit — orders, patrol/guard/hold, EMP/cloak, cargo, creation cooldowns, pending nukes, AI memory, and explored fog are silently lost; loaded ids can collide with future spawns because the counter is never advanced past `max(saved)`. Persist orders/stance (and explored fog) as optional, backward-compatible fields, advance the id counter on load, and write saves/replays/maps via temp-file + rename instead of truncating in place. Roundtrip tests must cover a patrolling/guarding unit and a corrupt/truncated file.

### Onboarding & information

- [x] **10. Tutorial + unit inspector + tooltips (`tutorial.gd` new core module, `game.gd`, `main_menu.gd`, `building_inspector.gd`):** There is no onboarding: menu buttons start a match immediately and the only guidance is a one-line help label; palette/inspector buttons are name-only and there is no selected-unit inspector. Add pure step data in `scripts/core/tutorial.gd` driven from existing signals (select → train → build extractor → attack-move) behind a menu entry + `GameManager.tutorial_mode`, a `UnitInspector` mirroring `BuildingInspector` (portrait, HP/damage/range, stance buttons reusing hold/stop/patrol/guard commands), cost/hotkey `tooltip_text` on palette and inspector buttons, and surface the unused `Faction.pros_cons()` on the main menu beside the corp cyclers.

## Deferred items — resolution pass (v0.2.1)

Each deferred item below gets an independently committable step keeping `make check` green.

- [x] **D1. Code-quality quick wins:** dead `_terrain_color` copies deleted (thumbnail tool now uses canonical `UnitVisual.terrain_base_color`), dead `_enemy_teams` deleted, `stop_live_replay()` actually called on reset, `_cli_kick` wired to a host lobby Kick button (`NetworkManager.kick_player`), dead `bw_util.py` removed, camera math extracted to `CameraBounds`, production `gdlint` errors fixed (constant naming, elif-return, max-returns refactors), `gdtoolkit` added to requirements + venv resolution in Makefile, `demo` dropped from lint targets, test preloads hoisted to consts — `gdlint scripts tests` now passes and runs in CI (structural `max-file-lines`/`max-public-methods` disabled in `gdlintrc` for the legacy god-objects being split incrementally).
- [x] **D2. Map editor completion:** size selection on New, clamped camera pan (via CameraBounds), dirty-confirm on Main-Menu exit and test-play, no-op undo suppression (flood fill / fill-all / marker placement), both-axis mirror HQ pairing (per-corner team mapping), dedicated editor tests.
- [x] **D3. Cost-aware live pathing:** `HexGrid.hex_path` gains an optional terrain-cost callable fed by `MapData.movement_cost`; unreachable goals no longer beeline through impassable terrain.
- [x] **D4. Unit separation:** soft push-apart from spatial neighbours while moving.
- [x] **D5. Timed construction phase:** buildings placed via commands construct over `BuildingStats.build_time` (opt-in at placement; starters/quickload/tests spawn completed), gated out of production/power/bonuses/research/strategic/vision until complete, persisted in saves.
- [x] **D6. Fog/LOS performance:** per-turn team-fog caching shared across the AI-turn visibility callers.
- [x] **D7. Tick-scheduled network commands:** host stamps `exec_tick = host tick + input delay`; every peer applies commands from a pending queue drained in `_process` (SP unchanged), with the sanitizer preserving the stamp.
- [x] **D8. WebRTC manual signaling:** `webrtc_manual` transport with copy/paste SDP/ICE exchange over the lobby UI (2-peer mesh), reusing the existing poll/promote/fallback path.
- [x] **D9. Campaign mode:** 3-mission campaign (core module + menu entry + Next Mission flow + persisted progress).
- [x] **D10. Mod loader:** validated JSON unit-stat overrides from `user://mods/*.json` applied at boot.
- [x] **E1. Determinism completion:** multiplayer pause is UI-only (never freezes the local sim), client tick origin aligns to the host begin-match moment (`tick_offset` applied at attach), and Settings/Research dialogs process while paused.
- [x] **E2. God-file extraction:** chat panel extracted to `scripts/ui/chat_panel.gd`, `_draw` split into section helpers, dedicated `test_network_manager.gd` unit coverage.
- [x] **E3. Lint ratchet:** per-file structural-rule ignores for legacy god-objects so `max-file-lines`/`max-public-methods` re-enable for all other files.
- [x] **E4. Pure manual WebRTC bootstrap:** snapshot-carrying manual offer/answer exchange that promotes to WebRTC without any ENet connection.

- [x] **F1. De-exempt unit_visual/ai:** detailed-unit painter extracted to `UnitVisualDetail` and doctrine tables to `AiDoctrine`; both files back under lint limits with exemptions removed.
- [x] **F2. game.gd subsystem extractions:** VFX/particle layer, save-record helpers, and pure AI-turn computations extracted; HUD builder extraction.
- [x] **F11. network_manager public-API diet:** parse/ICE/diagnostics/pure-flag/dedicated/expired-peer helpers moved to cores (27→20 publics; methods exemption dropped, file-lines exemption remains).
- [x] **F15. EconomyService extraction:** extractor/farm bonuses, power summaries, harvesting and power tick move out of game.gd (3887→3410 lines across F13–F15).
- [x] **F14. MatchLoader extraction:** quicksave/quickload orchestration, transient reset, saved-map install and deposit spawning move out of game.gd (3887→3518 lines).
- [x] **F13. SpawnService extraction:** economy init, starting bases, HQ resolution and entity spawns move out of game.gd (4162→3887 lines).
- [x] **F17. MatchStart extraction:** match-start sequencing moves out of NetworkManager (1131→1072 lines).
- [x] **F18. LobbyRpc extraction:** peer lifecycle/watchdogs/reconnect move out of NetworkManager (1414→925 lines across F4/F11/F16–F18); NetworkManager loses its last exemption — only game.gd remains exempt.
- [x] **F22. GameLoop extraction:** _process body plus fog/wildlife/spatial-grid/LOD/pending-nuke/live-replay/eel steppers move out of game.gd (3410→2697 lines across F15–F22).
- [x] **F23. StrategicService extraction:** orbital laser/nuke launch, cooldowns, detonation and AOE damage move out of game.gd.
- [x] **F24. ProductionService extraction:** training, timed construction placement, builder eligibility and research move out of game.gd.
- [x] **F25. Command handler extraction:** embark/disembark, sonar deployment, capture, demolish, diplomacy, rally/cancel-queue, chat and surrender handlers move into CommandService (game.gd 2218→2008 lines).
- [x] **F35. De-exempt game.gd:** SceneLifecycle/MatchRenderer/MatchEndService/TerrainSetup/TeamQueries/LockstepService extractions plus HUD refresh & dialog callbacks in HudBuilder (F26–F34) bring game.gd to 961 lines; eight internal-only publics privatized (spawn_particle, refresh_graphics_quality, toggle_chat_panel, enqueue_scheduled_command, record_state_hash, compute_match_checksum, toggle_pause, resume_game) leaving exactly 20 publics — exemption dropped, no file is exempt any more.
- [x] **F12. VisionService extraction:** per-team fogs, building vision, radar support and visibility queries move out of game.gd (4319→4162 lines).
- [x] **F10. De-exempt game_manager + unit:** fortification registry extracted to `FortRegistry` (GameManager 21→17 publics) and `trigger_eels` inlined (unit 21→20 publics); both lose exemptions.
- [x] **F3. map_editor UI builder extraction** to drop its exemption.
- [x] **F4. network_manager RTC/manual-signal extraction** to shrink the autoload.
- [x] **F6. Test-suite splits:** test_roadmap_wiring (64 tests) split into 4 files and test_skirmish_flow (31) into 2, each ≤16 tests and <1000 lines; both suites lose their exemptions.
- [x] **F5. lobby_state lifecycle extraction:** grace/sweep/migration/snapshot operations moved to `LobbyLifecycle`; LobbyState drops to 17 public methods and loses its exemption.

- [x] **D11. Dedicated server:** `--dedicated --port N` headless host that lobbies, auto-starts, and relays without holding a player seat.

## Deferred / future ideas

- Nothing remains deferred: campaign, mod loader, dedicated server, lockstep scheduling, WebRTC manual signaling, construction, separation, cost-aware pathing, fog performance, map-editor completion, and code-quality quick wins are all tracked in the resolution pass above.
