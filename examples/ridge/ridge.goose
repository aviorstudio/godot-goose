import godot from "../..";
import std;

let start = godot::Vector2 { 94.0, 360.0 };
let exit = godot::Vector2 { 1695.0, 368.0 };
let lanterns = [
    godot::Vector2 { 316.0, 316.0 },
    godot::Vector2 { 608.0, 318.0 },
    godot::Vector2 { 1025.0, 304.0 },
];
let star = godot::Color { 0.45, 0.56, 0.69, 1.0 };
let gold = godot::Color { 1.0, 0.72, 0.38, 1.0 };
let glow = godot::Color { 0.55, 0.31, 0.16, 1.0 };
let mint = godot::Color { 0.38, 0.87, 0.68, 1.0 };

var player = godot::CharacterBody2D { 0 };
var status = godot::Label { 0 };
var checkpoint = godot::Vector2 { 94.0, 360.0 };
var gathered = 0;
var lights = 0;
var deaths = 0;
var cleared = false;
var at_gate = false;

export fn goose_project_register() -> bool {
    godot::define_class(1, "LanternRidge", "Node2D",
        godot::READY_MASK | godot::PHYSICS_PROCESS_MASK | godot::DRAW_MASK)
}

fn report(message: const u8[:]) {
    godot::set_text(status, str("LANTERNS  ", lights, " / 3     FALLS  ", deaths, "     |     ", message));
}

fn teleport(point: godot::Vector2) {
    godot::set_position(godot::Node2D { player.id }, point);
    godot::set_velocity(player, godot::Vector2 { 0.0, 0.0 });
    let camera = godot::get_node(godot::Node { player.id }, "Camera2D");
    godot::reset_smoothing(godot::Camera2D { camera.id });
}

fn reset() {
    gathered = 0;
    lights = 0;
    deaths = 0;
    checkpoint = start;
    cleared = false;
    at_gate = false;
    teleport(start);
    report("Relight the trail to open the gate.");
}

fn tick(dt: f32) {
    if godot::is_action_just_pressed("restart_game") {
        reset();
        return;
    }
    guard !cleared else { return; }
    var direction: f32 = 0.0;
    if godot::is_action_pressed("ui_left") { direction -= 1.0; }
    if godot::is_action_pressed("ui_right") { direction += 1.0; }
    var velocity = godot::get_velocity(player);
    let grounded = godot::is_on_floor(player);
    let target = direction * 255.0;
    let acceleration: f32 = if grounded { 1750.0 } else { 1000.0 };
    velocity.x += clamp(target - velocity.x, -acceleration * dt, acceleration * dt);
    velocity.y = min(velocity.y + 1100.0 * dt, 690.0);
    if grounded && godot::is_action_just_pressed("ui_accept") { velocity.y = -432.0; }
    godot::set_velocity(player, velocity);
    godot::move_and_slide(player);

    let position = godot::get_position(godot::Node2D { player.id });
    if position.y > 580.0 {
        deaths++;
        at_gate = false;
        teleport(checkpoint);
        report("Returned to the latest lantern.");
        return;
    }
    for lantern, index in lanterns {
        let mask = 1 << index;
        if (gathered & mask) == 0 && abs(position.x - lantern.x) < 30.0 && abs(position.y - lantern.y) < 33.0 {
            gathered |= mask;
            lights++;
            checkpoint = godot::Vector2 { lantern.x, lantern.y - 7.0 };
            report(if lights == lanterns.len { "All lanterns lit. Find the gate." } else { "Lantern lit. Checkpoint saved." });
        }
    }
    let near_gate = abs(position.x - exit.x) < 30.0 && abs(position.y - exit.y) < 58.0;
    if near_gate && !at_gate {
        cleared = lights == lanterns.len;
        report(if cleared { "Trail open! Press R to run again." } else { "Light all three lanterns first." });
    }
    at_gate = near_gate;
}

fn draw(canvas: godot::CanvasItem) {
    for index in 72 {
        let x: f32 = (index * 197 + 31) % 1810;
        let y: f32 = 100 + (index * 37 + 13) % 162;
        godot::draw_circle(canvas, godot::Vector2 { x, y }, 1.45, star);
    }
    for lantern, index in lanterns {
        let lit = (gathered & (1 << index)) != 0;
        godot::draw_circle(canvas, lantern, 21.0, if lit { mint } else { glow }, false, 2.0, true);
        godot::draw_circle(canvas, lantern, 8.0, if lit { mint } else { gold }, true, -1.0, true);
    }
    let gate = if lights == lanterns.len { mint } else { gold };
    godot::draw_line(canvas, godot::Vector2 { exit.x - 20.0, 410.0 },
        godot::Vector2 { exit.x - 20.0, 336.0 }, gate, 5.0);
    godot::draw_line(canvas, godot::Vector2 { exit.x + 20.0, 410.0 },
        godot::Vector2 { exit.x + 20.0, 336.0 }, gate, 5.0);
    godot::draw_line(canvas, godot::Vector2 { exit.x - 22.0, 336.0 },
        godot::Vector2 { exit.x + 22.0, 336.0 }, gate, 5.0);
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
