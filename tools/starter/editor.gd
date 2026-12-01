@tool
extends EditorPlugin

const BUILD_DIR := "res://.godot/goose-build"

func _build() -> bool:
	var tools := FileAccess.get_file_as_string(BUILD_DIR + "/goose_game-tools").replace("\r", "").split("\n", false)
	if tools.size() != 3:
		push_error("Goose build is missing. Run the godot-goose setup command again.")
		return false

	var output: Array = []
	var status := OS.execute(tools[1], ["check", "--offline", "--diagnostics", "json", tools[2]], output, true)
	var parser := JSON.new()
	var diagnostics = parser.data if parser.parse("".join(output)) == OK else null
	if diagnostics is Array:
		for issue in diagnostics:
			var location := "%s:%d:%d" % [issue.get("file", tools[2]), int(issue.get("line", 1)),
				int(issue.get("col", 1))]
			var message := "%s: %s" % [location, issue.get("message", "Goose diagnostic")]
			if issue.get("severity") == "error":
				push_error(message)
			else:
				push_warning(message)
	if status != 0:
		if not diagnostics is Array or diagnostics.is_empty():
			push_error("Goose check failed (%d).\n%s" % [status, "".join(output)])
		return false

	output.clear()
	status = OS.execute(tools[0], ["--build", ProjectSettings.globalize_path(BUILD_DIR),
		"--config", "Release", "--parallel"], output, true)
	if status != 0:
		push_error("Goose build failed (%d).\n%s" % [status, "".join(output)])
	return status == 0
