extends RefCounted

var palette := {}
var shapes := {}
var baked: Dictionary[String, ArrayMesh] = {}
var colored := StandardMaterial3D.new()

const GRASS_COLORS := {
	"": ["88b394","94bda1","a0c4a9"],
	"grass_rose": ["ce8e9d","d79aaa","e1a4ae"],
	"grass_sage": ["869c6d","95a87e","a1b387"],
	"grass_lavender": ["a28fb7","b19dc5","baabcb"],
	"grass_honey": ["c69c57","d2aa65","dfb877"],
	"grass_lagoon": ["4d9188","5d9f92","6cab9b"],
	"grass_russet": ["af6e54","bf7f61","ca8c69"]
}
const STONE_COLORS := {
	"": ["dccdd8","d4c7d4","cbbccd"],
	"path_brick": ["c68573","d09a87","b97566"],
	"path_slate": ["8794a5","768799","95a5b3"],
	"path_sandstone": ["e4c79e","d6b488","e0bf96"],
	"path_seaglass": ["82b5ae","9ac9bf","72a59f"]
}

func _init() -> void:
	colored.vertex_color_use_as_albedo=true
	colored.vertex_color_is_srgb=true
	colored.roughness=1.0
	colored.metallic_specular=0.0

# Collapse static procedural parts into one colored surface. Each repeated
# tile, planter, building, or avatar reuses the mesh for its appearance.
func use_baked(root:Node3D, key:String) -> bool:
	if not baked.has(key): return false
	var model:=MeshInstance3D.new()
	model.mesh=baked[key]
	root.add_child(model)
	return true

func bake(root:Node3D, key:String) -> void:
	var surface:=SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var offset:=0
	var nodes:Array[Node3D]=[]
	var transforms:Array[Transform3D]=[]
	for child:Node3D in root.get_children():
		nodes.append(child)
		transforms.append(child.transform)
	while not nodes.is_empty():
		var node:Node3D=nodes.pop_back()
		var transform:Transform3D=transforms.pop_back()
		for child:Node3D in node.get_children():
			nodes.append(child)
			transforms.append(transform*child.transform)
		if not node is MeshInstance3D: continue
		var part:=node as MeshInstance3D
		var material:=part.material_override as StandardMaterial3D
		var arrays:=part.mesh.surface_get_arrays(0)
		var vertices:PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
		var normals:PackedVector3Array=arrays[Mesh.ARRAY_NORMAL]
		var indices:PackedInt32Array=arrays[Mesh.ARRAY_INDEX]
		var normal_basis:=transform.basis.inverse().transposed()
		for i in vertices.size():
			surface.set_color(material.albedo_color)
			surface.set_normal((normal_basis*normals[i]).normalized())
			surface.add_vertex(transform*vertices[i])
		for index in indices: surface.add_index(offset+index)
		offset+=vertices.size()
	for child in root.get_children(): child.free()
	surface.set_material(colored)
	baked[key]=surface.commit()
	use_baked(root,key)

func mat(color: String) -> StandardMaterial3D:
	if not palette.has(color):
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(color)
		m.roughness = 1
		m.metallic_specular = 0.0
		palette[color] = m
	return palette[color]

func piece(parent: Node3D, mesh: Mesh, at: Vector3, size: Vector3, color: String) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = mat(color)
	parent.add_child(part)
	part.position=at
	part.scale=size
	return part

func box(p: Node3D, at: Vector3, size: Vector3, color: String) -> MeshInstance3D:
	if not shapes.has("box"):
		shapes.box=BoxMesh.new()
	return piece(p,shapes.box,at,size,color)

func round_shape(p: Node3D, at: Vector3, size: Vector3, color: String, top:=1.0, sides:=12) -> MeshInstance3D:
	var key := "c%d_%d" % [roundi(top*100), sides]
	if not shapes.has(key):
		var mesh := CylinderMesh.new()
		mesh.radial_segments=sides
		mesh.rings=0
		mesh.bottom_radius=0.5
		mesh.top_radius=0.5*top
		mesh.height=1
		shapes[key]=mesh
	return piece(p,shapes[key],at,size,color)

func pebble(p: Node3D, at: Vector3, size: Vector3, color: String) -> MeshInstance3D:
	if not shapes.has("ball"):
		var mesh := SphereMesh.new()
		mesh.radial_segments=8
		mesh.rings=3
		shapes.ball=mesh
	return piece(p,shapes.ball,at,size,color)

func group(p: Node3D, at:=Vector3.ZERO) -> Node3D:
	var g:=Node3D.new()
	p.add_child(g)
	g.position=at
	return g

func tile(p: Node3D, cell: Vector2i, kind: String, finish: String = "") -> Node3D:
	var g:=group(p,Vector3(cell.x,0,cell.y))
	var shade := box(g,Vector3(.12,-.374,.13),Vector3(.996,.006,.996),"74b5c3")
	shade.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shade.material_override=mat("74b5c3")
	mat("74b5c3").shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	var noise_i := absi(cell.x*37+cell.y*17)%3
	var key:="tile/%s/%s/%d" % [kind,finish,noise_i]
	var top:=group(g)
	if use_baked(top,key): return g
	_build_tile(top,kind,finish,noise_i)
	bake(top,key)
	return g

func _build_tile(g:Node3D,kind:String,finish:String,noise_i:int) -> void:
	box(g,Vector3(0,-0.20,0),Vector3(0.997,0.28,0.997),["997d95","92768f","a1849c"][noise_i%3])
	box(g,Vector3(0,-0.087,0),Vector3(1.0,0.095,1.0),"c2a9ba")
	box(g,Vector3(0,-0.026,0),Vector3(1.0,0.057,1.0),GRASS_COLORS.get(finish,GRASS_COLORS[""])[noise_i%3])
	if kind=="path":
		box(g,Vector3(0,0.009,0),Vector3(0.99,0.021,0.99),"a396ac")
		for row in 4:
			var edges := [-0.48,-0.15,0.16,0.48] if row%2==0 else [-0.48,-0.31,0.01,0.31,0.48]
			for i in range(edges.size()-1):
				var lx: float=edges[i]
				var rx: float=edges[i+1]
				box(g,Vector3((lx+rx)/2,0.032,-0.366+row*0.243),Vector3(rx-lx-0.013,0.035,0.226),STONE_COLORS.get(finish,STONE_COLORS[""])[(i+row+noise_i)%3])
	elif kind=="grass":
		for i in 3:
			var x:float=[-0.37,0.32,0.36][i]
			var z:float=[0.34,-0.33,0.30][(i+noise_i)%3]
			var blade:=round_shape(g,Vector3(x,0.045,z),Vector3(0.034,0.09,0.032),"78955e",0,3)
			blade.rotation.z=0.17
			if i==0:
				pebble(g,Vector3(x+0.02,0.019,z-0.08),Vector3(.059,.034,.048),"d6d8a5")

func cottage(p: Node3D, cell:Vector2i, starter:bool) -> Node3D:
	var g:=group(p,Vector3(cell.x,0,cell.y))
	var key:="starter_house" if starter else "cottage"
	if use_baked(g,key): return g
	box(g,Vector3(0,.08,0),Vector3(.90,.16,.90),"a99aad")
	box(g,Vector3(0,.46,0),Vector3(.80,.64,.75),"d77476" if starter else "779eae")
	for x: float in [-.385,.385]:
		box(g,Vector3(x,.45,.376),Vector3(.048,.64,.043),"b6656a")
	box(g,Vector3(0,.39,.395),Vector3(.24,.48,.053),"876d82")
	box(g,Vector3(.065,.37,.431),Vector3(.031,.03,.032),"e7bd72")
	box(g,Vector3(0,.10,.46),Vector3(.31,.081,.16),"cbbbc4")
	for x: float in [-.257,.257]:
		window(g,Vector3(x,.49,.399))
	var side:=group(g,Vector3(.402,.49,0))
	side.rotation.y=PI/2
	window(side,Vector3.ZERO)
	box(g,Vector3(0,.785,0),Vector3(.83,.07,.78),"f5c9aa")
	# Each shingle overlaps the row below it along the roof slope.
	for sign_x: float in [-1,1]:
		var slope:=group(g,Vector3(0,1.12,0))
		slope.rotation.z=-sign_x*.62
		box(slope,Vector3(sign_x*.285,-.044,0),Vector3(.63,.073,.97),"bd8273")
		for row in 3:
			for col in 5:
				box(slope,Vector3(sign_x*(.09+row*.201),.005+(.002*(2-row)),-.392+col*.195),Vector3(.212,.046,.19),["eeb479","f3bf86","f4c58e","e9aa76"][(col+2*row+(1 if sign_x>0 else 0))%4])
	box(g,Vector3(0,1.138,0),Vector3(.075,.065,1.00),"edb781")
	# Front gable, fascias, and chimney.
	for j in 5:
		box(g,Vector3(0,.81+j*.051,.367),Vector3(.70-j*.13,.054,.018),"e58b85")
	box(g,Vector3(-.21,1.12,-.20),Vector3(.14,.39,.15),"ae8977")
	box(g,Vector3(-.21,1.326,-.20),Vector3(.18,.045,.19),"927565")
	for z: float in [-.37,-.16,.05]:
		box(g,Vector3(-.464,.14,z),Vector3(.05,.24,.045),"ece1bc")
	box(g,Vector3(-.464,.19,-.16),Vector3(.03,.04,.46),"e5d6af")

	bake(g,key)
	return g

func window(g:Node3D,at:Vector3) -> void:
	box(g,at,Vector3(.174,.22,.031),"faf0ce")
	box(g,at+Vector3(0,0,.02),Vector3(.131,.165,.014),"668f8b")
	box(g,at+Vector3(0,0,.033),Vector3(.018,.172,.012),"f9e4bd")
	box(g,at+Vector3(0,0,.033),Vector3(.138,.016,.012),"f9e4bd")
	box(g,at+Vector3(0,-.118,.02),Vector3(.20,.034,.08),"9c7857")

func planter(p:Node3D,cell:Vector2i, species_value:Variant, level:=1) -> Node3D:
	var species:String
	if species_value is bool: species="pansy" if species_value else "daisy"
	else: species=String(species_value)
	var g:=group(p,Vector3(cell.x,0,cell.y))
	var bowl:=group(g)
	var bowl_key:="planter_tall" if level>1 else "planter"
	if not use_baked(bowl,bowl_key):
		round_shape(bowl,Vector3(0,.155,0),Vector3(.35,.29,.35),"be795c",1.34,12)
		round_shape(bowl,Vector3(0,.296,0),Vector3(.49,.095,.49),"dd9a72",1.02,12)
		round_shape(bowl,Vector3(0,.346,0),Vector3(.407,.016,.407),"69513f",1,12)
		if level>1: round_shape(bowl,Vector3(0,.20,0),Vector3(.423,.035,.423),"e0bb79",1.02,12)
		bake(bowl,bowl_key)
	var plant:=group(g,Vector3(0,.35,0))
	var key:="flower/"+species
	if use_baked(plant,key): return plant
	round_shape(plant,Vector3(0,.17,0),Vector3(.042,.34,.042),"578554",.85,7)
	for i in [-1,1]:
		var leaf:=pebble(plant,Vector3(i*.075,.12+(i+1)*.02,0),Vector3(.17,.065,.09),"648e59")
		leaf.rotation.z=i*.44
	var blossom:=group(plant,Vector3(0,.34,0))
	blossom.rotation.x=.42
	if species=="poppy":
		# Four broad petals overlap into a flared California poppy cup.
		for i in 4:
			var angle:=TAU*i/4+.36
			var petal:=pebble(blossom,Vector3(sin(angle)*.076,.037,cos(angle)*.076),Vector3(.195,.052,.185),["ff912c","ffad3c"][i%2])
			petal.rotation=Vector3(-.65,angle,0)
		round_shape(blossom,Vector3(0,.056,0),Vector3(.084,.053,.084),"ec9028",.8,8)
		for i in 5:
			var angle:=TAU*i/5
			pebble(blossom,Vector3(sin(angle)*.044,.082,cos(angle)*.044),Vector3(.025,.035,.025),"ffd352")
	elif species=="lavender":
		# Three narrow, staggered spikes read differently from a single round bloom.
		blossom.rotation=Vector3.ZERO
		for i in range(-1,2):
			var sprig:=group(blossom,Vector3(i*.024,-.17,0))
			sprig.rotation.z=-i*.47
			var height:=.36 if i==0 else .28
			round_shape(sprig,Vector3(0,height*.5,0),Vector3(.022,height,.022),"57786b",.65,6)
			for ring in 4:
				var radius:=.091-ring*.013
				var bud:=round_shape(sprig,Vector3(0,height-.12+ring*.048,0),Vector3(radius,.065,radius),["8268b3","9973bc","b58fd2","d6addf"][ring],.57,6)
				bud.rotation.y=ring*.69
	elif species=="bluebell":
		blossom.rotation=Vector3.ZERO
		for i in 3:
			var twig:=group(blossom,Vector3(0,i*.045-.015,0))
			twig.rotation.y=TAU*i/3+.35
			var neck:=round_shape(twig,Vector3(.054,.024,0),Vector3(.022,.126,.022),"5c815c",.8,6)
			neck.rotation.z=-1.12
			round_shape(twig,Vector3(.117,-.018,0),Vector3(.119,.117,.119),["577fc6","7c93de","608dd6"][i],.48,7)
			for lobe in 5:
				var angle:=TAU*lobe/5
				pebble(twig,Vector3(.117+sin(angle)*.046,-.078,cos(angle)*.046),Vector3(.05,.043,.05),"a6bdee")
	elif species=="tulip":
		for i in 6:
			var angle:=i*TAU/6
			var petal:=pebble(blossom,Vector3(sin(angle)*.072,.04,cos(angle)*.072),Vector3(.113,.17,.106),["e6746c","f58d7e","de706f"][i%3])
			petal.rotation=Vector3(.27,angle,0)
		round_shape(blossom,Vector3(0,.023,0),Vector3(.087,.11,.087),"f6bd79",.7,8)
	elif species=="sunflower":
		blossom.rotation.x=.94
		for i in 13:
			var angle:=i*TAU/13
			var petal:=pebble(blossom,Vector3(sin(angle)*.126,0,cos(angle)*.126),Vector3(.071,.046,.16),["f1ab38","fac24e"][i%2])
			petal.rotation.y=angle
		round_shape(blossom,Vector3(0,.038,0),Vector3(.182,.064,.182),"795333",.86,12)
		for i in 6:
			var a:=TAU*i/6
			pebble(blossom,Vector3(cos(a)*.05,.074,sin(a)*.05),Vector3(.023,.012,.023),"a47a43")
	elif species=="pansy":
		for i in 5:
			var angle:=i*TAU/5
			var petal:=pebble(blossom,Vector3(sin(angle)*.099,.018,cos(angle)*.099),Vector3(.18,.064,.18),["75559d","a080cb","c09fdf","c09fdf","a080cb"][i])
			petal.rotation.y=angle
			pebble(blossom,Vector3(sin(angle)*.06,.054,cos(angle)*.06),Vector3(.07,.015,.07),"634989")
		round_shape(blossom,Vector3(0,.061,0),Vector3(.064,.028,.064),"f5c866",1,10)
	else:
		for i in 11:
			var angle:=i*TAU/11
			var petal:=pebble(blossom,Vector3(sin(angle)*.107,.014,cos(angle)*.107),Vector3(.095,.055,.163),"fff4d9")
			petal.rotation.y=angle
		round_shape(blossom,Vector3(0,.041,0),Vector3(.143,.062,.143),"efb746",1,12)
	bake(plant,key)
	return plant

func pine(p:Node3D, cell:Vector2i) -> Node3D:
	var g:=group(p,Vector3(cell.x,0,cell.y))
	g.rotation.y=(cell.x*7+cell.y*3)*.19
	if use_baked(g,"pine"): return g
	round_shape(g,Vector3(0,.17,0),Vector3(.14,.34,.14),"826956",.78,7)
	round_shape(g,Vector3(0,.47,0),Vector3(.77,.62,.77),"397e70",0,7)
	round_shape(g,Vector3(0,.73,0),Vector3(.60,.54,.60),"4a9380",0,7)
	round_shape(g,Vector3(0,.94,0),Vector3(.41,.47,.41),"65a78d",0,7)

	bake(g,"pine")
	return g

func gardener(p:Node3D, starter:bool, appearance: String = "neutral") -> Node3D:
	var g:=group(p)
	var key:="worker/%s/%s" % [starter,appearance]
	if use_baked(g,key): return g
	for x: float in [-.068,.068]:
		box(g,Vector3(x,.073,.018),Vector3(.085,.14,.109),"785744")
	var coat:="708b70" if starter else "8d76ac"
	if appearance=="feminine": coat="98607e" if starter else "a178aa"
	elif appearance=="masculine": coat="547f95" if starter else "74779e"
	round_shape(g,Vector3(0,.23,0),Vector3(.24,.22,.18),coat,.83,8)
	box(g,Vector3(0,.23,.093),Vector3(.14,.16,.021),"c58e58")
	for x: float in [-.143,.143]:
		var arm:=pebble(g,Vector3(x,.251,0),Vector3(.075,.16,.08),"c28f6a")
		arm.rotation.z=x*2
	pebble(g,Vector3(0,.426,0),Vector3(.21,.22,.19),"bd8866")
	if appearance=="feminine":
		for x:float in [-.09,.09]:
			pebble(g,Vector3(x,.39,-.052),Vector3(.085,.166,.094),"65473d")
		pebble(g,Vector3(0,.341,-.119),Vector3(.10,.145,.09),"705043")
	elif appearance=="masculine":
		pebble(g,Vector3(0,.364,.078),Vector3(.131,.058,.057),"785548")
	else:
		round_shape(g,Vector3(0,.49,-.006),Vector3(.225,.06,.195),"795f49",.93,8)
	round_shape(g,Vector3(0,.509,0),Vector3(.356,.037,.32),"dab276",.96,12)
	round_shape(g,Vector3(0,.547,0),Vector3(.203,.086,.195),"e1bd82",.85,12)
	round_shape(g,Vector3(0,.52,0),Vector3(.207,.027,.199),"997459",1,12)
	if appearance=="feminine":
		pebble(g,Vector3(.12,.535,.072),Vector3(.066,.043,.059),"eab7bd")
	bake(g,key)
	return g

func drop_marker(p:Node3D, cell:Vector2i, valid:bool) -> Node3D:
	var g:=group(p,Vector3(cell.x,.061,cell.y))
	var key:="drop_open" if valid else "drop_blocked"
	if use_baked(g,key): return g
	var ink:="56aa91" if valid else "c36666"
	for side:float in [-.42,.42]:
		box(g,Vector3(side,0,0),Vector3(.045,.016,.88),ink)
		box(g,Vector3(0,0,side),Vector3(.88,.016,.045),ink)
	if not valid:
		for angle:float in [-PI/4,PI/4]:
			var bar:=box(g,Vector3.ZERO,Vector3(.045,.022,.52),ink)
			bar.rotation.y=angle
	bake(g,key)
	return g

func scenery(p:Node3D) -> void:
	var water:=box(p,Vector3(0,-.46,0),Vector3(200,.16,200),"a2d8d4")
	var sea := ShaderMaterial.new()
	sea.shader = preload("res://scripts/water.gdshader")
	water.material_override = sea
	water.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for pos in [Vector3(-3.1,-.37,1.25),Vector3(3.1,-.37,-2.3),Vector3(.3,-.37,3.55)]:
		for i in 3:
			var pt:Vector3=pos+Vector3(i*.14,.014,i*.05)
			round_shape(p,pt,Vector3(.23-i*.04,.017,.21-i*.04),"84b59a",1,9)
		pebble(p,pos+Vector3(0,.048,0),Vector3(.065,.055,.065),"e1b2a6")
