extends RefCounted

var palette := {}
var shapes := {}
var baked: Dictionary[String, ArrayMesh] = {}
var colored := StandardMaterial3D.new()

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
	var vertices:=PackedVector3Array()
	var normals:=PackedVector3Array()
	var indices:=PackedInt32Array()
	var colors:=PackedColorArray()
	# A cottage, flower or tile typically repeats the same box and cylinder meshes.
	# Read each primitive once for this bake, before the temporary nodes are discarded.
	var sources:Dictionary[Mesh,Array]={}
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
		if not sources.has(part.mesh):
			sources[part.mesh]=part.mesh.surface_get_arrays(0)
		var arrays:Array=sources[part.mesh]
		var positions:PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
		var local_normals:PackedVector3Array=arrays[Mesh.ARRAY_NORMAL]
		var local_indices:PackedInt32Array=arrays[Mesh.ARRAY_INDEX]
		var offset:=vertices.size()
		vertices.append_array(transform*positions)
		var normal_basis:=transform.basis.inverse().transposed()
		var color:Color=(part.material_override as StandardMaterial3D).albedo_color
		for normal in local_normals:
			normals.append((normal_basis*normal).normalized())
			colors.append(color)
		for index in local_indices: indices.append(offset+index)
	for child in root.get_children(): child.free()
	var merged:Array=[]
	merged.resize(Mesh.ARRAY_MAX)
	merged[Mesh.ARRAY_VERTEX]=vertices
	merged[Mesh.ARRAY_NORMAL]=normals
	merged[Mesh.ARRAY_COLOR]=colors
	merged[Mesh.ARRAY_INDEX]=indices
	var mesh:=ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,merged)
	mesh.surface_set_material(0,colored)
	baked[key]=mesh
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
