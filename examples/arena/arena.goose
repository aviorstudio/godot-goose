import godot from "../..";
import godot.project;
import godot.node2d;
import godot.values;
import godot.engine;
import std;
import .projectile;

let ARENA = 1;
let PROJECTILE = 2;
let SETTINGS = 3;
let TIMEOUT = 0;
let ACKNOWLEDGE = 1;

struct Spawner {
    id:         u64,
    scene:      godot::PackedScene,
    projectile: godot::Node,
    lifetime:   f64,
    pressed:    bool,
    launched:   i64,
}

var spawners: Spawner[>..<] = [];

export fn goose_project_register() -> bool {
    godot::define_class(ARENA, "ArenaSpawner", "Node2D",
        godot::READY_MASK | godot::PHYSICS_PROCESS_MASK | godot::EXIT_TREE_MASK) &&
        godot::define_script(PROJECTILE, "res://projectile.goose", "Node2D", embed_file("projectile.goose"),
            godot::PROCESS_MASK) &&
        godot::define_class(SETTINGS, "ArenaLaunchSettings", "Resource", 0) &&
        godot::define_property_group(SETTINGS, "Launch", "launch_") &&
        godot::define_int_property(SETTINGS, "launch_lifetime_ms", 350, 1, "50,5000,10") &&
        godot::define_int_property(SETTINGS, "launch_mode", 0, 2, "Standard,Burst") &&
        godot::define_string_property(SETTINGS, "launch_label", "Goose Arena") &&
        godot::define_resource_property(SETTINGS, "launch_projectile", "PackedScene") &&
        godot::define_resource_property(ARENA, "settings", "ArenaLaunchSettings") &&
        godot::define_signal(ARENA, "launched", godot::TYPE_INT) &&
        godot::define_method(ARENA, TIMEOUT, "on_timeout", godot::TYPE_NIL, godot::TYPE_NIL, true) &&
        godot::define_method(ARENA, ACKNOWLEDGE, "on_launched", godot::TYPE_INT, godot::TYPE_NIL, true)
}

fn find_spawner(id: u64) -> i64 {
    for spawner, index in spawners {
        if spawner.id == id { return index; }
    }
    return -1;
}

fn start_spawner(id: u64) {
    let configured = godot::get_property(id, "settings");
    let settings = if godot::object_id(configured) != 0 { configured } else {
        godot::load_resource("res://launch_settings.tres", "Resource")
    };
    let settings_id = godot::object_id(settings);
    let scene = godot::get_property(settings_id, "launch_projectile");
    if godot::object_id(scene) != 0 && godot::retain(scene) {
        let lifetime = godot::as_int(godot::get_property(settings_id, "launch_lifetime_ms")) as f64 / 1000.0;
        let timer = godot::get_node(godot::Node { id }, "ShotTimer");
        godot::connect_signal(timer.id, "timeout", godot::callable(id, "on_timeout"));
        spawners.push(Spawner { id: id, scene: godot::PackedScene { scene }, lifetime: lifetime, .. });
    }
}

fn launch(spawner: Spawner&) {
    let pressed = godot::is_action_pressed("launch_projectile");
    let should_launch = pressed && !spawner.pressed && spawner.projectile.id == 0;
    spawner.pressed = pressed;
    guard should_launch else { return; }
    let owner = godot::Node { spawner.id };
    let timer_node = godot::get_node(owner, "ShotTimer");
    guard timer_node.id != 0 else { return; }
    let shot = godot::instantiate(spawner.scene);
    guard shot.id != 0 else { return; }
    guard godot::add_child(owner, shot) else {
        godot::queue_free(shot);
        return;
    }
    spawner.projectile = shot;
    spawner.launched++;
    godot::start(godot::Timer { timer_node.id }, spawner.lifetime);
    godot::emit_signal(spawner.id, "launched", godot::box(spawner.launched));
}

export fn goose_project_event(class_id: i64, id: u64, event: i64, delta: f64, method: i64) {
    if class_id == PROJECTILE {
        if event == godot::PROCESS {
            arena_projectile::move(id, delta);
        }
        return;
    }
    if event == godot::READY {
        start_spawner(id);
        return;
    }
    let index = find_spawner(id);
    guard index >= 0 else { return; }
    if event == godot::EXIT_TREE {
        godot::release(spawners[index].scene.value);
        spawners[index] = spawners[spawners.len - 1];
        spawners.pop();
    } else if event == godot::PHYSICS_PROCESS {
        launch(spawners[index]);
    } else if event == godot::METHOD {
        if method == TIMEOUT {
            godot::queue_free(spawners[index].projectile);
            spawners[index].projectile = godot::Node { 0 };
        } else if method == ACKNOWLEDGE {
            let label = godot::get_node(godot::Node { id }, "../Instructions");
            let text = str("Goose Arena · Space to launch · Shots: ", godot::argument_int());
            godot::set_property(label.id, "text", godot::box(text));
        }
    }
}
