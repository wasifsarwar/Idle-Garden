extends SceneTree

const Garden=preload("res://scripts/garden.gd")
const Island=preload("res://scripts/island.gd")
const Furnishings=preload("res://scripts/furnishings.gd")
const Gardeners=preload("res://scripts/gardeners.gd")
var failures:=0
var clock:=0.0

func check(ok:bool,detail:String) -> void:
	if not ok:
		push_error(detail)
		failures+=1

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var older:=Garden.new()
	older.start(100)
	var raw:Dictionary=JSON.parse_string(older.encode())
	raw.erase("decor")
	check(older.decode(JSON.stringify(raw)) and older.decor.is_empty(),"Existing gardens keep their layout")
	for kind:String in ["fountain","coffee","lamp"]:
		raw.decor=[[0,1,kind,0]]
		raw.version=6
		check(not older.decode(JSON.stringify(raw)),"A version 6 save cannot contain a "+kind)
		raw.version=7
		check(older.decode(JSON.stringify(raw)) and older.decor[Vector2i(0,1)]==[kind,0],"A version 7 save keeps a "+kind)
	_fountain()
	_lamp()
	var args:=OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("Pass an empty scratch directory after --")
		quit(2)
		return
	var game:=Island.new()
	game.save_directory=args[0]
	root.add_child(game)
	await process_frame
	var g=game.garden
	g.cents=7000
	var source:=Vector2i(0,1)
	var dest:=Vector2i(1,1)
	var path:=Vector2i(0,0)
	var worker=game.workers[g.home_cell]
	var before_route:Array=g.walk_route()
	for kind:String in Furnishings.NAMES:
		var price:int=Garden.PRICES[kind]
		var before:int=g.cents
		game.hud._choose("Decor")
		check(game.hud.open_category=="Decor" and game.hud.tools[kind].visible,"Decor catalog contains "+kind)
		game.hud._choose(kind)
		game.interact(path)
		check(game.decor_target==Island.MISSING and g.cents==before,"No purchase or preview on pavement")
		game.interact(source)
		check(game.decor_target==source and is_instance_valid(game.decor_preview) and g.cents==before,"Free in-world purchase preview")
		game.select_tool("")
		check(not is_instance_valid(game.decor_preview) and not g.decor.has(source),"Cancel clears the preview")
		game.select_tool(kind)
		game.interact(source)
		check(game.hud.place_decor_button.is_visible_in_tree() and not game.hud.place_decor_button.disabled,"Preview offers a priced Place button")
		game.hud.place_decor_button.pressed.emit()
		check(g.decor.get(source)==[kind,0] and g.cents==before-price,"Confirmed purchase charges once")
		check(not g.can_place("pot",source) and not g.can_place("path",source),"Furniture occupies its own tile")
		game.interact(source)
		check(game.hud.sheet_mode=="decor","Tap furniture to inspect")
		game.hud._edit_decor("turn")
		check(g.decor[source][1]==1 and is_equal_approx(game.item_nodes[source].rotation.y,PI/2),"Quarter turn updates render")
		game.interact(source)
		game.hud._edit_decor("relocate")
		game.interact(dest)
		check(g.decor.get(dest)==[kind,1] and g.ground[source]=="grass","Move preserves facing and underlying land")
		var copy:=Garden.new()
		check(copy.decode(g.encode()) and copy.decor==g.decor,"Save restores orientation and type")
		var malformed:Dictionary=JSON.parse_string(g.encode())
		malformed.decor.append(malformed.decor.front())
		check(not copy.decode(JSON.stringify(malformed)) and copy.decor==g.decor,"Duplicate furnishings are rejected atomically")
		game.interact(dest)
		game.hud._edit_decor("offer_remove")
		check(game.hud.sheet_mode=="remove" and g.refund(dest)==price/2,"Removal sheet quotes half-price resale")
		game.hud._remove("sell")
		check(g.cents==before-price/2 and g.ground[dest]=="grass" and not g.decor.has(dest),"Sell keeps the tile")
	check(g.walk_route()==before_route and game.workers[g.home_cell]==worker,"Furnishing edits retain the route and worker")
	_coffee(game)
	root.remove_child(game)
	game.free()
	if not failures: print("Furnishings passed preview, purchase, inspect, turn, move, restore and resale, and fountains, lamps and coffee carts work.")
	quit(1 if failures else 0)

func _fountain() -> void:
	var g:=Garden.new()
	g.start(100)
	g.cents=100000
	var near:=Vector2i(0,1)
	var far:=Vector2i(0,-1)
	check(g.buy("pot",near,100) and g.buy("pot",far,100),"Plant two daisies")
	var ripe:int=g.pots[near]
	check(g.buy("fountain",Vector2i(1,1),100) and g.pots[near]==ripe and g.fountain_boost(near)==1 and g.fountain_boost(far)==0,"A new fountain leaves a growing flower's timer alone")
	check(g.harvest(near,ripe) and g.harvest(far,ripe),"Pick both daisies")
	check(g.pots[near]==ripe+Garden.BLOOM_SECONDS-1 and g.pots[far]==ripe+Garden.BLOOM_SECONDS,"Only the daisy beside the fountain regrows a second faster")
	check(g.buy("land",Vector2i(-1,1),ripe) and g.buy("fountain",Vector2i(-1,1),ripe) and g.bloom_time(near)==Garden.BLOOM_SECONDS-1,"A second fountain saves no extra time")
	var seedling:=Vector2i(-1,2)
	check(g.buy("land",seedling,ripe) and g.buy("pot",seedling,ripe) and g.pots[seedling]==ripe+Garden.BLOOM_SECONDS-1,"A daisy planted beside a fountain blooms a second sooner")
	for i in Garden.MAX_POT_LEVEL-1:
		check(g.upgrade_pot(near,ripe),"Upgrade the fountain-fed daisy")
	check(g.bloom_time(near)==Garden.BLOOM_SECONDS-Garden.MAX_POT_LEVEL+1 and g.fountain_boost(near)==0,"A fountain never beats the fully upgraded bloom time")

func _lamp() -> void:
	var g:=Garden.new()
	g.start(100)
	g.cents=100000
	var lit:=Vector2i(0,1)
	var dark:=Vector2i(0,-1)
	check(g.buy("pot",lit,100) and g.buy("pot",dark,100) and g.upgrade_pot(lit,100) and g.upgrade_pot(dark,100) and g.harvest(Garden.START_POT,103),"Grow two level 2 daisies and start idle income")
	var income:=g.income_rate()
	var bloom:=g.bloom_time(lit)
	check(g.buy("lamp",Vector2i(1,1),103) and g.income_rate()==income and g.bloom_time(lit)==bloom,"A lamp leaves idle income and bloom time alone")
	var ripe:int=g.pots[lit]
	var earned:int=g.flows.harvest
	var weight:int=g.picks.daisy
	check(g.harvest(lit,ripe) and g.flows.harvest-earned==600 and g.picks.daisy-weight==3,"A lit level 2 daisy pays and counts as level 3")
	check(g.harvest(dark,ripe) and g.flows.harvest-earned==1000 and g.picks.daisy-weight==5,"Its unlit twin pays as level 2")
	check(g.buy("land",Vector2i(1,-1),ripe) and g.move_item(Vector2i(1,1),Vector2i(1,-1)),"Move the lamp beside the other daisy")
	check(g.flower_value(lit)==400 and g.flower_value(dark)==600 and g.harvest_value(dark,3)==800,"The light follows the lamp")
	check(g.buy("land",Vector2i(0,-2),ripe) and g.buy("lamp",Vector2i(0,-2),ripe) and g.flower_value(dark)==600,"A second lamp adds no extra level")

# Runs the gardeners in 10 ms ticks until the condition holds and returns the time taken.
func wait_until(game:Island,condition:Callable) -> float:
	var start:=clock
	while not condition.call() and clock-start<40:
		clock+=.01
		game.gardeners.advance(.01,clock,game.now())
	return clock-start

# The gardener strolls the starter sidewalk, passing (0,0) on every other step.
func _coffee(game:Island) -> void:
	var g:=game.garden
	var worker=game.workers[g.home_cell]
	var cart:=Vector2i(0,-1)
	var walking:=func(): return not worker.route.is_empty()
	var standing:=func(): return worker.route.is_empty()
	var beside_cart:=func(): return worker.cell==Vector2i.ZERO and worker.route.is_empty()
	clock=game.elapsed
	wait_until(game,beside_cart)
	wait_until(game,walking)
	var plain:float=worker.duration
	g.cents+=Garden.PRICES.coffee
	check(g.buy("coffee",cart,game.now()),"Place a coffee cart beside the sidewalk")
	wait_until(game,beside_cart)
	check(absf(wait_until(game,walking)-Gardeners.COFFEE_PAUSE)<.03,"A gardener stepping beside the cart stops for coffee")
	check(is_equal_approx(worker.duration,plain*Gardeners.COFFEE_PACE),"After coffee each step is quicker")
	wait_until(game,beside_cart)
	var refreshed:=clock
	check(wait_until(game,walking)<.03 and worker.duration<plain,"Passing the cart again while energized keeps walking")
	check(g.remove_item(cart,true,game.now()),"Sell the coffee cart")
	wait_until(game,func(): return clock>=refreshed+Gardeners.COFFEE_SECONDS-1)
	wait_until(game,standing)
	wait_until(game,walking)
	var late:float=worker.duration
	wait_until(game,func(): return clock>=refreshed+Gardeners.COFFEE_SECONDS)
	wait_until(game,standing)
	wait_until(game,walking)
	check(late<plain and is_equal_approx(worker.duration,plain),"The boost lasts thirty seconds after the last cup")
