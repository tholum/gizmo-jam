extends Node3D
## One Sumo robot: the shared Meshy runner with a palm-strike pose, a braced
## stance, hit-stop and stagger, a ring-out tumble onto the crash mat, and a
## drop-in respawn under a shield bubble. Everything here is presentation and
## reads only the net v1 seat row (see model.gd), so hosts and guests of any
## version draw the same thing.
##
## `render()` appends what just happened ("windup", "strike", "hit", "plant",
## "out", "land", "drop", "touchdown") to the arena's event list; the arena
## turns those into particles, camera shake and sound.

const Model = preload("res://games/sumo/model.gd")
const Runner = preload("res://scripts/runner_visual.gd")
const Art = preload("res://scripts/arena_kit.gd")
const UI = preload("res://scripts/ui_kit.gd")

const ATTACK := """
shader_type spatial;
render_mode unshaded, shadows_disabled, depth_draw_never;
uniform float charge = 0.0;
uniform float swing = 0.0;
uniform vec4 tint : source_color;
uniform float reach;
uniform float half_angle;
uniform float ring;
varying vec2 at;
varying vec2 world;
void vertex() {
	at = VERTEX.xz;
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}
void fragment() {
	float r = length(at);
	float angle = abs(atan(at.x, max(at.y, 0.0001)));
	float aa = max(fwidth(r), 0.012);
	float band = radians(2.2);
	float wedge = (1.0 - smoothstep(half_angle - band, half_angle, angle))
		* smoothstep(0.34, 0.40, r) * (1.0 - smoothstep(reach - aa, reach, r)) * step(0.0, at.y);
	float rim = max(smoothstep(reach - 0.10, reach - 0.04, r), smoothstep(half_angle - band * 2.5, half_angle - band, angle));
	float row = (at.y + abs(at.x) * 0.44 - 0.69) / 0.38;
	float arrow = (1.0 - smoothstep(0.09, 0.22, abs(fract(row + 0.5) - 0.5)))
		* step(-0.25, row) * step(row, 2.25) * step(floor(row + 0.5) * 0.29, charge)
		* (1.0 - step(0.001, swing));
	float crest = (1.0 - smoothstep(0.045, 0.15, abs(r - mix(0.67, reach - 0.06, 1.0 - swing))))
		* sqrt(swing);
	float highlight = max(arrow * 0.93, crest);
	ALBEDO = mix(tint.rgb, vec3(1.0, 0.96, 0.82), highlight);
	ALPHA = wedge * max(0.23 + charge * 0.14 + rim * 0.22, highlight * 0.91);
	ALPHA *= 1.0 - smoothstep(ring + 0.025, ring + 0.08, length(world));
}
"""

const MARKS := """
shader_type spatial;
render_mode unshaded, shadows_disabled, depth_draw_never;
uniform vec4 tint : source_color;
uniform float planted = 0.0;
uniform float guarded = 0.0;
uniform float hit = 0.0;
uniform float clock = 0.0;
uniform float local_mark = 0.0;
varying vec2 at;
void vertex() { at = VERTEX.xz; }
void fragment() {
	float r = length(at);
	float aa = max(fwidth(r) * 1.15, 0.013);
	float a = atan(at.x, at.y);
	float gap = smoothstep(0.37, 0.51, abs(sin(a)));
	float toe = (1.0 - smoothstep(0.05, 0.05 + aa, abs(r - 0.74))) * gap * planted;
	float shield = (1.0 - smoothstep(0.024, 0.024 + aa, abs(r - 0.86)))
		* smoothstep(0.22, 0.45, cos(8.0 * a + clock * 4.0)) * guarded;
	float spark = (1.0 - smoothstep(0.036, 0.076, abs(r - mix(1.25, 0.32, hit))))
		* smoothstep(0.52, 0.87, cos(a * 9.0)) * hit;
	float dash = smoothstep(-0.20, 0.15, cos(a * 12.0 - clock * 1.5)) * local_mark;
	float halo = (1.0 - smoothstep(0.075, 0.075 + aa, abs(r - 1.1))) * dash;
	float trim = (1.0 - smoothstep(0.037, 0.037 + aa, abs(r - 1.1))) * dash;
	vec3 effects = mix(tint.rgb, vec3(1.0, 0.99, 0.87), max(spark, max(shield * 0.72, toe * 0.64)));
	ALBEDO = mix(effects, mix(vec3(0.11, 0.075, 0.07), vec3(1.0, 0.98, 0.83), trim), halo);
	ALPHA = max(max(shield, toe), max(spark, halo));
}
"""

## The spawn shield: a soft team-tinted bubble, brightest at its rim, with
## bands that sweep upward. It flickers out as protection ends.
const BUBBLE := """
shader_type spatial;
render_mode unshaded, shadows_disabled, depth_draw_never, cull_back, blend_add;
uniform vec4 tint : source_color;
uniform float power = 1.0;
uniform float clock = 0.0;
varying float height;
void vertex() { height = VERTEX.y; }
void fragment() {
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.2);
	float bands = smoothstep(0.55, 1.0, sin(height * 18.0 - clock * 9.0)) * 0.35;
	ALBEDO = tint.rgb * (rim * 0.85 + bands * (0.3 + rim)) * power;
}
"""

const SCALE := 1.35
const PIT_Y := -1.57
## Ring-out tumble: a hop off the lip, then gravity onto the mat.
const FALL_HOP := 1.6
const FALL_GRAVITY := 10.5
const MAT_LIMIT := 8.9
const LIE_UNTIL := 1.08
const GONE_AT := 1.3
## Respawn: drop from the rafters, then a squash on touchdown.
const DROP_TIME := 0.2
const DROP_HEIGHT := 6.0
const HIT_STOP := 0.075

var robot: Node3D
var events: Array = []
var _tag: Label3D
var _cone: MeshInstance3D
var _mark: MeshInstance3D
var _bubble: MeshInstance3D
var _cone_material: ShaderMaterial
var _mark_material: ShaderMaterial
var _bubble_material: ShaderMaterial
var _arms: Array[PackedInt32Array] = []
var _base_rotations: Dictionary = {}
var _slot := 0
var _team := Color.WHITE
var _level := "balanced"
var _shown_pos := Vector2.ZERO
var _shown_face := 0.0
var _was_alive := false
var _was_planted := false
var _seen_hit := Model.NEVER
var _seen_strike := Model.NEVER
var _struck := Model.NEVER
var _stop := 0.0
var _stagger := 0.0
var _knock := Vector2.ZERO
var _lunge := 0.0
var _out_age := -1.0
var _fall_from := Vector2.ZERO
var _fall_dir := Vector2.ZERO
var _fall_speed := 0.0
var _landed := false
var _drop_age := 99.0
var _touched := true
var _flash := 0.0
var _clip_hold := ""
var _robot_level := "balanced"
var _hero := false

func setup(slot: int) -> void:
	_slot = slot
	_team = UI.colors[slot]
	robot = Runner.new()
	robot.scale = Vector3.ONE * SCALE
	add_child(robot)
	robot.setup(_team)
	for side in ["Left", "Right"]:
		var indices := PackedInt32Array()
		for joint in ["Arm", "ForeArm", "Hand"]:
			indices.append(robot.skeleton.find_bone(side + joint))
		if not indices.has(-1):
			_arms.append(indices)
	_cone_material = Art.shader_material(ATTACK, {
		"reach": Model.SHOVE_RANGE, "half_angle": Model.HALF_ANGLE, "ring": Model.RADIUS})
	_cone_material.render_priority = 1
	_mark_material = Art.shader_material(MARKS)
	_bubble_material = Art.shader_material(BUBBLE)
	_cone = _plane(Vector2(4.0, 4.0), _cone_material)
	_mark = _plane(Vector2(2.9, 2.9), _mark_material)
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 18
	sphere.rings = 9
	_bubble = MeshInstance3D.new()
	_bubble.mesh = sphere
	_bubble.material_override = _bubble_material
	_bubble.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bubble.visible = false
	add_child(_bubble)

	_tag = Label3D.new()
	_tag.font = UI.display
	_tag.font_size = 32
	_tag.outline_size = 12
	_tag.pixel_size = 0.010
	_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_tag.outline_modulate = UI.OUTLINE
	_tag.no_depth_test = true
	add_child(_tag)
	_apply_team()

func _apply_team() -> void:
	robot.set_team_color(_team)
	_cone_material.set_shader_parameter("tint", _team.lightened(0.40))
	_mark_material.set_shader_parameter("tint", _team.lightened(0.32))
	_bubble_material.set_shader_parameter("tint", _team.lightened(0.35))
	_tag.modulate = _team.lightened(0.35)
	_tag.render_priority = -1

func _plane(size: Vector2, material: ShaderMaterial) -> MeshInstance3D:
	var quad := QuadMesh.new()
	quad.orientation = PlaneMesh.FACE_Y
	quad.size = size
	var graphic := MeshInstance3D.new()
	graphic.mesh = quad
	graphic.material_override = material
	graphic.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(graphic)
	return graphic

## `robot_level` is the mesh the runner skins (see arena.gd set_level()).
func set_level(level: String, robot_level: String) -> void:
	_level = level
	_robot_level = robot_level
	_hero = false
	robot.set_quality(robot_level, 0.7, false)

## The results winner fills the screen: on Low it keeps Balanced's mesh.
func hero(on: bool) -> void:
	if on == _hero:
		return
	_hero = on
	robot.set_quality(("balanced" if _robot_level == "low" else _robot_level) if on else _robot_level, 0.7, false)

## The team colour of this seat right now (players may pick colours).
func team() -> Color:
	return _team

## Where the robot is drawn on the ring (x, z), for popups and effects.
func shown_at() -> Vector2:
	return _shown_pos

func render(p: Dictionary, tick: int, delta: float, clock: float, fresh: bool,
		local: bool, identity: String, champion: bool, follow: bool) -> void:
	if UI.colors.size() > _slot and UI.colors[_slot] != _team:
		_team = UI.colors[_slot]
		_apply_team()
	var alive: bool = p.alive
	var at: Vector2 = p.pos
	var velocity: Vector2 = p.velocity
	if fresh:
		_reset(p, tick)

	# ---- events read from the seat row.
	if not fresh and not champion:
		var strike_at := int(p.strike_tick)
		if alive and strike_at != _seen_strike and strike_at > tick:
			_emit("windup", at, local)
		_seen_strike = strike_at
		if alive and strike_at <= tick and strike_at > tick - Model.SWING and strike_at != _struck:
			_struck = strike_at
			_lunge = 1.0
			_emit("strike", at + Vector2.from_angle(float(p.face)) * 0.8, local)
		var hit_at := int(p.hit_tick)
		if alive and hit_at != _seen_hit and hit_at > tick - Model.HIT_FLASH:
			var dir := velocity.normalized() if velocity.length() > 0.3 else -Vector2.from_angle(float(p.face))
			_knock = dir
			_stop = HIT_STOP
			_stagger = 1.0
			_flash = 1.0
			var event := _emit("hit", at - dir * 0.45, local)
			event.braced = _was_planted
			event.power = clampf(velocity.length() / Model.KNOCK_SPEED, 0.2, 1.2)
		_seen_hit = hit_at
		if alive and p.planted and not _was_planted and _was_alive:
			_emit("plant", at, local)
		if _was_alive and not alive:
			_begin_fall(at, velocity)
			_emit("out", _fall_from, local).scorer = int(p.get("last_credit", -1))
		elif alive and not _was_alive:
			_drop_age = 0.0
			_touched = false
			_out_age = -1.0
			_emit("drop", at, local)
	_was_planted = alive and bool(p.planted)

	# ---- position.
	_stop = maxf(0.0, _stop - delta)
	var held := _stop > 0.0
	var sharp := fresh or alive != _was_alive or not follow
	var ease := 1.0 if sharp else 1.0 - exp(-33.0 * delta)
	if alive and not held:
		# After a hit-stop the robot catches up fast: it reads as a launch.
		_shown_pos = _shown_pos.lerp(at, ease if _stagger < 0.9 or sharp else 1.0 - exp(-40.0 * delta))
	elif not alive and sharp:
		_shown_pos = at
	var eta := int(p.strike_tick) - tick
	var windup := alive and eta > 0
	var swing := alive and eta <= 0 and eta > -Model.SWING
	var facing_weight := 1.0 if windup or swing or sharp else 1.0 - exp(-24.0 * delta)
	_shown_face = lerp_angle(_shown_face, float(p.face), facing_weight)
	var heading := PI * 0.5 - _shown_face

	var guarded := alive and tick < int(p.guard_until)
	var planted: bool = alive and p.planted and not guarded
	var charge := clampf(1.0 - float(eta) / Model.WINDUP, 0.0, 1.0)
	var strike := 1.0 - clampf(float(-eta) / Model.SWING, 0.0, 1.0)
	var hit_glow := clampf(1.0 - float(tick - int(p.hit_tick)) / Model.HIT_FLASH, 0.0, 1.0)
	if not held:
		_stagger = maxf(0.0, _stagger - delta * 2.4)
		_lunge = maxf(0.0, _lunge - delta * 5.5)
		_flash = maxf(0.0, _flash - delta * 6.0)

	var lift := 0.0
	var spot := _shown_pos
	if not alive:
		_out_age = maxf(_out_age, 0.0) + (0.0 if fresh else delta)
		var t := _out_age
		var land_t := _land_time()
		var ride := minf(t, land_t)
		spot = _fall_from + _fall_dir * _fall_speed * (ride - ride * ride * 0.45)
		if spot.length() > MAT_LIMIT:
			spot = spot.normalized() * MAT_LIMIT
		if t < land_t:
			lift = FALL_HOP * t - FALL_GRAVITY * t * t
		else:
			# One small bounce on the mat, then lie there.
			var after := t - land_t
			lift = PIT_Y + maxf(0.0, 1.3 * after - 9.0 * after * after)
			if not _landed:
				_landed = true
				_emit("land", spot, local)
		_shown_pos = spot
	elif _drop_age < DROP_TIME + 0.2:
		_drop_age += delta
		var k := clampf(_drop_age / DROP_TIME, 0.0, 1.0)
		lift = DROP_HEIGHT * (1.0 - k) * (1.0 - k)
		if k >= 1.0 and not _touched:
			_touched = true
			_emit("touchdown", _shown_pos, local)

	var shown := alive or _out_age < GONE_AT
	robot.visible = shown
	var forward := Vector2.from_angle(_shown_face)
	var lunge_shift := forward * (0.34 * _lunge * _lunge - (0.12 * charge if windup else 0.0))
	var jitter := Vector2.ZERO
	if held:
		jitter = Vector2(sin(clock * 97.0), cos(clock * 113.0)) * 0.05
	robot.position = Vector3(spot.x + lunge_shift.x + jitter.x, lift, spot.y + lunge_shift.y + jitter.y)
	robot.rotation.y = heading
	robot.set_markers(alive and _drop_age >= DROP_TIME)
	robot.set_ring(local, charge if windup else 0.0)

	if robot.visible:
		_restore_arms()
		_animate(delta, held, alive, champion, windup, swing, planted, float(p.gait))
		var body: Node3D = robot.body
		var squash := 0.0
		if _drop_age < DROP_TIME + 0.2 and _drop_age >= DROP_TIME:
			squash = sin(clampf((_drop_age - DROP_TIME) / 0.2, 0.0, 1.0) * PI) * 0.22
		elif _drop_age < DROP_TIME:
			squash = -0.12
		squash += _flash * _flash * 0.14
		if windup:
			squash += 0.06 * charge
		body.scale = Vector3(1.0 + squash, 1.0 - squash, 1.0 + squash)
		var tilt_x := 0.0
		var tilt_z := 0.0
		if planted:
			tilt_x = 0.16
		if windup:
			tilt_x = -0.30 * charge
		if swing:
			tilt_x = 0.42 * strike
		if _stagger > 0.0:
			# Lean with the shove: the top of the robot goes where it was pushed.
			var along := _knock.dot(forward)
			var across := _knock.dot(forward.orthogonal())
			var amount := _stagger * _stagger * 0.55
			tilt_x += along * amount
			tilt_z += across * amount + sin(clock * 31.0) * 0.06 * _stagger
		if not alive:
			# Topple over the lip and land flat on the mat.
			var roll := clampf(_out_age / _land_time(), 0.0, 1.0)
			tilt_x = 1.45 * roll
			tilt_z = 0.35 * roll * (1.0 if _slot % 2 == 0 else -1.0)
		body.rotation.x = tilt_x
		body.rotation.z = tilt_z
		if windup or swing:
			_pose_palms(0.42 + charge * 0.58 if windup else strike, swing)
		elif planted:
			_pose_palms(0.55, false)
		var glow := 0.0
		if guarded:
			glow = 0.10 + 0.05 * sin(clock * 15.0)
		if _flash > 0.0:
			glow = maxf(glow, 0.55 * _flash)
		if not alive and _out_age > LIE_UNTIL:
			glow = (_out_age - LIE_UNTIL) / (GONE_AT - LIE_UNTIL) * 0.7
			var fade := 1.0 - clampf((_out_age - LIE_UNTIL) / (GONE_AT - LIE_UNTIL), 0.0, 1.0) * 0.6
			body.scale *= fade
		robot.material.set_shader_parameter("flash", glow)

	_cone.visible = windup or swing
	if _cone.visible:
		_cone.position = Vector3(_shown_pos.x, 0.033, _shown_pos.y)
		_cone.rotation.y = heading
		_cone_material.set_shader_parameter("charge", charge if windup else 1.0)
		_cone_material.set_shader_parameter("swing", strike if swing else 0.0)
	var settled := alive and _drop_age >= DROP_TIME
	_mark.visible = settled and (local or planted or guarded or hit_glow > 0.0)
	if _mark.visible:
		_mark.position = Vector3(_shown_pos.x, 0.047, _shown_pos.y)
		_mark.rotation.y = heading
		_mark_material.set_shader_parameter("planted", float(planted))
		_mark_material.set_shader_parameter("guarded", float(guarded))
		_mark_material.set_shader_parameter("hit", hit_glow)
		_mark_material.set_shader_parameter("clock", clock)
		_mark_material.set_shader_parameter("local_mark", float(local))
	_bubble.visible = guarded and not champion
	if _bubble.visible:
		var left := float(int(p.guard_until) - tick) / Model.GUARD
		var blink := 1.0 if left > 0.3 or int(clock * 18.0) % 2 == 0 else 0.25
		var grow := clampf(_drop_age / (DROP_TIME + 0.08), 0.2, 1.0)
		_bubble.position = Vector3(_shown_pos.x, lift + 0.82, _shown_pos.y)
		_bubble.scale = Vector3(0.95, 1.05, 0.95) * grow
		_bubble_material.set_shader_parameter("power", (0.55 + 0.45 * left) * blink)
		_bubble_material.set_shader_parameter("clock", clock)

	_tag.visible = alive and _drop_age >= DROP_TIME * 0.5
	if _tag.visible:
		_tag.text = identity if not identity.is_empty() else str(_slot + 1)
		_tag.position = Vector3(_shown_pos.x, lift + (4.15 if champion else (2.4 if local else 2.12)), _shown_pos.y)
		var priority := 2 if local else 0
		if _tag.render_priority != priority:
			_tag.render_priority = priority
			_tag.outline_render_priority = priority - 1
			_tag.pixel_size = 0.014 if local else 0.010
			_tag.modulate = UI.INK if local else _team.lightened(0.35)
	_was_alive = alive

func _reset(p: Dictionary, tick: int) -> void:
	_shown_pos = p.pos
	_shown_face = float(p.face)
	_was_alive = p.alive
	_was_planted = p.alive and bool(p.planted)
	_seen_hit = int(p.hit_tick)
	_seen_strike = int(p.strike_tick)
	_struck = int(p.strike_tick) if int(p.strike_tick) <= tick else Model.NEVER
	_stop = 0.0
	_stagger = 0.0
	_lunge = 0.0
	_flash = 0.0
	_drop_age = 99.0
	_touched = true
	_landed = true
	_out_age = -1.0 if p.alive else GONE_AT
	_clip_hold = ""

func _begin_fall(at: Vector2, velocity: Vector2) -> void:
	_out_age = 0.0
	_landed = false
	_fall_from = at
	# Fly outward even when the last push was mostly sideways.
	var outward := at.normalized() if at.length() > 0.01 else Vector2.RIGHT
	var dir := velocity.normalized() if velocity.length() > 0.2 else outward
	if dir.dot(outward) < 0.35:
		dir = (dir + outward * 1.2).normalized()
	_fall_dir = dir
	_fall_speed = clampf(velocity.length() * 0.55, 2.2, 5.2)
	_stop = 0.0

func _land_time() -> float:
	# FALL_HOP t - FALL_GRAVITY t^2 = PIT_Y
	return (FALL_HOP + sqrt(FALL_HOP * FALL_HOP - 4.0 * FALL_GRAVITY * PIT_Y)) / (2.0 * FALL_GRAVITY)

func _emit(kind: String, at: Vector2, local: bool) -> Dictionary:
	var event := {"kind": kind, "slot": _slot, "at": at, "local": local}
	if events.size() < 24:
		events.append(event)
	return event

func _animate(delta: float, held: bool, alive: bool, champion: bool, windup: bool, swing: bool,
		planted: bool, gait: float) -> void:
	var clip := "idle"
	var blend := 0.2
	var rate := 1.0
	if champion and alive:
		clip = "victory"
		blend = 0.25
	elif not alive:
		clip = "knockdown"
		blend = 0.06
		rate = 1.25
	elif _drop_age < DROP_TIME:
		clip = "jump"
		blend = 0.0
		rate = 0.0
	elif _stagger > 0.25:
		clip = "hit"
		blend = 0.05
		rate = 1.35
	elif windup or swing:
		clip = "idle"
		blend = 0.08
	elif planted:
		# A low, wide stance: the crouch clip held near its deepest frame.
		clip = "duck"
		blend = 0.12
		rate = 0.0
	elif gait > 2.6:
		clip = "run"
		blend = 0.14
		rate = clampf(gait / 4.4, 0.6, 1.25)
	elif gait > 0.48:
		clip = "jog"
		blend = 0.16
		rate = clampf(gait / 2.6, 0.7, 1.3)
	if clip != robot.clip:
		robot.play(clip, blend)
		if clip == "duck":
			robot.anim.seek(robot.anim.current_animation_length * 0.42, false)
		elif clip == "jump":
			robot.anim.seek(robot.anim.current_animation_length * 0.55, false)
	robot.anim.speed_scale = 0.0 if held else rate
	robot.anim.advance(delta)

func _restore_arms() -> void:
	for bone in _base_rotations:
		robot.skeleton.set_bone_pose_rotation(bone, _base_rotations[bone])
	_base_rotations.clear()

func _pose_palms(amount: float, punch: bool) -> void:
	for arm in _arms:
		var side := 1.0 if arm[0] == _arms[0][0] else -1.0
		var shoulder := Vector3(side * 0.19, -0.16, 1.0) if punch else Vector3(side * 0.46, -0.72, 0.46)
		var forearm := Vector3(-side * 0.12, 0.10, 1.0) if punch else Vector3(-side * 0.23, 0.75, 0.66)
		_aim_bone(arm[0], arm[1], shoulder, amount)
		_aim_bone(arm[1], arm[2], forearm, amount)

func _aim_bone(bone: int, child: int, goal: Vector3, amount: float) -> void:
	var skeleton: Skeleton3D = robot.skeleton
	var joint := skeleton.get_bone_global_pose(bone)
	var dir := (skeleton.get_bone_global_pose(child).origin - joint.origin).normalized()
	var turn := Quaternion(dir, goal.normalized())
	_base_rotations[bone] = skeleton.get_bone_pose_rotation(bone)
	joint.basis = Basis(Quaternion.IDENTITY.slerp(turn, amount)) * joint.basis
	skeleton.set_bone_global_pose(bone, joint)
