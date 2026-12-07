extends SceneTree
# This fixture runs against both the V2 source and the current game.
const Island=preload("res://scripts/island.gd")
const Garden=preload("res://scripts/garden.gd")
var game

func _initialize() -> void:
	call_deferred("run")

func point(pos: Vector3) -> Array:
	var p:Vector2=game.camera.unproject_position(pos)
	return [roundi(p.x),roundi(p.y)]

func center(control:Control) -> Array:
	var p:=control.get_global_rect().get_center()
	return [roundi(p.x),roundi(p.y)]

func choose(key:String,group:String) -> Array:
	var buttons:=[]
	if game.hud.has_method("_show_category"):
		buttons.append(center(game.hud.categories[group]))
		game.hud.call("_show_category",group)
		await process_frame
		await process_frame
	buttons.append(center(game.hud.tools[key]))
	if game.hud.has_method("_leave_category"): game.hud.call("_leave_category")
	await process_frame
	return buttons

func sample(dense:bool,directory:String) -> Dictionary:
	var now:=int(Time.get_unix_time_from_system())
	game=Island.new()
	game.save_directory=directory
	root.add_child(game)
	await process_frame
	var base:=Garden.new()
	base.start(now)
	var simple:Dictionary=JSON.parse_string(base.encode())
	var raw:={"version":4,"trees":[],"cash":30000,"time":now,"harvests":12,
		"goal_ready":true,"goal_claimed":true,"ground":simple.ground,"pots":[[2,2,now+600,"daisy"]]}
	if dense:
		raw.ground=[]
		for x in range(-3,4):
			for z in range(-3,4):
				var c:=Vector2i(x,z)
				if c==Vector2i(2,1): continue
				var tile:="home" if c==Garden.HOME else "path" if z==0 else "grass"
				raw.ground.append([x,z,tile])
				if tile!="grass" or c in [Vector2i(2,2),Vector2i(1,1),Vector2i(0,1)]: continue
				if (x+z)%5==0: raw.trees.append([x,z])
				else: raw.pots.append([x,z,now+600,"pansy"])
	assert(game.garden.decode(JSON.stringify(raw)))
	game.rebuild()
	game.update_hud()
	await process_frame
	await process_frame
	var s:={"save":raw,"from":point(Vector3(2,.42,2)),"to":point(Vector3(1,0,1))}
	s["pot"]=await choose("pot","Flowers")
	s["plant"]=point(Vector3(0,0,1))
	s["land"]=await choose("land","Ground")
	game.select_tool("land")
	s["shore"]=point(Vector3(2,-.345,1))
	root.remove_child(game)
	game.free()
	return s

func run() -> void:
	var args:=OS.get_cmdline_user_args()
	root.size=Vector2i(420,760)
	var result:={}
	for category:String in ["starter","populated"]:
		var dir:String=args[0].path_join(category)
		DirAccess.make_dir_recursive_absolute(dir)
		result[category]=await sample(category=="populated",dir)
	var output:=FileAccess.open(args[1],FileAccess.WRITE)
	output.store_string(JSON.stringify(result))
	output.close()
	quit()
