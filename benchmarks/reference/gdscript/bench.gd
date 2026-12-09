extends Control

signal pinged
signal idle

var value := 0
var counter := 0

func ping(i: int) -> int:
	return i + 1

func sum3(a: float, b: float, c: float) -> float:
	return a + b + c

func echo_vec2(v: Vector2) -> Vector2:
	return v

func echo_string(s: String) -> String:
	return s

func on_pinged() -> void:
	counter += 1

func b_get_position(n: int) -> int:
	var acc := 0.0
	for i in n:
		acc += position.x
	return int(acc)

func b_set_position(n: int) -> int:
	for i in n:
		position = Vector2(i, i)
	return n

func b_many_args(n: int) -> int:
	for i in n:
		set_anchor_and_offset(i & 3, 0.5, 1.0, false)
	return n

func b_static_call(n: int) -> int:
	var acc := 0
	for i in n:
		if Input.is_action_pressed("ui_accept"):
			acc += 1
	return acc

func b_conv_int(n: int) -> int:
	var acc := 0
	for i in n:
		var v: Variant = i
		acc += v as int
	return acc

func b_conv_float(n: int) -> int:
	var acc := 0.0
	for i in n:
		var v: Variant = float(i)
		acc += v as float
	return int(acc)

func b_conv_bool(n: int) -> int:
	var acc := 0
	for i in n:
		var v: Variant = (i & 1) == 1
		if v as bool:
			acc += 1
	return acc

func b_conv_vec2(n: int) -> int:
	var acc := 0.0
	for i in n:
		var v: Variant = Vector2(i, i)
		acc += (v as Vector2).x
	return int(acc)

func b_conv_vec3(n: int) -> int:
	var acc := 0.0
	for i in n:
		var v: Variant = Vector3(i, i, i)
		acc += (v as Vector3).x
	return int(acc)

func b_conv_string(n: int) -> int:
	var acc := 0
	for i in n:
		var v: Variant = "hello world"
		acc += (v as String).to_utf8_buffer().size()
	return acc

func b_conv_stringname(n: int) -> int:
	var acc := 0
	for i in n:
		var v: Variant = &"hello_world"
		acc += String(v as StringName).length()
	return acc

func b_array_build3(n: int) -> int:
	var acc := 0
	for i in n:
		var a := []
		a.append(i)
		a.append(i)
		a.append(i)
		acc += a.size() + (a[0] as int)
	return acc

func b_dict_set_get(n: int) -> int:
	var acc := 0
	for i in n:
		var d := {}
		d["a"] = i
		d["b"] = i
		acc += d["a"] as int
	return acc

func b_pba_build(n: int) -> int:
	var acc := 0
	for i in n:
		var p := PackedByteArray()
		for j in 16:
			p.append(j)
		acc += p.size() + p[3]
	return acc

func b_create_node(n: int) -> int:
	for i in n:
		var node := Node.new()
		node.free()
	return n

func b_create_ref(n: int) -> int:
	for i in n:
		var r := RefCounted.new()
	return n

func b_signal_emit(n: int) -> int:
	for i in n:
		pinged.emit()
	return counter

func b_signal_emit_idle(n: int) -> int:
	for i in n:
		idle.emit()
	return n

func b_signal_connect(n: int) -> int:
	var c := Callable(self, "on_pinged")
	for i in n:
		connect("idle", c)
		disconnect("idle", c)
	return n

func b_prop_get(n: int) -> int:
	var acc := 0.0
	for i in n:
		acc += (get("position") as Vector2).x
	return int(acc)

func b_prop_set(n: int) -> int:
	for i in n:
		set("position", Vector2(i, i))
	return n
