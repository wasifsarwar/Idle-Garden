extends RefCounted

const MeshParts=preload("res://scripts/mesh_parts.gd")

static func build(art:MeshParts,blossom:Node3D,species:String) -> void:
	match species:
		"poppy": poppy(art,blossom)
		"lavender": lavender(art,blossom)
		"bluebell": bluebell(art,blossom)
		"tulip": tulip(art,blossom)
		"sunflower": sunflower(art,blossom)
		"pansy": pansy(art,blossom)
		_: daisy(art,blossom)

static func poppy(art:MeshParts,blossom:Node3D) -> void:
	# Four broad petals overlap into a flared California poppy cup.
	for i in 4:
		var angle:=TAU*i/4+.36
		var petal:=art.pebble(blossom,Vector3(sin(angle)*.076,.037,cos(angle)*.076),Vector3(.195,.052,.185),["ff912c","ffad3c"][i%2])
		petal.rotation=Vector3(-.65,angle,0)
	art.round_shape(blossom,Vector3(0,.056,0),Vector3(.084,.053,.084),"ec9028",.8,8)
	for i in 5:
		var angle:=TAU*i/5
		art.pebble(blossom,Vector3(sin(angle)*.044,.082,cos(angle)*.044),Vector3(.025,.035,.025),"ffd352")

static func lavender(art:MeshParts,blossom:Node3D) -> void:
	# Three narrow, staggered spikes read differently from a single round bloom.
	blossom.rotation=Vector3.ZERO
	for i in range(-1,2):
		var sprig:=art.group(blossom,Vector3(i*.024,-.17,0))
		sprig.rotation.z=-i*.47
		var height:=.36 if i==0 else .28
		art.round_shape(sprig,Vector3(0,height*.5,0),Vector3(.022,height,.022),"57786b",.65,6)
		for ring in 4:
			var radius:=.091-ring*.013
			var bud:=art.round_shape(sprig,Vector3(0,height-.12+ring*.048,0),Vector3(radius,.065,radius),["8268b3","9973bc","b58fd2","d6addf"][ring],.57,6)
			bud.rotation.y=ring*.69

static func bluebell(art:MeshParts,blossom:Node3D) -> void:
	blossom.rotation=Vector3.ZERO
	for i in 3:
		var twig:=art.group(blossom,Vector3(0,i*.045-.015,0))
		twig.rotation.y=TAU*i/3+.35
		var neck:=art.round_shape(twig,Vector3(.054,.024,0),Vector3(.022,.126,.022),"5c815c",.8,6)
		neck.rotation.z=-1.12
		art.round_shape(twig,Vector3(.117,-.018,0),Vector3(.119,.117,.119),["577fc6","7c93de","608dd6"][i],.48,7)
		for lobe in 5:
			var angle:=TAU*lobe/5
			art.pebble(twig,Vector3(.117+sin(angle)*.046,-.078,cos(angle)*.046),Vector3(.05,.043,.05),"a6bdee")

static func tulip(art:MeshParts,blossom:Node3D) -> void:
	for i in 6:
		var angle:=i*TAU/6
		var petal:=art.pebble(blossom,Vector3(sin(angle)*.072,.04,cos(angle)*.072),Vector3(.113,.17,.106),["e6746c","f58d7e","de706f"][i%3])
		petal.rotation=Vector3(.27,angle,0)
	art.round_shape(blossom,Vector3(0,.023,0),Vector3(.087,.11,.087),"f6bd79",.7,8)

static func sunflower(art:MeshParts,blossom:Node3D) -> void:
	blossom.rotation.x=.94
	for i in 13:
		var angle:=i*TAU/13
		var petal:=art.pebble(blossom,Vector3(sin(angle)*.126,0,cos(angle)*.126),Vector3(.071,.046,.16),["f1ab38","fac24e"][i%2])
		petal.rotation.y=angle
	art.round_shape(blossom,Vector3(0,.038,0),Vector3(.182,.064,.182),"795333",.86,12)
	for i in 6:
		var a:=TAU*i/6
		art.pebble(blossom,Vector3(cos(a)*.05,.074,sin(a)*.05),Vector3(.023,.012,.023),"a47a43")

static func pansy(art:MeshParts,blossom:Node3D) -> void:
	for i in 5:
		var angle:=i*TAU/5
		var petal:=art.pebble(blossom,Vector3(sin(angle)*.099,.018,cos(angle)*.099),Vector3(.18,.064,.18),["75559d","a080cb","c09fdf","c09fdf","a080cb"][i])
		petal.rotation.y=angle
		art.pebble(blossom,Vector3(sin(angle)*.06,.054,cos(angle)*.06),Vector3(.07,.015,.07),"634989")
	art.round_shape(blossom,Vector3(0,.061,0),Vector3(.064,.028,.064),"f5c866",1,10)

static func daisy(art:MeshParts,blossom:Node3D) -> void:
	for i in 11:
		var angle:=i*TAU/11
		var petal:=art.pebble(blossom,Vector3(sin(angle)*.107,.014,cos(angle)*.107),Vector3(.095,.055,.163),"fff4d9")
		petal.rotation.y=angle
	art.round_shape(blossom,Vector3(0,.041,0),Vector3(.143,.062,.143),"efb746",1,12)
