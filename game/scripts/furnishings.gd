extends RefCounted

const NAMES := {"bench":"Cedar bench","birdbath":"Songbird bath","lantern":"Amber lantern",
	"fountain":"Tiered fountain","coffee":"Coffee cart","lamp":"Garden lamp"}
const HEIGHTS := {"bench":0.53,"birdbath":0.66,"lantern":0.95,"fountain":0.8,"coffee":0.9,"lamp":1.05}
# Working decorations act on their four neighboring tiles, and each effect applies once per tile.
const EFFECTS := {
	"fountain":"Neighboring flowers regrow 1s faster, up to their fully upgraded speed.",
	"coffee":"A gardener who stops beside it walks faster for 30 seconds.",
	"lamp":"Neighboring flowers bloom larger and pay one level more per harvest."
}

static func model(art,parent:Node3D,cell:Vector2i,kind:String,turns:int=0) -> Node3D:
	var root:Node3D=art.group(parent, Vector3(cell.x,0.065,cell.y))
	root.rotation.y=turns*PI/2.0
	var key:="decor_"+kind
	if art.use_baked(root,key): return root
	match kind:
		"bench":
			for x:float in [-.28,.28]:
				for z:float in [-.13,.13]:
					art.box(root,Vector3(x,.115,z),Vector3(.055,.23,.06),"536362")
				art.box(root,Vector3(x,.31,-.14),Vector3(.05,.30,.055),"536362")
			for i in 3:
				art.box(root,Vector3(0,.235,-.12+i*.12),Vector3(.82,.05,.103),"ca8859" if i%2==0 else "df9f68")
			for i in 2:
				art.box(root,Vector3(0,.34+i*.101,-.156),Vector3(.83,.083,.045),"bd774e" if i==0 else "daa16d")
		"birdbath":
			art.round_shape(root,Vector3(0,.035,0),Vector3(.46,.07,.46),"889da8",.82)
			art.round_shape(root,Vector3(0,.19,0),Vector3(.18,.26,.18),"b7c4be",.72)
			art.round_shape(root,Vector3(0,.365,0),Vector3(.29,.12,.29),"99b1b7",2.05)
			art.round_shape(root,Vector3(0,.438,0),Vector3(.59,.035,.59),"e0d9c4")
			art.round_shape(root,Vector3(0,.459,0),Vector3(.51,.014,.51),"62c0c7")
			# A small terracotta songbird marks the rim.
			art.pebble(root,Vector3(-.18,.515,-.07),Vector3(.135,.095,.10),"d68059")
			art.pebble(root,Vector3(-.13,.557,-.07),Vector3(.084,.086,.08),"e49c70")
			art.pebble(root,Vector3(-.21,.535,-.025),Vector3(.088,.047,.025),"a75e51")
			art.box(root,Vector3(-.079,.557,-.07),Vector3(.034,.025,.026),"805b49")
		"lantern":
			art.round_shape(root,Vector3(0,.045,0),Vector3(.29,.09,.29),"787d80",.74,8)
			art.box(root,Vector3(0,.31,0),Vector3(.07,.46,.07),"485f61")
			art.round_shape(root,Vector3(0,.54,0),Vector3(.27,.06,.27),"536b69",1.08,4)
			art.box(root,Vector3(0,.65,0),Vector3(.195,.215,.195),"ffd881")
			for x:float in [-.108,.108]:
				for z:float in [-.108,.108]:
					art.box(root,Vector3(x,.655,z),Vector3(.024,.245,.024),"536b69")
			art.round_shape(root,Vector3(0,.82,0),Vector3(.40,.13,.40),"5c7270",.17,4)
			art.pebble(root,Vector3(0,.91,0),Vector3(.073,.09,.073),"d4a858")
		_:
			# Placeholder silhouettes for the working decorations until their art lands.
			art.box(root,Vector3(0,HEIGHTS[kind]/2,0),Vector3(.5,HEIGHTS[kind],.5),"9fb7c2")
	art.bake(root,key)
	return root
