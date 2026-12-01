import godot from "../..";
import std;

let top: f32 = 112.0;
let bottom: f32 = 411.0;
let left: f32 = 52.0;
let right: f32 = 708.0;
let half_paddle: f32 = 35.0;
let radius: f32 = 8.0;
let board = godot::Color { 0.13, 0.21, 0.30, 1.0 };
let mint = godot::Color { 0.39, 0.91, 0.76, 1.0 };
let gold = godot::Color { 1.0, 0.70, 0.35, 1.0 };
let white = godot::Color { 0.92, 0.97, 1.0, 1.0 };

var player: f32 = 260.0;
var rival: f32 = 260.0;
var ball = godot::Vector2 { 380.0, 260.0 };
var velocity = godot::Vector2 { 0.0, 0.0 };
var player_score = 0;
var rival_score = 0;
var rally = 0;
var serving = true;
var status = godot::Label { 0 };

export fn goose_project_register() -> bool {
    godot::define_class(1, "VectorRally", "Node2D",
        godot::READY_MASK | godot::PHYSICS_PROCESS_MASK | godot::DRAW_MASK)
}

fn report(message: const u8[:]) {
    godot::set_text(status, str("YOU  ", player_score, "    CPU  ", rival_score, "     |     ", message));
}

fn reset_ball() {
    serving = true;
    ball = godot::Vector2 { 380.0, 260.0 };
    velocity = godot::Vector2 { 0.0, 0.0 };
    rally = 0;
}

fn score(player_point: bool) {
    if player_point { player_score++; } else { rival_score++; }
    reset_ball();
    if player_score == 7 {
        report("You win! Press R for a rematch.");
    } else if rival_score == 7 {
        report("CPU wins. Press R for a rematch.");
    } else {
        report("Press Space to serve.");
    }
}

fn tick(dt: f32) {
    if godot::is_action_just_pressed("restart_game") {
        player_score = 0;
        rival_score = 0;
        player = 260.0;
        rival = 260.0;
        reset_ball();
        report("Press Space to serve.");
        return;
    }
    var direction: f32 = 0.0;
    if godot::is_action_pressed("ui_up") { direction -= 1.0; }
    if godot::is_action_pressed("ui_down") { direction += 1.0; }
    player = clamp(player + direction * 360.0 * dt, top + half_paddle, bottom - half_paddle);
    let target: f32 = if velocity.x > 0.0 { ball.y } else { 260.0 };
    rival += clamp(target - rival, -255.0 * dt, 255.0 * dt);
    rival = clamp(rival, top + half_paddle, bottom - half_paddle);

    if serving {
        if player_score < 7 && rival_score < 7 && godot::is_action_just_pressed("ui_accept") {
            serving = false;
            let lift: f32 = if (player_score + rival_score) % 2 == 0 { -126.0 } else { 126.0 };
            velocity = godot::Vector2 { -310.0, lift };
            report("Hit near the paddle edge to steer.");
        }
        return;
    }

    let previous_x = ball.x;
    ball.x += velocity.x * dt;
    ball.y += velocity.y * dt;

    if ball.y - radius <= top || ball.y + radius >= bottom {
        ball.y = clamp(ball.y, top + radius, bottom - radius);
        velocity.y = -velocity.y;
    }

    let left_hit = velocity.x < 0.0 && previous_x >= left + radius &&
        ball.x <= left + radius && abs(ball.y - player) <= half_paddle + radius;
    let right_hit = velocity.x > 0.0 && previous_x <= right - radius &&
        ball.x >= right - radius && abs(ball.y - rival) <= half_paddle + radius;
    if left_hit || right_hit {
        let middle = if left_hit { player } else { rival };
        let height = clamp((ball.y - middle) / half_paddle, -1.0, 1.0);
        let speed = min(abs(velocity.x) + 32.0, 575.0);
        ball.x = if left_hit { left + radius } else { right - radius };
        velocity.x = if left_hit { speed } else { -speed };
        let lift: f32 = if height < 0.0 { -42.0 } else { 42.0 };
        velocity.y = height * 320.0 + lift;
        rally++;
        report(str("Rally  ", rally));
    }

    if ball.x < -radius { score(false); }
    if ball.x > 760.0 + radius { score(true); }
}

fn draw(canvas: godot::CanvasItem) {
    godot::draw_line(canvas, godot::Vector2 { 24.0, top }, godot::Vector2 { 736.0, top }, board, 2.0);
    godot::draw_line(canvas, godot::Vector2 { 24.0, bottom }, godot::Vector2 { 736.0, bottom }, board, 2.0);
    for marker in 13 {
        let y = top + 8.0 + marker * 22.0;
        godot::draw_line(canvas, godot::Vector2 { 380.0, y }, godot::Vector2 { 380.0, y + 10.0 }, board, 2.0);
    }
    godot::draw_line(canvas, godot::Vector2 { left - 6.0, player - half_paddle },
        godot::Vector2 { left - 6.0, player + half_paddle }, mint, 12.0);
    godot::draw_line(canvas, godot::Vector2 { right + 6.0, rival - half_paddle },
        godot::Vector2 { right + 6.0, rival + half_paddle }, gold, 12.0);
    godot::draw_circle(canvas, ball, radius, white, true, -1.0, true);
}

export fn goose_project_event(class_id: i64, id: u64, event: i64, delta: f64, method: i64) {
    let canvas = godot::CanvasItem { id };
    if event == godot::READY {
        status = godot::Label { godot::get_node(godot::Node { id }, "HUD/Status").id };
        report("Press Space to serve.");
        godot::queue_redraw(canvas);
    } else if event == godot::PHYSICS_PROCESS {
        tick(delta as f32);
        godot::queue_redraw(canvas);
    } else if event == godot::DRAW {
        draw(canvas);
    }
}
