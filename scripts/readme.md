# BroWarz Script Inventory

This directory contains every runtime, tool, and verification script in the project. GDScript files are grouped by role; Python files support CI checks and local web serving. The authoritative test suite is GUT under `tests/` (run with `make check`), not the two legacy no-op smoke scripts noted below.

## Autoloads (`scripts/autoload/`)

- `audio_manager.gd` — Plays looping music and SFX, maps logical `menu`/`battle` cues to the selected faction soundtrack (including the four AI-only NPC theme WAVs listed in [`../docs/npc.md`](../docs/npc.md)), resolves SFX aliases, and applies persisted volume/mute settings.
- `game_manager.gd` — Holds global match state (mode, map, teams, factions, AI, alliances, clouds) and allocates network IDs and fortification movement blocks.
- `network_manager.gd` — Secure P2P session manager: lobby handshake, host-authoritative command validation and relay, rate limiting, anti-replay, disconnect grace, host migration, WebRTC transport, and checksums.
- `resource_manager.gd` — Tracks per-player wallets, base/effective resource rates, population caps, and power efficiency; runs economy ticks.
- `scene_manager.gd` — Thin wrapper that delegates scene changes to `SceneTree.change_scene_to_file()`.
- `settings_manager.gd` — Loads/saves `user://settings.cfg` and applies audio, soundtrack, UI scale, colorblind palette, and camera hotkey settings live.

## Core systems (`scripts/core/`)

- `ai.gd` — Difficulty tables and heuristics for income, targeting, army composition, production, and tactical decisions.
- `ai_doctrine.gd` — Per-faction AI doctrine parameter tables (retreat/wave/flank/tech preferences) consumed via `AI.doctrine()`.
- `alliance.gd` — Normalizes team adjacency graphs and handles alliance proposal states, connected sides, merging, and splitting.
- `building_stats.gd` — Resource defining building identity, HP, costs, footprint, produced unit, build time, HQ flag, and radar range.
- `building_visual.gd` — Procedural faction-styled building sprite frames used for building thumbnails.
- `command.gd` — Serialized lockstep command data (type, tick, player, unit IDs, target, build type) with equality support.
- `cover.gd` — Terrain/unit-class attack and defense modifiers plus drifting cloud spawning, stepping, and containment checks.
- `damage.gd` — Damage-type/armor multiplier matrix and helpers for computed, role-adjusted, and effective damage.
- `dedicated_args.gd` — Pure `--dedicated/--port/--players` CLI parsing for the headless server.
- `economy.gd` — Resource keys and wallet helpers for affordability, spending, grants, income accrual, and population caps.
- `emp.gd` — Armor-adjusted EMP disable duration and active-timer state.
- `fort_registry.gd` — Sapper fortification movement-block registry (register/unregister/blocked/nearest-free) over the shared blocks dictionary.
- `faction.gd` — Corporation identities, colors, colorblind/mirror variants, modifiers, and effective unit stats.
- `fog_of_war.gd` — Per-tile explored/visible arrays with radius visibility marking and line-of-sight checks.
- `formation.gd` — Grid offset positions for arranging a group of units.
- `fortification.gd` — Sapper-built structure IDs and pure movement-block/anti-air rules.
- `game_state.gd` — Tick/resource/unit/building snapshots with checksum generation and restoration.
- `hex_grid.gd` — World-to-axial hex conversion, neighbors, distance, and passability-aware hex paths.
- `ice_config.gd` — Pure STUN/TURN URL resolution for WebRTC (lobby-pinned wins, SettingsManager defaults fill in).
- `lobby_state.gd` — Host-authoritative, socket-free lobby membership, settings, ready/start gating, and team assignment.
- `lobby_lifecycle.gd` — Disconnect grace, sweep/expiry, host migration, and snapshot apply/serialize operations over a LobbyState.
- `lobby_staging.gd` — Pure lobby→match derivations (teams, alliances, GameManager staging call) extracted from NetworkManager.
- `manual_signal.gd` — Manual WebRTC signaling line codec (encode/decode) and desc/ice payload caps.
- `lockstep.gd` — Fixed-tick command buffering, input delay, peer readiness, and a deterministic multi-peer soak helper.
- `map_data.gd` — Map resource storing tiles, terrain metadata, HQ spawns, deposits, movement rules, hex connectivity, and validation.
- `map_serializer.gd` — Map conversion to/from dictionaries, JSON files, and `BWM1:` share codes with detailed validation.
- `match_save.gd` — Quicksave unit/building record builders, economy snapshot, wallet normalization, and explored-fog indices (extracted from game.gd).
- `mod_loader.gd` — Validated JSON unit-stat mod overrides from `user://mods/*.json` (see `docs/mods.md`).
- `net_security.gd` — Fail-closed sanitizers/validators for names, addresses, lobby settings, hello payloads, and gameplay commands, plus tokens and log masking.
- `pathfinding.gd` — A* over map tiles with class-aware passability and a tile-distance heuristic.
- `placement.gd` — Building footprint validation for bounds, terrain, occupancy, and naval requirements, plus occupy/free helpers.
- `power.gd` — Production/consumption balance, brownout efficiency, building power deltas, and team summaries.
- `production.gd` — Timed build queue with enqueue, tick, cancel, size, and progress helpers.
- `rate_limiter.gd` — Per-peer token buckets with escalating violation strikes and bans.
- `repair.gd` — Pure repair amount, cost, and eligibility calculations.
- `replay.gd` — Validated command log recording and serialization for later playback.
- `resource_deposit.gd` — Finite harvestable resource node with rate, remaining amount, harvest, and depletion checks.
- `save_game.gd` — Versioned game-state/settings dictionary serialization to and from storage form.
- `score.gd` — Military, economic, and total score formulas.
- `seq_guard.gd` — Per-peer monotonic sequence numbers that reject replayed or reordered commands.
- `settings_store.gd` — Small in-memory key/value settings dictionary with `has`, `remove`, and dict round-trip.
- `sonar_buoy.gd` — Corvette-deployed buoy data, lifetime and cooldown constants, and submerged-contact detection for owner/allies.
- `stealth.gd` — Cloak-break conditions, cloak duration, and active cloak state.
- `strategic.gd` — Nuke fallout radius, orbital laser damage, and fallout-creation checks.
- `tech.gd` — Research tree with prerequisites, unlock state, affordability, and available-node queries.
- `terrain_generator.gd` — Seeded desert, island, and forest `MapData` generator.
- `tutorial.gd` — Pure guided-tutorial step catalog and flag-based progress evaluation (select → train → build → attack-move).
- `unit_registry.gd` — Default unit/building stats and queries for transport, worker, builder, producer, scout and sonar capabilities.
- `unit_stats.gd` — Resource defining unit identity, HP, speed, armor/damage, range, sight, costs, class, stealth, and build ability.
- `ai_production.gd` — AI counter-pick production, next-building selection and tech-node choice extracted from ai.gd.
- `terrain_image.gd` — Terrain base colors and detailed terrain-map rasterization extracted from unit_visual.gd.
- `unit_visual.gd` — Procedural faction-styled sprite frames, texture caching, LOD, and spatial-grid helpers.
- `unit_visual_detail.gd` — Per-unit-id detailed sprite painter (match-based) extracted from UnitVisual.
- `version_info.gd` — Thin accessor for application version and commit SHA from `ProjectSettings`/`build_info.json`.
- `vision.gd` — Sight, stealth detection, sonar, fog-state, and shared allied-vision checks.
- `voice_bark.gd` — Deterministic robotic voice-bark catalog, per-weapon SFX resolver, cooldown throttling, and accessible subtitle formatter.
- `wildlife.gd` — Ambient deer/dolphin/squid/bird spawning, wandering, fleeing, damage, and per-step movement.

## Gameplay scenes (`scripts/game/`)

- `building.gd` — StaticBody2D building with HP, production queue and rally flags, turret targeting/firing, damage, destruction, and queue drawing.
- `game.gd` — Main match scene orchestrating map/camera/HUD/input, units/buildings, economy, research, AI, networking, fog, replay, save/load, and victory.
- `economy_service.gd` — Extractor/farm bonuses, team power summaries, deposit harvesting, and the power-efficiency tick (extracted from game.gd).
- `game_loop.gd` — Per-frame match loop extracted from game.gd _process (cooldowns, fog refresh, wildlife, pending nukes, live replay, checksum broadcast, economy/AI ticks, eel hazard, camera pan).
- `command_service.gd` — Command dispatch, replay recording/decoding and the per-type handlers (embark, sonar, capture, demolish, diplomacy, rally/cancel, chat, surrender) extracted from game.gd.
- `production_service.gd` — Unit training, construction placement, builder eligibility and research extracted from game.gd.
- `strategic_service.gd` — Orbital laser/nuke launch, cooldowns, detonation and AOE damage extracted from game.gd.
- `hud_builder.gd` — HUD construction extracted from game.gd (command bar, full palette, pause/victory panels, minimap/inspector/chat wiring) operating on the game via duck-typed references.
- `lobby_rpc.gd` — Peer lifecycle, host migration/reconnect, and per-frame watchdogs extracted from NetworkManager (thin signal stubs remain on the autoload).
- `match_start.gd` — Match-start sequencing (lobby staging, WebRTC readiness gate, match entry, pure-manual finish) extracted from NetworkManager.
- `rtc_transport.gd` — WebRTC peer lifecycle (create/poll/promote/discard) and SDP/ICE routing extracted from NetworkManager; RPC stubs stay on the autoload.
- `spawn_service.gd` — Match setup extracted from game.gd: economy init, starting bases, HQ tile resolution, entity spawns, placement search, deposit claiming.
- `map_editor.gd` — Node2D editor for painting terrain, HQ spawns, and deposits, with validation, save/load/share-code, and test-play workflows.
- `map_editor_ui.gd` — Editor UI construction (top bar, tool rail, inspector pane, dialogs) extracted from map_editor.gd.
- `map_editor_files.gd` — Editor file workflows (save/load dialogs, share codes, discard guards, test play) extracted from map_editor.gd.
- `match_renderer.gd`, `match_end_service.gd`, `terrain_setup.gd`, `team_queries.gd`, `lockstep_service.gd`, `scene_lifecycle.gd` — _draw rendering, win/stats resolution, terrain setup, team/spatial queries, lockstep checksums and _ready/_exit_tree lifecycle extracted from game.gd (which is now under lint limits with no exemption).
- `match_loader.gd` — Quicksave/load orchestration (save assembly, validation, snapshot replay, transient reset, saved-map install, deposit spawning) extracted from game.gd.
- `unit.gd` — CharacterBody2D unit handling hex movement/orders, combat, animation, transports, cloaking, EMP, repair, and building capture.
- `vfx_layer.gd` — Pooled hit-spark/smoke particles, weapon tracers, and explosion VFX state (extracted from game.gd; game aliases its arrays).
- `vision_service.gd` — Per-team knowledge fogs, building vision, radar support, and fog-gated visibility queries (extracted from game.gd).

## UI (`scripts/ui/`)

- `building_inspector.gd` — Dedicated bottom-left inspector panel for selected friendly buildings showing icon, HP, power, radar sweep, rally, live queue progress, unit training buttons, cancel, and demolish.
- `chat_panel.gd` — Match Chat & Comms drawer (log, input, All/Team scope toggle, surrender button) emitting signals the game routes through the host pipeline.
- `diplomacy_dialog.gd` — Views alliance state and sends host-authorized propose/cancel/accept/decline/break commands.
- `lobby.gd` — P2P lobby UI showing players/settings and routing ready, start, settings, and leave actions through `NetworkManager`.
- `lockstep_dialog.gd` — Live runtime UI hook for running multi-peer `Lockstep.run_soak_simulation()` checks and displaying P2P match checksum/desync status.
- `main_menu.gd` — Skirmish/spectator/host/join/editor entry plus map, difficulty, faction, soundtrack, and tool selection.
- `minimap.gd` — Top-center tactical minimap rendering terrain and fog-aware blips while emitting camera-jump, move-order, and ping signals.
- `replay_viewer.gd` — Loads a saved replay and scrubs/plays its validated command stream with readable command descriptions.
- `research_dialog.gd` — Research-tree picker showing prerequisites, unlock state, and affordability; emits `research_selected`.
- `settings_dialog.gd` — In-game settings dialog applying volume, soundtrack, mute, voice-bark subtitles, camera, UI-scale, and colorblind changes live.
- `unit_inspector.gd` — Bottom-right selected-unit inspector showing portrait, HP and combat stats plus Hold/Stop/Patrol/Guard stance buttons.

## Tooling (`scripts/tools/`, `scripts/testing/`, and root scripts)

- `tools/generate_audio.gd` — Deterministic headless generator for the ten music loops (menu, battle, four corporation soundtracks, and four AI-only NPC theme WAVs in `assets/music/`) and 24 procedural SFX/voice-bark WAVs in `assets/sfx/`.
- `tools/generate_map_thumbnails.gd` — Headless renderer for desert, islands, and forest terrain thumbnails.
- `tools/generate_thumbnails.gd` — Headless renderer for four faction thumbnails per registered unit into `docs/thumbnails`, the 12 AI-only unique-unit thumbnails with native `_f4`–`_f7` suffixes, and per-building thumbnails into `docs/thumbnails/buildings`.
- `run_tests.gd` — Legacy no-op SceneTree smoke script; GUT is the real test runner.
- `run_tests.sh` — Legacy no-op shell smoke script kept for the `test-scripts` target.
- `testing/gut_orphan_guard.gd` — GUT post-run hook that fails the test command when orphaned nodes remain.
- `check_bg.py` — CI helper verifying faction banner PNGs keep an anti-aliased alpha background.
- `check_coverage.py` — CI helper failing when a `scripts/core` module lacks a GUT unit-test reference.
- `check_deadcode.py` — CI helper scanning for duplicate `class_name`s and unreferenced GDScript files.
- `check_fuzz_coverage.py` — CI helper verifying high-risk core modules are referenced by fuzz tests.
- `serve_web.py` — Local HTTP-server wrapper for `build/web` with COOP/COEP headers for WebAssembly threading.
