@tool
extends EditorPlugin

func _enter_tree() -> void:
	call_deferred("_exercise_reload")

func _exercise_reload() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2:
		push_error("Expected a candidate binary and a staged extension path")
		get_tree().quit(1)
		return

	var original := ClassDB.instantiate("ReloadFixture") as Resource
	original.set("saved_value", 42)
	var original_id := original.get_instance_id()
	var temporary := args[1] + ".next"
	var replaced := DirAccess.copy_absolute(args[0], temporary) == OK
	if replaced:
		replaced = DirAccess.rename_absolute(temporary, args[1]) == OK

	if not replaced or GDExtensionManager.reload_extension("res://reload_check.gdextension") != GDExtensionManager.LOAD_STATUS_OK:
		push_error("Could not reload the candidate Goose extension")
		get_tree().quit(1)
		return

	var replacement := ClassDB.instantiate("ReloadFixture") as Resource
	if original.get_instance_id() != original_id or original.get("saved_value") != 42 or replacement.get("revision") != 2:
		push_error("Reload should keep live resource properties and use the new native library")
		get_tree().quit(1)
		return
	print("Native reload integration passed")
	get_tree().quit()
