namespace arena_projectile;

import godot.node2d;

fn move(id: u64, delta: f64) {
    godot::translate(godot::Node2D { id }, (240.0 * delta) as f32, 0.0);
}
