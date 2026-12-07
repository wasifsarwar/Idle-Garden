extends SceneTree

const Garden=preload("res://scripts/garden.gd")
const Island=preload("res://scripts/island.gd")
var failures := 0

func check(ok:bool, message:String) -> void:
	if not ok:
		push_error(message)
		failures+=1

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var g:=Garden.new()
	g.start(100)
	var starter:=Garden.START_POT
	var bed:=Vector2i(1,1)
	check(not g.harvest(starter,102),"a bud pays nothing")
	check(g.harvest(starter,103) and not g.harvest(starter,103),"one payout per bloom")
	check(g.move_pot(starter,bed) and g.pots[bed]==110,"moving preserves growth")
	check(g.collect_goal() and not g.collect_goal(),"one path reward")
	check(g.buy("land",Vector2i(2,1),104),"adjacent land purchase")
	check(not g.buy("pot",bed,104),"occupied bed rejects placement")
	check(g.buy("pot",Vector2i(2,1),104),"second bed")
	check(g.settle(164)==120 and g.settle(164)==0,"away income applied once")
	check(g.settle(160)==0 and g.last_income==164,"backward clock")
	check(g.settle(864164)==Garden.MAX_AWAY*2,"away income cap")
	var raw:=g.encode()
	var copy:=Garden.new()
	check(copy.decode(raw) and copy.encode()==raw,"versioned round trip")
	check(not copy.decode('{"version":2}') and copy.encode()==raw,"invalid restore preserves current garden")
	var args:=OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("Pass an empty scratch directory after --")
		quit(2)
		return
	var game:=Island.new()
	game.save_directory=args[0]
	root.add_child(game)
	await process_frame
	game.garden.pots[starter]=game.now()
	game.interact(starter)
	game.select_tool("move")
	game.interact(starter)
	game.interact(bed)
	game._claim()
	game.select_tool("land")
	game.interact(Vector2i(2,1))
	game.select_tool("pot")
	game.interact(Vector2i(2,1))
	check(game.garden.pots.size()==2 and game.garden.goal_claimed,"controller opening loop")
	game.garden.pots[bed]=game.now()
	for i in 50: game._process(0.15)
	check(game.garden.harvested==2,"reachable ripe daisy is harvested by gardener")
	game.save()
	check(game.revision>1,"save reached disk")
	var balance:int=game.garden.cents
	root.remove_child(game)
	game.free()
	game=Island.new()
	game.save_directory=args[0]
	root.add_child(game)
	check(game.garden.pots.has(bed) and game.garden.pots.size()==2,"reopened layout")
	check(game.garden.cents>=balance and game.garden.goal_claimed,"reopened cash and reward")
	# A half-written latest slot must fall back to the previous completed state.
	var slot:=game.revision%2
	root.remove_child(game)
	game.free()
	var file:=FileAccess.open(args[0].path_join(Island.SAVE_NAME % slot),FileAccess.WRITE)
	file.store_string("{")
	file.close()
	game=Island.new()
	game.save_directory=args[0]
	root.add_child(game)
	check(game.garden.pots.size()==2 and game.garden.goal_claimed,"interrupted save recovery")
	# Upgrade an actual V1 slot in a separate fresh save directory.
	var legacy_dir:String=args[0].path_join("legacy")
	DirAccess.make_dir_recursive_absolute(legacy_dir)
	var legacy:=FileAccess.open(legacy_dir.path_join(Island.V1_SAVE_NAME % 1),FileAccess.WRITE)
	var v1:Dictionary=JSON.parse_string(game.garden.encode())
	v1.version=1
	for flower:Array in v1.pots: flower.resize(3)
	legacy.store_string(JSON.stringify({"revision":9,"garden":JSON.stringify(v1)}))
	legacy.close()
	var upgraded:=Island.new()
	upgraded.save_directory=legacy_dir
	root.add_child(upgraded)
	check(upgraded.revision==10 and upgraded.garden.pots.size()==2 and upgraded.garden.goal_claimed,"V1 garden survived title change")
	check(FileAccess.file_exists(legacy_dir.path_join(Island.SAVE_NAME % 0)),"upgraded slot uses current name")
	root.remove_child(upgraded)
	upgraded.free()
	var empty:=Vector2i(0,1)
	var rules:=Garden.new()
	rules.start(100)
	rules.cents=1400
	check(not rules.buy("pansy",empty,100),"pansy locked on the starter island")
	game.garden.cents=1200
	var stamp:=game.now()
	check(game.garden.buy("pansy",empty,stamp),"unlock and buy the first pansy")
	check(game.garden.income_rate()==5 and not game.garden.harvest(empty,stamp+10),"pansy rate and growth")
	check(game.garden.harvest(empty,stamp+11) and game.garden.cents==555,"pansy pays five dollars plus idle earnings")
	var mixed:=Garden.new()
	check(mixed.decode(game.garden.encode()) and mixed.pansies.has(empty),"mixed garden round trip")
	check(mixed.move_pot(empty,Vector2i(0,-1)) and mixed.pansies.has(Vector2i(0,-1)) and not mixed.pansies.has(empty),"moved pansy keeps species")
	game.rebuild()
	for c:Vector2i in game.garden.pots: game.garden.pots[c]=stamp
	var n:=game.garden.harvested
	var start:=game.camera.unproject_position(Vector3(empty.x,.50,empty.y))
	var end:=game.camera.unproject_position(Vector3(2,.50,1))
	game.sweep(start,end)
	check(game.garden.harvested==n+3,"one swipe collects all three flowers between the endpoints")
	game.sweep(end,start)
	check(game.garden.harvested==n+3,"return swipe does not pay twice")
	var grove_cell:=Vector2i(0,-1)
	check(not rules.can_place("pine",grove_cell),"unlock pines by planting a pansy")
	game.garden.cents=1800
	check(game.garden.buy("pine",grove_cell,stamp+11) and game.garden.income_rate()==7,"pine increases garden income")
	check(not game.garden.can_place("path",grove_cell) and not game.garden.can_place("pot",grove_cell),"pine reserves the tile")
	var grove:=Garden.new()
	check(grove.decode(game.garden.encode()) and grove.pines.has(grove_cell),"restore a mixed garden with pines")
	var v2:Dictionary=JSON.parse_string(grove.encode())
	v2.version=2
	v2.erase("trees")
	check(grove.decode(JSON.stringify(v2)) and grove.pines.is_empty() and not grove.pansies.is_empty(),"V1.2 migration preserves the flower species")
	var bad:Dictionary=JSON.parse_string(game.garden.encode())
	bad.trees=[[empty.x,empty.y]]
	check(not grove.decode(JSON.stringify(bad)),"reject a pine overlapping a flower")
	game.garden.cents=400
	var shore:=Vector2i(0,2)
	check(game.garden.buy("land",shore,stamp+11) and game.garden.move_item(grove_cell,shore) and game.garden.pines.has(shore) and game.garden.income_rate()==7,"moving a pine preserves idle income")
	check(not rules.can_place("cottage",grove_cell),"starter garden cannot hire a second worker")
	game.garden.cents=3600
	check(game.garden.buy("cottage",grove_cell,stamp+11) and game.garden.cents==0,"build a cottage beside a connected path")
	game.rebuild()
	check(game.workers.size()==2 and not game.garden.can_place("pot",grove_cell),"both gardeners have room to work")
	game.save()
	root.remove_child(game)
	game.free()
	game=Island.new()
	game.save_directory=args[0]
	root.add_child(game)
	check(game.workers.size()==2 and game.garden.ground.get(grove_cell)=="cottage","reopen a garden with two workers")
	print("Garden checks: ",failures," failures")
	root.remove_child(game)
	game.free()
	quit(1 if failures else 0)
