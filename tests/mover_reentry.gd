extends SceneTree


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var scene := (load("res://mover.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	var mover = scene.get_node("First")
	for frame in range(4):
		await process_frame
	var position_before: float = mover.position.x
	var steps_before: int = mover.get_received_steps()
	if position_before <= 56.0 or steps_before != 1:
		_fail("Mover should start processing and emit once (position %s, received %s)" %
			[position_before, steps_before])
		return
	scene.remove_child(mover)
	await process_frame
	if mover.position.x != position_before or mover.get_received_steps() != steps_before:
		_fail("Detached mover should keep its state and stop processing")
		return
	scene.add_child(mover)
	for frame in range(4):
		await process_frame
	if mover.position.x <= position_before or mover.get_received_steps() != steps_before:
		_fail("Reattached mover should resume with its original state")
		return
	scene.remove_child(mover)
	mover.free()
	print("Mover re-entry passed")
	quit()


func _fail(message: String) -> void:
	push_error(message)
	quit(1)
