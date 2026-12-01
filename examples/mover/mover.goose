import godot from "../..";
import godot.node2d;

struct MoverState {
    received_steps: i64,
    advanced:       bool,
}

extern fn goose_mover_emit_advanced(id: u64);

export fn goose_mover_process(state: MoverState&, id: u64, speed: f64, delta: f64, pending_steps: i64) -> i64 {
    state.received_steps += pending_steps;
    if godot::translate(godot::Node2D { id }, (speed * delta) as f32, 0.0) && !state.advanced {
        state.advanced = true;
        goose_mover_emit_advanced(id);
    }
    state.received_steps
}

export fn goose_mover_can_move(id: u64) -> bool {
    godot::is_valid(godot::Node2D { id })
}
