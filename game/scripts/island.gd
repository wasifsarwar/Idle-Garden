extends Node3D

const Garden = preload("res://scripts/garden.gd")
const Models = preload("res://scripts/models.gd")
const Hud = preload("res://scripts/hud.gd")
const ButterflyVisitors = preload("res://scripts/butterflies.gd")
const Postcard = preload("res://scripts/postcard.gd")
const Furnishings = preload("res://scripts/furnishings.gd")
const MISSING := Vector2i(99,99)
const STEP_TIME := 1.05

var garden := Garden.new()
var art := Models.new()
var butterfly_visitors := ButterflyVisitors.new()
var hud := Hud.new()
var camera := Camera3D.new()
var postcard: Postcard
var board := Node3D.new()
var marks := Node3D.new()
var plants := {}
var tile_nodes := {}
var tile_styles := {}
var item_nodes := {}
var item_styles := {}
var landing_marker: Node3D
var decor_preview: Node3D
var decor_target:=MISSING
var marker_cell := MISSING
var marker_valid := false
var finish_preview := MISSING
var brushing := false
var brush_cells: Dictionary[Vector2i,bool] = {}
var brush_full := false
var brush_receipt := ""
var drag_lift: Node3D
var drag_start_position := Vector3.ZERO
var drag_offset := Vector3.ZERO
var stroke_amount := 0
var zoom_factor := 1.0
var view_pan := Vector3.ZERO
var touches := {}
var navigating := false

class Worker:
	var model: Node3D
	var appearance := ""
	var cell := MISSING
	var previous := MISSING
	var target := MISSING
	var route: Array[Vector2i] = []
	var leg := 0
	var stride := 0.0
	var duration := STEP_TIME
	var segment_start := Vector3.ZERO
	var plan_after := 0.0
	var connected := {}

var workers: Dictionary[Vector2i,Worker] = {}
var elapsed := 0.0
var mode := ""
var picked := MISSING
var down_at := Vector2.ZERO
var down_cell := MISSING
var down_ms := 0
var pressed := false
var dragging := false
var sweeping := false
var last_pointer_pos := Vector2.ZERO
var pointer := -2
var toast := ""
var toast_until := 0
var last_draw := -1
var last_write := 0
const SAVE_NAME := "sprout-idle-garden-%d.json"
const V1_SAVE_NAME := "sprout-isle-%d.json"
var save_directory := "user://"
var original_directory: String
var account_uid := ""
var web_accounts: JavaScriptObject
var account_callback: JavaScriptObject
var revision := 0
var storage_error := ""
var save_blocked := false

func now() -> int:
	return int(Time.get_unix_time_from_system())

func _ready() -> void:
	original_directory=save_directory
	var stamp:=now()
	_load_save(stamp)
	var away:=stamp-garden.last_income
	var earned:=garden.settle(stamp)
	if away>=60 and earned>0:
		say("Welcome back  ·  +$%.2f" % (earned/100.0),6)
	add_child(board)
	add_child(butterfly_visitors)
	add_child(marks)
	add_child(camera)
	camera.projection=Camera3D.PROJECTION_ORTHOGONAL
	camera.current=true
	camera.keep_aspect=Camera3D.KEEP_HEIGHT
	var light:=DirectionalLight3D.new()
	add_child(light)
	light.rotation_degrees=Vector3(-62,-32,0)
	light.light_color=Color("#fff5e9")
	light.light_energy=0.62
	light.shadow_enabled=true
	light.directional_shadow_max_distance=22
	light.shadow_bias=0.06
	var environment:=Environment.new()
	environment.background_mode=Environment.BG_COLOR
	environment.background_color=Color("#afe4ec")
	environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color=Color("#e9edff")
	environment.ambient_light_energy=.42
	environment.reflected_light_source=Environment.REFLECTION_SOURCE_DISABLED
	var sky:=WorldEnvironment.new()
	sky.environment=environment
	add_child(sky)
	art.scenery(self)
	add_child(hud)
	hud.tool_selected.connect(select_tool)
	hud.garden_action.connect(_hud_action)
	hud.claim.connect(_claim)
	hud.backup_requested.connect(open_account)
	if OS.has_feature("web"):
		web_accounts=JavaScriptBridge.get_interface("SproutAccounts")
		if web_accounts:
			account_callback=JavaScriptBridge.create_callback(_account_action)
			web_accounts.bind(account_callback)
	hud.restore.connect(_restore)
	get_viewport().size_changed.connect(_frame_camera)
	rebuild()
	save()
	update_hud()

func open_account() -> void:
	if web_accounts:
		web_accounts.open()
	else:
		hud.show_backup(garden.encode())

func _account_action(args:Array) -> void:
	if args.size()!=3: return
	if args[0]=="checkpoint":
		garden.settle(now())
		save()
		return
	if args[0]=="backup":
		_cancel_gesture()
		hud.show_backup(garden.encode())
		return
	var uid:=String(args[1])
	var raw:=String(args[2])
	var restored:=Garden.new()
	if uid.length()>128 or (not uid.is_empty() and not ("u"+uid).is_valid_identifier()):
		web_accounts.applied(false)
		return
	if not raw.is_empty() and not restored.decode(raw):
		web_accounts.applied(false)
		return
	var directory:=original_directory if uid.is_empty() else original_directory.path_join("account-"+uid)
	if not uid.is_empty() and DirAccess.make_dir_recursive_absolute(directory)!=OK:
		web_accounts.applied(false)
		return
	if postcard and postcard.visible: postcard.close()
	_cancel_gesture()
	touches.clear()
	navigating=false
	zoom_factor=1.0
	view_pan=Vector3.ZERO
	account_uid=uid
	save_directory=directory
	garden=Garden.new()
	revision=0
	save_blocked=false
	storage_error=""
	_load_save(now())
	if not raw.is_empty():
		garden=restored
		save_blocked=false
	garden.settle(now())
	_clear_workers()
	reset_tool()
	hud.close_panels()
	rebuild()
	var previous_revision:=revision
	save()
	update_hud()
	web_accounts.applied(revision>previous_revision)

func _load_save(stamp:int) -> void:
	var found:=false
	for pattern: String in [SAVE_NAME, V1_SAVE_NAME]:
		for slot in [0,1]:
			var path:=save_directory.path_join(pattern % slot)
			if not FileAccess.file_exists(path):
				continue
			found=true
			var parser:=JSON.new()
			if parser.parse(FileAccess.get_file_as_string(path))!=OK: continue
			var data: Variant=parser.data
			if data is Dictionary and Garden._whole(data.get("revision"),1,Garden.MAX_MONEY) and data.get("garden") is String:
				if int(data.revision)>revision and garden.decode(data.garden):
					revision=int(data.revision)
	if revision==0:
		garden.start(stamp)
		if found:
			save_blocked=true
			storage_error="Save unreadable. Restore a backup in Garden save."

func save() -> void:
	if save_blocked:
		return
	var next:=revision+1
	var file:=FileAccess.open(save_directory.path_join(SAVE_NAME % (next % 2)),FileAccess.WRITE)
	if file==null:
		storage_error="Saving unavailable. Copy your garden save."
		return
	file.store_string(JSON.stringify({"revision":next,"garden":garden.encode()}))
	file.flush()
	if file.get_error()!=OK:
		storage_error="Save failed. Copy your garden save."
		return
	file.close()
	revision=next
	last_write=now()
	if web_accounts: web_accounts.saved(account_uid,garden.encode())
	storage_error="" if OS.is_userfs_persistent() else "Temporary storage. Copy your garden save."

func _restore(raw:String) -> void:
	if not account_uid.is_empty():
		hud.feedback.text="Sign out to restore a manual backup to your guest garden."
		return
	var restored:=Garden.new()
	if not restored.decode(raw):
		hud.feedback.text="Invalid save. Your current island is safe."
		return
	garden=restored
	_clear_workers()
	garden.settle(now())
	save_blocked=false
	reset_tool()
	rebuild()
	save()
	hud.modal.hide()
	say("Garden restored")
	update_hud()

func _notification(what:int) -> void:
	if what in [NOTIFICATION_APPLICATION_PAUSED,NOTIFICATION_APPLICATION_FOCUS_OUT,NOTIFICATION_WM_CLOSE_REQUEST] and is_node_ready():
		_cancel_gesture()
		touches.clear()
		navigating=false
		garden.settle(now())
		save()

func _frame_camera() -> void:
	var size_px:=get_viewport().get_visible_rect().size
	if size_px.y<=0 or not camera.is_inside_tree(): return
	var aspect:=size_px.x/size_px.y
	var middle:=Vector3(.30,0,.36)
	var minimum:=Vector2i.ZERO
	var maximum:=Vector2i.ZERO
	for cell:Vector2i in garden.ground:
		minimum=minimum.min(cell)
		maximum=maximum.max(cell)
	var full_size:=maxi(maximum.x-minimum.x,maximum.y-minimum.y)
	if full_size>4:
		middle=Vector3((minimum.x+maximum.x)*.5,0,(minimum.y+maximum.y)*.5)
	var extent:=3.30
	for cell:Vector2i in garden.ground:
		extent=maxf(extent,Vector2(cell.x-middle.x,cell.y-middle.z).length()+.75)
	if mode=="land": extent+=.62
	var fit:=maxf(7.10,maxf(extent*1.78/aspect,extent*1.62))
	var pan_limit:=extent if postcard and postcard.visible else extent*(1.0-1.0/zoom_factor)
	view_pan=view_pan.limit_length(pan_limit)
	middle+=view_pan
	camera.size=fit/zoom_factor
	camera.position=middle+Vector3(6.8,9.8,8.4)
	camera.look_at(middle)
	camera.v_offset=-.08

func _retire(node:Node) -> void:
	if node.get_parent(): node.get_parent().remove_child(node)
	node.queue_free()

func _clear_workers() -> void:
	for w:Worker in workers.values(): _retire(w.model)
	workers.clear()

func _item_style(cell:Vector2i) -> String:
	if garden.decor.has(cell): return "%s:%d" % garden.decor[cell]
	if garden.pots.has(cell):
		return "%s:%d" % [garden.flower_id(cell),garden.pot_level(cell)]
	if garden.pines.has(cell): return "pine"
	var ground_type:String=garden.ground.get(cell,"")
	return ground_type if ground_type in ["home","cottage"] else ""

func _paint_tile(cell:Vector2i,finish:String) -> void:
	if tile_nodes.has(cell): _retire(tile_nodes[cell])
	tile_nodes[cell]=art.tile(board,cell,garden.ground[cell],finish)

func _refresh_cell(cell:Vector2i) -> void:
	var ground_type:String=garden.ground[cell]
	var finish:String=garden.finishes.get(cell,"")
	var terrain:=ground_type+":"+finish
	if tile_styles.get(cell)!=terrain:
		_paint_tile(cell,finish)
		tile_styles[cell]=terrain
	var style:=_item_style(cell)
	if item_styles.get(cell,"")==style: return
	if item_nodes.has(cell):
		_retire(item_nodes[cell])
		item_nodes.erase(cell)
		plants.erase(cell)
	item_styles[cell]=style
	if garden.decor.has(cell):
		var entry:Array=garden.decor[cell]
		item_nodes[cell]=Furnishings.model(art,board,cell,entry[0],entry[1])
		return
	match style:
		"": pass
		"home","cottage": item_nodes[cell]=art.cottage(board,cell,style=="home")
		"pine": item_nodes[cell]=art.pine(board,cell)
		_:
			var plant:=art.planter(board,cell,garden.flower_id(cell),garden.pot_level(cell))
			plants[cell]=plant
			item_nodes[cell]=plant.get_parent()

func rebuild() -> void:
	# Meshes and worker positions survive edits to other cells.
	var topology_changed:=false
	for cell:Vector2i in tile_nodes.keys():
		if garden.ground.has(cell): continue
		_retire(tile_nodes[cell])
		tile_nodes.erase(cell)
		tile_styles.erase(cell)
		if item_nodes.has(cell):
			_retire(item_nodes[cell])
			item_nodes.erase(cell)
		item_styles.erase(cell)
		plants.erase(cell)
		topology_changed=true
	for cell:Vector2i in garden.ground:
		var old_type:=String(tile_styles.get(cell,"")).get_slice(":",0)
		if old_type!=garden.ground[cell]:
			topology_changed=true
		_refresh_cell(cell)
	_sync_workers(topology_changed)
	var new_sightings:=butterfly_visitors.sync(garden)
	if new_sightings!=0 and is_node_ready():
		for id:int in ButterflyVisitors.VISITORS.size():
			if new_sightings & (1 << id):
				say("%s spotted · Help → Field guide" % ButterflyVisitors.VISITORS[id].name,4)
				break
	refresh_marks()
	_frame_camera()

func _sync_workers(topology_changed:bool) -> void:
	for home:Vector2i in workers.keys():
		if garden.ground.get(home) not in ["home","cottage"]:
			_retire(workers[home].model)
			workers.erase(home)
	for home:Vector2i in garden.ground:
		if garden.ground[home] not in ["home","cottage"]: continue
		var fresh:=not workers.has(home)
		if fresh:
			var worker:=Worker.new()
			worker.cell=home
			worker.model=art.gardener(self,home==garden.home_cell,garden.look)
			worker.appearance=garden.look
			worker.model.position=Vector3(home.x,.068,home.y+.36)
			workers[home]=worker
		var w:=workers[home]
		if w.appearance!=garden.look:
			var pose:=w.model.transform
			_retire(w.model)
			w.model=art.gardener(self,home==garden.home_cell,garden.look)
			w.model.transform=pose
			w.appearance=garden.look
		if not (fresh or topology_changed): continue
		w.connected=_sidewalks(home)
		if fresh:
			for direction:Vector2i in Garden.STEPS:
				var entrance:=home+direction
				if w.connected.has(entrance):
					w.cell=entrance
					w.model.position=Vector3(w.cell.x,.068,w.cell.y)
					break
		if not w.route.is_empty() and not w.connected.has(w.route.back()):
			w.route.clear()
			w.target=MISSING
		w.plan_after=0.0

func _sidewalks(home:Vector2i) -> Dictionary:
	# Each adjacent sidewalk can be a separate entrance.
	var connected:={home:true}
	var frontier:Array[Vector2i]=[home]
	var cursor:=0
	while cursor<frontier.size():
		var cell:=frontier[cursor]
		cursor+=1
		for d:Vector2i in Garden.STEPS:
			var next:=cell+d
			if garden.ground.get(next)=="path" and not connected.has(next):
				connected[next]=true
				frontier.append(next)
	return connected

func _worker_step(w:Worker,destination:Vector2i) -> void:
	w.route.assign([w.cell,destination])
	w.segment_start=w.model.position
	var distance:=Vector2(w.segment_start.x-destination.x,w.segment_start.z-destination.y).length()
	w.duration=maxf(.04,distance*STEP_TIME)
	w.stride=0.0
	w.leg=0

func _plan_worker(home:Vector2i,w:Worker,stamp:int) -> void:
	if not w.connected.has(w.cell):
		# A path was removed under this worker. Walk to a surviving neighbor from
		# the actual mid-step pose, or wait for the player to reconnect the path.
		var nearest:=MISSING
		var distance:=INF
		for d:Vector2i in Garden.STEPS:
			var next:=w.cell+d
			if not w.connected.has(next): continue
			var d2:=Vector2(w.model.position.x-next.x,w.model.position.z-next.y).length_squared()
			if d2<distance and d2<=1.7:
				nearest=next
				distance=d2
		if nearest!=MISSING: _worker_step(w,nearest)
		w.plan_after=elapsed+.35
		return
	var reserved:={}
	for other:Worker in workers.values():
		if other!=w and other.target!=MISSING: reserved[other.target]=true
	var result:Dictionary=garden.closest_harvest(w.cell,stamp,reserved)
	w.target=MISSING
	if not result.is_empty():
		w.target=result.pot
		var path:Array=result.path
		if path.size()>1:
			_worker_step(w,path[1])
			return
		var payout:=garden.flower_value(w.target)
		if garden.harvest(w.target,stamp):
			save()
			say(_payout(payout))
		w.target=MISSING
		w.plan_after=elapsed+.12
		return
	# Idle gardeners stroll along their own sidewalks. Check for ripe blooms
	# again at each waypoint, independent of the number of other gardeners.
	var options:Array[Vector2i]=[]
	for d:Vector2i in Garden.STEPS:
		var next:=w.cell+d
		if next!=home and w.connected.has(next): options.append(next)
	if options.size()>1: options.erase(w.previous)
	if not options.is_empty():
		_worker_step(w,options[0])
	else:
		w.plan_after=elapsed+.45

func _advance_worker(home:Vector2i,w:Worker,delta:float,stamp:int) -> void:
	if w.route.is_empty() and elapsed>=w.plan_after: _plan_worker(home,w,stamp)
	if w.route.is_empty(): return
	var next:Vector2i=w.route.back()
	w.stride=minf(w.duration,w.stride+delta)
	var t:=w.stride/w.duration
	var end:=Vector3(next.x,.068,next.y)
	w.model.position=w.segment_start.lerp(end,t)
	w.model.position.y=.068+.017*absf(sin(t*TAU))
	w.model.rotation.y=atan2(end.x-w.segment_start.x,end.z-w.segment_start.z)
	if t>=1.0:
		w.previous=w.cell
		w.cell=next
		w.route.clear()
		w.plan_after=0.0

func _eligible(tool:String,cell:Vector2i) -> bool:
	match tool:
		"move": return garden.movable(cell)
		"drop": return garden.can_place("move",cell)
		"inspect": return garden.pots.has(cell) or garden.decor.has(cell)
		"remove","sell","discard": return garden.refund(cell)>=0
		_: return garden.can_place(tool,cell)

func refresh_marks() -> void:
	for child in marks.get_children(): _retire(child)
	if mode.is_empty(): return
	var positions:=PackedVector3Array()
	for x in range(-Garden.BOUND,Garden.BOUND+1):
		for z in range(-Garden.BOUND,Garden.BOUND+1):
			if not _eligible(mode,Vector2i(x,z)): continue
			positions.append(Vector3(x,-.345 if mode=="land" else .06,z))
	if positions.is_empty(): return
	# All destination outlines share a single draw call.
	var mesh:=BoxMesh.new()
	mesh.size=Vector3.ONE
	mesh.material=art.mat("fff3b9")
	var batch:=MultiMesh.new()
	batch.transform_format=MultiMesh.TRANSFORM_3D
	batch.mesh=mesh
	batch.instance_count=positions.size()*8
	var index:=0
	for pt in positions:
		for sx:float in [-1,1]:
			for sz:float in [-1,1]:
				batch.set_instance_transform(index,Transform3D(Basis.from_scale(Vector3(.18,.022,.024)),pt+Vector3(sx*.34,0,sz*.42)))
				batch.set_instance_transform(index+1,Transform3D(Basis.from_scale(Vector3(.024,.022,.18)),pt+Vector3(sx*.42,0,sz*.34)))
				index+=2
	var instance:=MultiMeshInstance3D.new()
	instance.multimesh=batch
	instance.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	marks.add_child(instance)

func _process(delta:float) -> void:
	elapsed+=delta
	var stamp:=now()
	var earned:=garden.settle(stamp)
	if earned>0 and stamp-last_write>=10: save()
	if pressed and not dragging and not sweeping and mode in ["","move"] and garden.movable(down_cell) and Time.get_ticks_msec()-down_ms>400:
		_start_drag(last_pointer_pos)
	for cell:Vector2i in plants:
		var plant:Node3D=plants[cell]
		var progress:=1.0-clampf((float(garden.pots[cell])-stamp)/garden.bloom_time(cell),0,1)
		plant.scale=Vector3.ONE*(.19+.81*progress)
		plant.rotation.z=.034*sin(elapsed*1.6+cell.x)
	for home:Vector2i in workers:
		_advance_worker(home,workers[home],minf(delta,.15),stamp)
	if last_draw!=stamp:
		update_hud()
		last_draw=stamp

func _payout(amount:int) -> String:
	if amount%100==0: return "+$%d" % (amount/100)
	return "+$%.2f" % (amount/100.0)

func say(message:String,seconds:=3) -> void:
	toast=message
	toast_until=Time.get_ticks_msec()+seconds*1000

func update_hud() -> void:
	var title:="Your island"
	var detail:=""
	if not mode.is_empty():
		match mode:
			"move": detail="Choose an item to move."
			"drop": detail="Choose open grass for this item."
			"land": detail="Tap water to add land. Select Done when finished."
			"inspect": detail="Choose a flower or a decoration."
			"remove","sell","discard": detail="Tap an item to see its refund."
			"cottage": detail="Place on grass. A sidewalk lets the gardener reach flowers."
			_:
				detail="Tap to preview or drag to paint." if _finish_tool() else "Choose a marked tile."
		title="Building"
		if Furnishings.NAMES.has(mode):
			detail="Tap open grass to preview. Tap again to place."
			if decor_target!=MISSING:
				detail="Tap again to place %s for $%d." % [Furnishings.NAMES[mode],int(Garden.PRICES[mode])/100]
		if _finish_tool() and not brush_receipt.is_empty(): detail=brush_receipt
		if finish_preview!=MISSING: detail="Tap the same tile to buy this finish."
		if brushing:
			var count:=brush_cells.size()
			detail="%d %s · %s" % [count,"tile" if count==1 else "tiles",hud._money(count*int(Garden.PRICES[mode]))]
			detail+=" · Budget reached" if brush_full else " · Release to paint"
	elif garden.goal_ready and not garden.goal_claimed:
		title="Beside the path"
		detail="Your gardener can reach the pot."
	elif garden.harvested==0:
		title="Your first daisy"
		detail="Tap the flower when its white petals open."
	elif not garden.goal_ready:
		title="Give the gardener a hand"
		detail="Hold the pot and move it beside a sidewalk."
	var message:=toast if Time.get_ticks_msec()<toast_until else storage_error
	hud.set_garden(garden)
	hud.has_decor_preview=decor_target!=MISSING
	hud.display(mode,garden.cents,garden.income_rate(),title,detail,garden.goal_ready and not garden.goal_claimed,message)

func _finish_tool() -> bool:
	return mode.begins_with("grass_") or mode.begins_with("path_")

func _clear_preview() -> void:
	if is_instance_valid(decor_preview): _retire(decor_preview)
	decor_preview=null
	decor_target=MISSING
	var old:=finish_preview
	finish_preview=MISSING
	if old!=MISSING and garden.ground.has(old) and tile_nodes.has(old):
		_paint_tile(old,garden.finishes.get(old,""))
	if is_instance_valid(landing_marker): _retire(landing_marker)
	landing_marker=null
	marker_cell=MISSING

func _clear_lift() -> void:
	if is_instance_valid(drag_lift): drag_lift.position=drag_start_position
	drag_lift=null
	dragging=false

func reset_tool() -> void:
	if brushing: _end_brush(false)
	brush_receipt=""
	_clear_lift()
	_clear_preview()
	mode=""
	picked=MISSING

func select_tool(tool:String) -> void:
	var previous:=mode
	reset_tool()
	if tool!=previous and not (previous=="drop" and tool=="move"): mode=tool
	refresh_marks()
	_frame_camera()
	update_hud()

func begin_move(cell:Vector2i) -> void:
	mode="drop"
	picked=cell
	refresh_marks()
	update_hud()

func _start_drag(location:Vector2) -> void:
	if not item_nodes.has(down_cell): return
	begin_move(down_cell)
	drag_lift=item_nodes[picked]
	drag_start_position=drag_lift.position
	drag_offset=drag_start_position-_surface(down_at,0)
	drag_offset.y=0
	dragging=true
	_update_drag(location)

func _surface(at:Vector2,height:float) -> Vector3:
	var hit:Variant=Plane(Vector3.UP,height).intersects_ray(camera.project_ray_origin(at),camera.project_ray_normal(at))
	return hit if hit!=null else Vector3(MISSING.x,0,MISSING.y)

func _update_drag(location:Vector2) -> void:
	if not is_instance_valid(drag_lift): return
	var anchored:=1.0-clampf(location.distance_to(down_at)/32.0,0,1)
	var hit:=_surface(location,0)+drag_offset*anchored
	var cell:=Vector2i(roundi(hit.x),roundi(hit.z))
	drag_lift.position=Vector3(hit.x,.28,hit.z)
	var valid:=garden.can_place("move",cell)
	if cell==marker_cell and valid==marker_valid: return
	if is_instance_valid(landing_marker): _retire(landing_marker)
	landing_marker=art.drop_marker(self,cell,valid)
	marker_cell=cell
	marker_valid=valid

func _claim() -> void:
	if garden.collect_goal():
		save()
		say(_payout(Garden.REWARD))
	update_hud()

func pick_cell(at:Vector2,include_items:bool) -> Vector2i:
	if include_items:
		var closest:=MISSING
		var best:=INF
		for cell:Vector2i in item_nodes:
			var height:=.68 if garden.pots.has(cell) else 1.14
			if garden.decor.has(cell): height=Furnishings.HEIGHTS[garden.decor[cell][0]]
			var top:=camera.unproject_position(Vector3(cell.x,height,cell.y))
			var base:=camera.unproject_position(Vector3(cell.x,.12,cell.y))
			var radius:=maxf(5.5,camera.unproject_position(Vector3(cell.x+.34,.12,cell.y)).distance_to(base))
			var near:=Geometry2D.get_closest_point_to_segment(at,base,top)
			var dist:=near.distance_to(at)
			if dist<radius and dist<best:
				closest=cell
				best=dist
		if closest!=MISSING: return closest
	var hit:=_surface(at,-.345 if mode=="land" else 0.0)
	return Vector2i(roundi(hit.x),roundi(hit.z))

func _move_selected(cell:Vector2i) -> bool:
	var from:=picked
	if not garden.move_item(from,cell): return false
	# Transfer a relocated house and its resident together. Other workers keep
	# their current segment. An isolated new front door waits for a sidewalk.
	if workers.has(from):
		var w:=workers[from]
		workers.erase(from)
		workers[cell]=w
		var sidewalks:=_sidewalks(cell)
		if not sidewalks.has(w.cell) and (w.route.is_empty() or not sidewalks.has(w.route.back())):
			w.cell=cell
			w.route.clear()
			w.target=MISSING
			w.model.position=Vector3(cell.x,.068,cell.y+.36)
	reset_tool()
	rebuild()
	save()
	return true

func _hud_action(action:String,cell:Vector2i,value:String) -> void:
	match action:
		"place_decor":
			if Furnishings.NAMES.has(mode) and decor_target!=MISSING: interact(decor_target)
		"postcard":
			if not postcard:
				postcard=Postcard.new()
				hud.add_child(postcard)
			postcard.open(self)
		"turn":
			if garden.rotate_decor(cell):
				rebuild()
				save()
		"relocate":
			if garden.decor.has(cell): begin_move(cell)
		"offer_remove":
			if garden.decor.has(cell): hud.confirm_removal(cell,garden,"remove")
		"upgrade":
			if garden.upgrade_pot(cell,now()):
				rebuild()
				save()
			if garden.pots.has(cell): hud.inspect(cell,garden,now())
		"remove":
			if garden.remove_item(cell,value=="sell",now()):
				reset_tool()
				rebuild()
				save()
		"avatar":
			var parts:=value.split("|")
			if parts.size()==2 and garden.set_avatar(parts[0],parts[1]):
				rebuild()
				save()
		"inspect":
			if garden.decor.has(cell): hud.inspect_decor(cell,garden)
			elif garden.pots.has(cell): hud.inspect(cell,garden,now())
	update_hud()

func interact(cell:Vector2i) -> void:
	match mode:
		"drop":
			if not _move_selected(cell): say("Choose an empty grass tile.")
		"move":
			if garden.movable(cell): begin_move(cell)
		"inspect":
			if garden.decor.has(cell): hud.inspect_decor(cell,garden)
			elif garden.pots.has(cell): hud.inspect(cell,garden,now())
		"remove","sell","discard":
			if garden.ground.has(cell): hud.confirm_removal(cell,garden,mode)
		"":
			var payout:=garden.flower_value(cell) if garden.pots.has(cell) else 0
			if garden.harvest(cell,now()):
				say(_payout(payout))
				save()
				hud.offer_inspect(cell)
			elif garden.pots.has(cell):
				hud.inspect(cell,garden,now())
			elif garden.decor.has(cell):
				hud.inspect_decor(cell,garden)
			elif workers.has(cell) and workers[cell].connected.size()<=1:
				say("Connect a sidewalk.")
		_:
			if Furnishings.NAMES.has(mode) and decor_target!=cell:
				_clear_preview()
				if garden.can_place(mode,cell):
					decor_target=cell
					decor_preview=Furnishings.model(art,board,cell,mode)
				else: say("Choose empty grass.")
				update_hud()
				return
			if _finish_tool() and finish_preview!=cell:
				_clear_preview()
				if garden.can_place(mode,cell):
					finish_preview=cell
					_paint_tile(cell,mode)
				update_hud()
				return
			if garden.buy(mode,cell,now()):
				var keep_land:=mode=="land"
				var cottage:=mode=="cottage"
				if not keep_land: reset_tool()
				rebuild()
				save()
				if cottage and workers[cell].connected.size()<=1: say("Connect a sidewalk.")
			elif garden.cents<int(Garden.PRICES.get(mode,0)):
				say("More coins needed.")
			else:
				say("Choose a marked tile.")
	update_hud()

func sweep(from:Vector2,to:Vector2) -> void:
	var amount:=0
	var stamp:=now()
	var samples:=maxi(1,ceili(from.distance_to(to)/7.0))
	for i in range(samples+1):
		var cell:=pick_cell(from.lerp(to,float(i)/samples),true)
		if not garden.pots.has(cell): continue
		var payout:=garden.flower_value(cell)
		if garden.harvest(cell,stamp):
			amount+=payout
	if amount>0:
		save()
		stroke_amount=stroke_amount+amount if sweeping else amount
		say(_payout(stroke_amount))
		update_hud()

# A stroke changes only the tile preview until release. Pinching, leaving the
# game, or releasing over the controls discards the entire uncommitted stroke.
func _brush_segment(from:Vector2,to:Vector2) -> void:
	var changed:=false
	if not brushing:
		_clear_preview()
		brush_receipt=""
		brushing=true
		changed=true
	if not _over_controls(from) and not _over_controls(to):
		var start:=_surface(from,0)
		var end:=_surface(to,0)
		var steps:=maxi(1,ceili(start.distance_to(end)*4.0))
		var price:=int(Garden.PRICES[mode])
		for i in range(steps+1):
			var point:=start.lerp(end,float(i)/steps)
			var cell:=Vector2i(roundi(point.x),roundi(point.z))
			if brush_cells.has(cell) or not garden.can_place(mode,cell): continue
			if (brush_cells.size()+1)*price>garden.cents:
				changed=changed or not brush_full
				brush_full=true
				break
			brush_cells[cell]=true
			_paint_tile(cell,mode)
			changed=true
	if changed: update_hud()

func _end_brush(commit:bool) -> void:
	var painted:=0
	var stamp:=now()
	for cell:Vector2i in brush_cells:
		if commit and garden.buy(mode,cell,stamp):
			tile_styles[cell]=String(garden.ground[cell])+":"+mode
			painted+=1
		elif garden.ground.has(cell):
			_paint_tile(cell,garden.finishes.get(cell,""))
	if commit and painted>0:
		brush_receipt="Painted %d %s · −%s" % [painted,"tile" if painted==1 else "tiles",hud._money(painted*int(Garden.PRICES[mode]))]
		refresh_marks()
		save()
	elif commit and brush_full:
		brush_receipt="More coins needed."
	brushing=false
	brush_full=false
	brush_cells.clear()
	update_hud()

func _cancel_gesture() -> void:
	pressed=false
	pointer=-2
	sweeping=false
	if brushing: _end_brush(false)
	if dragging:
		reset_tool()
		refresh_marks()
		update_hud()

func _zoom(at:Vector2,factor:float,previous:Vector2) -> void:
	var anchor:=_surface(previous,0)
	zoom_factor=clampf(zoom_factor*factor,1.0,3.5)
	_frame_camera()
	view_pan+=anchor-_surface(at,0)
	_frame_camera()

func _navigation(event:InputEvent) -> bool:
	if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
		_cancel_gesture()
		_zoom(event.position,1.15 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 1/1.15,event.position)
		return true
	if event is InputEventScreenTouch:
		if event.pressed:
			touches[event.index]=event.position
			if touches.size()>=2:
				_cancel_gesture()
				navigating=true
		else:
			touches.erase(event.index)
			if navigating and touches.is_empty():
				navigating=false
				return true
	elif event is InputEventScreenDrag and touches.has(event.index):
		var old:Vector2=touches[event.index]
		touches[event.index]=event.position
		if navigating and touches.size()==2:
			var points:=touches.keys()
			var other:Vector2=touches[points[1] if points[0]==event.index else points[0]]
			var ratio:float=event.position.distance_to(other)/maxf(1,old.distance_to(other))
			_zoom((event.position+other)*.5,ratio,(old+other)*.5)
	return navigating

func _over_controls(at:Vector2) -> bool:
	for control:Control in [hud.footer,hud.header,hud.save_button,hud.help_button,hud.level_button]:
		if control.is_visible_in_tree() and control.get_global_rect().has_point(at): return true
	return hud.blocks_world()

# World gestures keep the pointer through release, even if it ends over a HUD
# button. A cancelled drop restores the lifted node and never activates that UI.
func _input(event:InputEvent) -> void:
	if postcard and postcard.visible: return
	if not pressed and not navigating: return
	if event is InputEventMouse and event.device==InputEvent.DEVICE_ID_EMULATION: return
	if not (event is InputEventScreenTouch or event is InputEventScreenDrag or event is InputEventMouseMotion or event is InputEventMouseButton): return
	if (event is InputEventScreenTouch or event is InputEventMouseButton) and not event.pressed and not navigating:
		if _over_controls(event.position):
			if event is InputEventScreenTouch: touches.erase(event.index)
			_cancel_gesture()
			get_viewport().set_input_as_handled()
			return
	_unhandled_input(event)
	get_viewport().set_input_as_handled()

func _unhandled_input(event:InputEvent) -> void:
	if postcard and postcard.visible:
		postcard.world_input(event)
		get_viewport().set_input_as_handled()
		return
	if hud.blocks_world(): return
	if event is InputEventMouse and event.device==InputEvent.DEVICE_ID_EMULATION: return
	if _navigation(event): return
	if event is InputEventKey and event.pressed and event.keycode==KEY_ESCAPE:
		_cancel_gesture()
		select_tool("")
		return
	var location:=Vector2.ZERO
	var id:=-2
	var is_down:=false
	if event is InputEventScreenTouch:
		id=event.index
		is_down=event.pressed
		location=event.position
		if event.canceled:
			_cancel_gesture()
			return
	elif event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
		id=-1
		is_down=event.pressed
		location=event.position
	elif event is InputEventScreenDrag or event is InputEventMouseMotion:
		if not pressed: return
		if event is InputEventScreenDrag and event.index!=pointer: return
		if dragging:
			_update_drag(event.position)
		elif _finish_tool() and (brushing or event.position.distance_to(down_at)>9):
			_brush_segment(last_pointer_pos if brushing else down_at,event.position)
		elif mode in ["","move"] and (sweeping or event.position.distance_to(down_at)>9):
			if not sweeping and garden.movable(down_cell) and (mode=="move" or Time.get_ticks_msec()-down_ms>=300):
				_start_drag(event.position)
			elif mode=="":
				sweeping=true
				sweep(last_pointer_pos,event.position)
		last_pointer_pos=event.position
		return
	else: return
	if is_down:
		if pressed: return
		pointer=id
		pressed=true
		dragging=false
		sweeping=false
		stroke_amount=0
		last_pointer_pos=location
		down_at=location
		down_ms=Time.get_ticks_msec()
		down_cell=pick_cell(location,mode in ["","move","inspect","remove","sell","discard"])
	elif pressed and pointer==id:
		pressed=false
		pointer=-2
		if brushing:
			_brush_segment(last_pointer_pos,location)
			_end_brush(true)
		elif sweeping:
			sweep(last_pointer_pos,location)
			sweeping=false
		elif dragging:
			_update_drag(location)
			var cell:=marker_cell
			_clear_lift()
			if not _move_selected(cell):
				reset_tool()
				refresh_marks()
				update_hud()
		else:
			interact(pick_cell(location,mode in ["","move","inspect","remove","sell","discard"]))
