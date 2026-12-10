extends RefCounted

const SaveCodec = preload("res://scripts/garden_save.gd")

const Furnishings = preload("res://scripts/furnishings.gd")

const HOME := Vector2i(-1,-1)
const START_POT := Vector2i(2,2)
const NO_CELL := Vector2i(99,99)
const STEPS := [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]
const SURFACES := ["grass","path","bridge","home","cottage"]
const WALKWAYS := ["path","bridge"]
const BOUND := 6
const BLOOM_SECONDS := 7
const HARVEST_CENTS := 200
const PANSY_SECONDS := 11
const PANSY_CENTS := 500
const REWARD := 1000
const MAX_AWAY := 8 * 3600
const MAX_MONEY := 9000000000000
const MAX_COUNTER := 9007199254740991
const ZERO_FLOWS := {"harvest":0,"idle":0,"buy":0,"upgrade":0,"sell":0,"reward":0}
const ZERO_PICKS := {"daisy":0,"pansy":0,"tulip":0,"sunflower":0}
const MAX_POT_LEVEL := 5
const UNLOCK_PANSY := 1
const UNLOCK_PINE := 2
const UNLOCK_COTTAGE := 4
const BRIDGE_LEVEL := 3
const PINE_RATE := 2
const LEVEL_XP := [0,4,12,26,48,72,100]
# A variety uses its family's pot price, payout and verified harvest counter.
const SEEDS := {
	"poppy":{"family":"pansy","level":4,"seconds":9,"name":"California poppy"},
	"lavender":{"family":"tulip","level":6,"seconds":12,"name":"Lavender"},
	"bluebell":{"family":"sunflower","level":7,"seconds":16,"name":"Bluebell"}
}
const LOOKS := ["neutral","feminine","masculine"]
const PRONOUNS := ["they/them","she/her","he/him"]
const PRICES := {
	"bench":600,"birdbath":1200,"lantern":1600,"fountain":2000,"coffee":1500,"lamp":2500,
	"land":400,"path":200,"bridge":600,"pot":800,"pansy":1200,"tulip":2200,"sunflower":4000,
	"poppy":1200,"lavender":2200,"bluebell":4000,
	"pine":1800,"cottage":3600,"grass_rose":100,"grass_sage":100,
	"grass_lavender":200,"grass_honey":100,"grass_lagoon":200,"grass_russet":200,
	"path_brick":200,"path_slate":300,"path_sandstone":200,"path_seaglass":300
}
const FINISH_GROUND := {"grass_rose":"grass","grass_sage":"grass","grass_lavender":"grass",
	"grass_honey":"grass","grass_lagoon":"grass","grass_russet":"grass",
	"path_brick":"path","path_slate":"path","path_sandstone":"path","path_seaglass":"path"}
const SPECIES := {
	"daisy":{"tool":"pot","time":BLOOM_SECONDS,"amount":HARVEST_CENTS,"rate":1},
	"pansy":{"tool":"pansy","time":PANSY_SECONDS,"amount":PANSY_CENTS,"rate":3},
	"tulip":{"tool":"tulip","time":14,"amount":800,"rate":5},
	"sunflower":{"tool":"sunflower","time":18,"amount":1400,"rate":8}
}

var ground: Dictionary = {}
var decor: Dictionary = {}
var pots: Dictionary = {}
var kinds: Dictionary = {}
var seeds: Dictionary = {}
var pines: Dictionary = {}
var finishes: Dictionary = {}
var upgrades: Dictionary = {}
var pansies: Dictionary:
	get:
		var result := {}
		for cell:Vector2i in kinds:
			if kinds[cell]=="pansy": result[cell]=true
		return result
var home_cell := HOME
var visitor_mask := 0
var look := "neutral"
var pronouns := "they/them"
var xp := 0
# The three early catalog unlocks persist after their triggering item is sold.
var catalog := 0
var picks:Dictionary=ZERO_PICKS.duplicate()
var flows:Dictionary=ZERO_FLOWS.duplicate()
var cents := 0
var last_income := 0
var active_seconds := 0
var away_windows := 0
var harvested := 0
var goal_ready := false
var goal_claimed := false

func start(now:int) -> void:
	visitor_mask=0
	ground={HOME:"home", Vector2i(0,-1):"grass",Vector2i(-1,0):"path",Vector2i(0,0):"path",
		Vector2i(1,0):"path",Vector2i(0,1):"grass",Vector2i(1,1):"grass",START_POT:"grass"}
	pots={START_POT:now+3}
	decor.clear()
	pines.clear()
	kinds.clear()
	seeds.clear()
	finishes.clear()
	upgrades.clear()
	home_cell=HOME
	look="neutral"
	pronouns="they/them"
	xp=0
	catalog=0
	harvested=0
	cents=0
	picks=ZERO_PICKS.duplicate()
	flows=ZERO_FLOWS.duplicate()
	last_income=now
	active_seconds=0
	away_windows=0
	goal_ready=false
	goal_claimed=false

func garden_level() -> int:
	var level:=1
	while level<LEVEL_XP.size() and xp>=int(LEVEL_XP[level]):
		level+=1
	return level

func unlocked(tool:String) -> bool:
	if SEEDS.has(tool): return xp>=int(LEVEL_XP[int(SEEDS[tool].level)-1])
	match tool:
		"pansy": return (catalog & UNLOCK_PANSY)!=0 or (goal_claimed and pots.size()>=2)
		"pine": return (catalog & UNLOCK_PINE)!=0
		"cottage": return (catalog & UNLOCK_COTTAGE)!=0
		"tulip": return xp>=int(LEVEL_XP[2])
		"sunflower": return xp>=int(LEVEL_XP[4])
		"bridge": return xp>=int(LEVEL_XP[BRIDGE_LEVEL-1])
	return true

func pansy_unlocked() -> bool:
	return unlocked("pansy")

func species_id(cell:Vector2i) -> String:
	return kinds.get(cell,"daisy")

func flower_id(cell:Vector2i) -> String:
	return seeds.get(cell,species_id(cell))

func species_name(cell:Vector2i) -> String:
	if seeds.has(cell): return SEEDS[seeds[cell]].name
	return species_id(cell).capitalize()

func pot_level(cell:Vector2i) -> int:
	return int(upgrades.get(cell,1))

# Working decorations act on their four neighbors, and several of one kind never stack.
func beside_decor(cell:Vector2i,kind:String) -> bool:
	for offset:Vector2i in STEPS:
		var neighbor:=cell+offset
		if decor.has(neighbor) and decor[neighbor][0]==kind: return true
	return false

func lamp_lit(cell:Vector2i) -> bool:
	return beside_decor(cell,"lamp")

func fountain_fed(cell:Vector2i) -> bool:
	return beside_decor(cell,"fountain")

func _bloom_seconds(cell:Vector2i,speedup:int) -> int:
	var family_seconds:=int(SPECIES[species_id(cell)].time)
	var seed_seconds:=int(SEEDS[seeds[cell]].seconds) if seeds.has(cell) else family_seconds
	return maxi(family_seconds-MAX_POT_LEVEL+1,seed_seconds-pot_level(cell)+1-speedup)

func bloom_time(cell:Vector2i) -> int:
	return _bloom_seconds(cell,int(fountain_fed(cell)))

# Seconds a neighboring fountain saves, or none once the flower already blooms at its family's fastest time.
func fountain_boost(cell:Vector2i) -> int:
	return _bloom_seconds(cell,0)-bloom_time(cell)

# A lit pot harvests as if it were one level higher. Its idle income is unchanged.
func harvest_weight(cell:Vector2i) -> int:
	return pot_level(cell)+int(lamp_lit(cell))

func harvest_value(cell:Vector2i,level:int) -> int:
	return int(SPECIES[species_id(cell)].amount)*(level+int(lamp_lit(cell)))

func flower_value(cell:Vector2i) -> int:
	return harvest_value(cell,pot_level(cell))

func pot_rate(cell:Vector2i) -> int:
	return int(SPECIES[species_id(cell)].rate)*pot_level(cell)

func upgrade_price(cell:Vector2i) -> int:
	if not pots.has(cell) or pot_level(cell)>=MAX_POT_LEVEL: return -1
	return (int(PRICES[SPECIES[species_id(cell)].tool])/2)*pot_level(cell)

func _record(kind:String,amount:int) -> void:
	flows[kind]=mini(MAX_COUNTER,int(flows[kind])+amount)

func _credit(kind:String,amount:int) -> int:
	var before:=cents
	cents=mini(MAX_MONEY,cents+amount)
	_record(kind,cents-before)
	return cents-before

func _pay(kind: String, price: int) -> bool:
	if cents < price:
		return false
	cents -= price
	_record(kind, price)
	return true

func upgrade_pot(cell:Vector2i,now:int) -> bool:
	var price:=upgrade_price(cell)
	if price<0: return false
	settle(now)
	if not _pay("upgrade", price): return false
	upgrades[cell]=pot_level(cell)+1
	# Keep a ripe flower ready and bring a growing flower's next bloom forward.
	pots[cell]=mini(int(pots[cell]),last_income+bloom_time(cell))
	return true

func income_rate() -> int:
	if harvested==0: return 0
	var rate:=pines.size()*PINE_RATE
	for cell:Vector2i in pots:
		rate+=pot_rate(cell)
	return rate

func settle(now:int) -> int:
	var elapsed:=now-last_income
	if elapsed<=0: return 0
	last_income=now
	if elapsed<=10:
		active_seconds=mini(MAX_COUNTER,active_seconds+elapsed)
	else:
		away_windows=mini(MAX_COUNTER,away_windows+1)
	return _credit("idle",mini(elapsed,MAX_AWAY)*income_rate())

func harvest(cell:Vector2i,now:int) -> bool:
	if not pots.has(cell) or now<int(pots[cell]): return false
	settle(now)
	pots[cell]=last_income+bloom_time(cell)
	harvested=mini(MAX_MONEY,harvested+1)
	xp=mini(MAX_MONEY,xp+1)
	var species:=species_id(cell)
	picks[species]=mini(MAX_COUNTER,int(picks[species])+harvest_weight(cell))
	_credit("harvest",flower_value(cell))
	return true

func walkway(cell:Vector2i) -> bool:
	return ground.get(cell) in WALKWAYS

func walk_route(home:Vector2i=NO_CELL) -> Array[Vector2i]:
	if home==NO_CELL: home=home_cell
	var route:Array[Vector2i]=[]
	var visited:={}
	for offset:Vector2i in STEPS:
		var door:=home+offset
		if walkway(door) and not visited.has(door): _visit(door,visited,route)
	return route

func _visit(cell:Vector2i,visited:Dictionary,route:Array[Vector2i]) -> void:
	visited[cell]=true
	route.append(cell)
	for offset:Vector2i in STEPS:
		var next:=cell+offset
		if walkway(next) and not visited.has(next):
			_visit(next,visited,route)
			route.append(cell)

# BFS checks each walkway by walking distance. The route includes the starting
# cell so a moving worker can resume from its current walkway or leave its house.
func closest_harvest(from:Vector2i,now:int,reserved:Dictionary={}) -> Dictionary:
	return _harvest_route(from,now,reserved,NO_CELL)

# An inspection asks about one pot, regardless of ripeness or worker reservations.
func can_reach_pot(from:Vector2i,pot:Vector2i) -> bool:
	return pots.has(pot) and not _harvest_route(from,0,{},pot).is_empty()

func _harvest_route(from:Vector2i,now:int,reserved:Dictionary,inspected:Vector2i) -> Dictionary:
	if not walkway(from) and ground.get(from) not in ["home","cottage"]: return {}
	var queue:Array[Vector2i]=[from]
	var previous:={from:from}
	var head:=0
	while head<queue.size():
		var cell:=queue[head]
		head+=1
		var walkable:=walkway(cell)
		for offset:Vector2i in STEPS:
			var next:=cell+offset
			if walkable and pots.has(next):
				var match_pot := next==inspected
				if inspected==NO_CELL:
					match_pot = now>=int(pots[next]) and not reserved.has(next)
				if match_pot:
					var path:Array[Vector2i]=[cell]
					while path.back()!=from: path.append(previous[path.back()])
					path.reverse()
					return {"pot":next,"path":path}
			if walkway(next) and not previous.has(next):
				previous[next]=cell
				queue.append(next)
	return {}

func can_place(tool:String,cell:Vector2i) -> bool:
	if absi(cell.x)>BOUND or absi(cell.y)>BOUND: return false
	if tool=="land": return not ground.has(cell) and unlocked(tool)
	if tool=="bridge":
		if ground.has(cell) or not unlocked(tool): return false
		for offset:Vector2i in STEPS:
			if ground.has(cell+offset): return true
		return false
	if tool in ["sell","remove"]: return refund(cell)>=0
	if not ground.has(cell) or not unlocked(tool): return false
	if FINISH_GROUND.has(tool):
		var surface := "grass" if ground[cell] in ["home","cottage"] else String(ground[cell])
		return surface==FINISH_GROUND[tool] and finishes.get(cell,"")!=tool
	if ground[cell]!="grass" or movable(cell): return false
	return Furnishings.NAMES.has(tool) or not _plant_family(tool).is_empty() or tool in ["move","path","pine","cottage"]

func movable(cell:Vector2i) -> bool:
	return pots.has(cell) or pines.has(cell) or decor.has(cell) or ground.get(cell) in ["home","cottage"]

func rotate_decor(cell:Vector2i) -> bool:
	if not decor.has(cell): return false
	decor[cell][1]=(int(decor[cell][1])+1)%4
	return true

func move_item(from:Vector2i,to:Vector2i) -> bool:
	if not can_place("move",to): return false
	if decor.has(from):
		decor[to]=decor[from]
		decor.erase(from)
		return true
	if pines.has(from):
		pines.erase(from)
		pines[to]=true
		return true
	if ground.get(from) in ["home","cottage"]:
		ground[to]=ground[from]
		ground[from]="grass"
		if home_cell==from: home_cell=to
		return true
	return move_pot(from,to)

func move_pot(from:Vector2i,to:Vector2i) -> bool:
	if not pots.has(from) or not can_place("move",to): return false
	for items:Dictionary in [pots,kinds,seeds,upgrades]:
		if items.has(from):
			items[to]=items[from]
			items.erase(from)
	var route:=walk_route()
	for offset:Vector2i in STEPS:
		if route.has(to+offset): goal_ready=true
	return true

func collect_goal() -> bool:
	if not goal_ready or goal_claimed: return false
	goal_claimed=true
	if pots.size()>=2: catalog |= UNLOCK_PANSY
	_credit("reward",REWARD)
	return true

func buy(tool:String,cell:Vector2i,now:int) -> bool:
	if not PRICES.has(tool) or not can_place(tool,cell): return false
	settle(now)
	if not _pay("buy", int(PRICES[tool])): return false
	if Furnishings.NAMES.has(tool):
		decor[cell] = [tool, 0]
		return true
	if FINISH_GROUND.has(tool):
		finishes[cell] = tool
		return true
	match tool:
		"land": ground[cell]="grass"
		"path":
			ground[cell]="path"
			finishes.erase(cell)
		"bridge": ground[cell]="bridge"
		"cottage": ground[cell]="cottage"
		"pine":
			pines[cell]=true
			catalog |= UNLOCK_COTTAGE
		_: _plant(tool, cell)
	return true

func _plant_family(tool: String) -> String:
	if tool == "pot": return "daisy"
	if SEEDS.has(tool): return SEEDS[tool].family
	if SPECIES.has(tool) and tool != "daisy": return tool
	return ""

func _plant(tool: String, cell: Vector2i) -> void:
	var family := _plant_family(tool)
	if SEEDS.has(tool): seeds[cell] = tool
	if family != "daisy": kinds[cell] = family
	if family == "pansy": catalog |= UNLOCK_PINE
	pots[cell] = last_income + bloom_time(cell)
	if goal_claimed and pots.size() >= 2: catalog |= UNLOCK_PANSY

func refund(cell:Vector2i) -> int:
	var tool:=""
	if decor.has(cell): return int(PRICES[decor[cell][0]])/2
	if pots.has(cell): return -1 if pots.size()==1 else pot_refund(cell)
	elif pines.has(cell): tool="pine"
	else:
		match ground.get(cell):
			"home": return -1
			"cottage": tool="cottage"
			"path": tool="path"
			"bridge": tool="bridge"
			"grass": tool="land"
			_: return -1
	return int(PRICES[tool])/2

# Half the family's planting price, whatever the pot's level.
func pot_refund(cell:Vector2i) -> int:
	return int(PRICES[SPECIES[species_id(cell)].tool])/2

# Every removal is a sale at the quoted refund.
func remove_item(cell:Vector2i,now:int) -> bool:
	var amount:=refund(cell)
	if amount<0: return false
	settle(now)
	if decor.has(cell):
		decor.erase(cell)
	elif pots.erase(cell):
		kinds.erase(cell)
		seeds.erase(cell)
		upgrades.erase(cell)
	elif pines.has(cell):
		pines.erase(cell)
	elif ground[cell] in ["grass","bridge"]:
		ground.erase(cell)
		finishes.erase(cell)
	else:
		if ground[cell]=="path": finishes.erase(cell)
		ground[cell]="grass"
	_credit("sell",amount)
	return true

# Batches act on selected flowerpots. Upgrades, sales and moves validate every
# pot before changing anything, so a batch either applies in full or not at all.
func _distinct_pots(cells:Array) -> bool:
	if cells.is_empty(): return false
	var seen:={}
	for cell:Variant in cells:
		if not cell is Vector2i or seen.has(cell) or not pots.has(cell): return false
		seen[cell]=true
	return true

# Previews each batch action from the current garden. Cells that are not pots are ignored.
func batch_plan(cells:Array,now:int) -> Dictionary:
	var plan:={"pots":[],"ripe":[],"payout":0,"upgrade":[],"upgrade_cost":0,"maxed":[],"refund":0}
	var seen:={}
	for cell:Variant in cells:
		if not cell is Vector2i or seen.has(cell) or not pots.has(cell): continue
		seen[cell]=true
		plan.pots.append(cell)
		if now>=int(pots[cell]):
			plan.ripe.append(cell)
			plan.payout+=flower_value(cell)
		var price:=upgrade_price(cell)
		if price<0: plan.maxed.append(cell)
		else:
			plan.upgrade.append(cell)
			plan.upgrade_cost+=price
		plan.refund+=pot_refund(cell)
	plan.sellable=not plan.pots.is_empty() and plan.pots.size()<pots.size()
	return plan

# Picks every ripe pot in the list. A pot a gardener already picked is still
# growing, so it is skipped rather than paid twice. Paid is what actually landed in the wallet.
func harvest_pots(cells:Array,now:int) -> Dictionary:
	var result:={"picked":0,"paid":0}
	var seen:={}
	settle(now)
	var before:=cents
	for cell:Variant in cells:
		if not cell is Vector2i or seen.has(cell): continue
		seen[cell]=true
		if harvest(cell,now): result.picked+=1
	result.paid=cents-before
	return result

# Raises each pot exactly one level, only if the total still matches the quote.
func upgrade_pots(cells:Array,expected_cost:int,now:int) -> bool:
	if not _distinct_pots(cells): return false
	var cost:=0
	for cell:Vector2i in cells:
		var price:=upgrade_price(cell)
		if price<0: return false
		cost+=price
	if cost!=expected_cost: return false
	settle(now)
	if not _pay("upgrade",cost): return false
	for cell:Vector2i in cells:
		upgrades[cell]=pot_level(cell)+1
		pots[cell]=mini(int(pots[cell]),last_income+bloom_time(cell))
	return true

# Sells the listed pots for the quoted total. At least one pot always stays.
func sell_pots(cells:Array,expected_refund:int,now:int) -> bool:
	if not _distinct_pots(cells) or cells.size()>=pots.size(): return false
	var total:=0
	for cell:Vector2i in cells: total+=pot_refund(cell)
	if total!=expected_refund: return false
	settle(now)
	for cell:Vector2i in cells:
		for items:Dictionary in [pots,kinds,seeds,upgrades]: items.erase(cell)
	_credit("sell",total)
	return true

# Maps each pot's destination to whether it can land there. Tiles the group is
# leaving count as open, so a group can shift onto its own footprint.
func group_destinations(cells:Array,offset:Vector2i) -> Dictionary:
	var leaving:={}
	for cell:Variant in cells:
		if cell is Vector2i and pots.has(cell): leaving[cell]=true
	var targets:={}
	for cell:Vector2i in leaving:
		var dest:=cell+offset
		targets[dest]=leaving.has(dest) or can_place("move",dest)
	return targets

# Moves every pot by the same offset, keeping its kind, seed, level and bloom time.
func move_pots(cells:Array,offset:Vector2i) -> bool:
	if offset==Vector2i.ZERO or not _distinct_pots(cells): return false
	var targets:=group_destinations(cells,offset)
	if targets.values().has(false): return false
	var tables:Array[Dictionary]=[pots,kinds,seeds,upgrades]
	var lifted:Array[Dictionary]=[]
	for cell:Vector2i in cells:
		var entry:={}
		for t in tables.size():
			if tables[t].has(cell): entry[t]=tables[t][cell]
			tables[t].erase(cell)
		lifted.append(entry)
	for i in cells.size():
		var dest:Vector2i=cells[i]+offset
		for t:int in lifted[i]: tables[t][dest]=lifted[i][t]
	var route:=walk_route()
	for dest:Vector2i in targets:
		for step:Vector2i in STEPS:
			if route.has(dest+step): goal_ready=true
	return true

func set_avatar(appearance:String,words:String) -> bool:
	if appearance not in LOOKS or words not in PRONOUNS: return false
	look=appearance
	pronouns=words
	return true

func encode() -> String:
	return SaveCodec.encode(self)

func decode(raw: String) -> bool:
	return SaveCodec.new().restore(self, raw)

static func _whole(value: Variant, minimum: int, maximum: int) -> bool:
	return SaveCodec.whole(value, minimum, maximum)
