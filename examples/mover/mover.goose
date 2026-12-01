import godot from "../..";
import godot.engine;
import godot.node2d;
import godot.project;
import godot.values;

let MOVER = 1;
let ADVANCED = 0;
let RECEIVED = 1;
let CAN_MOVE = 2;

struct Mover {
    id:       u64,
    advanced: bool,
    received: i64,
}

var movers: Mover[>..<] = [];

export fn goose_project_register() -> bool {
    godot::define_class(MOVER, "GooseMover", "Node2D",
        godot::READY_MASK | godot::PROCESS_MASK | godot::EXIT_TREE_MASK) &&
        godot::define_float_property(MOVER, "speed", 48.0, 0, "") &&
        godot::define_signal(MOVER, "advanced", godot::TYPE_NIL) &&
        godot::define_method(MOVER, ADVANCED, "on_advanced", godot::TYPE_NIL, godot::TYPE_NIL, true) &&
        godot::define_method(MOVER, RECEIVED, "get_received_steps", godot::TYPE_NIL, godot::TYPE_INT, false) &&
        godot::define_method(MOVER, CAN_MOVE, "can_move_node", godot::TYPE_INT, godot::TYPE_BOOL, false)
}

fn mover_index(id: u64) -> i64 {
    for mover, index in movers {
        if mover.id == id { return index; }
    }
    return -1;
}

export fn goose_project_event(class_id: i64, id: u64, event: i64, delta: f64, method: i64) {
    if event == godot::READY {
        movers.push(Mover { id: id, advanced: false, received: 0 });
        return;
    }
    let index = mover_index(id);
    guard index >= 0 else { return; }
    if event == godot::EXIT_TREE {
        movers[index] = movers[movers.len - 1];
        movers.pop();
    } else if event == godot::PROCESS {
        let speed = godot::as_float(godot::get_property(id, "speed"));
        if godot::translate(godot::Node2D { id }, (speed * delta) as f32, 0.0) && !movers[index].advanced {
            movers[index].advanced = true;
            godot::emit_signal(id, "advanced");
        }
    } else if event == godot::METHOD {
        if method == ADVANCED {
            movers[index].received++;
        } else if method == RECEIVED {
            godot::return_int(movers[index].received);
        } else if method == CAN_MOVE {
            let node_id = godot::argument_int() as! u64;
            godot::return_bool(godot::is_valid(godot::Node2D { node_id }));
        }
    }
}
