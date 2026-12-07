extends SceneTree

const Garden=preload("res://scripts/garden.gd")
const Visitors=preload("res://scripts/butterflies.gd")
const Hud=preload("res://scripts/hud.gd")
var failures:=0

func check(condition:bool,description:String) -> void:
	if not condition:
		push_error(description)
		failures+=1

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var garden:=Garden.new()
	garden.start(100)
	var butterflies:=Visitors.new()
	root.add_child(butterflies)
	check(butterflies.sync(garden)==0 and not butterflies.is_processing(),"starter garden waits for a habitat")
	check(garden.move_pot(Garden.START_POT,Vector2i(0,1)),"move starter daisy beside sidewalk")
	check(butterflies.sync(garden)==1 and butterflies.get_child_count()==1,"starter move attracts first visitor")
	var white:Node3D=butterflies.get_child(0)
	check(butterflies.sync(garden)==0 and butterflies.get_child(0)==white,"existing visitor is retained on unrelated board refresh")
	garden.cents=40000
	garden.xp=100
	garden.catalog=7
	check(garden.buy("pansy",Vector2i(1,1),100),"plant pansy next to daisy")
	check(butterflies.sync(garden)==2,"adjacent pair attracts a Common Blue")
	check(garden.buy("land",Vector2i(0,2),100) and garden.buy("sunflower",Vector2i(0,2),100),"build first sunflower habitat")
	check(not Visitors.habitats(garden).has(2),"diagonal pansy does not count")
	check(garden.buy("land",Vector2i(-1,2),100) and garden.buy("tulip",Vector2i(-1,2),100),"plant second neighboring family")
	var balance:=garden.cents
	var flows:=garden.flows.duplicate()
	check(butterflies.sync(garden)==4 and garden.visitor_mask==7,"distinct family group completes all three sightings")
	check(garden.cents==balance and garden.flows==flows,"discoveries leave wallet and earnings unchanged")
	butterflies._process(.05)
	check(white.position.is_finite() and white.position!=Vector3(0,.93,1),"visible visitor flutters above its host tile")
	check(white.get_child_count()==2 and white.get_child(0).mesh.get_surface_count()==1,"wings share compact, noninteractive geometry")
	check(garden.move_pot(Vector2i(0,1),Garden.START_POT),"move a habitat flower away")
	check(butterflies.sync(garden)==0 and garden.visitor_mask==7 and butterflies.flights.is_empty(),"visitors leave changed habitat while discoveries stay")
	var saved:=garden.encode()
	var restored:=Garden.new()
	check(restored.decode(saved) and restored.visitor_mask==7,"restored garden retains its guide")
	var old:Dictionary=JSON.parse_string(saved)
	old.erase("visitors")
	check(restored.decode(JSON.stringify(old)) and restored.visitor_mask==0,"a previous save begins with an empty guide")
	old.visitors=8
	check(not restored.decode(JSON.stringify(old)) and restored.visitor_mask==0,"invalid sightings rejected without mutation")
	var hud:=Hud.new()
	root.add_child(hud)
	hud.set_garden(garden)
	hud.show_help()
	var guide_button:Button
	for child in hud.sheet_body.get_children():
		if child is Button and child.text=="Butterfly field guide": guide_button=child
	check(guide_button is Button,"guide is reachable through Help")
	if guide_button is Button: guide_button.pressed.emit()
	check(hud.sheet_mode=="guide" and hud.sheet_body.get_child_count()==4,"field guide renders all three illustrated entries")
	print("Butterfly visitor and field guide checks: ",failures," failures.")
	quit(1 if failures else 0)
