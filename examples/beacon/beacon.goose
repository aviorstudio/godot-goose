import godot from "../..";
import std;

let start = godot::Vector2 { 78.0, 155.0 };
let exit = godot::Vector2 { 721.0, 452.0 };
let stations = [
    godot::Vector2 { 115.0, 403.0 },
    godot::Vector2 { 390.0, 164.0 },
    godot::Vector2 { 722.0, 172.0 },
];
let grid = godot::Color { 0.095, 0.14, 0.18, 1.0 };
let dark = godot::Color { 0.10, 0.20, 0.26, 1.0 };
let cyan = godot::Color { 0.39, 0.87, 0.94, 1.0 };
let amber = godot::Color { 0.98, 0.65, 0.30, 1.0 };
let red = godot::Color { 0.94, 0.38, 0.47, 1.0 };

var player = godot::CharacterBody2D { 0 };
var status = godot::Label { 0 };
var checkpoint = godot::Vector2 { 78.0, 155.0 };
var powered = 0;
var count = 0;
var phase: f32 = 0.0;
var grace: f32 = 0.0;
var cleared = false;

export fn goose_project_register() -> bool {
    godot::define_class(1, "BeaconVault", "Node2D",
        godot::READY_MASK | godot::PHYSICS_PROCESS_MASK | godot::DRAW_MASK)
}

fn report(message: const u8[:]) {
    godot::set_text(status, str("BEACONS  ", count, " / 3     |     ", message));
}

fn nearby(from: godot::Vector2, to: godot::Vector2, radius: f32) -> bool {
    let x = from.x - to.x;
    let y = from.y - to.y;
    x * x + y * y <= radius * radius
}

fn teleport(point: godot::Vector2) {
    godot::set_position(godot::Node2D { player.id }, point);
    godot::set_velocity(player, godot::Vector2 { 0.0, 0.0 });
}

fn reset() {
    powered = 0;
    count = 0;
    phase = 0.0;
    grace = 0.0;
    cleared = false;
    checkpoint = start;
    teleport(start);
    report("Power the three beacons before opening the vault.");
}

fn patrol(index: i64) -> godot::Vector2 {
    let sweep = 1.0 - abs(phase - 1.0);
    if index == 0 { return godot::Vector2 { 319.0 + sweep * 148.0, 398.0 }; }
    return godot::Vector2 { 622.0, 338.0 + sweep * 115.0 };
}

fn activate(position: godot::Vector2) {
    for beacon, index in stations {
        if nearby(position, beacon, 42.0) {
            let mask = 1 << index;
            if (powered & mask) == 0 {
                powered |= mask;
                count++;
                checkpoint = beacon;
                report(if count == stations.len { "Vault powered. Head to the gate." } else { "Beacon powered. Checkpoint saved." });
            } else {
                report("This beacon is powered.");
            }
            return;
        }
    }
    if nearby(position, exit, 44.0) {
        cleared = count == stations.len;
        report(if cleared { "Vault open! Press R to explore again." } else { "The gate needs all three beacons." });
        return;
    }
    report("Move closer to a beacon or the gate.");
}

fn tick(dt: f32) {
    if godot::is_action_just_pressed("restart_game") {
        reset();
        return;
    }
    guard !cleared else { return; }
    phase += dt * 0.74;
    if phase >= 2.0 { phase -= 2.0; }
    grace = max(0.0, grace - dt);
    let direction = godot::get_vector("ui_left", "ui_right", "ui_up", "ui_down");
    godot::set_velocity(player, godot::Vector2 { direction.x * 208.0, direction.y * 208.0 });
    godot::move_and_slide(player);

    let position = godot::get_position(godot::Node2D { player.id });
    if grace == 0.0 && (nearby(position, patrol(0), 22.0) || nearby(position, patrol(1), 22.0)) {
        teleport(checkpoint);
        grace = 0.9;
        report("Patrol contact. Returned to your checkpoint.");
        return;
    }
    if godot::is_action_just_pressed("ui_accept") { activate(position); }
}

fn draw(canvas: godot::CanvasItem) {
    for index in 12 {
        let x: f32 = 30 + index * 64;
        godot::draw_line(canvas, godot::Vector2 { x, 101.0 }, godot::Vector2 { x, 497.0 }, grid, 1.0);
    }
    for index in 7 {
        let y: f32 = 101 + index * 64;
        godot::draw_line(canvas, godot::Vector2 { 24.0, y }, godot::Vector2 { 776.0, y }, grid, 1.0);
    }
    for beacon, index in stations {
        let color = if (powered & (1 << index)) != 0 { cyan } else { amber };
        godot::draw_circle(canvas, beacon, 30.0, dark, true);
        godot::draw_circle(canvas, beacon, 26.0, color, false, 2.0, true);
        godot::draw_circle(canvas, beacon, 8.0, color, true, -1.0, true);
    }
    for index in 2 {
        let center = patrol(index);
        godot::draw_circle(canvas, center, 22.0, red, false, 1.0, true);
        godot::draw_circle(canvas, center, 10.0, red, true, -1.0, true);
    }
    let gate = if count == stations.len { cyan } else { amber };
    godot::draw_circle(canvas, exit, 30.0, gate, false, 3.0, true);
    godot::draw_line(canvas, godot::Vector2 { exit.x - 16.0, exit.y }, godot::Vector2 { exit.x + 16.0, exit.y }, gate, 5.0);
}

export fn goose_project_event(class_id: i64, id: u64, event: i64, delta: f64, method: i64) {
    let canvas = godot::CanvasItem { id };
    if event == godot::READY {
        player = godot::CharacterBody2D { godot::get_node(godot::Node { id }, "Player").id };
        status = godot::Label { godot::get_node(godot::Node { id }, "HUD/Status").id };
        reset();
        godot::queue_redraw(canvas);
    } else if event == godot::PHYSICS_PROCESS {
        tick(delta as f32);
        godot::queue_redraw(canvas);
    } else if event == godot::DRAW {
        draw(canvas);
    }
}
