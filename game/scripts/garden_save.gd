extends RefCounted

const VERSION := 7
const MAX_LENGTH := 24000
const LAST_SAVE_TIME := 32503680000
const LAST_BLOOM_TIME := 32503680100
# The first save format that may contain each newer surface, flower family or furnishing.
const FIRST_VERSION := {"cottage": 4, "tulip": 5, "sunflower": 5, "bridge": 7, "fountain": 7, "coffee": 7, "lamp": 7}

# Create one decoder per load. It collects and cross-checks all rows before
# replacing anything on the live island, including when switching accounts.
var version: int
var bound: int
var rules
var home: Vector2i
var ground := {}
var pots := {}
var species := {}
var seeds := {}
var trees := {}
var upgrades := {}
var finishes := {}
var decor := {}
var flows := {}
var picks := {}


static func encode(garden) -> String:
	var flowers := []
	for cell: Vector2i in garden.pots:
		flowers.append([cell.x, cell.y, garden.pots[cell], garden.species_id(cell)])
	var pines := []
	for cell: Vector2i in garden.pines:
		pines.append([cell.x, cell.y])
	var furnishings := []
	for cell: Vector2i in garden.decor:
		var item: Array = garden.decor[cell]
		furnishings.append([cell.x, cell.y, item[0], item[1]])
	return JSON.stringify({
		"version": VERSION, "ground": _rows(garden.ground), "pots": flowers, "trees": pines,
		"upgrades": _rows(garden.upgrades), "finishes": _rows(garden.finishes),
		"seeds": _rows(garden.seeds), "decor": furnishings, "visitors": garden.visitor_mask,
		"cash": garden.cents, "flows": garden.flows, "picks": garden.picks,
		"time": garden.last_income, "active_seconds": garden.active_seconds, "away_windows": garden.away_windows,
		"harvests": garden.harvested, "goal_ready": garden.goal_ready, "goal_claimed": garden.goal_claimed,
		"xp": garden.xp, "catalog": garden.catalog, "look": garden.look, "pronouns": garden.pronouns
	})


static func _rows(cells: Dictionary) -> Array:
	var rows := []
	for cell: Vector2i in cells:
		rows.append([cell.x, cell.y, cells[cell]])
	return rows


# JSON.parse_string represents numbers as floats, even for originally integral values.
static func whole(value: Variant, minimum: int, maximum: int) -> bool:
	return (value is int or value is float) and value >= minimum and value <= maximum and value == floor(value)


func restore(garden, raw: String) -> bool:
	if raw.length() > MAX_LENGTH:
		return false
	var data: Variant = JSON.parse_string(raw)
	if not data is Dictionary or not whole(data.get("version"), 1, VERSION):
		return false
	rules = garden.get_script()
	version = int(data.version)
	bound = rules.BOUND if version >= 5 else 3
	home = rules.NO_CELL
	if not _read_progress(data) or not _read_board(data):
		return false
	_apply(garden, data)
	return true


func _read_progress(data: Dictionary) -> bool:
	if not whole(data.get("cash"), 0, rules.MAX_MONEY) or not whole(data.get("harvests"), 0, rules.MAX_MONEY):
		return false
	if not whole(data.get("time"), 0, LAST_SAVE_TIME) or not whole(data.get("visitors", 0), 0, 7):
		return false
	if not data.get("goal_ready") is bool or not data.get("goal_claimed") is bool:
		return false
	if data.goal_claimed and not data.goal_ready:
		return false

	flows = rules.ZERO_FLOWS.duplicate()
	picks = rules.ZERO_PICKS.duplicate()
	if version < 5:
		return true
	return whole(data.get("xp"), 0, rules.MAX_MONEY) and whole(data.get("catalog"), 0, 7) \
		and whole(data.get("active_seconds"), 0, rules.MAX_COUNTER) and whole(data.get("away_windows"), 0, rules.MAX_COUNTER) \
		and data.get("look") in rules.LOOKS and data.get("pronouns") in rules.PRONOUNS \
		and _read_counters(data.get("flows"), flows) and _read_counters(data.get("picks"), picks)


func _read_counters(values: Variant, counters: Dictionary) -> bool:
	if not values is Dictionary or values.size() != counters.size():
		return false
	for key: String in counters:
		if not whole(values.get(key), 0, rules.MAX_COUNTER):
			return false
		counters[key] = int(values[key])
	return true


func _read_board(data: Dictionary) -> bool:
	if not _read_rows(data.get("ground"), 3, _add_ground) or home == rules.NO_CELL:
		return false
	if version < 5 and (home != rules.HOME or ground.get(Vector2i(-1, 0)) != "path"):
		return false
	if not _read_rows(data.get("pots"), 3 if version == 1 else 4, _add_pot) or pots.is_empty():
		return false
	if version >= 3 and not _read_rows(data.get("trees"), 2, _add_tree):
		return false
	if version >= 5:
		if not _read_rows(data.get("upgrades"), 3, _add_upgrade) or not _read_rows(data.get("finishes"), 3, _add_finish):
			return false
	return _read_rows(data.get("decor", []), 4, _add_decor) and _read_rows(data.get("seeds", []), 3, _add_seed)


func _read_rows(rows: Variant, columns: int, add_row: Callable) -> bool:
	if not rows is Array or rows.size() > (2 * bound + 1) ** 2:
		return false
	for row: Variant in rows:
		if not row is Array or row.size() != columns:
			return false
		if not whole(row[0], -bound, bound) or not whole(row[1], -bound, bound):
			return false
		if not add_row.call(Vector2i(int(row[0]), int(row[1])), row):
			return false
	return true


func _add_ground(cell: Vector2i, row: Array) -> bool:
	var surface: Variant = row[2]
	if ground.has(cell) or surface not in rules.SURFACES or version < FIRST_VERSION.get(surface, 1):
		return false
	if surface == "home":
		if home != rules.NO_CELL:
			return false
		home = cell
	ground[cell] = surface
	return true


func _add_pot(cell: Vector2i, row: Array) -> bool:
	if pots.has(cell) or ground.get(cell) != "grass" or not whole(row[2], 0, LAST_BLOOM_TIME):
		return false
	if version >= 2:
		var family: Variant = row[3]
		if family not in rules.SPECIES or version < FIRST_VERSION.get(family, 1):
			return false
		if family != "daisy":
			species[cell] = family
	pots[cell] = int(row[2])
	return true


func _add_tree(cell: Vector2i, _row: Array) -> bool:
	if ground.get(cell) != "grass" or pots.has(cell) or trees.has(cell):
		return false
	trees[cell] = true
	return true


func _add_upgrade(cell: Vector2i, row: Array) -> bool:
	if not pots.has(cell) or upgrades.has(cell) or not whole(row[2], 2, rules.MAX_POT_LEVEL):
		return false
	upgrades[cell] = int(row[2])
	return true


func _add_finish(cell: Vector2i, row: Array) -> bool:
	if not ground.has(cell) or finishes.has(cell) or row[2] not in rules.FINISH_GROUND:
		return false
	var surface: String = "grass" if ground[cell] in ["home", "cottage"] else ground[cell]
	if rules.FINISH_GROUND[row[2]] != surface:
		return false
	finishes[cell] = row[2]
	return true


func _add_decor(cell: Vector2i, row: Array) -> bool:
	if row[2] not in rules.Furnishings.NAMES or version < FIRST_VERSION.get(row[2], 1) or not whole(row[3], 0, 3):
		return false
	if ground.get(cell) != "grass" or pots.has(cell) or trees.has(cell) or decor.has(cell):
		return false
	decor[cell] = [String(row[2]), int(row[3])]
	return true


func _add_seed(cell: Vector2i, row: Array) -> bool:
	if row[2] not in rules.SEEDS or seeds.has(cell) or species.get(cell) != rules.SEEDS[row[2]].family:
		return false
	seeds[cell] = row[2]
	return true


func _apply(garden, data: Dictionary) -> void:
	garden.ground = ground
	garden.pots = pots
	garden.kinds = species
	garden.seeds = seeds
	garden.pines = trees
	garden.upgrades = upgrades
	garden.finishes = finishes
	garden.decor = decor
	garden.home_cell = home
	garden.visitor_mask = int(data.get("visitors", 0))
	garden.flows = flows
	garden.picks = picks
	garden.cents = int(data.cash)
	garden.last_income = int(data.time)
	garden.goal_ready = data.goal_ready
	garden.goal_claimed = data.goal_claimed
	garden.harvested = int(data.harvests)
	garden.active_seconds = int(data.active_seconds) if version >= 5 else 0
	garden.away_windows = int(data.away_windows) if version >= 5 else 0
	garden.look = data.look if version >= 5 else "neutral"
	garden.pronouns = data.pronouns if version >= 5 else "they/them"
	# Players who expanded their garden through idle earnings receive credit when
	# migrating from a save made before garden XP and permanent unlocks existed.
	garden.xp = int(data.xp) if version >= 5 else maxi(garden.harvested, maxi(0, ground.size()-8) + maxi(0, pots.size()-1)*2)
	garden.catalog = int(data.catalog) if version >= 5 else 0
	if garden.goal_claimed and pots.size() >= 2:
		garden.catalog |= rules.UNLOCK_PANSY
	if species.values().has("pansy"):
		garden.catalog |= rules.UNLOCK_PINE
	if not trees.is_empty():
		garden.catalog |= rules.UNLOCK_COTTAGE
