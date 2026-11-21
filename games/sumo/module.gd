extends RefCounted
## Sumo's game pack interface for the Gizmo Jam session, controls and HUD.

const Arena = preload("res://games/sumo/arena.gd")
const Model = preload("res://games/sumo/model.gd")
const Kit = preload("res://scripts/ui_kit.gd")
const Pads = preload("res://scripts/gamepads.gd")
const Platform = preload("res://scripts/platform.gd")

const ID := "sumo"
const INFO := {
	"number": "04", "title": "SUMO", "tags": "BRAWL  ·  RING-OUT", "voice": "",
	"blurb": "Palm-shove rivals off the dohyo.\nMost ring-outs in 90 seconds wins.",
}
const KEYS := {
	KEY_W: Pads.UP, KEY_UP: Pads.UP,
	KEY_S: Pads.DOWN, KEY_DOWN: Pads.DOWN,
	KEY_A: Pads.LEFT, KEY_LEFT: Pads.LEFT,
	KEY_D: Pads.RIGHT, KEY_RIGHT: Pads.RIGHT,
}
const DIRECTIONS := {"up": Pads.UP, "down": Pads.DOWN, "left": Pads.LEFT, "right": Pads.RIGHT}
const AUDIO := {
	"palm": preload("res://games/sumo/assets/audio/sfx/palm.ogg"),
	"windup": preload("res://games/sumo/assets/audio/sfx/windup.ogg"),
	"whiff": preload("res://games/sumo/assets/audio/sfx/whiff.ogg"),
	"stomp": preload("res://games/sumo/assets/audio/sfx/stomp.ogg"),
	"fall": preload("res://games/sumo/assets/audio/sfx/fall.ogg"),
	"land": preload("res://games/sumo/assets/audio/sfx/land.ogg"),
	"drop": preload("res://games/sumo/assets/audio/sfx/drop.ogg"),
	"cheer": preload("res://games/sumo/assets/audio/sfx/cheer.ogg"),
	"drum": preload("res://games/sumo/assets/audio/sfx/drum.ogg"),
	"ring_out": preload("res://games/sumo/assets/audio/voice/ring_out.ogg"),
	"double_out": preload("res://games/sumo/assets/audio/voice/double_out.ogg"),
	"unstoppable": preload("res://games/sumo/assets/audio/voice/unstoppable.ogg"),
	"new_leader": preload("res://games/sumo/assets/audio/voice/new_leader.ogg"),
}
const VOICES := ["ring_out", "double_out", "unstoppable", "new_leader"]
## A scorer's ring-outs this close together are a double; three inside the
## streak window earn the streak call.
const DOUBLE_TICKS := 45
const STREAK_TICKS := 15 * 60
const PLATE_SIZE := Vector2(204, 79)
const GOLD := Color("ffd35a")
const SAND := Color("ffdfae")
const MINT := Color("a4e5dc")

var main: Node
var stage_node: Node3D
var _demo: RefCounted
var _demo_number := 0

var _keys: Dictionary = {}
var _touch := 0
var _sent := PackedInt32Array([0, 0, 0, 0, 0, 0])
var _pad_before := PackedInt32Array([0, 0, 0, 0, 0, 0])

var _timer: Label
var _feed: Array[Label] = []
var _plates: Array[Control] = []
var _names: Array[Label] = []
var _points: Array[Label] = []
var _stances: Array[Label] = []
var _outs := PackedInt32Array([0, 0, 0, 0, 0, 0])
var _events: Array[Dictionary] = []
var _last_shoves := 0
var _last_hits := 0
var _last_sfx_tick := Model.NEVER
var _ten_seconds := false
var _lead := 0
var _leader := -1
var _audio: Dictionary = {}
var _voice_player: AudioStreamPlayer
var _voice_at := -100000
var _palm_at := -100000
var _said_first := false
var _new_leader_at := -100000
var _streak_said: Array[int] = [-100000, -100000, -100000, -100000, -100000, -100000]
var _scored: Array = [[], [], [], [], [], []]
var _pop := PackedFloat32Array([0, 0, 0, 0, 0, 0])
var _shown_score := PackedInt32Array([0, 0, 0, 0, 0, 0])
var _last_second := -1
var _timer_pop := 0.0

func _init(owner: Node) -> void:
	main = owner

func make_model() -> RefCounted:
	return Model.new()

func arena() -> Node3D:
	return stage_node

func stage(on: bool, menu: bool) -> void:
	if not on:
		if is_instance_valid(stage_node):
			stage_node.queue_free()
			stage_node = null
			_demo = null
			_audio.clear()
			_voice_player = null
		return
	if not is_instance_valid(stage_node):
		stage_node = Arena.new()
		main.add_child(stage_node)
		stage_node.set_level(main.graphics_level)
	stage_node.client_motion = not menu and main.session.mode == "client"
	stage_node.set_menu(menu)
	stage_node.camera.make_current()

func backdrop(delta: float) -> RefCounted:
	if _demo == null or _demo.phase == "finished":
		var seats: Array = []
		for i in Model.SEATS:
			seats.append({"name": "P%d" % (i + 1), "peer": 0, "bot": true})
		_demo_number -= 1
		_demo = Model.new()
		_demo.begin(7822 - _demo_number, seats, _demo_number)
		_demo.step(Model.COUNTDOWN)
	else:
		_demo.step(delta)
	return _demo

func round_started() -> void:
	forget_keys()
	for code in KEYS:
		if Input.is_physical_key_pressed(code):
			_keys[code] = true
	_sent.fill(0)
	_sample_pads()
	_outs.fill(0)
	_events.clear()
	_last_shoves = 0
	_last_hits = 0
	_last_sfx_tick = Model.NEVER
	_ten_seconds = false
	_lead = 0
	_leader = -1
	_said_first = false
	_new_leader_at = -100000
	_streak_said.fill(-100000)
	for list in _scored:
		list.clear()
	_pop.fill(0.0)
	_shown_score.fill(0)
	_last_second = -1
	_timer_pop = 0.0
	if is_instance_valid(stage_node):
		stage_node.events.clear()

func finish_hold() -> float:
	return 1.25

func finished() -> void:
	release()
	main.hud_count.font_size = 104
	main.hud_count.outline_px = 14
	main.hud_count.slam("TIME’S UP!", SAND)
	main._voice("time_up")

func callouts() -> Array:
	return ["RING-OUT  +1", "OFF THE RING", "TIME’S UP!"]

func build_hud() -> void:
	var hud: Control = main.hud_root
	var status: Panel = main._panel(hud, Rect2(26, 22, 185, 87), Color("14212bf5"), Color("bc956c"), 2, 10)
	status.name = "SumoClock"
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_timer = main._label(status, "", Rect2(14, 1, 158, 56), 48, Kit.INK, true)
	main._label(status, "MATCH TIME", Rect2(18, 56, 144, 21), 15, SAND, true)
	_feed.clear()
	for i in 2:
		_feed.append(main._outlined(main._label(hud, "", Rect2(0, 25 + i * 27, 500, 31), 21 if i == 0 else 17,
			Kit.INK, true, HORIZONTAL_ALIGNMENT_CENTER), 7))

	main._hud_corner()
	main._hud_feedback(Rect2(420, 95, 600, 75), 52, 10)
	main._hud_count()
	var intro: Control = main._hud_intro()
	var hint := "WASD / ARROWS TO STEER     ·     SPACE TO SHOVE"
	if Platform.handheld:
		hint = "LEFT THUMB TO STEER     ·     TAP RIGHT TO SHOVE"
	elif main.pad_captions():
		hint = "STICK / D-PAD TO STEER     ·     A TO SHOVE"
	main._outlined(main._label(intro, hint, Rect2(320, 83, 800, 44), 25, Kit.INK, true, HORIZONTAL_ALIGNMENT_CENTER), 8)

	_plates.clear()
	_names.clear()
	_points.clear()
	_stances.clear()
	for i in Model.SEATS:
		var plate := Control.new()
		plate.size = PLATE_SIZE
		plate.pivot_offset = Vector2(PLATE_SIZE.x * 0.5, PLATE_SIZE.y)
		plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
		plate.visible = main.model.players[i].active
		hud.add_child(plate)
		plate.draw.connect(_draw_plate.bind(plate, i))
		_plates.append(plate)
		var caption: Label = main._label(plate, "", Rect2(43, 8, 92, 25), 17, Kit.INK, true)
		caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_names.append(caption)
		_stances.append(main._label(plate, "", Rect2(43, 34, 130, 21), 14, MINT, true))
		_points.append(main._label(plate, "", Rect2(132, 0, 58, 46), 38, SAND, true, HORIZONTAL_ALIGNMENT_RIGHT))
	main._plate_callouts()
	main._layout_hud()

func layout_hud() -> void:
	for label in _feed:
		label.position.x = (main.area.x - label.size.x) * 0.5
	var rects: Array = main.plate_rects(main.area, main.plate_focus(), PLATE_SIZE)
	main.place_plates(_plates, rects, PLATE_SIZE)
	main.place_plate_calls(rects)

func _draw_plate(plate: Control, slot: int) -> void:
	if main.model == null:
		return
	var p: Dictionary = main.model.players[slot]
	var team: Color = Kit.colors[slot]
	var local: bool = main.is_local(slot)
	var tint := team if local else team.darkened(0.32)
	var shape := Kit.slab(Rect2(0, 0, 194, PLATE_SIZE.y), 12)
	Kit.plate(plate, shape, Color("14212b"), 2, 4, tint)
	plate.draw_colored_polygon(Kit.slab(Rect2(8, 9, 23, 45), 6), team)
	Kit.text(plate, str(slot + 1), Vector2(21, Kit.baseline(33, 22)), 22, Kit.OUTLINE, 0, 0.5)
	if _lead > 0 and p.score == _lead:
		var chip := Kit.slab(Rect2(132, -15, 58, 22), 5)
		plate.draw_colored_polygon(chip, GOLD)
		Kit.text(plate, "1ST", Vector2(161, Kit.baseline(-15, 22) + 1), 15, Kit.OUTLINE, 0, 0.5)
	var tick: int = main.model.tick
	var guard: bool = tick < int(p.guard_until)
	var lock_until: int = p.guard_until if guard else p.ready_tick
	var duration := Model.GUARD if guard else Model.COOLDOWN
	var ready := 1.0 - clampf(float(lock_until - tick) / duration, 0.0, 1.0)
	plate.draw_rect(Rect2(43, 62, 139, 6), Color("30414e"))
	if p.alive:
		plate.draw_rect(Rect2(43, 62, 139 * ready, 6), MINT if guard else team)

func update_hud() -> void:
	var model: RefCounted = main.model
	var seconds := ceili(model.remaining())
	_timer.text = "%d:%02d" % [floori(seconds / 60.0), seconds % 60]
	_timer.modulate = Color("ff7a5c") if seconds <= 10 and model.phase == "running" else Color.WHITE
	# The clock thumps once a second through the last ten.
	if seconds != _last_second:
		if seconds <= 10 and _last_second > seconds and model.phase == "running":
			_timer_pop = 1.0
		_last_second = seconds
	_timer_pop = maxf(0.0, _timer_pop - 0.033 * 4.0)
	_timer.pivot_offset = _timer.size * 0.5
	_timer.scale = Vector2.ONE * (1.0 + 0.22 * _timer_pop * _timer_pop)
	_lead = 0
	for p in model.players:
		_lead = maxi(_lead, p.score)
	for i in Model.SEATS:
		var p: Dictionary = model.players[i]
		var local: bool = main.is_local(i)
		_names[i].text = "%s  %s" % [main._role(i, p, main.session.my_slot()), p.name] if local else str(p.name)
		_points[i].text = str(p.score)
		if int(p.score) > _shown_score[i]:
			_pop[i] = 1.0
		_shown_score[i] = p.score
		_pop[i] = maxf(0.0, _pop[i] - 0.033 * 2.6)
		var bump := _pop[i] * _pop[i]
		_plates[i].scale = Vector2.ONE * (1.0 + 0.13 * bump)
		_points[i].modulate = Color.WHITE.lerp(Kit.colors[i].lightened(0.5), bump) if bump > 0.0 \
			else (GOLD if _lead > 0 and p.score == _lead else Color.WHITE)
		_stances[i].text = _stance(p, model.tick)
		_stances[i].modulate = Color.WHITE if p.alive else Kit.DIM
		_plates[i].queue_redraw()
	_update_cues(model)

func _stance(p: Dictionary, tick: int) -> String:
	if not p.alive:
		return "RETURNING"
	if tick < int(p.guard_until):
		return "PROTECTED"
	if tick < int(p.strike_tick):
		return "WINDUP"
	if p.planted:
		return "PLANTED"
	if tick < int(p.ready_tick):
		return "RECHARGING"
	return "SHOVE READY"

func _update_cues(model: RefCounted) -> void:
	if not _ten_seconds and model.remaining() <= 10.0 and model.phase == "running":
		_ten_seconds = true
		main._voice("ten_seconds")
	_play_events(model)
	_last_shoves = model.strike_count
	_last_hits = model.hit_count
	var local_points: Array[int] = []
	var local_outs: Array[int] = []
	var fall := false
	for i in Model.SEATS:
		var p: Dictionary = model.players[i]
		if p.outs <= _outs[i]:
			continue
		_outs[i] = p.outs
		fall = true
		var scorer: int = p.last_credit
		var text := "P%d FELL" % (i + 1)
		var color := SAND
		if scorer >= 0:
			text = "P%d SHOVED P%d OUT  +1" % [scorer + 1, i + 1]
			color = Kit.colors[scorer].lightened(0.42)
			if main.is_local(scorer) and scorer not in local_points:
				local_points.append(scorer)
		if main.is_local(i):
			local_outs.append(i)
		_events.push_front({"text": text, "color": color, "until": model.tick + Model.HZ * 2})
	if fall:
		_announce(model)
	if not local_points.is_empty():
		main._sfx("clear", 510.0)
		for slot in local_points:
			_feedback(slot, "RING-OUT  +1", Kit.colors[slot], false)
	for slot in local_outs:
		_feedback(slot, "OFF THE RING", SAND, true)
	_events = _events.slice(0, 2)
	for i in _feed.size():
		var label := _feed[i]
		var show_line: bool = i < _events.size() and model.tick <= int(_events[i].until)
		label.visible = show_line
		if show_line:
			label.text = _events[i].text
			label.modulate = _events[i].color

func _feedback(slot: int, text: String, color: Color, bad: bool) -> void:
	if main.shared_screen:
		main.plate_say(slot, text, color, bad, 1.05)
	else:
		if bad:
			main.hud_feedback.rattle(text, color)
		else:
			main.hud_feedback.pop(text, color)
		main.feedback_time = 1.05

# -------------------------------------------------------------------- Sound

## Arena events (fighter.gd) become sound. Remote seats are quieter than the
## local fighters, and the busiest sounds are rate-limited.
func _play_events(model: RefCounted) -> void:
	if not is_instance_valid(stage_node):
		return
	var list: Array = stage_node.events
	for event in list:
		var mine: bool = event.get("local", false)
		match event.kind:
			"go":
				_play("drum", 1.0, -3.0)
				_play("cheer", 1.0, -8.0)
			"windup":
				if mine:
					_play("windup", randf_range(0.96, 1.05), -4.0)
			"strike":
				if mine:
					_play("whiff", randf_range(0.92, 1.08), -8.0)
			"hit":
				var now := Time.get_ticks_msec()
				if now - _palm_at >= 55:
					_palm_at = now
					_play("palm", randf_range(0.9, 1.1) * (0.9 if event.get("braced", false) else 1.0),
						-1.0 if mine or event.get("power", 0.5) > 0.9 else -5.0)
			"plant":
				if mine:
					_play("stomp", randf_range(0.95, 1.05), -6.0)
			"out":
				_play("fall", randf_range(0.95, 1.05), -2.0 if mine else -6.0)
				_play("drum", randf_range(0.97, 1.03), -4.0)
				_play("cheer", randf_range(0.96, 1.04), -6.0)
			"land":
				_play("land", randf_range(0.92, 1.06), -2.0 if mine else -6.0)
			"touchdown":
				_play("drop", randf_range(0.95, 1.05), -4.0 if mine else -9.0)
	list.clear()

## Announcer moments for a batch of ring-outs: a double, a streak, the first
## ring-out of the round, one the local player scored, or a new sole leader.
func _announce(model: RefCounted) -> void:
	var line := ""
	var tick: int = model.tick
	for i in Model.SEATS:
		var p: Dictionary = model.players[i]
		var mine: Array = _scored[i]
		while mine.size() < int(p.score):
			mine.append(tick)
		while not mine.is_empty() and tick - int(mine[0]) > STREAK_TICKS:
			mine.pop_front()
		if mine.size() >= 2 and int(mine[-1]) == tick and tick - int(mine[-2]) <= DOUBLE_TICKS:
			line = "double_out"
		elif mine.size() >= 3 and int(mine[-1]) == tick and tick - _streak_said[i] > STREAK_TICKS and line != "double_out":
			_streak_said[i] = tick
			line = "unstoppable"
	var best := -1
	var tied := false
	for i in Model.SEATS:
		var p: Dictionary = model.players[i]
		if not p.active or int(p.score) <= 0:
			continue
		if best < 0 or int(p.score) > int(model.players[best].score):
			best = i
			tied = false
		elif int(p.score) == int(model.players[best].score):
			tied = true
	var leader := -1 if tied else best
	var leader_changed := leader >= 0 and leader != _leader and _leader >= 0
	if leader >= 0:
		_leader = leader
	if line.is_empty():
		var scored_local := false
		for i in Model.SEATS:
			if main.is_local(i) and not _scored[i].is_empty() and int(_scored[i][-1]) == tick:
				scored_local = true
		if not _said_first or scored_local:
			line = "ring_out"
		elif leader_changed and tick - _new_leader_at > 6 * Model.HZ:
			_new_leader_at = tick
			line = "new_leader"
	_said_first = true
	if not line.is_empty():
		_say(line)

func _say(id: String) -> void:
	if main.test_mode:
		main.sound_log.append("voice:" + id)
	if not main.sound_enabled or main.test_mode or not is_instance_valid(stage_node):
		return
	var now := Time.get_ticks_msec()
	if now - _voice_at < 1400 and id == "ring_out":
		return
	_voice_at = now
	if not is_instance_valid(_voice_player):
		_voice_player = AudioStreamPlayer.new()
		_voice_player.volume_db = -1.0
		stage_node.add_child(_voice_player)
	_voice_player.stream = AUDIO[id]
	_voice_player.play()

func _play(id: String, pitch: float = 1.0, volume: float = -4.0) -> void:
	if main.test_mode:
		main.sound_log.append(id)
	if not main.sound_enabled or main.test_mode or not is_instance_valid(stage_node):
		return
	# Two players per sound, so a quick second hit does not cut the first off.
	var pair: Array = _audio.get(id, [])
	if pair.is_empty():
		for n in 2:
			var player := AudioStreamPlayer.new()
			player.stream = AUDIO[id]
			stage_node.add_child(player)
			pair.append(player)
		_audio[id] = pair
	var player: AudioStreamPlayer = pair[0] if not pair[0].playing else pair[1]
	if player.playing:
		player = pair[0] if pair[0].get_playback_position() > pair[1].get_playback_position() else pair[1]
	player.pitch_scale = pitch
	player.volume_db = volume
	player.play()

# -------------------------------------------------------------------- Input

func frame(_delta: float) -> void:
	for code in _keys.keys():
		if not Input.is_physical_key_pressed(code):
			_keys.erase(code)
	var own: int = main.session.my_slot()
	# A member watching the round (my_slot() < 0) has no fighter to steer, and
	# _pad_before[-1] would silently be seat 6's entry.
	if own < 0:
		return
	var pad: int = main.pads.player_one()
	var live := _input_active()
	_sync_primary(pad)
	if live and pad & ~_pad_before[own] & Pads.A:
		_shove(own, true)
	_pad_before[own] = pad
	var seats: PackedInt32Array = main.seat_pads
	for i in range(0, seats.size(), 2):
		var slot := seats[i]
		var extra: int = main.pads.mask(seats[i + 1])
		_sync(slot, extra & Pads.DIRS if live else 0, false)
		if live and extra & ~_pad_before[slot] & Pads.A:
			_shove(slot, false)
		_pad_before[slot] = extra

func key(event: InputEventKey) -> bool:
	var code := event.physical_keycode
	if code == KEY_SPACE:
		if event.pressed and not event.echo:
			_sync_primary(main.pads.player_one())
			_shove(main.session.my_slot(), true)
		return true
	if not KEYS.has(code):
		return false
	if event.pressed:
		_keys[code] = true
	else:
		_keys.erase(code)
	_sync_primary(main.pads.player_one())
	return true

func touch_layout() -> Dictionary:
	# The shared touch widget emits the "dash" pulse for its right-side button.
	return {"left": "stick", "right": "dash", "left_label": "STEER", "right_label": "SHOVE"}

func touch(action: String, pressed: bool) -> void:
	if action == "dash":
		if pressed:
			_shove(main.session.my_slot(), true)
	elif DIRECTIONS.has(action):
		var bit: int = DIRECTIONS[action]
		_touch = _touch | bit if pressed else _touch & ~bit
		_sync_primary(main.pads.player_one())

func _input_active() -> bool:
	return main.model != null and not main.paused and main.model.phase != "finished" and (
		DisplayServer.get_name() == "headless" or main.get_window().has_focus())

func _shove(slot: int, primary: bool) -> void:
	if slot < 0 or not _input_active() or main.model.phase != "running":
		return
	if primary:
		main.session.send_input("shove", true)
	else:
		main.session.send_local_input(slot, "shove", true)

func _sync_primary(pad: int) -> void:
	var held := 0
	if _input_active():
		held = _touch | (pad & Pads.DIRS)
		for code in _keys:
			held |= int(KEYS[code])
	_sync(main.session.my_slot(), held, true)

func _sync(slot: int, want: int, primary: bool) -> void:
	if slot < 0:
		return
	var changed := _sent[slot] ^ want
	if changed == 0:
		return
	for action in DIRECTIONS:
		var bit: int = DIRECTIONS[action]
		if changed & bit:
			var held := (want & bit) != 0
			if primary:
				main.session.send_input(action, held)
			else:
				main.session.send_local_input(slot, action, held)
	_sent[slot] = want

func _sample_pads() -> void:
	_pad_before.fill(0)
	var own: int = main.session.my_slot()
	if own >= 0:
		_pad_before[own] = main.pads.player_one()
	var seats: PackedInt32Array = main.seat_pads
	for i in range(0, seats.size(), 2):
		_pad_before[seats[i]] = main.pads.mask(seats[i + 1])

func release() -> void:
	var own: int = main.session.my_slot()
	for i in Model.SEATS:
		_sync(i, 0, i == own)
	_sample_pads()
	_touch = 0

func forget_keys() -> void:
	_keys.clear()
	_touch = 0

# -------------------------------------------------------------------- Menus

func build_rules() -> void:
	var panel: Panel = main._modal(INFO.title, "Steer inside the pale rim and shove rivals off the raised dohyo.", 530)
	var steer := "LEFT THUMB" if Platform.handheld else ("STICK / D-PAD" if main.pad_captions() else "WASD / ARROWS")
	var shove := "RIGHT TAP" if Platform.handheld else ("A" if main.pad_captions() else "SPACE")
	_rule(panel, 132, steer, "Steer. Let go to plant your feet and take less knockback.")
	_rule(panel, 213, shove, "Shove where you face. Ready again in 1.4s.")
	var scoring: Label = main._label(panel, "The last rival to land a shove within two seconds of a ring-out earns one point. Bumps only crowd. Self-falls give no points. Robots return near center with a brief shield.", Rect2(32, 293, 496, 112), 17, Kit.INK)
	main._wrap(scoring)
	main._label(panel, "MOST POINTS WIN. ALONE, STAY IN FOR 90 SECONDS.", Rect2(32, 402, 496, 28), 18, SAND, true)
	main._button(panel, "GOT IT", Rect2(36, 451, 480, 56), main._clear_overlay, true, 24).grab_focus()

func _rule(parent: Control, y: float, keycap: String, desc: String) -> void:
	var panel: Panel = main._panel(parent, Rect2(32, y, 496, 67), Color("142832"), Color("37505a"), 2, 8)
	main._label(panel, keycap, Rect2(14, 0, 173, 67), 20, SAND, true)
	var text: Label = main._label(panel, desc, Rect2(195, 6, 286, 54), 17, Kit.INK)
	main._wrap(text)

func result_summary() -> String:
	return "%d SECONDS IN THE RING" % roundi(main.model.elapsed) if main.model.active_count == 1 else "90-SECOND MATCH"

func result_headers(parent: Control, table_w: float) -> void:
	var row_h := 38.0 if main.tight else 46.0
	var right: float = main.LEFT + table_w - row_h * Kit.SLANT
	main._outlined(main._label(parent, "POINTS", Rect2(right - 99, main.result_header_y, 66, 20), 14,
		Kit.MUTED, true, HORIZONTAL_ALIGNMENT_RIGHT), 5)

func result_tint(slot: int, _champ: bool) -> Color:
	return Kit.colors[slot]

func result_row(tile: Control, slot: int, _champ: bool, body_w: float, row_h: float, mine: bool) -> float:
	main._label(tile, str(main.model.players[slot].score), Rect2(body_w - 85, 0, 52, row_h), 26,
		Kit.OUTLINE, true, HORIZONTAL_ALIGNMENT_RIGHT)
	return 102.0 + (54.0 if mine else 0.0)

func champion_stats(winner: Dictionary) -> String:
	return "%d RING-OUT%s" % [winner.score, "" if winner.score == 1 else "S"]

func celebrate(slot: int) -> void:
	if is_instance_valid(stage_node):
		stage_node.celebrate(slot)
