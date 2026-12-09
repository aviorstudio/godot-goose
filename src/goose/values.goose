namespace godot;

import .project;

struct Variant {
    id: u64,
}

struct Vector2 {
    x: f32,
    y: f32,
}

struct Vector3 {
    x: f32,
    y: f32,
    z: f32,
}

struct Color {
    r: f32,
    g: f32,
    b: f32,
    a: f32,
}

struct Node {
    id: u64,
}

struct Node2D {
    id: u64,
}

struct Timer {
    id: u64,
}

struct PackedScene {
    value: Variant,
}

let TYPE_STRING_NAME:         u8 = 21;
let TYPE_NODE_PATH:           u8 = 22;
let TYPE_CALLABLE:            u8 = 25;
let TYPE_PACKED_STRING_ARRAY: u8 = 34;

extern fn native_int(value: i64) -> u64 = "goose_value_int";
extern fn native_float(value: f64) -> u64 = "goose_value_float";
extern fn native_bool(value: bool) -> u64 = "goose_value_bool";
extern fn native_object(id: u64) -> u64 = "goose_value_object";
extern fn native_vector(kind: u8, a: f32, b: f32, c: f32, d: f32) -> u64 = "goose_value_vector";
extern fn native_text(kind: u8, text: const u8[:]) -> u64 = "goose_value_text";
extern fn native_construct(kind: u8, arguments: const u64[:]) -> u64 = "goose_value_construct";
extern fn native_type(id: u64) -> u8 = "goose_value_type";
extern fn native_valid(id: u64) -> bool = "goose_value_valid";
extern fn native_as_int(id: u64) -> i64 = "goose_value_as_int";
extern fn native_as_float(id: u64) -> f64 = "goose_value_as_float";
extern fn native_component(id: u64, kind: u8, index: i64) -> f32 = "goose_value_component";
extern fn native_as_bool(id: u64) -> bool = "goose_value_as_bool";
extern fn native_as_object(id: u64) -> u64 = "goose_value_as_object";
extern fn native_utf8_size(id: u64, capacity: i64, data: u8[:]) -> i64 = "goose_value_utf8_slice";
extern fn native_retain(id: u64) -> bool = "goose_value_retain";
extern fn native_release(id: u64) = "goose_value_release";
extern fn native_at(id: u64, index: i64) -> u64 = "goose_value_at";
extern fn native_set_at(id: u64, index: i64, value: u64) -> bool = "goose_value_set_at";
extern fn native_get(id: u64, key: u64) -> u64 = "goose_value_get";
extern fn native_set(id: u64, key: u64, value: u64) -> bool = "goose_value_set";
extern fn native_call(id: u64, method: const u8[:], arguments: const u64[:]) -> u64 = "goose_value_call";
extern fn engine_call(method: u32, owner: u64, arguments: const u64[:]) -> u64 = "goose_engine_call";
extern fn engine_typed(method: u32, owner: u64, ints: const i64[:], reals: const f64[:], text: const u8[:]) -> u64 =
    "goose_engine_call_typed_void";
extern fn engine_typed_out(method: u32, owner: u64, ints: const i64[:], reals: const f64[:], text: const u8[:],
    out: f64[:]) -> u64 = "goose_engine_call_typed";
extern fn native_argument_int(index: i64) -> i64 = "goose_host_argument_int";
extern fn native_argument_float(index: i64) -> f64 = "goose_host_argument_float";
extern fn native_argument_bool(index: i64) -> bool = "goose_host_argument_bool";
extern fn native_argument_vector2(index: i64, out: f64[:]) -> bool = "goose_host_argument_vector2";
extern fn native_return_int(value: i64) = "goose_host_return_int";
extern fn native_return_float(value: f64) = "goose_host_return_float";
extern fn native_return_bool(value: bool) = "goose_host_return_bool";
extern fn native_return_vector2(x: f64, y: f64) = "goose_host_return_vector2";
extern fn native_argument(index: i64) -> u64 = "goose_host_argument_at";
extern fn native_return(value: u64) = "goose_host_return_variant";
extern fn native_debug_point(source: const u8[:], line: i64, scope: const u8[:], locals: u64, force: bool) -> bool =
    "goose_scripts_debug_point";
extern fn native_define_property(class_id: i64, name: const u8[:], id: u64, hint: i64,
    hint_string: const u8[:]) -> bool = "goose_host_define_value_property";

fn valid(value: Variant) -> bool { native_valid(value.id) }
fn argument(index: i64) -> Variant { Variant { native_argument(index) } }
fn argument() -> Variant { argument(0) }
fn return_value(value: Variant) { native_return(value.id); }

fn debugger_locals(locals: Variant) -> Variant {
    guard kind(locals) == TYPE_DICTIONARY else { return Variant { 0 }; }
    let keys = call(locals, "keys", []);
    let count = as_int(call(keys, "size", []));
    let names = Variant { native_construct(TYPE_PACKED_STRING_ARRAY, []) };
    for i in count {
        let name = at(keys, i);
        guard kind(name) == TYPE_STRING && valid(call(names, "append", [name])) else { return Variant { 0 }; }
    }
    let snapshot = dictionary();
    set(snapshot, box("locals"), names);
    set(snapshot, box("values"), call(locals, "values", []));
    return snapshot;
}

fn debug_break(source: const u8[:], line: i64, scope: const u8[:], locals: Variant) -> bool {
    native_debug_point(source, line, scope, debugger_locals(locals).id, true)
}

fn debug_point(source: const u8[:], line: i64, scope: const u8[:], locals: Variant) -> bool {
    native_debug_point(source, line, scope, debugger_locals(locals).id, false)
}
fn kind(value: Variant) -> u8 { native_type(value.id) }
fn box(value: i64) -> Variant { Variant { native_int(value) } }
fn box(value: f64) -> Variant { Variant { native_float(value) } }
fn box(value: bool) -> Variant { Variant { native_bool(value) } }
fn box(value: Vector2) -> Variant { Variant { native_vector(TYPE_VECTOR2, value.x, value.y, 0.0, 0.0) } }
fn box(value: Vector3) -> Variant { Variant { native_vector(TYPE_VECTOR3, value.x, value.y, value.z, 0.0) } }
fn box(value: Color) -> Variant { Variant { native_vector(TYPE_COLOR, value.r, value.g, value.b, value.a) } }
fn box(value: const u8[:]) -> Variant { Variant { native_text(TYPE_STRING, value) } }
fn object_value(id: u64) -> Variant { Variant { native_object(id) } }
fn string_name(text: const u8[:]) -> Variant { Variant { native_text(TYPE_STRING_NAME, text) } }
fn node_path(text: const u8[:]) -> Variant { Variant { native_construct(TYPE_NODE_PATH, [box(text).id]) } }
fn callable(owner: u64, method: const u8[:]) -> Variant {
    Variant { native_construct(TYPE_CALLABLE, [object_value(owner).id, string_name(method).id]) }
}
fn array() -> Variant { Variant { native_construct(TYPE_ARRAY, []) } }
fn dictionary() -> Variant { Variant { native_construct(TYPE_DICTIONARY, []) } }
fn packed_bytes() -> Variant { Variant { native_construct(TYPE_PACKED_BYTE_ARRAY, []) } }

fn define_property(class_id: i64, name: const u8[:], value: Variant, hint: i64, hint_string: const u8[:]) -> bool {
    native_define_property(class_id, name, value.id, hint, hint_string)
}

fn define_property(class_id: i64, name: const u8[:], value: Variant) -> bool {
    define_property(class_id, name, value, 0, "")
}

fn define_int_property(class_id: i64, name: const u8[:], value: i64, hint: i64, hint_string: const u8[:]) -> bool {
    define_property(class_id, name, box(value), hint, hint_string)
}

fn define_float_property(class_id: i64, name: const u8[:], value: f64, hint: i64, hint_string: const u8[:]) -> bool {
    define_property(class_id, name, box(value), hint, hint_string)
}

fn define_string_property(class_id: i64, name: const u8[:], value: const u8[:]) -> bool {
    define_property(class_id, name, box(value))
}

fn as_int(value: Variant) -> i64 { native_as_int(value.id) }
fn as_float(value: Variant) -> f64 { native_as_float(value.id) }
fn as_bool(value: Variant) -> bool { native_as_bool(value.id) }
fn object_id(value: Variant) -> u64 { native_as_object(value.id) }

fn as_vector2(value: Variant) -> Vector2 {
    Vector2 { native_component(value.id, TYPE_VECTOR2, 0), native_component(value.id, TYPE_VECTOR2, 1) }
}

fn as_vector3(value: Variant) -> Vector3 {
    Vector3 { native_component(value.id, TYPE_VECTOR3, 0), native_component(value.id, TYPE_VECTOR3, 1),
        native_component(value.id, TYPE_VECTOR3, 2) }
}

fn as_color(value: Variant) -> Color {
    Color { native_component(value.id, TYPE_COLOR, 0), native_component(value.id, TYPE_COLOR, 1),
        native_component(value.id, TYPE_COLOR, 2), native_component(value.id, TYPE_COLOR, 3) }
}

fn utf8(value: Variant) -> u8[>..] {
    let value_kind = kind(value);
    let id = if value_kind == TYPE_STRING_NAME || value_kind == TYPE_NODE_PATH {
        native_construct(TYPE_STRING, [value.id])
    } else { value.id };
    var bytes: u8[>..] = [];
    let size = native_utf8_size(id, 0, bytes);
    if size > 0 {
        bytes.resize(size, 0);
        native_utf8_size(id, size, bytes);
    }
    return bytes;
}

// Values are normally scoped to the current callback. Retain the handle before
// storing it across callbacks, and release it when its owner is finished.
fn retain(value: Variant) -> bool { native_retain(value.id) }
fn release(value: Variant) { native_release(value.id); }
fn at(value: Variant, index: i64) -> Variant { Variant { native_at(value.id, index) } }
fn set_at(value: Variant, index: i64, item: Variant) -> bool { native_set_at(value.id, index, item.id) }
fn get(value: Variant, key: Variant) -> Variant { Variant { native_get(value.id, key.id) } }
fn set(value: Variant, key: Variant, item: Variant) -> bool { native_set(value.id, key.id, item.id) }

fn call(value: Variant, method: const u8[:], arguments: const Variant[:]) -> Variant {
    var ids: u64[>..] = [];
    for argument in arguments { ids.push(argument.id); }
    return Variant { native_call(value.id, method, ids) };
}

fn emit_signal(id: u64, signal: const u8[:], arguments: const Variant[:]) -> bool {
    var values: Variant[>..] = [string_name(signal)];
    for argument in arguments { values.push(argument); }
    let result = call(object_value(id), "emit_signal", values);
    valid(result) && as_int(result) == 0
}

fn invoke(method: u32, owner: u64, arguments: const Variant[:]) -> Variant {
    var ids: u64[>..] = [];
    for argument in arguments { ids.push(argument.id); }
    return Variant { engine_call(method, owner, ids) };
}

fn argument_int(index: i64) -> i64 { native_argument_int(index) }
fn argument_int() -> i64 { native_argument_int(0) }
fn argument_float(index: i64) -> f64 { native_argument_float(index) }
fn argument_float() -> f64 { native_argument_float(0) }
fn argument_bool(index: i64) -> bool { native_argument_bool(index) }
fn argument_bool() -> bool { native_argument_bool(0) }
fn argument_vector2(index: i64) -> Vector2 {
    var out = [0.0, 0.0];
    native_argument_vector2(index, out);
    return Vector2 { out[0] as f32, out[1] as f32 };
}
fn argument_vector2() -> Vector2 { argument_vector2(0) }
fn return_int(value: i64) { native_return_int(value); }
fn return_bool(value: bool) { native_return_bool(value); }
fn return_float(value: f64) { native_return_float(value); }
fn return_vector2(value: Vector2) { native_return_vector2(value.x, value.y); }
