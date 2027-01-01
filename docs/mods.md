# BroWarz Mods

Drop JSON files into `user://mods/` (the game's per-user data folder,
e.g. `~/.local/share/godot/app_userdata/BroWarz/mods/` on Linux) and
restart the game. Files load in filename order (max 32 files, 256 KiB
each); malformed files are skipped with no crash.

## Format

Each file is one JSON object with a `units` object mapping unit ids to
stat overrides:

```json
{
  "units": {
    "riflebot": { "hp": 150, "base_damage": 20, "cost_iron": 40 },
    "mbt": { "speed": 130.0, "range": 280 }
  }
}
```

Allowed fields (values are clamped to safe ranges):

| Field | Aliases | Range |
|---|---|---|
| `hp` | — | 1 – 100000 |
| `base_damage` | `damage` | 0 – 10000 |
| `range_px` | `range` | 10 – 2000 |
| `sight` | — | 0 – 4000 |
| `speed` | — | 1 – 1000 |
| `build_time` | — | 0.1 – 120 |
| `cost_oil`, `cost_iron`, `cost_geo`, `cost_food` | — | 0 – 100000 |

Unknown unit ids are skipped; unknown fields are ignored. Mods apply
to the shared registry at boot, so they affect skirmish, co-op,
spectator and campaign matches on this machine. Multiplayer peers
must run compatible mods themselves (the host pipeline validates
commands, not balance). The main menu version line shows how many
units were modded when mods are active.
