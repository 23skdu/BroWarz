# scripts/core/lobby_staging.gd
class_name LobbyStaging
extends RefCounted

## Pure lobby→match staging derivations extracted from NetworkManager:
## which teams play, which alliances hold, and the GameManager staging
## call. Operates on a LobbyState (duck-typed) plus explicit ids.

static func net_alliances(lobby) -> Dictionary:
	if lobby.is_coop():
		return {}  # human side vs one AI; no in-match diplomacy
	if clampi(int(lobby.setting("alliance_mode", 0)), 0, 1) == 0:
		return {}
	if clampi(int(lobby.setting("num_teams", 2)), 2, 4) <= 2:
		return {}
	return {0: [0, 2], 1: [1, 3]}

## `exclude_pid` (>0) skips one seat — the dedicated server's own.
static func net_teams(lobby, exclude_pid: int = -1) -> Array:
	var teams: Array = []
	if lobby.is_coop():
		# The AI seat has no lobby player but must exist for victory scoring.
		return [0, 1]
	for pid in lobby.connected_ids():
		if exclude_pid > 0 and int(pid) == exclude_pid:
			continue
		var t: int = lobby.team_of(pid)
		if not teams.has(t):
			teams.append(t)
	teams.sort()
	return teams

static func stage_match_settings(lobby, local_team_value: int, exclude_pid: int = -1) -> void:
	var coop: bool = lobby.is_coop()
	var ai_teams: Array = [1] if coop else []
	var team_factions: Dictionary = {}
	var team_difficulties: Dictionary = {}
	if coop:
		team_factions = {
			0: int(lobby.setting("human_faction", 0)),
			1: int(lobby.setting("ai_faction", 1)),
		}
		team_difficulties = {1: int(lobby.setting("ai_difficulty", 1))}
	GameManager.stage_net_match(
		int(lobby.setting("map_type", 2)),
		int(lobby.setting("seed", 1337)),
		bool(lobby.setting("fog_of_war", true)),
		str(lobby.setting("transport", "enet")),
		net_teams(lobby, exclude_pid),
		local_team_value,
		net_alliances(lobby),
		coop,
		ai_teams,
		team_factions,
		team_difficulties,
	)
