extends Node

func _ready() -> void:
	var arena := preload("res://arena.tscn").instantiate()
	add_child(arena)
	var spawner = arena.get_node("Spawner")
	for frame in range(5):
		await get_tree().physics_frame
	if spawner.configured_pace() != 83 or spawner.position.x <= 0.0:
		push_error("Goose registration, scene properties or physics processing failed")
		get_tree().quit(1)
		return
	print("Arena smoke passed")
	get_tree().quit()
