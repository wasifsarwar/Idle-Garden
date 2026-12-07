extends SceneTree

const Garden=preload("res://scripts/garden.gd")
const Island=preload("res://scripts/island.gd")
const Furnishings=preload("res://scripts/furnishings.gd")
var failures:=0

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
	root.remove_child(game)
	game.free()
	if not failures: print("Three furnishings passed preview, purchase, inspect, turn, move, restore and resale.")
	quit(1 if failures else 0)
