extends Node

const DEMO := preload("res://mover.tscn")

var failures := 0
var count_during_signal: Array[int] = []
var could_enter_goose_during_signal: Array[bool] = []

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func _ready() -> void:
	var demo := DEMO.instantiate()
	var first = demo.get_node("First")
	var second = demo.get_node("Second")
	first.advanced.connect(func() -> void:
		count_during_signal.append(first.get_received_steps())
		could_enter_goose_during_signal.append(first.can_move_node(first.get_instance_id())))
	second.advanced.connect(func() -> void: count_during_signal.append(second.get_received_steps()))
	add_child(demo)

	for frame in range(4):
		await get_tree().process_frame

	check(first.speed == 48.0 and second.speed == 96.0, "Scene overrides must reach the native property")
	check(first.position.x > 56.0, "Goose must move the first node")
	check(is_equal_approx(second.position.x - 56.0, 2.0 * (first.position.x - 56.0)),
		"Each node must move at its own speed")
	check(count_during_signal == [0, 0], "Each signal must fire synchronously before Goose receives it")
	check(could_enter_goose_during_signal == [false], "A signal handler must not reenter Goose")
	check(first.get_received_steps() == 1 and second.get_received_steps() == 1,
		"Each Goose instance must consume its own queued signal")

	var stale_id: int = first.get_instance_id()
	check(second.can_move_node(stale_id), "The bridge must resolve a live Node2D ID")
	check(not second.can_move_node(get_instance_id()), "The bridge must reject a non-Node2D ID")
	first.free()
	var replacement = ClassDB.instantiate("GooseMover")
	replacement.advanced.connect(replacement.on_advanced)
	demo.add_child(replacement)
	check(not second.can_move_node(stale_id), "The bridge must reject a freed ID after replacement")
	check(second.can_move_node(replacement.get_instance_id()), "The bridge must resolve the replacement")

	for frame in range(4):
		await get_tree().process_frame

	check(replacement.get_received_steps() == 1, "The replacement must start with independent Goose state")
	check(second.get_received_steps() == 1, "Replacing a node must preserve the survivor's state")
	if failures == 0:
		print("GooseMover smoke passed")
	get_tree().quit(0 if failures == 0 else 1)
