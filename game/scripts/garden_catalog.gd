extends RefCounted

const ToolIcon = preload("res://scripts/tool_icon.gd")

signal category_pressed(category: String)
signal item_pressed(key: String)
signal back_pressed

const CATEGORIES := {
	"Edit": ["move","select","inspect","remove","avatar","postcard"],
	"Ground": ["land","path","bridge","Grass colors","Paving finishes"],
	"Grass colors": ["grass_rose","grass_sage","grass_lavender","grass_honey","grass_lagoon","grass_russet"],
	"Paving finishes": ["path_brick","path_slate","path_sandstone","path_seaglass"],
	"Flowers": ["pot","pansy","tulip","sunflower","Seed packets"],
	"Seed packets": ["poppy","lavender","bluebell"],
	"Buildings": ["cottage","pine","Decor"],
	"Decor": ["bench","birdbath","lantern","fountain","coffee","lamp"]
}
const CATEGORY_PARENT := {"Grass colors":"Ground","Paving finishes":"Ground","Seed packets":"Flowers","Decor":"Buildings"}
const CAPTIONS := {
	"bench":"Cedar bench","birdbath":"Songbird bath","lantern":"Amber lantern",
	"fountain":"Tiered fountain","coffee":"Coffee cart","lamp":"Garden lamp",
	"move":"Move", "select":"Select pots", "inspect":"Inspect", "remove":"Remove", "avatar":"Gardener", "postcard":"Postcard",
	"land":"Land", "path":"Sidewalk", "bridge":"Bridge", "pot":"Daisy", "pansy":"Pansy", "tulip":"Tulip",
	"poppy":"California poppy","lavender":"Lavender","bluebell":"Bluebell",
	"sunflower":"Sunflower", "pine":"Pine", "cottage":"Cottage", "grass_rose":"Rose grass",
	"grass_sage":"Sage grass", "grass_lavender":"Lavender grass", "path_brick":"Brick",
	"path_slate":"Slate", "grass_honey":"Honey grass", "grass_lagoon":"Lagoon grass",
	"grass_russet":"Russet grass", "path_sandstone":"Sandstone", "path_seaglass":"Sea glass"
}
const LOCK_HINT := {
	"pansy":"Claim reward + own two pots", "pine":"Grow a pansy or poppy", "cottage":"Plant a pine",
	"tulip":"Garden level 3","bridge":"Garden level 3","poppy":"Garden level 4","sunflower":"Garden level 5",
	"lavender":"Garden level 6","bluebell":"Garden level 7"
}

var category_buttons := {}
var item_buttons := {}
var item_labels := {}
var _grids := {}
var _shelf := PanelContainer.new()
var _title: Label
var _back: Button
var _progress: Label
var _normal_style: StyleBoxFlat
var _selected_style: StyleBoxFlat
var _unlock_signature := ""

# The shelf and the always-visible category bar are siblings in the HUD's footer.
func build(footer: VBoxContainer, hud) -> void:
	_normal_style = hud.style(hud.PAPER,12,hud.LINE)
	_selected_style = hud.style(Color("#d6cde4"),12,hud.LINE)
	footer.add_child(_shelf)
	_shelf.add_theme_stylebox_override("panel",hud.style(hud.PAPER,15,hud.LINE))
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation",5)
	_shelf.add_child(content)
	var heading := HBoxContainer.new()
	content.add_child(heading)
	_title = hud.label("",18)
	_title.add_theme_font_override("font",hud.serif)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(_title)
	_back = hud.button("Close",back_pressed.emit)
	heading.add_child(_back)
	_progress = hud.wrap_label("",13,hud.LEAF)
	content.add_child(_progress)
	for category: String in CATEGORIES:
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation",5)
		grid.add_theme_constant_override("v_separation",4)
		content.add_child(grid)
		_grids[category] = grid
		for key: String in CATEGORIES[category]:
			_add_item(grid,key,hud)
		grid.hide()
	_shelf.hide()
	_add_categories(footer,hud)

func _add_item(grid: GridContainer, key: String, hud) -> void:
	var item: Button = hud.button("",item_pressed.emit.bind(key))
	item.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	item.custom_minimum_size.y = 49
	grid.add_child(item)
	var row := HBoxContainer.new()
	item.add_child(row)
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = _normal_style.content_margin_left
	row.offset_right = -_normal_style.content_margin_right
	row.offset_top = _normal_style.content_margin_top
	row.offset_bottom = -_normal_style.content_margin_bottom
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var icon := ToolIcon.new()
	icon.tool = key
	row.add_child(icon)
	var caption: Label = hud.wrap_label(CAPTIONS.get(key,key),12)
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(caption)
	row.minimum_size_changed.connect(_fit_item_height.bind(item,row))
	item_buttons[key] = item
	item_labels[key] = caption

func _fit_item_height(item: Button, row: HBoxContainer) -> void:
	# Button does not inherit the minimum size of its custom child content.
	item.custom_minimum_size.y = maxf(49,row.get_combined_minimum_size().y+_normal_style.get_minimum_size().y)

func _add_categories(footer: VBoxContainer, hud) -> void:
	var bar := GridContainer.new()
	bar.columns = 4
	bar.add_theme_constant_override("h_separation",4)
	footer.add_child(bar)
	for category: String in ["Edit","Ground","Flowers","Buildings"]:
		var tab: Button = hud.button("",category_pressed.emit.bind(category))
		tab.accessibility_name = category
		tab.tooltip_text = category
		tab.custom_minimum_size.y = 52
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.add_child(tab)
		category_buttons[category] = tab
		var stack := VBoxContainer.new()
		tab.add_child(stack)
		stack.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
		stack.alignment = BoxContainer.ALIGNMENT_CENTER
		stack.add_theme_constant_override("separation",0)
		var icon := ToolIcon.new()
		icon.tool = category
		stack.add_child(icon)
		var nameplate: Label = hud.label(category,12)
		nameplate.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		stack.add_child(nameplate)

func show_category(category: String) -> void:
	_shelf.visible = not category.is_empty()
	_title.text = category
	_back.text = "Back" if CATEGORY_PARENT.has(category) else "Close"
	_progress.visible = category == "Flowers"
	for key: String in _grids:
		_grids[key].visible = key == category
	var selected: String = CATEGORY_PARENT.get(category,category)
	for key: String in category_buttons:
		category_buttons[key].add_theme_stylebox_override("normal",_selected_style if key == selected else _normal_style)

func update_garden(garden, level: int, progress: String, format_money: Callable) -> void:
	if _progress.text != progress:
		_progress.text = progress
	# A new species, pine, or cottage can become available midway through a level.
	var signature := "%d/%d/%d/%d" % [level,int(garden.unlocked("pansy")),int(garden.unlocked("pine")),int(garden.unlocked("cottage"))]
	if _unlock_signature == signature:
		return
	_unlock_signature = signature
	for key: String in item_buttons:
		var caption: String = CAPTIONS.get(key,key)
		var available := true
		if garden.PRICES.has(key):
			available = garden.unlocked(key)
			caption += "  " + String(format_money.call(garden.PRICES[key]))
			if not available:
				caption += "\n" + String(LOCK_HINT.get(key,"Locked"))
			elif garden.SEEDS.has(key):
				var packet: Dictionary = garden.SEEDS[key]
				var payout: int = garden.SPECIES[packet.family].amount
				caption += "\n%ds · %s per bloom" % [packet.seconds,format_money.call(payout)]
			elif key == "pine":
				caption += "\n+%s / sec idle" % format_money.call(garden.PINE_RATE)
		item_buttons[key].disabled = not available
		item_buttons[key].accessibility_name = caption.replace("\n",", ")
		item_labels[key].text = caption
