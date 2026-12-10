extends SceneTree

const Island = preload("res://scripts/island.gd")
const Postcard = preload("res://scripts/postcard.gd")
var failures := 0

func check(value:bool,what:String) -> void:
	if not value:
		push_error(what)
		failures += 1

func _initialize() -> void:
	call_deferred("run")

func check_framed(game,what:String) -> void:
	var region:Rect2=game.postcard.card_rect()
	var interior:=region.grow(-maxf(4,region.size.x*.035)-6)
	var clipped:=0
	for parent:Node3D in [game.board,game.gardeners]:
		for mesh:MeshInstance3D in parent.find_children("*","MeshInstance3D",true,false):
			if not mesh.is_visible_in_tree() or not mesh.mesh: continue
			for corner in 8:
				var point:=mesh.global_transform*mesh.get_aabb().get_endpoint(corner)
				if not interior.has_point(game.camera.unproject_position(point)):
					clipped+=1
	check(clipped==0,"%s: all model corners fit inside the postcard paper (%d clipped)" % [what,clipped])

func run() -> void:
	var temp:=DirAccess.create_temp("sprout-postcard")
	root.size=Vector2i(420,760)
	var game:=Island.new()
	game.save_directory=temp.get_current_dir()
	root.add_child(game)
	await process_frame
	game.select_tool("land")
	game.zoom_factor=1.55
	game.view_pan=Vector3(.12,0,.10)
	game._frame_camera()
	var before:=game.garden.encode()
	var pan:=game.view_pan
	var camera_pose:=game.camera.transform
	game.hud._toggle_category("Edit")
	game.hud._choose("postcard")
	var card=game.postcard
	check(card.visible and not game.hud.ui.visible and not game.marks.visible,"Edit opens a clean composition")
	check(game.mode=="land","active building tool retained")
	check_framed(game,"Zoomed and panned starter on a portrait phone")
	var fitted_zoom:float=game.zoom_factor
	var fitted_pan:Vector3=game.view_pan
	card.pan(Vector2(200,330),Vector2(220,345))
	check(not game.view_pan.is_equal_approx(fitted_pan),"postcard drags pan the garden")
	var wheel:=InputEventMouseButton.new()
	wheel.button_index=MOUSE_BUTTON_WHEEL_UP
	wheel.pressed=true
	wheel.position=Vector2(200,360)
	card.world_input(wheel)
	check(game.zoom_factor>fitted_zoom,"postcard zoom is relative to the fitted composition")
	var seen:={}
	for i in 3:
		seen[card.frame_button.text]=true
		card.cycle_frame()
	check(seen.size()==3,"three distinct frames")
	var shade:=Color("124455")
	var print_color:=Color("fcdfa9")
	var scene_image:=Image.create_empty(840,1520,false,Image.FORMAT_RGBA8)
	scene_image.fill(shade)
	var region:Rect2=card.card_rect()
	scene_image.fill_rect(Rect2i(Vector2i(region.position*2),Vector2i(region.size*2)),print_color)
	var image:=Postcard.crop_image(scene_image,region,Vector2(420,760))
	check(image.get_size()==Vector2i(region.size*2),"crop respects device pixel ratio")
	check(absf(float(image.get_width())/image.get_height()-4.0/3.0)<.01,"4:3 PNG")
	check(image.get_pixel(0,0).is_equal_approx(print_color),"cropped image excludes outer shade")
	check(image.save_png_to_buffer().slice(0,8)==PackedByteArray([137,80,78,71,13,10,26,10]),"valid compressed PNG signature")
	card.close()
	check(game.hud.ui.visible and game.marks.visible and not card.visible,"HUD and tool marks restored")
	check(game.mode=="land" and is_equal_approx(game.zoom_factor,1.55) and game.view_pan.is_equal_approx(pan) and game.camera.transform.is_equal_approx(camera_pose),"previous camera and tool restored")
	check(before==game.garden.encode(),"composing a postcard does not edit the island")
	for x in range(-4,7):
		game.garden.ground[Vector2i(x,-3)]="bridge"
	game.garden.ground[Vector2i(-4,-3)]="cottage"
	game.garden.ground[Vector2i(6,-3)]="cottage"
	game.garden.ground[Vector2i(6,4)]="grass"
	game.garden.pines[Vector2i(6,4)]=true
	game.rebuild()
	card.open(game)
	for dimensions:Vector2i in [Vector2i(320,568),Vector2i(844,390),Vector2i(1280,720),Vector2i(420,760)]:
		root.size=dimensions
		await process_frame
		await process_frame
		for i in 3:
			check_framed(game,"Expanded garden at %s with %s" % [dimensions,card.frame_button.text])
			card.cycle_frame()
	card.close()
	game.free()
	if failures==0: print("Postcard composition, camera restore, frame selection and PNG crop passed.")
	quit(1 if failures else 0)
