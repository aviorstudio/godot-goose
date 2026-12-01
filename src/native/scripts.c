#include <stdlib.h>
#include <string.h>

#include "host.h"

enum { SCRIPT_VOID = 256, SCRIPT_POINTER, SCRIPT_REF, SCRIPT_VARIANT };
enum { LANGUAGE, SCRIPT, LOADER };

typedef struct {
    const char *name;
    uint32_t hash;
    int result;
} ScriptVirtual;

#include "script_virtuals.h"

typedef struct {
    const char *class_name, *parent_name;
    const ScriptVirtual *virtuals;
    size_t virtual_count;
    GodotStringName name, parent;
} HelperClass;

typedef struct ScriptSource {
    struct ScriptSource *next;
    char *path;
    GodotStringName base;
    GodotString compiled_source;
    size_t path_length;
    int64_t id, events;
} ScriptSource;

typedef struct {
    GDExtensionObjectPtr object;
    const ScriptSource *source;
    GodotString code;
} ScriptObject;

typedef struct {
    const ScriptSource *source;
    uint64_t owner;
    GDExtensionObjectPtr script;
} AttachedInstance;

typedef struct {
    GodotString source, scope;
    GDExtensionConstVariantPtr locals;
    int64_t line;
} DebugFrame;

static const DebugFrame *debug_frame;

#define HELPER(name, parent, methods) { name, parent, methods, sizeof(methods) / sizeof(methods[0]), {{0}}, {{0}} }

static HelperClass helpers[] = {
    HELPER("GooseLanguage", "ScriptLanguageExtension", language_virtuals),
    HELPER("GooseCompiledScript", "ScriptExtension", script_virtuals),
    HELPER("GooseScriptLoader", "ResourceFormatLoader", loader_virtuals),
};

static ScriptSource *sources;
static GDExtensionClassLibraryPtr library;
static GDExtensionObjectPtr language, loader, engine, resource_loader;
static GDExtensionMethodBindPtr notice, release_ref, read_file, unregister_language, remove_loader;
static GDExtensionInterfaceScriptInstanceCreate3 create_script_instance;
static GDExtensionInterfacePlaceHolderScriptInstanceCreate create_placeholder;
static GodotStringName event_names[EVENT_COUNT];
static bool enabled, in_editor;
static GOOSE_THREAD_LOCAL ScriptObject *constructed_script;

uint8_t goose_scripts_define(int64_t id, GooseBytes path, GooseBytes base, GooseBytes code, int64_t events)
{
#ifdef GOOSE_NATIVE_HOT_RELOAD
    goose_host_error("Attached Goose scripts require a project restart after rebuilding");
    return false;
#endif
    if (enabled || path.len < 12 || base.len <= 0 || (events & ~GOOSE_CALLBACKS)) {
        return false;
    }
    for (const ScriptSource *source = sources; source; source = source->next) {
        if (source->path_length == (size_t)path.len && memcmp(source->path, path.data, path.len) == 0) {
            return false;
        }
    }
    ScriptSource *source = calloc(1, sizeof(*source) + (size_t)path.len + 1);
    if (!source) {
        return false;
    }
    source->path = (char *)(source + 1);
    source->path_length = (size_t)path.len;
    memcpy(source->path, path.data, (size_t)path.len);
    godot.new_name_bytes(&source->base, (const char *)base.data, base.len);
    godot.new_string_bytes(&source->compiled_source, (const char *)code.data, code.len);
    source->id = id;
    source->events = events;
    source->next = sources;
    sources = source;
    return true;
}

static const ScriptSource *find_source(GDExtensionConstStringPtr path)
{
    const int64_t length = godot.string_to_bytes(path, NULL, 0);
    if (length <= 0) {
        return NULL;
    }
    char *bytes = malloc((size_t)length);
    if (!bytes) {
        return NULL;
    }
    godot.string_to_bytes(path, bytes, length);
    const ScriptSource *match = sources;
    while (match && (match->path_length != (size_t)length || memcmp(match->path, bytes, (size_t)length) != 0)) {
        match = match->next;
    }
    free(bytes);
    return match;
}

static void copy_builtin(GDExtensionVariantType type, void *target, void *native)
{
    GodotVariant value;
    godot.variant_from_type(type)(&value, native);
    godot.type_from_variant(type)(target, &value);
    godot.destroy_variant(&value);
}

static void default_result(int type, GDExtensionTypePtr ret)
{
    if (type == SCRIPT_VOID) {
        return;
    }
    if (type == SCRIPT_POINTER || type == SCRIPT_REF) {
        *(void **)ret = NULL;
    } else if (type == SCRIPT_VARIANT) {
        godot.new_nil(ret);
    } else {
        GodotVariant value;
        GDExtensionCallError error;
        godot.construct_variant(type, &value, NULL, 0, &error);
        godot.type_from_variant(type)(ret, &value);
        godot.destroy_variant(&value);
    }
}

static void make_text_variant(GodotVariant *value, const char *text)
{
    GodotString string;
    godot.new_string(&string, text);
    godot.variant_from_type(GDEXTENSION_VARIANT_TYPE_STRING)(value, &string);
    godot.destroy_string(&string);
}

static void make_container(GDExtensionVariantType type, GodotVariant *container)
{
    GDExtensionCallError error;
    godot.construct_variant(type, container, NULL, 0, &error);
}

static void append(GodotVariant *array, GodotVariant *value)
{
    GodotStringName method;
    GodotVariant result;
    godot.new_name(&method, "append", false);
    const GDExtensionConstVariantPtr args[] = { value };
    GDExtensionCallError error;
    godot.call_variant(array, &method, args, 1, &result, &error);
    godot.destroy_variant(&result);
    godot.destroy_name(&method);
}

static void store(GodotVariant *dictionary, const char *key, GodotVariant *value)
{
    GodotVariant key_value;
    make_text_variant(&key_value, key);
    GDExtensionBool valid;
    godot.set_keyed(dictionary, &key_value, value, &valid);
    godot.destroy_variant(&key_value);
}

static void recognized_extensions(GDExtensionTypePtr ret)
{
    GodotVariant packed, name;
    make_container(GDEXTENSION_VARIANT_TYPE_PACKED_STRING_ARRAY, &packed);
    make_text_variant(&name, "goose");
    append(&packed, &name);
    godot.type_from_variant(GDEXTENSION_VARIANT_TYPE_PACKED_STRING_ARRAY)(ret, &packed);
    godot.destroy_variant(&packed);
    godot.destroy_variant(&name);
}

static GDExtensionBool source_matches(const ScriptSource *source, GDExtensionConstStringPtr code)
{
    GDExtensionBool valid = false;
    if (source) {
        GDExtensionPtrOperatorEvaluator equal = goose_godot_variant_equal(GDEXTENSION_VARIANT_TYPE_STRING);
        equal(code, &source->compiled_source, &valid);
    }
    return valid;
}

static void validate_source(GDExtensionTypePtr result, const GDExtensionConstTypePtr *args)
{
    const ScriptSource *source = find_source(args[1]);
    GodotVariant validation, flag;
    make_container(GDEXTENSION_VARIANT_TYPE_DICTIONARY, &validation);
    GDExtensionBool valid = source_matches(source, args[0]);
    godot.variant_from_type(GDEXTENSION_VARIANT_TYPE_BOOL)(&flag, &valid);
    store(&validation, "valid", &flag);
    godot.destroy_variant(&flag);

    if (!valid && *(const GDExtensionBool *)args[3]) {
        GodotVariant errors, message, path, position, issue;
        make_container(GDEXTENSION_VARIANT_TYPE_ARRAY, &errors);
        make_container(GDEXTENSION_VARIANT_TYPE_DICTIONARY, &issue);
        make_text_variant(&message, "Rebuild the Goose extension to validate and run this source.");
        godot.variant_from_type(GDEXTENSION_VARIANT_TYPE_STRING)(&path, (void *)args[1]);
        int64_t first = 1;
        godot.variant_from_type(GDEXTENSION_VARIANT_TYPE_INT)(&position, &first);
        store(&issue, "path", &path);
        store(&issue, "line", &position);
        store(&issue, "column", &position);
        store(&issue, "message", &message);
        append(&errors, &issue);
        store(&validation, "errors", &errors);
        godot.destroy_variant(&position);
        godot.destroy_variant(&path);
        godot.destroy_variant(&message);
        godot.destroy_variant(&issue);
        godot.destroy_variant(&errors);
    }

    godot.type_from_variant(GDEXTENSION_VARIANT_TYPE_DICTIONARY)(result, &validation);
    godot.destroy_variant(&validation);
}

static int script_event(const ScriptSource *source, GDExtensionConstStringNamePtr method)
{
    for (size_t i = 0; i < EVENT_COUNT; i++) {
        if (!(source->events & (1 << i))) {
            continue;
        }
        GDExtensionBool equal;
        godot.names_equal(method, &event_names[i], &equal);
        if (equal) {
            return (int)i;
        }
    }
    return -1;
}

static GDExtensionObjectPtr instance_owner(GDExtensionScriptInstanceDataPtr data)
{
    const AttachedInstance *instance = data;
    return goose_host_object(instance->owner);
}

static GDExtensionObjectPtr instance_script(GDExtensionScriptInstanceDataPtr data)
{
    return ((const AttachedInstance *)data)->script;
}

static GDExtensionScriptLanguagePtr instance_language(GDExtensionScriptInstanceDataPtr data)
{
    return language;
}

static GDExtensionBool instance_has_method(GDExtensionScriptInstanceDataPtr data, GDExtensionConstStringNamePtr name)
{
    return script_event(((const AttachedInstance *)data)->source, name) >= 0;
}

static void instance_call(GDExtensionScriptInstanceDataPtr data, GDExtensionConstStringNamePtr method,
    const GDExtensionConstVariantPtr *args, GDExtensionInt count, GDExtensionVariantPtr result,
    GDExtensionCallError *error)
{
    const AttachedInstance *instance = data;
    const int event = script_event(instance->source, method);
    if (event < 0) {
        error->error = GDEXTENSION_CALL_ERROR_INVALID_METHOD;
        return;
    }
    const bool has_delta = event == PROCESS || event == PHYSICS_PROCESS;
    const bool has_input = event == INPUT || event == UNHANDLED_INPUT;
    const int expected = has_delta || has_input;
    if (count != expected) {
        error->error = count < expected ? GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS : GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS;
        error->expected = expected;
        return;
    }
    double delta = 0;
    if (expected) {
        const GDExtensionVariantType kind = has_delta ? GDEXTENSION_VARIANT_TYPE_FLOAT : GDEXTENSION_VARIANT_TYPE_OBJECT;
        if (godot.variant_type(args[0]) != kind) {
            error->error = GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;
            error->argument = 0;
            error->expected = kind;
            return;
        }
        if (has_delta) {
            godot.type_from_variant(kind)(&delta, (void *)args[0]);
        }
    }
    error->error = GDEXTENSION_CALL_OK;
    goose_host_lifecycle(instance->source->id, instance->owner, event, delta, has_input ? args[0] : NULL);
}

static const GDExtensionScriptInstanceInfo3 script_instance = {
    .get_owner_func = instance_owner,
    .get_script_func = instance_script,
    .get_language_func = instance_language,
    .has_method_func = instance_has_method,
    .call_func = instance_call,
    .free_func = free,
};

static void *instantiate_script(const ScriptObject *script, GDExtensionObjectPtr owner)
{
    AttachedInstance *instance = calloc(1, sizeof(*instance));
    if (!instance) {
        return NULL;
    }
    instance->source = script->source;
    instance->script = script->object;
    instance->owner = godot.get_instance_id(owner);
    return create_script_instance(&script_instance, instance);
}

static void forget_initial_reference(GDExtensionObjectPtr object)
{
    GDExtensionBool last;
    godot.ptrcall(release_ref, object, NULL, &last);
    if (last) {
        godot.destroy_object(object);
    }
}

static void load_script(GDExtensionTypePtr ret, GDExtensionConstStringPtr path)
{
    const ScriptSource *source = find_source(path);
    if (!source) {
        int64_t not_found = 7; // ERR_FILE_NOT_FOUND
        godot.variant_from_type(GDEXTENSION_VARIANT_TYPE_INT)(ret, &not_found);
        return;
    }
    constructed_script = NULL;
    GDExtensionObjectPtr object = godot.construct(&helpers[SCRIPT].name);
    ScriptObject *script = constructed_script;
    constructed_script = NULL;
    if (!object || !script) {
        godot.new_nil(ret);
        return;
    }
    script->source = source;
    GodotVariant path_value, code;
    godot.variant_from_type(GDEXTENSION_VARIANT_TYPE_STRING)(&path_value, (void *)path);
    const GDExtensionConstVariantPtr args[] = { &path_value };
    GDExtensionCallError error;
    godot.call(read_file, NULL, args, 1, &code, &error);
    godot.destroy_string(&script->code);
    if (error.error == GDEXTENSION_CALL_OK && godot.variant_type(&code) == GDEXTENSION_VARIANT_TYPE_STRING) {
        godot.type_from_variant(GDEXTENSION_VARIANT_TYPE_STRING)(&script->code, &code);
    } else {
        copy_builtin(GDEXTENSION_VARIANT_TYPE_STRING, &script->code, (void *)&source->compiled_source);
    }
    godot.destroy_variant(&code);
    godot.destroy_variant(&path_value);
    godot.variant_from_type(GDEXTENSION_VARIANT_TYPE_OBJECT)(ret, &object);
    forget_initial_reference(object);
}

static void call_virtual(GDExtensionClassInstancePtr data, GDExtensionConstStringNamePtr name,
    void *userdata, const GDExtensionConstTypePtr *args, GDExtensionTypePtr ret)
{
    const ScriptVirtual *method = userdata;
    const char *key = method->name;

    if (strcmp(key, "_get_recognized_extensions") == 0) {
        recognized_extensions(ret);
    } else if (strcmp(key, "_get_name") == 0) {
        godot.new_string(ret, "Goose");
    } else if (strcmp(key, "_get_type") == 0) {
        godot.new_string(ret, helpers[SCRIPT].class_name);
    } else if (strcmp(key, "_get_resource_type") == 0) {
        godot.new_string(ret, find_source(args[0]) ? helpers[SCRIPT].class_name : "");
    } else if (strcmp(key, "_recognize_path") == 0 || strcmp(key, "_exists") == 0) {
        *(GDExtensionBool *)ret = find_source(args[0]) != NULL;
    } else if (strcmp(key, "_get_resource_uid") == 0) {
        *(int64_t *)ret = -1;
    } else if (strcmp(key, "_get_extension") == 0) {
        godot.new_string(ret, "goose");
    } else if (strcmp(key, "_validate") == 0) {
        validate_source(ret, args);
    } else if (strcmp(key, "_handles_type") == 0) {
        GodotStringName script;
        godot.new_name(&script, "Script", false);
        godot.names_equal(args[0], &script, ret);
        if (!*(GDExtensionBool *)ret) {
            godot.names_equal(args[0], &helpers[SCRIPT].name, ret);
        }
        godot.destroy_name(&script);
    } else if (strcmp(key, "_load") == 0) {
        load_script(ret, args[0]);
    } else if (debug_frame && strcmp(key, "_debug_get_stack_level_count") == 0) {
        *(int64_t *)ret = 1;
    } else if (debug_frame && strcmp(key, "_debug_get_error") == 0) {
        godot.new_string(ret, "Goose breakpoint");
    } else if (debug_frame && strcmp(key, "_debug_get_stack_level_line") == 0) {
        *(int64_t *)ret = debug_frame->line;
    } else if (debug_frame && strcmp(key, "_debug_get_stack_level_source") == 0) {
        copy_builtin(GDEXTENSION_VARIANT_TYPE_STRING, ret, (void *)&debug_frame->source);
    } else if (debug_frame && strcmp(key, "_debug_get_stack_level_function") == 0) {
        copy_builtin(GDEXTENSION_VARIANT_TYPE_STRING, ret, (void *)&debug_frame->scope);
    } else if (debug_frame && debug_frame->locals && strcmp(key, "_debug_get_stack_level_locals") == 0) {
        godot.type_from_variant(GDEXTENSION_VARIANT_TYPE_DICTIONARY)(ret, (void *)debug_frame->locals);
    } else {
        ScriptObject *script = data;
        if (!script || !script->source) {
            default_result(method->result, ret);
        } else if (strcmp(key, "_has_source_code") == 0) {
            *(GDExtensionBool *)ret = true;
        } else if (strcmp(key, "_is_valid") == 0) {
            *(GDExtensionBool *)ret = source_matches(script->source, &script->code);
        } else if (strcmp(key, "_can_instantiate") == 0) {
            *(GDExtensionBool *)ret = !in_editor && source_matches(script->source, &script->code);
        } else if (strcmp(key, "_get_instance_base_type") == 0) {
            copy_builtin(GDEXTENSION_VARIANT_TYPE_STRING_NAME, ret, (void *)&script->source->base);
        } else if (strcmp(key, "_get_source_code") == 0) {
            copy_builtin(GDEXTENSION_VARIANT_TYPE_STRING, ret, &script->code);
        } else if (strcmp(key, "_set_source_code") == 0) {
            godot.destroy_string(&script->code);
            copy_builtin(GDEXTENSION_VARIANT_TYPE_STRING, &script->code, (void *)args[0]);
        } else if (strcmp(key, "_get_language") == 0) {
            *(GDExtensionObjectPtr *)ret = language;
        } else if (strcmp(key, "_has_method") == 0) {
            *(GDExtensionBool *)ret = script_event(script->source, args[0]) >= 0;
        } else if (strcmp(key, "_instance_create") == 0) {
            *(void **)ret = instantiate_script(script, *(GDExtensionObjectPtr const *)args[0]);
        } else if (strcmp(key, "_placeholder_instance_create") == 0) {
            *(void **)ret = create_placeholder(language, script->object, *(GDExtensionObjectPtr const *)args[0]);
        } else {
            default_result(method->result, ret);
        }
    }
}

static void *find_virtual(void *userdata, GDExtensionConstStringNamePtr name, uint32_t hash)
{
    const HelperClass *helper = userdata;
    for (size_t i = 0; i < helper->virtual_count; i++) {
        const ScriptVirtual *method = &helper->virtuals[i];
        if (method->hash == hash) {
            GodotStringName candidate;
            GDExtensionBool equal;
            godot.new_name(&candidate, method->name, false);
            godot.names_equal(name, &candidate, &equal);
            godot.destroy_name(&candidate);
            if (equal) {
                return (void *)method;
            }
        }
    }
    return NULL;
}

static GDExtensionObjectPtr create_helper(void *userdata, GDExtensionBool postinitialize)
{
    HelperClass *helper = userdata;
    GDExtensionObjectPtr object = godot.construct(&helper->parent);
    if (!object) {
        return NULL;
    }
    ScriptObject *script = calloc(1, sizeof(*script));
    if (!script) {
        godot.destroy_object(object);
        return NULL;
    }
    script->object = object;
    godot.new_string(&script->code, "");
    godot.set_instance(object, &helper->name, script);
    if (postinitialize) {
        const int64_t what = 0;
        const GDExtensionBool reversed = false;
        const GDExtensionConstTypePtr args[] = { &what, &reversed };
        godot.ptrcall(notice, object, args, NULL);
    }
    if (helper == &helpers[SCRIPT]) {
        constructed_script = script;
    }
    return object;
}

static void free_helper(void *userdata, GDExtensionClassInstancePtr instance)
{
    if (instance) {
        ScriptObject *script = instance;
        godot.destroy_string(&script->code);
        free(script);
    }
}

static GDExtensionObjectPtr singleton(const char *class_name)
{
    GodotStringName name;
    godot.new_name(&name, class_name, false);
    GDExtensionObjectPtr object = godot.get_singleton(&name);
    godot.destroy_name(&name);
    return object;
}

static void object_call(GDExtensionMethodBindPtr method, GDExtensionObjectPtr receiver, GDExtensionObjectPtr object)
{
    GodotVariant argument, result;
    godot.variant_from_type(GDEXTENSION_VARIANT_TYPE_OBJECT)(&argument, &object);
    const GDExtensionConstVariantPtr args[] = {&argument};
    GDExtensionCallError error;
    godot.call(method, receiver, args, 1, &result, &error);
    godot.destroy_variant(&result);
    godot.destroy_variant(&argument);
}

bool goose_scripts_start(GDExtensionInterfaceGetProcAddress lookup, GDExtensionClassLibraryPtr owner, bool editor)
{
#ifndef GOOSE_SCRIPT_DEBUG
    if (!sources) {
        return true;
    }
#endif
    library = owner;
    in_editor = editor;
    create_script_instance = (GDExtensionInterfaceScriptInstanceCreate3)lookup("script_instance_create3");
    create_placeholder = (GDExtensionInterfacePlaceHolderScriptInstanceCreate)lookup("placeholder_script_instance_create");
    notice = goose_host_method("Object", "notification", 4023243586);
    release_ref = goose_host_method("RefCounted", "unreference", 2240911060);
    read_file = goose_host_method("FileAccess", "get_file_as_string", 1703090593);
    GDExtensionMethodBindPtr register_language = goose_host_method("Engine", "register_script_language", 1850254898);
    unregister_language = goose_host_method("Engine", "unregister_script_language", 1850254898);
    GDExtensionMethodBindPtr add_loader = goose_host_method("ResourceLoader", "add_resource_format_loader", 2896595483);
    remove_loader = goose_host_method("ResourceLoader", "remove_resource_format_loader", 405397102);
    engine = singleton("Engine");
    resource_loader = singleton("ResourceLoader");
    if (!create_script_instance || !create_placeholder || !notice || !release_ref || !read_file ||
        !register_language || !unregister_language || !add_loader || !remove_loader || !engine || !resource_loader) {
        return false;
    }
    for (size_t i = 0; i < sizeof(helpers) / sizeof(helpers[0]); i++) {
        HelperClass *helper = &helpers[i];
        godot.new_name(&helper->name, helper->class_name, false);
        godot.new_name(&helper->parent, helper->parent_name, false);
        const GDExtensionClassCreationInfo6 info = {
            .is_exposed = true, .class_userdata = helper,
            .create_instance_func = create_helper, .free_instance_func = free_helper,
            .get_virtual_call_data_func = find_virtual, .call_virtual_with_data_func = call_virtual,
        };
        godot.register_class(library, &helper->name, &helper->parent, &info);
    }
    for (size_t i = 0; i < EVENT_COUNT; i++) {
        if (goose_event_names[i]) {
            godot.new_name(&event_names[i], goose_event_names[i], false);
        }
    }
    enabled = true;
    language = godot.construct(&helpers[LANGUAGE].name);
    loader = godot.construct(&helpers[LOADER].name);
    if (!language || !loader) {
        return false;
    }
    object_call(register_language, engine, language);
    object_call(add_loader, resource_loader, loader);
    forget_initial_reference(loader);
    return true;
}

uint8_t goose_scripts_debug_point(GooseBytes source, int64_t line, GooseBytes scope, uint64_t locals, uint8_t force)
{
    if (!language || debug_frame || !goose_host_running() || line < 1 || source.len == 0) {
        return false;
    }
    GDExtensionObjectPtr debugger = singleton("EngineDebugger");
    GDExtensionMethodBindPtr is_active = goose_host_method("EngineDebugger", "is_active", 2240911060);
    GDExtensionMethodBindPtr check = goose_host_method("EngineDebugger", "is_breakpoint", 921227809);
    GDExtensionMethodBindPtr debug = goose_host_method("EngineDebugger", "script_debug", 2442343672);
    if (!debugger || !is_active || !check || !debug) {
        return false;
    }
    GDExtensionBool active = false;
    godot.ptrcall(is_active, debugger, NULL, &active);
    if (!active) {
        return false;
    }
    if (!force) {
        GodotStringName path;
        godot.new_name_bytes(&path, (const char *)source.data, source.len);
        const GDExtensionConstTypePtr args[] = { &line, &path };
        GDExtensionBool found = false;
        godot.ptrcall(check, debugger, args, &found);
        godot.destroy_name(&path);
        if (!found) {
            return false;
        }
    }
    DebugFrame frame = { .locals = goose_value_lookup(locals), .line = line };
    if (frame.locals && godot.variant_type(frame.locals) != GDEXTENSION_VARIANT_TYPE_DICTIONARY) {
        return false;
    }
    godot.new_string_bytes(&frame.source, (const char *)source.data, source.len);
    godot.new_string_bytes(&frame.scope, (const char *)scope.data, scope.len);
    debug_frame = &frame;
    GodotVariant language_value, continue_value, error_value, result;
    GDExtensionBool can_continue = true, is_error = false;
    godot.variant_from_type(GDEXTENSION_VARIANT_TYPE_OBJECT)(&language_value, &language);
    godot.variant_from_type(GDEXTENSION_VARIANT_TYPE_BOOL)(&continue_value, &can_continue);
    godot.variant_from_type(GDEXTENSION_VARIANT_TYPE_BOOL)(&error_value, &is_error);
    const GDExtensionConstVariantPtr args[] = { &language_value, &continue_value, &error_value };
    GDExtensionCallError error;
    godot.call(debug, debugger, args, 3, &result, &error);
    godot.destroy_variant(&result);
    godot.destroy_variant(&error_value);
    godot.destroy_variant(&continue_value);
    godot.destroy_variant(&language_value);
    debug_frame = NULL;
    godot.destroy_string(&frame.scope);
    godot.destroy_string(&frame.source);
    return error.error == GDEXTENSION_CALL_OK;
}

void goose_scripts_stop(void)
{
    if (enabled) {
        if (loader) {
            object_call(remove_loader, resource_loader, loader);
            loader = NULL;
        }
        if (language) {
            object_call(unregister_language, engine, language);
            godot.destroy_object(language);
            language = NULL;
        }
        for (size_t i = sizeof(helpers) / sizeof(helpers[0]); i > 0; i--) {
            HelperClass *helper = &helpers[i - 1];
            godot.unregister_class(library, &helper->name);
            godot.destroy_name(&helper->parent);
            godot.destroy_name(&helper->name);
        }
        for (size_t i = 0; i < EVENT_COUNT; i++) {
            if (goose_event_names[i]) {
                godot.destroy_name(&event_names[i]);
            }
        }
        enabled = false;
    }
    while (sources) {
        ScriptSource *source = sources;
        sources = source->next;
        godot.destroy_string(&source->compiled_source);
        godot.destroy_name(&source->base);
        free(source);
    }
}
