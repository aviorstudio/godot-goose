namespace godot;

import godot;

extern fn goose_godot_node2d_is_valid(id: u64) -> bool;
extern fn goose_godot_node2d_translate(id: u64, x: f32, y: f32) -> bool;

fn is_valid(node: Node2D) -> bool {
    goose_godot_node2d_is_valid(node.id)
}

fn translate(node: Node2D, x: f32, y: f32) -> bool {
    goose_godot_node2d_translate(node.id, x, y)
}
