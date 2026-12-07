extends SceneTree

const Island = preload("res://scripts/island.gd")
const Garden = preload("res://scripts/garden.gd")
var game := Island.new()
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(condition:bool,description:String) -> void:
	if condition: return
	failures+=1
	push_error(description)

func point(x:int,y:int) -> Vector2:
	return game.camera.unproject_position(Vector3(x,0,y))

func touch(contact:bool,position:Vector2,index:=0,cancel:=false) -> void:
	var event:=InputEventScreenTouch.new()
	event.index=index
	event.pressed=contact
	event.position=position
	event.canceled=cancel
	root.push_input(event,true)

func drag(position:Vector2) -> void:
	var event:=InputEventScreenDrag.new()
	event.index=0
	event.position=position
	root.push_input(event,true)

func mouse_button(contact:bool,position:Vector2) -> void:
	var event:=InputEventMouseButton.new()
	event.button_index=MOUSE_BUTTON_LEFT
	event.pressed=contact
	event.position=position
	root.push_input(event,true)

func run() -> void:
	root.size=Vector2i(420,760)
	var args:=OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("Pass an isolated save directory after --")
		quit(1)
		return
	game.save_directory=args[0]
	root.add_child(game)
	await process_frame
	var garden:=game.garden
	garden.start(game.now())
	garden.cents=1000
	var bloom:int=garden.pots[Garden.START_POT]
	for x in range(-2,3):
		garden.ground[Vector2i(x,2)]="grass"
	game.rebuild()
	game.select_tool("grass_lagoon")
	await process_frame
	var a:=point(-2,2)
	var b:=point(2,2)
	touch(true,a)
	drag(b)
	drag(a)
	check(game.brushing and game.brush_cells.size()==5,"a full sweep previews five distinct tiles, including beneath the pot")
	check(garden.cents==1000 and garden.finishes.is_empty(),"paint previews leave money and saved terrain untouched")
	touch(false,a)
	check(garden.finishes.size()==5 and garden.cents==0 and garden.flows.buy==1000,"revisiting tiles in a stroke debits each exactly once")
	check(garden.pots[Garden.START_POT]==bloom and garden.harvested==0,"brushing an occupied tile preserves the flower")
	check(game.mode=="grass_lagoon","the brush stays selected for the next stroke")
	garden.cents=200
	game.select_tool("grass_honey")
	touch(true,a)
	drag(b)
	check(game.brush_full and game.brush_cells.size()==2,"preview is limited to affordable tiles")
	touch(false,b)
	check(garden.finishes[Vector2i(-2,2)]=="grass_honey" and garden.finishes[Vector2i(0,2)]=="grass_lagoon" and garden.cents==0,"only the affordable part of a stroke commits")
	garden.cents=1000
	game.select_tool("grass_russet")
	touch(true,a)
	drag(b)
	touch(true,b+Vector2(10,0),1)
	touch(false,b+Vector2(10,0),1)
	touch(false,b)
	check(garden.cents==1000 and not garden.finishes.values().has("grass_russet") and not game.brushing,"a second finger cancels paint before navigation")
	touch(true,a)
	drag(b)
	touch(false,b,0,true)
	check(not game.brushing and garden.cents==1000,"a canceled device gesture costs nothing")
	touch(true,a)
	touch(false,a)
	check(game.finish_preview==Vector2i(-2,2) and garden.cents==1000,"a single tap previews a finish")
	touch(true,a)
	touch(false,a)
	check(garden.finishes[Vector2i(-2,2)]=="grass_russet" and garden.cents==800,"a second tap confirms the preview")
	game.select_tool("path_seaglass")
	mouse_button(true,point(-1,0))
	var motion:=InputEventMouseMotion.new()
	motion.position=point(1,0)
	root.push_input(motion,true)
	mouse_button(false,point(1,0))
	check(garden.finishes.get(Vector2i(0,0))=="path_seaglass" and garden.finishes.get(Vector2i(1,0),"")=="" and garden.cents==200,"a desktop paving stroke uses the same budget and touch rules")
	check(garden.buy("path_sandstone",Vector2i(1,0),game.now()),"sandstone applies to a sidewalk")
	var restored:=Garden.new()
	check(restored.decode(garden.encode()) and restored.finishes==garden.finishes,"new finishes and brush purchases restore from a save")
	print("Palette and brush checks: ",failures," failures")
	quit(1 if failures else 0)
