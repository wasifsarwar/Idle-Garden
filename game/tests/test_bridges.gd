extends SceneTree

const Garden=preload("res://scripts/garden.gd")
const Island=preload("res://scripts/island.gd")
const Visitors=preload("res://scripts/butterflies.gd")
# The starter sidewalk ends at (1,0). Two bridges lead from it to an islet.
const ENTRANCE:=Vector2i(-1,0)
const SHORE:=Vector2i(2,0)
const SPAN:=Vector2i(3,0)
const ISLET:=Vector2i(4,0)
var failures:=0

func check(ok:bool,detail:String) -> void:
	if not ok:
		push_error(detail)
		failures+=1

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	_placement()
	_starter_goal()
	_saves()
	var args:=OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("Pass an empty scratch directory after --")
		quit(2)
		return
	await _gardener(args[0])
	await _corner_bridge(args[0].path_join("corner"))
	if not failures: print("Bridges passed unlock, placement, routing, resale, rescue, race and save checks.")
	quit(1 if failures else 0)

func opened(stamp:int) -> Garden:
	var g:=Garden.new()
	g.start(stamp)
	g.cents=100000
	g.xp=int(Garden.LEVEL_XP[Garden.BRIDGE_LEVEL-1])
	return g

func _placement() -> void:
	var g:=opened(100)
	g.xp-=1
	g.catalog=7
	check(not g.unlocked("bridge") and not g.buy("bridge",SHORE,100) and g.cents==100000,"bridges stay locked below level three")
	check(g.harvest(Garden.START_POT,103) and g.garden_level()==Garden.BRIDGE_LEVEL,"a harvest reaches level three")
	for cell:Vector2i in [SHORE,Vector2i(2,1),Vector2i(-1,-2)]:
		check(g.can_place("bridge",cell),"water beside a sidewalk, grass or house takes a bridge at "+str(cell))
	for cell:Vector2i in [Vector2i(1,0),Vector2i(1,1),Garden.HOME,Vector2i(3,3),Vector2i(2,-1)]:
		check(not g.can_place("bridge",cell),"no bridge on land or on water away from the island at "+str(cell))
	var cash:=g.cents
	check(g.buy("bridge",SHORE,103) and g.ground[SHORE]=="bridge" and cash-g.cents==600 and g.flows.buy==600,"a bridge costs $6")
	for tool:String in ["pot","pansy","pine","cottage","path","land","bridge","bench","lamp","grass_rose","path_brick","move"]:
		check(not g.can_place(tool,SHORE),"a bridge cannot take "+tool)
	check(not g.movable(SHORE) and not g.move_item(Garden.START_POT,SHORE),"a bridge neither moves nor holds a moved pot")
	check(g.buy("bridge",SPAN,103) and g.buy("land",ISLET,103) and g.buy("pot",ISLET,103),"bridges extend from bridges, and land can be bought beyond them")
	g.pots[ISLET]=103
	var trip:=g.closest_harvest(ENTRANCE,103)
	check(trip.get("pot")==ISLET and trip.get("path")==[ENTRANCE,Vector2i.ZERO,Vector2i(1,0),SHORE,SPAN],"gardeners route across bridges to the flowers beside them")
	check(g.walk_route().has(SPAN) and not Visitors.habitats(g).has(0),"bridges join the walk but butterflies still need a sidewalk")
	cash=g.cents
	check(g.refund(SHORE)==300 and g.remove_item(SHORE,103) and g.cents-cash==300 and g.flows.sell==300,"selling a bridge refunds $3")
	check(not g.ground.has(SHORE) and g.closest_harvest(ENTRANCE,103).is_empty(),"the sold bridge returns to water and cuts off the islet")
	var reach:=opened(100)
	for x in range(SHORE.x,Garden.BOUND+1):
		check(reach.buy("bridge",Vector2i(x,0),100),"bridges reach the island edge")
	check(not reach.can_place("bridge",Vector2i(Garden.BOUND+1,0)),"bridges stay inside the 13 × 13 island")

func _starter_goal() -> void:
	var g:=opened(100)
	var span:=Vector2i(2,1)
	var landing:=Vector2i(3,1)
	check(g.buy("bridge",span,100) and g.buy("land",landing,100) and g.move_pot(Garden.START_POT,landing) and not g.goal_ready,"a bridge the gardener cannot reach does not count for the starter goal")
	check(g.buy("bridge",SHORE,100) and g.move_pot(landing,Garden.START_POT) and g.goal_ready and g.collect_goal(),"moving the starter pot beside a bridge joined to the house earns the reward")

func _saves() -> void:
	var g:=opened(100)
	var copy:=Garden.new()
	var older:Dictionary=JSON.parse_string(g.encode())
	older.version=6
	check(copy.decode(JSON.stringify(older)) and copy.ground==g.ground,"a version 6 garden without bridges still opens")
	check(g.buy("bridge",SHORE,100) and g.buy("bridge",SPAN,100),"build two bridges")
	var raw:=g.encode()
	check(copy.decode(raw) and copy.encode()==raw and copy.ground.get(SPAN)=="bridge","bridges survive a version 7 round trip")
	older=JSON.parse_string(raw)
	older.version=6
	check(not copy.decode(JSON.stringify(older)) and copy.encode()==raw,"a version 6 save cannot contain a bridge")
	for addition:Array in [["finishes",[SHORE.x,SHORE.y,"path_brick"]],["finishes",[SHORE.x,SHORE.y,"grass_rose"]],
			["pots",[SHORE.x,SHORE.y,100,"daisy"]],["trees",[SHORE.x,SHORE.y]],["decor",[SHORE.x,SHORE.y,"bench",0]]]:
		var occupied:Dictionary=JSON.parse_string(raw)
		occupied[addition[0]].append(addition[1])
		check(not copy.decode(JSON.stringify(occupied)) and copy.encode()==raw,"a saved bridge cannot hold "+str(addition[1]))

func _gardener(directory:String) -> void:
	var game:=Island.new()
	game.save_directory=directory
	root.add_child(game)
	await process_frame
	var g:=game.garden
	var worker=game.workers[g.home_cell]
	g.cents=100000
	g.xp=int(Garden.LEVEL_XP[Garden.BRIDGE_LEVEL-1])
	for purchase:Array in [["bridge",SHORE],["bridge",SPAN],["land",ISLET],["pot",ISLET]]:
		check(g.buy(purchase[0],purchase[1],game.now()),"buy %s at %s" % purchase)
	game.rebuild()
	var picked:=g.harvested
	g.pots[ISLET]=game.now()
	for i in 60:
		game._process(.15)
		if g.harvested>picked: break
	check(g.harvested==picked+1 and worker.cell==SPAN,"the gardener crosses both bridges to pick the islet flower")
	check(g.remove_item(SHORE,game.now()),"sell the bridge behind the gardener")
	game.rebuild()
	game._process(.15)
	var spot:=Vector2i(roundi(worker.model.position.x),roundi(worker.model.position.z))
	check(worker.cell==g.home_cell and g.ground.has(spot),"a gardener stranded beyond a sold bridge returns to the door")
	g.pots[ISLET]=game.now()
	for i in 40: game._process(.15)
	check(g.harvested==picked+1 and g.walkway(worker.cell),"the gardener keeps to the mainland while the islet is cut off")
	check(g.buy("bridge",SHORE,game.now()),"rebuild the bridge")
	game.rebuild()
	for i in 60:
		game._process(.15)
		if worker.cell==SPAN and worker.route.is_empty(): break
	check(worker.target==ISLET,"the gardener reaches the ripe islet flower")
	# The player picks first, so the gardener's next look finds nothing ripe.
	var paid:int=g.flows.harvest
	game.interact(ISLET)
	for i in 20: game._process(.15)
	check(g.harvested==picked+2 and g.flows.harvest==paid+g.flower_value(ISLET),"a player and gardener racing for one flower are paid once")
	game.save()
	root.remove_child(game)
	game.free()
	game=Island.new()
	game.save_directory=directory
	root.add_child(game)
	check(game.garden.ground.get(SHORE)=="bridge" and game.garden.walk_route().has(SPAN),"a reopened garden keeps its bridges on the walk")
	root.remove_child(game)
	game.free()

# The gardener begins on the south sidewalk. This route leaves the north door,
# turns east over water and ends at a grass landing that the player must pave.
func _corner_bridge(directory:String) -> void:
	var game:=Island.new()
	game.save_directory=directory
	root.add_child(game)
	await process_frame
	var g:=game.garden
	var worker=game.workers[g.home_cell]
	var stamp:=game.now()
	var north:=Garden.HOME+Vector2i.UP
	var corner:=north+Vector2i.UP
	var landing:=corner+Vector2i.RIGHT
	var flower:=landing+Vector2i.RIGHT
	g.cents=100000
	g.xp=int(Garden.LEVEL_XP[Garden.BRIDGE_LEVEL-1])
	g.pots[Garden.START_POT]=stamp+1000
	for purchase:Array in [["bridge",north],["bridge",corner],["land",landing],["land",flower],["pot",flower]]:
		check(g.buy(purchase[0],purchase[1],stamp),"build the corner crossing: %s at %s" % purchase)
	g.pots[flower]=stamp
	game.rebuild()
	var initial:=g.harvested
	for i in 40: game._process(.15)
	check(g.harvested==initial,"the gardener cannot use grass or harvest diagonally across a corner")
	check(g.buy("path",landing,stamp),"pave the far bank")
	game.rebuild()
	_check_inspector(game,flower,true)
	for i in 40: game._process(.15)
	check(g.harvested==initial,"walkways at different doors need a continuous outside route")
	for cell:Vector2i in [ENTRANCE+Vector2i.LEFT, Garden.HOME+Vector2i.LEFT, north+Vector2i.LEFT]:
		check(g.buy("bridge",cell,stamp),"connect the mainland sidewalk to the northern bridge at %s" % cell)
	game.rebuild()
	g.pots[flower]=stamp+1000
	_check_inspector(game,flower,false)
	g.pots[flower]=stamp
	var crossed:=[]
	for i in 120:
		game._process(.15)
		if worker.cell in [north,corner,landing] and not crossed.has(worker.cell):
			crossed.append(worker.cell)
		if g.harvested>initial: break
	check(crossed==[north,corner,landing] and g.harvested==initial+1,
		"the resident follows the exterior walkway, crosses the turning bridge and harvests from the paved landing")
	root.remove_child(game)
	game.free()

func _check_inspector(game:Island,cell:Vector2i,expect_hint:bool) -> void:
	game.hud.inspect(cell,game.garden,game.now())
	var found:=false
	for child in game.hud.sheet_body.get_children():
		if child is Label and child.text.begins_with("Out of reach."):
			found=true
	check(found==expect_hint,"inspection explains an unreachable flower and clears the hint once connected")
	game.hud.close_panels()
