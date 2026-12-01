import godot from "../..";
import godot.node2d;
import godot.project;

let ARENA = 1;

export fn goose_project_register() -> bool {
    godot::define_class(ARENA, "ArenaSpawner", "Node2D", godot::PHYSICS_PROCESS_MASK) &&
        godot::define_int_property(ARENA, "pace", 48, 1, "0,240,1") &&
        godot::define_method(ARENA, 0, "configured_pace", 0, 2, false)
}

export fn goose_project_event(class_id: i64, id: u64, event: i64, delta: f64, method: i64) {
    if event == godot::PHYSICS_PROCESS {
        let pace = godot::get_int_property(id, "pace") as f64;
        godot::translate(godot::Node2D { id }, (pace * delta) as f32, 0.0);
    }
    if event == godot::METHOD {
        godot::return_int(godot::get_int_property(id, "pace"));
    }
}
