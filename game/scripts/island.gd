extends Node3D

const Garden = preload("res://scripts/garden.gd")
const Models = preload("res://scripts/models.gd")
const Hud = preload("res://scripts/hud.gd")
const MISSING := Vector2i(99,99)
const STEP_TIME := 1.05

var garden := Garden.new()
var art := Models.new()
var hud := Hud.new()
var camera := Camera3D.new()
var board := Node3D.new()
var marks := Node3D.new()
var plants := {}
class Worker:
	var model: Node3D
	var route: Array[Vector2i]
	var leg := 0
	var stride := 0.0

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
	reset_tool()
	hud.modal.hide()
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
	var restored:=Garden.new()
	if not restored.decode(raw):
		hud.feedback.text="Invalid save. Your current island is safe."
		return
	garden=restored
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
		garden.settle(now())
		save()
		pressed=false
		pointer=-2

func _frame_camera() -> void:
	var size_px:=get_viewport().get_visible_rect().size
	if size_px.y<=0: return
	var aspect:=size_px.x/size_px.y
	var middle:=Vector3(.30,0,.36)
	var extent:=3.30
	for cell:Vector2i in garden.ground:
		extent=maxf(extent,Vector2(cell.x-middle.x,cell.y-middle.z).length()+.75)
	if mode=="land": extent+=.62
	camera.size=maxf(7.10,maxf(extent*1.78/aspect,extent*1.62))
	camera.position=middle+Vector3(6.8,9.8,8.4)
	camera.look_at(middle)
	camera.v_offset=-.08

func rebuild() -> void:
	for child in board.get_children():
		board.remove_child(child)
		child.queue_free()
	plants.clear()
	for cell:Vector2i in garden.ground:
		art.tile(board,cell,garden.ground[cell])
	for cell:Vector2i in garden.ground:
		if garden.ground[cell] in ["home","cottage"]:
			art.cottage(board,cell,cell==Garden.HOME)
	for cell:Vector2i in garden.pines:
		art.pine(board,cell)
	for cell:Vector2i in garden.pots:
		plants[cell]=art.planter(board,cell,garden.pansies.has(cell))
	for home:Vector2i in workers.keys():
		if garden.ground.get(home) not in ["home","cottage"]:
			workers[home].model.queue_free()
			workers.erase(home)
	for home:Vector2i in garden.ground:
		if garden.ground[home] not in ["home","cottage"]: continue
		var fresh:=not workers.has(home)
		if fresh:
			var worker:=Worker.new()
			worker.model=art.gardener(self,home==Garden.HOME)
			workers[home]=worker
		var w:=workers[home]
		var previous:=w.route[w.leg] if not w.route.is_empty() else home
		w.route=garden.walk_route(home)
		w.leg=maxi(0,w.route.find(previous))
		w.stride=0 if home==Garden.HOME else STEP_TIME*.45
		var start:=w.route[w.leg] if not w.route.is_empty() else home
		w.model.position=Vector3(start.x,.067,start.y)
	refresh_marks()
	_frame_camera()

func refresh_marks() -> void:
	for child in marks.get_children():
		marks.remove_child(child)
		child.queue_free()
	var tool:="move" if mode=="drop" else mode
	for x in range(-Garden.BOUND,Garden.BOUND+1):
		for z in range(-Garden.BOUND,Garden.BOUND+1):
			var cell:=Vector2i(x,z)
			var ok:bool=garden.movable(cell) if mode=="move" else garden.can_place(tool,cell)
			if not ok or mode=="": continue
			var y:=-.345 if tool=="land" else .055
			var marker:=art.group(marks,Vector3(x,y,z))
			for sign_x:float in [-1,1]:
				for sign_z:float in [-1,1]:
					art.box(marker,Vector3(sign_x*.34,0,sign_z*.42),Vector3(.19,.024,.026),"fff3b9")
					art.box(marker,Vector3(sign_x*.42,0,sign_z*.34),Vector3(.026,.024,.19),"fff3b9")

func _process(delta:float) -> void:
	elapsed+=delta
	var stamp:=now()
	var earned:=garden.settle(stamp)
	if earned>0 and stamp-last_write>=10: save()
	if pressed and not dragging and not sweeping and mode=="" and garden.movable(down_cell) and Time.get_ticks_msec()-down_ms>400:
		begin_move(down_cell)
		dragging=true
	for cell:Vector2i in plants:
		var plant:Node3D=plants[cell]
		var progress:=1.0-clampf((float(garden.pots[cell])-stamp)/garden.bloom_time(cell),0,1)
		plant.scale=Vector3.ONE*(.19+.81*progress)
		plant.rotation.z=.034*sin(elapsed*1.6+cell.x)
	for w:Worker in workers.values():
		if w.route.is_empty(): continue
		w.stride+=minf(delta,0.15)
		if w.stride>=STEP_TIME:
			w.stride-=STEP_TIME
			w.leg=(w.leg+1)%w.route.size()
			var here:=w.route[w.leg]
			for d:Vector2i in Garden.STEPS:
				if garden.harvest(here+d,stamp):
					save()
					say("Gardener picked a %s  ·  +$%d" % [garden.species_name(here+d).to_lower(),garden.flower_value(here+d)/100])
					break
		var a:=w.route[w.leg]
		var b:=w.route[(w.leg+1)%w.route.size()]
		var t:=w.stride/STEP_TIME
		var pt:=Vector2(a).lerp(Vector2(b),t)
		w.model.position=Vector3(pt.x,.066+.017*absf(sin(t*TAU)),pt.y)
		if a!=b: w.model.rotation.y=atan2(b.x-a.x,b.y-a.y)
	if last_draw!=stamp:
		update_hud()
		last_draw=stamp

func say(message:String, seconds:=3) -> void:
	toast=message
	toast_until=Time.get_ticks_msec()+seconds*1000

func update_hud() -> void:
	var title:="Your island"
	var sub:="Pick a daisy or choose a tool to keep building."
	if mode!="":
		match mode:
			"move":
				title="Choose what to move"
				sub="Tap a flowerpot or pine."
			"drop":
				title="Move the pine" if garden.pines.has(picked) else "Move the pot"
				sub="Tap a marked grass tile."
			"land":
				title="Extend the shore"
				sub="Tap a marked water tile to add land for $4."
			"path":
				title="Lay a path"
				sub="Tap an empty grass tile to lay paving for $2."
			"cottage":
				title="Build a cottage"
				sub="Choose grass beside the connected path. A new gardener moves in."
			"pine":
				title="Plant a pine"
				sub="Choose open grass. Each pine adds $0.02 per second."
			"pansy":
				title="Plant a pansy"
				sub="Choose open grass. A purple pansy sells for $5."
			"pot":
				title="Plant a daisy"
				sub="Tap an empty grass tile to place a pot for $8."
	elif garden.goal_ready and not garden.goal_claimed:
		title="Beside the path"
		sub="Your gardener can reach the pot. Collect your reward."
	elif garden.harvested==0:
		title="Your first daisy"
		sub="Tap the flower when its white petals open."
	elif not garden.goal_ready:
		title="Give the gardener a hand"
		sub="Hold the pot and move it beside the path, or use Move."
	elif garden.pots.size()==1:
		title="A second flower bed"
		sub="Add a land tile, then choose Pot to plant another daisy."
	elif garden.pansy_unlocked() and garden.pansies.is_empty():
		title="Your first pansy"
		sub="Save $12 to plant a pansy. Swipe across open blooms to harvest a row."
	elif not garden.pansies.is_empty() and garden.pines.is_empty():
		title="Room for a pine"
		sub="Plant a pine on open grass for $18 to increase idle earnings."
	elif not garden.pines.is_empty() and not garden.ground.values().has("cottage"):
		title="A home for another gardener"
		sub="Build a $36 cottage beside a path to hire a second gardener."
	var message:=toast if Time.get_ticks_msec()<toast_until else storage_error
	hud.tools.pansy.visible=garden.pansy_unlocked()
	hud.tools.pine.visible=not garden.pansies.is_empty()
	hud.tools.cottage.visible=not garden.pines.is_empty()
	hud.display(mode,garden.cents,garden.income_rate(),title,sub,garden.goal_ready and not garden.goal_claimed and mode=="",message)

func reset_tool() -> void:
	mode=""
	picked=MISSING

func select_tool(tool:String) -> void:
	if mode==tool or (tool=="move" and mode=="drop"):
		reset_tool()
	else:
		mode=tool
		picked=MISSING
	refresh_marks()
	_frame_camera()
	update_hud()

func begin_move(cell:Vector2i) -> void:
	mode="drop"
	picked=cell
	refresh_marks()
	update_hud()

func _claim() -> void:
	if garden.collect_goal():
		save()
		say("+$10  ·  Path reward")
	update_hud()

func pick_cell(at:Vector2, include_plants:bool) -> Vector2i:
	if include_plants:
		var closest:=MISSING
		var best:=INF
		for cell:Vector2i in garden.ground:
			if not garden.movable(cell): continue
			var height:=1.04 if garden.pines.has(cell) else .68
			var top:=camera.unproject_position(Vector3(cell.x,height,cell.y))
			var base:=camera.unproject_position(Vector3(cell.x,.12,cell.y))
			var p:=Geometry2D.get_closest_point_to_segment(at,base,top)
			var radius:=maxf(13,camera.unproject_position(Vector3(cell.x+.32,.12,cell.y)).distance_to(base))
			var dist:=p.distance_to(at)
			if dist<radius and dist<best:
				closest=cell
				best=dist
		if closest!=MISSING: return closest
	var height:=-.345 if mode=="land" else 0.0
	var hit:Variant=Plane(Vector3.UP,height).intersects_ray(camera.project_ray_origin(at),camera.project_ray_normal(at))
	return MISSING if hit==null else Vector2i(roundi(hit.x),roundi(hit.z))

func interact(cell:Vector2i) -> void:
	if mode=="drop":
		if garden.move_item(picked,cell):
			reset_tool()
			rebuild()
			save()
		else: say("Choose an empty marked grass tile")
	elif mode=="move":
		if garden.movable(cell): begin_move(cell)
	elif mode!="":
		if garden.buy(mode,cell,now()):
			reset_tool()
			rebuild()
			save()
		elif garden.cents<int(Garden.PRICES[mode]): say("Harvest more daisies to afford this")
		else: say("Choose a marked tile")
	elif garden.harvest(cell,now()):
		say("+$%d  ·  %s picked" % [garden.flower_value(cell)/100,garden.species_name(cell)])
		save()
	elif garden.pines.has(cell):
		say("Pine  ·  +$0.02 / sec")
	elif garden.pots.has(cell):
		say("%s growing  ·  %ds" % [garden.species_name(cell), maxi(0,int(garden.pots[cell])-now())])
	update_hud()

func sweep(from: Vector2, to: Vector2) -> void:
	var amount:=0
	var count:=0
	var stamp:=now()
	var samples:=maxi(1,ceili(from.distance_to(to)/9.0))
	for i in range(samples+1):
		var cell:=pick_cell(from.lerp(to,float(i)/samples),true)
		if garden.harvest(cell,stamp):
			count+=1
			amount+=garden.flower_value(cell)
	if count>0:
		save()
		say("+$%d  ·  %d picked" % [amount/100,count])
		update_hud()

func _unhandled_input(event:InputEvent) -> void:
	if hud.modal.visible: return
	if event is InputEventMouse and event.device==InputEvent.DEVICE_ID_EMULATION: return
	var location:=Vector2.ZERO
	var id:=-2
	var is_down:=false
	if event is InputEventScreenTouch:
		id=event.index
		is_down=event.pressed
		location=event.position
	elif event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
		id=-1
		is_down=event.pressed
		location=event.position
	elif event is InputEventScreenDrag or event is InputEventMouseMotion:
		if not pressed or dragging or mode!="": return
		if event is InputEventScreenDrag and event.index!=pointer: return
		if sweeping or event.position.distance_to(down_at)>9:
			if not sweeping and garden.movable(down_cell) and Time.get_ticks_msec()-down_ms>=300:
				begin_move(down_cell)
				dragging=true
			else:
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
		last_pointer_pos=location
		down_at=location
		down_ms=Time.get_ticks_msec()
		down_cell=pick_cell(location,mode in ["","move"])
	elif pressed and pointer==id:
		pressed=false
		pointer=-2
		var cell:=pick_cell(location,mode in ["","move"])
		if sweeping:
			sweep(last_pointer_pos,location)
		elif not (dragging and cell==picked):
			interact(cell)
		dragging=false
