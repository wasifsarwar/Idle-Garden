extends RefCounted

const HOME := Vector2i(-1, -1)
const START_POT := Vector2i(2, 2)
const STEPS := [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]
const TERRESTRIAL := ["grass", "path", "home", "cottage"]
const BOUND := 3
const BLOOM_SECONDS := 7
const HARVEST_CENTS := 200
const PANSY_SECONDS := 11
const PANSY_CENTS := 500
const REWARD := 1000
const PRICES := {"land": 400, "pot": 800, "path": 200, "pansy": 1200, "pine": 1800, "cottage": 3600}
const MAX_AWAY := 8 * 3600
const MAX_MONEY := 9000000000000

var ground: Dictionary = {}
var pots: Dictionary = {}
var pansies: Dictionary = {}
var pines: Dictionary = {}
var cents := 0
var last_income := 0
var harvested := 0
var goal_ready := false
var goal_claimed := false

func start(now: int) -> void:
	ground = {HOME: "home", Vector2i(0,-1): "grass", Vector2i(-1,0): "path",
		Vector2i(0,0): "path", Vector2i(1,0): "path", Vector2i(0,1): "grass",
		Vector2i(1,1): "grass", START_POT: "grass"}
	pots = {START_POT: now + 3}
	pansies.clear()
	pines.clear()
	last_income = now

func income_rate() -> int:
	return pots.size() + 2 * pansies.size() + 2 * pines.size() if harvested > 0 else 0

func pansy_unlocked() -> bool:
	return goal_claimed and pots.size() >= 2

func species_name(cell: Vector2i) -> String:
	return "Pansy" if pansies.has(cell) else "Daisy"

func bloom_time(cell: Vector2i) -> int:
	return PANSY_SECONDS if pansies.has(cell) else BLOOM_SECONDS

func flower_value(cell: Vector2i) -> int:
	return PANSY_CENTS if pansies.has(cell) else HARVEST_CENTS

func settle(now: int) -> int:
	var elapsed := clampi(now - last_income, 0, MAX_AWAY)
	var before := cents
	cents = mini(MAX_MONEY, cents + elapsed * income_rate())
	last_income = maxi(last_income, now)
	return cents - before

func harvest(cell: Vector2i, now: int) -> bool:
	if not pots.has(cell) or now < int(pots[cell]):
		return false
	settle(now)
	pots[cell] = last_income + bloom_time(cell)
	harvested += 1
	cents = mini(MAX_MONEY, cents + flower_value(cell))
	return true

func walk_route(home:Vector2i=HOME) -> Array[Vector2i]:
	var route: Array[Vector2i] = []
	var visited := {}
	for delta: Vector2i in STEPS:
		var door := home + delta
		if ground.get(door) == "path":
			_visit(door, visited, route)
			break
	return route

func _visit(cell: Vector2i, visited: Dictionary, route: Array[Vector2i]) -> void:
	visited[cell] = true
	route.append(cell)
	for delta: Vector2i in STEPS:
		var neighbor := cell + delta
		if ground.get(neighbor) == "path" and not visited.has(neighbor):
			_visit(neighbor, visited, route)
			route.append(cell)

func can_place(tool: String, cell: Vector2i) -> bool:
	if absi(cell.x) > BOUND or absi(cell.y) > BOUND:
		return false
	if tool == "land":
		if ground.has(cell):
			return false
		for d: Vector2i in STEPS:
			if ground.has(cell + d):
				return true
		return false
	if tool == "cottage":
		if pines.is_empty() or ground.get(cell)!="grass" or movable(cell): return false
		var paths:=walk_route()
		for direction:Vector2i in STEPS:
			if paths.has(cell+direction): return true
		return false
	if tool == "pine" and pansies.is_empty():
		return false
	if tool == "pansy" and not pansy_unlocked():
		return false
	return tool in ["move","path","pot","pansy","pine"] and ground.get(cell) == "grass" and not pots.has(cell) and not pines.has(cell)

func movable(cell: Vector2i) -> bool:
	return pots.has(cell) or pines.has(cell)

func move_item(from: Vector2i, to: Vector2i) -> bool:
	if pines.has(from):
		if not can_place("move", to): return false
		pines.erase(from)
		pines[to]=true
		return true
	return move_pot(from,to)

func move_pot(from: Vector2i, to: Vector2i) -> bool:
	if not pots.has(from) or not can_place("move", to):
		return false
	pots[to] = pots[from]
	pots.erase(from)
	if pansies.erase(from):
		pansies[to] = true
	var route := walk_route()
	for d: Vector2i in STEPS:
		if route.has(to + d):
			goal_ready = true
	return true

func collect_goal() -> bool:
	if not goal_ready or goal_claimed:
		return false
	goal_claimed = true
	cents = mini(MAX_MONEY, cents + REWARD)
	return true

func buy(tool: String, cell: Vector2i, now: int) -> bool:
	if not PRICES.has(tool) or not can_place(tool, cell):
		return false
	settle(now)
	if cents < int(PRICES[tool]):
		return false
	cents -= int(PRICES[tool])
	match tool:
		"land": ground[cell] = "grass"
		"path": ground[cell] = "path"
		"pine": pines[cell] = true
		"cottage": ground[cell] = "cottage"
		"pot","pansy":
			if tool == "pansy": pansies[cell] = true
			pots[cell] = last_income + bloom_time(cell)
	return true

func encode() -> String:
	var tiles := []
	for cell: Vector2i in ground:
		tiles.append([cell.x, cell.y, ground[cell]])
	var flowers := []
	for cell: Vector2i in pots:
		flowers.append([cell.x, cell.y, pots[cell], "pansy" if pansies.has(cell) else "daisy"])
	var trees := []
	for cell: Vector2i in pines:
		trees.append([cell.x,cell.y])
	return JSON.stringify({"version":4, "trees":trees, "cash":cents, "time":last_income,
		"harvests":harvested, "goal_ready":goal_ready, "goal_claimed":goal_claimed,
		"ground":tiles, "pots":flowers})

static func _whole(value: Variant, lo: int, hi: int) -> bool:
	return (value is int or value is float) and value >= lo and value <= hi and value == floor(value)

func decode(raw: String) -> bool:
	if raw.length() > 24000:
		return false
	var data: Variant = JSON.parse_string(raw)
	if not data is Dictionary or not _whole(data.get("version"),1,4):
		return false
	if not _whole(data.get("cash"),0,MAX_MONEY) or not _whole(data.get("harvests"),0,MAX_MONEY):
		return false
	if not _whole(data.get("time"),0,32503680000):
		return false
	if not data.get("goal_ready") is bool or not data.get("goal_claimed") is bool:
		return false
	if data.goal_claimed and not data.goal_ready:
		return false
	var tiles := {}
	var flowers := {}
	var purple := {}
	var trees := {}
	for kind in ["ground","pots"]:
		var rows: Variant = data.get(kind)
		if not rows is Array or rows.is_empty() or rows.size() > (2*BOUND+1)**2:
			return false
		for row in rows:
			var fields := 4 if kind=="pots" and data.version>=2 else 3
			if not row is Array or row.size()!=fields or not _whole(row[0],-BOUND,BOUND) or not _whole(row[1],-BOUND,BOUND):
				return false
			var cell := Vector2i(int(row[0]),int(row[1]))
			if kind == "ground":
				if tiles.has(cell) or not row[2] in TERRESTRIAL or (row[2]=="home") != (cell==HOME):
					return false
				if data.version<4 and row[2]=="cottage": return false
				tiles[cell]=row[2]
			else:
				if flowers.has(cell) or tiles.get(cell)!="grass" or not _whole(row[2],0,32503680100):
					return false
				if fields==4:
					if not row[3] in ["daisy","pansy"]: return false
					if row[3]=="pansy": purple[cell]=true
				flowers[cell]=int(row[2])
	if tiles.get(HOME)!="home" or tiles.get(Vector2i(-1,0))!="path":
		return false
	if data.version>=3:
		var tree_rows: Variant=data.get("trees")
		if not tree_rows is Array or tree_rows.size()>tiles.size(): return false
		for row in tree_rows:
			if not row is Array or row.size()!=2: return false
			if not _whole(row[0],-BOUND,BOUND) or not _whole(row[1],-BOUND,BOUND): return false
			var cell:=Vector2i(int(row[0]),int(row[1]))
			if tiles.get(cell)!="grass" or flowers.has(cell) or trees.has(cell): return false
			trees[cell]=true
	ground=tiles
	pots=flowers
	pansies=purple
	pines=trees
	cents=int(data.cash)
	last_income=int(data.time)
	harvested=int(data.harvests)
	goal_ready=data.goal_ready
	goal_claimed=data.goal_claimed
	return true
