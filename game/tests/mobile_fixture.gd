extends SceneTree

const Island=preload("res://scripts/island.gd")
const Garden=preload("res://scripts/garden.gd")
var game
var result := {"screens":{},"world":{}}

func _initialize() -> void:
	call_deferred("run")

func active_hud() -> Node:
	return game.hud.overlay if game.hud.overlay.visible else game.hud.frame

func screen(container:Node=null) -> Dictionary:
	var buttons:={}
	var active := container if container else active_hud()
	for node in active.find_children("*","BaseButton",true,false):
		var b:=node as BaseButton
		if not b.is_visible_in_tree(): continue
		var title:String=b.accessibility_name
		if title.is_empty() and b is Button: title=b.text
		if title.is_empty(): title=b.tooltip_text
		var where:=b.get_global_rect().get_center().round()
		buttons[title]=[int(where.x),int(where.y)]
	return buttons

func press(caption:String) -> bool:
	for node in active_hud().find_children("*","Button",true,false):
		var b:=node as Button
		if b.is_visible_in_tree() and not b.disabled:
			if b.text.begins_with(caption) or b.accessibility_name.begins_with(caption):
				b.pressed.emit()
				return true
	return false

func coords(key:String,cell:Vector2i,y:float) -> void:
	var p:Vector2=game.camera.unproject_position(Vector3(cell.x,y,cell.y))
	result.world[key]=[roundi(p.x),roundi(p.y)]

func fresh(stamp:int) -> Dictionary:
	var snapshot:={"version":4,"harvests":82,"cash":30000,"time":stamp,
		"goal_ready":true,"goal_claimed":true,"ground":[],"pots":[],"trees":[]}
	for x in range(-3,4):
		for y in range(-3,4):
			var c:=Vector2i(x,y)
			var kind:="home" if c==Garden.HOME else "path" if y==0 else "grass"
			snapshot.ground.append([x,y,kind])
			if kind=="grass" and y!=2 and (x+y)%2==0:
				snapshot.pots.append([x,y,stamp+3600,"pansy" if x%2==0 else "daisy"])
	snapshot.trees.append([0,2])
	return snapshot

# Recreate the flowerbed shard's finishing layout through the real game rules.
# This lets the landscaping shard start independently and still check a mixed save.
func planted_island(legacy: Dictionary, stamp: int) -> Dictionary:
	var board := Garden.new()
	if not board.decode(JSON.stringify(legacy)):
		return {}
	if not board.upgrade_pot(Vector2i(0, -2), stamp):
		return {}
	for placement in [
		["grass_rose", Vector2i(0, -2)], ["path_brick", Vector2i(2, 0)],
		["tulip", Vector2i(1, 2)], ["sunflower", Vector2i(2, 2)]
	]:
		if not board.buy(placement[0], placement[1], stamp):
			return {}
	return JSON.parse_string(board.encode())

func settle_layout() -> void:
	await process_frame
	await process_frame
	game.hud.layout()
	await process_frame
	game.hud.layout()
	await process_frame

# The landscaping playtest sells two daisies together after building the cottage
# and selling the pine. Each tap must reach its pot in that planted garden and
# stay clear of the controls the selection shows.
func record_selection() -> bool:
	var shown:String=game.garden.encode()
	var cells:Array[Vector2i]=[Vector2i(3,1),Vector2i(3,-1)]
	game.garden.decode(JSON.stringify(result.planted))
	game.garden.ground[Vector2i(-1,2)]="cottage"
	game.garden.pines.erase(Vector2i(0,2))
	game.rebuild()
	game.select_tool("select")
	await settle_layout()
	result.screens.select_empty=screen()
	for i in cells.size():
		coords("select_%d" % i,cells[i],.4)
		var at:=Vector2(result.world["select_%d" % i][0],result.world["select_%d" % i][1])
		if game.pick_cell(at,true)!=cells[i] or game._over_controls(at): return false
		game.interact(cells[i])
	await settle_layout()
	result.screens.selection=screen()
	for i in cells.size():
		if game._over_controls(Vector2(result.world["select_%d" % i][0],result.world["select_%d" % i][1])): return false
	press("Actions")
	await settle_layout()
	result.screens.batch=screen()
	press("Sell 2")
	await settle_layout()
	result.screens.batch_sale=screen()
	var ready:bool=result.screens.batch_sale.has("Sell 2 for $8") and game.selected.size()==2
	game.hud.close_panels()
	game.reset_tool()
	game.garden.decode(shown)
	game.rebuild()
	game.update_hud()
	await settle_layout()
	return ready

func run() -> void:
	var args:=OS.get_cmdline_user_args()
	root.size=Vector2i(420,760)
	game=Island.new()
	game.save_directory=args[0]
	root.add_child(game)
	await settle_layout()
	result.screens.opening=screen()
	for category:String in ["Edit","Ground","Flowers","Buildings"]:
		press(category)
		await settle_layout()
		result.screens[category.to_lower()]=screen()
		press(category)
		await settle_layout()
	coords("starter",Garden.START_POT,.62)
	coords("bed",Vector2i(1,1),0)
	coords("bed_flower",Vector2i(1,1),.50)
	coords("invalid_drop",Vector2i(-1,0),0)
	game.garden.pots[Garden.START_POT]=game.now()
	game.garden.harvest(Garden.START_POT,game.now())
	game.garden.move_pot(Garden.START_POT,Vector2i(1,1))
	game.rebuild()
	game.update_hud()
	await settle_layout()
	result.screens.reward=screen()
	game.garden.collect_goal()
	game.select_tool("land")
	await settle_layout()
	result.screens.active=screen()
	coords("shore_first",Vector2i(2,1),-.345)
	game.interact(Vector2i(2,1))
	coords("shore_next",Vector2i(2,0),-.345)
	game.reset_tool()
	game._frame_camera()
	coords("purchased",Vector2i(2,1),0)
	game.hud._choose("postcard")
	await settle_layout()
	result.screens.postcard=screen(game.postcard.controls)
	game.postcard.close()
	var stamp: int = game.now()
	result["legacy"] = fresh(stamp)
	result["planted"] = planted_island(result.legacy, stamp)
	if result.planted.is_empty():
		push_error("Could not prepare the planted island for the landscaping playtest")
		quit(1)
		return
	var loaded:bool=game.garden.decode(JSON.stringify(result.legacy))
	if not loaded:
		push_error("Mature V2 fixture failed to migrate")
		quit(1)
		return
	game.rebuild()
	game.update_hud()
	await settle_layout()
	coords("mature_home",Garden.HOME,.6)
	coords("mature_pansy",Vector2i(0,-2),.46)
	coords("mature_empty",Vector2i(1,2),0)
	coords("mature_empty_two",Vector2i(2,2),0)
	coords("mature_under_pansy",Vector2i(0,-2),0)
	coords("mature_path",Vector2i(2,0),0)
	coords("mature_cottage",Vector2i(-1,2),0)
	coords("mature_pine",Vector2i(0,2),.55)
	press("Flowers")
	await settle_layout()
	result.screens.mature_flowers=screen()
	press("Flowers")
	await settle_layout()
	press("Buildings")
	await settle_layout()
	result.screens.mature_buildings=screen()
	press("Buildings")
	await settle_layout()
	for category in ["Seed packets","Decor"]:
		game.hud._show_category(category)
		await settle_layout()
		result.screens[category]=screen()
	game.hud._show_category("")
	await settle_layout()
	game.interact(Vector2i(0,-2))
	await settle_layout()
	result.screens.inspection=screen()
	press("Upgrade")
	await settle_layout()
	result.screens.upgraded=screen()
	game.hud.close_panels()
	game.hud.show_avatar()
	await settle_layout()
	result.screens.avatar=screen()
	game.hud.close_panels()
	game.hud.confirm_removal(Vector2i(0,2),game.garden,"remove")
	await settle_layout()
	result.screens.removal=screen()
	game.hud.close_panels()
	if not await record_selection():
		push_error("Could not prepare the pot selection taps")
		quit(1)
		return
	press("Ground")
	press("Grass colors")
	await settle_layout()
	result.screens.colors=screen()
	game.hud.close_panels()
	press("Ground")
	press("Paving finishes")
	await settle_layout()
	result.screens.paving=screen()
	game.hud.close_panels()
	for cell in [Vector2i(-4,0),Vector2i(0,-4),Vector2i(0,4)]:
		if game.mode!="land": game.select_tool("land")
		coords("edge_%d_%d"%[cell.x,cell.y],cell,-.345)
		game.interact(cell)
	# Two bridges continue the sidewalk row east to a one-tile islet. Each purchase reframes
	# the camera, so every tap position is recorded just before its matching interaction.
	game.select_tool("bridge")
	coords("bridge_first",Vector2i(4,0),-.345)
	game.interact(Vector2i(4,0))
	coords("bridge_next",Vector2i(5,0),-.345)
	game.interact(Vector2i(5,0))
	game.select_tool("land")
	coords("islet_land",Vector2i(6,0),-.345)
	game.interact(Vector2i(6,0))
	game.reset_tool()
	game._frame_camera()
	coords("islet_pot",Vector2i(6,0),0)
	if [4,5,6].map(func(x:int): return game.garden.ground.get(Vector2i(x,0)))!=["bridge","bridge","grass"]:
		push_error("Could not build the bridge route to the islet")
		quit(1)
		return
	var output:=FileAccess.open(args[1],FileAccess.WRITE)
	output.store_string(JSON.stringify(result))
	output.close()
	game.free()
	quit()
