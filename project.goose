namespace godot;

let READY = 0;
let PROCESS = 1;
let PHYSICS_PROCESS = 2;
let EXIT_TREE = 3;
let METHOD = 4;
let READY_MASK = 1;
let PROCESS_MASK = 2;
let PHYSICS_PROCESS_MASK = 4;
let EXIT_TREE_MASK = 8;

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
extern fn define_method(class_id: i64, method_id: i64, name: const u8[:], arg: u8, result: u8,
    deferred: bool) -> bool = "goose_host_define_method";
extern fn define_int_property(class_id: i64, name: const u8[:], value: i64, hint: i64,
    hint_string: const u8[:]) -> bool = "goose_host_define_int_property";
extern fn define_signal(class_id: i64, name: const u8[:], arg: u8) -> bool =
    "goose_host_define_signal";

extern fn argument_int() -> i64 = "goose_host_argument_int";
extern fn return_int(value: i64) = "goose_host_return_int";
extern fn return_bool(value: bool) = "goose_host_return_bool";
extern fn get_int_property(node: u64, name: const u8[:]) -> i64 = "goose_host_get_int_property";
