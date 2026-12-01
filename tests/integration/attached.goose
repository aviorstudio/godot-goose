namespace attached;

import godot.node2d;

fn advance(owner: u64, delta: f64) {
    godot::translate(godot::Node2D { owner }, (60.0 * delta) as f32, 0.0);
}
