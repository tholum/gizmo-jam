extends SceneTree
## Players who join while a round is on: the host lets them into the party,
## they watch the round (its launch and snapshots, no seat, no input), and they
## play from the next round.
##
## The host must never use ENet's refuse_new_connections for this. On plain
## UDP it refuses nothing at the socket; Godot 4.5.1 resets every joiner
## instead, and the next ENetConnection::service() reads a freed list node.
## That crashed a macOS host mid-round. So joins and leaves are also churned
## mid-round below.

const Network = preload("res://scripts/session.gd")
const CHURN := 4

var port := 0
var failed := false

func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--port="):
			port = int(argument.get_slice("=", 1))
	call_deferred("run")

func make_session(index: int) -> Node:
	var branch := Node.new()
	branch.name = "Peer%d" % index
	root.add_child(branch)
	set_multiplayer(SceneMultiplayer.new(), branch.get_path())
	var session := Network.new()
	session.name = "Session"
	branch.add_child(session)
	return session

func drop(session: Node) -> void:
	session.close()
	session.get_parent().queue_free()

func check(condition: bool, message: String) -> void:
	if condition or failed:
		return
	failed = true
	push_error(message)
	quit(1)

func wait_for(condition: Callable, message: String, seconds: float = 4.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not failed:
		if condition.call():
			return true
		if Time.get_ticks_msec() >= deadline:
			check(false, message)
			break
		await process_frame
	return false

func frames(count: int) -> void:
	for i in count:
		await process_frame

func run() -> void:
	var host := make_session(0)
	if host.host_game("HOST", port) != OK:
		check(false, "Could not host on UDP port %d" % port)
		return
	var inputs: Array = []
	host.input_received.connect(func(slot, action, pressed): inputs.append([slot, action, pressed]))
	var guest := make_session(1)
	guest.failed.connect(func(message): check(false, "The seated guest failed: %s" % message))
	check(guest.join_game("GUEST", "127.0.0.1", port) == OK, "Could not connect the guest")
	if not await wait_for(func(): return host.members.size() == 2 and guest.members.size() == 2 and host.caps.size() == 1, "The guest never joined"):
		return

	host.start_round()
	if not await wait_for(func(): return guest.playing, "The guest never saw the round start"):
		return
	check(not host.multiplayer.multiplayer_peer.refuse_new_connections, "The host refused at the ENet level during a round")

	# Join and leave mid-round a few times: each must be let in, then dropped.
	for attempt in CHURN:
		var passer := make_session(10 + attempt)
		passer.failed.connect(func(message): check(false, "Mid-round join %d failed: %s" % [attempt, message]))
		check(passer.join_game("PASSER", "127.0.0.1", port) == OK, "Could not start mid-round join %d" % attempt)
		if not await wait_for(func(): return host.members.size() == 3 and passer.members.size() == 3, "Mid-round join %d never got in" % attempt):
			return
		drop(passer)
		if not await wait_for(func(): return host.members.size() == 2 and host.multiplayer.get_peers().size() == 1, "Mid-round leaver %d still holds a seat or a connection" % attempt, 8.0):
			return
		await frames(5)
	check(host.playing and host.round_peers.size() == 2, "Mid-round joins changed the round")

	# A joiner who stays watches the round.
	var late := make_session(2)
	late.failed.connect(func(message): check(false, "The late player failed: %s" % message))
	var launches: Array = []
	late.round_started.connect(func(seed_value, seats, number): launches.append({"seed": seed_value, "round": number, "watching": late.watching, "seats": seats}))
	var snapshots: Array = []
	late.snapshot_received.connect(func(data): snapshots.append(data))
	check(late.join_game("LATE", "127.0.0.1", port) == OK, "Could not start the late join")
	if not await wait_for(func(): return launches.size() == 1, "The late player never started watching"):
		return
	var late_id: int = late.multiplayer.get_unique_id()
	check(launches[0].watching and late.watching and late.playing, "The late player is not marked as watching")
	check(launches[0].round == host.round_number and launches[0].seed == host.round_launch.seed, "The late player got a different round")
	check(late.my_slot() == -1, "A watcher must have no seat")
	check(not late.sitting_out(), "A watcher is shown the round, not the lobby")
	check(late_id not in host.round_peers and late_id in host.watchers, "The host does not count the late player as a watcher")
	check(launches[0].seats.all(func(seat): return int(seat.peer) != late_id), "The late player has a seat in a round that started before they joined")
	check("next round" in host.notice, "The join notice does not say when they play: %s" % host.notice)

	host.send_snapshot({"id": host.round_number, "probe": 1})
	if not await wait_for(func(): return snapshots.size() >= 1, "The watcher gets no snapshots"):
		return
	check(int(snapshots[0].get("probe", 0)) == 1, "The watcher got a different snapshot")

	var before := inputs.size()
	late.send_input("jump", true)
	late._receive_input.rpc_id(1, "jump", true)
	guest.send_input("jump", true)
	if not await wait_for(func(): return inputs.size() > before, "The seated guest's input never arrived"):
		return
	await frames(10)
	check(inputs.size() == before + 1 and int(inputs[-1][0]) == guest.my_slot(), "A watcher's input reached the round")

	# Back to the lobby, and the next round seats them.
	host.lobby()
	if not await wait_for(func(): return not late.playing and not guest.playing, "The lobby did not reach everyone"):
		return
	check(not late.watching and late.my_slot() >= 0, "The watcher still has no seat in the lobby")
	check(host.watchers.is_empty(), "The host kept watchers after the round")
	host.start_round()
	if not await wait_for(func(): return launches.size() == 2, "The late player was not launched into the next round"):
		return
	check(not launches[1].watching and not late.watching, "The late player only watched the next round")
	check(late_id in host.round_peers and late.my_slot() >= 0, "The late player has no seat in the next round")
	check(launches[1].seats.any(func(seat): return int(seat.peer) == late_id), "The next round's seats leave out the late player")
	if not failed:
		print("LATE_JOIN_PASS")
		quit(0)
