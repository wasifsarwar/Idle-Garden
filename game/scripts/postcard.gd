extends Control

const FRAMES := ["Borderless","Herbarium","Air Mail"]
const ASPECT := 4.0 / 3.0

var island
var selection := 1
var saved_zoom := 1.0
var saved_pan := Vector3.ZERO
var saved_marker_visible := false
var contacts := {}
var mouse_down := false
var generation := 0
var capturing := false
var composition_bounds := AABB()
var bounds_ready := false
var controls := VBoxContainer.new()
var frame_button: Button
var hint: Label
var card_bytes := PackedByteArray()
var file_dialog: FileDialog

func _ready() -> void:
	name = "Postcard"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(_layout)
	hide()

func _build_controls() -> void:
	add_child(controls)
	controls.mouse_filter = Control.MOUSE_FILTER_IGNORE
	controls.add_theme_constant_override("separation",5)
	hint = island.hud.label("Drag to frame · Pinch or scroll to zoom",14)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	controls.add_child(hint)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	controls.add_child(row)
	row.add_child(island.hud.button("Back",close))
	frame_button = island.hud.button("",cycle_frame)
	row.add_child(frame_button)
	frame_button.text = "Frame · " + FRAMES[selection]
	row.add_child(island.hud.button("Make PNG",capture,true))

func _layout() -> void:
	if not hint: return
	var height := controls.get_combined_minimum_size().y
	controls.position = Vector2(0,size.y-height-13)
	controls.size = Vector2(size.x,height)
	if visible: frame_camera()
	queue_redraw()

func _include_meshes(parent:Node3D,view_transform:Transform3D) -> void:
	for mesh:MeshInstance3D in parent.find_children("*","MeshInstance3D",true,false):
		if not mesh.is_visible_in_tree() or not mesh.mesh: continue
		var bounds: AABB = (view_transform*mesh.global_transform)*mesh.get_aabb()
		composition_bounds = composition_bounds.merge(bounds) if bounds_ready else bounds
		bounds_ready = true

func _measure_garden() -> void:
	bounds_ready = false
	var view_transform:=Transform3D(island.camera.global_basis.inverse(),Vector3.ZERO)
	_include_meshes(island.board,view_transform)
	_include_meshes(island.gardeners,view_transform)
	# Include full blooms, not just the shrunken flowers visible after a harvest.
	for plant:Node3D in island.plants.values():
		var grown:=plant.global_transform
		grown.basis=grown.basis.orthonormalized().scaled(Vector3.ONE*island.LIT_BLOOM_SCALE)
		_include_meshes(plant,view_transform*grown*plant.global_transform.affine_inverse())
	# Gardeners keep walking while composing; reserve headroom along the whole route.
	for cell:Vector2i in island.garden.ground:
		if not island.garden.walkway(cell): continue
		var walker:=AABB(Vector3(cell.x-.25,0,cell.y-.25),Vector3(.5,.75,.5))
		composition_bounds=composition_bounds.merge(view_transform*island.global_transform*walker)
	if not bounds_ready: push_warning("No garden geometry is available to frame in the postcard.")

func frame_camera() -> void:
	if not bounds_ready or size.x<=0 or size.y<=0: return
	# Measure once on entry; pan, zoom and resize reuse camera-space bounds.
	var interior:=card_rect().grow(-maxf(4,card_rect().size.x*.035)-10)
	if interior.size.x<=0 or interior.size.y<=0: return
	var camera:Camera3D=island.camera
	var fitted_size:=maxf(composition_bounds.size.x*size.y/interior.size.x,composition_bounds.size.y*size.y/interior.size.y)
	camera.size=fitted_size/island.zoom_factor
	var center:=composition_bounds.get_center()
	var offset:=interior.get_center()-size*.5
	center.x-=offset.x*camera.size/size.y
	center.y+=offset.y*camera.size/size.y
	center.z=composition_bounds.end.z+10
	island.view_pan=island.view_pan.limit_length(composition_bounds.size.length())
	camera.global_position=camera.global_basis*center+island.view_pan
	camera.v_offset=0

func open(scene) -> void:
	if visible: return
	island = scene
	if not hint: _build_controls()
	saved_zoom = island.zoom_factor
	saved_pan = island.view_pan
	island._cancel_gesture()
	island.touches.clear()
	island.navigating = false
	contacts.clear()
	mouse_down = false
	island.hud.ui.hide()
	island.marks.hide()
	if is_instance_valid(island.landing_marker):
		saved_marker_visible = island.landing_marker.visible
		island.landing_marker.hide()
	if island.finish_preview != island.MISSING:
		island._paint_tile(island.finish_preview,island.garden.finishes.get(island.finish_preview,""))
	_measure_garden()
	island.zoom_factor=1.0
	island.view_pan=Vector3.ZERO
	hint.text = "Drag to frame · Pinch or scroll to zoom"
	controls.show()
	show()
	_layout()

func close() -> void:
	if not visible: return
	generation += 1
	capturing = false
	card_bytes.clear()
	contacts.clear()
	mouse_down = false
	hide()
	if file_dialog: file_dialog.hide()
	island.hud.ui.show()
	island.marks.show()
	if is_instance_valid(island.landing_marker): island.landing_marker.visible = saved_marker_visible
	if island.finish_preview != island.MISSING:
		island._paint_tile(island.finish_preview,island.mode)
	island.zoom_factor = saved_zoom
	island.view_pan = saved_pan
	island._frame_camera()

func cycle_frame() -> void:
	selection = (selection+1) % FRAMES.size()
	frame_button.text = "Frame · " + FRAMES[selection]
	queue_redraw()

func card_rect() -> Rect2:
	# Keep a landscape postcard on both portrait phones and wide monitors.
	var available := Vector2(maxf(1,size.x-24),maxf(1,size.y-144))
	var width := minf(available.x,available.y*ASPECT)
	var dimensions := Vector2(width,width/ASPECT)
	return Rect2(((size-dimensions)*0.5).floor(),dimensions.floor())

func _draw() -> void:
	var r := card_rect()
	var shade := Color("23414b6e")
	draw_rect(Rect2(0,0,size.x,r.position.y),shade)
	draw_rect(Rect2(0,r.end.y,size.x,size.y-r.end.y),shade)
	draw_rect(Rect2(0,r.position.y,r.position.x,r.size.y),shade)
	draw_rect(Rect2(r.end.x,r.position.y,size.x-r.end.x,r.size.y),shade)
	if selection == 0: return
	var width := maxf(4,r.size.x*0.035)
	var paper := Color("fff7df") if selection == 1 else Color("fff9eb")
	# Draw the paper inside the crop so preview and downloaded edges coincide.
	draw_rect(r.grow(-width*0.5),paper,false,width)
	if selection == 1:
		draw_rect(r.grow(-width*0.70),Color("87987b"),false,maxf(1,width*0.07))
		var ink := Color("586f55")
		leaf_sprig(r.position+Vector2(width*.58,width*.58),width,ink)
		draw_set_transform(r.end,PI)
		leaf_sprig(Vector2(width*.58,width*.58),width,ink)
		draw_set_transform(Vector2.ZERO,0)
	else:
		var unit := width*.7
		for i in range(floori((r.size.x-2*width)/(unit*3))):
			var x := r.position.x+width+i*unit*3
			var stripe := Color("ae6763") if i%2==0 else Color("678999")
			for y: float in [r.position.y+width*.38,r.end.y-width*.69]:
				var points := PackedVector2Array([Vector2(x,y),Vector2(x+unit,y),Vector2(x+unit*.58,y+width*.32),Vector2(x-unit*.42,y+width*.32)])
				draw_colored_polygon(points,stripe)

func leaf_sprig(at:Vector2,width:float,ink:Color) -> void:
	draw_line(at,at+Vector2(width*2.4,0),ink,maxf(1,width*.075),true)
	for i in range(4):
		var leaf := at+Vector2(width*(.2+i*.5),0)
		var sign_y := 1.0 if i%2==0 else -1.0
		draw_colored_polygon(PackedVector2Array([leaf,leaf+Vector2(width*.15,width*.25*sign_y),leaf+Vector2(width*.55,width*.36*sign_y),leaf+Vector2(width*.36,width*.09*sign_y)]),ink)

func world_input(event:InputEvent) -> void:
	if capturing: return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		close()
		return
	if event is InputEventMouse and event.device==InputEvent.DEVICE_ID_EMULATION: return
	if event is InputEventScreenTouch:
		if event.pressed and not event.canceled: contacts[event.index]=event.position
		else: contacts.erase(event.index)
	elif event is InputEventScreenDrag and contacts.has(event.index):
		var previous:Vector2=contacts[event.index]
		contacts[event.index]=event.position
		if contacts.size()==1: pan(previous,event.position)
		elif contacts.size()==2:
			var fingers:=contacts.keys()
			var other:Vector2=contacts[fingers[1] if fingers[0]==event.index else fingers[0]]
			var ratio:float=event.position.distance_to(other)/maxf(1,previous.distance_to(other))
			island._zoom((event.position+other)*.5,ratio,(previous+other)*.5)
	elif event is InputEventMouseButton:
		if event.button_index==MOUSE_BUTTON_LEFT: mouse_down=event.pressed
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			island._zoom(event.position,1.15 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 1.0/1.15,event.position)
	elif event is InputEventMouseMotion and mouse_down:
		if event.button_mask & MOUSE_BUTTON_MASK_LEFT: pan(event.position-event.relative,event.position)
		else: mouse_down=false

func pan(previous:Vector2,current:Vector2) -> void:
	island.view_pan += island._surface(previous,0)-island._surface(current,0)
	island._frame_camera()

static func crop_image(image:Image,frame:Rect2,viewport_size:Vector2) -> Image:
	if not image or image.is_empty() or viewport_size.x<=0 or viewport_size.y<=0: return null
	var scale_px := Vector2(image.get_size())/viewport_size
	var region := Rect2i(Vector2i((frame.position*scale_px).round()),Vector2i((frame.size*scale_px).round()))
	region = region.intersection(Rect2i(Vector2i.ZERO,image.get_size()))
	if region.size.x<1 or region.size.y<1: return null
	var result := image.get_region(region)
	if result.get_width()>1800:
		result.resize(1800,roundi(1800.0*result.get_height()/result.get_width()),Image.INTERPOLATE_BILINEAR)
	return result

func capture() -> void:
	if capturing or not visible: return
	capturing = true
	var ticket := generation
	contacts.clear()
	mouse_down = false
	controls.hide()
	await RenderingServer.frame_post_draw
	if generation != ticket or not is_inside_tree(): return
	var image := crop_image(get_viewport().get_texture().get_image(),card_rect(),size)
	controls.show()
	capturing = false
	if not image:
		hint.text = "Couldn’t capture this view. Frame it and try again."
		return
	card_bytes = image.save_png_to_buffer()
	if card_bytes.is_empty():
		hint.text = "Couldn’t create the PNG. Try again."
		return
	deliver()

func deliver() -> void:
	var filename := "sprout-idle-garden-"+Time.get_date_string_from_system()+".png"
	if OS.has_feature("web"):
		var bridge := JavaScriptBridge.get_interface("SproutPostcard")
		if bridge:
			bridge.preview(Marshalls.raw_to_base64(card_bytes),filename)
		else:
			JavaScriptBridge.download_buffer(card_bytes,filename,"image/png")
		card_bytes.clear()
		return
	if not file_dialog:
		file_dialog = FileDialog.new()
		file_dialog.access = FileDialog.ACCESS_FILESYSTEM
		file_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
		file_dialog.filters = PackedStringArray(["*.png ; PNG image"])
		file_dialog.file_selected.connect(save_native)
		file_dialog.canceled.connect(func():card_bytes.clear())
		add_child(file_dialog)
	file_dialog.current_file = filename
	file_dialog.popup_centered_ratio(.75)

func save_native(path:String) -> void:
	var file := FileAccess.open(path,FileAccess.WRITE)
	if file and file.store_buffer(card_bytes): hint.text = "Postcard saved."
	else: hint.text = "Couldn’t save this file. Choose another location."
	card_bytes.clear()
