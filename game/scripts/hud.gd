extends CanvasLayer

const GardenCatalog = preload("res://scripts/garden_catalog.gd")
const Models = preload("res://scripts/models.gd")
const ButterflyGuide = preload("res://scripts/butterflies.gd")
const Furnishings = preload("res://scripts/furnishings.gd")

signal tool_selected(mode: String)
signal garden_action(action: String, cell: Vector2i, value: String)
signal claim
signal restore(raw: String)
signal backup_requested

const INK := Color("#353650")
const PAPER := Color("#fcf8f1")
const LINE := Color("#c3bed0")
const MOSS := Color("#585a88")
const LEAF := Color("#496354")
const NO_CELL := Vector2i(-1000,-1000)
# Keep touch targets in place while a freshly opened scroll area lays out its
# wrapped labels. Smaller viewports scroll the body beneath the fixed heading.
const SHEET_HEIGHTS := {"flower":244,"avatar":420,"remove":235,"progress":280,"guide":370,"help":420,"batch":400,"batch_sell":250}
var ui := Control.new()
var frame := Control.new()
var footer := VBoxContainer.new()
var header := HBoxContainer.new()
var wallet: Label
var income: Label
var level_button: Button
var help_button: Button
var save_button: Button
var goal_card := PanelContainer.new()
var task: Label
var hint: Label
var claim_button: Button
var dismiss_tip: Button
var status_row := HBoxContainer.new()
var status: Label
var inspect_shortcut: Button
var active_row := PanelContainer.new()
var active_label: Label
var done_button: Button
var place_decor_button: Button
var has_decor_preview:=false
var selection_row := HBoxContainer.new()
var selection_actions_button: Button
var selection_clear_button: Button
var group_confirm_button: Button
# The island reports its transient pot selection before each display.
var selection_count := 0
var group_stage := ""
var batch_plan := {}
var batch_buttons := {}
var batch_notes := {}
var batch_note: Label
var catalog := GardenCatalog.new()
var categories: Dictionary = catalog.category_buttons
var tools: Dictionary = catalog.item_buttons
var tool_captions: Dictionary = catalog.item_labels
var modal := PanelContainer.new()
var backup_text := TextEdit.new()
var feedback: Label
var overlay := ColorRect.new()
var sheet := PanelContainer.new()
var sheet_body := VBoxContainer.new()
var sheet_title: Label
var sheet_scroll := ScrollContainer.new()
var sheet_mode := ""
var sheet_cell := NO_CELL
var shortcut_cell := NO_CELL
var shortcut_until := 0
var can_reach_pot: Callable
var flower_stats: Label
var flower_benefit: Label
var upgrade_button: Button
var avatar_stage: Node3D
var avatar_art = Models.new()
var avatar_preview: Node3D
var selected_look := ""
var selected_pronouns := ""
var avatar_buttons := {}
var help_heading := ""
var help_details := ""
var current_mode := ""
var open_category := ""
var tip_dismissed := false
# Help visibility is a device preference, shared by guest and account gardens.
var hint_preference_path := "user://sprout-idle-garden-hidden-hint"
var garden
var serif := SystemFont.new()

func style(bg: Color, radius: int, border := Color.TRANSPARENT) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.set_border_width_all(1 if border.a > 0 else 0)
	s.border_color = border
	s.content_margin_left = 11
	s.content_margin_right = 11
	s.content_margin_top = 7
	s.content_margin_bottom = 7
	return s

func label(caption: String, pixels: int, color := INK) -> Label:
	var result := Label.new()
	result.text = caption
	result.mouse_filter = Control.MOUSE_FILTER_IGNORE
	result.add_theme_font_size_override("font_size", pixels)
	result.add_theme_color_override("font_color", color)
	return result

func wrap_label(caption: String, pixels := 15, color := INK) -> Label:
	var result := label(caption, pixels, color)
	result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return result

func button(title: String, action: Callable, dark := false) -> Button:
	var b := Button.new()
	b.text = title
	b.custom_minimum_size.y = 42
	b.add_theme_font_size_override("font_size", 14)
	b.add_theme_color_override("font_color", PAPER if dark else INK)
	b.add_theme_color_override("font_hover_color", PAPER if dark else INK)
	b.add_theme_color_override("font_pressed_color", PAPER)
	b.add_theme_color_override("font_disabled_color", Color("#686477"))
	b.add_theme_stylebox_override("normal",style(MOSS if dark else PAPER,12,LINE))
	b.add_theme_stylebox_override("hover",style(Color("#666999") if dark else Color("#e1dcee"),12,LINE))
	b.add_theme_stylebox_override("pressed",style(MOSS,12))
	b.add_theme_stylebox_override("disabled",style(Color("#ece9e6"),12,LINE))
	b.pressed.connect(action)
	return b

func _ready() -> void:
	tip_dismissed = FileAccess.file_exists(hint_preference_path)
	serif.font_names = PackedStringArray(["Georgia","Palatino","serif"])
	add_child(ui)
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(frame)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_header()
	frame.add_child(footer)
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer.alignment = BoxContainer.ALIGNMENT_END
	footer.add_theme_constant_override("separation",6)
	_build_status()
	_build_goal()
	_build_active()
	catalog.category_pressed.connect(_toggle_category)
	catalog.back_pressed.connect(_leave_category)
	catalog.item_pressed.connect(_choose)
	catalog.build(footer,self)
	_build_sheet()
	_build_backup()
	footer.minimum_size_changed.connect(layout,CONNECT_DEFERRED)
	get_viewport().size_changed.connect(layout)
	layout()

func _build_header() -> void:
	frame.add_child(header)
	header.add_theme_constant_override("separation",6)
	var masthead := PanelContainer.new()
	masthead.add_theme_stylebox_override("panel",style(PAPER,18,LINE))
	header.add_child(masthead)
	var brand_row := HBoxContainer.new()
	masthead.add_child(brand_row)
	var flower := TextureRect.new()
	flower.texture = preload("res://garden-icon.png")
	flower.custom_minimum_size = Vector2(23,23)
	flower.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	flower.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	brand_row.add_child(flower)
	brand_row.add_child(label(ProjectSettings.get_setting("application/config/name"),15))
	var space := Control.new()
	space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(space)
	var purse := PanelContainer.new()
	purse.add_theme_stylebox_override("panel",style(PAPER,18,LINE))
	header.add_child(purse)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation",0)
	purse.add_child(stack)
	wallet = label("$0.00",17)
	stack.add_child(wallet)
	income = label("$0.00 / sec",12,LEAF)
	stack.add_child(income)
	level_button = button("Level 1",show_progress)
	level_button.tooltip_text = "Garden level and flower unlocks"
	frame.add_child(level_button)
	help_button = button("Help",show_help)
	frame.add_child(help_button)
	save_button = button("Save",_request_backup)
	save_button.name = "Save"
	save_button.tooltip_text = "Account and garden saves"
	frame.add_child(save_button)

func _request_backup() -> void:
	close_panels()
	backup_requested.emit()

func _build_status() -> void:
	footer.add_child(status_row)
	status_row.alignment = BoxContainer.ALIGNMENT_CENTER
	status_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status = label("",14)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_row.add_child(status)
	inspect_shortcut = button("Inspect flower",_shortcut_pressed)
	status_row.add_child(inspect_shortcut)
	status_row.hide()
	inspect_shortcut.hide()

func _shortcut_pressed() -> void:
	if garden != null and garden.pots.has(shortcut_cell):
		inspect(shortcut_cell,garden,int(Time.get_unix_time_from_system()))

func _build_goal() -> void:
	goal_card.add_theme_stylebox_override("panel",style(PAPER,14,LINE))
	footer.add_child(goal_card)
	var row := HBoxContainer.new()
	goal_card.add_child(row)
	var prompts := VBoxContainer.new()
	prompts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	prompts.add_theme_constant_override("separation",1)
	row.add_child(prompts)
	task = wrap_label("",15)
	task.add_theme_font_override("font",serif)
	prompts.add_child(task)
	hint = wrap_label("",13,LEAF)
	prompts.add_child(hint)
	claim_button = button("Claim $10",func(): claim.emit(),true)
	row.add_child(claim_button)
	dismiss_tip = button("Hide",_dismiss_tip)
	row.add_child(dismiss_tip)
	goal_card.hide()

func _dismiss_tip() -> void:
	tip_dismissed = true
	var marker := FileAccess.open(hint_preference_path,FileAccess.WRITE)
	if marker != null:
		marker.store_8(1)
		marker.close()
	goal_card.hide()
	layout()

func _build_active() -> void:
	footer.add_child(active_row)
	active_row.add_theme_stylebox_override("panel",style(PAPER,13,LINE))
	var rows := VBoxContainer.new()
	active_row.add_child(rows)
	var actions := HBoxContainer.new()
	rows.add_child(actions)
	active_label = wrap_label("",14)
	active_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(active_label)
	place_decor_button=button("Place",func(): garden_action.emit("place_decor",NO_CELL,""),true)
	place_decor_button.hide()
	actions.add_child(place_decor_button)
	done_button = button("Done",_done)
	actions.add_child(done_button)
	# Selection actions sit on their own row so each caption fits beside a phone-sized label.
	rows.add_child(selection_row)
	selection_actions_button = button("Actions",func(): garden_action.emit("batch_open",NO_CELL,""),true)
	selection_actions_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	selection_row.add_child(selection_actions_button)
	selection_clear_button = button("Clear",func(): garden_action.emit("selection_clear",NO_CELL,""))
	selection_row.add_child(selection_clear_button)
	group_confirm_button = button("Move here",func(): garden_action.emit("group_confirm",NO_CELL,""),true)
	group_confirm_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	selection_row.add_child(group_confirm_button)
	selection_row.hide()
	active_row.hide()

# Done leaves the tool. During a group move it returns to the selection instead.
func _done() -> void:
	if current_mode == "group": garden_action.emit("group_cancel",NO_CELL,"")
	else: tool_selected.emit("")

func _toggle_category(group_name: String) -> void:
	_show_category("" if open_category == group_name else group_name)
	if not current_mode.is_empty() and open_category != "Edit":
		tool_selected.emit("")

func _leave_category() -> void:
	_show_category(GardenCatalog.CATEGORY_PARENT.get(open_category,""))

func _show_category(group_name: String) -> void:
	open_category = group_name
	catalog.show_category(group_name)
	if group_name != "":
		inspect_shortcut.hide()
	_update_prompts()
	layout()

func _choose(key: String) -> void:
	if GardenCatalog.CATEGORY_PARENT.has(key):
		_show_category(key)
		return
	_show_category("")
	if key == "avatar":
		show_avatar()
	elif key == "postcard":
		garden_action.emit("postcard",NO_CELL,"")
	else:
		tool_selected.emit(key)

func set_garden(state) -> void:
	garden = state
	var level: int = garden.garden_level()
	var progress := _progress_text()
	if level_button.tooltip_text != progress:
		level_button.text = "Level %d" % level
		level_button.tooltip_text = progress
	catalog.update_garden(state,level,progress,_money)
	if sheet_mode == "flower":
		_refresh_flower(int(Time.get_unix_time_from_system()))

func _progress_text() -> String:
	if garden == null: return ""
	var level: int = garden.garden_level()
	if not garden.pansy_unlocked(): return "%d XP · Unlock pansies by claiming the path reward and owning two pots." % garden.xp
	if level < 3: return "%d / %d XP · Tulip at level 3" % [garden.xp,garden.LEVEL_XP[2]]
	if level < 4: return "%d / %d XP · California poppy at level 4" % [garden.xp,garden.LEVEL_XP[3]]
	if level < 5: return "%d / %d XP · Sunflower at level 5" % [garden.xp,garden.LEVEL_XP[4]]
	if level < 6: return "%d / %d XP · Lavender at level 6" % [garden.xp,garden.LEVEL_XP[5]]
	if level < 7: return "%d / %d XP · Bluebell at level 7" % [garden.xp,garden.LEVEL_XP[6]]
	return "%d XP · All seven flowers unlocked" % garden.xp

func _money(cents: int) -> String:
	if cents % 100 == 0: return "$%d" % (cents/100)
	return "$%.2f" % (cents/100.0)

func layout() -> void:
	if not is_node_ready() and footer.get_parent() == null: return
	var sz := get_viewport().get_visible_rect().size
	var w := minf(sz.x-24,620)
	frame.position = Vector2((sz.x-w)/2,0)
	frame.size = Vector2(w,sz.y)
	header.position = Vector2(0,12)
	header.size = Vector2(w,45)
	var y := header.position.y+header.size.y+6
	save_button.position = Vector2(w-save_button.size.x,y)
	help_button.position = Vector2(save_button.position.x-help_button.size.x-5,y)
	level_button.position = Vector2(0,y)
	footer.size = Vector2(w,footer.get_combined_minimum_size().y)
	footer.position = Vector2(0,sz.y-15-footer.size.y)
	modal.position = Vector2(0,maxf(10,(sz.y-365)/2))
	modal.size = Vector2(w,minf(sz.y-20,365))
	if overlay.visible:
		var sw := minf(w,400)
		var sh := minf(float(SHEET_HEIGHTS.get(sheet_mode,260)),sz.y-28)
		sheet.size = Vector2(sw,sh)
		sheet.position = (sz-sheet.size)*.5

func _build_sheet() -> void:
	ui.add_child(overlay)
	overlay.color = Color("#23344366")
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(sheet)
	sheet.add_theme_stylebox_override("panel",style(PAPER,18,LINE))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation",6)
	sheet.add_child(col)
	var heading := HBoxContainer.new()
	col.add_child(heading)
	sheet_title = wrap_label("",22)
	sheet_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sheet_title.add_theme_font_override("font",serif)
	heading.add_child(sheet_title)
	heading.add_child(button("Close",close_panels))
	col.add_child(sheet_scroll)
	sheet_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sheet_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sheet_scroll.add_child(sheet_body)
	sheet_body.add_theme_constant_override("separation",8)
	sheet_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	overlay.hide()

func _start_sheet(kind: String,title: String) -> void:
	_show_category("")
	for child in sheet_body.get_children():
		sheet_body.remove_child(child)
		child.queue_free()
	sheet_mode = kind
	sheet_title.text = title
	sheet_scroll.scroll_vertical = 0
	shortcut_cell = NO_CELL
	inspect_shortcut.hide()
	overlay.show()
	layout()

func close_panels() -> void:
	overlay.hide()
	sheet_mode = ""
	sheet_cell = NO_CELL
	modal.hide()
	_show_category("")

func blocks_world() -> bool:
	return overlay.visible or modal.visible

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		if blocks_world() or open_category != "":
			close_panels()
			get_viewport().set_input_as_handled()

func offer_inspect(cell: Vector2i) -> void:
	shortcut_cell = cell
	shortcut_until = Time.get_ticks_msec()+4500
	inspect_shortcut.show()
	status_row.show()
	layout()

func inspect(cell: Vector2i,state,stamp: int) -> void:
	garden = state
	if not garden.pots.has(cell): return
	_start_sheet("flower",garden.species_name(cell))
	sheet_cell = cell
	flower_stats = wrap_label("",16)
	sheet_body.add_child(flower_stats)
	if can_reach_pot.is_valid() and not can_reach_pot.call(cell):
		sheet_body.add_child(wrap_label("Out of reach. Connect a sidewalk or bridge from a gardener's walkway to a tile beside this pot.",14))
	flower_benefit = wrap_label("",14,LEAF)
	sheet_body.add_child(flower_benefit)
	upgrade_button = button("Upgrade",func(): garden_action.emit("upgrade",sheet_cell,""),true)
	sheet_body.add_child(upgrade_button)
	_refresh_flower(stamp)
	layout.call_deferred()

func _refresh_flower(stamp: int) -> void:
	if not garden.pots.has(sheet_cell):
		close_panels()
		return
	var level: int = garden.pot_level(sheet_cell)
	var rate: int = garden.pot_rate(sheet_cell)
	var value: int = garden.flower_value(sheet_cell)
	var seconds: int = maxi(0,int(garden.pots[sheet_cell])-stamp)
	var ready := "Ready to pick" if seconds == 0 else "Blooms in %ds" % seconds
	var stats := "Pot level %d  ·  %s\n%s / sec  ·  %s per harvest" % [level,ready,_money(rate),_money(value)]
	if garden.lamp_lit(sheet_cell): stats += "\nLamp-lit  ·  pays one level more"
	var boost: int = garden.fountain_boost(sheet_cell)
	if boost > 0: stats += "\nFountain-fed  ·  regrows %ds faster" % boost
	flower_stats.text = stats
	var price: int = garden.upgrade_price(sheet_cell)
	upgrade_button.visible = price >= 0
	if price < 0:
		flower_benefit.text = "Fully upgraded"
		return
	flower_benefit.text = "Level %d earns %s / sec and %s per harvest." % [level+1,_money(roundi(float(rate)/level)*(level+1)),_money(garden.harvest_value(sheet_cell,level+1))]
	upgrade_button.text = "Upgrade  " + _money(price)
	upgrade_button.disabled = garden.cents < price

func confirm_removal(cell: Vector2i,state,_kind: String) -> void:
	garden = state
	if not garden.ground.has(cell): return
	var thing := "land"
	if garden.pots.has(cell): thing = garden.species_name(cell)
	elif garden.decor.has(cell): thing = Furnishings.NAMES[garden.decor[cell][0]]
	elif garden.pines.has(cell): thing = "pine"
	elif garden.ground[cell] in ["home","cottage"]: thing = "cottage"
	elif garden.ground[cell]=="path": thing = "sidewalk"
	elif garden.ground[cell]=="bridge": thing = "bridge"
	_start_sheet("remove","Remove " + thing)
	sheet_cell = cell
	var refund: int = garden.refund(cell)
	if refund < 0:
		var reason := "This land stays part of the island."
		if cell == garden.home_cell: reason = "Your starter cottage can be moved and belongs on the island."
		elif garden.pots.has(cell): reason = "Keep one flowerpot so there is always a flower to harvest."
		sheet_body.add_child(wrap_label(reason))
	else:
		var quote := "Selling returns %s." % _money(refund)
		if garden.pots.has(cell) and garden.pot_level(cell) > 1: quote += " Upgrades are not refunded."
		sheet_body.add_child(wrap_label(quote))
		sheet_body.add_child(button("Sell for "+_money(refund),_remove,true))
	layout.call_deferred()

func _remove() -> void:
	var cell := sheet_cell
	close_panels()
	garden_action.emit("remove",cell,"sell")

func _pot_count(count: int) -> String:
	return "1 pot" if count == 1 else "%d pots" % count

# Lists what each batch action would do to the selected pots right now.
func show_batch(plan: Dictionary,note := "") -> void:
	_start_sheet("batch","")
	batch_note = wrap_label(note,14,LEAF)
	sheet_body.add_child(batch_note)
	batch_buttons = {}
	batch_notes = {}
	for action:String in ["harvest","upgrade","sell","move"]:
		var pressed := func(): garden_action.emit("batch_"+action,NO_CELL,str(batch_plan.get(action+"_token","")))
		if action == "sell": pressed = func(): garden_action.emit("batch_sell_offer",NO_CELL,"")
		batch_buttons[action] = button("",pressed,action == "harvest")
		sheet_body.add_child(batch_buttons[action])
		batch_notes[action] = wrap_label("",13,LEAF)
		sheet_body.add_child(batch_notes[action])
	batch_buttons.move.text = "Move together"
	refresh_batch(plan)
	layout.call_deferred()

func refresh_batch(plan: Dictionary) -> void:
	if sheet_mode != "batch": return
	batch_plan = plan
	var selected: int = plan.pots.size()
	sheet_title.text = _pot_count(selected)+" selected"
	batch_note.visible = not batch_note.text.is_empty()
	var ripe: int = plan.ripe.size()
	batch_buttons.harvest.text = "Harvest %d ripe · +%s" % [ripe,_money(plan.payout)] if ripe > 0 else "Nothing ripe yet"
	batch_buttons.harvest.disabled = ripe == 0
	batch_notes.harvest.text = "" if ripe == selected else "%d still growing" % (selected-ripe)
	var growing: int = plan.upgrade.size()
	var lines: Array[String] = []
	if plan.maxed.size() > 0 and growing > 0: lines.append("%d fully upgraded · skipped" % plan.maxed.size())
	if growing > 0 and garden.cents < plan.upgrade_cost: lines.append("Need %s more" % _money(plan.upgrade_cost-garden.cents))
	batch_buttons.upgrade.text = "Upgrade %d · %s" % [growing,_money(plan.upgrade_cost)] if growing > 0 else "All fully upgraded"
	batch_buttons.upgrade.disabled = growing == 0 or garden.cents < plan.upgrade_cost
	batch_notes.upgrade.text = "\n".join(lines)
	batch_buttons.sell.text = "Sell %d · %s" % [selected,_money(plan.refund)]
	batch_buttons.sell.disabled = not plan.sellable
	batch_notes.sell.text = "" if plan.sellable else "Keep one flowerpot on the island."
	batch_buttons.move.disabled = selected == 0
	for action:String in batch_notes: batch_notes[action].visible = not batch_notes[action].text.is_empty()

# The sale is confirmed against the exact pots and total shown here.
func confirm_batch_sale(plan: Dictionary) -> void:
	var count: int = plan.pots.size()
	var token := str(plan.get("sell_token",""))
	_start_sheet("batch_sell","Sell "+_pot_count(count))
	var quote := "Selling returns %s for %s." % [_money(plan.refund),_pot_count(count)]
	for cell:Vector2i in plan.pots:
		if garden.pot_level(cell) > 1:
			quote += " Upgrades are not refunded."
			break
	sheet_body.add_child(wrap_label(quote))
	sheet_body.add_child(button("Sell %d for %s" % [count,_money(plan.refund)],func():
		close_panels()
		garden_action.emit("batch_sell",NO_CELL,token),true))
	sheet_body.add_child(button("Back to actions",func(): garden_action.emit("batch_open",NO_CELL,"")))
	layout.call_deferred()

func inspect_decor(cell:Vector2i,state) -> void:
	if not state.decor.has(cell): return
	var kind:String=state.decor[cell][0]
	_start_sheet("decor",Furnishings.NAMES[kind])
	sheet_cell=cell
	if Furnishings.EFFECTS.has(kind): sheet_body.add_child(wrap_label(Furnishings.EFFECTS[kind],14,LEAF))
	sheet_body.add_child(button("Turn 90°",_edit_decor.bind("turn"),true))
	sheet_body.add_child(button("Move",_edit_decor.bind("relocate")))
	sheet_body.add_child(button("Remove · "+_money(state.refund(cell))+" resale",_edit_decor.bind("offer_remove")))
	layout.call_deferred()

func _edit_decor(action:String) -> void:
	var cell:=sheet_cell
	close_panels()
	garden_action.emit(action,cell,"")

func show_help() -> void:
	_start_sheet("help","Garden help")
	sheet_body.add_child(button("Butterfly field guide",show_field_guide))
	if not help_heading.is_empty() and help_heading != "Your island":
		sheet_body.add_child(wrap_label(help_heading,16))
		sheet_body.add_child(wrap_label(help_details,14,LEAF))
	sheet_body.add_child(wrap_label("Tap a ripe flower to harvest, or swipe across several. Tap a growing flower to see its timer and upgrades."))
	sheet_body.add_child(wrap_label("Hold and drag a pot to move it. You can also choose Edit, then Move, tap an object, then tap its destination."))
	sheet_body.add_child(wrap_label("Choose Edit, then Select pots. Tap flowerpots, then Actions to harvest, upgrade, sell or move them together."))
	sheet_body.add_child(wrap_label("Choose Ground, then Land once and tap any marked water tile to start or extend an islet. Done returns to harvesting. Gardeners walk on sidewalks and bridges to reach flowers."))
	sheet_body.add_child(wrap_label("Pinch to zoom and use two fingers to pan around a larger island. On a mouse, scroll to zoom toward the pointer."))
	layout.call_deferred()

func show_progress() -> void:
	if garden == null: return
	_start_sheet("progress","Garden level %d" % garden.garden_level())
	sheet_body.add_child(wrap_label(_progress_text(),16))
	sheet_body.add_child(wrap_label("Each flower picked by you or a gardener earns 1 XP."))
	sheet_body.add_child(button("Butterfly field guide",show_field_guide))
	sheet_body.add_child(button("Browse flowers",func():
		close_panels()
		_show_category("Flowers")))
	layout.call_deferred()

func show_field_guide() -> void:
	if garden==null: return
	_start_sheet("guide","Butterfly field guide")
	var count:=0
	for id:int in ButterflyGuide.VISITORS.size():
		if garden.visitor_mask & (1 << id): count+=1
	sheet_body.add_child(wrap_label("%d of %d spotted · Neighboring tiles share an edge." % [count,ButterflyGuide.VISITORS.size()],14,LEAF))
	for id:int in ButterflyGuide.VISITORS.size():
		var entry:Dictionary=ButterflyGuide.VISITORS[id]
		var seen:bool=(garden.visitor_mask & (1 << id))!=0
		var row:=HBoxContainer.new()
		row.add_theme_constant_override("separation",10)
		sheet_body.add_child(row)
		row.add_child(ButterflyGuide.FieldSketch.new(id,seen))
		var description:=VBoxContainer.new()
		description.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		row.add_child(description)
		description.add_child(wrap_label(entry.name+(" · Spotted" if seen else ""),16))
		description.add_child(wrap_label(entry.hint,14,LEAF))
	layout.call_deferred()

func show_avatar() -> void:
	if garden == null: return
	_start_sheet("avatar","Your gardener")
	selected_look = garden.look
	selected_pronouns = garden.pronouns
	avatar_buttons.clear()
	var container := SubViewportContainer.new()
	container.custom_minimum_size = Vector2(0,105)
	container.stretch = true
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sheet_body.add_child(container)
	var preview := SubViewport.new()
	preview.size = Vector2i(300,105)
	preview.own_world_3d = true
	preview.transparent_bg = true
	container.add_child(preview)
	avatar_stage = Node3D.new()
	preview.add_child(avatar_stage)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = .85
	avatar_stage.add_child(cam)
	cam.position = Vector3(.55,.58,1.5)
	cam.look_at(Vector3(0,.30,0))
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-44,18,0)
	light.light_energy = 1.25
	avatar_stage.add_child(light)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color.WHITE
	env.environment.ambient_light_energy = .8
	avatar_stage.add_child(env)
	avatar_preview = null
	_avatar_group("Appearance",["neutral","feminine","masculine"],true)
	_avatar_group("Pronouns",["they/them","she/her","he/him"],false)
	sheet_body.add_child(button("Save gardener",_save_avatar,true))
	_update_avatar(true)
	layout.call_deferred()

func _avatar_group(title: String,values: Array,is_look: bool) -> void:
	sheet_body.add_child(label(title,14,LEAF))
	var choices := HBoxContainer.new()
	sheet_body.add_child(choices)
	for choice: String in values:
		var caption := choice.capitalize() if is_look else choice
		var option := button(caption,_choose_avatar.bind(choice,is_look))
		option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		option.toggle_mode = true
		choices.add_child(option)
		avatar_buttons[choice] = option

func _choose_avatar(choice: String,is_look: bool) -> void:
	if is_look: selected_look = choice
	else: selected_pronouns = choice
	_update_avatar(is_look)

func _update_avatar(rebuild_model: bool) -> void:
	for choice: String in avatar_buttons:
		avatar_buttons[choice].set_pressed_no_signal(choice in [selected_look,selected_pronouns])
	if rebuild_model:
		if is_instance_valid(avatar_preview):
			avatar_stage.remove_child(avatar_preview)
			avatar_preview.queue_free()
		avatar_preview = avatar_art.call("gardener",avatar_stage,true,selected_look)

func _save_avatar() -> void:
	var selection := selected_look+"|"+selected_pronouns
	close_panels()
	garden_action.emit("avatar",NO_CELL,selection)

func _build_backup() -> void:
	frame.add_child(modal)
	modal.visible = false
	modal.add_theme_stylebox_override("panel",style(PAPER,16,LINE))
	var col := VBoxContainer.new()
	modal.add_child(col)
	col.add_theme_constant_override("separation",8)
	var title := label("Sprout Idle Garden · v%s" % ProjectSettings.get_setting("application/config/version"),20)
	title.add_theme_font_override("font",serif)
	col.add_child(title)
	col.add_child(wrap_label("Copy your garden or restore a saved island."))
	backup_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	backup_text.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	col.add_child(backup_text)
	feedback = wrap_label("",13)
	col.add_child(feedback)
	var actions := HBoxContainer.new()
	col.add_child(actions)
	actions.add_child(button("Copy",func():
		backup_text.grab_focus()
		backup_text.select_all()
		DisplayServer.clipboard_set(backup_text.text)
		feedback.text = "Save text selected for copying."))
	actions.add_child(button("Restore",func(): restore.emit(backup_text.text),true))
	actions.add_child(button("Close",func(): modal.hide()))

func show_backup(raw: String) -> void:
	close_panels()
	backup_text.text = raw
	feedback.text = ""
	modal.show()
	backup_text.select_all()

func _update_prompts() -> void:
	active_row.visible = current_mode != "" and open_category == ""
	goal_card.visible = open_category == "" and (claim_button.visible or (not tip_dismissed and help_heading == "Your first daisy" and current_mode == ""))

func display(mode: String,money: int,rate: int,heading: String,detail: String,collectible: bool,message: String) -> void:
	var full_balance := "$%.2f" % (money/100.0)
	if money >= 100000000:
		wallet.text = "$%.2fM" % (money/100000000.0)
	else: wallet.text = full_balance
	wallet.tooltip_text = full_balance
	income.text = "%s / sec" % _money(rate) if rate > 0 else "$0.00 / sec"
	help_heading = heading
	help_details = detail
	current_mode = mode
	active_label.text = GardenCatalog.CAPTIONS.get(mode,mode)
	place_decor_button.visible=Furnishings.NAMES.has(mode) and has_decor_preview
	done_button.text = "Back" if mode == "group" else "Done"
	selection_actions_button.visible = mode == "select"
	selection_clear_button.visible = mode == "select"
	group_confirm_button.visible = mode == "group"
	selection_row.visible = (mode == "select" and selection_count > 0) or (mode == "group" and group_stage == "valid")
	if place_decor_button.visible:
		place_decor_button.text="Place "+_money(garden.PRICES[mode])
		place_decor_button.disabled=money<garden.PRICES[mode]
	match mode:
		"move": active_label.text = "Move · pick an item"
		"drop": active_label.text = "Move · choose its new tile"
		"inspect": active_label.text = "Inspect · choose a flower or decoration"
		"remove": active_label.text = "Remove · choose an item"
		"select": active_label.text = "Select pots · tap flowerpots" if selection_count == 0 else _pot_count(selection_count)+" selected"
		"group":
			match group_stage:
				"anchor": active_label.text = "Move %s · tap a selected pot" % _pot_count(selection_count)
				"valid": active_label.text = "Move %s here?" % _pot_count(selection_count)
				"blocked": active_label.text = "Blocked · choose open grass"
				_: active_label.text = "Move %s · tap the new tile" % _pot_count(selection_count)
		"land","bridge": active_label.text = "%s · %s each" % [GardenCatalog.CAPTIONS[mode],_money(garden.PRICES[mode])]
		_:
			if Furnishings.NAMES.has(mode):
				active_label.text=Furnishings.NAMES[mode] if has_decor_preview else "%s · Tap grass to preview" % Furnishings.NAMES[mode]
				if has_decor_preview and Furnishings.EFFECTS.has(mode): active_label.text+=" · "+Furnishings.EFFECTS[mode]
			elif mode.begins_with("grass_") or mode.begins_with("path_"):
				active_label.text = "%s · %s" % [GardenCatalog.CAPTIONS.get(mode,mode),detail]
			elif garden != null and garden.PRICES.has(mode):
				active_label.text = "%s · %s" % [GardenCatalog.CAPTIONS.get(mode,mode),_money(garden.PRICES[mode])]
	task.text = "Path reward" if collectible else heading
	hint.text = detail
	hint.visible = not collectible
	claim_button.visible = collectible
	dismiss_tip.visible = not collectible
	status.text = message
	inspect_shortcut.visible = shortcut_cell != NO_CELL and Time.get_ticks_msec()<shortcut_until and open_category == "" and not overlay.visible and mode==""
	status_row.visible = message != "" or inspect_shortcut.visible
	_update_prompts()
	layout()
