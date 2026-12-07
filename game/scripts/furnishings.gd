extends RefCounted

const NAMES := {"bench":"Cedar bench","birdbath":"Songbird bath","lantern":"Amber lantern",
	"fountain":"Tiered fountain","coffee":"Coffee cart","lamp":"Garden lamp"}
const HEIGHTS := {"bench":0.53,"birdbath":0.66,"lantern":0.95,"fountain":0.86,"coffee":0.83,"lamp":1.1}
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
		"fountain":
			art.round_shape(root,Vector3(0,.015,0),Vector3(.76,.03,.76),"889da8",1,8)
			art.round_shape(root,Vector3(0,.085,0),Vector3(.7,.13,.7),"a3b5b5",1,8)
			art.round_shape(root,Vector3(0,.152,0),Vector3(.74,.03,.74),"e0d9c4",1,8)
			art.round_shape(root,Vector3(0,.168,0),Vector3(.6,.012,.6),"62c0c7",1,8)
			art.round_shape(root,Vector3(0,.3,0),Vector3(.12,.26,.12),"b7c4be",.75,8)
			art.round_shape(root,Vector3(0,.46,0),Vector3(.18,.07,.18),"99b1b7",2.1)
			art.round_shape(root,Vector3(0,.5,0),Vector3(.4,.022,.4),"e0d9c4")
			art.round_shape(root,Vector3(0,.513,0),Vector3(.34,.01,.34),"62c0c7")
			art.round_shape(root,Vector3(0,.57,0),Vector3(.065,.12,.065),"b7c4be",.8,8)
			art.round_shape(root,Vector3(0,.645,0),Vector3(.09,.045,.09),"99b1b7",2.2)
			art.round_shape(root,Vector3(0,.668,0),Vector3(.18,.01,.18),"62c0c7")
			# A small jet bubbles up from the top bowl.
			art.pebble(root,Vector3(0,.71,0),Vector3(.065,.1,.065),"a8e2e4")
			art.pebble(root,Vector3(0,.765,0),Vector3(.045,.05,.045),"d6f3f3")
		"coffee":
			# Wheels sit on the long sides; a stand and push handle hold up the back end.
			for z:float in [-.165,.165]:
				var wheel:MeshInstance3D=art.round_shape(root,Vector3(.1,.12,z),Vector3(.24,.035,.24),"5a5f63",1,10)
				wheel.rotation.x=PI/2
				var hub:MeshInstance3D=art.round_shape(root,Vector3(.1,.12,z*1.12),Vector3(.07,.03,.07),"e3cfa4",1,8)
				hub.rotation.x=PI/2
				art.box(root,Vector3(-.31,.3,z*.6),Vector3(.12,.022,.022),"5a5f63")
			art.box(root,Vector3(-.37,.3,0),Vector3(.026,.026,.24),"c08a5f")
			art.box(root,Vector3(-.2,.06,0),Vector3(.04,.12,.22),"5a5f63")
			art.box(root,Vector3(0,.22,0),Vector3(.52,.22,.3),"7ea5b8")
			art.box(root,Vector3(0,.22,.151),Vector3(.3,.1,.01),"f3e3c7")
			art.pebble(root,Vector3(0,.22,.157),Vector3(.045,.06,.012),"7a4f37")
			art.box(root,Vector3(0,.345,0),Vector3(.58,.03,.36),"c08a5f")
			# Four poles reach the awning, which slopes down toward the customer.
			for x:float in [-.25,.25]:
				for z:float in [-.15,.15]:
					var reach:=.33-.22*z
					art.box(root,Vector3(x,.36+reach/2,z),Vector3(.02,reach,.02),"5a5f63")
			var canopy:Node3D=art.group(root,Vector3(0,.7,0))
			canopy.rotation.x=.22
			for i in 5:
				art.box(canopy,Vector3(-.26+i*.13,0,0),Vector3(.13,.03,.46),"f3e3c7" if i%2 else "d9776f")
				art.box(canopy,Vector3(-.26+i*.13,-.04,.225),Vector3(.13,.06,.012),"d9776f" if i%2 else "f3e3c7")
			art.round_shape(root,Vector3(.17,.39,.1),Vector3(.055,.065,.055),"fbf1e1",1.2,8)
			art.round_shape(root,Vector3(.17,.42,.1),Vector3(.05,.005,.05),"6b4632",1,8)
			art.round_shape(root,Vector3(-.15,.41,.04),Vector3(.1,.1,.1),"aeb9bc",.85,8)
			art.pebble(root,Vector3(-.15,.465,.04),Vector3(.07,.035,.07),"5a5f63")
		"lamp":
			art.round_shape(root,Vector3(0,.03,0),Vector3(.2,.06,.2),"4f5f5e",.8,8)
			art.round_shape(root,Vector3(0,.12,0),Vector3(.09,.12,.09),"4f5f5e",.6,8)
			art.round_shape(root,Vector3(0,.45,0),Vector3(.045,.66,.045),"4f5f5e",.8,8)
			art.round_shape(root,Vector3(0,.775,0),Vector3(.13,.03,.13),"4f5f5e",1,8)
			# The unlit globe reads as lit glass without a real light.
			art.pebble(root,Vector3(0,.86,0),Vector3(.19,.2,.19),art.unlit("ffe9a6"))
			art.round_shape(root,Vector3(0,.97,0),Vector3(.15,.045,.15),"4f5f5e",.4,8)
			art.pebble(root,Vector3(0,1.01,0),Vector3(.035,.045,.035),"4f5f5e")
	art.bake(root,key)
	return root
