import godot from "../..";
import .attached;

let PROBE = 1;
let SETTINGS = 2;
let ATTACHED = 3;
let INTEROP = 4;
let INSPECT = 1;
let FIRE = 2;
let ACCEPT = 3;
let COUNT = 4;
let LIVE = 5;
let ROUND_TRIP = 6;
let HOLD = 7;
let DROP = 8;
let SPAWN = 9;
let REMOVE = 10;
let TOTAL_EXITS = 11;
let CONNECT = 12;
let DISCONNECT = 13;
let TOTAL_DELIVERED = 14;
let CONFIGURE = 15;
let PUBLISH = 16;
let REPORT = 17;

struct Probe {
    owner:          u64,
    frames:         i64,
    physics_frames: i64,
    received:       i64,
    resource:       godot::Variant,
}

var probes = godot::InstanceStates<Probe> { .. };
var exits = 0;
var all_samples = 0;
var enters = 0;
var draws = 0;
var input_events = 0;
var unhandled_events = 0;
var attached_inputs = 0;
var deferred_sum = 0;

struct InteropProperties {
    enabled:   bool           = true,
    tint:      godot::Color   = godot::Color { 0.25, 0.5, 0.75, 1.0 },
    offset_3d: godot::Vector3 = godot::Vector3 { 2.0, 3.0, 4.0 },
}

fn register_interop() -> bool {
    godot::define_class(INTEROP, "InteropProbe", "Node2D",
        godot::ENTER_TREE_MASK | godot::DRAW_MASK | godot::INPUT_MASK | godot::UNHANDLED_INPUT_MASK) &&
        godot::define_properties(INTEROP, InteropProperties { .. }) &&
        godot::define_signal(INTEROP, "updated", [godot::TYPE_INT, godot::TYPE_STRING]) &&
        godot::define_method(INTEROP, CONFIGURE, "configure_nodes", [godot::TYPE_INT, godot::TYPE_STRING],
            godot::TYPE_BOOL, false) &&
        godot::define_method(INTEROP, PUBLISH, "publish", [godot::TYPE_INT, godot::TYPE_STRING], godot::TYPE_NIL, false) &&
        godot::define_method(INTEROP, ACCEPT, "accept_update", [godot::TYPE_INT, godot::TYPE_STRING], godot::TYPE_NIL, true) &&
        godot::define_method(INTEROP, REPORT, "read_events", godot::TYPE_NIL, godot::TYPE_VARIANT, false)
}

export fn goose_project_register() -> bool {
    register_interop() && godot::define_class(PROBE, "BindingProbe", "Node2D",
        godot::ENTER_TREE_MASK | godot::EXIT_TREE_MASK | godot::PROCESS_MASK | godot::PHYSICS_PROCESS_MASK |
        godot::INSTANCE_FREED_MASK) &&
        godot::define_class(SETTINGS, "BindingSettings", "Resource", 0) &&
        godot::define_script(ATTACHED, "res://attached.goose", "Node2D", embed_file("attached.goose"),
            godot::PROCESS_MASK | godot::INPUT_MASK) &&
        godot::define_property_group(SETTINGS, "Stored", "stored_") &&
        godot::define_int_property(SETTINGS, "stored_limit", 8, 1, "1,64,1") &&
        godot::define_int_property(SETTINGS, "stored_mode", 0, 2, "First,Second") &&
        godot::define_string_property(SETTINGS, "stored_label", "Untitled") &&
        godot::define_resource_property(SETTINGS, "stored_scene", "PackedScene") &&
        godot::define_float_property(PROBE, "gain", 2.0, 1, "0,64,0.5") &&
        godot::define_signal(PROBE, "sample", godot::TYPE_INT) &&
        godot::define_method(PROBE, INSPECT, "inspect_state", godot::TYPE_NIL, godot::TYPE_VARIANT, false) &&
        godot::define_method(PROBE, FIRE, "fire", godot::TYPE_INT, godot::TYPE_NIL, false) &&
        godot::define_method(PROBE, ACCEPT, "accept_sample", godot::TYPE_INT, godot::TYPE_NIL, true) &&
        godot::define_method(PROBE, COUNT, "sample_count", godot::TYPE_NIL, godot::TYPE_INT, false) &&
        godot::define_method(PROBE, LIVE, "node_is_live", godot::TYPE_INT, godot::TYPE_BOOL, false) &&
        godot::define_method(PROBE, ROUND_TRIP, "round_trip", godot::TYPE_VARIANT, godot::TYPE_VARIANT, false) &&
        godot::define_method(PROBE, HOLD, "hold_resource", godot::TYPE_VARIANT, godot::TYPE_NIL, false) &&
        godot::define_method(PROBE, DROP, "drop_resource", godot::TYPE_NIL, godot::TYPE_NIL, false) &&
        godot::define_method(PROBE, SPAWN, "spawn_fixture", godot::TYPE_NIL, godot::TYPE_INT, false) &&
        godot::define_method(PROBE, REMOVE, "release_fixture", godot::TYPE_INT, godot::TYPE_NIL, false) &&
        godot::define_method(PROBE, TOTAL_EXITS, "exit_count", godot::TYPE_NIL, godot::TYPE_INT, false) &&
        godot::define_method(PROBE, CONNECT, "bind_sample", godot::TYPE_INT, godot::TYPE_BOOL, false) &&
        godot::define_method(PROBE, DISCONNECT, "unbind_sample", godot::TYPE_INT, godot::TYPE_BOOL, false) &&
        godot::define_method(PROBE, TOTAL_DELIVERED, "all_samples", godot::TYPE_NIL, godot::TYPE_INT, false)
}

fn configure_nodes(owner: u64) -> bool {
    let node = godot::Node { owner };
    let label = godot::Label { godot::get_node(node, "Label").id };
    let body = godot::CharacterBody3D { godot::get_node(node, "Body").id };
    let model = godot::Node3D { body.id };
    let text = godot::utf8(godot::argument(1));
    let offset = godot::as_vector3(godot::get_property(owner, "offset_3d"));
    let speed = godot::argument_int() as f32;
    let tint = godot::as_color(godot::get_property(owner, "tint"));
    guard godot::set_text(label, text) && godot::set_position(model, offset) &&
        godot::set_velocity(body, godot::Vector3 { speed, 0.0, 0.0 }) &&
        godot::set_modulate(godot::CanvasItem { label.id }, tint) else { return false; }
    let position = godot::get_position(model);
    let velocity = godot::get_velocity(body);
    godot::get_text(label) == text && position.x == offset.x && velocity.x == speed && !godot::valid(godot::argument(2))
}

fn action_pressed() -> bool {
    let event = godot::InputEvent { godot::object_id(godot::argument()) };
    godot::is_action(event, "test_action") && godot::is_pressed(event)
}

fn interop_event(owner: u64, event: i64, method: i64) {
    if event == godot::ENTER_TREE { enters++; }
    if event == godot::DRAW { draws++; }
    if event == godot::INPUT && action_pressed() { input_events++; }
    if event == godot::UNHANDLED_INPUT && action_pressed() { unhandled_events++; }
    guard event == godot::METHOD else { return; }
    if method == CONFIGURE {
        godot::return_bool(configure_nodes(owner));
    } else if method == PUBLISH {
        godot::emit_signal(owner, "updated", [godot::argument(), godot::argument(1)]);
    } else if method == ACCEPT {
        let label = godot::utf8(godot::argument(1));
        if label == "signal payload" { deferred_sum += godot::argument_int(); }
    } else if method == REPORT {
        let report = godot::array();
        for value in [enters, draws, input_events, unhandled_events, attached_inputs, deferred_sum] {
            godot::call(report, "append", [godot::box(value)]);
        }
        godot::return_value(report);
    }
}

fn inspect(probe: const Probe&) -> godot::Variant {
    let report = godot::dictionary();
    godot::set(report, godot::box("frames"), godot::box(probe.frames));
    godot::set(report, godot::box("physics_frames"), godot::box(probe.physics_frames));
    godot::set(report, godot::box("received"), godot::box(probe.received));
    return report;
}

fn round_trip(value: godot::Variant) -> godot::Variant {
    guard godot::kind(value) == godot::TYPE_DICTIONARY else { return godot::Variant { 0 }; }
    let input = godot::get(value, godot::box("text"));
    guard godot::kind(input) == godot::TYPE_STRING else { return godot::Variant { 0 }; }

    let text = godot::utf8(input);
    let name = godot::string_name(text);
    let path = godot::node_path("雪/🪿");
    let list = godot::array();
    godot::call(list, "append", [godot::box(text)]);
    godot::call(list, "append", [godot::box(godot::Vector3 { 1.0, 2.0, 3.0 })]);
    godot::call(list, "append", [godot::box(godot::Color { 0.0, 0.5, 1.0, 1.0 })]);
    let bytes = godot::packed_bytes();
    godot::call(bytes, "resize", [godot::box(2)]);
    godot::set_at(bytes, 0, godot::box(17));
    godot::set_at(bytes, 1, godot::box(42));
    let report = godot::dictionary();
    godot::set(report, godot::box("text"), godot::at(list, 0));
    godot::set(report, godot::box("list"), list);
    godot::set(report, godot::box("bytes"), bytes);
    godot::set(report, godot::box("name"), name);
    godot::set(report, godot::box("name_text"), godot::box(godot::utf8(name)));
    godot::set(report, godot::box("path"), path);
    godot::set(report, godot::box("path_text"), godot::box(godot::utf8(path)));
    godot::set(report, godot::box("unsupported_text"), godot::box(godot::utf8(bytes)));
    return report;
}

fn spawn(owner: u64) -> i64 {
    let scene = godot::load_resource("res://child.tscn", "PackedScene");
    let child = godot::instantiate(godot::PackedScene { scene });
    guard child.id != 0 && godot::add_child(godot::Node { owner }, child) else { return 0; }
    godot::set_position(godot::Node2D { child.id }, godot::Vector2 { 33.0, 24.0 });
    let timer = godot::get_node(child, "Clock");
    godot::set_one_shot(godot::Timer { timer.id }, true);
    godot::start(godot::Timer { timer.id }, 0.2);
    return child.id as! i64;
}

fn handle_method(probe: Probe&, method: i64) {
    if method == INSPECT {
        godot::return_value(inspect(probe));
    } else if method == FIRE {
        godot::emit_signal(probe.owner, "sample", godot::box(godot::argument_int()));
    } else if method == ACCEPT {
        probe.received += godot::argument_int();
        all_samples += 1;
    } else if method == COUNT {
        godot::return_int(probe.received);
    } else if method == LIVE {
        godot::return_bool(godot::is_valid(godot::Node2D { godot::argument_int() as! u64 }));
    } else if method == ROUND_TRIP {
        godot::return_value(round_trip(godot::argument()));
    } else if method == HOLD {
        godot::release(probe.resource);
        probe.resource = godot::argument();
        godot::retain(probe.resource);
    } else if method == DROP {
        godot::release(probe.resource);
    } else if method == SPAWN {
        godot::return_int(spawn(probe.owner));
    } else if method == REMOVE {
        godot::queue_free(godot::Node { godot::argument_int() as! u64 });
    } else if method == TOTAL_EXITS {
        godot::return_int(exits);
    } else if method == CONNECT {
        let target = godot::argument_int() as! u64;
        let listener = godot::callable(target, "accept_sample");
        godot::return_bool(godot::connect_signal(probe.owner, "sample", listener));
    } else if method == DISCONNECT {
        let target = godot::argument_int() as! u64;
        let listener = godot::callable(target, "accept_sample");
        let connected = godot::is_connected(probe.owner, "sample", listener);
        godot::return_bool(connected && godot::disconnect_signal(probe.owner, "sample", listener));
    } else if method == TOTAL_DELIVERED {
        godot::return_int(all_samples);
    }
}

export fn goose_project_event(class_id: i64, owner: u64, event: i64, delta: f64, method: i64) {
    if class_id == ATTACHED {
        if event == godot::PROCESS {
            attached::advance(owner, delta);
        }
        if event == godot::INPUT && action_pressed() {
            attached_inputs++;
            let locals = godot::dictionary();
            godot::set(locals, godot::box("attached_inputs"), godot::box(attached_inputs));
            godot::debug_break("res://fixture.goose", 1, "goose_project_event", locals);
        }
        return;
    }
    if class_id == INTEROP {
        interop_event(owner, event, method);
        return;
    }
    if class_id != PROBE { return; }
    if event == godot::ENTER_TREE {
        godot::add_state(probes, owner, Probe { owner: owner, .. });
        return;
    }
    if event == godot::INSTANCE_FREED {
        godot::with_state(probes, owner) { probe => godot::release(probe.resource); };
        godot::remove_state(probes, owner);
        return;
    }
    godot::with_state(probes, owner) { probe =>
        if event == godot::EXIT_TREE {
            exits++;
        } else if event == godot::PROCESS {
            probe.frames++;
        } else if event == godot::PHYSICS_PROCESS {
            probe.physics_frames++;
            if godot::is_action_pressed("test_action") {
                let gain = godot::as_float(godot::get_property(owner, "gain"));
                godot::translate(godot::Node2D { owner }, gain as f32, 0.0);
            }
        } else if event == godot::METHOD {
            handle_method(probe, method);
        }
    };
}
