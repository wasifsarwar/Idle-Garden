extends RefCounted

const Furnishings = preload("res://scripts/furnishings.gd")

const HOME := Vector2i(-1,-1)
const START_POT := Vector2i(2,2)
const NO_CELL := Vector2i(99,99)
const STEPS := [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]
const TERRESTRIAL := ["grass","path","home","cottage"]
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
	"bench":600,"birdbath":1200,"lantern":1600,
	"land":400,"path":200,"pot":800,"pansy":1200,"tulip":2200,"sunflower":4000,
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
		"pansy": return (catalog & 1)!=0 or (goal_claimed and pots.size()>=2)
		"pine": return (catalog & 2)!=0
		"cottage": return (catalog & 4)!=0
		"tulip": return xp>=int(LEVEL_XP[2])
		"sunflower": return xp>=int(LEVEL_XP[4])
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

func bloom_time(cell:Vector2i) -> int:
	var family_seconds:=int(SPECIES[species_id(cell)].time)
	var seed_seconds:=int(SEEDS[seeds[cell]].seconds) if seeds.has(cell) else family_seconds
	return maxi(family_seconds-MAX_POT_LEVEL+1,seed_seconds-pot_level(cell)+1)

func flower_value(cell:Vector2i) -> int:
	return int(SPECIES[species_id(cell)].amount)*pot_level(cell)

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

func upgrade_pot(cell:Vector2i,now:int) -> bool:
	var price:=upgrade_price(cell)
	if price<0: return false
	settle(now)
	if cents<price: return false
	cents-=price
	_record("upgrade",price)
	upgrades[cell]=pot_level(cell)+1
	# Keep a ripe flower ready and bring a growing flower's next bloom forward.
	pots[cell]=mini(int(pots[cell]),last_income+bloom_time(cell))
	return true

func income_rate() -> int:
	if harvested==0: return 0
	var rate:=pines.size()*2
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
	picks[species]=mini(MAX_COUNTER,int(picks[species])+pot_level(cell))
	_credit("harvest",flower_value(cell))
	return true

func walk_route(home:Vector2i=NO_CELL) -> Array[Vector2i]:
	if home==NO_CELL: home=home_cell
	var route:Array[Vector2i]=[]
	var visited:={}
	for offset:Vector2i in STEPS:
		var door:=home+offset
		if ground.get(door)=="path" and not visited.has(door): _visit(door,visited,route)
	return route

func _visit(cell:Vector2i,visited:Dictionary,route:Array[Vector2i]) -> void:
	visited[cell]=true
	route.append(cell)
	for offset:Vector2i in STEPS:
		var next:=cell+offset
		if ground.get(next)=="path" and not visited.has(next):
			_visit(next,visited,route)
			route.append(cell)

# BFS checks each sidewalk by walking distance. The route includes the starting
# cell so a moving worker can resume from its current sidewalk or leave its house.
func closest_harvest(from:Vector2i,now:int,reserved:Dictionary={}) -> Dictionary:
	var start_kind:Variant=ground.get(from)
	if start_kind not in ["path","home","cottage"]: return {}
	var queue:Array[Vector2i]=[from]
	var previous:={from:from}
	var head:=0
	while head<queue.size():
		var cell:=queue[head]
		head+=1
		for offset:Vector2i in STEPS:
			var next:=cell+offset
			if ground[cell]=="path" and pots.has(next) and now>=int(pots[next]) and not reserved.has(next):
				var path:Array[Vector2i]=[cell]
				while path.back()!=from: path.append(previous[path.back()])
				path.reverse()
				return {"pot":next,"path":path}
			if ground.get(next)=="path" and not previous.has(next):
				previous[next]=cell
				queue.append(next)
	return {}

func can_place(tool:String,cell:Vector2i) -> bool:
	if absi(cell.x)>BOUND or absi(cell.y)>BOUND: return false
	if tool=="land":
		if ground.has(cell): return false
		for offset:Vector2i in STEPS:
			if ground.has(cell+offset): return true
		return false
	if tool in ["sell","discard","remove"]: return refund(cell)>=0
	if not ground.has(cell) or not unlocked(tool): return false
	if FINISH_GROUND.has(tool):
		var surface := "grass" if ground[cell] in ["home","cottage"] else String(ground[cell])
		return surface==FINISH_GROUND[tool] and finishes.get(cell,"")!=tool
	if ground[cell]!="grass" or movable(cell): return false
	if Furnishings.NAMES.has(tool): return true
	return SEEDS.has(tool) or tool in ["move","path","pot","pansy","tulip","sunflower","pine","cottage"]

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
	if pots.size()>=2: catalog |= 1
	_credit("reward",REWARD)
	return true

func buy(tool:String,cell:Vector2i,now:int) -> bool:
	if not PRICES.has(tool) or not can_place(tool,cell): return false
	settle(now)
	if cents<int(PRICES[tool]): return false
	cents-=int(PRICES[tool])
	_record("buy",int(PRICES[tool]))
	match tool:
		"land": ground[cell]="grass"
		"bench","birdbath","lantern": decor[cell]=[tool,0]
		"path":
			ground[cell]="path"
			finishes.erase(cell)
		"cottage": ground[cell]="cottage"
		"pine":
			pines[cell]=true
			catalog |= 4
		"pot","pansy","tulip","sunflower","poppy","lavender","bluebell":
			if SEEDS.has(tool):
				seeds[cell]=tool
				kinds[cell]=SEEDS[tool].family
			elif tool!="pot": kinds[cell]=tool
			if species_id(cell)=="pansy": catalog |= 2
			pots[cell]=last_income+bloom_time(cell)
			if goal_claimed and pots.size()>=2: catalog |= 1
		_: finishes[cell]=tool
	return true

func refund(cell:Vector2i) -> int:
	var tool:=""
	if decor.has(cell): return int(PRICES[decor[cell][0]])/2
	if pots.has(cell):
		if pots.size()==1: return -1
		tool=SPECIES[species_id(cell)].tool
	elif pines.has(cell): tool="pine"
	else:
		match ground.get(cell):
			"home": return -1
			"cottage": tool="cottage"
			"path": tool="path"
			"grass": tool="land"
			_: return -1
	return int(PRICES[tool])/2

func remove_item(cell:Vector2i,sell:bool,now:int) -> bool:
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
	elif ground[cell]=="grass":
		ground.erase(cell)
		finishes.erase(cell)
	else:
		if ground[cell]=="path": finishes.erase(cell)
		ground[cell]="grass"
	if sell: _credit("sell",amount)
	return true

func set_avatar(appearance:String,words:String) -> bool:
	if appearance not in LOOKS or words not in PRONOUNS: return false
	look=appearance
	pronouns=words
	return true

func encode() -> String:
	var tiles:=[]
	for cell:Vector2i in ground:
		tiles.append([cell.x,cell.y,ground[cell]])
	var flowers:=[]
	for cell:Vector2i in pots:
		flowers.append([cell.x,cell.y,pots[cell],species_id(cell)])
	var trees:=[]
	for cell:Vector2i in pines:
		trees.append([cell.x,cell.y])
	var furniture:=[]
	for cell:Vector2i in decor:
		furniture.append([cell.x,cell.y,decor[cell][0],decor[cell][1]])
	return JSON.stringify({"version":6,"ground":tiles,"pots":flowers,"trees":trees,"visitors":visitor_mask,
		"decor":furniture,"cash":cents,"flows":flows,"picks":picks,"time":last_income,"harvests":harvested,"goal_ready":goal_ready,
		"goal_claimed":goal_claimed,"active_seconds":active_seconds,"away_windows":away_windows,"xp":xp,"catalog":catalog,"look":look,"pronouns":pronouns,
		"upgrades":_rows(upgrades),"finishes":_rows(finishes),"seeds":_rows(seeds)})

static func _rows(items:Dictionary) -> Array:
	var rows:=[]
	for cell:Vector2i in items: rows.append([cell.x,cell.y,items[cell]])
	return rows

static func _whole(value:Variant,lo:int,hi:int) -> bool:
	return (value is int or value is float) and value>=lo and value<=hi and value==floor(value)

static func _valid_row(row:Variant,length:int,bound:int) -> bool:
	return row is Array and row.size()==length and _whole(row[0],-bound,bound) and _whole(row[1],-bound,bound)

func decode(raw:String) -> bool:
	if raw.length()>24000: return false
	var data:Variant=JSON.parse_string(raw)
	if not data is Dictionary or not _whole(data.get("version"),1,6): return false
	var version:=int(data.version)
	if not _whole(data.get("visitors",0),0,7): return false
	var bound:=BOUND if version>=5 else 3
	if not _whole(data.get("cash"),0,MAX_MONEY) or not _whole(data.get("harvests"),0,MAX_MONEY): return false
	if not _whole(data.get("time"),0,32503680000): return false
	if not data.get("goal_ready") is bool or not data.get("goal_claimed") is bool: return false
	if data.goal_claimed and not data.goal_ready: return false
	var tiles:={}
	var flowers:={}
	var species:={}
	var trees:={}
	var levels:={}
	var colors:={}
	var varieties:={}
	var counters:=ZERO_FLOWS.duplicate()
	var pick_counts:=ZERO_PICKS.duplicate()
	var house:=NO_CELL
	for kind:String in ["ground","pots","trees","upgrades","finishes"]:
		if kind=="trees" and version<3: continue
		if kind in ["upgrades","finishes"] and version<5: continue
		var rows:Variant=data.get(kind)
		if not rows is Array or rows.size()>(2*bound+1)**2: return false
		if kind in ["ground","pots"] and rows.is_empty(): return false
		var fields:=3
		if kind=="trees": fields=2
		if kind=="pots" and version>=2: fields=4
		for row in rows:
			if not _valid_row(row,fields,bound): return false
			var cell:=Vector2i(int(row[0]),int(row[1]))
			match kind:
				"ground":
					if tiles.has(cell) or row[2] not in TERRESTRIAL: return false
					if version<4 and row[2]=="cottage": return false
					if row[2]=="home":
						if house!=NO_CELL: return false
						house=cell
					tiles[cell]=row[2]
				"pots":
					if flowers.has(cell) or tiles.get(cell)!="grass" or not _whole(row[2],0,32503680100): return false
					if fields==4:
						if row[3] not in SPECIES or (version<5 and row[3] not in ["daisy","pansy"]): return false
						if row[3]!="daisy": species[cell]=row[3]
					flowers[cell]=int(row[2])
				"trees":
					if tiles.get(cell)!="grass" or flowers.has(cell) or trees.has(cell): return false
					trees[cell]=true
				"upgrades":
					if not flowers.has(cell) or levels.has(cell) or not _whole(row[2],2,MAX_POT_LEVEL): return false
					levels[cell]=int(row[2])
				"finishes":
					if not tiles.has(cell) or colors.has(cell) or row[2] not in FINISH_GROUND: return false
					var surface:String="path" if tiles[cell]=="path" else "grass"
					if surface!=FINISH_GROUND[row[2]]: return false
					colors[cell]=row[2]
	if house==NO_CELL: return false
	var furniture:={}
	var furniture_rows:Variant=data.get("decor",[])
	if not furniture_rows is Array or furniture_rows.size()>tiles.size(): return false
	for row:Variant in furniture_rows:
		if not _valid_row(row,4,bound) or row[2] not in Furnishings.NAMES or not _whole(row[3],0,3): return false
		var cell:=Vector2i(int(row[0]),int(row[1]))
		if tiles.get(cell)!="grass" or flowers.has(cell) or trees.has(cell) or furniture.has(cell): return false
		furniture[cell]=[String(row[2]),int(row[3])]
	var seed_rows:Variant=data.get("seeds",[])
	if not seed_rows is Array or seed_rows.size()>flowers.size(): return false
	for row in seed_rows:
		if not _valid_row(row,3,bound) or row[2] not in SEEDS: return false
		var cell:=Vector2i(int(row[0]),int(row[1]))
		if varieties.has(cell) or species.get(cell)!=SEEDS[row[2]].family: return false
		varieties[cell]=row[2]
	if version<5 and (house!=HOME or tiles.get(Vector2i(-1,0))!="path"): return false
	if version>=5:
		if not _whole(data.get("active_seconds"),0,MAX_COUNTER) or not _whole(data.get("away_windows"),0,MAX_COUNTER): return false
		if not _whole(data.get("xp"),0,MAX_MONEY) or not _whole(data.get("catalog"),0,7): return false
		if data.get("look") not in LOOKS or data.get("pronouns") not in PRONOUNS: return false
		for field:String in ["flows","picks"]:
			var values:Variant=data.get(field)
			var totals:=counters if field=="flows" else pick_counts
			if not values is Dictionary or values.size()!=totals.size(): return false
			for kind:String in totals:
				if not _whole(values.get(kind),0,MAX_COUNTER): return false
				totals[kind]=int(values[kind])
	visitor_mask=int(data.get("visitors",0))
	flows=counters
	picks=pick_counts
	ground=tiles
	decor=furniture
	pots=flowers
	kinds=species
	seeds=varieties
	pines=trees
	upgrades=levels
	finishes=colors
	home_cell=house
	cents=int(data.cash)
	last_income=int(data.time)
	active_seconds=int(data.active_seconds) if version>=5 else 0
	away_windows=int(data.away_windows) if version>=5 else 0
	harvested=int(data.harvests)
	goal_ready=data.goal_ready
	goal_claimed=data.goal_claimed
	look=data.look if version>=5 else "neutral"
	pronouns=data.pronouns if version>=5 else "they/them"
	# Count mature layouts once when upgrading a legacy save, even if most earnings
	# were idle and the player has comparatively few manual or worker harvests.
	xp=int(data.xp) if version>=5 else maxi(harvested,maxi(0,ground.size()-8)+maxi(0,pots.size()-1)*2)
	catalog=int(data.catalog) if version>=5 else 0
	if goal_claimed and pots.size()>=2: catalog |= 1
	if kinds.values().has("pansy"): catalog |= 2
	if not pines.is_empty(): catalog |= 4
	return true
