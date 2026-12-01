import json;
import os;
import std;

struct Recipe {
    owner:     const u8[:],
    method:    const u8[:],
    singleton: bool,
    signature: const u8[:],
    receiver:  const u8[:],
    arguments: const u8[:],
    result:    const u8[:],
}

fn find_named(list: json::Node?, name: const u8[:]) -> json::Node? {
    guard list else { return null; }
    var item = list.first;
    while item {
        let candidate, found = json::as_string(json::member(item, "name"));
        if found && candidate == name { return item; }
        item .= item.next;
    }
    return null;
}

fn script_return_type(name: const u8[:]) -> const u8[:] {
    if name == "" { return "SCRIPT_VOID"; }
    if name == "void*" || name == "Object" || name == "ScriptLanguage" { return "SCRIPT_POINTER"; }
    if name == "Script" { return "SCRIPT_REF"; }
    if name == "Variant" { return "SCRIPT_VARIANT"; }
    if name == "bool" { return "GDEXTENSION_VARIANT_TYPE_BOOL"; }
    if name == "int" || starts_with(name, "enum::") { return "GDEXTENSION_VARIANT_TYPE_INT"; }
    if name == "String" { return "GDEXTENSION_VARIANT_TYPE_STRING"; }
    if name == "StringName" { return "GDEXTENSION_VARIANT_TYPE_STRING_NAME"; }
    if name == "PackedStringArray" { return "GDEXTENSION_VARIANT_TYPE_PACKED_STRING_ARRAY"; }
    if name == "Dictionary" { return "GDEXTENSION_VARIANT_TYPE_DICTIONARY"; }
    if name == "Array" || starts_with(name, "typedarray::") { return "GDEXTENSION_VARIANT_TYPE_ARRAY"; }
    abort(str("Unsupported script virtual return type: ", name));
}

fn emit_virtuals(out: u8[>..]&, classes: json::Node?, owner: const u8[:], table: const u8[:]) {
    let methods = json::member(find_named(classes, owner), "methods");
    guard methods else { abort(str("API class missing: ", owner)); }
    format(out, "static const ScriptVirtual ", table, "[] = {\n");
    var method = methods.first;
    while method {
        let is_virtual, _ = json::as_bool(json::member(method, "is_virtual"));
        if is_virtual {
            let name, _ = json::as_string(json::member(method, "name"));
            let hash, _ = json::as_i64(json::member(method, "hash"));
            let result, _ = json::as_string(json::member(json::member(method, "return_value"), "type"));
            format(out, "    { \"", name, "\", ", hash, "u, ", script_return_type(result), " },\n");
        }
        method .= method.next;
    }
    format(out, "};\n");
}

fn main() {
    let args = args();
    guard args.len == 5 else {
        write_stderr("Usage: bindgen extension_api.json engine_methods.h engine.goose script_virtuals.h\n");
        exit(1);
    }
    var input: u8[>..] = [];
    guard read_file(args[1], input) else { abort("Could not read Godot extension API"); }
    var nodes:   json::Node[>..] = [];
    var strings: u8[>..]         = [];
    let root, error = json::parse(input, nodes, strings);
    guard root else { abort(error); }
    let classes = json::member(root, "classes");
    let recipes = [
        Recipe { "Node", "get_node_or_null", false, "get_node(node: Node, path: const u8[:]) -> Node", "node.id",
            "[node_path(path)]", "Node { object_id(result) }" },
        Recipe { "Node", "add_child", false, "add_child(node: Node, child: Node) -> bool", "node.id",
            "[object_value(child.id)]", "valid(result)" },
        Recipe { "Node", "queue_free", false, "queue_free(node: Node) -> bool", "node.id",
            "[]", "valid(result)" },
        Recipe { "Node2D", "translate", false, "translate(node: Node2D, offset: Vector2) -> bool", "node.id",
            "[box(offset)]", "valid(result)" },
        Recipe { "Node2D", "set_position", false, "set_position(node: Node2D, position: Vector2) -> bool", "node.id",
            "[box(position)]", "valid(result)" },
        Recipe { "Input", "is_action_pressed", true, "is_action_pressed(action: const u8[:]) -> bool", "0",
            "[string_name(action)]", "as_bool(result)" },
        Recipe { "Timer", "start", false, "start(timer: Timer, seconds: f64) -> bool", "timer.id",
            "[box(seconds)]", "valid(result)" },
        Recipe { "Timer", "set_one_shot", false, "set_one_shot(timer: Timer, enabled: bool) -> bool", "timer.id",
            "[box(enabled)]", "valid(result)" },
        Recipe { "ResourceLoader", "load", true, "load_resource(path: const u8[:], type_hint: const u8[:]) -> Variant", "0",
            "[box(path), box(type_hint)]", "result" },
        Recipe { "PackedScene", "instantiate", false, "instantiate(scene: PackedScene) -> Node", "object_id(scene.value)",
            "[]", "Node { object_id(result) }" },
        Recipe { "Object", "emit_signal", false, "emit_signal(id: u64, signal: const u8[:], argument: Variant) -> bool", "id",
            "[string_name(signal), argument]", "valid(result) && as_int(result) == 0" },
        Recipe { "Object", "emit_signal", false, "emit_signal(id: u64, signal: const u8[:]) -> bool", "id",
            "[string_name(signal)]", "valid(result) && as_int(result) == 0" },
        Recipe { "Object", "get", false, "get_property(id: u64, property: const u8[:]) -> Variant", "id",
            "[string_name(property)]", "result" },
        Recipe { "Object", "set", false, "set_property(id: u64, property: const u8[:], value: Variant) -> bool", "id",
            "[string_name(property), value]", "valid(result)" },
        Recipe { "Object", "connect", false, "connect_signal(id: u64, signal: const u8[:], listener: Variant) -> bool", "id",
            "[string_name(signal), listener]", "valid(result) && as_int(result) == 0" },
        Recipe { "Object", "disconnect", false, "disconnect_signal(id: u64, signal: const u8[:], listener: Variant) -> bool", "id",
            "[string_name(signal), listener]", "valid(result)" },
        Recipe { "Object", "is_connected", false, "is_connected(id: u64, signal: const u8[:], listener: Variant) -> bool", "id",
            "[string_name(signal), listener]", "as_bool(result)" },
    ];

    var header: u8[>..] = [];
    format(header, "/* Generated by tools/bindgen.goose. */\nstatic EngineMethod engine_methods[] = {\n");
    var goose: u8[>..] = [];
    format(goose, "// Generated by tools/bindgen.goose.\nnamespace godot;\n\nimport godot;\nimport values;\n");
    for recipe, index in recipes {
        let owner = find_named(classes, recipe.owner);
        let method = find_named(json::member(owner, "methods"), recipe.method);
        let hash, found = json::as_i64(json::member(method, "hash"));
        guard found else { abort(str("API method missing: ", recipe.owner, ".", recipe.method)); }
        format(header, "    { .class_name = \"", recipe.owner, "\", .method_name = \"", recipe.method,
            "\", .hash = ", hash, "u, .singleton = ", if recipe.singleton { "true" } else { "false" }, " },\n");
        format(goose, "\nfn ", recipe.signature, " {\n    let result = invoke(", index, ", ", recipe.receiver, ", ",
            recipe.arguments, ");\n    ", recipe.result, "\n}\n");
    }
    format(header, "};\n");
    var scripts: u8[>..] = [];
    emit_virtuals(scripts, classes, "ScriptLanguageExtension", "language_virtuals");
    emit_virtuals(scripts, classes, "ScriptExtension", "script_virtuals");
    emit_virtuals(scripts, classes, "ResourceFormatLoader", "loader_virtuals");
    guard write_file_atomic(args[2], header) && write_file_atomic(args[3], goose) &&
        write_file_atomic(args[4], scripts) else {
        abort("Could not write generated Godot bindings");
    }
}
