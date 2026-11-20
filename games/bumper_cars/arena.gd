extends Node3D
## A plank dock with a marquee rim, floating on a dusk lake. Robot drivers sit
## in the bumper cars. Everything here is presentation: it reads the host's
## synchronized state (positions, velocities, boost timers, ring level, hit
## and knockout counters) and turns the changes into motion and effects, so
## guests on any build see the same round.
##
## Falls, splashes and sinking rings run on local animation clocks so they
## keep moving between snapshots and under the finish call-out.

const Model = preload("res://games/bumper_cars/model.gd")
const Kit = preload("res://scripts/ui_kit.gd")
const RunnerVisual = preload("res://scripts/runner_visual.gd")
const CAR_PATH := "res://games/bumper_cars/assets/bumper_car.glb"
## The GLB's hood points along +X. The simulation drives along -Z at heading 0.
const CAR_FRONT_FIX := PI / 2.0
## Cars are drawn a little larger than their collision disc so the bumpers
## meet, and squash, when the simulation says they touch.
const CAR_SCALE := 1.18
const CAR_DIAMETER := Model.BODY_RADIUS * 2.0 * CAR_SCALE
const DRIVER_SCALE := 0.74
const DRIVER_SEAT := Vector3(0.0, -0.03, 0.16)
const POLE_BASE := Vector3(0.0, 0.42, 0.74)
const POLE_HEIGHT := 1.02
const SELF_LIGHT := 0.22
const WATER_Y := -1.55
const WATER_HIT := 0.47
const RING_SINK := 1.6
const RUMBLE := 1.1
const SEGMENTS := 96
const RIM := 0.44
const CAM_PITCH := 41.0
const CAM_DISTANCE := 44.0
const MIN_VIEW := 6.4
const POSTS := 14
const POST_RADIUS := 16.7
const SPARK_POOL := 6
const FLASH_POOL := 6
const POPUPS := 4

const WOOD := [Color("a89a88"), Color("9e907f"), Color("b0a391"), Color("978978"), Color("a69684")]
const SEAM := Color("5d5247")
const LIP := Color("1d2a33")
const PILING := Color("5a4636")
const EDGE_PAINT := Color("ff6a3d")
const RIM_REST := Color("d9cbb2")
const WALL_TRIM := Color("b5523a")
const CREAM := Color("fff0d2")
const ORANGE := Color("ff9c58")
const WARNING_LIGHT := Color("ffe7ad")
const WARNING_DARK := Color("2a2026")
const SPARK := Color("fff1b8")
const FOAM := Color(0.86, 1.0, 0.96)

const WATER_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform float clock = 0.0;
uniform float edge_radius = 14.0;
uniform float sunk_radius = 0.0;
uniform float alarm = 0.0;
uniform bool detail = true;
varying vec2 water_pos;

void vertex() {
	water_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	vec2 p = water_pos;
	float r = length(p);
	float tide = sin(p.y * 1.6 + sin(p.x * 0.55 - clock * 0.41) * 1.3 + clock * 1.1);
	float chop = sin(p.y * 2.3 - p.x * 0.85 + clock * 0.8);
	float light = smoothstep(0.45, 1.0, tide * 0.7 + chop * 0.3);
	vec3 ink = mix(vec3(0.035, 0.13, 0.22), vec3(0.075, 0.31, 0.36),
		clamp(0.6 - p.y * 0.022, 0.0, 1.0));
	ink += vec3(0.05, 0.10, 0.105) * light;
	// Warm light spilling off the dock's bulbs.
	float near = exp(-max(r - edge_radius, 0.0) * 0.32);
	ink += vec3(0.06, 0.05, 0.03) * near * (0.75 + 0.25 * sin(clock * 2.3));
	if (detail) {
		float flare = exp(-abs(p.x + p.y * 0.39 + 9.0) * 0.24);
		flare *= smoothstep(2.0, 22.0, -p.y) * smoothstep(0.54, 0.95, tide);
		ink += vec3(0.36, 0.2, 0.09) * flare;
		ink += vec3(0.03, 0.065, 0.056) * smoothstep(0.67, 1.0,
			sin(p.y * 4.8 + sin(p.x * 0.73) * 1.7 - clock * 0.66));
		float glint = sin(p.x * 3.1 + clock * 1.7) * sin(p.y * 2.7 - clock * 1.3);
		ink += vec3(0.32, 0.38, 0.34) * smoothstep(0.93, 1.0, glint) * near;
	}
	// The sunken rings stay visible as a dark shape under the surface.
	float sunk = step(edge_radius + 0.2, r) * (1.0 - smoothstep(sunk_radius - 0.4, sunk_radius + 0.3, r));
	float seams = smoothstep(0.82, 1.0, sin(r * 2.71) * 0.5 + 0.5);
	ink = mix(ink, ink * 0.66 + vec3(0.0, 0.025, 0.03) * seams, sunk * 0.8);
	// Contact shadow of the dock, thrown toward the camera by the low sun.
	float dock = 1.0 - smoothstep(edge_radius - 0.2, edge_radius + 1.3, length(p - vec2(0.35, 0.9)));
	ink *= 1.0 - 0.3 * dock;
	// Foam laps the dock's wall.
	float edge = r - edge_radius;
	float around = atan(p.y, p.x);
	float reach = 0.42 + 0.16 * sin(around * 23.0 + clock * 1.7) + 0.12 * sin(around * 9.0 - clock * 1.1);
	float foam = (1.0 - smoothstep(0.0, reach, edge)) * step(-0.05, edge);
	foam *= 0.6 + 0.4 * sin(edge * 15.0 - clock * 3.2);
	ink = mix(ink, vec3(0.78, 0.96, 0.92), clamp(foam, 0.0, 1.0) * 0.72);
	ink = mix(ink, vec3(0.55, 0.16, 0.08), alarm * near * 0.35);
	ALBEDO = ink;
}
"""

## Marquee bulbs. Custom data: r = chase phase (0, 1/3, 2/3), g = parity,
## b = palette index for the string lights.
const BULB_SHADER := """
shader_type spatial;
render_mode unshaded;
uniform float clock = 0.0;
uniform float lit = 1.0;
uniform float warn = 0.0;
uniform float speed = 2.2;
uniform bool palette = false;
varying vec4 data;

void vertex() {
	data = INSTANCE_CUSTOM;
}

void fragment() {
	float chase = 0.5 + 0.5 * step(fract(data.r - clock * speed * 0.3333), 0.34);
	vec3 warm = vec3(1.0, 0.86, 0.55);
	if (palette) {
		int pick = int(data.b + 0.5);
		warm = pick == 0 ? vec3(1.0, 0.42, 0.32) : pick == 1 ? vec3(1.0, 0.85, 0.35)
			: pick == 2 ? vec3(0.45, 1.0, 0.72) : pick == 3 ? vec3(0.45, 0.8, 1.0) : vec3(1.0, 0.5, 0.85);
		chase = 0.72 + 0.28 * sin(clock * 2.6 + data.r * 19.0);
	}
	float flip = step(0.5, fract(clock * 3.4 + data.g * 0.5));
	vec3 alarm = mix(vec3(1.0, 0.28, 0.1), vec3(1.0, 0.93, 0.62), flip);
	vec3 on = mix(warm * chase * 1.15, alarm, warn);
	ALBEDO = mix(vec3(0.32, 0.27, 0.23), on, lit);
}
"""

const RING_FX_SHADER := """
shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled;
uniform vec3 tint : source_color = vec3(1.0);
uniform float alpha = 1.0;
uniform float inner = 0.72;
void fragment() {
	float d = length(UV * 2.0 - 1.0);
	float aa = fwidth(d) * 1.5;
	float band = smoothstep(inner - aa, inner, d) * (1.0 - smoothstep(1.0 - aa, 1.0, d));
	ALBEDO = tint;
	ALPHA = band * alpha;
}
"""

var camera: Camera3D
var local_mask := 0
var show_identities := false
var client_motion := false
var menu_mode := true
var level := "balanced"

var _inset := 0.0
var _clock := 0.0
var _radius: float = Model.RADII[0]
var _view_radius := _radius
var _focus := Vector2.ZERO
var _shake := 0.0
var _round: RefCounted
var _round_id := -1
var _last_elapsed := -1.0
var _champion := -1
var _confetti_round := -2
var _hits := 0
var _ring_seen := 0
var _rings: Array[Dictionary] = []
var _cars: Array[Dictionary] = []
var _buoys: Array[Node3D] = []
var _water: ShaderMaterial
var _fill: DirectionalLight3D
var _small_textures: Dictionary = {}
var _string_lights: ShaderMaterial
var _software := false
var _tints: Array[Color] = []

var _soft: GradientTexture2D
var _sparks: Array[CPUParticles3D] = []
var _spark_cursor := 0
var _puffs: Array[CPUParticles3D] = []
var _puff_cursor := 0
var _flashes: Array[Dictionary] = []
var _popups: Array[Dictionary] = []
var _confetti: CPUParticles3D
var _ring_spray: CPUParticles3D
var _spotlight: MeshInstance3D
var _spot_mat: ShaderMaterial

func _ready() -> void:
	Kit.setup()
	_software = _software_renderer(RenderingServer.get_video_adapter_name())
	_soft = _soft_texture()
	_build_camera()
	_build_water()
	_build_dock()
	_build_pilings()
	_build_buoys()
	_build_cars()
	_build_effects()
	_frame_camera()
	camera.make_current()

static func _software_renderer(adapter_name: String) -> bool:
	var adapter := adapter_name.to_lower()
	for part in ["llvmpipe", "softpipe", "swiftshader", "lavapipe", "software", "microsoft basic render", "gdi generic"]:
		if part in adapter:
			return true
	return false

func set_menu(on: bool) -> void:
	menu_mode = on
	show_identities = false
	_frame_camera()

func set_inset(value: float) -> void:
	_inset = clampf(value, 0.0, 0.8)
	_frame_camera()

## Low keeps every gameplay cue but drops droplets, ring spray, glints and
## halos, draws fewer sparks, and skins the lightest robot on a software
## rasteriser. A GPU on Low (a Raspberry Pi) keeps the full robot, as in
## Live Wire, where it measured no dearer than the light one.
func set_level(value: String) -> void:
	level = value
	if _water:
		_water.set_shader_parameter("detail", level != "low")
	if _fill:
		_fill.visible = level != "low"
	for v in _cars:
		v.driver.set_quality(_robot_level(), 0.0, false)
		var skin: ShaderMaterial = v.driver.material
		if not skin.has_meta("albedo"):
			skin.set_meta("albedo", skin.get_shader_parameter("albedo_tex"))
			skin.set_meta("mask", skin.get_shader_parameter("mask_tex"))
		var small := _software
		for key in ["albedo", "mask"]:
			var full: Texture2D = skin.get_meta(key)
			skin.set_shader_parameter(key + "_tex", _small_texture(full) if small else full)
		v.halo.visible = false
		for paint in v.paints:
			_car_quality(paint, level == "low")
	for burst in _sparks:
		burst.amount = 8 if level == "low" else 18

## A compressed 1K texture is decoded on every fetch by a software
## rasteriser. Low samples a small uncompressed copy instead.
func _small_texture(texture: Texture2D) -> Texture2D:
	if texture == null:
		return null
	if _small_textures.has(texture):
		return _small_textures[texture]
	var image := texture.get_image()
	var small: Texture2D = texture
	if image != null and not image.is_empty():
		image = image.duplicate()
		if image.is_compressed():
			image.decompress()
		image.resize(256, 256, Image.INTERPOLATE_BILINEAR)
		image.generate_mipmaps()
		small = ImageTexture.create_from_image(image)
	_small_textures[texture] = small
	return small

## The car model ships full PBR maps. On Low the paint keeps its albedo
## texture but lights per vertex without normal, metal or roughness maps,
## which, with the small texture, costs a software rasteriser about
## 10 ms less a frame than the full maps.
func _car_quality(paint: StandardMaterial3D, low: bool) -> void:
	var source: StandardMaterial3D = paint.get_meta("source")
	paint.normal_enabled = source.normal_enabled and not low
	paint.metallic = 0.0 if low else source.metallic
	paint.roughness = 0.55 if low else source.roughness
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX if low else source.shading_mode
	# A software rasteriser samples small copies at every level; a GPU keeps
	# the full maps above Low.
	var small := low or _software
	paint.albedo_texture = _small_texture(source.albedo_texture) if small else source.albedo_texture
	paint.metallic_texture = null if low else (_small_texture(source.metallic_texture) if small else source.metallic_texture)
	paint.roughness_texture = null if low else (_small_texture(source.roughness_texture) if small else source.roughness_texture)
	paint.normal_texture = _small_texture(source.normal_texture) if small else source.normal_texture

## The drivers are small on screen, so High skins Balanced's lighter robot.
func _robot_level() -> String:
	if level == "low":
		return "low" if _software else "high"
	return "balanced"

func celebrate(slot: int) -> void:
	_champion = slot

## What a car shows right now, for tests and tools.
func car_state(slot: int) -> Dictionary:
	var v: Dictionary = _cars[slot]
	return {"ready": v.ready, "boosting": v.flames.visible, "jolt": absf(float(v.jolt)),
		"in_water": float(v.out_clock) >= WATER_HIT, "driver_clip": v.driver.clip,
		"visible": v.car.visible, "lamp": v.lamp_mat.albedo_color}

func effects_active() -> Dictionary:
	var sparks := 0
	for burst in _sparks:
		sparks += int(burst.emitting)
	var popups := 0
	for popup in _popups:
		popups += int(float(popup.life) > 0.0)
	return {"sparks": sparks, "popups": popups, "shake": _shake, "confetti": _confetti.emitting}

# ------------------------------------------------------------------ build

func _build_camera() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("10273a")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("c9dfe8")
	environment.ambient_light_energy = 0.62
	camera = Camera3D.new()
	camera.environment = environment
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.near = 1.0
	camera.far = 110.0
	add_child(camera)
	_place_camera()
	var sun := DirectionalLight3D.new()
	sun.light_color = Color("ffd3a6")
	sun.light_energy = 1.25
	sun.rotation_degrees = Vector3(-46.0, -36.0, 0.0)
	add_child(sun)
	_fill = DirectionalLight3D.new()
	_fill.light_color = Color("8fd8ff")
	_fill.light_energy = 0.42
	_fill.rotation_degrees = Vector3(-30.0, 150.0, 0.0)
	add_child(_fill)

func _place_camera() -> void:
	var pitch := deg_to_rad(CAM_PITCH)
	var target := Vector3(_focus.x, 0.0, _focus.y)
	camera.position = target + Vector3(0.0, sin(pitch), cos(pitch)) * CAM_DISTANCE
	camera.look_at(target)

func _frame_camera() -> void:
	if camera == null or not is_inside_tree():
		return
	var screen := get_viewport().get_visible_rect().size
	var aspect := screen.x / maxf(screen.y, 1.0)
	var tall := 2.0 * sin(deg_to_rad(CAM_PITCH)) + 0.08
	if menu_mode:
		var menu_radius := maxf(_view_radius, 9.5)
		camera.size = maxf(29.0, (menu_radius + 1.35) * 2.0 / maxf((1.0 - _inset) * aspect, 0.1))
		camera.h_offset = -_inset * camera.size * aspect * 0.5
		camera.v_offset = 0.0
		return
	var padded := _view_radius + 1.25
	var room := clampf((screen.y - 250.0) / maxf(screen.y, 1.0), 0.58, 0.8)
	camera.size = maxf(padded * 2.0 / maxf(aspect * 0.94, 0.1), padded * tall / room)
	var jolt := Vector2(sin(_clock * 71.0), sin(_clock * 93.0 + 1.3)) * _shake * _shake * 0.42
	camera.h_offset = jolt.x
	camera.v_offset = jolt.y

func _build_water() -> void:
	var shader := Shader.new()
	shader.code = WATER_SHADER
	_water = ShaderMaterial.new()
	_water.shader = shader
	_water.set_shader_parameter("detail", level != "low")
	var plane := PlaneMesh.new()
	plane.size = Vector2(190.0, 190.0)
	_mesh(self, plane, Vector3(0.0, WATER_Y, 0.0), _water)

func _build_dock() -> void:
	var painted := _paint(Color.WHITE)
	painted.vertex_color_use_as_albedo = true
	var warning_paint := _paint(Color.WHITE, true)
	warning_paint.vertex_color_use_as_albedo = true
	# Flat discs: a ring of bulbs is a few hundred instances.
	var bulb := _disc_mesh(0.11, 6)
	var bulb_shader := Shader.new()
	bulb_shader.code = BULB_SHADER
	for i in Model.RADII.size():
		var edge: float = Model.RADII[i]
		var inner: float = Model.RADII[i + 1] if i < Model.DROP_TIMES.size() else 0.0
		var panel := Node3D.new()
		panel.name = "DeckRing%d" % i
		add_child(panel)
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		_deck_ring(surface, i, inner, edge)
		_mesh(panel, surface.commit(), Vector3.ZERO, painted)
		# The rim band is its own mesh so the live edge can glow.
		var rim_mat := _paint(RIM_REST, true)
		_mesh(panel, _annulus(edge - RIM + 0.05, edge - 0.09), Vector3(0, 0.004, 0), rim_mat)
		var bulbs := MultiMesh.new()
		bulbs.transform_format = MultiMesh.TRANSFORM_3D
		bulbs.use_custom_data = true
		bulbs.mesh = bulb
		var count := maxi(12, roundi(TAU * edge / 0.82))
		bulbs.instance_count = count
		for n in count:
			var a := (n + 0.5) * TAU / count
			bulbs.set_instance_transform(n, Transform3D(Basis(), _point(edge - RIM * 0.5, 0.02, a)))
			bulbs.set_instance_custom_data(n, Color(float(n % 3) / 3.0, float(n % 2), 0.0, 0.0))
		var bulb_mat := ShaderMaterial.new()
		bulb_mat.shader = bulb_shader
		bulb_mat.set_shader_parameter("lit", 0.0)
		var marquee := MultiMeshInstance3D.new()
		marquee.multimesh = bulbs
		marquee.material_override = bulb_mat
		marquee.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		panel.add_child(marquee)
		var info := {"root": panel, "sink": 0.0, "bulbs": bulb_mat, "lit": 0.0, "rim": rim_mat}
		if i < Model.DROP_TIMES.size():
			var alert := _paint(Color(1.0, 0.54, 0.21, 0.0), true)
			var flash := _mesh(panel, _annulus(inner + 0.07, edge - 0.03), Vector3(0, 0.026, 0), alert)
			flash.visible = false
			var warning_band := _mesh(panel, _warning_band(edge), Vector3(0, 0.036, 0), warning_paint)
			warning_band.visible = false
			var wash := _paint(Color(0.65, 1.0, 0.88, 0.0), true)
			var wake := _mesh(self, _annulus(edge - 0.6, edge + 0.5), Vector3(0, WATER_Y + 0.014, 0), wash)
			wake.visible = false
			info.merge({"flash": flash, "warning_band": warning_band, "alert": alert, "wake": wake, "wash": wash,
				"lean": Vector2.from_angle(1.3 + i * 2.1)})
		_rings.append(info)
	var centre := _floor_text(_rings.back().root, "BUMPER\nCARS", 0.024, Color("3b2a22"))
	centre.position.z = 0.23
	var beacon := _mesh(_rings.back().root, _annulus(0.93, 1.19), Vector3(0, 0.028, -1.0), _paint(ORANGE, true))
	beacon.scale = Vector3(1.25, 1.0, 0.25)

## Concentric boards with staggered joints, a painted rim, and a tall wall
## that runs down into the water.
func _deck_ring(surface: SurfaceTool, i: int, inner: float, edge: float) -> void:
	var start := inner + (0.05 if inner > 0.0 else 0.0)
	_ring_strip(surface, inner, edge - RIM, -0.015, SEGMENTS, SEAM)
	if inner <= 0.0:
		# The hub: a painted medallion instead of boards.
		_ring_strip(surface, 0.0, 1.62, 0.0, 48, CREAM)
		_ring_strip(surface, 1.62, 1.78, 0.0, 48, ORANGE)
		start = 1.78
	var span := edge - RIM - start
	var boards := maxi(1, roundi(span / 0.8))
	var width := span / boards
	for b in boards:
		var r0 := start + b * width + 0.03
		var r1 := start + (b + 1) * width - 0.03
		var middle := (r0 + r1) * 0.5
		var planks := maxi(6, roundi(TAU * middle / 2.3))
		var stagger := fposmod(float(b * 7 + i * 3) * 0.37, 1.0) * TAU / planks
		var gap := 0.045 / middle
		for k in planks:
			var a0 := stagger + k * TAU / planks + gap * 0.5
			var a1 := stagger + (k + 1) * TAU / planks - gap * 0.5
			var tone: Color = WOOD[(k * 3 + b * 2 + i) % WOOD.size()]
			var steps := maxi(2, ceili((a1 - a0) * middle / 0.42))
			for s in steps:
				var s0 := lerpf(a0, a1, float(s) / steps)
				var s1 := lerpf(a0, a1, float(s + 1) / steps)
				_strip(surface, r0, r1, 0.0, s0, s1, tone)
	# Painted rim: dark groove, colour band with cream ticks, dark lip.
	for n in SEGMENTS:
		var a := n * TAU / SEGMENTS
		var c := (n + 1) * TAU / SEGMENTS
		_strip(surface, edge - RIM, edge - RIM + 0.05, 0.0, a, c, SEAM)
		_strip(surface, edge - 0.09, edge, 0.0, a, c, LIP)
		_wall(surface, edge, a, c, 0.0, -0.24, WALL_TRIM)
		_wall(surface, edge, a, c, -0.24, -1.9, PILING.darkened(0.25) if n % 6 == 0 else Color("3a3430"))

## One flat mesh per ring. The bright chevrons point at the surviving dock.
func _warning_band(edge: float) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in SEGMENTS:
		_strip(surface, edge - 1.07, edge - RIM, 0.0, i * TAU / SEGMENTS, (i + 1) * TAU / SEGMENTS, WARNING_DARK)
	var count := maxi(10, roundi(edge * 2.25))
	var span := TAU / count
	for i in count:
		var middle := (i + 0.5) * span
		var left := middle - span * 0.29
		var right := middle + span * 0.29
		var tip := _point(edge - 1.0, 0.01, middle)
		var notch := _point(edge - 0.74, 0.01, middle)
		_quad(surface, _point(edge - 0.72, 0.01, left), _point(edge - 0.48, 0.01, left),
			notch, tip, Vector3.UP, WARNING_LIGHT)
		_quad(surface, tip, notch, _point(edge - 0.48, 0.01, right),
			_point(edge - 0.72, 0.01, right), Vector3.UP, WARNING_LIGHT)
	return surface.commit()

## Pilings in the water carry strings of carnival bulbs round the dock.
func _build_pilings() -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tops: Array[Vector3] = []
	for i in POSTS:
		var a := (i + 0.5) * TAU / POSTS
		var at := Vector2.from_angle(a) * POST_RADIUS
		var top := 1.25
		_post(surface, Vector3(at.x, WATER_Y - 0.4, at.y), 0.2, top - WATER_Y + 0.4, PILING)
		_post(surface, Vector3(at.x, top, at.y), 0.26, 0.12, CREAM.darkened(0.1))
		tops.append(Vector3(at.x, top + 0.06, at.y))
	_mesh(self, surface.commit(), Vector3.ZERO, _paint_vertex())
	var wire := SurfaceTool.new()
	wire.begin(Mesh.PRIMITIVE_LINES)
	var per_span := 7
	var bulbs := MultiMesh.new()
	bulbs.transform_format = MultiMesh.TRANSFORM_3D
	bulbs.use_custom_data = true
	var bulb := SphereMesh.new()
	bulb.radius = 0.11
	bulb.height = 0.2
	bulb.radial_segments = 6
	bulb.rings = 3
	bulbs.mesh = bulb
	bulbs.instance_count = POSTS * per_span
	for i in POSTS:
		var from: Vector3 = tops[i]
		var to: Vector3 = tops[(i + 1) % POSTS]
		var last := from
		for s in range(1, 13):
			var t := s / 12.0
			var at := from.lerp(to, t) + Vector3.DOWN * 0.75 * 4.0 * t * (1.0 - t)
			wire.set_color(Color("1b1512"))
			wire.add_vertex(last)
			wire.set_color(Color("1b1512"))
			wire.add_vertex(at)
			last = at
		for s in per_span:
			var t := (s + 1.0) / (per_span + 1.0)
			var at := from.lerp(to, t) + Vector3.DOWN * (0.75 * 4.0 * t * (1.0 - t) + 0.1)
			var n := i * per_span + s
			bulbs.set_instance_transform(n, Transform3D(Basis(), at))
			bulbs.set_instance_custom_data(n, Color(randf(), 0.0, float(n % 5), 0.0))
	var wire_mat := _paint(Color.WHITE, true)
	wire_mat.vertex_color_use_as_albedo = true
	_mesh(self, wire.commit(), Vector3.ZERO, wire_mat)
	var shader := Shader.new()
	shader.code = BULB_SHADER
	_string_lights = ShaderMaterial.new()
	_string_lights.shader = shader
	_string_lights.set_shader_parameter("palette", true)
	var lights := MultiMeshInstance3D.new()
	lights.multimesh = bulbs
	lights.material_override = _string_lights
	lights.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(lights)

func _post(surface: SurfaceTool, base: Vector3, radius: float, height: float, color: Color) -> void:
	var sides := 8
	for n in sides:
		var a := n * TAU / sides
		var b := (n + 1) * TAU / sides
		var shade := color.darkened(0.12 if n % 2 == 0 else 0.0)
		var p0 := base + Vector3(cos(a) * radius, 0, sin(a) * radius)
		var p1 := base + Vector3(cos(b) * radius, 0, sin(b) * radius)
		var up := Vector3.UP * height
		_quad(surface, p0 + up, p0, p1, p1 + up, _point(1.0, 0.0, (a + b) * 0.5), shade)
		_tri(surface, base + up, p0 + up, p1 + up, Vector3.UP, color.lightened(0.08))

func _build_buoys() -> void:
	var body := CylinderMesh.new()
	body.top_radius = 0.37
	body.bottom_radius = 0.53
	body.height = 0.63
	body.radial_segments = 10
	var cap := SphereMesh.new()
	cap.radius = 0.22
	cap.height = 0.44
	cap.radial_segments = 10
	cap.rings = 4
	var float_mat := _paint(Color("e8e0cf"))
	var bead := _paint(Color("ff5a3c"), true)
	for i in 6:
		var angle := 0.5 + i * TAU / 6.0
		var outer := Vector2.from_angle(angle) * (20.5 + 1.4 * float(i % 3))
		var buoy := Node3D.new()
		add_child(buoy)
		buoy.position = Vector3(outer.x, WATER_Y, outer.y)
		_mesh(buoy, body, Vector3(0, 0.18, 0), float_mat)
		_mesh(buoy, cap, Vector3(0, 0.66, 0), bead)
		_buoys.append(buoy)

func _build_cars() -> void:
	var car_scene: PackedScene
	if ResourceLoader.exists(CAR_PATH):
		car_scene = load(CAR_PATH) as PackedScene
	var disc := _annulus(0.98 * CAR_SCALE, 1.16 * CAR_SCALE, 40)
	var tracking_ring := _annulus(1.3 * CAR_SCALE, 1.55 * CAR_SCALE, 12, 0.58)
	var tracking_paint := _paint(CREAM, true)
	var shadow := _annulus(0.0, 1.06 * CAR_SCALE, 40)
	var spray := _annulus(0.75, 1.0, 40)
	var wake := _annulus(1.1, 1.24, 40)
	var shadow_mat := _paint(Color(0.05, 0.03, 0.02, 0.5), true)
	var droplet := SphereMesh.new()
	droplet.radius = 0.11
	droplet.height = 0.3
	droplet.radial_segments = 6
	droplet.rings = 3
	var column := CylinderMesh.new()
	column.top_radius = 0.18
	column.bottom_radius = 0.62
	column.height = 1.0
	column.radial_segments = 14
	column.rings = 1
	column.cap_top = false
	column.cap_bottom = false
	var pole := CylinderMesh.new()
	pole.top_radius = 0.028
	pole.bottom_radius = 0.045
	pole.height = POLE_HEIGHT
	pole.radial_segments = 6
	pole.rings = 1
	var lamp := SphereMesh.new()
	lamp.radius = 0.15
	lamp.height = 0.3
	lamp.radial_segments = 10
	lamp.rings = 5
	var halo := QuadMesh.new()
	halo.size = Vector2.ONE * 0.9
	var flame := CylinderMesh.new()
	flame.top_radius = 0.0
	flame.bottom_radius = 0.17
	flame.height = 0.95
	flame.radial_segments = 8
	flame.rings = 1
	var flame_mat := _paint(Color(1.0, 0.72, 0.28, 0.9), true)
	flame_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	var core_mat := _paint(Color(1.0, 0.97, 0.8, 0.95), true)
	core_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	var pole_mat := _paint(Color("c9ccd1"))
	for i in Model.SEATS:
		var tint: Color = Kit.colors[i]
		var car := Node3D.new()
		car.name = "BumperCar%d" % (i + 1)
		add_child(car)
		var lean := Node3D.new()
		car.add_child(lean)
		var body := Node3D.new()
		lean.add_child(body)
		var paints: Array[StandardMaterial3D] = []
		if not _place_model(body, car_scene, tint, paints):
			_build_fallback_car(body, tint)
		var driver: Node3D = RunnerVisual.new()
		driver.name = "Driver"
		lean.add_child(driver)
		driver.setup(tint)
		driver.set_markers(false)
		driver.set_quality(_robot_level(), 0.0, false)
		driver.body.rotation.y = PI
		driver.scale = Vector3.ONE * DRIVER_SCALE
		driver.position = DRIVER_SEAT
		driver.play("idle", 0.0)
		var whip := Node3D.new()
		whip.position = POLE_BASE
		lean.add_child(whip)
		_mesh(whip, pole, Vector3(0, POLE_HEIGHT * 0.5, 0), pole_mat)
		var lamp_mat := _paint(tint, true)
		var bulb := _mesh(whip, lamp, Vector3(0, POLE_HEIGHT + 0.08, 0), lamp_mat)
		var halo_mat := StandardMaterial3D.new()
		halo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		halo_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		halo_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		halo_mat.albedo_texture = _soft
		halo_mat.albedo_color = Color(tint.r, tint.g, tint.b, 0.7)
		var glow := _mesh(whip, halo, Vector3(0, POLE_HEIGHT + 0.08, 0), halo_mat)
		glow.visible = false
		var flames := Node3D.new()
		flames.position = Vector3(0, 0.24, 0.98 * CAR_SCALE)
		lean.add_child(flames)
		for x in [-0.32, 0.32]:
			var outer := _mesh(flames, flame, Vector3(x, 0, 0.3), flame_mat)
			outer.rotation.x = PI / 2.0
			var inner_flame := _mesh(flames, flame, Vector3(x, 0, 0.18), core_mat)
			inner_flame.rotation.x = PI / 2.0
			inner_flame.scale = Vector3(0.55, 0.6, 0.55)
		flames.visible = false
		var trail := _mesh(car, _trail_mesh(tint.lerp(Color.WHITE, 0.3)), Vector3.ZERO, _trail_material())
		trail.visible = false
		var marker := _mesh(self, disc, Vector3.ZERO, _paint(tint, true))
		var local_ring := _mesh(self, tracking_ring, Vector3.ZERO, tracking_paint)
		local_ring.visible = false
		var car_shadow := _mesh(self, shadow, Vector3.ZERO, shadow_mat)
		var number := _tag(str(i + 1), tint.lerp(Color.WHITE, 0.25), 0.020)
		var tag := _tag("", tint, 0.021)
		var splash_mat := _paint(Color(0.82, 1.0, 0.95, 0.0), true)
		var splash := Node3D.new()
		add_child(splash)
		_mesh(splash, spray, Vector3.ZERO, splash_mat)
		_mesh(splash, wake, Vector3(0, 0.008, 0), splash_mat)
		var column_mat := _paint(Color(0.85, 1.0, 0.97, 0.0), true)
		var water_column := _mesh(self, column, Vector3.ZERO, column_mat)
		water_column.visible = false
		var foam := MultiMesh.new()
		foam.transform_format = MultiMesh.TRANSFORM_3D
		foam.mesh = droplet
		foam.instance_count = 12
		var drops := MultiMeshInstance3D.new()
		drops.multimesh = foam
		drops.material_override = splash_mat
		drops.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		splash.add_child(drops)
		_cars.append({"car": car, "lean": lean, "body": body, "paints": paints, "driver": driver,
			"whip": whip, "lamp": bulb, "lamp_mat": lamp_mat, "halo": glow, "flames": flames, "trail": trail,
			"marker": marker, "local_ring": local_ring, "shadow": car_shadow,
			"tag": tag, "number": number, "splash": splash, "water": splash_mat, "column": water_column,
			"column_mat": column_mat, "drops": drops, "tint": tint})
		_reset_car(_cars[i])

func _reset_car(v: Dictionary) -> void:
	v.merge({"visual_fall": 0.0, "out_clock": 0.0, "water_at": Vector2.ZERO, "fall_dir": Vector2.ZERO,
		"was_alive": true, "kos": 0, "seen": false, "knocked_by": -1,
		"lean_now": Vector2.ZERO, "lean_v": Vector2.ZERO, "whip_now": Vector2.ZERO, "whip_v": Vector2.ZERO,
		"jolt": 0.0, "jolt_v": 0.0, "flash": 0.0, "hit_time": 0.0, "accel": Vector2.ZERO,
		"prev_vel": Vector2.ZERO, "vel_age": 0.0, "ready": true, "ready_pop": 0.0,
		"boost_seen": 0.0, "trail_fade": 0.0, "spin": 0.0}, true)

func _place_model(body: Node3D, car_scene: PackedScene, tint: Color, paints: Array[StandardMaterial3D]) -> bool:
	if car_scene == null:
		return false
	var asset := car_scene.instantiate() as Node3D
	if asset == null:
		return false
	# Rotate first so the ground plane and scale are measured in gameplay axes.
	var pivot := Node3D.new()
	body.add_child(pivot)
	pivot.add_child(asset)
	asset.rotation.y += CAR_FRONT_FIX
	var inverse := pivot.global_transform.affine_inverse()
	var bounds := AABB()
	for mesh in asset.find_children("*", "MeshInstance3D", true, false):
		var instance: MeshInstance3D = mesh
		if instance.mesh == null:
			continue
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for surface in instance.mesh.get_surface_count():
			var original := instance.get_active_material(surface) as StandardMaterial3D
			if original != null:
				var painted: StandardMaterial3D = original.duplicate()
				painted.set_meta("base", original.albedo_color)
				painted.set_meta("source", original)
				painted.albedo_color *= tint.lerp(Color.WHITE, 0.25)
				painted.emission_enabled = true
				painted.emission = tint
				painted.emission_energy_multiplier = SELF_LIGHT
				instance.set_surface_override_material(surface, painted)
				paints.append(painted)
		var box: AABB = inverse * instance.global_transform * instance.get_aabb()
		bounds = bounds.merge(box) if bounds.has_volume() else box
	if not bounds.has_volume():
		pivot.free()
		return false
	var factor := CAR_DIAMETER / maxf(bounds.size.x, bounds.size.z)
	var centre := bounds.get_center()
	pivot.scale = Vector3.ONE * factor
	pivot.position = Vector3(-centre.x, -bounds.position.y + 0.025 / factor, -centre.z) * factor
	return true

func _build_fallback_car(body: Node3D, tint: Color) -> void:
	var base := CylinderMesh.new()
	base.top_radius = 0.76 * CAR_SCALE
	base.bottom_radius = 0.83 * CAR_SCALE
	base.height = 0.27
	base.radial_segments = 36
	_mesh(body, base, Vector3(0, 0.18, 0), _paint(Color("172631")))
	var trim := TorusMesh.new()
	trim.inner_radius = 0.60 * CAR_SCALE
	trim.outer_radius = 0.82 * CAR_SCALE
	trim.rings = 14
	trim.ring_segments = 28
	_mesh(body, trim, Vector3(0, 0.28, 0), _paint(tint))

func _trail_mesh(color: Color) -> ArrayMesh:
	# A flat tapering ribbon behind the car, which faces -z.
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var near := Color(color.r, color.g, color.b, 0.75)
	var far := Color(color.r, color.g, color.b, 0.0)
	var back := 0.9 * CAR_SCALE
	var quad := [Vector3(-0.62, 0.08, back), Vector3(0.62, 0.08, back), Vector3(0.1, 0.08, back + 3.2), Vector3(-0.1, 0.08, back + 3.2)]
	for n in [0, 1, 2, 0, 2, 3]:
		tool.set_color(near if n < 2 else far)
		tool.set_normal(Vector3.UP)
		tool.add_vertex(quad[n])
	return tool.commit()

func _trail_material() -> StandardMaterial3D:
	var mat := _paint(Color.WHITE, true)
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	return mat

func _build_effects() -> void:
	var spark_mat := _particle_material(true)
	var spark_quad := QuadMesh.new()
	spark_quad.size = Vector2.ONE * 0.22
	spark_quad.material = spark_mat
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 1))
	fade.set_color(1, Color(1, 0.6, 0.2, 0))
	var shrink := Curve.new()
	shrink.add_point(Vector2(0.0, 1.0))
	shrink.add_point(Vector2(1.0, 0.15))
	for n in SPARK_POOL:
		var burst := _burst_emitter(spark_quad, 18, 0.42)
		burst.spread = 75.0
		burst.initial_velocity_min = 3.0
		burst.initial_velocity_max = 6.5
		burst.gravity = Vector3(0, -12.0, 0)
		burst.scale_amount_curve = shrink
		burst.color_ramp = fade
		_sparks.append(burst)
	var puff_quad := QuadMesh.new()
	puff_quad.size = Vector2.ONE * 0.55
	puff_quad.material = _particle_material(false)
	var smoke := Gradient.new()
	smoke.set_color(0, Color(1, 1, 1, 0.7))
	smoke.set_color(1, Color(1, 1, 1, 0.0))
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.5))
	grow.add_point(Vector2(1.0, 1.4))
	for n in 4:
		var puff := _burst_emitter(puff_quad, 7, 0.5)
		puff.spread = 50.0
		puff.initial_velocity_min = 0.8
		puff.initial_velocity_max = 2.0
		puff.gravity = Vector3(0, 0.6, 0)
		puff.damping_min = 2.0
		puff.damping_max = 3.0
		puff.scale_amount_curve = grow
		puff.color_ramp = smoke
		_puffs.append(puff)
	var ring_mesh := QuadMesh.new()
	ring_mesh.size = Vector2(2.0, 2.0)
	ring_mesh.orientation = PlaneMesh.FACE_Y
	var ring_shader := Shader.new()
	ring_shader.code = RING_FX_SHADER
	var star := _star_mesh()
	for n in FLASH_POOL:
		var mat := ShaderMaterial.new()
		mat.shader = ring_shader
		var node := _mesh(self, ring_mesh, Vector3.ZERO, mat)
		node.visible = false
		var star_mat := _paint(Color(1, 1, 1, 1), true)
		star_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		star_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		star_mat.no_depth_test = true
		var flash := _mesh(self, star, Vector3.ZERO, star_mat)
		flash.visible = false
		_flashes.append({"ring": node, "mat": mat, "star": flash, "star_mat": star_mat, "life": 0.0,
			"span": 1.0, "from": 0.5, "to": 2.0, "inner": 0.7, "tint": Color.WHITE, "pop": 0.0})
	for n in POPUPS:
		var label := Label3D.new()
		label.font = Kit.heavy
		label.font_size = 56
		label.outline_size = 14
		label.outline_modulate = Color("0c1b29")
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true
		label.pixel_size = 0.022
		label.visible = false
		add_child(label)
		_popups.append({"node": label, "life": 0.0, "span": 1.0, "size": 1.0})
	var paper := QuadMesh.new()
	paper.size = Vector2(0.34, 0.2)
	var paper_mat := StandardMaterial3D.new()
	paper_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paper_mat.vertex_color_use_as_albedo = true
	paper_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	paper.material = paper_mat
	_confetti = CPUParticles3D.new()
	_confetti.mesh = paper
	_confetti.emitting = false
	_confetti.one_shot = true
	_confetti.explosiveness = 0.85
	_confetti.amount = 70
	_confetti.lifetime = 2.6
	_confetti.direction = Vector3.UP
	_confetti.spread = 38.0
	_confetti.initial_velocity_min = 7.0
	_confetti.initial_velocity_max = 11.0
	_confetti.gravity = Vector3(0, -7.0, 0)
	_confetti.damping_min = 1.2
	_confetti.damping_max = 2.4
	_confetti.angular_velocity_min = -540.0
	_confetti.angular_velocity_max = 540.0
	_confetti.angle_min = 0.0
	_confetti.angle_max = 360.0
	_confetti.particle_flag_rotate_y = true
	var party := Gradient.new()
	party.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	party.offsets = PackedFloat32Array([0.0, 0.2, 0.4, 0.6, 0.8])
	party.colors = PackedColorArray([Kit.colors[0], Kit.colors[1], Kit.colors[2], Kit.colors[3], Color("fff0d2")])
	_confetti.color_initial_ramp = party
	_confetti.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_confetti)
	var foam_quad := QuadMesh.new()
	foam_quad.size = Vector2.ONE * 0.6
	foam_quad.material = _particle_material(false)
	_ring_spray = _burst_emitter(foam_quad, 90, 0.85)
	_ring_spray.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	_ring_spray.emission_ring_axis = Vector3.UP
	_ring_spray.emission_ring_height = 0.1
	_ring_spray.spread = 25.0
	_ring_spray.initial_velocity_min = 2.5
	_ring_spray.initial_velocity_max = 5.0
	_ring_spray.gravity = Vector3(0, -9.0, 0)
	_ring_spray.scale_amount_curve = grow
	_ring_spray.color_ramp = smoke
	_ring_spray.color = FOAM
	_ring_spray.position.y = WATER_Y + 0.1
	_spot_mat = ShaderMaterial.new()
	_spot_mat.shader = ring_shader
	_spot_mat.set_shader_parameter("inner", 0.0)
	_spotlight = _mesh(self, ring_mesh, Vector3.ZERO, _spot_mat)
	_spotlight.visible = false

func _burst_emitter(quad: QuadMesh, amount: int, life: float) -> CPUParticles3D:
	var burst := CPUParticles3D.new()
	burst.mesh = quad
	burst.emitting = false
	burst.one_shot = true
	burst.explosiveness = 0.94
	burst.amount = amount
	burst.lifetime = life
	burst.direction = Vector3.UP
	burst.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	burst.emission_sphere_radius = 0.12
	burst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(burst)
	return burst

func _particle_material(additive: bool) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.billboard_keep_scale = true
	mat.albedo_texture = _soft
	if additive:
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	return mat

func _soft_texture() -> GradientTexture2D:
	var soft := GradientTexture2D.new()
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 1))
	ramp.set_color(1, Color(1, 1, 1, 0))
	soft.gradient = ramp
	soft.fill = GradientTexture2D.FILL_RADIAL
	soft.fill_from = Vector2(0.5, 0.5)
	soft.fill_to = Vector2(0.5, 0.0)
	soft.width = 64
	soft.height = 64
	return soft

func _star_mesh() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var points := 8
	for n in points * 2:
		var a := n * PI / points
		var b := (n + 1) * PI / points
		var ra := 0.5 if n % 2 == 0 else 0.2
		var rb := 0.2 if n % 2 == 0 else 0.5
		surface.set_normal(Vector3.BACK)
		surface.set_color(Color.WHITE)
		surface.add_vertex(Vector3.ZERO)
		surface.add_vertex(Vector3(cos(a) * ra, sin(a) * ra, 0))
		surface.add_vertex(Vector3(cos(b) * rb, sin(b) * rb, 0))
	return surface.commit()

# ------------------------------------------------------------------ update

func update_visuals(state: RefCounted, delta: float, own_slot: int = 0) -> void:
	_clock += delta
	var elapsed: float = state.elapsed if state != null else 0.0
	# A jump back, or far ahead (a guest catching up), starts the view afresh.
	var fresh: bool = state != _round or (state != null and _round_id != state.round_id) or elapsed < _last_elapsed \
		or elapsed - _last_elapsed > 1.0
	_last_elapsed = elapsed
	_round = state
	_round_id = state.round_id if state != null else -1
	if fresh:
		_champion = -1
		_shake = 0.0
		_hits = state.hit_count if state != null else 0
		_ring_seen = state.ring_level if state != null else 0
		_retint()
		for v in _cars:
			_reset_car(v)
		_clear_effects()
	_radius = state.safe_radius() if state != null else Model.RADII[0]
	_water.set_shader_parameter("clock", _clock)
	_string_lights.set_shader_parameter("clock", _clock)
	for i in _buoys.size():
		_buoys[i].position.y = WATER_Y + 0.07 * sin(_clock * 1.48 + i)
		_buoys[i].rotation.z = 0.08 * sin(_clock * 1.19 + i * 2.1)
	_update_rings(state, delta, fresh)
	_gainers.clear()
	if state != null and not fresh:
		_detect_impacts(state)
		for i in _cars.size():
			if int(state.players[i].kos) > int(_cars[i].kos):
				_gainers.append(i)
	for i in _cars.size():
		_cars[i].kos = int(state.players[i].kos) if state != null else 0
	for i in _cars.size():
		var player: Dictionary = state.players[i] if state != null else _display_car(i)
		_update_car(i, player, state, delta, fresh, own_slot if state != null else -1)
	_update_effects(delta)
	_update_camera(state, delta, fresh)

func _retint() -> void:
	if _tints == Kit.colors:
		return
	_tints = Kit.colors.duplicate()
	for i in mini(_cars.size(), Kit.colors.size()):
		var v: Dictionary = _cars[i]
		var tint: Color = Kit.colors[i]
		v.tint = tint
		v.driver.set_team_color(tint)
		for paint in v.paints:
			paint.albedo_color = Color(paint.get_meta("base", Color.WHITE)) * tint.lerp(Color.WHITE, 0.25)
		v.marker.material_override.albedo_color = tint
		v.number.modulate = tint.lerp(Color.WHITE, 0.25)
		v.halo.material_override.albedo_color = Color(tint.r, tint.g, tint.b, 0.7)
		v.trail.mesh = _trail_mesh(tint.lerp(Color.WHITE, 0.3))

func _update_camera(state: RefCounted, delta: float, fresh: bool) -> void:
	var target_radius := maxf(_visual_edge(), MIN_VIEW)
	var focus := Vector2.ZERO
	if state != null and not menu_mode:
		var alive: Array[Vector2] = []
		for p in state.players:
			if p.alive:
				alive.append(p.pos)
		if state.phase == "finished" and alive.size() == 1:
			# The last car afloat takes the frame for the finish call.
			focus = alive[0] * 0.55
			target_radius = maxf(MIN_VIEW, _radius * 0.7)
		elif state.phase == "running" and alive.size() == 2:
			# Final two: lean in on the duel, keeping the near edge in frame.
			var mid: Vector2 = (alive[0] + alive[1]) * 0.5
			var fit: float = alive[0].distance_to(alive[1]) * 0.5 + 3.6
			var tight := clampf(lerpf(target_radius, fit, 0.4), MIN_VIEW, target_radius)
			focus = mid.limit_length(maxf(0.0, target_radius - tight) * 0.8)
			target_radius = tight
	var ease := 1.0 if fresh else 1.0 - exp(-2.6 * delta)
	_view_radius = lerpf(_view_radius, target_radius, ease)
	_focus = _focus.lerp(focus, ease)
	_shake = maxf(0.0, _shake - delta * 2.6)
	_place_camera()
	_frame_camera()

## The radius of the outermost ring still above the water.
func _visual_edge() -> float:
	for i in _rings.size():
		if float(_rings[i].sink) < 0.55:
			return Model.RADII[i]
	return Model.RADII.back()

func _update_rings(state: RefCounted, delta: float, fresh: bool) -> void:
	var ring_level: int = state.ring_level if state != null else 0
	var warning: bool = state != null and state.warning()
	var elapsed: float = state.elapsed if state != null else 0.0
	if state != null and not fresh and ring_level > _ring_seen:
		for i in range(_ring_seen, ring_level):
			_ring_dropped(i)
	_ring_seen = ring_level
	for i in _rings.size():
		var ring: Dictionary = _rings[i]
		var age := 0.0
		if i < ring_level and i < Model.DROP_TIMES.size():
			var since_drop: float = maxf(0.0, elapsed - Model.DROP_TIMES[i])
			age = minf(RING_SINK, since_drop if fresh else maxf(since_drop, float(ring.sink) + delta))
		ring.sink = age
		var root: Node3D = ring.root
		root.visible = age < RING_SINK
		var lit := 0.0
		var warn := 0.0
		if i == ring_level:
			lit = 1.0
			warn = 1.0 if warning else 0.0
		elif i == ring_level + 1 and warning:
			lit = 1.0
		elif i > ring_level:
			lit = 0.12
		ring.lit = lerpf(float(ring.lit), lit, 1.0 if fresh else 1.0 - exp(-8.0 * delta))
		var rim: StandardMaterial3D = ring.rim
		if i == ring_level and warning:
			rim.albedo_color = EDGE_PAINT.lerp(WARNING_LIGHT, 0.5 + 0.5 * sin(_clock * 21.0))
		else:
			rim.albedo_color = RIM_REST.lerp(EDGE_PAINT, clampf(float(ring.lit), 0.0, 1.0) if i <= ring_level else 0.0)
		var bulbs: ShaderMaterial = ring.bulbs
		bulbs.set_shader_parameter("lit", ring.lit)
		bulbs.set_shader_parameter("warn", warn)
		bulbs.set_shader_parameter("clock", _clock)
		if i >= Model.DROP_TIMES.size():
			continue
		var rumble := 0.0
		if warning and i == ring_level:
			rumble = clampf(1.0 - (Model.DROP_TIMES[i] - elapsed) / RUMBLE, 0.0, 1.0)
		if age > 0.0:
			# Lurch, tip toward one side, then slide under with a wobble.
			var lean: Vector2 = ring.lean
			var tip := minf(age / 0.35, 1.0) * 0.025 + age * 0.018
			root.position.y = -0.2 * minf(age / 0.12, 1.0) - age * age * 1.5
			root.rotation.x = lean.x * tip + 0.015 * sin(age * 17.0) * (1.0 - age / RING_SINK)
			root.rotation.z = lean.y * tip
		elif rumble > 0.0:
			root.position.y = -0.03 * rumble + 0.03 * rumble * sin(_clock * 47.0 + i)
			root.rotation.x = 0.006 * rumble * sin(_clock * 31.0)
			root.rotation.z = 0.006 * rumble * sin(_clock * 37.0 + 1.0)
		else:
			root.position.y = 0.0
			root.rotation = Vector3.ZERO
		ring.flash.visible = warning and i == ring_level
		ring.warning_band.visible = ring.flash.visible
		if ring.flash.visible:
			var pulse := 0.5 + 0.5 * sin(elapsed * TAU * (1.6 + 1.6 * rumble))
			ring.alert.albedo_color = Color(1.0, 0.58, 0.24, 0.14 + 0.26 * pulse)
		ring.wake.visible = age > 0.2 and age < RING_SINK
		if ring.wake.visible:
			var spread := 1.0 + (age - 0.2) * 0.1
			ring.wake.scale = Vector3(spread, 1, spread)
			ring.wash.albedo_color = Color(0.82, 1.0, 0.95, (1.0 - age / RING_SINK) * 0.85)
	_water.set_shader_parameter("edge_radius", _visual_edge())
	_water.set_shader_parameter("sunk_radius", Model.RADII[0] if ring_level > 0 else 0.0)
	_water.set_shader_parameter("alarm", 0.5 + 0.5 * sin(_clock * 9.0) if warning else 0.0)

func _ring_dropped(i: int) -> void:
	_shake = maxf(_shake, 0.75)
	if level != "low":
		_ring_spray.emission_ring_radius = Model.RADII[i] + 0.2
		_ring_spray.emission_ring_inner_radius = Model.RADII[i] - 0.2
		_ring_spray.restart()
		_ring_spray.emitting = true

## A rising hit counter means at least one shove landed since the last frame.
## Snapshots don't say where, so the effect goes between the closest pairs.
func _detect_impacts(state: RefCounted) -> void:
	var fresh_hits: int = state.hit_count - _hits
	_hits = state.hit_count
	if fresh_hits <= 0:
		return
	var players: Array = state.players
	var pairs: Array = []
	var reach := Model.BODY_RADIUS * 2.0 + 0.4
	for i in players.size():
		if not players[i].alive:
			continue
		for j in range(i + 1, players.size()):
			if not players[j].alive:
				continue
			var gap: float = Vector2(players[i].pos).distance_to(players[j].pos)
			if gap <= reach:
				pairs.append([gap, i, j])
	pairs.sort_custom(func(a, b): return a[0] < b[0])
	var shown := 0
	for pair in pairs:
		if shown >= fresh_hits:
			break
		# A pair grinding together shows one hit, not one a frame.
		var key: int = pair[1] * 8 + pair[2]
		if _clock - float(_pair_clock.get(key, -1.0)) < 0.3:
			continue
		_pair_clock[key] = _clock
		_impact(players, pair[1], pair[2])
		shown += 1

func _impact(players: Array, i: int, j: int) -> void:
	var a: Dictionary = players[i]
	var b: Dictionary = players[j]
	var pa: Vector2 = a.pos
	var pb: Vector2 = b.pos
	var normal := (pb - pa).normalized() if pa.distance_to(pb) > 0.001 else Vector2.RIGHT
	var speed: float = (Vector2(a.velocity) - Vector2(b.velocity)).length()
	var strength := clampf((speed - 1.5) / 9.0, 0.15, 1.0)
	var at := (pa + pb) * 0.5
	var contact := Vector3(at.x, 0.45, at.y)
	for pair in [[i, -normal], [j, normal]]:
		var v: Dictionary = _cars[pair[0]]
		var push: Vector2 = pair[1]
		v.jolt_v = float(v.jolt_v) + 9.0 * strength
		v.flash = maxf(float(v.flash), 0.12 + 0.38 * strength)
		v.hit_time = 0.55
		var heading: float = players[pair[0]].heading
		var forward := Vector2(sin(heading), -cos(heading))
		var right := Vector2(cos(heading), sin(heading))
		# Tip away from the blow: a hit on the nose rocks the car back.
		v.lean_v = Vector2(v.lean_v) + Vector2(-push.dot(forward), push.dot(right)) * 2.6 * strength
	var burst: CPUParticles3D = _sparks[_spark_cursor % _sparks.size()]
	_spark_cursor += 1
	burst.position = contact
	burst.direction = Vector3(normal.y, 1.2, -normal.x).normalized() if randf() < 0.5 else Vector3(-normal.y, 1.2, normal.x).normalized()
	burst.color = SPARK
	burst.restart()
	burst.emitting = true
	_flash(contact, Color(1.0, 0.93, 0.6), 0.22 + 0.3 * strength, 0.5, 1.2 + 1.4 * strength, 0.8, 0.55 + 0.55 * strength)
	var local := _is_local(i) or _is_local(j)
	if local or strength > 0.7:
		_shake = maxf(_shake, (0.45 if local else 0.3) + 0.4 * strength)

var _own := -1
var _gainers: Array[int] = []
var _pair_clock: Dictionary = {}

func _is_local(slot: int) -> bool:
	return slot == _own or (local_mask & (1 << slot)) != 0

func _display_car(slot: int) -> Dictionary:
	var a := float(slot) * TAU / Model.SEATS + 0.28
	return {"pos": Vector2.from_angle(a) * 8.6, "velocity": Vector2.ZERO,
		"heading": a + 2.35, "alive": true, "fall_time": 0.0, "cooldown": 0.0,
		"boost": 0.0, "name": "", "kos": 0}

func _update_car(slot: int, p: Dictionary, state: RefCounted, delta: float, fresh: bool, own_slot: int) -> void:
	if slot == 0:
		_own = own_slot
	var v: Dictionary = _cars[slot]
	var car: Node3D = v.car
	if not p.get("active", true):
		for part in [car, v.shadow, v.marker, v.local_ring, v.tag, v.number, v.splash, v.column]:
			part.hide()
		return
	var alive: bool = p.alive
	var at: Vector2 = p.pos
	var velocity: Vector2 = p.velocity
	var heading: float = p.heading
	var finished: bool = state != null and state.phase == "finished"
	var winner: bool = alive and (slot == _champion or (finished and state.alive_count() == 1))
	# --- falling: the model's fall clock, then a local one in the water.
	if alive:
		v.out_clock = 0.0
	elif fresh:
		v.out_clock = float(p.fall_time) if float(p.fall_time) < Model.FALL_DURATION else 4.0
	else:
		v.out_clock = maxf(float(p.fall_time), float(v.out_clock) + delta)
	var out: float = v.out_clock
	if alive != bool(v.was_alive):
		if not alive and not fresh:
			v.fall_dir = velocity.normalized() if velocity.length() > 0.3 else at.normalized()
			# The attacker's counter rises on the tick the victim goes over.
			v.knocked_by = -1
			for g in _gainers:
				if g != slot:
					v.knocked_by = g
					_gainers.erase(g)
					break
			if int(v.knocked_by) >= 0:
				var by: Dictionary = _cars[int(v.knocked_by)]
				_popup("KO!", Vector3(at.x, 2.4, at.y), Color(by.tint).lerp(Color.WHITE, 0.15), 1.2, 1.2)
			v.driver.play("knockdown", 0.06, 1.4)
			if _is_local(slot):
				_shake = maxf(_shake, 0.7)
		v.was_alive = alive
	var pos := Vector3(at.x, 0.0, at.y)
	var tip := Vector3.ZERO
	if not alive:
		var dir: Vector2 = v.fall_dir if v.fall_dir != Vector2.ZERO else at.normalized()
		if out < WATER_HIT:
			# Over the edge: arc out and pitch nose-first toward the water.
			var t := out / WATER_HIT
			pos.y = WATER_Y * t * t + 0.35 * sin(t * PI) * 0.5
			tip = Vector3(dir.x, 0, dir.y) * t
		else:
			# Afloat a moment, bobbing, then gone under.
			var wet := out - WATER_HIT
			var sink := clampf((wet - 0.9) / 1.3, 0.0, 1.0)
			pos.y = WATER_Y - 0.28 + 0.07 * sin(wet * 7.0) * (1.0 - sink) - sink * sink * 1.4
			tip = Vector3(dir.x, 0, dir.y) * (0.7 + 0.12 * sin(wet * 5.0))
			if fresh or float(v.visual_fall) < WATER_HIT:
				v.water_at = at
				if not fresh and int(v.knocked_by) < 0:
					_popup("SPLASH!", Vector3(at.x, 1.4, at.y), Color("bff6ff"), 0.9, 0.85)
	elif client_motion:
		pos += Vector3(velocity.x, 0, velocity.y) * 0.025
	var move := clampf(1.0 - exp(-24.0 * delta), 0.0, 1.0) if client_motion and not fresh and alive else 1.0
	car.position = car.position.lerp(pos, move) if v.seen else pos
	v.seen = true
	if winner and finished:
		v.spin = float(v.spin) + delta * 4.2
	else:
		v.spin = 0.0
	if float(v.spin) > 0.0:
		car.rotation.y = -heading - float(v.spin)
	else:
		car.rotation.y = lerp_angle(car.rotation.y, -heading, move)
	car.visible = alive or out < 2.4
	v.visual_fall = out
	_animate_body(v, p, alive, winner, tip, delta, fresh)
	# --- boost: flames and ribbon while boosting, a lamp that shows readiness.
	var boost := float(p.get("boost", 0.0))
	var boosting := alive and boost > 0.0
	if boosting and float(v.boost_seen) <= 0.0 and not fresh:
		var puff: CPUParticles3D = _puffs[_puff_cursor % _puffs.size()]
		_puff_cursor += 1
		var back := Vector2(-sin(heading), cos(heading))
		puff.position = Vector3(at.x + back.x * 1.1, 0.35, at.y + back.y * 1.1)
		puff.direction = Vector3(back.x, 0.4, back.y)
		puff.color = Color(0.95, 0.92, 0.86)
		puff.restart()
		puff.emitting = true
	v.boost_seen = boost
	v.trail_fade = 1.0 if boosting else maxf(0.0, float(v.trail_fade) - delta * 4.0)
	v.flames.visible = boosting
	if boosting:
		var flicker := 0.8 + 0.2 * sin(_clock * 61.0 + slot) + 0.15 * sin(_clock * 37.0)
		v.flames.scale = Vector3(1.0, 1.0, flicker * 1.25)
	v.trail.visible = alive and float(v.trail_fade) > 0.0
	if v.trail.visible:
		v.trail.scale = Vector3(1.0, 1.0, 0.4 + 0.6 * float(v.trail_fade))
	var cooldown := float(p.get("cooldown", 0.0))
	var ready := cooldown <= 0.0
	if ready and not bool(v.ready) and not fresh:
		v.ready_pop = 1.0
	v.ready = ready
	v.ready_pop = maxf(0.0, float(v.ready_pop) - delta * 3.2)
	var charge := 1.0 - clampf(cooldown / Model.BOOST_COOLDOWN, 0.0, 1.0)
	var tint: Color = v.tint
	var lamp_mat: StandardMaterial3D = v.lamp_mat
	if ready:
		var shimmer := 0.12 * sin(_clock * 6.0 + slot)
		lamp_mat.albedo_color = tint.lerp(Color.WHITE, 0.25 + shimmer + 0.5 * float(v.ready_pop))
	else:
		lamp_mat.albedo_color = Color(0.22, 0.24, 0.27).lerp(tint.darkened(0.35), charge * charge)
	v.lamp.scale = Vector3.ONE * (1.0 + 0.8 * float(v.ready_pop) if ready else 0.75 + 0.15 * charge)
	v.halo.visible = alive and ready and level != "low"
	if v.halo.visible:
		v.halo.scale = Vector3.ONE * (1.0 + 0.15 * sin(_clock * 6.0 + slot) + 1.2 * float(v.ready_pop))
	# --- deck markers and labels.
	v.shadow.position = Vector3(car.position.x + 0.14, 0.018, car.position.z + 0.16)
	v.marker.position = Vector3(car.position.x, 0.024, car.position.z)
	v.shadow.visible = alive
	v.marker.visible = alive
	var local := own_slot >= 0 and (slot == own_slot or (local_mask & (1 << slot)) != 0)
	v.local_ring.visible = alive and local
	if v.local_ring.visible:
		v.local_ring.position = v.marker.position
		v.local_ring.rotation.y = _clock * 0.34
	# The finish call names the winner on screen; the results view tags them.
	var named: bool = winner and (menu_mode or not finished)
	var show_tag: bool = alive and (show_identities or (local and not (winner and finished and not menu_mode)) or named) and str(p.get("name", "")) != ""
	v.tag.visible = show_tag
	v.number.visible = alive and not show_tag and not (winner and finished and not menu_mode)
	v.tag.position = Vector3(car.position.x, 2.5, car.position.z)
	v.number.position = Vector3(car.position.x, 2.3, car.position.z)
	if show_tag:
		if local and not show_identities:
			v.tag.text = "YOU" if local_mask == 0 else "P%d" % (slot + 1)
		else:
			v.tag.text = str(p.name).to_upper()
		v.tag.pixel_size = 0.026 if local else 0.021
		v.tag.modulate = Kit.INK if local else tint
	_update_splash(v, out, alive)
	if winner and finished and _confetti_round != _round_id and not menu_mode:
		_confetti_round = _round_id
		_confetti.position = Vector3(at.x, 0.8, at.y)
		_confetti.amount = 36 if level == "low" else 70
		_confetti.restart()
		_confetti.emitting = true
	if winner and (finished or slot == _champion):
		_spotlight.visible = true
		_spotlight.position = Vector3(car.position.x, 0.03, car.position.z)
		var beat := 0.5 + 0.5 * sin(_clock * 5.0)
		_spotlight.scale = Vector3.ONE * (1.8 + 0.25 * beat)
		_spot_mat.set_shader_parameter("tint", Color("ffd84a"))
		_spot_mat.set_shader_parameter("alpha", 0.35 + 0.2 * beat)

func _animate_body(v: Dictionary, p: Dictionary, alive: bool, winner: bool, tip: Vector3, delta: float, fresh: bool) -> void:
	var velocity: Vector2 = p.velocity
	var heading: float = p.heading
	# Acceleration over the interval the velocity actually changed in, so a
	# guest's 20 Hz snapshots don't turn into spikes.
	v.vel_age = float(v.vel_age) + delta
	if fresh:
		v.prev_vel = velocity
		v.accel = Vector2.ZERO
	elif velocity != Vector2(v.prev_vel):
		var raw: Vector2 = (velocity - Vector2(v.prev_vel)) / maxf(float(v.vel_age), 0.016)
		v.accel = Vector2(v.accel).lerp(raw.limit_length(16.0), 0.5)
		v.prev_vel = velocity
		v.vel_age = 0.0
	else:
		v.accel = Vector2(v.accel) * exp(-6.0 * delta)
	var accel: Vector2 = v.accel if alive else Vector2.ZERO
	var forward := Vector2(sin(heading), -cos(heading))
	var right := Vector2(cos(heading), sin(heading))
	# Pitch back under acceleration, dive under braking, roll out of turns.
	var want := Vector2(accel.dot(forward) * 0.0065, accel.dot(right) * 0.009)
	var step := minf(delta, 0.05)
	var lean_v: Vector2 = v.lean_v
	var lean_now: Vector2 = v.lean_now
	lean_v += ((want - lean_now) * 120.0 - lean_v * 11.0) * step
	lean_now += lean_v * step
	lean_now = lean_now.limit_length(0.2)
	v.lean_v = lean_v
	v.lean_now = lean_now
	var whip_v: Vector2 = v.whip_v
	var whip_now: Vector2 = v.whip_now
	whip_v += ((want * 3.2 - lean_now * 1.5 - whip_now) * 70.0 - whip_v * 4.5) * step
	whip_now += whip_v * step
	whip_now = whip_now.limit_length(0.6)
	v.whip_v = whip_v
	v.whip_now = whip_now
	var jolt_v: float = v.jolt_v
	var jolt: float = v.jolt
	jolt_v += (-jolt * 260.0 - jolt_v * 13.0) * step
	jolt += jolt_v * step
	v.jolt_v = jolt_v
	v.jolt = clampf(jolt, -0.6, 0.6)
	var lean: Node3D = v.lean
	var bounce := 0.0
	if winner:
		bounce = 0.14 * absf(sin(_clock * 4.6))
	elif alive and velocity.length() > 0.5:
		bounce = 0.012 * sin(_clock * 41.0 + float(v.tint.h) * 9.0)
	lean.position.y = bounce
	lean.rotation = Vector3(lean_now.x, 0.0, lean_now.y)
	if tip != Vector3.ZERO:
		# Tip about the car's own axes toward the fall direction.
		var car_node: Node3D = v.car
		var local: Vector3 = car_node.global_transform.basis.inverse() * tip
		lean.rotation = Vector3(local.z * 1.3, 0.0, -local.x * 1.3)
	var squash := float(v.jolt)
	lean.scale = Vector3(1.0 + 0.22 * squash, 1.0 - 0.3 * squash, 1.0 + 0.22 * squash)
	v.whip.rotation = Vector3(whip_now.x, 0.0, whip_now.y)
	v.flash = maxf(0.0, float(v.flash) - delta * 2.8)
	for paint in v.paints:
		paint.emission = Color.WHITE if float(v.flash) > 0.0 else v.tint
		paint.emission_energy_multiplier = SELF_LIGHT if float(v.flash) <= 0.0 else SELF_LIGHT + float(v.flash) * 0.9
	var driver: Node3D = v.driver
	driver.material.set_shader_parameter("flash", clampf(float(v.flash) * 1.2, 0.0, 0.7))
	v.hit_time = maxf(0.0, float(v.hit_time) - delta)
	if not alive:
		driver.play("knockdown", 0.06, 1.4)
	elif winner:
		driver.play("victory", 0.2)
	elif float(v.hit_time) > 0.0:
		driver.play("hit", 0.05, 1.7)
	else:
		driver.play("idle", 0.25)
	driver.anim.advance(delta)

func _update_splash(v: Dictionary, out: float, alive: bool) -> void:
	var water_age := out - WATER_HIT
	v.splash.visible = not alive and water_age >= 0.0 and water_age < 1.1
	v.column.visible = not alive and water_age >= 0.0 and water_age < 0.7
	if v.column.visible:
		var splash_at: Vector2 = v.water_at
		var rise := sin(minf(water_age / 0.7, 1.0) * PI)
		v.column.position = Vector3(splash_at.x, WATER_Y + rise * 1.1, splash_at.y)
		v.column.scale = Vector3(1.0 + water_age * 1.5, maxf(0.05, rise * 2.2), 1.0 + water_age * 1.5)
		v.column_mat.albedo_color = Color(0.88, 1.0, 0.97, 0.7 * (1.0 - water_age / 0.7))
	if v.splash.visible:
		var splash_at: Vector2 = v.water_at
		var radius := 0.7 + water_age * 2.8
		v.splash.position = Vector3(splash_at.x, WATER_Y + 0.027, splash_at.y)
		v.splash.scale = Vector3(radius, 1.0, radius)
		v.water.albedo_color = Color(0.82, 1.0, 0.95, 0.9 * (1.0 - water_age / 1.1))
		v.drops.visible = level != "low" and water_age < 0.7
		if v.drops.visible:
			_scatter_drops(v.drops.multimesh, water_age / 0.7, radius)

func _scatter_drops(foam: MultiMesh, age: float, radius: float) -> void:
	var spread := (0.3 + age * 2.4) / radius
	var shrink := Vector3.ONE * (1.0 - age * 0.8) / radius
	for i in foam.instance_count:
		var angle := TAU * i / foam.instance_count + 0.3 * (i % 2)
		var height := maxf(0.0, age * (7.0 + (i % 3) * 1.2 - age * 8.5))
		var pose := Transform3D(Basis.from_scale(Vector3(shrink.x, 1.0 - age * 0.8, shrink.z)), _point(spread, height, angle))
		foam.set_instance_transform(i, pose)

func _flash(at: Vector3, tint: Color, life: float, from: float, to: float, inner: float, pop: float) -> void:
	var pick: Dictionary = _flashes[0]
	for f in _flashes:
		if float(f.life) <= 0.0:
			pick = f
			break
		if float(f.life) < float(pick.life):
			pick = f
	pick.merge({"life": life, "span": life, "from": from, "to": to, "inner": inner, "tint": tint, "pop": pop}, true)
	pick.ring.position = Vector3(at.x, 0.05, at.z)
	pick.star.position = at + Vector3(0, 0.25, 0)
	pick.ring.visible = true
	pick.star.visible = true

func _popup(text: String, at: Vector3, color: Color, life: float, size: float) -> void:
	var pick: Dictionary = _popups[0]
	for popup in _popups:
		if float(popup.life) <= 0.0:
			pick = popup
			break
		if float(popup.life) < float(pick.life):
			pick = popup
	var label: Label3D = pick.node
	label.text = text
	label.position = at
	label.modulate = color
	label.scale = Vector3.ONE * size
	label.visible = true
	pick.life = life
	pick.span = life
	pick.size = size

func _update_effects(delta: float) -> void:
	for f in _flashes:
		if float(f.life) <= 0.0:
			continue
		f.life = float(f.life) - delta
		if float(f.life) <= 0.0:
			f.ring.visible = false
			f.star.visible = false
			continue
		var t := 1.0 - float(f.life) / float(f.span)
		var grow := 1.0 - (1.0 - t) * (1.0 - t)
		var radius := lerpf(float(f.from), float(f.to), grow)
		f.ring.scale = Vector3(radius, 1.0, radius)
		var mat: ShaderMaterial = f.mat
		mat.set_shader_parameter("tint", f.tint)
		mat.set_shader_parameter("alpha", (1.0 - t) * 0.65)
		mat.set_shader_parameter("inner", lerpf(float(f.inner), 0.9, t))
		var star_t := clampf(t * 2.2, 0.0, 1.0)
		f.star.visible = star_t < 1.0
		f.star.scale = Vector3.ONE * float(f.pop) * (0.6 + 0.9 * sin(star_t * PI * 0.5)) * (1.0 - star_t * 0.4)
		f.star.rotation.z = t * 0.6
		f.star_mat.albedo_color = Color(1.0, 0.95, 0.7, 1.0 - star_t)
	for popup in _popups:
		if float(popup.life) <= 0.0:
			continue
		popup.life = float(popup.life) - delta
		var label: Label3D = popup.node
		if float(popup.life) <= 0.0:
			label.visible = false
			continue
		var t: float = 1.0 - float(popup.life) / float(popup.span)
		label.position.y += delta * 1.2
		label.scale = Vector3.ONE * float(popup.size) * (1.0 + 0.5 * maxf(0.0, 1.0 - t * 6.0))
		label.modulate.a = clampf((1.0 - t) * 2.4, 0.0, 1.0)
	if _spotlight.visible and (_round == null or (_round.phase != "finished" and _champion < 0)):
		_spotlight.visible = false

func _clear_effects() -> void:
	for f in _flashes:
		f.life = 0.0
		f.ring.visible = false
		f.star.visible = false
	for popup in _popups:
		popup.life = 0.0
		popup.node.visible = false
	for burst in _sparks + _puffs:
		burst.emitting = false
	_spotlight.visible = false

# ------------------------------------------------------------------ geometry

func _annulus(inner: float, outer: float, segments: int = SEGMENTS, coverage: float = 1.0) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in segments:
		_strip(surface, inner, outer, 0.0, i * TAU / segments, (i + coverage) * TAU / segments, Color.WHITE)
	return surface.commit()

func _disc_mesh(radius: float, sides: int) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for n in sides:
		_tri(surface, Vector3.ZERO, _point(radius, 0.0, (n + 1) * TAU / sides), _point(radius, 0.0, n * TAU / sides), Vector3.UP, Color.WHITE)
	return surface.commit()

func _ring_strip(surface: SurfaceTool, inner: float, outer: float, y: float, segments: int, color: Color) -> void:
	for n in segments:
		_strip(surface, inner, outer, y, n * TAU / segments, (n + 1) * TAU / segments, color)

func _strip(surface: SurfaceTool, inner: float, outer: float, y: float, a: float, b: float, color: Color) -> void:
	_quad(surface, _point(inner, y, a), _point(outer, y, a),
		_point(outer, y, b), _point(inner, y, b), Vector3.UP, color)

func _wall(surface: SurfaceTool, radius: float, a: float, b: float, top: float, base: float, color: Color) -> void:
	var normal := _point(1.0, 0.0, (a + b) * 0.5)
	_quad(surface, _point(radius, top, a), _point(radius, base, a),
		_point(radius, base, b), _point(radius, top, b), normal, color)

func _point(radius: float, y: float, angle: float) -> Vector3:
	return Vector3(cos(angle) * radius, y, sin(angle) * radius)

func _quad(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, color: Color) -> void:
	for vertex in [a, b, c, a, c, d]:
		surface.set_normal(normal)
		surface.set_color(color)
		surface.add_vertex(vertex)

func _tri(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, normal: Vector3, color: Color) -> void:
	for vertex in [a, b, c]:
		surface.set_normal(normal)
		surface.set_color(color)
		surface.add_vertex(vertex)

func _paint(color: Color, unshaded: bool = false) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.83
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	if unshaded:
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if color.a < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material

func _paint_vertex() -> StandardMaterial3D:
	var material := _paint(Color.WHITE)
	material.vertex_color_use_as_albedo = true
	return material

func _mesh(parent: Node3D, resource: Mesh, at: Vector3, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = resource
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)
	node.position = at
	return node

func _tag(caption: String, color: Color, pixels: float) -> Label3D:
	var label := Label3D.new()
	label.text = caption
	label.font = Kit.heavy
	label.font_size = 43
	label.outline_size = 13
	label.modulate = color
	label.outline_modulate = Color("0c1b29")
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.pixel_size = pixels
	add_child(label)
	return label

func _floor_text(parent: Node3D, caption: String, pixels: float, color: Color) -> Label3D:
	var sign := Label3D.new()
	sign.font = Kit.display
	sign.text = caption
	sign.font_size = 35
	sign.line_spacing = -8
	sign.pixel_size = pixels
	sign.outline_size = 0
	sign.modulate = color
	parent.add_child(sign)
	sign.position.y = 0.018
	sign.rotation.x = -PI / 2.0
	return sign
