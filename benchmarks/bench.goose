import godot from "..";

// Goose implementation of the benchmark contract described in bench/driver/driver.gd.

let BENCH = 1;
let TICK = 2;
let PHYS_TICK = 3;
let LIGHT = 4;
let REF = 5;

let PING = 0;
let SUM3 = 1;
let ECHO_VEC2 = 2;
let ECHO_STRING = 3;
let ON_PINGED = 4;
let FIRST_BENCH = 10;

let NAMES = [
    "b_get_position", "b_set_position", "b_many_args", "b_static_call", "b_conv_int", "b_conv_float", "b_conv_bool", "b_conv_vec2", "b_conv_vec3", "b_conv_string", "b_conv_stringname", "b_array_build3", "b_dict_set_get", "b_pba_build", "b_create_node", "b_create_ref", "b_signal_emit", "b_signal_emit_idle", "b_signal_connect", "b_prop_get", "b_prop_set"];

struct BenchProperties { value: i64 = 0 }

var counter = 0;

export fn goose_project_register() -> bool {
    var ok = godot::define_class(BENCH, "GooseBench", "Control", 0) &&
        godot::define_properties(BENCH, BenchProperties { .. }) &&
        godot::define_signal(BENCH, "pinged", godot::TYPE_NIL) &&
        godot::define_signal(BENCH, "idle", godot::TYPE_NIL) &&
        godot::define_method(BENCH, PING, "ping", godot::TYPE_INT, godot::TYPE_INT, false) &&
        godot::define_method(BENCH, SUM3, "sum3", [godot::TYPE_FLOAT, godot::TYPE_FLOAT, godot::TYPE_FLOAT],
            godot::TYPE_FLOAT, false) &&
        godot::define_method(BENCH, ECHO_VEC2, "echo_vec2", godot::TYPE_VECTOR2, godot::TYPE_VECTOR2, false) &&
        godot::define_method(BENCH, ECHO_STRING, "echo_string", godot::TYPE_STRING, godot::TYPE_STRING, false) &&
        godot::define_method(BENCH, ON_PINGED, "on_pinged", godot::TYPE_NIL, godot::TYPE_NIL, false);
    for name, index in NAMES {
        ok = ok && godot::define_method(BENCH, FIRST_BENCH + index, name, godot::TYPE_INT,
            godot::TYPE_INT, false);
    }
    return ok &&
        godot::define_class(TICK, "GooseTick", "Node2D", godot::PROCESS_MASK) &&
        godot::define_class(PHYS_TICK, "GoosePhysTick", "Node2D", godot::PHYSICS_PROCESS_MASK) &&
        godot::define_class(LIGHT, "GooseLight", "Node2D", 0) &&
        godot::define_class(REF, "GooseRef", "RefCounted", 0);
}

fn run(id: u64, which: i64, n: i64) -> i64 {
    var acc = 0;
    if which == 0 {
        for i in n { acc += godot::get_position(godot::Control { id }).x as i64; }
    } else if which == 1 {
        for i in n { godot::set_position(godot::Control { id }, godot::Vector2 { i, i }); }
        acc = n;
    } else if which == 2 {
        for i in n { godot::set_anchor_and_offset(godot::Control { id }, i & 3, 0.5, 1.0, false); }
        acc = n;
    } else if which == 3 {
        for i in n { if godot::is_action_pressed("ui_accept") { acc++; } }
    } else if which == 4 {
        for i in n { acc += godot::as_int(godot::box(i)); }
    } else if which == 5 {
        for i in n { acc += godot::as_float(godot::box(i as f64)) as i64; }
    } else if which == 6 {
        for i in n { if godot::as_bool(godot::box((i & 1) == 1)) { acc++; } }
    } else if which == 7 {
        for i in n { acc += godot::as_vector2(godot::box(godot::Vector2 { i, i })).x as i64; }
    } else if which == 8 {
        for i in n {
            acc += godot::as_vector3(godot::box(godot::Vector3 { i, i, i })).x as i64;
        }
    } else if which == 9 {
        for i in n { acc += godot::utf8(godot::box("hello world")).len; }
    } else if which == 10 {
        for i in n { acc += godot::utf8(godot::string_name("hello_world")).len; }
    } else if which == 11 {
        for i in n {
            let a = godot::array();
            godot::call(a, "append", [godot::box(i)]);
            godot::call(a, "append", [godot::box(i)]);
            godot::call(a, "append", [godot::box(i)]);
            acc += godot::as_int(godot::call(a, "size", [])) + godot::as_int(godot::at(a, 0));
        }
    } else if which == 12 {
        for i in n {
            let d = godot::dictionary();
            godot::set(d, godot::box("a"), godot::box(i));
            godot::set(d, godot::box("b"), godot::box(i));
            acc += godot::as_int(godot::get(d, godot::box("a")));
        }
    } else if which == 13 {
        for i in n {
            let p = godot::packed_bytes();
            for j in 16 { godot::call(p, "append", [godot::box(j)]); }
            acc += godot::as_int(godot::call(p, "size", [])) + godot::as_int(godot::at(p, 3));
        }
    } else if which == 14 || which == 15 {
        return -1;
    } else if which == 16 {
        for i in n { godot::emit_signal(id, "pinged"); }
        acc = counter;
    } else if which == 17 {
        for i in n { godot::emit_signal(id, "idle"); }
        acc = n;
    } else if which == 18 {
        for i in n {
            let listener = godot::callable(id, "on_pinged");
            godot::connect_signal(id, "idle", listener);
            godot::disconnect_signal(id, "idle", listener);
        }
        acc = n;
    } else if which == 19 {
        for i in n { acc += godot::as_vector2(godot::get_property(id, "position")).x as i64; }
    } else if which == 20 {
        for i in n { godot::set_property(id, "position", godot::box(godot::Vector2 { i, i })); }
        acc = n;
    }
    return acc;
}

export fn goose_project_event(class_id: i64, id: u64, event: i64, delta: f64, method: i64) {
    if class_id != BENCH || event != godot::METHOD { return; }
    if method == PING {
        godot::return_int(godot::argument_int() + 1);
    } else if method == SUM3 {
        godot::return_float(godot::argument_float(0) + godot::argument_float(1) + godot::argument_float(2));
    } else if method == ECHO_VEC2 {
        godot::return_vector2(godot::argument_vector2());
    } else if method == ECHO_STRING {
        godot::return_value(godot::box(godot::utf8(godot::argument())));
    } else if method == ON_PINGED {
        counter++;
    } else if method >= FIRST_BENCH {
        godot::return_int(run(id, method - FIRST_BENCH, godot::argument_int()));
    }
}
