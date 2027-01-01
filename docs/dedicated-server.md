# BroWarz Dedicated Server

> Preferring no listening port at all? **Host WebRTC (no server)** on
> the main menu starts a pure manual-signaling host: the lobby manual
> panel queues a snapshot line plus WebRTC offer lines to copy to the
> guest, whose **Join WebRTC (paste offer)** flow bootstraps from the
> pasted snapshot. No ENet listener is opened in this mode.

Run the game headless as an authoritative relay host that holds no
player seat:

```sh
godot --headless -- --dedicated --port 7777 --players 2
# or the exported Linux binary:
./BroWarz.x86_64 --headless -- --dedicated --port 7777 --players 2
```

- `--port N` — ENet listen port (default 7777, clamped 1–65535).
- `--players N` — auto-start once N humans are connected **and**
  ready (0 = never auto-start; start from a connected client's lobby
  as usual is not possible without a host UI, so prefer N ≥ 2, or
  `--players 1` for a 1-human test with the lobby minimum of 2 seats
  counting the server seat).

Players join from the main menu (**Join**, host address = the
server's IP/hostname, default port). The server stages the match
with `local_team = -1`: it applies and relays every command through
the host pipeline (tick-scheduled per D7), runs any AI teams, and
renders only the headless simulation. Match settings (map, teams,
fog, factions) are picked in the joining clients' lobby by the first
human host seat... note the dedicated process is the ENet host, so
lobby settings are host-owned: the server applies lobby defaults;
clients must use **Ready** and the server auto-starts when the
expected player count is met.
