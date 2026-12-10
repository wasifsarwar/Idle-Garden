extends Node3D

const Garden = preload("res://scripts/garden.gd")
const Models = preload("res://scripts/models.gd")
const Gardeners = preload("res://scripts/gardeners.gd")
const Hud = preload("res://scripts/hud.gd")
const ButterflyVisitors = preload("res://scripts/butterflies.gd")
const Postcard = preload("res://scripts/postcard.gd")
const Furnishings = preload("res://scripts/furnishings.gd")
const MISSING := Vector2i(99,99)
const STEP_TIME := Gardeners.STEP_TIME
const Worker = Gardeners.Worker
# Water placement uses the sea surface for both picking and outlines.
const WATER_TOOLS := ["land","bridge"]
const LIT_BLOOM_SCALE := 1.2
const STALE_BATCH := "The totals changed. Review them again."

var garden := Garden.new()
var art := Models.new()
var butterfly_visitors := ButterflyVisitors.new()
var hud := Hud.new()
var camera := Camera3D.new()
var postcard: Postcard
var board := Node3D.new()
var marks := Node3D.new()
var plants := {}
var lit_plants: Dictionary[Vector2i,bool] = {}
var bloom_seconds: Dictionary[Vector2i,int] = {}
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
# Selected flowerpots live only here, never in the save, and clear with the tool.
var selected: Dictionary[Vector2i,bool] = {}
var group_anchor := MISSING
var group_target := MISSING

var gardeners := Gardeners.new()
var workers: Dictionary[Vector2i, Worker]:
	get: return gardeners.by_home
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
	add_child(gardeners)
	gardeners.harvested.connect(_on_gardener_harvested)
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
	hud.can_reach_pot = gardeners.can_reach_pot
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
	if OS.has_feature("web"):
		RenderingServer.frame_post_draw.connect(_finish_web_loading, CONNECT_ONE_SHOT)

func _finish_web_loading() -> void:
	var loading := JavaScriptBridge.get_interface("SproutLoading")
	if loading:
		loading.ready()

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
	gardeners.clear_residents()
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
	gardeners.clear_residents()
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
		_interrupt_batch()
		garden.settle(now())
		save()

func _frame_camera() -> void:
	if postcard and postcard.visible:
		postcard.frame_camera()
		return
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
	if mode in WATER_TOOLS: extent+=.62
	var fit:=maxf(7.10,maxf(extent*1.78/aspect,extent*1.62))
	if mode=="land":
		# Detached islets can begin anywhere. Keep the full build area in view at 1x.
		middle=Vector3.ZERO
		extent=Vector2.ONE.length()*(Garden.BOUND+.6)
		fit=maxf(2.0*extent/aspect,1.62*extent)
	var pan_limit:=extent*(1.0-1.0/zoom_factor)
	view_pan=view_pan.limit_length(pan_limit)
	middle+=view_pan
	camera.size=fit/zoom_factor
	camera.position=middle+Vector3(6.8,9.8,8.4)
	camera.look_at(middle)
	camera.v_offset=-.08

func _retire(node:Node) -> void:
	if node.get_parent(): node.get_parent().remove_child(node)
	node.queue_free()

func _item_style(cell:Vector2i) -> String:
	if garden.decor.has(cell): return "%s:%d" % garden.decor[cell]
	if garden.pots.has(cell):
		return "%s:%d" % [garden.flower_id(cell),garden.pot_level(cell)]
	if garden.pines.has(cell): return "pine"
	var ground_type:String=garden.ground.get(cell,"")
	return ground_type if ground_type in ["home","cottage"] else ""

func _paint_tile(cell:Vector2i,finish:String) -> void:
	if tile_nodes.has(cell): _retire(tile_nodes[cell])
	var kind:String=garden.ground[cell]
	tile_nodes[cell]=art.bridge(board,cell,_links(cell)) if kind=="bridge" else art.tile(board,cell,kind,finish)

# Bit i is set when the neighbor at Garden.STEPS[i] is part of the island.
func _links(cell:Vector2i) -> int:
	var links:=0
	for i in Garden.STEPS.size():
		if garden.ground.has(cell+Garden.STEPS[i]): links|=1<<i
	return links

func _refresh_cell(cell:Vector2i) -> void:
	var ground_type:String=garden.ground[cell]
	var finish:String=garden.finishes.get(cell,"")
	# A bridge deck follows the neighbors it joins, so it redraws when they change.
	var terrain:=ground_type+":"+(str(_links(cell)) if ground_type=="bridge" else finish)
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
	# Lamps, fountains and pots change only with board edits, so each frame reads these caches.
	lit_plants.clear()
	bloom_seconds.clear()
	for cell:Vector2i in plants:
		bloom_seconds[cell]=garden.bloom_time(cell)
		if garden.lamp_lit(cell): lit_plants[cell]=true
	gardeners.sync(garden, art, topology_changed)
	_prune_selection()
	var new_sightings:=butterfly_visitors.sync(garden)
	if new_sightings!=0 and is_node_ready():
		for id:int in ButterflyVisitors.VISITORS.size():
			if new_sightings & (1 << id):
				say("%s spotted · Help: Field guide" % ButterflyVisitors.VISITORS[id].name,4)
				break
	refresh_marks()
	_frame_camera()

func _on_gardener_harvested(amount: int) -> void:
	save()
	say(_payout(amount))

func _eligible(tool:String,cell:Vector2i) -> bool:
	match tool:
		"move": return garden.movable(cell)
		"drop": return garden.can_place("move",cell)
		"inspect": return garden.pots.has(cell) or garden.decor.has(cell)
		"remove","sell": return garden.refund(cell)>=0
		"select": return garden.pots.has(cell) and not selected.has(cell)
		"group": return false
		_: return garden.can_place(tool,cell)

func refresh_marks() -> void:
	for child in marks.get_children(): _retire(child)
	if mode.is_empty(): return
	var positions:=PackedVector3Array()
	var height:=-.345 if mode in WATER_TOOLS else .06
	for x in range(-Garden.BOUND,Garden.BOUND+1):
		for z in range(-Garden.BOUND,Garden.BOUND+1):
			if not _eligible(mode,Vector2i(x,z)): continue
			positions.append(Vector3(x,height,z))
	_draw_outlines(positions)
	if mode in ["select","group"]: _draw_selection()

func _draw_outlines(positions:PackedVector3Array) -> void:
	if positions.is_empty(): return
	# All destination outlines share a single draw call.
	var parts:Array[Transform3D]=[]
	for pt in positions:
		for sx:float in [-1,1]:
			for sz:float in [-1,1]:
				parts.append(Transform3D(Basis.from_scale(Vector3(.18,.022,.024)),pt+Vector3(sx*.34,0,sz*.42)))
				parts.append(Transform3D(Basis.from_scale(Vector3(.024,.022,.18)),pt+Vector3(sx*.42,0,sz*.34)))
	_add_marks("fff3b9",parts)

func _add_marks(color:String,parts:Array[Transform3D]) -> void:
	var mesh:=BoxMesh.new()
	mesh.size=Vector3.ONE
	mesh.material=art.mat(color)
	var batch:=MultiMesh.new()
	batch.transform_format=MultiMesh.TRANSFORM_3D
	batch.mesh=mesh
	batch.instance_count=parts.size()
	for index in parts.size(): batch.set_instance_transform(index,parts[index])
	var instance:=MultiMeshInstance3D.new()
	instance.multimesh=batch
	instance.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	marks.add_child(instance)

# Selected pots wear a solid frame. During a group move the chosen pot gets an
# inner frame and every destination shows whether it is open.
func _draw_selection() -> void:
	var cells:=_selection()
	_frame_cells(cells,.44,.06,"585a88")
	if group_anchor==MISSING: return
	_frame_cells([group_anchor],.32,.05,"fff3b9")
	if group_target==MISSING: return
	var targets:=garden.group_destinations(cells,group_target-group_anchor)
	for dest:Vector2i in targets: art.drop_marker(marks,dest,targets[dest] and group_target!=group_anchor)

func _frame_cells(cells:Array,half:float,thick:float,color:String) -> void:
	if cells.is_empty(): return
	var parts:Array[Transform3D]=[]
	for cell:Vector2i in cells:
		var at:=Vector3(cell.x,.075,cell.y)
		for side:float in [-half,half]:
			parts.append(Transform3D(Basis.from_scale(Vector3(half*2+thick,.03,thick)),at+Vector3(0,0,side)))
			parts.append(Transform3D(Basis.from_scale(Vector3(thick,.03,half*2+thick)),at+Vector3(side,0,0)))
	_add_marks(color,parts)

func _process(delta:float) -> void:
	elapsed+=delta
	var stamp:=now()
	var earned:=garden.settle(stamp)
	if earned>0 and stamp-last_write>=10: save()
	if pressed and not dragging and not sweeping and mode in ["","move"] and garden.movable(down_cell) and Time.get_ticks_msec()-down_ms>400:
		_start_drag(last_pointer_pos)
	for cell:Vector2i in plants:
		var plant:Node3D=plants[cell]
		var progress:=1.0-clampf((float(garden.pots[cell])-stamp)/bloom_seconds[cell],0,1)
		plant.scale=Vector3.ONE*(.19+.81*progress)*(LIT_BLOOM_SCALE if lit_plants.has(cell) else 1.0)
		plant.rotation.z=.034*sin(elapsed*1.6+cell.x)
	gardeners.advance(delta, elapsed, stamp)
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
			"bridge": detail="Tap water beside the island to add a bridge. Select Done when finished."
			"inspect": detail="Choose a flower or a decoration."
			"remove","sell": detail="Tap an item to see its refund."
			"select": detail="Tap flowerpots to select them, then choose Actions."
			"group":
				match _group_stage():
					"anchor": detail="Tap the selected pot you want to place first."
					"target": detail="Tap where that pot should go. The others keep their spacing."
					"valid": detail="Tap the same tile again or choose Move here."
					_: detail="Every pot needs open grass. Choose another tile."
			"cottage": detail="Place on grass. A sidewalk lets the gardener reach flowers."
			_:
				detail="Tap to preview or drag to paint." if _finish_tool() else "Choose a marked tile."
		title="Building"
		if Furnishings.NAMES.has(mode):
			detail="Tap open grass to preview. Tap again to place."
			if decor_target!=MISSING:
				detail="Tap again to place %s for $%d." % [Furnishings.NAMES[mode],int(Garden.PRICES[mode])/100]
			if Furnishings.EFFECTS.has(mode): detail+=" "+Furnishings.EFFECTS[mode]
		if _finish_tool() and not brush_receipt.is_empty(): detail=brush_receipt
		if finish_preview!=MISSING: detail="Tap the same tile to buy this finish."
		if brushing:
			var count:=brush_cells.size()
			detail="%d %s · %s" % [count,"tile" if count==1 else "tiles",hud._money(count*int(Garden.PRICES[mode]))]
			detail+=" · Budget reached" if brush_full else " · Release to paint"
		if mode in ["select","group"]: title="Selecting pots"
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
	hud.selection_count=selected.size()
	hud.group_stage=_group_stage()
	# Batch sheets exist only while pots are selected, so a cleared selection never leaves a quote open.
	if hud.sheet_mode in ["batch","batch_sell"] and (mode!="select" or selected.is_empty()): hud.close_panels()
	if hud.sheet_mode=="batch": hud.refresh_batch(_batch_plan(now()))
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
	selected.clear()
	group_anchor=MISSING
	group_target=MISSING
	if hud.sheet_mode in ["batch","batch_sell"]: hud.close_panels()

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
	var hit:=_surface(at,-.345 if mode in WATER_TOOLS else 0.0)
	return Vector2i(roundi(hit.x),roundi(hit.z))

func _move_selected(cell:Vector2i) -> bool:
	var from:=picked
	if not garden.move_item(from,cell): return false
	gardeners.move_home(from, cell)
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
			if garden.remove_item(cell,now()):
				reset_tool()
				rebuild()
				save()
		"batch_open","batch_harvest","batch_upgrade","batch_sell_offer","batch_sell","batch_move","selection_clear":
			if mode=="select": _batch_action(action,value)
		"group_confirm":
			if mode=="group": _commit_group()
		"group_cancel":
			if mode=="group":
				mode="select"
				group_anchor=MISSING
				group_target=MISSING
				refresh_marks()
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
		"remove","sell":
			if garden.ground.has(cell): hud.confirm_removal(cell,garden,mode)
		"select":
			if not garden.pots.has(cell): say("Tap a flowerpot to select it.")
			elif selected.has(cell): selected.erase(cell)
			else: selected[cell]=true
			refresh_marks()
		"group":
			if group_anchor==MISSING:
				if selected.has(cell): group_anchor=cell
				else: say("Tap one of the selected pots first.")
			elif cell==group_target: _commit_group()
			elif cell==group_anchor:
				group_anchor=MISSING
				group_target=MISSING
			else: group_target=cell
			refresh_marks()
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
			elif gardeners.needs_sidewalk(cell):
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
				var cottage:=mode=="cottage"
				if mode not in WATER_TOOLS: reset_tool()
				rebuild()
				save()
				if cottage and gardeners.needs_sidewalk(cell): say("Connect a sidewalk.")
			elif garden.cents<int(Garden.PRICES.get(mode,0)):
				say("More coins needed.")
			else:
				say("Choose a marked tile.")
	update_hud()

func _picks_items() -> bool:
	return mode in ["","move","inspect","remove","sell","select"] or (mode=="group" and group_anchor==MISSING)

func _selection() -> Array:
	var cells:Array=selected.keys()
	cells.sort()
	return cells

func _prune_selection() -> void:
	for cell:Vector2i in selected.keys():
		if not garden.pots.has(cell): selected.erase(cell)
	if not selected.has(group_anchor):
		group_anchor=MISSING
		group_target=MISSING
	if mode=="group" and selected.is_empty(): mode="select"

# Each quote carries a token of the exact pots and total it shows. A batch
# applies only while a fresh quote still produces the same token.
func _batch_plan(stamp:int) -> Dictionary:
	var plan:=garden.batch_plan(_selection(),stamp)
	plan.upgrade_token="%d|%s" % [plan.upgrade_cost,str(plan.upgrade)]
	plan.sell_token="%d|%s" % [plan.refund,str(plan.pots)]
	return plan

func _show_batch(plan:Dictionary,note:="") -> void:
	if plan.pots.is_empty(): hud.close_panels()
	else: hud.show_batch(plan,note)

func _batch_action(action:String,token:String) -> void:
	var stamp:=now()
	var plan:=_batch_plan(stamp)
	match action:
		"batch_open": _show_batch(plan)
		"selection_clear":
			selected.clear()
			refresh_marks()
		"batch_move":
			if plan.pots.is_empty(): return
			hud.close_panels()
			mode="group"
			group_anchor=plan.pots[0] if plan.pots.size()==1 else MISSING
			group_target=MISSING
			refresh_marks()
		"batch_harvest":
			var result:=garden.harvest_pots(plan.pots,stamp)
			if result.picked==0:
				_show_batch(_batch_plan(stamp),"Nothing is ripe yet.")
				return
			save()
			hud.close_panels()
			say("Picked %d  ·  %s" % [result.picked,_payout(result.paid)])
		"batch_upgrade":
			if token!=plan.upgrade_token or plan.upgrade.is_empty():
				_show_batch(plan,STALE_BATCH)
			elif garden.upgrade_pots(plan.upgrade,plan.upgrade_cost,stamp):
				hud.close_panels()
				rebuild()
				save()
				say("Upgraded %s  ·  −%s" % [hud._pot_count(plan.upgrade.size()),hud._money(plan.upgrade_cost)])
			else: _show_batch(_batch_plan(stamp),"More coins needed.")
		"batch_sell_offer":
			if plan.sellable: hud.confirm_batch_sale(plan)
			else: _show_batch(plan)
		"batch_sell":
			if token!=plan.sell_token or not plan.sellable:
				_show_batch(plan,STALE_BATCH)
			elif garden.sell_pots(plan.pots,plan.refund,stamp):
				hud.close_panels()
				rebuild()
				save()
				say("Sold %s  ·  %s" % [hud._pot_count(plan.pots.size()),_payout(plan.refund)])

func _group_stage() -> String:
	if mode!="group": return ""
	if group_anchor==MISSING: return "anchor"
	if group_target==MISSING: return "target"
	var offset:=group_target-group_anchor
	if offset==Vector2i.ZERO or garden.group_destinations(_selection(),offset).values().has(false): return "blocked"
	return "valid"

# The whole group moves by the anchor's offset in one save, or not at all.
func _commit_group() -> void:
	if _group_stage()!="valid":
		say("Every pot needs open grass.")
		return
	var cells:=_selection()
	var offset:=group_target-group_anchor
	if not garden.move_pots(cells,offset):
		say("Every pot needs open grass.")
		return
	var moved:Dictionary[Vector2i,bool]={}
	for cell:Vector2i in cells: moved[cell+offset]=true
	selected=moved
	group_anchor=MISSING
	group_target=MISSING
	mode="select"
	rebuild()
	save()
	say("Moved %s" % hud._pot_count(cells.size()))

# Leaving the game drops an unconfirmed destination and any open batch sheet,
# so nothing confirmed before the interruption can apply afterwards.
func _interrupt_batch() -> void:
	if hud.sheet_mode in ["batch","batch_sell"]: hud.close_panels()
	if group_target!=MISSING:
		group_target=MISSING
		refresh_marks()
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
		down_cell=pick_cell(location,_picks_items())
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
			interact(pick_cell(location,_picks_items()))
