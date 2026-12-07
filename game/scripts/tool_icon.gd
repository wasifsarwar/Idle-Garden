extends Control

var tool: String

func _ready() -> void:
	mouse_filter=Control.MOUSE_FILTER_IGNORE
	custom_minimum_size=Vector2(21,21)

func face(points:Array, tint:String) -> void:
	draw_colored_polygon(PackedVector2Array(points),Color(tint))

func _draw() -> void:
	draw_set_transform(size*.5)
	match tool:
		"move","Edit":
			var ink:=Color("#535779")
			for direction:Vector2 in [Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN]:
				var side:=direction.orthogonal()
				draw_line(Vector2.ZERO,direction*7,ink,2,true)
				face([direction*10,direction*5+side*3,direction*5-side*3],"535779")
		"land","path","Ground","Grass colors","Paving finishes","grass_rose","grass_sage","grass_lavender","grass_honey","grass_lagoon","grass_russet","path_brick","path_slate","path_sandstone","path_seaglass":
			face([Vector2(-11,0),Vector2(0,5),Vector2(10,0),Vector2(10,4),Vector2(0,9),Vector2(-11,4)],"8e819b")
			var tiles:={"land":"82af9d","Ground":"82af9d","Grass colors":"82af9d","grass_rose":"d69faa",
				"grass_sage":"9ab590","grass_lavender":"b9a2cd","grass_honey":"d2aa65","grass_lagoon":"5d9f92",
				"grass_russet":"bf7f61","path_brick":"c99281","path_slate":"889aa5","path_sandstone":"d6b488","path_seaglass":"82b5ae"}
			face([Vector2(-11,-1),Vector2(0,-7),Vector2(11,-1),Vector2(0,5)],tiles.get(tool,"c4b7cc"))
			if tool in ["path","Paving finishes"] or tool.begins_with("path_"):
				draw_line(Vector2(-5,-4),Vector2(6,2),Color("#8e819b"),1.5,true)
				draw_line(Vector2(-5,2),Vector2(6,-4),Color("#8e819b"),1.5,true)
		"Seed packets":
			face([Vector2(-8,-10),Vector2(7,-9),Vector2(9,9),Vector2(-6,10)],"e1b98a")
			face([Vector2(-8,-10),Vector2(7,-9),Vector2(1,-4)],"b08360")
			draw_line(Vector2(0,7),Vector2(0,-1),Color("#568065"),1.7,true)
			draw_circle(Vector2(-2,-1),2.7,Color("#c57274"),true,-1,true)
			draw_circle(Vector2(2,-2),2.6,Color("#d68a84"),true,-1,true)
		"poppy":
			draw_line(Vector2(0,9),Vector2(1,-2),Color("#517852"),2.1,true)
			face([Vector2(-9,-7),Vector2(-3,-7),Vector2(1,-4),Vector2(8,-8),Vector2(8,-3),Vector2(4,2),Vector2(-2,3),Vector2(-7,0)],"e98733")
			draw_circle(Vector2(0,-2),2.6,Color("#ffc65a"),true,-1,true)
		"lavender":
			for i in range(-1,2):
				var tip:=Vector2(i*6,-9+absi(i)*3)
				draw_line(Vector2(0,9),tip,Color("#537d68"),1.5,true)
				for ring in 3:
					var pos:=tip.lerp(Vector2(0,9),ring*.13)
					draw_circle(pos,1.7+ring*.24,Color("#8361ad") if ring>0 else Color("#bc91ce"),true,-1,true)
		"bluebell":
			draw_line(Vector2(-4,9),Vector2(0,-8),Color("#527968"),2,true)
			for i in 3:
				var dx:=-3 if i%2==1 else 3
				var crown:=Vector2(dx,-8+i*4)
				draw_line(Vector2(0,crown.y-1),crown,Color("#668764"),1.8,true)
				face([crown+Vector2(-1,0),crown+Vector2(2,0),crown+Vector2(4,5),crown+Vector2(1,4),crown+Vector2(-3,5)],"748ed5")
		"pot","pansy","tulip","sunflower","Flowers":
			if tool=="tulip":
				draw_line(Vector2(0,-2),Vector2(0,9),Color("#547754"),2.5,true)
				face([Vector2(-7,-8),Vector2(-2,-5),Vector2(0,-9),Vector2(3,-5),Vector2(7,-8),Vector2(5,-1),Vector2(0,3),Vector2(-5,-1)],"d38588")
				return
			var count:=8 if tool in ["pot","Flowers","sunflower"] else 5
			for i in count:
				var petal:=Vector2.UP.rotated(i*TAU/count)*5
				draw_circle(petal,4.4,Color("#9a753f") if tool=="sunflower" else (Color("#b0a6b7") if tool=="pot" else Color("#6b548b")),true,-1,true)
				draw_circle(petal,3.5,Color("#efbb52") if tool=="sunflower" else (Color("#fff7e8") if tool=="pot" else Color("#b28fca")),true,-1,true)
			draw_circle(Vector2.ZERO,3.2,Color("#885a39") if tool=="sunflower" else Color("#dda544"),true,-1,true)
		"cottage","Buildings":
			draw_rect(Rect2(-7,-1,14,10),Color("#7a9dab"))
			face([Vector2(-10,0),Vector2(0,-9),Vector2(10,0)],"d49976")
			draw_rect(Rect2(-2,3,4,6),Color("#546978"))
		"bench","Decor":
			var slat:=Color("#be8055")
			draw_rect(Rect2(-9,-6,18,4),slat)
			face([Vector2(-8,-1),Vector2(7,-1),Vector2(10,3),Vector2(-10,3)],"d99d6b")
			draw_line(Vector2(-7,3),Vector2(-7,8),Color("#526361"),2.5)
			draw_line(Vector2(7,3),Vector2(7,8),Color("#526361"),2.5)
		"birdbath":
			draw_rect(Rect2(-2,0,4,8),Color("#8da6ae"))
			face([Vector2(-9,-4),Vector2(9,-4),Vector2(5,0),Vector2(-4,0)],"9eb8be")
			draw_line(Vector2(-8,-4),Vector2(8,-4),Color("#6fbdc2"),2.5,true)
			draw_circle(Vector2(-4,-6),2.8,Color("#cb825a"))
			draw_line(Vector2(-5,8),Vector2(5,8),Color("#8da6ae"),2.5,true)
		"lantern":
			draw_rect(Rect2(-1,1,2,8),Color("#4d6465"))
			draw_rect(Rect2(-5,-6,10,8),Color("#ffcc6c"))
			draw_rect(Rect2(-5,-6,10,8),Color("#536b69"),false,1.5)
			face([Vector2(-7,-6),Vector2(0,-11),Vector2(7,-6)],"536b69")
		"pine":
			draw_rect(Rect2(-2,4,4,6),Color("#886d61"))
			face([Vector2(0,-6),Vector2(9,5),Vector2(-9,5)],"478779")
			face([Vector2(0,-11),Vector2(6,0),Vector2(-6,0)],"72a792")

		"inspect":
			draw_arc(Vector2(-2,-2),6,0,TAU,24,Color("#65597c"),2,true)
			draw_line(Vector2(3,3),Vector2(9,9),Color("#65597c"),3,true)
		"postcard":
			draw_rect(Rect2(-10,-7,20,14),Color("#f6e7c5"))
			draw_rect(Rect2(-10,-7,20,14),Color("#8c7761"),false,1.4)
			draw_circle(Vector2(5,-3),1.8,Color("#d39b52"))
			face([Vector2(-8,4),Vector2(-3,-2),Vector2(0,1),Vector2(2,0),Vector2(7,4)],"739988")
		"remove":
			draw_rect(Rect2(-5,-4,10,12),Color("#ac808b"))
			draw_line(Vector2(-8,-6),Vector2(8,-6),Color("#6e5872"),2.5,true)
			draw_line(Vector2(-3,-8),Vector2(3,-8),Color("#6e5872"),2,true)
		"avatar":
			draw_circle(Vector2(0,0),6,Color("#c99475"),true,-1,true)
			draw_rect(Rect2(-8,-6,16,3),Color("#b58b61"))
			draw_rect(Rect2(-5,-10,10,5),Color("#d5b482"))
			draw_rect(Rect2(-5,6,10,4),Color("#77977c"))
