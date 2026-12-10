extends SceneTree

const Garden=preload("res://scripts/garden.gd")
const Island=preload("res://scripts/island.gd")
const Furnishings=preload("res://scripts/furnishings.gd")
var failures:=0

# Records each deck the island draws while keeping the real bridge model.
class BridgeArt extends "res://scripts/models.gd":
	var decks:Array[Vector3i]=[]

	func bridge(p:Node3D,cell:Vector2i,links:int) -> Node3D:
		decks.append(Vector3i(cell.x,cell.y,links))
		return super(p,cell,links)

func check(ok:bool,detail:String) -> void:
	if not ok:
		push_error(detail)
		failures+=1

func _initialize() -> void:
	call_deferred("run")

# Touch the far corner of a water tile. Picking at grass height would choose the next tile.
func tap_water(game:Island,cell:Vector2i) -> void:
	var spot:=game.camera.unproject_position(Vector3(cell.x+.4,-.345,cell.y+.4))
	for down:bool in [true,false]:
		var touch:=InputEventScreenTouch.new()
		touch.position=spot
		touch.pressed=down
		game._unhandled_input(touch)

func sheet_button(game:Island,caption:String) -> Button:
	for child in game.hud.sheet_body.get_children():
		if child is Button and child.text==caption: return child
	return null

func check_catalog_layout(game:Island,state:String) -> void:
	for category:String in game.hud.catalog.CATEGORIES:
		game.hud._show_category(category)
		for dimensions:Vector2i in [Vector2i(320,568),Vector2i(390,844),Vector2i(844,390),Vector2i(420,760)]:
			root.size=dimensions
			for _frame in 5: await process_frame
			var overflow:Array[String]=[]
			for key:String in game.hud.catalog.CATEGORIES[category]:
				var item:Button=game.hud.tools[key]
				var caption:Label=game.hud.tool_captions[key]
				var padding:=item.get_theme_stylebox("normal")
				var inner:=Rect2(item.global_position+padding.get_offset(),item.size-padding.get_minimum_size())
				if not inner.grow(.5).encloses(caption.get_global_rect()):
					overflow.append("%s (%d text px in %d button px)" % [key,caption.size.y,item.size.y])
				check(caption.get_visible_line_count()==caption.get_line_count(),
					"%s at %s: every line of %s is visible" % [state,dimensions,key])
			check(overflow.is_empty(),"%s %s at %s: labels stay inside their rounded buttons: %s" % [state,category,dimensions,", ".join(overflow)])
			check(root.get_visible_rect().grow(.5).encloses(game.hud.catalog._shelf.get_global_rect()),
				"%s %s at %s: the expanded menu stays on screen" % [state,category,dimensions])
	game.hud.close_panels()
	root.size=Vector2i(420,760)
	for _frame in 5: await process_frame

func run() -> void:
	var args:=OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("Pass an empty scratch directory after --")
		quit(2)
		return
	root.size=Vector2i(420,760)
	var game:=Island.new()
	var art:=BridgeArt.new()
	game.art=art
	game.save_directory=args[0]
	root.add_child(game)
	await process_frame
	var g=game.garden
	var hud=game.hud
	await check_catalog_layout(game,"Locked")
	g.cents=20000
	g.xp=int(Garden.LEVEL_XP[Garden.BRIDGE_LEVEL-1])-1
	game.update_hud()
	hud.categories.Ground.pressed.emit()
	check(hud.open_category=="Ground" and hud.tools.bridge.is_visible_in_tree(),"Ground shelf offers bridges")
	check(hud.tools.bridge.disabled and hud.tool_captions.bridge.text=="Bridge  $6\nGarden level 3","Bridges stay locked with their hint below level 3")
	g.xp+=1
	game.update_hud()
	check(not hud.tools.bridge.disabled and hud.tool_captions.bridge.text=="Bridge  $6","Level 3 unlocks the $6 bridge")
	var overview:float=game.camera.size
	hud.tools.bridge.pressed.emit()
	check(game.mode=="bridge" and hud.active_label.text=="Bridge · $6 each","Choosing Bridge equips the tool with its price")
	check(game.camera.size>overview,"The bridge tool widens the view over the water")
	var eligible:=0
	var on_water:=true
	for x in range(-Garden.BOUND,Garden.BOUND+1):
		for z in range(-Garden.BOUND,Garden.BOUND+1):
			var cell:=Vector2i(x,z)
			if g.can_place("bridge",cell):
				eligible+=1
				on_water=on_water and not g.ground.has(cell)
	# One batch draws eight corner strokes for each marked tile.
	var outlines:=game.marks.get_children()
	check(eligible>0 and on_water and outlines.size()==1 and outlines[0].multimesh.instance_count==eligible*8,"Marks outline every open water tile a bridge can reach")
	var east:=Vector2i(2,0)
	var beyond:=Vector2i(3,0)
	var cents:int=g.cents
	tap_water(game,east)
	check(g.ground.get(east)=="bridge" and g.cents==cents-600 and game.mode=="bridge","A tap on the water buys a bridge and keeps the tool")
	check(art.decks.back()==Vector3i(east.x,east.y,8),"The deck is drawn joined to the sidewalk on its left")
	var deck:Node3D=game.tile_nodes.get(east)
	var style:String=game.tile_styles.get(east,"")
	tap_water(game,beyond)
	check(g.ground.get(beyond)=="bridge" and art.decks.back()==Vector3i(beyond.x,beyond.y,8),"A bridge extends from another bridge")
	check(art.decks.has(Vector3i(east.x,east.y,10)) and game.tile_styles.get(east)!=style and not is_same(deck,game.tile_nodes.get(east)),"The first deck redraws to join its new neighbor")
	hud.done_button.pressed.emit()
	check(game.mode=="","Done puts the bridge tool away")
	hud.categories.Ground.pressed.emit()
	hud.tools.land.pressed.emit()
	var shore:=Vector2i(4,0)
	var drawn:int=art.decks.size()
	cents=g.cents
	tap_water(game,shore)
	check(g.ground.get(shore)=="grass" and g.cents==cents-400 and game.mode=="land","Land can be bought beyond a bridge")
	check(art.decks.slice(drawn).has(Vector3i(beyond.x,beyond.y,10)),"The bridge redraws to meet the new land")
	var detached:=Vector2i(-Garden.BOUND,Garden.BOUND)
	var target:=game.camera.unproject_position(Vector3(detached.x,-.345,detached.y))
	check(root.get_visible_rect().has_point(target),"Detached corner is visible from the land tool")
	cents=g.cents
	tap_water(game,detached)
	check(g.ground.get(detached)=="grass" and g.cents==cents-400,"Touching distant water buys a detached islet")
	tap_water(game,detached)
	check(g.cents==cents-400 and game.mode=="land","A repeat tap leaves the wallet and land tool alone")
	check(not g.can_place("land",detached+Vector2i.DOWN),"Detached land respects the map boundary")
	var restored:=Garden.new()
	check(restored.decode(g.encode()) and restored.ground.get(detached)=="grass","Detached land persists after a save round trip")
	var north:=Vector2i(2,-1)
	game.select_tool("bridge")
	tap_water(game,north)
	check(art.decks.has(Vector3i(east.x,east.y,11)),"A deck joins neighbors on three sides")
	game.select_tool("remove")
	game.interact(north)
	var sell:=sheet_button(game,"Sell for $3")
	check(hud.sheet_mode=="remove" and hud.sheet_title.text=="Remove bridge" and sell!=null,"The removal sheet names the bridge and quotes half its price")
	drawn=art.decks.size()
	cents=g.cents
	if sell: sell.pressed.emit()
	check(not g.ground.has(north) and not game.tile_nodes.has(north) and g.cents==cents+300,"Selling a bridge returns the water and refunds $3")
	check(art.decks.slice(drawn)==[Vector3i(east.x,east.y,10)],"Only the remaining neighbor redraws")
	var lit:=Vector2i(0,1)
	var lamp:=Vector2i(1,1)
	var plain:=Garden.START_POT
	game.select_tool("pot")
	game.interact(lit)
	game.select_tool("lamp")
	game.interact(lamp)
	check(hud.active_label.text=="Garden lamp · "+Furnishings.EFFECTS.lamp and hud.help_details.ends_with(Furnishings.EFFECTS.lamp),"The lamp preview explains its effect before purchase")
	hud.place_decor_button.pressed.emit()
	check(g.pots.has(lit) and g.decor.get(lamp)==["lamp",0],"Planted a daisy beside a new lamp")
	var ripe_at:int=game.now()+4
	g.pots[lit]=ripe_at
	g.pots[plain]=ripe_at
	game._process(0.0)
	var lit_size:float=game.plants[lit].scale.x
	var plain_size:float=game.plants[plain].scale.x
	check(plain_size>0 and is_equal_approx(lit_size,plain_size*Island.LIT_BLOOM_SCALE),"A lamp draws its neighbor's bloom 1.2× larger at the same growth")
	g.pots[lit]=game.now()+60
	g.pots[plain]=game.now()+60
	game.interact(lit)
	check(hud.sheet_mode=="flower" and hud.flower_stats.text.contains("$4 per harvest\nLamp-lit"),"The inspector marks a lit pot and its raised payout")
	check(hud.flower_benefit.text.ends_with("and $6 per harvest."),"The upgrade preview keeps the lamp's extra level")
	game.interact(plain)
	check(not hud.flower_stats.text.contains("Lamp-lit") and hud.flower_benefit.text.ends_with("and $4 per harvest."),"An unlit pot shows its ordinary payouts")
	hud.close_panels()
	var spring:=Vector2i(0,2)
	game.select_tool("land")
	tap_water(game,spring)
	game.select_tool("fountain")
	game.interact(spring)
	game.interact(spring)
	check(g.decor.get(spring)==["fountain",0],"A second tap places the fountain")
	game.interact(spring)
	var effect:=hud.sheet_body.get_child(0) as Label
	check(hud.sheet_mode=="decor" and effect!=null and effect.text==Furnishings.EFFECTS.fountain,"The fountain's inspector explains its effect")
	hud.close_panels()
	game.interact(lit)
	check(hud.flower_stats.text.ends_with("Lamp-lit  ·  pays one level more\nFountain-fed  ·  regrows 1s faster"),"The inspector lists both neighboring effects")
	for upgrade in Garden.MAX_POT_LEVEL-1: hud.upgrade_button.pressed.emit()
	check(g.pot_level(lit)==Garden.MAX_POT_LEVEL and hud.flower_stats.text.ends_with("Lamp-lit  ·  pays one level more"),"A fully upgraded flower drops the fountain's speed-up")
	hud.close_panels()
	g.catalog|=Garden.UNLOCK_PINE
	game.update_hud()
	check(hud.tool_captions.pine.text=="Pine  $18\n+$0.02 / sec idle","The pine button shows its idle income")
	g.xp=int(Garden.LEVEL_XP.back())
	g.catalog=Garden.UNLOCK_PANSY|Garden.UNLOCK_PINE|Garden.UNLOCK_COTTAGE
	game.update_hud()
	await check_catalog_layout(game,"Unlocked")
	root.remove_child(game)
	game.free()
	if not failures: print("Bridges, working decorations and responsive catalog text layouts passed.")
	quit(1 if failures else 0)
