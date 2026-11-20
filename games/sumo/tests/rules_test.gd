extends SceneTree
## Shove timing, ring-out attribution, respawns, and deterministic results.

const Model = preload("res://games/sumo/model.gd")
const Arena = preload("res://games/sumo/arena.gd")
const Fighter = preload("res://games/sumo/fighter.gd")
var failures := 0

func check(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL ", label)

func fixture() -> RefCounted:
	var seats := []
	for i in Model.SEATS:
		seats.append({"name": str(i), "peer": i + 1, "bot": false})
	var model := Model.new()
	model.begin(415, seats, 44)
	model.step(Model.COUNTDOWN)
	for i in Model.SEATS:
		model.players[i].pos = model.socket(i, 4.5)
	return model

func setup_pair(model: RefCounted) -> void:
	model.players[0].pos = Vector2(0, 0)
	model.players[0].face = 0.0
	model.players[1].pos = Vector2(1.2, 0)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var model := fixture()
	setup_pair(model)
	model.command(0, "shove", true)
	model.step(Model.STEP)
	check(model.players[0].strike_tick == 1 + Model.WINDUP, "windup tick")
	model.command(0, "up", true)
	model.command(0, "shove", true)
	model.step((Model.WINDUP - 1) * Model.STEP)
	check(model.hit_count == 0 and model.players[0].face == 0.0, "windup shows a committed aim before contact")
	model.step(Model.STEP)
	check(model.players[1].last_shove == 0 and model.strike_count == 1, "committed swing and cooldown")
	check(model.players[1].velocity.x > 5.0, "real shove imparts velocity")
	model.command(0, "up", false)
	model.command(0, "shove", true)
	model.step(0.4)
	check(model.strike_count == 1, "cooldown suppresses spam")

	model = fixture()
	setup_pair(model)
	model.tick = 30
	model.players[0].strike_tick = 31
	model.step(Model.STEP)
	var loose: float = model.players[1].velocity.length()
	model = fixture()
	setup_pair(model)
	model.step((Model.PLANT_DELAY + 2) * Model.STEP)
	check(model.players[1].planted, "release and delay plants feet")
	model.players[0].strike_tick = model.tick + 1
	model.step(Model.STEP)
	check(is_equal_approx(model.players[1].velocity.length() / loose, Model.PLANTED_FORCE), "stance mitigates knockback")
	check(not model.players[1].planted, "impact breaks stance")

	model = fixture()
	setup_pair(model)
	model.players[1].guard_until = Model.GUARD
	model.players[0].strike_tick = 1
	model.step(Model.STEP)
	check(model.hit_count == 0, "spawn shield blocks credited shoves")
	model.players[1].face = PI
	model.command(1, "shove", true)
	model.step(0.3)
	check(model.strike_count == 1, "spawn shield blocks outgoing shove")

	model = fixture()
	setup_pair(model)
	model.players[1].pos = Vector2(0.0, -1.2)
	model.players[0].strike_tick = 1
	model.step(Model.STEP)
	check(model.hit_count == 0, "side target is outside the cone")
	model.players[1].pos = Vector2(Model.SHOVE_RANGE + 0.01, 0)
	model.players[0].strike_tick = 2
	model.step(Model.STEP)
	check(model.hit_count == 0, "out of reach")

	model = fixture()
	model.players[0].pos = Vector2(4.65, 0)
	model.players[1].pos = Vector2(Model.RADIUS - 0.020, 0)
	model.command(0, "right", true)
	model.step(0.18)
	check(model.players[1].alive and model.players[1].last_shove == -1, "normal crowding cannot award a shove or passively eject")
	model.command(1, "right", true)
	model.step(0.1)
	check(model.players[1].outs == 1 and model.players[1].last_credit == -1, "self-fall has no credit")
	var returning: int = model.players[1].respawn_tick
	model.command(1, "right", false)
	model.step((returning - model.tick - 1) * Model.STEP)
	check(not model.players[1].alive, "still out one tick before return")
	model.step(Model.STEP)
	check(model.players[1].alive and model.players[1].pos.length() < 2.0 and model.players[1].guard_until == model.tick + Model.GUARD, "1.4s return near center with guard")

	model = fixture()
	setup_pair(model)
	model.players[0].strike_tick = 1
	model.step(Model.STEP)
	model.players[2].pos = Vector2(4.2, 0)
	model.players[2].face = 0.0
	model.players[1].pos = Vector2(5.6, 0)
	model.players[2].strike_tick = 2
	model.step(0.1)
	check(model.players[1].last_credit == 2 and model.players[0].score == 0 and model.players[2].score == 1, "last real shove gets credit")
	model.players[3].last_shove = 0
	model.players[3].hit_tick = model.tick - Model.CREDIT
	model.players[3].pos = Vector2(Model.RADIUS + 0.03, 0)
	model.step(Model.STEP)
	check(model.players[3].last_credit == -1 and model.players[0].score == 0, "credit expires")

	model = fixture()
	model.tick = Model.ROUND_TICKS - 1
	model.players[0].pos = Vector2(-0.56, 5.77)
	model.players[1].pos = Vector2(0.56, 5.77)
	model.players[0].face = 0.0
	model.players[1].face = PI
	for i in 2:
		model.players[i].strike_tick = Model.ROUND_TICKS
	model.step(Model.STEP)
	check(model.phase == "finished" and model.elapsed == Model.ROUND_TIME, "exact 90 sec finish")
	check(model.players[0].score == 1 and model.players[1].score == 1, "reciprocal same-tick scoring survives the buzzer")
	check(model.winners() == [0, 1], "equal leaders draw")
	var guest := fixture()
	var payload := var_to_bytes(model.snapshot()).compress(FileAccess.COMPRESSION_DEFLATE)
	guest.apply_snapshot(bytes_to_var(payload.decompress_dynamic(65536, FileAccess.COMPRESSION_DEFLATE)))
	check(guest.snapshot() == model.snapshot() and guest.winners() == model.winners(), "net v1 snapshot round trip")

	var slots := []
	for i in Model.SEATS:
		slots.append({"name": str(i), "peer": i + 1, "bot": true})
	model = Model.new()
	guest = Model.new()
	model.begin(918, slots)
	guest.begin(918, slots)
	for i in 3100:
		model.step(3 * Model.STEP)
	for i in 5580:
		guest.step(Model.STEP)
	check(model.snapshot() == guest.snapshot(), "determinism with different step batches")
	check_bot_brace()
	check_presentation()
	print("SUMO RULES ", "PASS" if failures == 0 else "FAILED")
	quit(0 if failures == 0 else 1)

## A cautious bot near the lip plants its feet when an armed rival squares up,
## and does not when the rival faces away.
func check_bot_brace() -> void:
	var counts := []
	for facing in [0.0, PI]:
		var slots := []
		for i in Model.SEATS:
			slots.append({"name": str(i), "peer": 0, "bot": true})
		var model := Model.new()
		model.begin(77, slots)
		model.step(Model.COUNTDOWN)
		for i in Model.SEATS:
			model.players[i].pos = model.socket(i, 2.0) * (0.0 if i > 1 else 1.0) + Vector2(-3.0, 3.0) * float(i > 1) * (i - 1)
		model.players[0].pos = Vector2(4.2, 0)
		model.players[0].boldness = 0.0
		model.players[1].pos = Vector2(2.6, 0)
		model.players[1].face = facing
		var braced := 0
		for n in 300:
			model.players[0].think_tick = model.tick
			model.players[0].queued = false
			if model._think(0).is_zero_approx():
				braced += 1
		counts.append(braced)
	check(counts[0] > 40 and counts[0] < 200, "cautious bot braces against an armed rival (%d/300)" % counts[0])
	check(counts[1] == 0, "no brace when the rival faces away")

## Arena and fighters driven by a guest model rebuilt from net v1 snapshots:
## a shove produces windup, strike and hit, the ring-out a tumble onto the mat,
## and the return a drop-in under the shield.
func check_presentation() -> void:
	var seats := []
	for i in Model.SEATS:
		seats.append({"name": str(i), "peer": i + 1, "bot": false})
	var host := Model.new()
	host.begin(415, seats, 44)
	host.step(Model.COUNTDOWN)
	for i in Model.SEATS:
		host.players[i].pos = host.socket(i, 2.5)
	host.players[1].pos = Vector2(Model.RADIUS - 0.5, 0)
	host.players[0].pos = Vector2(Model.RADIUS - 1.6, 0)
	host.players[0].face = 0.0
	var guest := Model.new()
	guest.begin(415, seats, 44)
	guest.apply_snapshot(host.snapshot())
	var arena: Node3D = Arena.new()
	root.add_child(arena)
	arena.set_menu(false)
	arena.set_level("low")
	arena.update_visuals(guest, 0.016, 0)
	arena.events.clear()
	host.command(0, "shove", true)
	var kinds := {}
	var fighter: Fighter = arena._fighters[1]
	var lowest := 0.0
	var top := -10.0
	var bubble := false
	for frame in 150:
		host.step(1.0 / 60.0)
		# Guests see the host three ticks at a time, like a 20 Hz snapshot.
		if frame % 3 == 0:
			guest.apply_snapshot(bytes_to_var(var_to_bytes(host.snapshot())))
		arena.update_visuals(guest, 1.0 / 60.0, 0)
		for event in arena.events:
			kinds[event.kind] = kinds.get(event.kind, 0) + 1
			if event.kind == "out":
				check(event.scorer == 0, "ring-out event names the scorer")
		arena.events.clear()
		if not guest.players[1].alive:
			lowest = minf(lowest, fighter.robot.position.y)
		elif kinds.has("drop"):
			top = maxf(top, fighter.robot.position.y)
			bubble = bubble or fighter._bubble.visible
	for kind in ["windup", "strike", "hit", "out", "land", "drop", "touchdown"]:
		check(kinds.has(kind), "guest arena shows " + kind)
	check(is_equal_approx(lowest, Fighter.PIT_Y), "ring-out lands on the crash mat")
	check(top > 3.0, "respawn drops in from above")
	check(bubble, "spawn shield bubble shows while protected")
	check(fighter.robot.position.y == 0.0 and fighter.robot.visible, "respawned robot stands on the clay")
	host.tick = Model.ROUND_TICKS - 1
	host.step(Model.STEP)
	guest.apply_snapshot(host.snapshot())
	arena.set_menu(true)
	arena.celebrate(0)
	arena.update_visuals(guest, 0.016, -1)
	check(arena._fighters[0].visible and not arena._fighters[1].visible, "only the champion stays on the dohyo")
	check(arena._fighters[0].robot.scale.x > Fighter.SCALE * 1.5, "champion stands tall")
	arena.free()
