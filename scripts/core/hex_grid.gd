# scripts/core/hex_grid.gd
class_name HexGrid
extends RefCounted

var size: float = 16.0

func _init(s: float = 16.0) -> void:
	size = s

func world_to_hex(pos: Vector2) -> Vector2i:
	var q := (1.7320508 / 3.0 * pos.x - 1.0 / 3.0 * pos.y) / size
	var r := (2.0 / 3.0 * pos.y) / size
	return _axial_round(q, r)

func hex_to_world(h: Vector2i) -> Vector2:
	var x := size * (1.7320508 * float(h.x) + 0.8660254 * float(h.y))
	var y := size * (1.5 * float(h.y))
	return Vector2(x, y)

func _axial_round(q: float, r: float) -> Vector2i:
	var x := q
	var z := r
	var y := -x - z
	var rx := roundf(x)
	var ry := roundf(y)
	var rz := roundf(z)
	var x_diff := absf(rx - x)
	var y_diff := absf(ry - y)
	var z_diff := absf(rz - z)
	if x_diff > y_diff and x_diff > z_diff:
		rx = -ry - rz
	elif y_diff > z_diff:
		ry = -rx - rz
	else:
		rz = -rx - ry
	return Vector2i(int(rx), int(rz))

func neighbors(h: Vector2i) -> Array[Vector2i]:
	var dirs := [Vector2i(1,0), Vector2i(1,-1), Vector2i(0,-1), Vector2i(-1,0), Vector2i(-1,1), Vector2i(0,1)]
	var res: Array[Vector2i] = []
	for d in dirs:
		res.append(h + d)
	return res

func distance(a: Vector2i, b: Vector2i) -> int:
	var aq := a.x
	var ar := a.y
	var bq := b.x
	var br := b.y
	return int((absi(aq - bq) + absi(aq + ar - bq - br) + absi(ar - br)) * 0.5)

## A* over hex grid. `cost` (optional) prices each step into `nb`
## (e.g. MapData.movement_cost); infinite costs are impassable.
## `heuristic_scale` should be <= the minimum step cost for optimality
## (terrain costs bottom out at 0.8, so live callers pass 0.8).
func hex_path(start: Vector2i, goal: Vector2i, passable: Callable, cost: Callable = Callable(), heuristic_scale: float = 1.0) -> Array[Vector2i]:
	var use_cost := cost.is_valid()
	var open: Array = [start]
	var came_from: Dictionary = {}
	var g_score: Dictionary = {start: 0.0}
	var f_score: Dictionary = {start: float(distance(start, goal)) * heuristic_scale}
	while open.size() > 0:
		# find lowest f
		var current = open[0]
		var best_f = f_score.get(current, 999999)
		for n in open:
			if f_score.get(n, 999999) < best_f:
				best_f = f_score.get(n, 999999)
				current = n
		if current == goal:
			var path: Array[Vector2i] = []
			var cur = current
			while cur != start:
				path.append(cur)
				cur = came_from[cur]
			path.reverse()
			return path
		open.erase(current)
		for nb in neighbors(current):
			if not passable.call(nb):
				continue
			var step_cost := 1.0
			if use_cost:
				step_cost = float(cost.call(nb))
				if is_inf(step_cost) or step_cost < 0.0:
					continue
			var tentative: float = float(g_score.get(current, 999999.0)) + step_cost
			if tentative < float(g_score.get(nb, 999999.0)):
				came_from[nb] = current
				g_score[nb] = tentative
				f_score[nb] = tentative + float(distance(nb, goal)) * heuristic_scale
				if not open.has(nb):
					open.append(nb)
	return []
