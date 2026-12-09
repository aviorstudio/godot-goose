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
    sig:       const u8[:],  // typed call: argument codes, return code, classes and body, or empty
    ret:       const u8[:],
    classes:   const u8[:],
    body:      const u8[:],
}

struct TypeMapping {
    name:      const u8[:],
    converter: const u8[:],
}

let core_classes = ["Node", "Node2D", "Node3D", "CanvasItem", "Control", "Label", "Button", "Timer",
    "Camera2D", "Camera3D", "Area2D", "Area3D", "CharacterBody2D", "CharacterBody3D",
    "RigidBody2D", "RigidBody3D", "AnimationPlayer", "InputEvent", "SceneTree", "Input"];

fn core_class(name: const u8[:]) -> bool {
    for candidate in core_classes {
        if candidate == name { return true; }
    }
    return false;
}

fn type_mapping(name: const u8[:], argument: bool) -> TypeMapping {
    if name == "int" || starts_with(name, "enum::") || starts_with(name, "bitfield::") {
        return TypeMapping { "i64", if argument { "box" } else { "as_int" } };
    }
    if name == "float" { return TypeMapping { "f64", if argument { "box" } else { "as_float" } }; }
    if name == "bool" { return TypeMapping { "bool", if argument { "box" } else { "as_bool" } }; }
    if name == "Vector2" { return TypeMapping { name, if argument { "box" } else { "as_vector2" } }; }
    if name == "Vector3" { return TypeMapping { name, if argument { "box" } else { "as_vector3" } }; }
    if name == "Color" { return TypeMapping { name, if argument { "box" } else { "as_color" } }; }
    if name == "String" || name == "StringName" || name == "NodePath" {
        if !argument { return TypeMapping { "u8[>..]", "utf8" }; }
        let converter = if name == "StringName" { "string_name" } else if name == "NodePath" { "node_path" } else { "box" };
        return TypeMapping { "const u8[:]", converter };
    }
    if name == "" && !argument { return TypeMapping { "bool", "valid" }; }
    if name != "Input" && core_class(name) { return TypeMapping { name, "object_value" }; }
    return TypeMapping { "", "" };
}

// Typed calls skip Variant boxing. Argument codes: i integer, b flag, f float, 2 3 c vector and color
// components, n StringName, s String, o object. Return codes: V none, I integer, B flag, F float,
// W X C vector and color, O object. An empty code means the type needs the Variant path.
fn arg_code(name: const u8[:]) -> const u8[:] {
    if name == "int" || starts_with(name, "enum::") || starts_with(name, "bitfield::") { return "i"; }
    if name == "bool" { return "b"; }
    if name == "float" { return "f"; }
    if name == "Vector2" { return "2"; }
    if name == "Vector3" { return "3"; }
    if name == "Color" { return "c"; }
    if name == "StringName" { return "n"; }
    if name == "String" { return "s"; }
    if name != "Input" && name != "InputEvent" && core_class(name) { return "o"; }
    return "";
}

fn ret_code(name: const u8[:]) -> const u8[:] {
    if name == "" { return "V"; }
    if name == "int" || starts_with(name, "enum::") || starts_with(name, "bitfield::") { return "I"; }
    if name == "bool" { return "B"; }
    if name == "float" { return "F"; }
    if name == "Vector2" { return "W"; }
    if name == "Vector3" { return "X"; }
    if name == "Color" { return "C"; }
    if name != "Input" && name != "InputEvent" && core_class(name) { return "O"; }
    return "";
}

fn emit_bind(header: u8[>..]&, owner: const u8[:], name: const u8[:], hash: i64, singleton: bool,
    sig: const u8[:], ret: const u8[:], classes: const u8[:]) {
    format(header, "    { .class_name = \"", owner, "\", .method_name = \"", name,
        "\", .hash = ", hash, "u, .singleton = ", if singleton { "true" } else { "false" });
    if ret != "" {
        format(header, ", .sig = \"", sig, "\", .ret = '", ret, "', .arg_class = { ", if classes == "" { "NULL" } else { classes }, " }");
    }
    format(header, " },\n");
}

// Default values in the API dump are plain literals, such as 0, -1.0, false or Vector2(0, 0).
fn default_literals(text: const u8[:], code: const u8[:]) -> const u8[:] {
    if code == "b" { return if text == "true" { "1" } else { "0" }; }
    if code == "n" || code == "s" { return ""; }
    var start = 0;
    var stop = text.len;
    for ch, index in text {
        if ch == '(' { start = index + 1; }
        if ch == ')' { stop = index; }
    }
    return text[start..stop];
}

fn literal_is_plain(text: const u8[:]) -> bool {
    for ch in text {
        let digit = ch >= '0' && ch <= '9';
        if !(digit || ch == '.' || ch == '-' || ch == ',' || ch == ' ') { return false; }
    }
    return text.len > 0;
}

// Writes the typed-call body: arguments are split into integers, reals and one piece of text.
fn component(code: const u8[:], index: i64) -> const u8[:] {
    if code == "c" { return if index == 0 { "r" } else if index == 1 { "g" } else if index == 2 { "b" } else { "a" }; }
    return if index == 0 { "x" } else if index == 1 { "y" } else { "z" };
}

fn emit_typed_body(goose: u8[>..]&, slot: i64, receiver: const u8[:], arity: i64, labels: (const u8[:])[>..]&,
    codes: (const u8[:])[>..]&, defaults: (const u8[:])[>..]&, ret: const u8[:], result: const u8[:]) {
    var ints:  u8[>..] = [];
    var reals: u8[>..] = [];
    var text_index = -1;
    var real_count = 0;
    for i in codes.len {
        let code = codes[i];
        let given = i < arity;
        let label = labels[i];
        if code == "i" || code == "b" || code == "o" {
            if ints.len != 0 { format(ints, ", "); }
            if code == "i" {
                if given { format(ints, "arg_", label); } else { format(ints, defaults[i]); }
            } else if code == "b" {
                if given { format(ints, "(if arg_", label, " { 1 } else { 0 })"); } else { format(ints, default_literals(defaults[i], "b")); }
            } else {
                format(ints, "arg_", label, ".id as! i64");
            }
        } else if code == "n" || code == "s" {
            if given { text_index = i; }
        } else {
            let count = if code == "2" { 2 } else if code == "3" { 3 } else { 4 };
            if code == "f" {
                if reals.len != 0 { format(reals, ", "); }
                if given { format(reals, "arg_", label); } else { format(reals, default_literals(defaults[i], code)); }
                real_count++;
            } else {
                var parts = split(default_literals(defaults[i], code), ',');
                for k in count {
                    if reals.len != 0 { format(reals, ", "); }
                    if given { format(reals, "arg_", label, ".", component(code, k)); } else { format(reals, trim(parts[k])); }
                    real_count++;
                }
            }
        }
    }
    if real_count != 0 { format(goose, "    let reals: f64[", real_count, "] = [", reals, "];\n"); }
    let reals_name = if real_count != 0 { "reals" } else { "[]" };
    var text_name: u8[>..] = [];
    if text_index >= 0 { format(text_name, "arg_", labels[text_index]); } else { format(text_name, "\"\""); }
    if ret == "F" || ret == "W" || ret == "X" || ret == "C" {
        let size = if ret == "F" { 1 } else if ret == "W" { 2 } else if ret == "X" { 3 } else { 4 };
        format(goose, "    var out: f64[", size, "] = [", if size == 1 { "0.0" } else if size == 2 { "0.0, 0.0" } else if size == 3 { "0.0, 0.0, 0.0" } else { "0.0, 0.0, 0.0, 0.0" }, "];\n");
        format(goose, "    engine_typed_out(", slot, ", ", receiver, ", [", ints, "], ", reals_name, ", ", text_name, ", out);\n");
        if ret == "F" { format(goose, "    out[0]\n}\n"); }
        else if ret == "W" { format(goose, "    Vector2 { out[0] as f32, out[1] as f32 }\n}\n"); }
        else if ret == "X" { format(goose, "    Vector3 { out[0] as f32, out[1] as f32, out[2] as f32 }\n}\n"); }
        else { format(goose, "    Color { out[0] as f32, out[1] as f32, out[2] as f32, out[3] as f32 }\n}\n"); }
        return;
    }
    format(goose, "    let result = engine_typed(", slot, ", ", receiver, ", [", ints, "], ", reals_name, ", ", text_name, ");\n");
    if ret == "I" { format(goose, "    result as! i64\n}\n"); }
    else if ret == "O" { format(goose, "    ", result, " { result }\n}\n"); }
    else { format(goose, "    result != 0\n}\n"); }
}

fn emit_core_method(header: u8[>..]&, goose: u8[>..]&, owner: const u8[:], method: json::Node?,
    recipes: const Recipe[:], slot: i64) -> bool {
    let name, _ = json::as_string(json::member(method, "name"));
    let hash, hashed = json::as_i64(json::member(method, "hash"));
    let static_method, _ = json::as_bool(json::member(method, "is_static"));
    let vararg, _ = json::as_bool(json::member(method, "is_vararg"));
    let virtual_method, _ = json::as_bool(json::member(method, "is_virtual"));
    guard hashed && !static_method && !vararg && !virtual_method else { return false; }
    if owner == "Node" && name == "get_node" { return false; }  // The checked wrapper uses get_node_or_null.
    for recipe in recipes {
        if recipe.owner == owner && recipe.method == name { return false; }
    }
    let result_name, _ = json::as_string(json::member(json::member(method, "return_value"), "type"));
    let result = type_mapping(result_name, false);
    guard result.name != "" else { return false; }

    var kinds:  TypeMapping[>..]   = [];
    var labels: (const u8[:])[>..] = [];
    var codes: (const u8[:])[>..] = [];
    var defaults: (const u8[:])[>..] = [];
    var sig: u8[>..] = [];
    var classes: u8[>..] = [];
    var required = 0;
    var text_arguments = 0;
    var typed = ret_code(result_name) != "";
    let args = json::member(method, "arguments");
    if args {
        var arg = args.first;
        while arg {
            let raw_kind, _ = json::as_string(json::member(arg, "type"));
            let label, _ = json::as_string(json::member(arg, "name"));
            let kind = type_mapping(raw_kind, true);
            guard kind.name != "" && kinds.len < 8 else { return false; }
            let default_text, has_default = json::as_string(json::member(arg, "default_value"));
            if !has_default { required = kinds.len + 1; }
            let code = arg_code(raw_kind);
            if code == "" { typed = false; }
            if code == "n" || code == "s" { text_arguments++; }
            if kinds.len != 0 { format(classes, ", "); }
            if code == "o" { format(classes, "\"", raw_kind, "\""); } else { format(classes, "NULL"); }
            format(sig, code);
            kinds.push(kind);
            labels.push(label);
            codes.push(code);
            defaults.push(if has_default { default_text } else { "" });
            arg .= arg.next;
        }
    }
    if text_arguments > 1 { typed = false; }
    let singleton = owner == "Input";
    let ret = ret_code(result_name);
    emit_bind(header, owner, name, hash, singleton, sig, if typed { ret } else { "" }, classes);
    for arity in required..kinds.len + 1 {
        var arity_typed = typed;
        for i in arity..kinds.len {
            if codes[i] == "o" || !literal_is_plain(if codes[i] == "n" || codes[i] == "s" { "0" } else { default_literals(defaults[i], codes[i]) }) {
                arity_typed = false;
            }
        }
        format(goose, "\nfn ", name, "(");
        if !singleton { format(goose, "instance: ", owner); }
        for i in arity {
            if i != 0 || !singleton { format(goose, ", "); }
            format(goose, "arg_", labels[i], ": ", kinds[i].name);
        }
        if arity_typed {
            format(goose, ") -> ", result.name, " {\n");
            emit_typed_body(goose, slot, if singleton { "0" } else { "instance.id" }, arity, labels, codes, defaults, ret,
                result.name);
            continue;
        }
        format(goose, ") -> ", result.name, " {\n    let result = invoke(", slot, ", ",
            if singleton { "0" } else { "instance.id" }, ", [");
        for i in arity {
            if i != 0 { format(goose, ", "); }
            let kind = kinds[i];
            format(goose, kind.converter, "(arg_", labels[i], if kind.converter == "object_value" { ".id)" } else { ")" });
        }
        format(goose, "]);\n    ");
        if result.converter == "object_value" {
            format(goose, result.name, " { object_id(result) }\n}\n");
        } else {
            format(goose, result.converter, "(result)\n}\n");
        }
    }
    return true;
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
            "[node_path(path)]", "Node { object_id(result) }" ,
            "", "", "", "" },
        Recipe { "Node", "add_child", false, "add_child(node: Node, child: Node) -> bool", "node.id",
            "[object_value(child.id)]", "valid(result)" ,
            "obi", "V", "\"Node\", NULL, NULL", "    engine_typed(1, node.id, [child.id as! i64, 0, 0], [], \"\") != 0\n" },
        Recipe { "Node", "queue_free", false, "queue_free(node: Node) -> bool", "node.id",
            "[]", "valid(result)" ,
            "", "V", "NULL", "    engine_typed(2, node.id, [], [], \"\") != 0\n" },
        Recipe { "Node2D", "translate", false, "translate(node: Node2D, offset: Vector2) -> bool", "node.id",
            "[box(offset)]", "valid(result)" ,
            "2", "V", "NULL", "    let reals: f64[2] = [offset.x, offset.y];\n    engine_typed(3, node.id, [], reals, \"\") != 0\n" },
        Recipe { "Node2D", "set_position", false, "set_position(node: Node2D, position: Vector2) -> bool", "node.id",
            "[box(position)]", "valid(result)" ,
            "2", "V", "NULL", "    let reals: f64[2] = [position.x, position.y];\n    engine_typed(4, node.id, [], reals, \"\") != 0\n" },
        Recipe { "Input", "is_action_pressed", true, "is_action_pressed(action: const u8[:]) -> bool", "0",
            "[string_name(action)]", "as_bool(result)" ,
            "nb", "B", "NULL, NULL", "    engine_typed(5, 0, [0], [], action) != 0\n" },
        Recipe { "Timer", "start", false, "start(timer: Timer, seconds: f64) -> bool", "timer.id",
            "[box(seconds)]", "valid(result)" ,
            "f", "V", "NULL", "    let reals: f64[1] = [seconds];\n    engine_typed(6, timer.id, [], reals, \"\") != 0\n" },
        Recipe { "Timer", "set_one_shot", false, "set_one_shot(timer: Timer, enabled: bool) -> bool", "timer.id",
            "[box(enabled)]", "valid(result)" ,
            "b", "V", "NULL", "    engine_typed(7, timer.id, [if enabled { 1 } else { 0 }], [], \"\") != 0\n" },
        Recipe { "ResourceLoader", "load", true, "load_resource(path: const u8[:], type_hint: const u8[:]) -> Variant", "0",
            "[box(path), box(type_hint)]", "result" ,
            "", "", "", "" },
        Recipe { "PackedScene", "instantiate", false, "instantiate(scene: PackedScene) -> Node", "object_id(scene.value)",
            "[]", "Node { object_id(result) }" ,
            "i", "O", "NULL", "    let result = engine_typed(9, object_id(scene.value), [0], [], \"\");\n    Node { result }\n" },
        Recipe { "Object", "emit_signal", false, "emit_signal(id: u64, signal: const u8[:], argument: Variant) -> bool", "id",
            "[string_name(signal), argument]", "valid(result) && as_int(result) == 0" ,
            "", "", "", "" },
        Recipe { "Object", "emit_signal", false, "emit_signal(id: u64, signal: const u8[:]) -> bool", "id",
            "[string_name(signal)]", "valid(result) && as_int(result) == 0" ,
            "", "", "", "" },
        Recipe { "Object", "get", false, "get_property(id: u64, property: const u8[:]) -> Variant", "id",
            "[string_name(property)]", "result" ,
            "", "", "", "" },
        Recipe { "Object", "set", false, "set_property(id: u64, property: const u8[:], value: Variant) -> bool", "id",
            "[string_name(property), value]", "valid(result)" ,
            "", "", "", "" },
        Recipe { "Object", "connect", false, "connect_signal(id: u64, signal: const u8[:], listener: Variant) -> bool", "id",
            "[string_name(signal), listener]", "valid(result) && as_int(result) == 0" ,
            "", "", "", "" },
        Recipe { "Object", "disconnect", false, "disconnect_signal(id: u64, signal: const u8[:], listener: Variant) -> bool", "id",
            "[string_name(signal), listener]", "valid(result)" ,
            "", "", "", "" },
        Recipe { "Object", "is_connected", false, "is_connected(id: u64, signal: const u8[:], listener: Variant) -> bool", "id",
            "[string_name(signal), listener]", "as_bool(result)" ,
            "", "", "", "" },
    ];

    var header: u8[>..] = [];
    format(header, "/* Generated by tools/bindgen.goose. */\nstatic EngineMethod engine_methods[] = {\n");
    var goose: u8[>..] = [];
    format(goose, "// Generated by tools/bindgen.goose.\nnamespace godot;\n\nimport .values;\n");
    for recipe, index in recipes {
        let owner = find_named(classes, recipe.owner);
        let method = find_named(json::member(owner, "methods"), recipe.method);
        let hash, found = json::as_i64(json::member(method, "hash"));
        guard found else { abort(str("API method missing: ", recipe.owner, ".", recipe.method)); }
        emit_bind(header, recipe.owner, recipe.method, hash, recipe.singleton, recipe.sig, recipe.ret, recipe.classes);
        if recipe.ret != "" {
            format(goose, "\nfn ", recipe.signature, " {\n", recipe.body, "}\n");
        } else {
            format(goose, "\nfn ", recipe.signature, " {\n    let result = invoke(", index, ", ", recipe.receiver, ", ",
                recipe.arguments, ");\n    ", recipe.result, "\n}\n");
        }
    }
    var slot = recipes.len;
    for owner in core_classes {
        if owner != "Node" && owner != "Node2D" && owner != "Timer" && owner != "Input" {
            format(goose, "\nstruct ", owner, " {\n    id: u64,\n}\n");
        }
        let methods = json::member(find_named(classes, owner), "methods");
        if methods {
            var method = methods.first;
            while method {
                if emit_core_method(header, goose, owner, method, recipes, slot) { slot++; }
                method .= method.next;
            }
        }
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
