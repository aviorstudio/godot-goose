extends Node

var failures := 0

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func probe_with_gain(gain: float) -> Node2D:
	var probe := ClassDB.instantiate("BindingProbe") as Node2D
	probe.set("gain", gain)
	add_child(probe)
	return probe

func exercise_lifecycle(first, second) -> void:
	Input.action_press("test_action")
	for frame in range(5):
		await get_tree().physics_frame
	Input.action_release("test_action")
	check(first.inspect_state().frames > 0, "Process callbacks should run")
	check(first.inspect_state().physics_frames > 0, "Physics callbacks should run")
	check(first.position.x > 0 and is_equal_approx(second.position.x, 3.0 * first.position.x),
		"Each instance should use its own Inspector setting")
	check(first.node_is_live(second.get_instance_id()), "A live typed object should resolve")
	check(not first.node_is_live(get_instance_id()), "A handle of the wrong class should fail")
	var previous: int = second.get_instance_id()
	var exits: int = first.exit_count()
	second.free()
	var replacement := probe_with_gain(12.0)
	check(first.exit_count() == exits + 1, "Exit-tree callbacks should run")
	check(not first.node_is_live(previous) and first.node_is_live(replacement.get_instance_id()),
		"A replacement must not revive the freed object's handle")

func exercise_signal(first) -> void:
	var victim := probe_with_gain(1.0)
	var victim_id := victim.get_instance_id()
	var values: Array[int] = []
	var reentry: Array[bool] = []
	check(first.bind_sample(first.get_instance_id()), "Goose should connect its own typed listener")
	check(first.bind_sample(victim_id), "Goose should connect a second listener")
	var dispose := func(value: int) -> void:
		values.append(value)
		reentry.append(first.node_is_live(first.get_instance_id()))
		victim.free()
	first.sample.connect(dispose, CONNECT_ONE_SHOT)
	first.fire(17)
	check(values == [17] and reentry == [false], "Signal payload should arrive during the original call")
	check(first.sample_count() == 0, "Synchronous signals should defer Goose callbacks")
	for frame in range(3):
		await get_tree().process_frame
	check(first.sample_count() == 17, "The live listener should receive its queued signal")
	check(not first.node_is_live(victim_id), "Freed listeners should stay invalid during dispatch")
	check(first.all_samples() == 1, "The freed listener must not consume its queued event")
	check(first.unbind_sample(first.get_instance_id()), "Goose should disconnect an active listener")
	check(not first.unbind_sample(first.get_instance_id()), "Disconnect should reject an absent connection")
	first.fire(29)
	for frame in range(3):
		await get_tree().process_frame
	check(first.sample_count() == 17, "The disconnected listener should receive no later event")

func hold_temporary_resource(first) -> WeakRef:
	var resource := ClassDB.instantiate("BindingSettings") as Resource
	first.hold_resource(resource)
	return weakref(resource)

func is_resource_alive(weak: WeakRef) -> bool:
	return weak.get_ref() != null

func exercise_values(first) -> void:
	check(first.round_trip([]) == null, "Reject input of the wrong Variant type")
	check(first.round_trip({"text": 4}) == null, "Reject input with a mismatched field type")
	var text := "雪 Goose 🪿"
	var actual = first.round_trip({"text": text})
	check(actual == {"text": text, "list": [text, Vector3(1, 2, 3), Color(0, 0.5, 1, 1)],
		"bytes": PackedByteArray([17, 42]), "name": &"雪 Goose 🪿", "name_text": text,
		"path": ^"雪/🪿", "path_text": "雪/🪿", "unsupported_text": ""},
		"Copy text, names, node paths, structured values and packed arrays through Variant")
	var weak := hold_temporary_resource(first)
	check(is_resource_alive(weak), "Retained Goose handles should own engine resources")
	first.drop_resource()
	check(not is_resource_alive(weak), "Releasing a Goose handle should drop its engine reference")

func exercise_resources() -> void:
	var settings := ClassDB.instantiate("BindingSettings") as Resource
	check(settings.get("stored_limit") == 8, "Properties should start with their declared defaults")
	var metadata: Dictionary = {}
	for property in settings.get_property_list():
		metadata[property.name] = property
	check(metadata["Stored"].usage == PROPERTY_USAGE_GROUP, "Inspector groups should be registered")
	check(metadata["stored_mode"].hint == PROPERTY_HINT_ENUM, "Enum hints should be registered")
	check(metadata["stored_scene"].hint_string == "PackedScene", "Resource hints should be typed")
	settings.set("stored_limit", 16)
	settings.set("stored_label", "保存")
	settings.set("stored_scene", preload("res://child.tscn"))
	check(ResourceSaver.save(settings, "user://binding-test.tres") == OK, "Custom resources should save")
	var restored := ResourceLoader.load("user://binding-test.tres", "", ResourceLoader.CACHE_MODE_IGNORE)
	check(restored != null and restored.get("stored_limit") == 16 and restored.get("stored_label") == "保存"
		and restored.get("stored_scene") is PackedScene, "Saved custom resource data and references should restore")
	check(DirAccess.remove_absolute("user://binding-test.tres") == OK, "Remove the saved fixture resource")

func exercise_interop(first) -> void:
	var probe = ClassDB.instantiate("InteropProbe")
	var label := Label.new()
	label.name = "Label"
	probe.add_child(label)
	var body := CharacterBody3D.new()
	body.name = "Body"
	probe.add_child(body)
	add_child(probe)
	check(probe.enabled and probe.configure_nodes(9, "HUD 雪"), "Call a typed multi-argument native method")
	check(label.text == "HUD 雪" and label.modulate == Color(0.25, 0.5, 0.75, 1),
		"Generated Control APIs should round-trip text and color")
	check(body.position == Vector3(2, 3, 4) and body.velocity == Vector3(9, 0, 0),
		"Generated 3D and physics APIs should handle vector positions and velocities")
	var deliveries: Array = []
	probe.updated.connect(func(value: int, text: String) -> void: deliveries.append([value, text]))
	probe.updated.connect(Callable(probe, "accept_update"))
	probe.publish(7, "signal payload")
	check(deliveries == [[7, "signal payload"]], "Both signal arguments should arrive in order")
	check(probe.read_events()[5] == 0, "A reentrant native method should defer")
	var child_id: int = first.spawn_fixture()
	var event := InputEventAction.new()
	event.action = "test_action"
	event.pressed = true
	Input.parse_input_event(event)
	for frame in range(3):
		await get_tree().process_frame
	var counts: Array = probe.read_events()
	check(counts[0] == 1 and counts[1] > 0, "Enter-tree and draw callbacks should run")
	check(counts[2] == 1 and counts[3] == 1 and counts[4] == 1,
		"Input reaches native and attached scripts: %s" % [counts])
	check(counts[5] == 7, "All deferred arguments should survive until the next frame")
	first.release_fixture(child_id)
	probe.queue_free()

func exercise_engine(first) -> void:
	var child_id: int = first.spawn_fixture()
	var child := instance_from_id(child_id) as Node2D
	check(child != null and child.get_parent() == first and child.position == Vector2(33, 24),
		"Engine wrappers should load, instantiate, parent and position a PackedScene")
	if child != null:
		var script := child.get_script() as Script
		check(script != null and script.get_class() == "GooseCompiledScript" and script.can_instantiate(),
			"A compiled .goose file should attach as a Godot Script resource")
		if script != null:
			var compiled_source := script.source_code
			check(compiled_source.contains("namespace attached;"), "The editor should receive the Goose source text")
			script.source_code += "\n// Unbuilt edit"
			check(not script.can_instantiate(), "Changed script source should require a build")
			script.source_code = compiled_source
			check(script.can_instantiate(), "The compiled source should be accepted again")
		var timer := child.get_node("Clock") as Timer
		check(timer.one_shot and not timer.is_stopped(), "Goose should configure and start the Timer")
		await timer.timeout
		check(child.position.x > 33.0, "The attached script should receive process callbacks")
		first.release_fixture(child_id)
		await get_tree().process_frame
		await get_tree().process_frame
		check(not first.node_is_live(child_id), "Goose should queue nodes for deletion")

func _ready() -> void:
	var first := probe_with_gain(2.0)
	var second := probe_with_gain(6.0)
	await exercise_lifecycle(first, second)
	await exercise_signal(first)
	exercise_values(first)
	exercise_resources()
	await exercise_interop(first)
	await exercise_engine(first)
	if failures == 0:
		print("Extension integration passed")
	get_tree().quit(0 if failures == 0 else 1)
