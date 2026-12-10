extends SceneTree

# Every string in the game scripts must draw in the shipped UI font. The web build
# has no system fonts, so a missing glyph shows as a box instead of the character.
const SCRIPTS:="res://scripts"
var failures:=0

func check(ok:bool,detail:String) -> void:
	if not ok:
		push_error(detail)
		failures+=1

func _initialize() -> void:
	call_deferred("run")

static func _identifier(ch:String) -> bool:
	return ch=="_" or ch.is_valid_identifier() or ch.is_valid_int()

# Returns [line, text] for each string literal as the game sees it at runtime.
# Comments are skipped, escapes are decoded and raw strings keep their backslashes.
static func literals(source:String) -> Array:
	var found:=[]
	var n:=source.length()
	var i:=0
	var line:=1
	while i<n:
		var ch:=source[i]
		if ch=="\n":
			line+=1
			i+=1
		elif ch=="#":
			while i<n and source[i]!="\n": i+=1
		elif ch=="\"" or ch=="'":
			var raw:=i>0 and source[i-1]=="r" and (i<2 or not _identifier(source[i-2]))
			var fence:=ch.repeat(3) if source.substr(i,3)==ch.repeat(3) else ch
			var start:=line
			var text:=""
			i+=fence.length()
			while i<n and source.substr(i,fence.length())!=fence:
				var part:=source[i]
				if part=="\\" and i+1<n:
					var code:=source[i+1]
					if code=="\n": line+=1
					if raw:
						text+=part+code
						i+=2
						continue
					if code=="u" or code=="U":
						var width:=4 if code=="u" else 6
						var value:=source.substr(i+2,width).hex_to_int()
						i+=2+width
						# A high and low surrogate pair spells one character.
						if value>=0xD800 and value<0xDC00 and source.substr(i,2)=="\\u":
							var low:=source.substr(i+2,4).hex_to_int()
							if low>=0xDC00 and low<0xE000:
								value=0x10000+((value-0xD800)<<10)+(low-0xDC00)
								i+=6
						text+=char(value)
						continue
					match code:
						"n": text+="\n"
						"t": text+="\t"
						"r": text+="\r"
						"a","b","f","v","\n": pass
						_: text+=code
					i+=2
					continue
				if part=="\n": line+=1
				text+=part
				i+=1
			i+=fence.length()
			found.append([start,text])
		else:
			i+=1
	return found

# Lists each character the font cannot draw as "file:line U+XXXX 'c'".
static func missing(font:Font,file:String,source:String) -> Array[String]:
	var gaps:Array[String]=[]
	for literal:Array in literals(source):
		var text:String=literal[1]
		for index in text.length():
			var code:=text.unicode_at(index)
			if code<0x20 or code==0x7F or font.has_char(code): continue
			gaps.append("%s:%d U+%04X '%s'" % [file,literal[0],code,char(code)])
	return gaps

func run() -> void:
	check(str(ProjectSettings.get_setting("gui/theme/custom","")).is_empty() and
		str(ProjectSettings.get_setting("gui/theme/custom_font","")).is_empty(),
		"The project theme sets its own font. Check strings against that font instead of the engine fallback.")
	var font:=ThemeDB.fallback_font
	var face:=font.get_font_name()

	# The scanner must ignore comments and read every quoting style the scripts can use.
	var sample:="# Edit %s Move \"not a string\"\n" % char(0x2192)
	sample+=r'''var a := "Edit \u2192 Move" + 'it\'s' + r"C:\path" + """two
lines""" + &"key"
var b := "\uD83C\uDF3C"
'''
	check(literals(sample)==[[2,"Edit "+char(0x2192)+" Move"],[2,"it's"],[2,"C:\\path"],[2,"two\nlines"],[3,"key"],[4,char(0x1F33C)]],
		"The scanner reads escaped, raw, triple-quoted and StringName literals and skips comments")
	check(missing(font,"sample.gd",sample)==["sample.gd:2 U+2192 '%s'" % char(0x2192),"sample.gd:4 U+1F33C '%s'" % char(0x1F33C)],
		"An arrow or flower in a string is reported with its file, line and code point, but not in a comment")

	var scanned:Array[String]=[]
	var strings:=0
	for file:String in DirAccess.get_files_at(SCRIPTS):
		if not file.ends_with(".gd"): continue
		var source:=FileAccess.get_file_as_string(SCRIPTS.path_join(file))
		scanned.append(file)
		strings+=literals(source).size()
		for gap:String in missing(font,file,source):
			check(false,"%s is missing from %s and draws as a box" % [gap,face])
	for file in ["hud.gd","island.gd","garden_catalog.gd","postcard.gd"]:
		check(file in scanned,"The player-facing text in %s was scanned" % file)
	if not failures: print("Glyphs passed: %d strings in %d scripts draw in %s." % [strings,scanned.size(),face])
	quit(1 if failures else 0)
