extends SceneTree

var server := TCPServer.new()
var packets := PacketPeerStream.new()
var deadline := 0
var child := -1

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	if server.listen(0, "127.0.0.1") != OK:
		_fail("Could not start the test debugger")
		return
	var address := "tcp://127.0.0.1:%d" % server.get_local_port()
	var game_log := ProjectSettings.globalize_path("res://.godot/debugged-game.log")
	child = OS.create_process(OS.get_executable_path(), ["--headless", "--fixed-fps", "60", "--path", ProjectSettings.globalize_path("res://"),
		"--remote-debug", address, "--log-file", game_log])
	deadline = Time.get_ticks_msec() + 15000
	while not server.is_connection_available() and Time.get_ticks_msec() < deadline:
		await process_frame
	if not server.is_connection_available():
		_fail("The game did not connect")
		return
	packets.stream_peer = server.take_connection()

	var stopped := await _message("debug_enter")
	if stopped.is_empty() or stopped[2].size() != 4 or stopped[2][1] != "Goose breakpoint" or not stopped[2][2]:
		_fail("Expected a Goose breakpoint with a stack, got %s" % [stopped])
		return
	var thread: int = stopped[1]
	packets.put_var(["get_stack_dump", thread, []])
	var stack := await _message("stack_dump")
	packets.put_var(["get_stack_frame_vars", thread, [0]])
	var local := await _message("stack_frame_var")
	packets.put_var(["continue", thread, []])
	if (stack.is_empty() or not str(stack[2]).contains("res://fixture.goose")
		or not str(stack[2]).contains("goose_project_event")
		or local.is_empty() or not str(local[2]).contains("attached_inputs")):
		_fail("Unexpected stack or locals: %s %s" % [stack, local])
		return
	while OS.is_process_running(child) and Time.get_ticks_msec() < deadline:
		await process_frame
	var transcript := FileAccess.get_file_as_string(game_log)
	if OS.is_process_running(child) or not transcript.contains("Extension integration passed"):
		_fail("The game did not finish successfully after resuming.\n%s" % transcript)
		return
	print("Goose debugger integration passed")
	quit()

func _message(kind: String) -> Array:
	while Time.get_ticks_msec() < deadline:
		while packets.get_available_packet_count() > 0:
			var data = packets.get_var()
			if data is Array and data.size() == 3 and data[0] == kind:
				return data
		await process_frame
	return []

func _fail(reason: String) -> void:
	if child > 0 and OS.is_process_running(child):
		OS.kill(child)
	push_error(reason)
	quit(1)
