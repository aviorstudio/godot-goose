import godot from "../..";

let MOVER = 1;
let ADVANCED = 0;
let RECEIVED = 1;
let CAN_MOVE = 2;

struct Mover {
    advanced: bool = false,
    received: i64  = 0,
}

struct MoverProperties { speed: f64 = 48.0 }

var movers = godot::InstanceStates<Mover> { .. };

export fn goose_project_register() -> bool {
    godot::define_class(MOVER, "GooseMover", "Node2D",
        godot::ENTER_TREE_MASK | godot::PROCESS_MASK | godot::INSTANCE_FREED_MASK) &&
        godot::define_properties(MOVER, MoverProperties { .. }) &&
        godot::define_signal(MOVER, "advanced", godot::TYPE_NIL) &&
        godot::define_method(MOVER, ADVANCED, "on_advanced", godot::TYPE_NIL, godot::TYPE_NIL, true) &&
        godot::define_method(MOVER, RECEIVED, "get_received_steps", godot::TYPE_NIL, godot::TYPE_INT, false) &&
        godot::define_method(MOVER, CAN_MOVE, "can_move_node", godot::TYPE_INT, godot::TYPE_BOOL, false)
}

export fn goose_project_event(class_id: i64, id: u64, event: i64, delta: f64, method: i64) {
    if class_id != MOVER { return; }
    if event == godot::ENTER_TREE {
        godot::add_state(movers, id, Mover { .. });
        return;
    }
    if event == godot::INSTANCE_FREED {
        godot::remove_state(movers, id);
        return;
    }
    godot::with_state(movers, id) { state =>
        if event == godot::PROCESS {
            let speed = godot::as_float(godot::get_property(id, "speed"));
            if godot::translate(godot::Node2D { id }, (speed * delta) as f32, 0.0) && !state.advanced {
                state.advanced = true;
                godot::emit_signal(id, "advanced");
            }
        } else if event == godot::METHOD {
            if method == ADVANCED {
                state.received++;
            } else if method == RECEIVED {
                godot::return_int(state.received);
            } else if method == CAN_MOVE {
                let node_id = godot::argument_int() as! u64;
                godot::return_bool(godot::is_valid(godot::Node2D { node_id }));
            }
        }
    };
}
