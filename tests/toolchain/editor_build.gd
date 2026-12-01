@tool
extends EditorPlugin

func _enter_tree() -> void:
	call_deferred("_exercise_build")

func _exercise_build() -> void:
	var source := "res://addons/goose_game/game.goose"
	var attached := "res://addons/goose_game/editor_attached.goose"
	var original := FileAccess.get_file_as_string(source)
	var builder = preload("res://addons/goose_game/editor.gd").new()
	_write(source, original + "\nfn {\n")
	var rejected: bool = not builder._build()
	_write(source, original.replace("Hello from Goose!", "Rebuilt from the editor!"))
	_write(attached, FileAccess.get_file_as_string(attached).replace("Attached revision one", "Attached revision two"))
	var rebuilt: bool = builder._build()
	builder.free()
	if rejected and rebuilt:
		print("Editor build integration passed")
		get_tree().quit()
	else:
		get_tree().quit(1)

func _write(path: String, data: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(data)
	file.close()
