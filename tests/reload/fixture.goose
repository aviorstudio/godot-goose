import godot from "../..";
import godot.project;

export fn goose_project_register() -> bool {
    godot::define_class(1, "ReloadFixture", "Resource", 0) &&
        godot::define_int_property(1, "saved_value", 1, 0, "") &&
        godot::define_int_property(1, "revision", 1, 0, "")
}

export fn goose_project_event(class_id: i64, owner: u64, event: i64, delta: f64, method: i64) {}
