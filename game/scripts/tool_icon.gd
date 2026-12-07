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
		"move":
			var ink:=Color("#535779")
			for direction:Vector2 in [Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN]:
				var side:=direction.orthogonal()
				draw_line(Vector2.ZERO,direction*7,ink,2,true)
				face([direction*10,direction*5+side*3,direction*5-side*3],"535779")
		"land","path":
			face([Vector2(-11,0),Vector2(0,5),Vector2(10,0),Vector2(10,4),Vector2(0,9),Vector2(-11,4)],"8e819b")
			face([Vector2(-11,-1),Vector2(0,-7),Vector2(11,-1),Vector2(0,5)],"82af9d" if tool=="land" else "c4b7cc")
			if tool=="path":
				draw_line(Vector2(-5,-4),Vector2(6,2),Color("#8e819b"),1.5,true)
				draw_line(Vector2(-5,2),Vector2(6,-4),Color("#8e819b"),1.5,true)
		"pot","pansy":
			var count:=7 if tool=="pot" else 5
			for i in count:
				var petal:=Vector2.UP.rotated(i*TAU/count)*5
				draw_circle(petal,4.4,Color("#b0a6b7") if tool=="pot" else Color("#6b548b"),true,-1,true)
				draw_circle(petal,3.5,Color("#fff7e8") if tool=="pot" else Color("#b28fca"),true,-1,true)
			draw_circle(Vector2.ZERO,3.2,Color("#dda544"),true,-1,true)
		"cottage":
			draw_rect(Rect2(-7,-1,14,10),Color("#7a9dab"))
			face([Vector2(-10,0),Vector2(0,-9),Vector2(10,0)],"d49976")
			draw_rect(Rect2(-2,3,4,6),Color("#546978"))
		"pine":
			draw_rect(Rect2(-2,4,4,6),Color("#886d61"))
			face([Vector2(0,-6),Vector2(9,5),Vector2(-9,5)],"478779")
			face([Vector2(0,-11),Vector2(6,0),Vector2(-6,0)],"72a792")
