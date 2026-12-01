#include <stdlib.h>

#include "host.h"

extern void goose_init(int argc, char **argv);
extern void goose_exit(void);
extern uint8_t goose_project_register(void);
extern void goose_project_event(int64_t class_id, uint64_t object_id, int64_t event,
    double delta, int64_t method);

enum { READY, PROCESS, PHYSICS_PROCESS, EXIT_TREE, METHOD };
enum { PROPERTY_USAGE_DEFAULT = 6 };

typedef struct Class Class;
typedef struct Method Method;

typedef struct {
    Class *definition;
    uint64_t id;
    GodotVariant properties[];
} Instance;

struct Method {
    Method *next;
    GodotStringName name;
    int64_t id;
    GDExtensionVariantType argument, result;
    bool deferred;
};

struct Class {
    Class *next;
    Method *methods;
    GodotStringName name, base;
    int64_t id, events;
    size_t property_count;
    GDExtensionPropertyInfo *properties;
    GodotVariant *defaults;
};

static GOOSE_THREAD_LOCAL bool scene_thread;
static bool in_editor, registered, entering, defining;
static Class *classes;
static GDExtensionClassLibraryPtr library;
static GDExtensionInterfaceGetProcAddress lookup_api;
static GDExtensionMethodBindPtr notification, call_deferred, get_property;
static GodotStringName empty_name, argument_name, virtual_names[4];
static GodotString empty_string;
static GDExtensionConstVariantPtr current_argument;
static GDExtensionVariantPtr current_result;

void goose_host_error(const char *message)
{
    godot.print_error(message, __func__, __FILE__, __LINE__, false);
}

bool goose_host_running(void)
{
    return scene_thread && registered && !in_editor;
}

bool goose_host_enter(void)
{
    if (!goose_host_running() || entering) {
        return false;
    }
    entering = true;
    return true;
}

void goose_host_leave(void)
{
    current_argument = NULL;
    current_result = NULL;
    entering = false;
}

GDExtensionObjectPtr goose_host_object(uint64_t id)
{
    return id ? godot.get_instance(id) : NULL;
}

GDExtensionMethodBindPtr goose_host_method(const char *class_name, const char *name, uint32_t hash)
{
    return goose_godot_bind(class_name, name, hash);
}

static bool names_match(GDExtensionConstStringNamePtr left, GDExtensionConstStringNamePtr right)
{
    GDExtensionBool equal;
    godot.names_equal(left, right, &equal);
    return equal;
}

static Class *find_class(int64_t id)
{
    for (Class *definition = classes; definition; definition = definition->next) {
        if (definition->id == id) {
            return definition;
        }
    }
    return NULL;
}

static Instance *make_instance(Class *definition, GDExtensionObjectPtr object)
{
    Instance *instance = calloc(1, sizeof(*instance) + definition->property_count * sizeof(GodotVariant));
    if (!instance) {
        return NULL;
    }
    instance->definition = definition;
    instance->id = godot.get_instance_id(object);
    for (size_t i = 0; i < definition->property_count; i++) {
        godot.copy_variant(&instance->properties[i], &definition->defaults[i]);
    }
    return instance;
}

static GDExtensionObjectPtr create_instance(void *userdata, GDExtensionBool postinitialize)
{
    Class *definition = userdata;
    GDExtensionObjectPtr object = godot.construct(&definition->base);
    if (!object) {
        return NULL;
    }
    Instance *instance = make_instance(definition, object);
    if (!instance) {
        goose_host_error("Could not allocate Goose class instance");
        return NULL;
    }
    godot.set_instance(object, &definition->name, instance);
    if (postinitialize) {
        const int64_t postinitialize_event = 0;
        const GDExtensionBool reversed = false;
        const GDExtensionConstTypePtr args[] = { &postinitialize_event, &reversed };
        godot.ptrcall(notification, object, args, NULL);
    }
    return object;
}

static void free_instance(void *userdata, GDExtensionClassInstancePtr object)
{
    Instance *instance = object;
    for (size_t i = 0; i < instance->definition->property_count; i++) {
        godot.destroy_variant(&instance->properties[i]);
    }
    free(instance);
}

static const GDExtensionPropertyInfo *list_properties(GDExtensionClassInstancePtr object, uint32_t *count)
{
    const Instance *instance = object;
    *count = (uint32_t)instance->definition->property_count;
    return instance->definition->properties;
}

static GodotVariant *find_property(Instance *instance, GDExtensionConstStringNamePtr name)
{
    for (size_t i = 0; i < instance->definition->property_count; i++) {
        if (names_match(name, instance->definition->properties[i].name)) {
            return &instance->properties[i];
        }
    }
    return NULL;
}

static GDExtensionBool get_property_value(GDExtensionClassInstancePtr object,
    GDExtensionConstStringNamePtr name, GDExtensionVariantPtr value)
{
    const GodotVariant *property = find_property(object, name);
    if (!property) {
        return false;
    }
    godot.copy_variant(value, property);
    return true;
}

static GDExtensionBool set_property_value(GDExtensionClassInstancePtr object,
    GDExtensionConstStringNamePtr name, GDExtensionConstVariantPtr value)
{
    GodotVariant *property = find_property(object, name);
    if (!property || godot.variant_type(value) != godot.variant_type(property)) {
        return false;
    }
    godot.destroy_variant(property);
    godot.copy_variant(property, value);
    return true;
}

static void dispatch(const Instance *instance, int64_t event, double delta, int64_t method)
{
    // User callbacks may remove the object. Read the instance before entering Goose.
    goose_project_event(instance->definition->id, instance->id, event, delta, method);
}

static void lifecycle(const Instance *instance, int64_t event, double delta)
{
    if (goose_host_enter()) {
        dispatch(instance, event, delta, 0);
        goose_host_leave();
    }
}

static void ready(GDExtensionClassInstancePtr instance, const GDExtensionConstTypePtr *args, GDExtensionTypePtr ret)
{
    lifecycle(instance, READY, 0);
}

static void process(GDExtensionClassInstancePtr instance, const GDExtensionConstTypePtr *args, GDExtensionTypePtr ret)
{
    lifecycle(instance, PROCESS, *(const double *)args[0]);
}

static void physics(GDExtensionClassInstancePtr instance, const GDExtensionConstTypePtr *args, GDExtensionTypePtr ret)
{
    lifecycle(instance, PHYSICS_PROCESS, *(const double *)args[0]);
}

static void exit_tree(GDExtensionClassInstancePtr instance, const GDExtensionConstTypePtr *args, GDExtensionTypePtr ret)
{
    lifecycle(instance, EXIT_TREE, 0);
}

static GDExtensionClassCallVirtual get_virtual(void *userdata, GDExtensionConstStringNamePtr name, uint32_t hash)
{
    const Class *definition = userdata;
    static const GDExtensionClassCallVirtual callbacks[] = {ready, process, physics, exit_tree};
    static const uint32_t hashes[] = {3218959716, 373806689, 373806689, 3218959716};
    for (size_t i = 0; i < sizeof(callbacks) / sizeof(callbacks[0]); i++) {
        if ((definition->events & (1 << i)) && hash == hashes[i] && names_match(name, &virtual_names[i])) {
            return callbacks[i];
        }
    }
    return NULL;
}

static void deferred_call(const Instance *instance, const Method *method,
    const GDExtensionConstVariantPtr *args, GDExtensionInt count)
{
    GDExtensionObjectPtr owner = goose_host_object(instance->id);
    if (owner) {
        GodotVariant method_name, result;
        godot.variant_from_type(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&method_name, (void *)&method->name);
        const GDExtensionConstVariantPtr deferred_args[] = {&method_name, count ? args[0] : NULL};
        GDExtensionCallError error;
        godot.call(call_deferred, owner, deferred_args, count + 1, &result, &error);
        godot.destroy_variant(&result);
        godot.destroy_variant(&method_name);
    }
}

static void call_registered_method(void *userdata, GDExtensionClassInstancePtr object,
    const GDExtensionConstVariantPtr *args, GDExtensionInt count, GDExtensionVariantPtr result,
    GDExtensionCallError *error)
{
    const Method *method = userdata;
    const GDExtensionInt expected = method->argument != GDEXTENSION_VARIANT_TYPE_NIL;
    if (count != expected) {
        error->error = count < expected ? GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS : GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS;
        error->expected = (int32_t)expected;
        return;
    }
    if (expected && godot.variant_type(args[0]) != method->argument) {
        error->error = GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;
        error->argument = 0;
        error->expected = method->argument;
        return;
    }
    error->error = GDEXTENSION_CALL_OK;
    if (goose_host_enter()) {
        current_argument = count ? args[0] : NULL;
        current_result = result;
        dispatch(object, METHOD, 0, method->id);
        goose_host_leave();
    } else if (method->deferred && goose_host_running() && entering) {
        deferred_call(object, method, args, count);
    }
}

static void ptrcall_registered_method(void *userdata, GDExtensionClassInstancePtr object,
    const GDExtensionConstTypePtr *args, GDExtensionTypePtr ret)
{
    const Method *method = userdata;
    const bool has_arg = method->argument != GDEXTENSION_VARIANT_TYPE_NIL;
    GodotVariant argument, result;
    if (has_arg) {
        godot.variant_from_type(method->argument)(&argument, (void *)args[0]);
    }
    godot.new_nil(&result);
    const GDExtensionConstVariantPtr variant_args[] = { &argument };
    GDExtensionCallError error;
    call_registered_method(userdata, object, variant_args, has_arg, &result, &error);
    if (method->result != GDEXTENSION_VARIANT_TYPE_NIL) {
        if (godot.variant_type(&result) == method->result) {
            godot.type_from_variant(method->result)(ret, &result);
        } else if (method->result == GDEXTENSION_VARIANT_TYPE_INT) {
            *(int64_t *)ret = 0;
        } else if (method->result == GDEXTENSION_VARIANT_TYPE_BOOL) {
            *(GDExtensionBool *)ret = false;
        }
    }
    godot.destroy_variant(&result);
    if (has_arg) {
        godot.destroy_variant(&argument);
    }
}

uint8_t goose_host_define_class(int64_t id, GooseBytes name, GooseBytes base, int64_t events)
{
    if (!defining || find_class(id) || name.len == 0 || base.len == 0 || (events & ~15)) {
        return false;
    }
    Class *definition = calloc(1, sizeof(*definition));
    if (!definition) {
        return false;
    }
    godot.new_name_bytes(&definition->name, (const char *)name.data, name.len);
    godot.new_name_bytes(&definition->base, (const char *)base.data, base.len);
    definition->id = id;
    definition->events = events;
    definition->next = classes;
    classes = definition;
    const GDExtensionClassCreationInfo6 info = {
        .is_exposed = true,
        .class_userdata = definition,
        .create_instance_func = create_instance,
        .free_instance_func = free_instance,
        .get_virtual_func = get_virtual,
        .get_property_list_func = list_properties,
        .get_func = get_property_value,
        .set_func = set_property_value,
    };
    godot.register_class(library, &definition->name, &definition->base, &info);
    return true;
}

static GDExtensionPropertyInfo property_info(GDExtensionVariantType type, GodotStringName *name)
{
    return (GDExtensionPropertyInfo){
        .type = type, .name = name, .class_name = &empty_name,
        .hint_string = &empty_string, .usage = PROPERTY_USAGE_DEFAULT,
    };
}

uint8_t goose_host_define_method(int64_t class_id, int64_t id, GooseBytes name,
    uint8_t arg, uint8_t result_type, uint8_t deferred)
{
    Class *definition = defining ? find_class(class_id) : NULL;
    if (!definition || name.len == 0 || (arg != GDEXTENSION_VARIANT_TYPE_NIL && arg != GDEXTENSION_VARIANT_TYPE_INT) ||
        (result_type != GDEXTENSION_VARIANT_TYPE_NIL && result_type != GDEXTENSION_VARIANT_TYPE_INT && result_type != GDEXTENSION_VARIANT_TYPE_BOOL) ||
        (deferred && result_type != GDEXTENSION_VARIANT_TYPE_NIL)) {
        return false;
    }
    Method *method = calloc(1, sizeof(*method));
    if (!method) {
        return false;
    }
    godot.new_name_bytes(&method->name, (const char *)name.data, name.len);
    method->id = id;
    method->argument = arg;
    method->result = result_type;
    method->deferred = deferred;
    method->next = definition->methods;
    definition->methods = method;
    GDExtensionPropertyInfo argument = property_info(arg, &argument_name);
    GDExtensionPropertyInfo result = property_info(result_type, &empty_name);
    GDExtensionClassMethodArgumentMetadata int_metadata = GDEXTENSION_METHOD_ARGUMENT_METADATA_INT_IS_INT64;
    const GDExtensionClassMethodInfo info = {
        .name = &method->name, .method_userdata = method,
        .call_func = call_registered_method, .ptrcall_func = ptrcall_registered_method,
        .method_flags = GDEXTENSION_METHOD_FLAG_NORMAL,
        .has_return_value = result_type != GDEXTENSION_VARIANT_TYPE_NIL, .return_value_info = &result,
        .return_value_metadata = result_type == GDEXTENSION_VARIANT_TYPE_INT ? int_metadata : GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE,
        .argument_count = arg != GDEXTENSION_VARIANT_TYPE_NIL, .arguments_info = &argument,
        .arguments_metadata = &int_metadata,
    };
    godot.register_method(library, &definition->name, &info);
    return true;
}

uint8_t goose_host_define_int_property(int64_t class_id, GooseBytes name, int64_t value,
    int64_t hint, GooseBytes hint_string)
{
    Class *definition = defining ? find_class(class_id) : NULL;
    if (!definition || name.len == 0) {
        return false;
    }
    const size_t count = definition->property_count;
    GDExtensionPropertyInfo *infos = realloc(definition->properties, (count + 1) * sizeof(*infos));
    if (!infos) {
        return false;
    }
    definition->properties = infos;
    GodotVariant *defaults = realloc(definition->defaults, (count + 1) * sizeof(*defaults));
    if (!defaults) {
        return false;
    }
    definition->defaults = defaults;
    GodotStringName *property = malloc(sizeof(*property));
    GodotString *hint_text = malloc(sizeof(*hint_text));
    if (!property || !hint_text) {
        free(property);
        free(hint_text);
        return false;
    }
    godot.new_name_bytes(property, (const char *)name.data, name.len);
    godot.new_string_bytes(hint_text, (const char *)hint_string.data, hint_string.len);
    infos[count] = property_info(GDEXTENSION_VARIANT_TYPE_INT, property);
    infos[count].hint = (uint32_t)hint;
    infos[count].hint_string = hint_text;
    godot.variant_from_type(GDEXTENSION_VARIANT_TYPE_INT)(&defaults[count], &value);
    definition->property_count++;
    return true;
}

uint8_t goose_host_define_signal(int64_t class_id, GooseBytes name, uint8_t arg)
{
    const Class *definition = defining ? find_class(class_id) : NULL;
    if (!definition || name.len == 0 || (arg != GDEXTENSION_VARIANT_TYPE_NIL && arg != GDEXTENSION_VARIANT_TYPE_INT)) {
        return false;
    }
    GodotStringName signal;
    godot.new_name_bytes(&signal, (const char *)name.data, name.len);
    GDExtensionPropertyInfo argument = property_info(arg, &argument_name);
    godot.register_signal(library, &definition->name, &signal, &argument, arg != GDEXTENSION_VARIANT_TYPE_NIL);
    godot.destroy_name(&signal);
    return true;
}

int64_t goose_host_argument_int(void)
{
    int64_t value = 0;
    if (current_argument && godot.variant_type(current_argument) == GDEXTENSION_VARIANT_TYPE_INT) {
        godot.type_from_variant(GDEXTENSION_VARIANT_TYPE_INT)(&value, (void *)current_argument);
    }
    return value;
}

void goose_host_return_int(int64_t value)
{
    if (current_result) {
        godot.variant_from_type(GDEXTENSION_VARIANT_TYPE_INT)(current_result, &value);
    }
}

void goose_host_return_bool(uint8_t value)
{
    if (current_result) {
        godot.variant_from_type(GDEXTENSION_VARIANT_TYPE_BOOL)(current_result, &value);
    }
}

int64_t goose_host_get_int_property(uint64_t id, GooseBytes name)
{
    GDExtensionObjectPtr owner = goose_host_object(id);
    int64_t value = 0;
    if (owner) {
        GodotStringName key;
        GodotVariant arg, result;
        godot.new_name_bytes(&key, (const char *)name.data, name.len);
        godot.variant_from_type(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&arg, &key);
        const GDExtensionConstVariantPtr args[] = { &arg };
        GDExtensionCallError error;
        godot.call(get_property, owner, args, 1, &result, &error);
        if (error.error == GDEXTENSION_CALL_OK && godot.variant_type(&result) == GDEXTENSION_VARIANT_TYPE_INT) {
            godot.type_from_variant(GDEXTENSION_VARIANT_TYPE_INT)(&value, &result);
        }
        godot.destroy_variant(&result);
        godot.destroy_variant(&arg);
        godot.destroy_name(&key);
    }
    return value;
}

static void initialize(void *userdata, GDExtensionInitializationLevel level)
{
    if (level != GDEXTENSION_INITIALIZATION_SCENE || !goose_godot_load_api(lookup_api)) {
        return;
    }
    notification = goose_host_method("Object", "notification", 4023243586);
    call_deferred = goose_host_method("Object", "call_deferred", 3400424181);
    get_property = goose_host_method("Object", "get", 2760726917);
    GDExtensionMethodBindPtr editor_hint = goose_host_method("Engine", "is_editor_hint", 36873697);
    GodotStringName engine_name;
    godot.new_name(&engine_name, "Engine", false);
    GDExtensionObjectPtr engine = godot.get_singleton(&engine_name);
    godot.destroy_name(&engine_name);
    if (!notification || !call_deferred || !get_property || !editor_hint || !engine) {
        goose_host_error("Could not load the Goose project host methods");
        return;
    }
    GDExtensionBool editor;
    godot.ptrcall(editor_hint, engine, NULL, &editor);
    in_editor = editor;
    scene_thread = true;
    godot.new_name(&empty_name, "", false);
    godot.new_name(&argument_name, "value", false);
    godot.new_string(&empty_string, "");
    static const char *events[] = {"_ready", "_process", "_physics_process", "_exit_tree"};
    for (size_t i = 0; i < sizeof(events) / sizeof(events[0]); i++) {
        godot.new_name(&virtual_names[i], events[i], false);
    }
    goose_init(0, NULL);
    registered = true;
    defining = true;
    const bool success = goose_project_register();
    defining = false;
    if (!success) {
        goose_host_error("Goose project registration failed");
    }
}

static void deinitialize(void *userdata, GDExtensionInitializationLevel level)
{
    if (level != GDEXTENSION_INITIALIZATION_SCENE || !registered) {
        return;
    }
    registered = false;
    while (classes) {
        Class *definition = classes;
        classes = definition->next;
        godot.unregister_class(library, &definition->name);
        while (definition->methods) {
            Method *method = definition->methods;
            definition->methods = method->next;
            godot.destroy_name(&method->name);
            free(method);
        }
        for (size_t i = 0; i < definition->property_count; i++) {
            godot.destroy_variant(&definition->defaults[i]);
            godot.destroy_name(definition->properties[i].name);
            godot.destroy_string(definition->properties[i].hint_string);
            free(definition->properties[i].name);
            free(definition->properties[i].hint_string);
        }
        free(definition->defaults);
        free(definition->properties);
        godot.destroy_name(&definition->base);
        godot.destroy_name(&definition->name);
        free(definition);
    }
    for (size_t i = 0; i < sizeof(virtual_names) / sizeof(virtual_names[0]); i++) {
        godot.destroy_name(&virtual_names[i]);
    }
    godot.destroy_string(&empty_string);
    godot.destroy_name(&argument_name);
    godot.destroy_name(&empty_name);
    goose_exit();
    scene_thread = false;
}

GOOSE_EXTENSION_EXPORT GDExtensionBool goose_project_init(GDExtensionInterfaceGetProcAddress lookup,
    GDExtensionClassLibraryPtr class_library, GDExtensionInitialization *initialization)
{
    lookup_api = lookup;
    library = class_library;
    *initialization = (GDExtensionInitialization){
        .minimum_initialization_level = GDEXTENSION_INITIALIZATION_SCENE,
        .initialize = initialize,
        .deinitialize = deinitialize,
    };
    return true;
}
