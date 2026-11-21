extends SceneTree
## Watching a round (Session.watching): every watchable game, played by a host
## model in this process, shown on the real main scene of a member who has no
## seat (my_slot() == -1) from launch through the results. Keys are mashed the
## whole time: a watcher must send nothing, and no game may index a seat with
## the missing slot. The runner fails on any engine or script error printed.
##
##   -- --only=sumo     one game, watchable or not (for auditing a game)

const Registry = preload("res://scripts/game_registry.gd")
const KEYS := [KEY_W, KEY_A, KEY_S, KEY_D, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_SPACE, KEY_ENTER, KEY_TAB]
## Host model steps per drawn frame: rounds run four times faster than real time.
const SPEED := 4
const STEP := 1.0 / 60.0
## Seconds of game time before a round counts as stuck.
const LIMIT := 300.0

var main: Node
var failed := false

func _initialize() -> void:
	call_deferred("run")

func check(condition: bool, message: String) -> void:
	if condition or failed:
		return
	failed = true
	push_error(message)
	quit(1)

func run() -> void:
	root.size = Vector2i(1440, 900)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main.test_mode = true
	main.sound_enabled = false
	main.packs.load_bundled()
	for id in Registry.ids():
		main._add_game(id)
	var only := ""
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--only="):
			only = argument.get_slice("=", 1)
	var ids: Array = [only] if not only.is_empty() else Registry.ids().filter(func(id): return Registry.watchable(id))
	ids.sort()
	check(not ids.is_empty() and main.games.has(ids[0]), "No game to watch: %s" % [ids])
	var number := 0
	for id in ids:
		if failed: return
		number += 1
		await watch(id, number)
	if not failed:
		print("WATCH_PASS %s" % ", ".join(ids))
		quit(0)

## Three people in seats 0-2, bots in 3-5, and this machine watching.
func seats() -> Array:
	var list: Array = []
	for i in 6:
		var human := i < 3
		list.append({"peer": i + 1 if human else 0, "name": ("PLAYER %d" % (i + 1)) if human else "BOT %d" % i, "bot": not human, "color": i})
	return list

func watch(id: String, number: int) -> void:
	var session: Node = main.session
	session.mode = "client"
	session.members = [{"peer": 1, "name": "PLAYER 1", "slot": 0}, {"peer": 2, "name": "PLAYER 2", "slot": 1},
		{"peer": 3, "name": "PLAYER 3", "slot": 2}, {"peer": session.multiplayer.get_unique_id(), "name": "WATCHER", "slot": 3}]
	session.party = {"round": true}
	var seed_value := 1000 + number
	var host: RefCounted = main.games[id].make_model()
	host.begin(seed_value, seats(), number)
	session._watch({"seed": seed_value, "seats": seats(), "round": number, "game": id})
	if not session.watching:
		# --only on a game not marked watchable: start it the same way anyway.
		session.watching = true
		session._start(seed_value, seats(), number, id)
	check(main.view == "game" and main.play == main.games[id] and main.model != null, "%s: the watcher's round did not start" % id)
	check(session.my_slot() == -1 and main.local_mask == 0 and not main.shared_screen, "%s: the watcher has a local seat" % id)
	check(main.hud_root.get_node_or_null("WatchTag") != null, "%s: no WATCHING banner" % id)
	var elapsed := 0.0
	var frame := 0
	while not failed and main.view == "game":
		frame += 1
		if host.phase != "finished":
			for i in SPEED:
				host.step(STEP)
			elapsed += STEP * SPEED
			main._snapshot_received(host.snapshot())
		var key: int = KEYS[frame % KEYS.size()]
		press(key, frame % 3 != 0)
		if frame % 7 == 0:
			main._toggle_pause()
			await process_frame
			main._toggle_pause()
		check(elapsed < LIMIT, "%s: the round never finished" % id)
		await process_frame
	for key in KEYS:
		press(key, false)
	check(main.view == "results", "%s: the watcher left the round for %s, not the results" % [id, main.view])
	await process_frame
	session._lobby()
	await process_frame
	check(not session.watching and main.view == "lobby", "%s: the watcher did not return to the lobby" % id)
	print("WATCHED %s: %.0f s of play" % [id, elapsed])

func press(key: int, down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.keycode = key
	event.pressed = down
	Input.parse_input_event(event)
