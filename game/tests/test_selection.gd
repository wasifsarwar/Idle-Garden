extends SceneTree

const Garden=preload("res://scripts/garden.gd")
const Island=preload("res://scripts/island.gd")
const T:=1_000_000
const A:=Vector2i(2,2)
const B:=Vector2i(1,2)
const C:=Vector2i(2,1)
const E:=Vector2i(-2,2)
var failures:=0

func check(ok:bool,detail:String) -> void:
	if not ok:
		push_error(detail)
		failures+=1

func _initialize() -> void:
	call_deferred("run")

# The starter island with every tile from -3 to 3 turned to grass. No pot sits
# beside a sidewalk, so gardeners never harvest behind a test's back.
func board(g:Garden,stamp:int) -> void:
	g.start(stamp)
	for x in range(-3,4):
		for z in range(-3,4):
			if not g.ground.has(Vector2i(x,z)): g.ground[Vector2i(x,z)]="grass"
	g.pots={A:stamp,B:stamp,C:stamp,E:stamp}

func run() -> void:
	var args:=OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("Pass an empty scratch directory after --")
		quit(2)
		return
	_preview()
	_harvest()
	_upgrade()
	_sale()
	_group_move()
	await _touch(args[0])
	if not failures: print("Pot selection passed preview, harvest race, upgrade, sale, group move, touch, interruption and layout checks.")
	quit(1 if failures else 0)

func _preview() -> void:
	var g:=Garden.new()
	board(g,T)
	g.pots[B]=T+50
	g.kinds[C]="pansy"
	g.upgrades[C]=Garden.MAX_POT_LEVEL
	var plan:=g.batch_plan([A,B,C,A,Vector2i(0,0),"x"],T)
	check(plan.pots==[A,B,C],"Previews list each selected pot once and ignore other tiles")
	check(plan.ripe==[A,C] and plan.payout==g.flower_value(A)+g.flower_value(C),"Previews pay only ripe pots")
	check(plan.upgrade==[A,B] and plan.upgrade_cost==800 and plan.maxed==[C],"Previews raise each pot one level and skip fully upgraded pots")
	check(plan.refund==400+400+600 and plan.sellable,"Previews quote the planting refund while another pot stays")
	check(not g.batch_plan([A,B,C,E],T).sellable,"Selling every pot is never offered")
	check(g.batch_plan([],T).pots.is_empty() and not g.batch_plan([],T).sellable,"An empty selection offers nothing")

func _harvest() -> void:
	var g:=Garden.new()
	board(g,T)
	g.pots[B]=T+50
	g.kinds[C]="pansy"
	g.upgrades[C]=2
	var due:=g.flower_value(A)+g.flower_value(C)
	var result:=g.harvest_pots([A,B,C,A],T)
	check(result.picked==2 and result.paid==due and g.cents==due and g.flows.harvest==due,"Batch harvest pays each ripe pot once")
	check(g.pots[B]==T+50 and g.pots[A]==T+g.bloom_time(A),"Growing pots stay untouched and picked pots replant")
	check(g.picks.daisy==1 and g.picks.pansy==2 and g.harvested==2,"Batch harvest records the same picks as single taps")
	var again:=g.harvest_pots([A,C],T)
	check(again.picked==0 and again.paid==0 and g.cents==due,"A second batch on the same pots pays nothing")
	# A gardener reaching a ripe pot first leaves only the rest for the player.
	g.pots[A]=T
	g.pots[E]=T
	check(g.harvest(A,T),"The gardener picks first")
	var cents:=g.cents
	var raced:=g.harvest_pots([A,E],T)
	check(raced.picked==1 and raced.paid==g.flower_value(E) and g.cents==cents+g.flower_value(E),"The player is not paid again for a pot a gardener picked")
	g.cents=Garden.MAX_MONEY-50
	g.pots[E]=T
	check(g.harvest_pots([E],T).paid==50,"The reported payout is what the wallet actually gained")

func _upgrade() -> void:
	var g:=Garden.new()
	board(g,T)
	g.upgrades[B]=4
	g.kinds[C]="pansy"
	g.upgrades[C]=Garden.MAX_POT_LEVEL
	g.pots[E]=T+1000
	var cells:=[A,B,E]
	var cost:=400+1600+400
	g.cents=cost-1
	var before:=g.encode()
	check(not g.upgrade_pots(cells,cost,T) and g.encode()==before,"A short wallet upgrades nothing")
	g.cents=cost
	before=g.encode()
	check(not g.upgrade_pots(cells,cost-400,T) and g.encode()==before,"A stale quote upgrades nothing")
	check(not g.upgrade_pots([A,B,C],400+1600,T) and g.encode()==before,"A fully upgraded pot rejects the whole batch")
	check(not g.upgrade_pots([A,A],800,T) and not g.upgrade_pots([A,Vector2i(0,0)],400,T) and not g.upgrade_pots([],0,T) and g.encode()==before,"Repeated, empty and non-pot lists upgrade nothing")
	check(g.upgrade_pots(cells,cost,T),"The quoted upgrade applies")
	check(g.pot_level(A)==2 and g.pot_level(B)==5 and g.pot_level(E)==2 and g.pot_level(C)==5,"Each pot rises exactly one level")
	check(g.cents==0 and g.flows.upgrade==cost,"The wallet pays the quoted total once")
	check(g.pots[A]==T and g.pots[E]==T+g.bloom_time(E),"Ripe pots stay ripe and growing pots bloom sooner, like single upgrades")

func _sale() -> void:
	var g:=Garden.new()
	board(g,T)
	g.kinds[C]="pansy"
	g.seeds[C]="poppy"
	g.upgrades[C]=3
	var before:=g.encode()
	check(not g.sell_pots([A,B,C,E],1800,T) and g.encode()==before,"Selling every pot is refused")
	check(not g.sell_pots([A,B,C],1399,T) and g.encode()==before,"A stale refund sells nothing")
	check(not g.sell_pots([A,A],800,T) and not g.sell_pots([A,Vector2i(0,0)],400,T) and g.encode()==before,"Repeated and non-pot lists sell nothing")
	check(g.sell_pots([A,B,C],1400,T),"The quoted sale applies")
	check(g.pots.keys()==[E] and not g.kinds.has(C) and not g.seeds.has(C) and not g.upgrades.has(C),"Sold pots leave no kind, seed or level behind")
	check(g.cents==1400 and g.flows.sell==1400,"The sale pays the quoted refund and records it")
	check(not g.sell_pots([E],400,T) and g.pots.has(E),"The last pot cannot be sold")

func _group_move() -> void:
	var g:=Garden.new()
	board(g,T)
	g.pots={B:T+11,A:T+22}
	g.kinds[B]="pansy"
	g.upgrades[B]=3
	g.upgrades[A]=2
	var targets:=g.group_destinations([B,A],Vector2i(1,0))
	check(targets=={A:true,Vector2i(3,2):true},"A tile the group is leaving counts as open")
	check(g.move_pots([B,A],Vector2i(1,0)),"A group can shift onto its own footprint")
	check(g.pots=={A:T+11,Vector2i(3,2):T+22} and g.kinds=={A:"pansy"} and g.upgrades=={A:3,Vector2i(3,2):2},"Each pot keeps its kind, level and bloom time")
	check(not g.goal_ready,"Moving away from the sidewalk does not reach the gardener")
	g.pots[E]=T
	g.pines[Vector2i(-3,3)]=true
	g.decor[Vector2i(3,3)]=["bench",0]
	var cells:=[A,Vector2i(3,2)]
	var before:=g.encode()
	# Decor, an outside pot, a sidewalk, the house, a pine and water each block the whole group.
	for offset:Vector2i in [Vector2i(0,1),Vector2i(-4,0),Vector2i(-1,-2),Vector2i(-3,-3),Vector2i(-5,1),Vector2i(1,0),Vector2i(0,2),Vector2i.ZERO]:
		check(not g.move_pots(cells,offset) and g.encode()==before,"A blocked or empty move changes nothing: %s" % offset)
	check(not g.move_pots([A,A],Vector2i(0,-1)) and not g.move_pots([A,Vector2i(0,0)],Vector2i(0,-1)) and g.encode()==before,"Repeated and non-pot lists move nothing")
	# Beyond the island bound even grass is refused.
	var edge:=Vector2i(Garden.BOUND,0)
	g.ground[edge]="grass"
	g.ground[edge+Vector2i(1,0)]="grass"
	g.pots[edge]=T
	check(not g.move_pots([edge],Vector2i(1,0)) and g.pots.has(edge) and not g.pots.has(edge+Vector2i(1,0)),"Pots cannot leave the island bound")
	g.pots.erase(edge)
	g.ground.erase(edge)
	g.ground.erase(edge+Vector2i(1,0))
	check(g.move_pots(cells,Vector2i(0,-2)) and g.goal_ready,"Landing beside the sidewalk lets the gardener reach the pot")
	check(g.pots.has(Vector2i(2,0)) and g.pots.has(Vector2i(3,0)) and g.kinds=={Vector2i(2,0):"pansy"},"The group keeps its spacing")

# What a batch could change. Settling only moves the clock while no income accrues.
func state(g:Garden) -> String:
	return str([g.pots,g.kinds,g.seeds,g.upgrades,g.pines,g.cents,g.flows])

func press(b:Button) -> bool:
	if b==null or not b.is_visible_in_tree() or b.disabled: return false
	b.pressed.emit()
	return true

func sheet_button(game:Island,prefix:String) -> Button:
	for node in game.hud.sheet_body.get_children():
		if node is Button and node.text.begins_with(prefix): return node
	return null

func touch(game:Island,at:Vector2,down:bool,finger:=0) -> void:
	var input:=InputEventScreenTouch.new()
	input.position=at
	input.index=finger
	input.pressed=down
	game._unhandled_input(input)

func drag(game:Island,at:Vector2) -> void:
	var input:=InputEventScreenDrag.new()
	input.position=at
	input.index=0
	game._unhandled_input(input)

func pot_point(game:Island,cell:Vector2i) -> Vector2:
	return game.camera.unproject_position(Vector3(cell.x,.4,cell.y))

func ground_point(game:Island,cell:Vector2i) -> Vector2:
	return game.camera.unproject_position(Vector3(cell.x,0,cell.y))

func tap(game:Island,at:Vector2) -> void:
	touch(game,at,true)
	touch(game,at,false)

func mark_counts(game:Island) -> Array[int]:
	var counts:Array[int]=[]
	for child in game.marks.get_children():
		if child is MultiMeshInstance3D: counts.append(child.multimesh.instance_count)
	return counts

func drop_markers(game:Island) -> int:
	var count:=0
	for child in game.marks.get_children():
		if not child is MultiMeshInstance3D: count+=1
	return count

# Every visible control stays inside a phone viewport, and no caption is squeezed.
func fits(game:Island,container:Control) -> bool:
	var view:=Rect2(Vector2.ZERO,Vector2(game.get_viewport().get_visible_rect().size))
	for node in container.find_children("*","Control",true,false):
		var item:=node as Control
		if not item.is_visible_in_tree(): continue
		if item is Button or item is Label:
			var rect:=item.get_global_rect()
			if not view.encloses(rect.grow(-.5)): return false
			if item.get_combined_minimum_size().x>rect.size.x+.5: return false
	return true

func settle_layout() -> void:
	for i in 3: await process_frame

func _touch(directory:String) -> void:
	root.size=Vector2i(420,760)
	var game:=Island.new()
	game.save_directory=directory
	root.add_child(game)
	await process_frame
	var g:=game.garden
	var hud=game.hud
	var stamp:=game.now()
	board(g,stamp)
	g.pots[C]=stamp+3600
	g.harvested=0
	g.cents=200000
	game.rebuild()
	game.save()
	game.update_hud()
	await settle_layout()

	hud.categories.Edit.pressed.emit()
	check(hud.tools.select.is_visible_in_tree() and hud.tool_captions.select.text=="Select pots","Edit offers Select pots")
	hud.tools.select.pressed.emit()
	await settle_layout()
	check(game.mode=="select" and hud.active_label.text=="Select pots · tap flowerpots" and not hud.selection_row.visible,"Select pots starts with an empty selection")
	check(mark_counts(game)==[32],"Every pot is outlined while nothing is selected")
	var revision:=game.revision
	var saved:=""

	tap(game,pot_point(game,A))
	check(game.selected.keys()==[A] and hud.active_label.text=="1 pot selected" and hud.selection_row.visible,"Tapping a pot selects it")
	check(mark_counts(game)==[24,4],"A selected pot wears a frame instead of an outline")
	tap(game,pot_point(game,A))
	check(game.selected.is_empty() and not hud.selection_row.visible,"Tapping it again clears it")
	for cell:Vector2i in [A,B,C]: tap(game,pot_point(game,cell))
	tap(game,ground_point(game,Vector2i(0,2)))
	check(game.selected.size()==3 and game.toast=="Tap a flowerpot to select it.","Grass is never selected")
	check(hud.active_label.text=="3 pots selected" and hud.selection_actions_button.is_visible_in_tree() and hud.selection_clear_button.is_visible_in_tree() and not hud.group_confirm_button.is_visible_in_tree(),"The bar counts the selection and offers Actions and Clear")
	await settle_layout()
	check(fits(game,hud.active_row),"The selection bar fits a 420-pixel phone")

	# Holding and swiping in selection mode never lifts or harvests a pot.
	touch(game,pot_point(game,E),true)
	await create_timer(.5).timeout
	await process_frame
	check(not game.dragging,"Holding a pot in selection mode does not lift it")
	drag(game,pot_point(game,B))
	drag(game,pot_point(game,A))
	touch(game,pot_point(game,E),false)
	check(g.flows.harvest==0 and g.pots[A]==stamp and g.pots[B]==stamp,"A swipe in selection mode harvests nothing")
	check(game.selected.has(E),"Releasing on the held pot selects it")
	tap(game,pot_point(game,E))
	check(game.revision==revision and g.pots[A]==stamp,"Selecting pots is never saved")
	# Two fingers navigate the camera without toggling the pot under either one.
	touch(game,pot_point(game,E),true)
	touch(game,pot_point(game,A),true,1)
	touch(game,pot_point(game,A),false,1)
	touch(game,pot_point(game,E),false)
	check(game.selected.size()==3 and not game.selected.has(E) and not game.navigating,"A pinch in selection mode leaves the selection alone")

	# The batch sheet previews every action against the current garden.
	check(press(hud.selection_actions_button) and hud.sheet_mode=="batch","Actions opens the batch sheet")
	await settle_layout()
	check(hud.sheet_title.text=="3 pots selected","The sheet counts the selection")
	var harvest:=sheet_button(game,"Harvest")
	var upgrade:=sheet_button(game,"Upgrade")
	var sell:=sheet_button(game,"Sell")
	var move:=sheet_button(game,"Move")
	var due:int=g.flower_value(A)+g.flower_value(B)
	check(harvest and harvest.text=="Harvest 2 ripe · +%s" % hud._money(due) and hud.batch_notes.harvest.text=="1 still growing","Harvest counts only ripe pots")
	check(upgrade and upgrade.text=="Upgrade 3 · $12" and sell and sell.text=="Sell 3 · $12" and move and move.text=="Move together","The sheet quotes one level and the refund for each pot")
	check(fits(game,hud.overlay),"The batch sheet fits a 420-pixel phone")

	# A gardener picks one ripe pot between the preview and the tap.
	check(g.harvest(A,game.now()),"The gardener reaches a selected pot first")
	var paid:int=g.flows.harvest
	check(press(harvest) and hud.sheet_mode=="","Harvest closes the sheet")
	check(g.flows.harvest==paid+g.flower_value(B) and g.pots[C]==stamp+3600,"Each ripe pot pays once and growing pots stay")
	check(game.revision==revision+1 and game.toast=="Picked 1  ·  +%s" % hud._money(g.flower_value(B)),"One harvest batch saves once and reports what landed")
	g.harvested=0
	revision=game.revision
	game._hud_action("batch_harvest",Island.MISSING,"")
	check(hud.sheet_mode=="batch" and hud.batch_note.text=="Nothing is ripe yet." and game.revision==revision,"A repeated harvest reports that nothing is ripe")
	check(sheet_button(game,"Nothing ripe yet").disabled,"Harvest waits until a pot ripens")

	# Upgrades apply only against the quote on screen.
	g.upgrades[C]=Garden.MAX_POT_LEVEL
	g.cents=400*2-1
	game.update_hud()
	check(sheet_button(game,"Upgrade 2 · $8").disabled and hud.batch_notes.upgrade.text=="1 fully upgraded · skipped\nNeed $0.01 more","Upgrade explains skipped pots and the missing coins")
	saved=state(g)
	game._hud_action("batch_upgrade",Island.MISSING,hud.batch_plan.upgrade_token)
	check(hud.batch_note.text=="More coins needed." and state(g)==saved and game.revision==revision,"A short wallet upgrades nothing")
	g.cents=100000
	game.update_hud()
	upgrade=sheet_button(game,"Upgrade 2")
	g.upgrades[A]=2
	saved=state(g)
	check(press(upgrade) and hud.batch_note.text==Island.STALE_BATCH and state(g)==saved and game.revision==revision,"A changed price cancels the upgrade")
	upgrade=sheet_button(game,"Upgrade 2 · $12")
	check(press(upgrade) and hud.sheet_mode=="","The refreshed quote upgrades")
	check(g.pot_level(A)==3 and g.pot_level(B)==2 and g.pot_level(C)==Garden.MAX_POT_LEVEL and g.flows.upgrade==1200,"Each eligible pot rises one level and maxed pots are skipped")
	check(game.revision==revision+1 and game.toast=="Upgraded 2 pots  ·  −$12","One upgrade batch saves once")
	revision=game.revision

	# The sale confirms the exact pots and refund on screen.
	press(hud.selection_actions_button)
	check(press(sheet_button(game,"Sell 3")) and hud.sheet_mode=="batch_sell" and hud.sheet_title.text=="Sell 3 pots","Sell asks for confirmation")
	await settle_layout()
	var label:Label=hud.sheet_body.get_child(0)
	check(label.text=="Selling returns $12 for 3 pots. Upgrades are not refunded.","The confirmation quotes the total refund")
	check(fits(game,hud.overlay),"The sale confirmation fits a 420-pixel phone")
	var confirm:=sheet_button(game,"Sell 3 for $12")
	g.pots[Vector2i(-3,2)]=stamp
	g.kinds[C]="pansy"
	saved=state(g)
	check(press(confirm) and hud.sheet_mode=="batch" and hud.batch_note.text==Island.STALE_BATCH and state(g)==saved and game.revision==revision,"A changed refund cancels the sale")
	g.kinds.erase(C)
	press(sheet_button(game,"Sell 3"))
	check(press(sheet_button(game,"Sell 3 for $12")),"The refreshed quote sells")
	check(g.pots.keys().size()==2 and not g.pots.has(A) and not g.upgrades.has(A) and g.flows.sell==1200,"The sale removes every selected pot and pays the refund")
	check(game.selected.is_empty() and game.mode=="select" and not hud.selection_row.visible and game.revision==revision+1,"Sold pots leave the selection in one save")
	revision=game.revision

	# The last pot is never sold, even when every pot is selected.
	for cell:Vector2i in g.pots: tap(game,pot_point(game,cell))
	press(hud.selection_actions_button)
	check(sheet_button(game,"Sell 2").disabled and hud.batch_notes.sell.text=="Keep one flowerpot on the island.","Selling every pot is disabled with a reason")
	saved=state(g)
	game._hud_action("batch_sell",Island.MISSING,hud.batch_plan.sell_token)
	check(state(g)==saved and game.revision==revision and hud.batch_note.text==Island.STALE_BATCH,"A forced sale of every pot is refused")
	hud.close_panels()
	check(press(hud.selection_clear_button) and game.selected.is_empty() and not hud.selection_row.visible,"Clear empties the selection")

	# A group moves together, keeping its spacing.
	g.pots={A:stamp,B:stamp,E:stamp}
	g.upgrades={B:4}
	game.rebuild()
	game.save()
	revision=game.revision
	tap(game,pot_point(game,A))
	tap(game,pot_point(game,B))
	press(hud.selection_actions_button)
	check(press(sheet_button(game,"Move together")) and game.mode=="group" and hud.active_label.text=="Move 2 pots · tap a selected pot","Move together asks for the pot to place first")
	check(hud.done_button.text=="Back" and not hud.selection_row.visible,"Back returns to the selection")
	tap(game,pot_point(game,E))
	check(game.group_anchor==Island.MISSING and game.toast=="Tap one of the selected pots first.","Unselected pots cannot lead the move")
	tap(game,pot_point(game,B))
	check(game.group_anchor==B and hud.active_label.text=="Move 2 pots · tap the new tile" and mark_counts(game)==[8,4],"The chosen pot is marked inside its frame")
	tap(game,ground_point(game,Vector2i(1,0)))
	check(game.group_target==Vector2i(1,0) and hud.active_label.text=="Blocked · choose open grass" and not hud.group_confirm_button.is_visible_in_tree() and drop_markers(game)==2,"A sidewalk destination is blocked")
	saved=state(g)
	game._hud_action("group_confirm",Island.MISSING,"")
	check(state(g)==saved and game.revision==revision,"A blocked move changes nothing")
	tap(game,ground_point(game,Vector2i(0,2)))
	check(hud.active_label.text=="Move 2 pots here?" and hud.group_confirm_button.is_visible_in_tree(),"Open grass offers Move here")
	await settle_layout()
	check(fits(game,hud.active_row),"The move bar fits a 420-pixel phone")
	# Leaving the game drops the unconfirmed destination.
	game._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	revision=game.revision
	check(game.group_target==Island.MISSING and g.pots.has(A) and g.pots.has(B) and game.mode=="group","Leaving the game cancels the pending destination")
	tap(game,ground_point(game,Vector2i(0,2)))
	g.pines[Vector2i(0,2)]=true
	saved=state(g)
	check(press(hud.group_confirm_button) and state(g)==saved and game.revision==revision and game.toast=="Every pot needs open grass." and hud.active_label.text=="Blocked · choose open grass","An obstacle placed after the preview blocks the move")
	game._hud_action("group_confirm",Island.MISSING,"")
	check(state(g)==saved and game.revision==revision,"The move is checked again before it applies")
	g.pines.clear()
	game.rebuild()
	tap(game,ground_point(game,Vector2i(-1,2)))
	tap(game,ground_point(game,Vector2i(0,2)))
	tap(game,ground_point(game,Vector2i(0,2)))
	check(g.pots.has(Vector2i(0,2)) and g.pots.has(Vector2i(1,2)) and not g.pots.has(A) and g.upgrades=={Vector2i(0,2):4},"Tapping the tile again moves the group with its levels")
	check(game.selected.keys().size()==2 and game.selected.has(Vector2i(0,2)) and game.mode=="select" and game.revision==revision+1 and game.toast=="Moved 2 pots","The selection follows the group in one save")
	revision=game.revision
	press(hud.selection_actions_button)
	press(sheet_button(game,"Move together"))
	check(press(hud.done_button) and game.mode=="select" and game.selected.size()==2,"Back keeps the selection")

	# Interruptions close every batch sheet before it can apply.
	press(hud.selection_actions_button)
	game._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(hud.sheet_mode=="","Leaving the game closes the batch sheet")
	press(hud.selection_actions_button)
	press(sheet_button(game,"Sell 2"))
	game._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(hud.sheet_mode=="","Leaving the game closes the sale confirmation")
	press(hud.selection_actions_button)
	game._restore(g.encode())
	g=game.garden
	check(game.selected.is_empty() and game.mode=="" and hud.sheet_mode=="" and mark_counts(game).is_empty(),"Restoring a garden clears the selection and its sheet")

	# Outside selection mode a tap still harvests.
	g.harvested=0
	paid=g.flows.harvest
	g.pots[E]=0
	tap(game,pot_point(game,E))
	check(g.flows.harvest==paid+g.flower_value(E),"Tapping a ripe pot still harvests it")
	hud.close_panels()

	# Removing a single item now always sells it.
	hud.categories.Edit.pressed.emit()
	hud.tools.remove.pressed.emit()
	tap(game,pot_point(game,Vector2i(0,2)))
	await settle_layout()
	var options:Array[String]=[]
	for node in hud.sheet_body.get_children():
		if node is Button: options.append(node.text)
	label=hud.sheet_body.get_child(0)
	check(hud.sheet_mode=="remove" and options==["Sell for $4"] and label.text=="Selling returns $4. Upgrades are not refunded.","Removal offers only the quoted sale")
	paid=g.flows.sell
	press(sheet_button(game,"Sell for $4"))
	check(not g.pots.has(Vector2i(0,2)) and g.flows.sell==paid+400 and game.mode=="","The sale pays its refund")
	game.free()
