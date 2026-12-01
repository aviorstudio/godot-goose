@tool
extends EditorPlugin

func _enter_tree() -> void:
	call_deferred("_exercise_reload")

func _exercise_reload() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		push_error("Expected a candidate binary")
		get_tree().quit(1)
		return

	var original := ClassDB.instantiate("ReloadFixture") as Resource
	original.set("saved_value", 42)
	var original_id := original.get_instance_id()
	var candidate := "res://bin/candidate." + args[0].get_extension()
	var config := ConfigFile.new()
	var path := "res://reload_check.gdextension"
	var replaced := DirAccess.copy_absolute(args[0], candidate) == OK and config.load(path) == OK
	if replaced:
		var feature := config.get_section_keys("libraries")[0]
		config.set_value("libraries", feature, candidate)
		replaced = config.save(path) == OK

	if not replaced or GDExtensionManager.reload_extension(path) != GDExtensionManager.LOAD_STATUS_OK:
		push_error("Could not reload the candidate Goose extension")
		get_tree().quit(1)
		return

	var replacement := ClassDB.instantiate("ReloadFixture") as Resource
	var restored = original.get("saved_value")
	var revision = replacement.get("revision")
	if original.get_instance_id() != original_id or restored != 42 or revision != 2:
		push_error("Reload should keep object identity and value 42, then instantiate revision 2. Got %s and %s." %
			[restored, revision])
		get_tree().quit(1)
		return
	print("Native reload integration passed")
	get_tree().quit()
