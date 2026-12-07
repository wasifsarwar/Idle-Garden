extends RefCounted

var palette := {}
var shapes := {}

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

func tile(p: Node3D, cell: Vector2i, kind: String) -> void:
	var g:=group(p,Vector3(cell.x,0,cell.y))
	var shade := box(g,Vector3(.12,-.374,.13),Vector3(.996,.006,.996),"74b5c3")
	shade.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shade.material_override=mat("74b5c3")
	mat("74b5c3").shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	var noise_i := absi(cell.x*37+cell.y*17)
	box(g,Vector3(0,-0.20,0),Vector3(0.997,0.28,0.997),["997d95","92768f","a1849c"][noise_i%3])
	box(g,Vector3(0,-0.087,0),Vector3(1.0,0.095,1.0),"c2a9ba")
	box(g,Vector3(0,-0.026,0),Vector3(1.0,0.057,1.0),["88b394","94bda1","a0c4a9"][noise_i%3])
	if kind=="path":
		box(g,Vector3(0,0.009,0),Vector3(0.99,0.021,0.99),"a396ac")
		for row in 4:
			var edges := [-0.48,-0.15,0.16,0.48] if row%2==0 else [-0.48,-0.31,0.01,0.31,0.48]
			for i in range(edges.size()-1):
				var lx: float=edges[i]
				var rx: float=edges[i+1]
				box(g,Vector3((lx+rx)/2,0.032,-0.366+row*0.243),Vector3(rx-lx-0.013,0.035,0.226),["dccdd8","d4c7d4","cbbccd"][(i+row+noise_i)%3])
	elif kind=="grass":
		for i in 3:
			var x:float=[-0.37,0.32,0.36][i]
			var z:float=[0.34,-0.33,0.30][(i+noise_i)%3]
			var blade:=round_shape(g,Vector3(x,0.045,z),Vector3(0.034,0.09,0.032),"78955e",0,3)
			blade.rotation.z=0.17
			if i==0:
				pebble(g,Vector3(x+0.02,0.019,z-0.08),Vector3(.059,.034,.048),"d6d8a5")

func cottage(p: Node3D, cell:Vector2i, starter:bool) -> void:
	var g:=group(p,Vector3(cell.x,0,cell.y))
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

func window(g:Node3D,at:Vector3) -> void:
	box(g,at,Vector3(.174,.22,.031),"faf0ce")
	box(g,at+Vector3(0,0,.02),Vector3(.131,.165,.014),"668f8b")
	box(g,at+Vector3(0,0,.033),Vector3(.018,.172,.012),"f9e4bd")
	box(g,at+Vector3(0,0,.033),Vector3(.138,.016,.012),"f9e4bd")
	box(g,at+Vector3(0,-.118,.02),Vector3(.20,.034,.08),"9c7857")

func planter(p:Node3D,cell:Vector2i, purple:bool) -> Node3D:
	var g:=group(p,Vector3(cell.x,0,cell.y))
	round_shape(g,Vector3(0,.155,0),Vector3(.35,.29,.35),"be795c",1.34,12)
	round_shape(g,Vector3(0,.296,0),Vector3(.49,.095,.49),"dd9a72",1.02,12)
	round_shape(g,Vector3(0,.346,0),Vector3(.407,.016,.407),"69513f",1,12)
	var plant:=group(g,Vector3(0,.35,0))
	round_shape(plant,Vector3(0,.17,0),Vector3(.042,.34,.042),"578554",.85,7)
	for i in [-1,1]:
		var leaf:=pebble(plant,Vector3(i*.075,.12+(i+1)*.02,0),Vector3(.17,.065,.09),"648e59")
		leaf.rotation.z=i*.44
	var blossom:=group(plant,Vector3(0,.34,0))
	blossom.rotation.x=.42
	if purple:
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
	return plant

func pine(p:Node3D, cell:Vector2i) -> void:
	var g:=group(p,Vector3(cell.x,0,cell.y))
	g.rotation.y=(cell.x*7+cell.y*3)*.19
	round_shape(g,Vector3(0,.17,0),Vector3(.14,.34,.14),"826956",.78,7)
	round_shape(g,Vector3(0,.47,0),Vector3(.77,.62,.77),"397e70",0,7)
	round_shape(g,Vector3(0,.73,0),Vector3(.60,.54,.60),"4a9380",0,7)
	round_shape(g,Vector3(0,.94,0),Vector3(.41,.47,.41),"65a78d",0,7)

func gardener(p:Node3D, starter:bool) -> Node3D:
	var g:=group(p)
	for x: float in [-.068,.068]:
		box(g,Vector3(x,.073,.018),Vector3(.085,.14,.109),"785744")
	round_shape(g,Vector3(0,.23,0),Vector3(.24,.22,.18),"708b70" if starter else "8d76ac",.83,8)
	box(g,Vector3(0,.23,.093),Vector3(.14,.16,.021),"c58e58")
	for x: float in [-.143,.143]:
		var arm:=pebble(g,Vector3(x,.251,0),Vector3(.075,.16,.08),"c28f6a")
		arm.rotation.z=x*2
	pebble(g,Vector3(0,.426,0),Vector3(.21,.22,.19),"bd8866")
	round_shape(g,Vector3(0,.509,0),Vector3(.356,.037,.32),"dab276",.96,12)
	round_shape(g,Vector3(0,.547,0),Vector3(.203,.086,.195),"e1bd82",.85,12)
	round_shape(g,Vector3(0,.52,0),Vector3(.207,.027,.199),"997459",1,12)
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
