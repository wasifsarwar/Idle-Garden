extends Node3D

const VISITORS := [
	{"name":"Cabbage White","hint":"Plant a daisy beside a sidewalk.","wing":"fff2c8","mark":"637657"},
	{"name":"Common Blue","hint":"Pair a pansy or poppy with a daisy.","wing":"82b8ef","mark":"453e85"},
	{"name":"Painted Lady","hint":"Give a sunflower or bluebell two neighbors from different flower families.","wing":"f29661","mark":"633d45"},
]
const NEIGHBORS := [Vector2i.UP,Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT]

class FieldSketch extends Control:
	var index:int
	var seen:bool

	func _init(specimen:int,discovered:bool) -> void:
		index=specimen
		seen=discovered
		custom_minimum_size=Vector2(49,48)
		mouse_filter=Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var center:=size*.5
		draw_circle(center,22,Color("#e6e9da") if seen else Color("#eeeee6"),true,-1,true)
		var wing:=Color(VISITORS[index].wing) if seen else Color("#c7cabe")
		var marking:=Color(VISITORS[index].mark) if seen else Color("#969d91")
		for side in [-1,1]:
			var tip:=center+Vector2(16*side,-10)
			var mid:=center+Vector2(13*side,0)
			var rear:=center+Vector2(7*side,10)
			draw_colored_polygon(PackedVector2Array([center,tip,mid,rear,center+Vector2(0,5)]),wing)
			draw_colored_polygon(PackedVector2Array([tip,mid,center+Vector2(10*side,-4)]),marking)
		draw_line(center+Vector2(0,-5),center+Vector2(0,8),marking,2,true)

class Flight:
	var body := Node3D.new()
	var wings: Array[MeshInstance3D] = []
	var center: Vector3
	var destination: Vector3

var flights: Dictionary[int, Flight] = {}
var wing_material:StandardMaterial3D
var wing_meshes: Dictionary[int, ArrayMesh] = {}
var clock := 0.0

# Recheck planting conditions only after a board edit or a restored garden.
# Each kind has at most one roaming butterfly, even on a full island.
static func habitats(garden) -> Dictionary:
	var sites := {}
	for cell:Vector2i in garden.pots:
		var family:String= garden.species_id(cell)
		match family:
			"daisy":
				if sites.has(0): continue
				for step:Vector2i in NEIGHBORS:
					if garden.ground.get(cell+step)=="path":
						sites[0]=cell
						break
			"pansy":
				if sites.has(1): continue
				for step:Vector2i in NEIGHBORS:
					var neighbor:=cell+step
					if garden.pots.has(neighbor) and garden.species_id(neighbor)=="daisy":
						sites[1]=cell
						break
			"sunflower":
				if sites.has(2): continue
				var first_family:=""
				for step:Vector2i in NEIGHBORS:
					var neighbor:=cell+step
					if not garden.pots.has(neighbor): continue
					var other:String=garden.species_id(neighbor)
					if first_family.is_empty(): first_family=other
					elif first_family!=other:
						sites[2]=cell
						break
		if sites.size()==VISITORS.size(): break
	return sites

func sync(garden) -> int:
	var sites:=habitats(garden)
	var prior:int=garden.visitor_mask
	for id:int in VISITORS.size():
		if sites.has(id):
			garden.visitor_mask |= 1 << id
			if not flights.has(id): flights[id]=_butterfly(id,sites[id])
			var cell:Vector2i=sites[id]
			flights[id].destination=Vector3(cell.x,.93,cell.y)
		elif flights.has(id):
			var node:Node3D=flights[id].body
			remove_child(node)
			node.queue_free()
			flights.erase(id)
	set_process(not flights.is_empty())
	return garden.visitor_mask & ~prior

func _butterfly(id:int,cell:Vector2i) -> Flight:
	if not wing_meshes.has(id):
		wing_meshes[id]=_wing(id)
	var flight:=Flight.new()
	flight.body.name="Visitor"+str(id)
	add_child(flight.body)
	flight.center=Vector3(cell.x,.93,cell.y)
	flight.destination=flight.center
	flight.body.position=flight.center
	for side in [-1,1]:
		var wing:=MeshInstance3D.new()
		wing.mesh=wing_meshes[id]
		wing.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		wing.scale.x=float(side)
		flight.body.add_child(wing)
		flight.wings.append(wing)
	return flight

func _wing(id:int) -> ArrayMesh:
	if not wing_material:
		wing_material=StandardMaterial3D.new()
		wing_material.vertex_color_use_as_albedo=true
		wing_material.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
		wing_material.cull_mode=BaseMaterial3D.CULL_DISABLED
	var lead:=Color(VISITORS[id].wing)
	var marking:=Color(VISITORS[id].mark)
	# A colored forewing, banded tip and rounded hindwing share a single draw call.
	var root:=Vector3(0,0,-.015)
	var edge:=Vector3(.121,0,-.133)
	var tip:=Vector3(.149,0,-.13)
	var mid:=Vector3(.14,0,-.002)
	var rear:=Vector3(.068,0,.085)
	var shoulder:=Vector3(.089,0,-.044)
	var tail:=Vector3(.009,0,.055)
	var body_front:=Vector3(.009,0,-.073)
	var surface:=SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(wing_material)
	for triangle:Array in [[root,edge,shoulder,lead],[edge,tip,shoulder,marking],
		[tip,mid,shoulder,marking],[root,shoulder,mid,lead],[root,mid,rear,lead.darkened(.15)],
		[root,rear,tail,marking],[Vector3.ZERO,tail,body_front,marking]]:
		for i in 3:
			surface.set_color(triangle[3])
			surface.add_vertex(triangle[i])
	return surface.commit()

func _process(delta:float) -> void:
	clock+=delta
	var follow:=1.0-exp(-3.0*delta)
	for id:int in flights:
		var flight:=flights[id]
		var phase:=clock+2.7*id
		var angle:=phase*(.93+.09*id)
		flight.center=flight.center.lerp(flight.destination,follow)
		flight.body.position=flight.center+Vector3(.22*cos(angle),.085*sin(2.1*phase),.15*sin(angle))
		flight.body.rotation.y=-angle
		var fold:=.32+.69*absf(sin(phase*12.0))
		flight.wings[0].rotation.z=-fold
		flight.wings[1].rotation.z=fold
