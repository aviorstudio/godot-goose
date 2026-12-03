namespace godot;

import .node2d;

fn as_label(node: Node) -> Label {
    return Label { if object_is(node.id, "Label") { node.id } else { 0 } };
}

fn as_timer(node: Node) -> Timer {
    return Timer { if object_is(node.id, "Timer") { node.id } else { 0 } };
}

fn as_packed_scene(value: Variant) -> PackedScene {
    return PackedScene { if object_is(object_id(value), "PackedScene") { value } else { Variant { 0 } } };
}

fn retain(scene: PackedScene) -> bool { return retain(scene.value); }
fn release(scene: PackedScene) { release(scene.value); }

fn connect_timeout(timer: Timer, listener: Variant) -> bool {
    return timer.id != 0 && connect_signal(timer.id, "timeout", listener);
}
