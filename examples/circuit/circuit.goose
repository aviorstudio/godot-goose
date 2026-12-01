import godot from "../..";
import std;

let columns = 8;
let rows = 14;
let cell: f32 = 28.0;
let origin = godot::Vector2 { 90.0, 115.0 };
let panel = godot::Color { 0.045, 0.052, 0.10, 1.0 };
let grid = godot::Color { 0.13, 0.15, 0.25, 1.0 };
let palette = [
    godot::Color { 0.36, 0.85, 0.99, 1.0 },
    godot::Color { 0.99, 0.59, 0.32, 1.0 },
    godot::Color { 0.64, 0.95, 0.60, 1.0 },
    godot::Color { 0.84, 0.61, 0.98, 1.0 },
];
let sequence = [0, 2, 1, 3, 1, 0, 3, 2];

struct Cell { x: i64, y: i64 }

var board: i64[>..] = [];
var kind = 0;
var next = 0;
var held = -1;
var hold_used = false;
var turn = 0;
var position = Cell { 4, 0 };
var cleared = 0;
var points = 0;
var finished = false;
var fall_timer: f32 = 0.0;
var shift_timer: f32 = 0.0;
var last_shift = 0;
var status = godot::Label { 0 };

export fn goose_project_register() -> bool {
    godot::define_class(1, "CircuitDrop", "Node2D",
        godot::READY_MASK | godot::PHYSICS_PROCESS_MASK | godot::DRAW_MASK)
}

fn count(shape: i64) -> i64 {
    if shape == 2 { return 4; }
    if shape == 3 { return 5; }
    return 3;
}

fn offset(shape: i64, index: i64, rotation: i64) -> Cell {
    var point = Cell { index - 1, 0 };
    if shape == 1 {
        point = if index == 0 { Cell { 0, -1 } } else { Cell { index - 1, 0 } };
    } else if shape == 2 {
        return Cell { index % 2, index / 2 };
    } else if shape == 3 {
        let cross = [Cell { 0, 0 }, Cell { -1, 0 }, Cell { 1, 0 }, Cell { 0, -1 }, Cell { 0, 1 }];
        return cross[index];
    }
    for i in rotation {
        point = Cell { -point.y, point.x };
    }
    return point;
}

fn fits(shape: i64, rotation: i64, target: Cell) -> bool {
    for index in count(shape) {
        let relative = offset(shape, index, rotation);
        let x = target.x + relative.x;
        let y = target.y + relative.y;
        if x < 0 || x >= columns || y >= rows { return false; }
        if y >= 0 && board[y * columns + x] != 0 { return false; }
    }
    return true;
}

fn landing() -> i64 {
    var y = position.y;
    while fits(kind, turn, Cell { position.x, y + 1 }) {
        y++;
    }
    return y;
}

fn report(message: const u8[:]) {
    godot::set_text(status, str("POINTS  ", points, "     ROWS  ", cleared, " / 8     |     ", message));
}

fn start_piece(shape: i64) {
    kind = shape;
    position = Cell { 3, 0 };
    turn = 0;
    fall_timer = 0.45;
    finished = !fits(kind, turn, position);
    if finished { report("Board full. Press R to retry."); }
}

fn spawn() {
    start_piece(sequence[next % sequence.len]);
    next++;
    hold_used = false;
}

fn hold_piece() {
    guard !hold_used else { return; }
    let previous = held;
    held = kind;
    if previous < 0 { spawn(); } else { start_piece(previous); }
    hold_used = true;
    if !finished { report("Piece held. Drop a piece to swap again."); }
}

fn reset() {
    board.clear();
    board.resize(rows * columns, 0);
    cleared = 0;
    points = 0;
    next = 0;
    held = -1;
    last_shift = 0;
    shift_timer = 0.0;
    spawn();
    report("Complete circuits across each row.");
}

fn clear_rows() -> i64 {
    var destination = rows - 1;
    for index in rows {
        let y = rows - 1 - index;
        var full = true;
        for x in columns {
            if board[y * columns + x] == 0 { full = false; }
        }
        if !full {
            for x in columns { board[destination * columns + x] = board[y * columns + x]; }
            destination--;
        }
    }
    for y in destination + 1 {
        for x in columns { board[y * columns + x] = 0; }
    }
    return destination + 1;
}

fn place() {
    for index in count(kind) {
        if position.y + offset(kind, index, turn).y < 0 {
            finished = true;
            report("Board full. Press R to retry.");
            return;
        }
    }
    for index in count(kind) {
        let relative = offset(kind, index, turn);
        board[(position.y + relative.y) * columns + position.x + relative.x] = kind + 1;
    }
    let complete = clear_rows();
    cleared += complete;
    points += 10 + complete * complete * 100;
    if cleared >= 8 {
        finished = true;
        report("Circuit complete! Press R for a new board.");
    } else {
        report(if complete > 0 { "Circuit charged." } else { "Complete circuits across each row." });
        spawn();
    }
}

fn tick(dt: f32) {
    if godot::is_action_just_pressed("restart_game") {
        reset();
        return;
    }
    guard !finished else { return; }
    if godot::is_action_just_pressed("hold_piece") {
        hold_piece();
        return;
    }
    var direction = 0;
    if godot::is_action_pressed("ui_left") { direction--; }
    if godot::is_action_pressed("ui_right") { direction++; }
    shift_timer -= dt;
    if direction != 0 && (direction != last_shift || shift_timer <= 0.0) {
        let target = Cell { position.x + direction, position.y };
        if fits(kind, turn, target) { position = target; }
        shift_timer = if direction == last_shift { 0.093 } else { 0.16 };
    }
    last_shift = direction;

    if godot::is_action_just_pressed("ui_up") {
        let rotated = (turn + 1) % 4;
        for shift in [0, -1, 1] {
            let target = Cell { position.x + shift, position.y };
            if fits(kind, rotated, target) {
                position = target;
                turn = rotated;
                break;
            }
        }
    }
    if godot::is_action_just_pressed("ui_accept") {
        position.y = landing();
        place();
        return;
    }
    fall_timer -= dt;
    let soft_drop = godot::is_action_pressed("ui_down");
    if fall_timer <= 0.0 || (soft_drop && fall_timer > 0.06) {
        let target = Cell { position.x, position.y + 1 };
        if !fits(kind, turn, target) {
            place();
            return;
        }
        position = target;
        fall_timer = if soft_drop { 0.06 } else { max(0.13, 0.53 - cleared as f32 * 0.045) };
    }
}

fn tile(canvas: godot::CanvasItem, anchor: godot::Vector2, x: i64, y: i64, color: godot::Color) {
    let px = anchor.x + x * cell;
    let py = anchor.y + (y + 0.5) * cell;
    godot::draw_line(canvas, godot::Vector2 { px + 2.0, py },
        godot::Vector2 { px + cell - 2.0, py }, color, cell - 4.0);
}

fn piece(canvas: godot::CanvasItem, shape: i64, rotation: i64, at: Cell,
    anchor: godot::Vector2, color: godot::Color) {
    for index in count(shape) {
        let relative = offset(shape, index, rotation);
        if at.y + relative.y >= 0 {
            tile(canvas, anchor, at.x + relative.x, at.y + relative.y, color);
        }
    }
}

fn draw(canvas: godot::CanvasItem) {
    let board_height = rows * cell;
    let mid_y = origin.y + board_height * 0.5;
    godot::draw_line(canvas, godot::Vector2 { origin.x - 2.0, mid_y },
        godot::Vector2 { origin.x + columns * cell + 2.0, mid_y }, panel, board_height + 4.0);
    for y in rows {
        for x in columns {
            let slot = board[y * columns + x];
            tile(canvas, origin, x, y, if slot == 0 { grid } else { palette[slot - 1] });
        }
    }
    if !finished {
        let color = palette[kind];
        let ghost = godot::Color { color.r * 0.35, color.g * 0.35, color.b * 0.35, 1.0 };
        piece(canvas, kind, turn, Cell { position.x, landing() }, origin, ghost);
        piece(canvas, kind, turn, position, origin, color);
        let upcoming = sequence[next % sequence.len];
        piece(canvas, upcoming, 0, Cell { 1, 1 }, godot::Vector2 { 421.0, 181.0 }, palette[upcoming]);
    }
    if held >= 0 {
        piece(canvas, held, 0, Cell { 1, 1 }, godot::Vector2 { 421.0, 317.0 }, palette[held]);
    }
}

export fn goose_project_event(class_id: i64, id: u64, event: i64, delta: f64, method: i64) {
    let canvas = godot::CanvasItem { id };
    if event == godot::READY {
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
