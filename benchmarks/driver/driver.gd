extends Node
# Benchmark driver, shared by every implementation (Goose, Rust/gdext, C++/godot-cpp, GDScript).
#
# Usage: godot --headless --fixed-fps 60 --path <stage> -- impl=<Goose|Rust|Cpp|Gd|None> [only=a,b] [mem=<Kind>|@<EngineClass>]
#
# Contract each implementation provides, with class names prefixed by the implementation name P
# (GooseBench, RustBench, CppBench; GDScript implementation: res://gd/<kind>.gd):
#   PBench  extends Control. Members:
#     b_<name>(n: int) -> int   runs n iterations of <name> inside the implementation and returns a
#                               checksum, or -1 when the API is not available (reported as n/a).
#       get_position        n x Control.get_position, summing x
#       set_position        n x Control.set_position(Vector2(i, i))
#       many_args           n x Control.set_anchor_and_offset(side, 0.5, 1.0, false)  (4 arguments)
#       static_call         n x Input singleton is_action_pressed("ui_accept")
#       conv_int / conv_float / conv_bool    box into a Variant and read it back
#       conv_vec2 / conv_vec3                same, with the vector's x
#       conv_string                          String "hello world" -> Variant -> UTF-8 length
#       conv_stringname                      StringName "hello_world" -> Variant -> String length
#       array_build3                         new Array, append 3 ints, read size and element 0
#       dict_set_get                         new Dictionary, set "a" and "b", get "a"
#       pba_build                            new PackedByteArray, append 16 bytes, read size and byte 3
#       create_node / create_ref             construct and free an engine Node / RefCounted
#       signal_emit                          n x emit_signal("pinged") with the listener on_pinged connected
#       signal_emit_idle                     n x emit_signal("idle") with no listener
#       signal_connect                       n x connect("idle", on_pinged) then disconnect
#       prop_get / prop_set                  n x Object get/set("position") through the class database
#     ping(i: int) -> int         returns i + 1
#     sum3(a: float, b: float, c: float) -> float
#     echo_vec2(v: Vector2) -> Vector2, echo_string(s: String) -> String
#     on_pinged()                 increments a counter; signals: pinged(), idle()
#     property value: int
#   PTick extends Node2D (empty _process), PPhysTick extends Node2D (empty _physics_process),
#   PLight extends Node2D (no callbacks), PRef extends RefCounted.
# Output: one line per sample, "RESULT\t<impl>\t<metric>\t<value>"; ns per operation unless named otherwise.

var impl := "Goose"
var only := PackedStringArray()
var mem_kind := ""

const MICRO := {
	"get_position": 200000, "set_position": 200000, "many_args": 200000, "static_call": 200000,
	"conv_int": 200000, "conv_float": 200000, "conv_bool": 200000, "conv_vec2": 200000, "conv_vec3": 200000,
	"conv_string": 100000, "conv_stringname": 100000, "array_build3": 50000, "dict_set_get": 50000,
	"pba_build": 50000, "create_node": 20000, "create_ref": 50000, "signal_emit": 100000,
	"signal_emit_idle": 200000, "signal_connect": 50000, "prop_get": 100000, "prop_set": 100000,
}

func make(kind: String) -> Object:
	if impl == "Gd":
		return load("res://gd/%s.gd" % kind.to_lower()).new()
	return ClassDB.instantiate(StringName(impl + kind))

func emit(metric: String, value: float) -> void:
	print("RESULT\t%s\t%s\t%.3f" % [impl, metric, value])

func wanted(name: String) -> bool:
	if only.is_empty():
		return true
	for item in only:
		if item == name or name.begins_with(item + ".") or item.begins_with(name + "."):
			return true
	return false

func rss_kb() -> int:
	var f := FileAccess.open("/proc/self/statm", FileAccess.READ)
	return int(f.get_line().split(" ")[1]) * 4

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		match kv[0]:
			"impl": impl = kv[1]
			"only": only = kv[1].split(",")
			"mem": mem_kind = kv[1]
	emit("startup_ms", Time.get_ticks_msec())
	if impl == "None":
		get_tree().quit()
		return
	if mem_kind != "":
		await _memory()
	else:
		await _suite()
	get_tree().quit()

func _memory() -> void:
	const COUNT := 20000
	var keep := []
	keep.resize(COUNT)
	var before := rss_kb()
	for i in COUNT:
		keep[i] = ClassDB.instantiate(StringName(mem_kind.substr(1))) if mem_kind.begins_with("@") else make(mem_kind)
	var after := rss_kb()
	emit("mem_bytes_per_object." + mem_kind, float(after - before) * 1024.0 / COUNT)
	for o in keep:
		if o is Node:
			o.free()

func _suite() -> void:
	if wanted("micro"):
		var bench := make("Bench") as Control
		add_child(bench)
		bench.connect("pinged", Callable(bench, "on_pinged"))
		for name in MICRO:
			if not wanted("micro." + name):
				continue
			bench.call("b_" + name, MICRO[name] / 10)  # warm up
			var t0 := Time.get_ticks_usec()
			var r: int = bench.call("b_" + name, MICRO[name])
			var dt := Time.get_ticks_usec() - t0
			emit("micro." + name, -1.0 if r == -1 else dt * 1000.0 / MICRO[name])
		bench.queue_free()
	if wanted("calls"):
		_calls()
	if wanted("create"):
		_create()
	if wanted("frames"):
		await _frames()

func _calls() -> void:
	var o := make("Bench")
	var n := 200000
	var t0 := Time.get_ticks_usec()
	var acc := 0
	for i in n:
		acc += i
	var base := Time.get_ticks_usec() - t0
	emit("calls.loop_baseline", base * 1000.0 / n)
	t0 = Time.get_ticks_usec()
	for i in n:
		acc += o.ping(i)
	emit("calls.ping", (Time.get_ticks_usec() - t0 - base) * 1000.0 / n)
	t0 = Time.get_ticks_usec()
	for i in n:
		acc += o.sum3(1.0, 2.0, 3.0)
	emit("calls.sum3", (Time.get_ticks_usec() - t0 - base) * 1000.0 / n)
	var v := Vector2(1, 2)
	t0 = Time.get_ticks_usec()
	for i in n:
		v = o.echo_vec2(v)
	emit("calls.echo_vec2", (Time.get_ticks_usec() - t0 - base) * 1000.0 / n)
	var s := "hello world"
	t0 = Time.get_ticks_usec()
	for i in n:
		s = o.echo_string(s)
	emit("calls.echo_string", (Time.get_ticks_usec() - t0 - base) * 1000.0 / n)
	t0 = Time.get_ticks_usec()
	for i in n:
		o.value = i
	emit("calls.prop_set", (Time.get_ticks_usec() - t0 - base) * 1000.0 / n)
	t0 = Time.get_ticks_usec()
	for i in n:
		acc += o.value
	emit("calls.prop_get", (Time.get_ticks_usec() - t0 - base) * 1000.0 / n)
	if o.value != n - 1 or acc == 0:
		push_error("calls: property round trip failed %s" % o.value)
	o.free()

func _create() -> void:
	var n := 20000
	var t0 := Time.get_ticks_usec()
	for i in n:
		var r := make("Ref")
	emit("create.ref", (Time.get_ticks_usec() - t0) * 1000.0 / n)
	t0 = Time.get_ticks_usec()
	for i in n:
		var node := make("Light")
		node.free()
	emit("create.node", (Time.get_ticks_usec() - t0) * 1000.0 / n)

func _frames() -> void:
	for kind in ["Tick", "PhysTick"]:
		for count in [1, 1000, 10000]:
			if not wanted("frames.%s.%d" % [kind, count]):
				continue
			var frames := 20000 if count == 1 else (3000 if count == 1000 else 400)
			var ms_tick := await _frame_ms(kind, count, frames)
			var ms_base := await _frame_ms("Light", count, frames)
			emit("frames.%s.%d.ns_per_node" % [kind, count], (ms_tick - ms_base) * 1.0e6 / count)
			emit("frames.%s.%d.frame_us" % [kind, count], ms_tick * 1000.0)

func _frame_ms(kind: String, count: int, frames: int) -> float:
	var root := Node.new()
	add_child(root)
	for i in count:
		root.add_child(make(kind))
	for i in 10:
		await get_tree().process_frame
	var t0 := Time.get_ticks_usec()
	for i in frames:
		await get_tree().process_frame
	var dt := Time.get_ticks_usec() - t0
	root.queue_free()
	await get_tree().process_frame
	return dt / 1000.0 / frames
