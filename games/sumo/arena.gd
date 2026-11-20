extends Node3D
## The Sumo hall: a raised clay dohyo with a straw-bale lip, a padded crash
## pit, tiered stands full of robot fans, corner posts with tassels and paper
## lanterns. Fighters (fighter.gd) report what happens each frame; this node
## turns it into shockwave rings, dust and sparks, popups, crowd reactions and
## camera shake, and hands the same events to module.gd for sound.
##
## All of it is presentation driven by the net v1 snapshot fields, so any
## host and guest pair draws the same round.

const Model = preload("res://games/sumo/model.gd")
const Fighter = preload("res://games/sumo/fighter.gd")
const Art = preload("res://scripts/arena_kit.gd")
const UI = preload("res://scripts/ui_kit.gd")

const SIDES := 128
const LIP := Model.RADIUS + 0.26
const DRUM_FOOT := LIP + 0.22
const MAT_EDGE := 9.35
const WALL_TOP := 0.5
const CAM_PITCH := 52.0
const CAM_SIZE := 14.0
const CAM_WIDTH := 15.6
const CAM_DROP := -0.42
const MAX_RINGS := 14
const MAX_POPUPS := 6
const SAND_TINT := Color("ffdfae")
const KEY_COLOR := Color("ffe3c2")
const FILL_COLOR := Color("a9c9ff")
const AMBIENT_COLOR := Color("ffe9d6")
const AMBIENT := 0.62
const POST_COLORS := [Color("2f8f66"), Color("a8343f"), Color("d9d0bd"), Color("34323d")]

const SAND := """
shader_type spatial;
render_mode unshaded, shadows_disabled;
uniform float edge;
uniform float lip;
uniform float alarm = 0.0;
varying vec2 at;
void vertex() { at = VERTEX.xz; }
void fragment() {
	float r = length(at);
	float a = atan(at.y, at.x);
	float aa = max(fwidth(r) * 0.66, 0.005);
	float apron = smoothstep(edge - 0.62 - aa, edge - 0.62 + aa, r);
	float outside = smoothstep(edge + 0.16 - aa, edge + 0.16 + aa, r);
	float weave = sin(at.y * 122.0 + sin(at.x * 44.0)) * sin(at.x * 99.0) * 0.022;
	weave *= 1.0 - smoothstep(0.025, 0.08, aa);
	float rake = sin(r * 30.0 + sin(a * 14.0) * 0.12) * 0.014;
	// A bright pool of light in the middle, falling off toward the lip.
	float pool = 1.0 - smoothstep(0.5, edge + 0.4, r);
	vec3 clay = mix(vec3(0.80, 0.63, 0.43), vec3(0.95, 0.80, 0.58), pool * pool);
	clay += rake + weave;
	vec3 band = mix(vec3(0.70, 0.38, 0.24), vec3(0.80, 0.47, 0.29), smoothstep(edge - 0.6, edge, r)) + weave * 0.6;
	float marks = smoothstep(0.83, 0.96, cos(a * 48.0))
		* smoothstep(edge - 0.45, edge - 0.41, r) * (1.0 - smoothstep(edge - 0.26, edge - 0.24, r));
	band = mix(band, vec3(0.98, 0.70, 0.44), marks * 0.7);
	// Contact shade just inside the bales, then the outer clay shoulder.
	band *= 1.0 - 0.28 * smoothstep(edge - 0.22, edge - 0.04, r) * (1.0 - outside);
	vec3 shoulder = vec3(0.62, 0.36, 0.23) * (1.0 - 0.2 * smoothstep(edge + 0.2, lip, r));
	vec3 col = mix(mix(clay, band, apron), shoulder, outside);
	// The last ten seconds: the edge band pulses hot.
	col = mix(col, vec3(1.0, 0.36, 0.25), alarm * apron * (1.0 - outside) * 0.55);
	ALBEDO = col;
}
"""

## The pit and the hall floor: padded indigo crash mats round the dohyo, a
## warm plank floor beyond the cushion wall, darkening toward the stands.
const FLOOR := """
shader_type spatial;
render_mode unshaded, shadows_disabled;
uniform float mat_edge;
uniform float drum;
uniform bool detail = true;
varying vec2 at;
void vertex() { at = VERTEX.xz; }
void fragment() {
	float r = length(at);
	float aa = max(fwidth(r), 0.01);
	float ringpos = (r - drum) / (mat_edge - drum);
	if (!detail) {
		// Low: the same colours without seams, stitching or planks.
		vec3 flat_pad = mix(vec3(0.10, 0.13, 0.30), vec3(0.15, 0.20, 0.41), sin(clamp(ringpos, 0.0, 1.0) * 3.14159));
		flat_pad *= mix(0.55, 1.0, smoothstep(drum, drum + 0.9, r));
		vec3 flat_wood = vec3(0.46, 0.27, 0.17) * (1.0 - 0.55 * smoothstep(10.0, 19.0, r));
		ALBEDO = mix(flat_pad, flat_wood, step(mat_edge, r));
	} else {
	float a = atan(at.y, at.x);
	// Mats: wedge-shaped pads with stitched seams and a soft pillow shade.
	float seg = fract(a / 6.2831853 * 20.0);
	float pillow = sin(seg * 3.14159) * sin(clamp(ringpos, 0.0, 1.0) * 3.14159);
	vec3 pad = mix(vec3(0.10, 0.13, 0.30), vec3(0.17, 0.22, 0.44), pillow);
	float seam = 1.0 - smoothstep(0.0, 0.035, min(seg, 1.0 - seg));
	pad *= 1.0 - seam * 0.35;
	float stripe = 1.0 - smoothstep(0.03, 0.03 + aa, abs(r - (mat_edge - 0.5)));
	pad = mix(pad, vec3(0.85, 0.72, 0.45), stripe * 0.55);
	// Contact shadow under the drum.
	pad *= mix(0.55, 1.0, smoothstep(drum, drum + 0.9, r));
	// Plank floor.
	vec2 plank = vec2(at.x * 1.6, at.y * 0.42 + floor(at.x * 1.6) * 0.37);
	float board = fract(plank.y);
	float tone = fract(sin(floor(plank.x) * 12.9898 + floor(plank.y) * 78.233) * 43758.5453);
	vec3 wood = mix(vec3(0.42, 0.24, 0.15), vec3(0.52, 0.31, 0.19), tone);
	float grain = sin(at.y * 9.0 + sin(at.x * 23.0) * 0.6) * 0.025;
	wood += grain;
	float gap = 1.0 - smoothstep(0.0, 0.04, min(fract(plank.x), 1.0 - fract(plank.x)));
	gap = max(gap, 1.0 - smoothstep(0.0, 0.025, min(board, 1.0 - board)));
	wood *= 1.0 - gap * 0.3;
	wood *= 1.0 - 0.55 * smoothstep(10.0, 19.0, r);
	ALBEDO = mix(pad, wood, smoothstep(mat_edge - aa, mat_edge + aa, r));
	}
}
"""

## Expanding shockwave rings on the floor, one instance each.
const RING := """
shader_type spatial;
render_mode unshaded, shadows_disabled, depth_draw_never, cull_disabled;
varying vec4 tint;
varying float inner;
void vertex() {
	tint = COLOR;
	inner = INSTANCE_CUSTOM.r;
}
void fragment() {
	float d = length(UV * 2.0 - 1.0);
	float aa = fwidth(d) * 1.5;
	float band = smoothstep(inner - aa, inner, d) * (1.0 - smoothstep(1.0 - aa, 1.0, d));
	ALBEDO = tint.rgb;
	ALPHA = band * tint.a;
}
"""

## Robot fans. Each instance bobs on its own phase; `cheer` makes them jump.
const CROWD := """
shader_type spatial;
render_mode unshaded, shadows_disabled;
uniform float clock = 0.0;
uniform float cheer = 0.0;
uniform bool moving = true;
varying vec3 shade;
void vertex() {
	vec4 data = INSTANCE_CUSTOM;
	float hop = 0.0;
	if (moving) {
		float beat = sin(clock * data.g + data.r * 6.2831);
		hop = max(beat, 0.0) * (0.035 + cheer * 0.26 * data.b);
	}
	VERTEX.y += hop;
	vec3 n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	float light = 0.5 + 0.42 * max(dot(n, normalize(vec3(-0.35, 0.85, 0.4))), 0.0) + 0.1 * n.y;
	shade = pow(COLOR.rgb, vec3(2.2)) * light;
}
void fragment() {
	ALBEDO = shade;
}
"""

var camera: Camera3D
var local_mask := 0
var show_identities := false
var client_motion := false
## What happened since module.gd last looked: fighter events plus "go".
var events: Array = []

var _menu := true
var _inset := 0.0
var _clock := 0.0
var _level := "balanced"
var _software := false
var _fighters: Array[Fighter] = []
var _state: RefCounted
var _champion := -1
var _finish_age := 0.0
var _phase := ""
var _shake := 0.0
var _cheer := 0.0
var _base_h := 0.0
var _base_v := 0.0
var _key: DirectionalLight3D
var _fill: DirectionalLight3D
var _room: Environment
var _solid: ShaderMaterial
var _glow: ShaderMaterial
var _sand: ShaderMaterial
var _floor: ShaderMaterial
var _crowd: ShaderMaterial
var _rings: MultiMesh
var _ring_data: Array[Dictionary] = []
var _popups: Array[Dictionary] = []
var _dust: Array[CPUParticles3D] = []
var _sparks: Array[CPUParticles3D] = []
var _cursor := {"dust": 0, "spark": 0}
var _skid := PackedFloat32Array([0, 0, 0, 0, 0, 0])
var _confetti_clock := 0.0
var _own_slot := -1

func _ready() -> void:
	UI.setup()
	_software = _is_software(RenderingServer.get_video_adapter_name())
	_build_camera()
	_build_hall()
	_build_crowd()
	for i in Model.SEATS:
		var fighter := Fighter.new()
		fighter.name = "Robot%d" % (i + 1)
		add_child(fighter)
		fighter.setup(i)
		_fighters.append(fighter)
	_build_effects()
	set_level(_level)
	get_viewport().size_changed.connect(_frame_camera)
	_frame_camera()

static func _is_software(adapter_name: String) -> bool:
	var adapter := adapter_name.to_lower()
	for part in ["llvmpipe", "softpipe", "swiftshader", "lavapipe", "software", "microsoft basic render", "gdi generic"]:
		if part in adapter:
			return true
	return false

func set_menu(on: bool) -> void:
	_menu = on
	show_identities = false
	_shake = 0.0
	_frame_camera()

func set_inset(value: float) -> void:
	_inset = clampf(value, 0.0, 0.83)
	_frame_camera()

## Low bakes the two lights into the scenery (any lit material costs a Pi 4
## several ms), draws the pit and floor without seams or planks, and skins the
## lightest robot. A software rasteriser on Low also hides the fans and
## spawns fewer particles. Balanced and High light the scenery for real; High
## skins the full robot mesh.
func set_level(value: String) -> void:
	_level = value
	var low := value == "low"
	if _solid != null:
		_solid.shader = Art.shader(Art.SOLID_BAKED_SHADER if low else Art.SOLID_SHADER)
		if low:
			_bake_light(_solid)
		_solid.set_shader_parameter("bounce", Color("ffb98a"))
		_solid.set_shader_parameter("bounce_power", 0.22)
	if _floor != null:
		_floor.set_shader_parameter("detail", not low)
	if _crowd != null:
		_crowd.set_shader_parameter("moving", not (low and _software))
		# A software rasteriser draws every fan on the CPU: Low there keeps the
		# empty stands, as Spin Cycle keeps its lite scenery.
		get_node("Crowd").visible = not (low and _software)
	# Sumo has always skinned the lightest robot on Low; old LAN PCs keep it.
	for fighter in _fighters:
		fighter.set_level(value, value)
	var burst := 6 if low and _software else (9 if low else 12)
	for p in _dust:
		p.amount = burst
	for p in _sparks:
		p.amount = burst + 4

func celebrate(slot: int) -> void:
	_champion = slot
	_confetti_clock = 0.0
	_frame_camera()

# ------------------------------------------------------------------ build

func _build_camera() -> void:
	_room = Environment.new()
	_room.background_mode = Environment.BG_COLOR
	_room.background_color = Color("1b1320")
	_room.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_room.ambient_light_color = AMBIENT_COLOR
	_room.ambient_light_energy = AMBIENT
	_room.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	camera = Camera3D.new()
	camera.environment = _room
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.near = 0.5
	camera.far = 90.0
	add_child(camera)
	var pitch := deg_to_rad(CAM_PITCH)
	camera.position = Vector3(0, sin(pitch), cos(pitch)) * 40.0
	camera.look_at(Vector3.ZERO)
	_key = DirectionalLight3D.new()
	_key.light_color = KEY_COLOR
	_key.light_energy = 1.18
	add_child(_key)
	_key.look_at_from_position(Vector3(-0.45, 0.85, 0.5) * 10.0, Vector3.ZERO)
	_fill = DirectionalLight3D.new()
	_fill.light_color = FILL_COLOR
	_fill.light_energy = 0.38
	_fill.light_specular = 0.0
	add_child(_fill)
	_fill.look_at_from_position(Vector3(0.7, 0.35, -0.4) * 10.0, Vector3.ZERO)

func _bake_light(mat: ShaderMaterial) -> void:
	var lights := [_key, _fill]
	var names := ["key", "fill"]
	for i in 2:
		var light: DirectionalLight3D = lights[i]
		var c := light.light_color.srgb_to_linear() * light.light_energy
		mat.set_shader_parameter(names[i] + "_dir", light.global_transform.basis.z.normalized())
		mat.set_shader_parameter(names[i] + "_light", Vector3(c.r, c.g, c.b))
	mat.set_shader_parameter("up_light", Vector3.ZERO)
	var amb := AMBIENT_COLOR.srgb_to_linear() * AMBIENT
	mat.set_shader_parameter("ambient_light", Vector3(amb.r, amb.g, amb.b))
	mat.set_shader_parameter("fog_color", Vector4.ZERO)

func _frame_camera() -> void:
	if camera == null:
		return
	var screen := get_viewport().get_visible_rect().size
	var aspect := screen.x / maxf(screen.y, 1.0)
	if _champion >= 0 and _menu:
		# Results: close on the winner, centred in the space beside the menu.
		camera.size = maxf(9.6, 8.0 / maxf((1.0 - _inset) * aspect, 0.12))
		_base_h = -_inset * camera.size * aspect * 0.5
		_base_v = 1.25
	elif _menu:
		camera.size = maxf(15.6, 13.6 / maxf((1.0 - _inset) * aspect, 0.12))
		_base_h = -_inset * camera.size * aspect * 0.5
		_base_v = -0.2
	else:
		camera.size = maxf(CAM_SIZE, CAM_WIDTH / maxf(aspect, 0.12))
		_base_h = 0.0
		_base_v = CAM_DROP * camera.size / CAM_SIZE
	_apply_shake()

func _apply_shake() -> void:
	var jolt := Vector2(sin(_clock * 71.0), sin(_clock * 93.0 + 1.3)) * minf(_shake, 1.2) * 0.16
	camera.h_offset = _base_h + jolt.x
	camera.v_offset = _base_v + jolt.y

func _point(radius: float, height: float, angle: float) -> Vector3:
	return Vector3(cos(angle) * radius, height, sin(angle) * radius)

func _band(batch: Art.Batch, key: String, outer_low: float, low: float, outer_high: float,
		high: float, from: float, to: float, paint: Color) -> void:
	batch.quad(key, _point(outer_low, low, from), _point(outer_low, low, to),
		_point(outer_high, high, to), _point(outer_high, high, from), _point(1.0, 0.0, (from + to) * 0.5), paint)

func _build_hall() -> void:
	var r := Model.RADIUS
	var pit := Fighter.PIT_Y
	var batch := Art.Batch.new()
	# The clay top, cut a little past the scoring radius so the bales sit on it.
	for i in SIDES:
		var a := i * TAU / SIDES
		var b := (i + 1) * TAU / SIDES
		batch.tri("sand", Vector3.ZERO, _point(LIP, 0.0, a), _point(LIP, 0.0, b), Vector3.UP, Color.WHITE)
		# A clay drum with a rounded shoulder and a dark lacquered plinth.
		_band(batch, "solid", LIP + 0.07, -0.08, LIP, 0.0, a, b, Color("c98257"))
		_band(batch, "solid", LIP + 0.10, -0.86, LIP + 0.07, -0.08, a, b, Color("b5683f") if i % 8 else Color("a85f3a"))
		_band(batch, "solid", DRUM_FOOT, -0.98, LIP + 0.10, -0.86, a, b, Color("6b3324"))
		_band(batch, "solid", DRUM_FOOT, pit, DRUM_FOOT, -0.98, a, b, Color("4a2219"))
		if i % 4 == 0:
			_band(batch, "glow", DRUM_FOOT + 0.005, -1.16, DRUM_FOOT + 0.005, -1.10, a, b + TAU / SIDES * 2.0, Color("ffc46b"))
	# The straw-bale lip. Four bales sit a step outward, as on a real ring.
	var bales := 40
	for i in bales:
		var a := (i + 0.5) * TAU / bales
		var out := 0.2 if i % 10 == 0 else 0.0
		var pose := Transform3D(Basis(Vector3.UP, PI * 0.5 - a), _point(r + 0.1 + out, 0.055, a))
		var straw := Color("e4cf9c") if i % 2 else Color("dcc591")
		batch.box("solid", pose, Vector3(TAU * (r + 0.1) / bales + (0.0 if out == 0.0 else -0.05), 0.13, 0.24), 0.055, straw)
		for tie in [-0.3, 0.3]:
			batch.box("solid", pose.translated_local(Vector3(tie, 0, 0)), Vector3(0.035, 0.135, 0.25), 0.012, Color("b39a68"))
	# The shikiri lines, parallel to the entry axis.
	for side in [-1.0, 1.0]:
		var pos := Vector3(side * 0.5, 0.006, 0.0)
		batch.box("solid", Transform3D(Basis.IDENTITY, pos), Vector3(0.11, 0.012, 1.5), 0.004, Color("fff3dc"))
	# Padded cushion wall round the pit, with a gilt cap.
	var wall := 72
	for i in wall:
		var a := i * TAU / wall
		var b := (i + 1) * TAU / wall
		var red := Color("85303a") if i % 2 else Color("7a2a34")
		_band(batch, "solid", MAT_EDGE, pit, MAT_EDGE, pit + WALL_TOP, a, b, red)
		batch.quad("solid", _point(MAT_EDGE, pit + WALL_TOP, a), _point(MAT_EDGE, pit + WALL_TOP, b),
			_point(MAT_EDGE + 0.45, pit + WALL_TOP, b), _point(MAT_EDGE + 0.45, pit + WALL_TOP, a), Vector3.UP, Color("b89452"))
	# Tiered stands, a ring at a time.
	for row in 4:
		var inner := MAT_EDGE + 0.45 + row * 1.05
		var top := pit + WALL_TOP + 0.05 + row * 0.55
		for i in 96:
			var a := i * TAU / 96.0
			var b := (i + 1) * TAU / 96.0
			var tone := Color("43262a").lightened(0.04 * (row % 2))
			batch.quad("solid", _point(inner, top, a), _point(inner, top, b), _point(inner + 1.05, top, b),
				_point(inner + 1.05, top, a), Vector3.UP, tone)
			_band(batch, "solid", inner, top - 0.55 if row > 0 else pit, inner, top, a, b, Color("2b1719"))
			# A strip of seat cushions along each tier.
			if i % 3 != 1:
				batch.quad("solid", _point(inner + 0.55, top + 0.02, a + 0.006), _point(inner + 0.55, top + 0.02, b - 0.006),
					_point(inner + 0.95, top + 0.02, b - 0.006), _point(inner + 0.95, top + 0.02, a + 0.006), Vector3.UP, Color("5d2a31"))
	# Corner posts wrapped in the four colours, each with a heavy tassel.
	for k in 4:
		var a := PI * 0.25 + k * PI * 0.5
		var base := _point(MAT_EDGE + 0.2, pit, a)
		var xf := Transform3D(Basis.IDENTITY, base)
		batch.prism("solid", xf, 0.3, 0.27, 0.3, 10, Color("2d1a17"))
		batch.prism("solid", xf.translated(Vector3(0, 0.3, 0)), 0.18, 0.18, 3.4, 12, POST_COLORS[k])
		for ring_y in [0.75, 3.2]:
			batch.prism("solid", xf.translated(Vector3(0, ring_y, 0)), 0.205, 0.205, 0.1, 12, Color("b89452"))
		var hang := base + _point(1.0, 0.0, a + PI) * 0.3 + Vector3(0, 2.9, 0)
		batch.prism("solid", Transform3D(Basis.IDENTITY, hang), 0.05, 0.05, 0.4, 6, Color("b89452"))
		batch.prism("solid", Transform3D(Basis.IDENTITY, hang - Vector3(0, 0.75, 0)), 0.24, 0.07, 0.75, 10, POST_COLORS[k].lightened(0.06))
	# Paper lanterns on short poles along the wall.
	for k in 12:
		var a := (k + 0.5) * TAU / 12.0
		var base := _point(MAT_EDGE + 0.22, pit + WALL_TOP, a)
		batch.prism("solid", Transform3D(Basis.IDENTITY, base), 0.04, 0.04, 0.75, 6, Color("2d1a17"))
		batch.prism("glow", Transform3D(Basis.IDENTITY, base + Vector3(0, 0.75, 0)), 0.2, 0.2, 0.42, 8, Color("ffcf7a"))
		batch.prism("solid", Transform3D(Basis.IDENTITY, base + Vector3(0, 1.17, 0)), 0.16, 0.1, 0.07, 8, Color("2d1a17"))

	_sand = Art.shader_material(SAND, {"edge": r, "lip": LIP})
	_solid = Art.shader_material(Art.SOLID_SHADER, {"bounce": Color("ffb98a"), "bounce_power": 0.22})
	_glow = Art.shader_material(Art.GLOW_SHADER, {"energy": 1.35})
	for part in batch.commit(self, {"sand": _sand, "solid": _solid, "glow": _glow}):
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var plane := PlaneMesh.new()
	plane.size = Vector2(80.0, 80.0)
	_floor = Art.shader_material(FLOOR, {"mat_edge": MAT_EDGE, "drum": DRUM_FOOT, "detail": true})
	var floor_mesh := MeshInstance3D.new()
	floor_mesh.mesh = plane
	floor_mesh.material_override = _floor
	floor_mesh.position.y = pit
	floor_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Drawn after the dohyo so the depth test skips what the ring covers.
	floor_mesh.sorting_offset = -20.0
	add_child(floor_mesh)

func _build_crowd() -> void:
	# One fan: a rounded body and a head with a glowing visor, ~40 triangles.
	var batch := Art.Batch.new()
	# Flat boxes: ~30 triangles a fan, a few hundred fans.
	batch.box("fan", Transform3D(Basis.IDENTITY, Vector3(0, 0.26, 0)), Vector3(0.5, 0.52, 0.38), 0.0, Color.WHITE)
	batch.box("fan", Transform3D(Basis.IDENTITY, Vector3(0, 0.72, 0)), Vector3(0.4, 0.34, 0.34), 0.0, Color.WHITE)
	batch.box("fan", Transform3D(Basis.IDENTITY, Vector3(0, 0.74, 0.17)), Vector3(0.3, 0.1, 0.02), 0.0, Color(0.16, 0.18, 0.26))
	var tool: SurfaceTool = batch.tools["fan"]
	var mesh := tool.commit()
	var rng := RandomNumberGenerator.new()
	rng.seed = 4404
	var spots: Array[Transform3D] = []
	var colors: Array[Color] = []
	var custom: Array[Color] = []
	var shirts := [Color("6b4a4e"), Color("5a5266"), Color("4e5a68"), Color("6a5a48"), Color("586250"),
		Color("74585e"), Color("7b7368"), Color("5e4640")]
	for row in 4:
		var radius := MAT_EDGE + 0.45 + row * 1.05 + 0.38
		var y := Fighter.PIT_Y + WALL_TOP + 0.05 + row * 0.55
		var count := int(TAU * radius / 0.78)
		for i in count:
			var a := (i + 0.5 * (row % 2)) * TAU / count
			# Aisles at the corner posts and a few empty seats.
			var aisle := absf(wrapf(a - PI * 0.25, -PI * 0.25, PI * 0.25))
			if aisle < 0.07 or rng.randf() < 0.12:
				continue
			var at := _point(radius + rng.randf_range(-0.06, 0.06), y, a)
			var basis := Basis(Vector3.UP, -a - PI * 0.5).scaled(Vector3.ONE * rng.randf_range(0.82, 1.0))
			spots.append(Transform3D(basis, at))
			var shirt: Color = shirts[rng.randi() % shirts.size()]
			colors.append(shirt.darkened(rng.randf_range(0.0, 0.3) + row * 0.04))
			custom.append(Color(rng.randf(), rng.randf_range(5.0, 8.0), rng.randf_range(0.5, 1.0), 0.0))
	var fans := MultiMesh.new()
	fans.transform_format = MultiMesh.TRANSFORM_3D
	fans.use_colors = true
	fans.use_custom_data = true
	fans.mesh = mesh
	fans.instance_count = spots.size()
	for i in spots.size():
		fans.set_instance_transform(i, spots[i])
		fans.set_instance_color(i, colors[i])
		fans.set_instance_custom_data(i, custom[i])
	_crowd = Art.shader_material(CROWD)
	var node := MultiMeshInstance3D.new()
	node.name = "Crowd"
	node.multimesh = fans
	node.material_override = _crowd
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.sorting_offset = -10.0
	add_child(node)

func _build_effects() -> void:
	var quad := QuadMesh.new()
	quad.orientation = PlaneMesh.FACE_Y
	quad.size = Vector2(2, 2)
	_rings = MultiMesh.new()
	_rings.transform_format = MultiMesh.TRANSFORM_3D
	_rings.use_colors = true
	_rings.use_custom_data = true
	_rings.mesh = quad
	_rings.instance_count = MAX_RINGS
	_rings.visible_instance_count = 0
	var ring_node := MultiMeshInstance3D.new()
	ring_node.multimesh = _rings
	ring_node.material_override = Art.shader_material(RING)
	ring_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring_node.custom_aabb = AABB(Vector3(-20, -3, -20), Vector3(40, 6, 40))
	add_child(ring_node)
	for n in MAX_POPUPS:
		var label := Label3D.new()
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true
		label.font = UI.display
		label.font_size = 64
		label.pixel_size = 0.0115
		label.outline_size = 16
		label.outline_modulate = UI.OUTLINE
		label.render_priority = 3
		label.outline_render_priority = 2
		label.visible = false
		add_child(label)
		_popups.append({"node": label, "life": 0.0, "span": 1.0, "rise": 1.0})
	var soft := GradientTexture2D.new()
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 1))
	ramp.set_color(1, Color(1, 1, 1, 0))
	soft.gradient = ramp
	soft.fill = GradientTexture2D.FILL_RADIAL
	soft.fill_from = Vector2(0.5, 0.5)
	soft.fill_to = Vector2(0.5, 0.0)
	soft.width = 32
	soft.height = 32
	for kind in ["dust", "spark"]:
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.vertex_color_use_as_albedo = true
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		mat.billboard_keep_scale = true
		mat.albedo_texture = soft
		if kind == "spark":
			mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		var mesh := QuadMesh.new()
		mesh.size = Vector2.ONE * (0.55 if kind == "dust" else 0.2)
		mesh.material = mat
		var fade := Gradient.new()
		fade.set_color(0, Color(1, 1, 1, 0.8))
		fade.set_color(1, Color(1, 1, 1, 0.0))
		var grow := Curve.new()
		grow.add_point(Vector2(0.0, 0.5 if kind == "dust" else 1.0))
		grow.add_point(Vector2(1.0, 1.4 if kind == "dust" else 0.15))
		for i in (10 if kind == "dust" else 6):
			var burst := CPUParticles3D.new()
			burst.mesh = mesh
			burst.emitting = false
			burst.one_shot = true
			burst.explosiveness = 0.9
			burst.amount = 12
			burst.lifetime = 0.55 if kind == "dust" else 0.38
			burst.direction = Vector3.UP
			burst.spread = 85.0 if kind == "dust" else 75.0
			burst.initial_velocity_min = 1.0 if kind == "dust" else 3.0
			burst.initial_velocity_max = 2.4 if kind == "dust" else 6.5
			burst.gravity = Vector3(0, -1.2, 0) if kind == "dust" else Vector3(0, -12.0, 0)
			burst.damping_min = 2.0 if kind == "dust" else 0.0
			burst.damping_max = 3.2 if kind == "dust" else 0.0
			burst.scale_amount_curve = grow
			burst.color_ramp = fade
			burst.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
			burst.emission_sphere_radius = 0.2
			burst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(burst)
			(_dust if kind == "dust" else _sparks).append(burst)

# ------------------------------------------------------------------ frame

func update_visuals(state: RefCounted, delta: float, own_slot: int = 0) -> void:
	_clock += delta
	_own_slot = own_slot
	var fresh := state != _state
	if fresh:
		_champion = -1 if state == null or state.phase != "finished" else _champion
		_finish_age = 0.0
		_clear_effects()
		_phase = "" if state == null else state.phase
	_state = state
	if state == null:
		_update_effects(delta)
		return
	if state.phase == "finished":
		_finish_age += delta
	elif _champion >= 0:
		_champion = -1
		_frame_camera()
	if not fresh and _phase == "countdown" and state.phase == "running":
		_ring(Vector2.ZERO, 0.02, Color(1.0, 0.92, 0.7, 0.9), 0.5, 6.4, 0.7, 0.9)
		_cheer = maxf(_cheer, 0.7)
		_queue({"kind": "go"})
	_phase = state.phase
	var render_tick: int = state.tick + roundi(_finish_age * Model.HZ)
	for i in _fighters.size():
		var fighter := _fighters[i]
		var p: Dictionary = state.players[i]
		var victory := i == _champion
		fighter.visible = p.active and (_champion < 0 or victory)
		if not fighter.visible:
			fighter.events.clear()
			continue
		var own := not _menu and not victory and (i == own_slot or (local_mask & (1 << i)) != 0)
		var tag := ""
		if victory:
			p = {"alive": true, "pos": Vector2.ZERO, "velocity": Vector2.ZERO,
				"face": PI * 0.5, "gait": 0.0, "planted": false,
				"strike_tick": Model.NEVER, "respawn_tick": Model.NEVER,
				"guard_until": 0, "hit_tick": Model.NEVER}
			tag = str(state.players[i].name)
		elif show_identities:
			tag = "%d  %s" % [i + 1, p.name]
		elif own:
			tag = "YOU  %d" % (i + 1) if local_mask == 0 else "P%d" % (i + 1)
		fighter.robot.scale = Vector3.ONE * Fighter.SCALE * (1.9 if victory else 1.0)
		fighter.hero(victory)
		fighter.render(p, render_tick, delta, _clock, fresh, own, tag, victory, client_motion)
		for event in fighter.events:
			_react(event, state)
		fighter.events.clear()
		# Skid dust while a shove carries a robot across the clay.
		if p.alive and (p.velocity as Vector2).length() > 6.5:
			_skid[i] -= delta
			if _skid[i] <= 0.0:
				_skid[i] = 0.16 if _level == "low" else 0.08
				var at := fighter.shown_at()
				_burst("dust", Vector3(at.x, 0.05, at.y), SAND_TINT, 0.5)
	var ending: bool = state.phase == "running" and state.remaining() <= 10.0
	_sand.set_shader_parameter("alarm", (0.5 + 0.5 * sin(_clock * 7.0)) if ending else 0.0)
	_cheer = maxf(_cheer - delta * 0.45, 0.35 if ending else 0.0)
	if _champion >= 0:
		_cheer = 1.0
		_confetti_clock -= delta
		if _confetti_clock <= 0.0:
			_confetti_clock = 0.55
			var spot := Vector2(randf_range(-1.6, 1.6), randf_range(-1.2, 0.6))
			_burst("spark", Vector3(spot.x, 2.6, spot.y), _fighters[_champion].team().lightened(0.3), 1.0)
			_ring(Vector2.ZERO, 0.03, _fighters[_champion].team(), 0.6, 4.6, 1.1, 0.88)
	_crowd.set_shader_parameter("clock", _clock)
	_crowd.set_shader_parameter("cheer", _cheer)
	_shake = maxf(0.0, _shake - delta * 3.6)
	_update_effects(delta)
	_apply_shake()

func _queue(event: Dictionary) -> void:
	if events.size() < 32:
		events.append(event)

## One fighter event: effects here, sound in module.gd.
func _react(event: Dictionary, state: RefCounted) -> void:
	_queue(event)
	var at: Vector2 = event.at
	var slot: int = event.slot
	var team := _fighters[slot].team()
	var mine: bool = event.local
	match event.kind:
		"strike":
			_burst("dust", Vector3(at.x, 0.85, at.y), Color(1.0, 0.98, 0.92), 0.45)
		"hit":
			var power: float = event.power
			_burst("spark", Vector3(at.x, 0.95, at.y), Color(1.0, 0.86, 0.5), 1.0)
			_burst("dust", Vector3(at.x, 0.06, at.y), SAND_TINT, 0.8)
			_ring(at, 0.04, Color(1.0, 0.97, 0.88, 0.8), 0.25, 1.1 + power * 0.7, 0.3, 0.8)
			if event.braced:
				_ring(at, 0.05, Color(0.64, 0.9, 0.86, 0.9), 0.5, 1.4, 0.4, 0.8)
				if mine:
					_popup("BRACED!", Vector3(at.x, 2.9, at.y), Color("a4e5dc"), 0.7, 0.62)
			if not _menu:
				_shake += (0.42 if mine or _attacker_local(state, slot) else 0.16) * power
		"plant":
			_burst("dust", Vector3(at.x, 0.04, at.y), SAND_TINT, 0.35)
		"out":
			var scorer: int = event.scorer
			var color := SAND_TINT if scorer < 0 else _fighters[scorer].team().lightened(0.25)
			_popup("RING OUT!", Vector3(at.x * 0.92, 1.6, at.y * 0.92), color, 1.1, 1.0)
			if scorer >= 0 and scorer < _fighters.size():
				var winner := _fighters[scorer].shown_at()
				_popup("+1", Vector3(winner.x, 2.9, winner.y), color, 1.0, 1.05)
				_ring(winner, 0.05, color, 0.4, 1.7, 0.55, 0.8)
			_burst("dust", Vector3(at.x, 0.1, at.y), SAND_TINT, 0.9)
			_cheer = 1.0
			if not _menu:
				_shake += 0.32
		"land":
			_burst("dust", Vector3(at.x, Fighter.PIT_Y + 0.1, at.y), Color(0.75, 0.8, 1.0), 1.0)
			_ring(at, Fighter.PIT_Y + 0.03, Color(0.85, 0.9, 1.0, 0.9), 0.4, 2.4, 0.5, 0.8)
			if not _menu:
				_shake += 0.5 if mine else 0.24
		"touchdown":
			_burst("dust", Vector3(at.x, 0.06, at.y), SAND_TINT, 0.8)
			_ring(at, 0.05, team.lightened(0.3), 0.3, 1.9, 0.45, 0.78)
			if not _menu and mine:
				_shake += 0.18

func _attacker_local(state: RefCounted, victim: int) -> bool:
	# The shove's owner is not in the snapshot; any local fighter whose swing
	# is live right now and who stands close counts.
	var at: Vector2 = state.players[victim].pos
	for i in _fighters.size():
		if i == victim or not _is_local(i):
			continue
		var p: Dictionary = state.players[i]
		var eta: int = int(p.strike_tick) - int(state.tick)
		if p.alive and eta <= 0 and eta > -Model.SWING and (p.pos as Vector2).distance_to(at) < Model.SHOVE_RANGE + 1.2:
			return true
	return false

func _is_local(slot: int) -> bool:
	return not _menu and (local_mask & (1 << slot) != 0 or (local_mask == 0 and _own_slot == slot))

# ------------------------------------------------------------------ effects

func _clear_effects() -> void:
	_ring_data.clear()
	_rings.visible_instance_count = 0
	for popup in _popups:
		popup.life = 0.0
		popup.node.visible = false
	_shake = 0.0
	_cheer = 0.0

func _burst(kind: String, at: Vector3, tint: Color, size: float) -> void:
	var pool: Array[CPUParticles3D] = _dust if kind == "dust" else _sparks
	var burst: CPUParticles3D = pool[_cursor[kind] % pool.size()]
	_cursor[kind] += 1
	burst.position = at
	burst.color = tint
	burst.scale = Vector3.ONE * size
	burst.restart()
	burst.emitting = true

func _ring(at: Vector2, y: float, color: Color, from: float, to: float, life: float, inner: float) -> void:
	if _ring_data.size() >= MAX_RINGS:
		_ring_data.pop_front()
	_ring_data.append({"at": Vector3(at.x, y, at.y), "color": color, "from": from, "to": to,
		"life": life, "age": 0.0, "inner": inner})

func _popup(text: String, at: Vector3, color: Color, life: float, size: float) -> void:
	var pick: Dictionary = _popups[0]
	for popup in _popups:
		if popup.life <= 0.0:
			pick = popup
			break
		if popup.life < pick.life:
			pick = popup
	# Simultaneous calls (a double ring-out) stack on screen instead of
	# overprinting. Widths are estimated from the text in world units.
	var per_unit := get_viewport().get_visible_rect().size.y / maxf(camera.size, 0.1)
	for n in 5:
		var clear := true
		var here := camera.unproject_position(at)
		for popup in _popups:
			if popup == pick or popup.life <= 0.0:
				continue
			var other: Label3D = popup.node
			var there := camera.unproject_position(other.position)
			var reach := (text.length() * size + other.text.length() * float(popup.size)) * 0.25 * per_unit
			if absf(there.x - here.x) < reach and absf(there.y - here.y) < 0.75 * per_unit * maxf(size, float(popup.size)):
				clear = false
		if clear:
			break
		at.y += 0.75
	var label: Label3D = pick.node
	label.text = text
	label.position = at
	label.modulate = color
	label.scale = Vector3.ONE * size * 1.35
	label.visible = true
	pick.life = life
	pick.span = life
	pick.size = size

func _update_effects(delta: float) -> void:
	var shown := 0
	var keep: Array[Dictionary] = []
	for ring in _ring_data:
		ring.age += delta
		var t: float = ring.age / ring.life
		if t >= 1.0:
			continue
		keep.append(ring)
		var grow := 1.0 - (1.0 - t) * (1.0 - t)
		var radius := lerpf(ring.from, ring.to, grow)
		var color: Color = ring.color
		color.a *= 1.0 - t
		_rings.set_instance_transform(shown, Transform3D(Basis.from_scale(Vector3(radius, 1.0, radius)), ring.at))
		_rings.set_instance_color(shown, color)
		_rings.set_instance_custom_data(shown, Color(ring.inner, 0, 0, 0))
		shown += 1
	_ring_data = keep
	_rings.visible_instance_count = shown
	for popup in _popups:
		if popup.life <= 0.0:
			continue
		popup.life -= delta
		var label: Label3D = popup.node
		if popup.life <= 0.0:
			label.visible = false
			continue
		var t: float = 1.0 - popup.life / popup.span
		# Pop in big, settle, then drift up and fade.
		var punch := 1.0 + 0.35 * maxf(0.0, 1.0 - t * 6.0)
		label.scale = Vector3.ONE * popup.size * punch
		label.position.y += delta * 0.9
		label.modulate.a = clampf((1.0 - t) * 2.4, 0.0, 1.0)
		label.outline_modulate.a = label.modulate.a
