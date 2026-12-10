extends Node3D

signal harvested(cents: int)

const Garden = preload("res://scripts/garden.gd")
const Models = preload("res://scripts/models.gd")
const MISSING := Vector2i(99, 99)
const STEP_TIME := 1.05
const WALK_HEIGHT := 0.068
# A gardener stepping beside a coffee cart stops for a cup, then walks faster for a while.
const COFFEE_PAUSE := 1.0
const COFFEE_SECONDS := 30.0
const COFFEE_PACE := 0.7


class Worker:
	var model: Node3D
	var appearance: String
	var cell := MISSING
	var previous := MISSING
	var target := MISSING
	var route: Array[Vector2i] = []
	var stride := 0.0
	var duration := STEP_TIME
	var segment_start := Vector3.ZERO
	var plan_after := 0.0
	var boost_until := 0.0
	var connected := {}

	func boosted(elapsed: float) -> bool:
		return elapsed < boost_until

	func start_step(destination: Vector2i, elapsed: float) -> void:
		route.assign([cell, destination])
		segment_start = model.position
		var start := Vector2(segment_start.x, segment_start.z)
		var pace := COFFEE_PACE if boosted(elapsed) else 1.0
		duration = maxf(0.04, start.distance_to(Vector2(destination)) * STEP_TIME * pace)
		stride = 0.0

	func walk(delta: float) -> void:
		var destination: Vector2i = route.back()
		var end := Vector3(destination.x, WALK_HEIGHT, destination.y)
		stride = minf(duration, stride + delta)
		var progress := stride / duration
		model.position = segment_start.lerp(end, progress)
		model.position.y = WALK_HEIGHT + 0.017 * absf(sin(progress * TAU))
		model.rotation.y = atan2(end.x - segment_start.x, end.z - segment_start.z)
		if progress >= 1.0:
			previous = cell
			cell = destination
			route.clear()
			plan_after = 0.0


var by_home: Dictionary[Vector2i, Worker] = {}
var garden: Garden


func clear_residents() -> void:
	for worker: Worker in by_home.values():
		_retire_model(worker.model)
	by_home.clear()


func _retire_model(model: Node3D) -> void:
	remove_child(model)
	model.queue_free()


func sync(state: Garden, art: Models, topology_changed: bool) -> void:
	garden = state
	for home: Vector2i in by_home.keys():
		if garden.ground.get(home) not in ["home", "cottage"]:
			_retire_model(by_home[home].model)
			by_home.erase(home)

	for home: Vector2i in garden.ground:
		if garden.ground[home] not in ["home", "cottage"]:
			continue
		var fresh := not by_home.has(home)
		if fresh:
			var newcomer := Worker.new()
			newcomer.cell = home
			newcomer.model = art.gardener(self, home == garden.home_cell, garden.look)
			newcomer.appearance = garden.look
			newcomer.model.position = _door_position(home)
			by_home[home] = newcomer

		var worker := by_home[home]
		if worker.appearance != garden.look:
			var pose := worker.model.transform
			_retire_model(worker.model)
			worker.model = art.gardener(self, home == garden.home_cell, garden.look)
			worker.model.transform = pose
			worker.appearance = garden.look
		if fresh or topology_changed:
			_refresh_sidewalks(home, worker, fresh)


func _door_position(home: Vector2i) -> Vector3:
	return Vector3(home.x, WALK_HEIGHT, home.y + 0.36)


func _connected_sidewalks(home: Vector2i) -> Dictionary:
	# A house can have independent sidewalk networks at different doors.
	var connected := {home: true}
	var queue: Array[Vector2i] = [home]
	var cursor := 0
	while cursor < queue.size():
		var cell := queue[cursor]
		cursor += 1
		for direction: Vector2i in Garden.STEPS:
			var neighbor := cell + direction
			if garden.walkway(neighbor) and not connected.has(neighbor):
				connected[neighbor] = true
				queue.append(neighbor)
	return connected


func _refresh_sidewalks(home: Vector2i, worker: Worker, fresh: bool) -> void:
	worker.connected = _connected_sidewalks(home)
	if fresh:
		for direction: Vector2i in Garden.STEPS:
			var entrance := home + direction
			if worker.connected.has(entrance):
				worker.cell = entrance
				worker.model.position = Vector3(entrance.x, WALK_HEIGHT, entrance.y)
				break
	if not worker.route.is_empty() and not worker.connected.has(worker.route.back()):
		worker.route.clear()
		worker.target = MISSING
	worker.plan_after = 0.0


func move_home(old_home: Vector2i, new_home: Vector2i) -> void:
	if not by_home.has(old_home):
		return
	var worker := by_home[old_home]
	by_home.erase(old_home)
	by_home[new_home] = worker
	var sidewalks := _connected_sidewalks(new_home)
	if sidewalks.has(worker.cell) or (not worker.route.is_empty() and sidewalks.has(worker.route.back())):
		return
	_return_to_door(worker, new_home)


func _return_to_door(worker: Worker, home: Vector2i) -> void:
	worker.cell = home
	worker.route.clear()
	worker.target = MISSING
	worker.model.position = _door_position(home)


func needs_sidewalk(home: Vector2i) -> bool:
	return by_home.has(home) and by_home[home].connected.size() <= 1


func can_reach_pot(pot: Vector2i) -> bool:
	for worker: Worker in by_home.values():
		if worker.connected.has(worker.cell) and garden.can_reach_pot(worker.cell, pot):
			return true
	return false


func advance(delta: float, elapsed: float, stamp: int) -> void:
	for home: Vector2i in by_home:
		var worker := by_home[home]
		if worker.route.is_empty() and elapsed >= worker.plan_after:
			_plan_next_step(home, worker, elapsed, stamp)
		if not worker.route.is_empty():
			worker.walk(minf(delta, 0.15))
			if worker.route.is_empty():
				_coffee_break(worker, elapsed)


# Passing another cart while still energized only renews the boost.
func _coffee_break(worker: Worker, elapsed: float) -> void:
	if not garden.walkway(worker.cell) or not garden.beside_decor(worker.cell, "coffee"):
		return
	if worker.boosted(elapsed):
		worker.boost_until = elapsed + COFFEE_SECONDS
	else:
		worker.plan_after = elapsed + COFFEE_PAUSE
		worker.boost_until = worker.plan_after + COFFEE_SECONDS


func _plan_next_step(home: Vector2i, worker: Worker, elapsed: float, stamp: int) -> void:
	if not worker.connected.has(worker.cell):
		# When a tile disappears beneath a worker, resume from the actual mid-step pose.
		# A worker cut off from every walkway, such as beyond a sold bridge, goes back indoors.
		var neighbor := _nearest_remaining_sidewalk(worker)
		if neighbor == MISSING:
			_return_to_door(worker, home)
		else:
			worker.start_step(neighbor, elapsed)
		worker.plan_after = elapsed + 0.35
		return

	var reserved := {}
	for other: Worker in by_home.values():
		if other != worker and other.target != MISSING:
			reserved[other.target] = true
	var harvest := garden.closest_harvest(worker.cell, stamp, reserved)
	worker.target = MISSING
	if not harvest.is_empty():
		worker.target = harvest.pot
		var path: Array = harvest.path
		if path.size() > 1:
			worker.start_step(path[1], elapsed)
			return
		var payout := garden.flower_value(worker.target)
		if garden.harvest(worker.target, stamp):
			harvested.emit(payout)
		worker.target = MISSING
		worker.plan_after = elapsed + 0.12
		return

	# Strolling one sidewalk at a time gives newly opened blooms a chance at each stop.
	var options: Array[Vector2i] = []
	for direction: Vector2i in Garden.STEPS:
		var neighbor := worker.cell + direction
		if neighbor != home and worker.connected.has(neighbor):
			options.append(neighbor)
	if options.size() > 1:
		options.erase(worker.previous)
	if options.is_empty():
		worker.plan_after = elapsed + 0.45
	else:
		worker.start_step(options[0], elapsed)


func _nearest_remaining_sidewalk(worker: Worker) -> Vector2i:
	var nearest := MISSING
	var shortest := INF
	var position_2d := Vector2(worker.model.position.x, worker.model.position.z)
	for direction: Vector2i in Garden.STEPS:
		var neighbor := worker.cell + direction
		var distance_squared := position_2d.distance_squared_to(Vector2(neighbor))
		if worker.connected.has(neighbor) and distance_squared <= 1.7 and distance_squared < shortest:
			nearest = neighbor
			shortest = distance_squared
	return nearest
