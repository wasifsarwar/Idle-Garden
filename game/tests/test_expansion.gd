extends SceneTree

const Garden=preload("res://scripts/garden.gd")
var failures:=0

func check(condition:bool,message:String) -> void:
	if not condition:
		push_error(message)
		failures+=1

func _initialize() -> void:
	var game:=Garden.new()
	game.start(100)
	var data:Dictionary=JSON.parse_string(game.encode())
	data.version=4
	data.ground=[]
	data.pots=[]
	for x in range(-3,4):
		for z in range(-3,4):
			var cell:=Vector2i(x,z)
			var ground:="home" if cell==Garden.HOME else "grass"
			if cell==Vector2i(-1,0): ground="path"
			data.ground.append([x,z,ground])
			if ground=="grass": data.pots.append([x,z,200,"pansy"])
	data.cash=20000
	data.time=100
	data.harvests=2
	data.goal_ready=true
	data.goal_claimed=true
	check(game.decode(JSON.stringify(data)),"full V2 garden migrates")
	check(game.unlocked("tulip") and game.unlocked("sunflower"),"mature players receive retroactive unlocks")
	check(game.flows.harvest==0 and game.flows.idle==0 and game.cents==20000 and game.active_seconds==0 and game.away_windows==0,"legacy cash kept separate from verified flows")
	for cell:Vector2i in [Vector2i(-4,0),Vector2i(4,0),Vector2i(0,-4),Vector2i(0,4)]:
		check(game.buy("land",cell,100),"purchase beyond former boundary at "+str(cell))
		var cash:=game.cents
		check(not game.buy("land",cell,100) and game.cents==cash,"duplicate purchase costs nothing")
	var old_home:=game.home_cell
	var remote_home:=Vector2i(0,4)
	check(game.move_item(old_home,remote_home) and game.home_cell==remote_home,"relocate starter house")
	check(game.ground[old_home]=="grass" and game.walk_route().is_empty(),"undo old home footprint and wait without a sidewalk")
	check(not game.remove_item(remote_home,100),"starter house is protected")
	check(game.buy("tulip",Vector2i(4,0),100),"plant new species")
	check(game.upgrade_pot(Vector2i(4,0),100) and game.pot_level(Vector2i(4,0))==2,"upgrade one flower")
	var ready:int=game.pots[Vector2i(4,0)]
	check(game.move_pot(Vector2i(4,0),Vector2i(0,-4)) and game.pot_level(Vector2i(0,-4))==2,"moved pot keeps its upgrades")
	check(game.pots[Vector2i(0,-4)]==ready and game.pot_rate(Vector2i(0,-4))==10 and game.flower_value(Vector2i(0,-4))==1600,"moved pot keeps time, production and payout")
	check(game.buy("grass_rose",Vector2i(0,-4),100) and game.pot_level(Vector2i(0,-4))==2,"paint grass under upgraded flower")
	var rose_cash:=game.cents
	check(not game.buy("grass_rose",Vector2i(0,-4),100) and game.cents==rose_cash,"same finish never charges twice")
	check(game.buy("path_brick",Vector2i(-1,0),100) and not game.buy("grass_sage",Vector2i(-1,0),100),"paint sidewalks with paving finishes")
	check(game.set_avatar("feminine","they/them") and not game.set_avatar("unknown","she/her"),"independent appearance and pronouns")
	var copy:=Garden.new()
	check(copy.decode(game.encode()) and copy.encode()==game.encode(),"all edited state survives reopening")
	check(copy.home_cell==remote_home and copy.look=="feminine" and copy.pronouns=="they/them" and copy.finishes[Vector2i(0,-4)]=="grass_rose","relocated home and preview choices persisted")
	check(game.refund(Vector2i(0,-4))==1100 and game.remove_item(Vector2i(0,-4),100),"sell tulip for half planting cost")
	check(game.flows.sell==1100 and game.finishes.get(Vector2i(0,-4))=="grass_rose","selling plant keeps its painted tile")
	var land_cash:=game.cents
	check(game.refund(Vector2i(0,-4))==200 and game.remove_item(Vector2i(0,-4),100) and not game.ground.has(Vector2i(0,-4)),"sell the bare land for half its price")
	check(game.cents-land_cash==200 and game.flows.sell==1300 and not game.finishes.has(Vector2i(0,-4)),"every removal credits its quoted refund")
	check(game.flows.buy==4100 and game.flows.upgrade==1100,"record actual costs for cloud verification")
	var bad:Dictionary=JSON.parse_string(copy.encode())
	bad.upgrades.append([99,99,4])
	var before:=copy.encode()
	check(not copy.decode(JSON.stringify(bad)) and copy.encode()==before,"malformed upgrade cannot replace a good save")
	bad=JSON.parse_string(before)
	bad.flows.buy=-1
	check(not copy.decode(JSON.stringify(bad)) and copy.encode()==before,"reject invalid wallet counters")
	_legacy_versions()
	_progression()
	_wallet_edges()
	_routes()
	_full_map()
	print("Expansion checks: ",failures," failures")
	quit(1 if failures else 0)

func _legacy_versions() -> void:
	var data := {"version":1, "cash":12345, "harvests":9, "time":100,
		"ground":[[-1,-1,"home"],[-1,0,"path"],[0,0,"grass"],[1,0,"grass"]],
		"pots":[[0,0,107]], "goal_ready":true, "goal_claimed":true}
	var garden := Garden.new()
	for version in range(1, Garden.SaveCodec.VERSION + 1):
		data.version = version
		match version:
			2: data.pots[0].append("pansy")
			3: data.trees = [[1,0]]
			4: data.ground.append([2,0,"cottage"])
			5:
				data.merge({"xp":26, "catalog":0, "active_seconds":9, "away_windows":1,
					"flows":Garden.ZERO_FLOWS, "picks":Garden.ZERO_PICKS, "look":"feminine",
					"pronouns":"she/her", "finishes":[[0,0,"grass_rose"]], "upgrades":[[0,0,2]]})
			6:
				data.seeds = [[0,0,"poppy"]]
				data.visitors = 3
		check(garden.decode(JSON.stringify(data)), "read save format %d" % version)
		check(garden.cents==12345 and garden.harvested==9 and garden.pots[Vector2i.ZERO]==107,
			"preserve wallet and timer from format %d" % version)
		check(garden.xp==(26 if version>=5 else 9), "preserve or derive XP for format %d" % version)
		var normalized := garden.encode()
		check(garden.decode(normalized) and garden.encode()==normalized, "stable migrated format %d" % version)

func _progression() -> void:
	var g:=Garden.new()
	g.start(0)
	var here:=Garden.START_POT
	var stamp:=3
	check(not g.unlocked("tulip") and not g.unlocked("sunflower"),"late species start locked")
	check(g.harvest(here,stamp) and g.move_pot(here,Vector2i(1,1)) and g.collect_goal(),"starter harvest and path reward")
	here=Vector2i(1,1)
	check(g.buy("pot",Vector2i(0,1),stamp) and g.pansy_unlocked(),"buy a second daisy to unlock pansies")
	while g.xp<48:
		stamp+=7
		check(g.harvest(here,stamp),"normal harvest grants experience")
		if g.xp==12:
			check(g.garden_level()==3 and g.buy("tulip",Garden.START_POT,stamp),"open and afford a tulip at level three")
	check(g.garden_level()==5 and g.buy("sunflower",Vector2i(0,-1),stamp),"open and afford a sunflower at level five")
	var flower:=Vector2i(0,-1)
	var other:=Garden.START_POT
	check(g.upgrade_pot(flower,stamp) and g.pot_level(other)==1,"upgrading a pot leaves other pots at their own levels")
	var wallet_before:=g.cents
	var ready:int=g.pots[flower]
	g.harvest(flower,ready)
	check(g.picks.sunflower==2 and g.flows.harvest>=2800 and g.cents>=wallet_before+2800,"per-species counter reflects upgraded harvest")
	while g.pot_level(flower)<Garden.MAX_POT_LEVEL:
		var cost:=g.upgrade_price(flower)
		while g.cents<cost:
			ready+=g.bloom_time(flower)
			g.harvest(flower,ready)
		g.upgrade_pot(flower,ready)
	check(g.upgrade_price(flower)==-1 and not g.upgrade_pot(flower,ready),"pot stops at maximum level")

func _wallet_edges() -> void:
	var g:=Garden.new()
	g.start(100)
	check(g.settle(110)==0 and g.active_seconds==10 and g.away_windows==0,"short intervals count active play before first harvest")
	check(g.settle(121)==0 and g.active_seconds==10 and g.away_windows==1,"an eleven-second gap counts one possible absence")
	g.start(100)
	var here:=Garden.START_POT
	g.cents=Garden.MAX_MONEY-35
	check(g.harvest(here,103) and g.flows.harvest==35 and g.picks.daisy==1,"at the cash ceiling only actual harvest cents enter the ledger")
	check(g.buy("land",Vector2i(2,1),103) and g.cents==Garden.MAX_MONEY-400,"a partially credited harvest and later purchase can share a checkpoint")
	g.goal_ready=true
	g.cents=Garden.MAX_MONEY-1
	check(g.collect_goal() and g.flows.reward==1 and not g.collect_goal(),"capped claim records only the credit received, once")
	g.start(100)
	g.cents=800
	g.pots[here]=100
	check(g.upgrade_pot(here,100) and g.harvest(here,100),"an already-ripe upgraded pot can be picked at the same timestamp")
	check(g.flows.harvest==400 and g.picks.daisy==2 and g.flows.upgrade==400 and g.cents==800,"same-tick upgrade and harvest are reflected in actual wallet counters")
	var blooming:=Garden.new()
	blooming.start(100)
	blooming.cents=9000
	blooming.pots[here]=100
	blooming.pots[Vector2i(0,1)]=120
	for upgrade_level in 4:
		check(blooming.upgrade_pot(here,100),"ripe flower can take successive upgrades")
	check(blooming.harvest(here,100) and blooming.picks.daisy==5 and blooming.flows.harvest==1000,"a next-checkpoint bloom can legally be worth five weighted picks at the same timestamp")
	check(blooming.remove_item(here,100) and blooming.flows.sell==400,"selling the harvested upgraded pot does not reverse its earned payout")
	var late:=100+Garden.MAX_AWAY+7200
	check(g.settle(late)==Garden.MAX_AWAY*2 and g.settle(late)==0,"an uninterrupted ten-hour absence pays eight hours once")
	check(g.settle(late+2)==4 and g.flows.idle==(Garden.MAX_AWAY+2)*2 and g.active_seconds==2 and g.away_windows==1,"active progress immediately after an eight-hour capped absence is a separate settlement")
	check(g.settle(late)==0 and g.active_seconds==2 and g.away_windows==1,"a backward clock cannot count additional time")
	g.cents=1000
	check(g.buy("pot",Vector2i(0,1),late+2),"build a second pot before selling the upgraded one")
	var amount_before:=g.cents
	check(g.remove_item(here,late+2) and g.cents-amount_before==400 and g.flows.sell==400,"selling an upgraded daisy refunds half the original planting price")

func _routes() -> void:
	var g:=Garden.new()
	g.start(50)
	var start:=Vector2i.ZERO
	var far:=Vector2i(0,3)
	var near:=Vector2i(2,0)
	var island:=Vector2i(-2,0)
	g.ground={start:"path",Vector2i(1,0):"path",Vector2i(0,1):"path",Vector2i(0,2):"path",
		Vector2i(-2,1):"path",island:"grass",near:"grass",far:"grass",Vector2i(-1,-1):"home"}
	g.pots={far:50,island:50,near:50}
	var next:=g.closest_harvest(start,50)
	check(next.get("pot")==near and next.get("path")==[start,Vector2i(1,0)],"shortest reachable ripe flower chosen on branching sidewalk")
	check(g.closest_harvest(start,50,{near:true}).get("pot")==far,"another worker's target is reserved")
	check(g.harvest(near,50) and not g.harvest(near,50),"concurrent harvest can only credit a ripe flower once")
	check(g.closest_harvest(start,50).get("pot")==far,"target is reevaluated when player picks bloom")
	check(g.closest_harvest(g.home_cell,50).is_empty(),"stranded house has no walking route")
	check(g.flows.harvest==200 and g.flows.idle==0 and g.picks.daisy==1,"first bloom credit is tracked once")
	g.settle(65)
	check(g.flows.idle==45 and g.settle(65)==0 and g.flows.idle==45,"replayed clock cannot credit income twice")

func _full_map() -> void:
	var large:=Garden.new()
	large.start(32503680000)
	large.ground.clear()
	large.pots.clear()
	for x in range(-Garden.BOUND,Garden.BOUND+1):
		for z in range(-Garden.BOUND,Garden.BOUND+1):
			var cell:=Vector2i(x,z)
			large.ground[cell]="home" if cell==Garden.HOME else "grass"
			large.finishes[cell]="grass_lavender"
			if cell!=Garden.HOME:
				large.pots[cell]=32503680018
				large.kinds[cell]="sunflower"
				large.seeds[cell]="bluebell"
				large.upgrades[cell]=5
	large.cents=Garden.MAX_MONEY
	large.harvested=Garden.MAX_MONEY
	large.xp=Garden.MAX_MONEY
	large.active_seconds=Garden.MAX_COUNTER
	large.away_windows=Garden.MAX_COUNTER
	for key:String in large.flows: large.flows[key]=Garden.MAX_COUNTER
	for key:String in large.picks: large.picks[key]=Garden.MAX_COUNTER
	var raw:=large.encode()
	check(raw.to_utf8_buffer().size()<24000,"fully upgraded, painted 13×13 garden fits the cloud rule")
	var copy:=Garden.new()
	check(copy.decode(raw) and copy.encode()==raw,"largest decorated map round trip")
	print("Fully planted 13 × 13 snapshot with maximum counters: ",raw.to_utf8_buffer().size()," bytes")
