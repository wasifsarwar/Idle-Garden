extends SceneTree

const Garden=preload("res://scripts/garden.gd")
const Models=preload("res://scripts/models.gd")
const Hud=preload("res://scripts/hud.gd")
const PLANT:=Vector2i(0,1)
const MOVE_TO:=Vector2i(1,1)
var failures:=0
var selected_tool:=""

func check(condition:bool,message:String) -> void:
	if not condition:
		push_error(message)
		failures+=1

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var art:=Models.new()
	var board:=Node3D.new()
	for seed:String in Garden.SEEDS:
		var packet:Dictionary=Garden.SEEDS[seed]
		var garden:=Garden.new()
		garden.start(100)
		garden.cents=100000
		garden.xp=int(Garden.LEVEL_XP[int(packet.level)-1])-1
		check(not garden.buy(seed,PLANT,100) and garden.cents==100000,seed+" stays locked")
		garden.harvest(Garden.START_POT,103)
		check(garden.buy(seed,PLANT,103),seed+" unlocks on a real harvest")
		check(garden.flower_id(PLANT)==seed and garden.species_name(PLANT)==packet.name,seed+" displays its name")
		check(garden.species_id(PLANT)==packet.family,seed+" keeps its verified earnings family")
		check(garden.flows.buy==Garden.PRICES[Garden.SPECIES[packet.family].tool],seed+" uses its family price")
		check(garden.bloom_time(PLANT)==packet.seconds,seed+" has its own bloom time")
		for level in range(2,Garden.MAX_POT_LEVEL+1):
			check(garden.upgrade_pot(PLANT,103),seed+" can upgrade")
		var minimum:=int(Garden.SPECIES[packet.family].time)-4
		check(garden.bloom_time(PLANT)==minimum,seed+" respects the minimum verified bloom time")
		var ready:=int(garden.pots[PLANT])
		check(garden.move_pot(PLANT,MOVE_TO),seed+" moves")
		var copy:=Garden.new()
		check(copy.decode(garden.encode()),seed+" reloads")
		check(copy.flower_id(MOVE_TO)==seed and copy.pot_level(MOVE_TO)==5 and int(copy.pots[MOVE_TO])==ready,seed+" persists name, level and bloom")
		check(copy.harvest(MOVE_TO,ready) and copy.picks[packet.family]==5,seed+" accounts for one upgraded harvest")
		var invalid:Dictionary=JSON.parse_string(copy.encode())
		invalid.seeds=[[Garden.START_POT.x,Garden.START_POT.y,seed]]
		check(not copy.decode(JSON.stringify(invalid)) and copy.flower_id(MOVE_TO)==seed,seed+" rejects a mismatched wallet family atomically")
		check(copy.remove_item(MOVE_TO,true,ready) and copy.seeds.is_empty() and copy.flows.sell==int(Garden.PRICES[seed])/2,seed+" sells cleanly")
		var plant:=art.planter(board,MOVE_TO,seed,5)
		check(art.baked.has("flower/"+seed) and plant.get_child_count()==1,seed+" has a baked flower mesh")
	board.free()
	var legacy:=Garden.new()
	legacy.start(100)
	var saved:Dictionary=JSON.parse_string(legacy.encode())
	saved.version=5
	saved.erase("seeds")
	check(legacy.decode(JSON.stringify(saved)) and legacy.flower_id(Garden.START_POT)=="daisy","existing gardens keep their flowers")
	var hud:=Hud.new()
	root.add_child(hud)
	hud.tool_selected.connect(func(tool:String): selected_tool=tool)
	hud.set_garden(legacy)
	hud.categories.Flowers.pressed.emit()
	hud.tools["Seed packets"].pressed.emit()
	check(hud.open_category=="Seed packets" and hud.tools.poppy.disabled,"the catalog reveals the locked packet shelf")
	legacy.xp=72
	hud.set_garden(legacy)
	check(not hud.tools.lavender.disabled and hud.tools.bluebell.disabled,"packets follow the displayed garden level")
	check(hud.tool_captions.lavender.text.contains("12s") and hud.tool_captions.lavender.text.contains("$8 per bloom"),"packet shows growth and payout before purchase")
	hud.tools.lavender.pressed.emit()
	check(selected_tool=="lavender" and hud.open_category=="","choosing a packet equips it for planting")
	hud.free()
	if failures==0: print("Seed packets passed unlock, bloom, economy, visual, move, upgrade, sale and migration checks.")
	quit(1 if failures else 0)
