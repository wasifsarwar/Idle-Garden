extends CanvasLayer

const ToolIcon=preload("res://scripts/tool_icon.gd")

signal tool_selected(mode: String)
signal claim
signal restore(raw: String)
signal backup_requested

var ui := Control.new()
var frame := Control.new()
var balance: Label
var income: Label
var goal_card := PanelContainer.new()
var task: Label
var hint: Label
var claim_button: Button
var status: Label
var modal := PanelContainer.new()
var backup_text := TextEdit.new()
var feedback: Label
var tools := {}
var header := HBoxContainer.new()
var bar := GridContainer.new()
var footer := VBoxContainer.new()
var current_mode := ""
var serif := SystemFont.new()

const INK := Color("#353650")
const PAPER := Color("#fcf8f1")
const LINE := Color("#c3bed0")
const MOSS := Color("#585a88")

func style(bg:Color, radius:int, border:=Color.TRANSPARENT) -> StyleBoxFlat:
	var s:=StyleBoxFlat.new()
	s.bg_color=bg
	s.set_corner_radius_all(radius)
	s.set_border_width_all(1 if border.a>0 else 0)
	s.border_color=border
	s.content_margin_left=12
	s.content_margin_right=12
	s.content_margin_top=8
	s.content_margin_bottom=8
	return s

func label(text:String, size:int, color:=INK) -> Label:
	var l:=Label.new()
	l.text=text
	l.add_theme_font_size_override("font_size",size)
	l.add_theme_color_override("font_color",color)
	return l

func button(title:String, action:Callable, dark:=false) -> Button:
	var b:=Button.new()
	b.text=title
	b.custom_minimum_size.y=42
	b.add_theme_font_size_override("font_size",15)
	b.add_theme_color_override("font_color",PAPER if dark else INK)
	b.add_theme_color_override("font_hover_color",PAPER if dark else INK)
	b.add_theme_color_override("font_pressed_color",PAPER)
	b.add_theme_stylebox_override("normal",style(MOSS if dark else PAPER,12,LINE))
	b.add_theme_stylebox_override("hover",style(Color("#666999") if dark else Color("#dedfeb"),12,LINE))
	b.add_theme_stylebox_override("pressed",style(MOSS,12))
	b.pressed.connect(action)
	return b

func _ready() -> void:
	serif.font_names=PackedStringArray(["Georgia","Palatino","serif"])
	add_child(ui)
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter=Control.MOUSE_FILTER_IGNORE
	ui.add_child(frame)
	frame.mouse_filter=Control.MOUSE_FILTER_IGNORE
	frame.add_child(header)
	header.add_theme_constant_override("separation",10)
	var masthead:=PanelContainer.new()
	masthead.add_theme_stylebox_override("panel",style(PAPER,20,LINE))
	header.add_child(masthead)
	var name_row:=HBoxContainer.new()
	masthead.add_child(name_row)
	var flower:=TextureRect.new()
	flower.texture=preload("res://garden-icon.png")
	flower.custom_minimum_size=Vector2(25,25)
	flower.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	flower.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	name_row.add_child(flower)
	var brand:=label(ProjectSettings.get_setting("application/config/name"),16)
	name_row.add_child(brand)
	var space:=Control.new()
	space.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	space.mouse_filter=Control.MOUSE_FILTER_IGNORE
	header.add_child(space)
	var wallet:=PanelContainer.new()
	wallet.add_theme_stylebox_override("panel",style(PAPER,20,LINE))
	header.add_child(wallet)
	var save_button:=button("Save",func(): backup_requested.emit())
	save_button.name="Save"
	save_button.tooltip_text="Garden save and restore"
	frame.add_child(save_button)
	var stack:=VBoxContainer.new()
	stack.add_theme_constant_override("separation",0)
	wallet.add_child(stack)
	balance=label("$0.00",17)
	stack.add_child(balance)
	income=label("$0.00 / sec",12,Color("#587468"))
	stack.add_child(income)
	frame.add_child(footer)
	footer.add_theme_constant_override("separation",7)
	status=label("",14,INK)
	status.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	footer.add_child(status)
	goal_card.add_theme_stylebox_override("panel",style(PAPER,15,LINE))
	footer.add_child(goal_card)
	var row:=HBoxContainer.new()
	goal_card.add_child(row)
	var prompts:=VBoxContainer.new()
	prompts.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	prompts.add_theme_constant_override("separation",2)
	row.add_child(prompts)
	task=label("",16)
	task.add_theme_font_override("font",serif)
	prompts.add_child(task)
	hint=label("",13,Color("#496354"))
	hint.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	prompts.add_child(hint)
	claim_button=button("Claim $10",func(): claim.emit(),true)
	row.add_child(claim_button)
	bar.add_theme_constant_override("h_separation",5)
	bar.add_theme_constant_override("v_separation",3)
	footer.add_child(bar)
	for spec in [["move","Move"],["land","Land $4"],["path","Path $2"],["pot","Daisy $8"],["pansy","Pansy $12"],["pine","Pine $18"],["cottage","Home $36"]]:
		var tool:String=spec[0]
		var caption:String=spec[1]
		var b:=button("",tool_selected.emit.bind(tool))
		b.accessibility_name=caption
		b.tooltip_text=caption
		b.custom_minimum_size=Vector2(0,50)
		b.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		b.add_theme_stylebox_override("normal",tool_style(false))
		b.add_theme_stylebox_override("hover",tool_style(true))
		b.add_theme_stylebox_override("pressed",tool_style(true))
		tools[tool]=b
		bar.add_child(b)
		var contents:=VBoxContainer.new()
		b.add_child(contents)
		contents.mouse_filter=Control.MOUSE_FILTER_IGNORE
		contents.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		contents.alignment=BoxContainer.ALIGNMENT_CENTER
		contents.add_theme_constant_override("separation",0)
		var icon:=ToolIcon.new()
		icon.tool=tool
		contents.add_child(icon)
		var nameplate:=label(caption,12)
		nameplate.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
		nameplate.mouse_filter=Control.MOUSE_FILTER_IGNORE
		contents.add_child(nameplate)
	_build_backup()
	get_viewport().size_changed.connect(layout)
	layout()

func tool_style(active:bool) -> StyleBoxFlat:
	var bg:=Color("#c2bddf") if active else Color("#eeeaf7")
	var border:=Color("#78739f") if active else Color("#b7b4cc")
	return style(bg,16,border)

func layout() -> void:
	var sz:=get_viewport().get_visible_rect().size
	var w:=minf(sz.x-28,640)
	frame.position=Vector2((sz.x-w)/2,0)
	frame.size=Vector2(w,sz.y)
	header.position=Vector2(0,12)
	header.size=Vector2(w,45)
	frame.get_node("Save").position=Vector2(w-frame.get_node("Save").size.x,header.position.y+header.size.y+6)
	var count:=0
	for b:Button in tools.values():
		if b.visible: count+=1
	bar.columns=4 if count>6 else maxi(1,count)
	footer.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	footer.size=Vector2(w,footer.get_combined_minimum_size().y)
	footer.position.y=sz.y-15-footer.size.y
	modal.position=Vector2(0,maxf(12,(sz.y-365)/2))
	modal.size=Vector2(w,365)

func _build_backup() -> void:
	frame.add_child(modal)
	modal.visible=false
	modal.add_theme_stylebox_override("panel",style(PAPER,16,LINE))
	var col:=VBoxContainer.new()
	modal.add_child(col)
	col.add_theme_constant_override("separation",8)
	var title:=label("Sprout Idle Garden · v%s" % ProjectSettings.get_setting("application/config/version"),21)
	title.add_theme_font_override("font",serif)
	col.add_child(title)
	var info:=label("Keep a copy of this text to restore your island in another browser.",15)
	info.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	col.add_child(info)
	backup_text.size_flags_vertical=Control.SIZE_EXPAND_FILL
	backup_text.wrap_mode=TextEdit.LINE_WRAPPING_BOUNDARY
	backup_text.add_theme_font_size_override("font_size",13)
	col.add_child(backup_text)
	feedback=label("",13)
	col.add_child(feedback)
	var buttons:=HBoxContainer.new()
	col.add_child(buttons)
	buttons.add_child(button("Copy",func():
		backup_text.grab_focus()
		backup_text.select_all()
		DisplayServer.clipboard_set(backup_text.text)
		feedback.text="Save text selected for copying."))
	buttons.add_child(button("Restore",func(): restore.emit(backup_text.text),true))
	buttons.add_child(button("Close",func(): modal.hide()))

func show_backup(raw:String) -> void:
	backup_text.text=raw
	feedback.text=""
	modal.show()
	backup_text.select_all()

func display(mode:String, money:int, rate:int, heading:String, detail:String, collectible:bool, message:String) -> void:
	balance.text="$%.2f" % (money/100.0)
	income.text="$%.2f / sec" % (rate/100.0)
	task.text=heading
	hint.text=detail
	claim_button.visible=collectible
	status.text=message
	status.visible=not message.is_empty()
	goal_card.visible=heading!="Your island" or collectible
	if mode!=current_mode:
		current_mode=mode
		for tool in tools:
			var active:bool=tool==mode or (tool=="move" and mode=="drop")
			tools[tool].add_theme_stylebox_override("normal",tool_style(active))
	layout()
