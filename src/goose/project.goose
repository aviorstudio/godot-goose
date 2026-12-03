namespace godot;

let READY = 0;
let PROCESS = 1;
let PHYSICS_PROCESS = 2;
let EXIT_TREE = 3;
let METHOD = 4;
let ENTER_TREE = 5;
let INPUT = 6;
let DRAW = 7;
let UNHANDLED_INPUT = 8;
let INSTANCE_FREED = 9;
let READY_MASK = 1;
let PROCESS_MASK = 2;
let PHYSICS_PROCESS_MASK = 4;
let EXIT_TREE_MASK = 8;
let ENTER_TREE_MASK = 32;
let INPUT_MASK = 64;
let DRAW_MASK = 128;
let UNHANDLED_INPUT_MASK = 256;
let INSTANCE_FREED_MASK = 512;

let TYPE_NIL:               u8 = 0;
let TYPE_BOOL:              u8 = 1;
let TYPE_INT:               u8 = 2;
let TYPE_FLOAT:             u8 = 3;
let TYPE_STRING:            u8 = 4;
let TYPE_VECTOR2:           u8 = 5;
let TYPE_VECTOR3:           u8 = 9;
let TYPE_COLOR:             u8 = 20;
let TYPE_OBJECT:            u8 = 24;
let TYPE_DICTIONARY:        u8 = 27;
let TYPE_ARRAY:             u8 = 28;
let TYPE_PACKED_BYTE_ARRAY: u8 = 29;
let TYPE_VARIANT:           u8 = 255;

extern fn define_class(class_id: i64, name: const u8[:], base: const u8[:], callbacks: i64) -> bool =
    "goose_host_define_class";
extern fn define_method(class_id: i64, method_id: i64, name: const u8[:], args: const u8[:], result: u8,
    deferred: bool) -> bool = "goose_host_define_method";
extern fn define_signal(class_id: i64, name: const u8[:], args: const u8[:]) -> bool =
    "goose_host_define_signal";

fn define_method(class_id: i64, method_id: i64, name: const u8[:], arg: u8, result: u8, deferred: bool) -> bool {
    if arg == TYPE_NIL { return define_method(class_id, method_id, name, [], result, deferred); }
    return define_method(class_id, method_id, name, [arg], result, deferred);
}

fn define_signal(class_id: i64, name: const u8[:], arg: u8) -> bool {
    if arg == TYPE_NIL { return define_signal(class_id, name, []); }
    return define_signal(class_id, name, [arg]);
}

extern fn define_resource_property(class_id: i64, name: const u8[:], resource_type: const u8[:]) -> bool =
    "goose_host_define_resource_property";
extern fn define_property_group(class_id: i64, name: const u8[:], prefix: const u8[:]) -> bool =
    "goose_host_define_property_group";
extern fn define_script(class_id: i64, path: const u8[:], base: const u8[:], compiled_code: const u8[:],
    callbacks: i64) -> bool = "goose_scripts_define";
