namespace godot;

import godot;
import values;
import engine;

extern fn object_is(id: u64, class_name: const u8[:]) -> bool = "goose_value_object_is";

fn is_valid(node: Node2D) -> bool {
    object_is(node.id, "Node2D")
}

fn translate(node: Node2D, x: f32, y: f32) -> bool {
    translate(node, Vector2 { x, y })
}
