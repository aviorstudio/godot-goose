#include <stdlib.h>

#include "host.h"

extern void goose_init(int argc, char **argv);
extern void goose_exit(void);
extern uint8_t goose_project_register(void);
extern void goose_project_event(int64_t class_id, uint64_t object_id, int64_t event,
    double delta, int64_t method);

const char *const goose_event_names[EVENT_COUNT] = {
    [READY] = "_ready", [PROCESS] = "_process", [PHYSICS_PROCESS] = "_physics_process",
    [EXIT_TREE] = "_exit_tree", [ENTER_TREE] = "_enter_tree", [INPUT] = "_input",
    [DRAW] = "_draw", [UNHANDLED_INPUT] = "_unhandled_input",
};
enum { PROPERTY_USAGE_DEFAULT = 6, PROPERTY_USAGE_GROUP = 64, PROPERTY_USAGE_NIL_IS_VARIANT = 131072 };
enum { ANY_VARIANT = 255 };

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
    GDExtensionVariantType result;
    uint8_t arguments[GOOSE_MAX_ARGUMENTS];
    uint8_t argument_count;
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

typedef struct PendingEvent {
    struct PendingEvent *next;
    int64_t class_id, event;
    uint64_t object_id;
    int64_t method;
    size_t argument_count;
    GodotVariant arguments[];
} PendingEvent;

static GOOSE_THREAD_LOCAL bool scene_thread;
static bool in_editor, registered, entering, defining;
static Class *classes;
static GDExtensionClassLibraryPtr library;
static GDExtensionInterfaceGetProcAddress lookup_api;
static GDExtensionMethodBindPtr notification;
static GodotStringName empty_name, argument_names[GOOSE_MAX_ARGUMENTS], virtual_names[EVENT_COUNT];
static GodotString empty_string;
static const GDExtensionConstVariantPtr *current_arguments;
static size_t current_argument_count;
static GDExtensionVariantPtr current_result;
static PendingEvent *pending;
static PendingEvent **pending_end = &pending;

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
    current_arguments = NULL;
    current_argument_count = 0;
    current_result = NULL;
    goose_values_cleanup(false);
    entering = false;
}

GDExtensionObjectPtr goose_host_object(uint64_t id)
{
    return id ? godot.get_instance(id) : NULL;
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

static GDExtensionClassInstancePtr recreate_instance(void *userdata, GDExtensionObjectPtr object)
{
    // Godot restores serialized properties after this callback returns.
    return make_instance(userdata, object);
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
        godot.destroy_object(object);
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
    if (instance->definition->events & INSTANCE_FREED_MASK) {
        goose_host_lifecycle(instance->definition->id, instance->id, INSTANCE_FREED, 0, NULL);
    }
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

static size_t property_index(const Instance *instance, GDExtensionConstStringNamePtr name)
{
    for (size_t i = 0; i < instance->definition->property_count; i++) {
        const GDExtensionPropertyInfo *property = &instance->definition->properties[i];
        if (property->usage != PROPERTY_USAGE_GROUP && names_match(name, property->name)) {
            return i;
        }
    }
    return SIZE_MAX;
}

static GDExtensionBool get_property_value(GDExtensionClassInstancePtr object,
    GDExtensionConstStringNamePtr name, GDExtensionVariantPtr value)
{
    const Instance *instance = object;
    const size_t index = property_index(instance, name);
    if (index == SIZE_MAX) {
        return false;
    }
    godot.copy_variant(value, &instance->properties[index]);
    return true;
}

static GDExtensionBool set_property_value(GDExtensionClassInstancePtr object,
    GDExtensionConstStringNamePtr name, GDExtensionConstVariantPtr value)
{
    Instance *instance = object;
    const size_t index = property_index(instance, name);
    if (index == SIZE_MAX) {
        return false;
    }
    const GDExtensionVariantType expected = instance->definition->properties[index].type;
    const GDExtensionVariantType actual = godot.variant_type(value);
    if (expected != actual && !(expected == GDEXTENSION_VARIANT_TYPE_OBJECT && actual == GDEXTENSION_VARIANT_TYPE_NIL)) {
        return false;
    }
    godot.destroy_variant(&instance->properties[index]);
    godot.copy_variant(&instance->properties[index], value);
    return true;
}

static GDExtensionBool property_can_revert(GDExtensionClassInstancePtr object, GDExtensionConstStringNamePtr name)
{
    return property_index(object, name) != SIZE_MAX;
}

static GDExtensionBool property_revert_value(GDExtensionClassInstancePtr object,
    GDExtensionConstStringNamePtr name, GDExtensionVariantPtr value)
{
    const Instance *instance = object;
    const size_t index = property_index(instance, name);
    if (index == SIZE_MAX) {
        return false;
    }
    godot.copy_variant(value, &instance->definition->defaults[index]);
    return true;
}

static void dispatch(const Instance *instance, int64_t event, double delta, int64_t method)
{
    // User callbacks may remove the object. Read the instance before entering Goose.
    goose_project_event(instance->definition->id, instance->id, event, delta, method);
}

static void queue_event(int64_t class_id, uint64_t object_id, int64_t event, int64_t method,
    const GDExtensionConstVariantPtr *arguments, size_t count)
{
    PendingEvent *queued = malloc(sizeof(*queued) + count * sizeof(*queued->arguments));
    if (!queued) {
        return;
    }
    *queued = (PendingEvent){ .class_id = class_id, .event = event, .object_id = object_id,
        .method = method, .argument_count = count };
    for (size_t i = 0; i < count; i++) {
        godot.copy_variant(&queued->arguments[i], arguments[i]);
    }
    *pending_end = queued;
    pending_end = &queued->next;
}

void goose_host_lifecycle(int64_t class_id, uint64_t object_id, int64_t event, double delta,
    GDExtensionConstVariantPtr argument)
{
    if (goose_host_enter()) {
        current_arguments = &argument;
        current_argument_count = argument != NULL;
        goose_project_event(class_id, object_id, event, delta, 0);
        goose_host_leave();
    } else if (goose_host_running() && entering &&
        (event == READY || event == EXIT_TREE || event == ENTER_TREE || event == INSTANCE_FREED)) {
        queue_event(class_id, object_id, event, 0, NULL, 0);
    }
}

static void lifecycle(const Instance *instance, int64_t event, double delta)
{
    goose_host_lifecycle(instance->definition->id, instance->id, event, delta, NULL);
}

static void frame(void)
{
    PendingEvent *events = pending;
    pending = NULL;
    pending_end = &pending;
    while (events) {
        PendingEvent *event = events;
        events = event->next;
        if ((event->event == EXIT_TREE || event->event == INSTANCE_FREED ||
            goose_host_object(event->object_id)) && goose_host_enter()) {
            GDExtensionConstVariantPtr arguments[GOOSE_MAX_ARGUMENTS];
            for (size_t i = 0; i < event->argument_count; i++) {
                arguments[i] = &event->arguments[i];
            }
            current_arguments = arguments;
            current_argument_count = event->argument_count;
            goose_project_event(event->class_id, event->object_id, event->event, 0, event->method);
            goose_host_leave();
        }
        for (size_t i = 0; i < event->argument_count; i++) {
            godot.destroy_variant(&event->arguments[i]);
        }
        free(event);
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

static void enter_tree(GDExtensionClassInstancePtr instance, const GDExtensionConstTypePtr *args, GDExtensionTypePtr ret)
{
    lifecycle(instance, ENTER_TREE, 0);
}

static void draw(GDExtensionClassInstancePtr instance, const GDExtensionConstTypePtr *args, GDExtensionTypePtr ret)
{
    lifecycle(instance, DRAW, 0);
}

static void input_event(const Instance *instance, int64_t kind, GDExtensionConstRefPtr reference)
{
    GDExtensionObjectPtr object = godot.ref_object(reference);
    GodotVariant event;
    godot.variant_from_type(GDEXTENSION_VARIANT_TYPE_OBJECT)(&event, &object);
    goose_host_lifecycle(instance->definition->id, instance->id, kind, 0, &event);
    godot.destroy_variant(&event);
}

static void input(GDExtensionClassInstancePtr instance, const GDExtensionConstTypePtr *args, GDExtensionTypePtr ret)
{
    input_event(instance, INPUT, args[0]);
}

static void unhandled_input(GDExtensionClassInstancePtr instance, const GDExtensionConstTypePtr *args, GDExtensionTypePtr ret)
{
    input_event(instance, UNHANDLED_INPUT, args[0]);
}

static GDExtensionClassCallVirtual get_virtual(void *userdata, GDExtensionConstStringNamePtr name, uint32_t hash)
{
    const Class *definition = userdata;
    static const GDExtensionClassCallVirtual callbacks[EVENT_COUNT] = {
        [READY] = ready, [PROCESS] = process, [PHYSICS_PROCESS] = physics, [EXIT_TREE] = exit_tree,
        [ENTER_TREE] = enter_tree, [INPUT] = input, [DRAW] = draw, [UNHANDLED_INPUT] = unhandled_input,
    };
    static const uint32_t hashes[EVENT_COUNT] = {
        [READY] = 3218959716, [PROCESS] = 373806689, [PHYSICS_PROCESS] = 373806689, [EXIT_TREE] = 3218959716,
        [ENTER_TREE] = 3218959716, [INPUT] = 3754044979, [DRAW] = 3218959716, [UNHANDLED_INPUT] = 3754044979,
    };
    for (size_t i = 0; i < EVENT_COUNT; i++) {
        if ((definition->events & (1 << i)) && hash == hashes[i] && names_match(name, &virtual_names[i])) {
            return callbacks[i];
        }
    }
    return NULL;
}

static void call_registered_method(void *userdata, GDExtensionClassInstancePtr object,
    const GDExtensionConstVariantPtr *args, GDExtensionInt count, GDExtensionVariantPtr result,
    GDExtensionCallError *error)
{
    const Method *method = userdata;
    const GDExtensionInt expected = method->argument_count;
    if (count != expected) {
        error->error = count < expected ? GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS : GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS;
        error->expected = (int32_t)expected;
        return;
    }
    for (GDExtensionInt i = 0; i < count; i++) {
        if (method->arguments[i] != ANY_VARIANT && godot.variant_type(args[i]) != method->arguments[i]) {
            error->error = GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;
            error->argument = (int32_t)i;
            error->expected = method->arguments[i];
            return;
        }
    }
    error->error = GDEXTENSION_CALL_OK;
    if (goose_host_enter()) {
        current_arguments = args;
        current_argument_count = count;
        current_result = result;
        dispatch(object, METHOD, 0, method->id);
        goose_host_leave();
    } else if (method->deferred && goose_host_running() && entering) {
        const Instance *instance = object;
        queue_event(instance->definition->id, instance->id, METHOD, method->id, args, count);
    }
    if (method->result != GDEXTENSION_VARIANT_TYPE_NIL && method->result != ANY_VARIANT &&
        godot.variant_type(result) != method->result) {
        GDExtensionCallError construct_error;
        godot.destroy_variant(result);
        godot.construct_variant(method->result, result, NULL, 0, &construct_error);
    }
}

static void ptrcall_registered_method(void *userdata, GDExtensionClassInstancePtr object,
    const GDExtensionConstTypePtr *args, GDExtensionTypePtr ret)
{
    const Method *method = userdata;
    GodotVariant arguments[GOOSE_MAX_ARGUMENTS], result;
    GDExtensionConstVariantPtr variant_args[GOOSE_MAX_ARGUMENTS];
    for (size_t i = 0; i < method->argument_count; i++) {
        if (method->arguments[i] == ANY_VARIANT) {
            godot.copy_variant(&arguments[i], args[i]);
        } else {
            godot.variant_from_type(method->arguments[i])(&arguments[i], (void *)args[i]);
        }
        variant_args[i] = &arguments[i];
    }
    godot.new_nil(&result);
    GDExtensionCallError error;
    call_registered_method(userdata, object, variant_args, method->argument_count, &result, &error);
    if (method->result == ANY_VARIANT) {
        godot.copy_variant(ret, &result);
    } else if (method->result != GDEXTENSION_VARIANT_TYPE_NIL) {
        if (godot.variant_type(&result) == method->result) {
            godot.type_from_variant(method->result)(ret, &result);
        } else if (method->result == GDEXTENSION_VARIANT_TYPE_INT) {
            *(int64_t *)ret = 0;
        } else if (method->result == GDEXTENSION_VARIANT_TYPE_BOOL) {
            *(GDExtensionBool *)ret = false;
        }
    }
    godot.destroy_variant(&result);
    for (size_t i = 0; i < method->argument_count; i++) {
        godot.destroy_variant(&arguments[i]);
    }
}

uint8_t goose_host_define_class(int64_t id, GooseBytes name, GooseBytes base, int64_t events)
{
    if (!defining || find_class(id) || name.len == 0 || base.len == 0 ||
        (events & ~(GOOSE_CALLBACKS | INSTANCE_FREED_MASK))) {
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
        .recreate_instance_func = recreate_instance,
        .get_virtual_func = get_virtual,
        .get_property_list_func = list_properties,
        .get_func = get_property_value,
        .set_func = set_property_value,
        .property_can_revert_func = property_can_revert,
        .property_get_revert_func = property_revert_value,
    };
    godot.register_class(library, &definition->name, &definition->base, &info);
    return true;
}

static GDExtensionPropertyInfo property_info(GDExtensionVariantType type, GodotStringName *name)
{
    return (GDExtensionPropertyInfo){
        .type = type == ANY_VARIANT ? GDEXTENSION_VARIANT_TYPE_NIL : type,
        .name = name, .class_name = &empty_name, .hint_string = &empty_string,
        .usage = PROPERTY_USAGE_DEFAULT | (type == ANY_VARIANT ? PROPERTY_USAGE_NIL_IS_VARIANT : 0),
    };
}

static GDExtensionClassMethodArgumentMetadata scalar_metadata(uint8_t kind)
{
    if (kind == GDEXTENSION_VARIANT_TYPE_INT) {
        return GDEXTENSION_METHOD_ARGUMENT_METADATA_INT_IS_INT64;
    }
    if (kind == GDEXTENSION_VARIANT_TYPE_FLOAT) {
        return GDEXTENSION_METHOD_ARGUMENT_METADATA_REAL_IS_DOUBLE;
    }
    return GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE;
}

static bool supported_type(uint8_t kind)
{
    return kind < GDEXTENSION_VARIANT_TYPE_VARIANT_MAX || kind == ANY_VARIANT;
}

static bool supported_arguments(GooseBytes arguments)
{
    if (arguments.len < 0 || arguments.len > GOOSE_MAX_ARGUMENTS) {
        return false;
    }
    for (int64_t i = 0; i < arguments.len; i++) {
        if (!supported_type(arguments.data[i]) || arguments.data[i] == GDEXTENSION_VARIANT_TYPE_NIL) {
            return false;
        }
    }
    return true;
}

uint8_t goose_host_define_method(int64_t class_id, int64_t id, GooseBytes name,
    GooseBytes arguments, uint8_t result_type, uint8_t deferred)
{
    Class *definition = defining ? find_class(class_id) : NULL;
    if (!definition || name.len == 0 || !supported_arguments(arguments) || !supported_type(result_type) ||
        (deferred && result_type != GDEXTENSION_VARIANT_TYPE_NIL)) {
        return false;
    }
    Method *method = calloc(1, sizeof(*method));
    if (!method) {
        return false;
    }
    godot.new_name_bytes(&method->name, (const char *)name.data, name.len);
    method->id = id;
    method->argument_count = (uint8_t)arguments.len;
    method->result = result_type;
    method->deferred = deferred;
    method->next = definition->methods;
    definition->methods = method;
    GDExtensionPropertyInfo arg_info[GOOSE_MAX_ARGUMENTS];
    GDExtensionClassMethodArgumentMetadata arg_metadata[GOOSE_MAX_ARGUMENTS];
    for (size_t i = 0; i < method->argument_count; i++) {
        method->arguments[i] = arguments.data[i];
        arg_info[i] = property_info(arguments.data[i], &argument_names[i]);
        arg_metadata[i] = scalar_metadata(arguments.data[i]);
    }
    GDExtensionPropertyInfo result = property_info(result_type, &empty_name);
    const GDExtensionClassMethodInfo info = {
        .name = &method->name, .method_userdata = method,
        .call_func = call_registered_method, .ptrcall_func = ptrcall_registered_method,
        .method_flags = GDEXTENSION_METHOD_FLAG_NORMAL,
        .has_return_value = result_type != GDEXTENSION_VARIANT_TYPE_NIL, .return_value_info = &result,
        .return_value_metadata = scalar_metadata(result_type),
        .argument_count = method->argument_count, .arguments_info = arg_info,
        .arguments_metadata = arg_metadata,
    };
    godot.register_method(library, &definition->name, &info);
    return true;
}

static uint8_t define_property(int64_t class_id, GooseBytes name, GDExtensionVariantType kind,
    GDExtensionConstVariantPtr value, int64_t hint, GooseBytes hint_string, uint32_t usage)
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
    infos[count] = property_info(kind, property);
    infos[count].hint = (uint32_t)hint;
    infos[count].hint_string = hint_text;
    infos[count].usage = usage;
    if (value) {
        godot.copy_variant(&defaults[count], value);
    } else {
        godot.new_nil(&defaults[count]);
    }
    definition->property_count++;
    return true;
}

uint8_t goose_host_define_value_property(int64_t class_id, GooseBytes name, uint64_t id,
    int64_t hint, GooseBytes hint_string)
{
    GDExtensionConstVariantPtr value = goose_value_lookup(id);
    const GDExtensionVariantType kind = value ? godot.variant_type(value) : GDEXTENSION_VARIANT_TYPE_NIL;
    switch (kind) {
    case GDEXTENSION_VARIANT_TYPE_BOOL:
    case GDEXTENSION_VARIANT_TYPE_INT:
    case GDEXTENSION_VARIANT_TYPE_FLOAT:
    case GDEXTENSION_VARIANT_TYPE_STRING:
    case GDEXTENSION_VARIANT_TYPE_VECTOR2:
    case GDEXTENSION_VARIANT_TYPE_VECTOR3:
    case GDEXTENSION_VARIANT_TYPE_COLOR:
        return define_property(class_id, name, kind, value, hint, hint_string, PROPERTY_USAGE_DEFAULT);
    default:
        return false;
    }
}

uint8_t goose_host_define_resource_property(int64_t class_id, GooseBytes name, GooseBytes type)
{
    // PROPERTY_HINT_RESOURCE_TYPE uses the requested class name in hint_string.
    return define_property(class_id, name, GDEXTENSION_VARIANT_TYPE_OBJECT, NULL, 17,
        type, PROPERTY_USAGE_DEFAULT);
}

uint8_t goose_host_define_property_group(int64_t class_id, GooseBytes name, GooseBytes prefix)
{
    return define_property(class_id, name, GDEXTENSION_VARIANT_TYPE_NIL, NULL, 0,
        prefix, PROPERTY_USAGE_GROUP);
}

uint8_t goose_host_define_signal(int64_t class_id, GooseBytes name, GooseBytes arguments)
{
    const Class *definition = defining ? find_class(class_id) : NULL;
    if (!definition || name.len == 0 || !supported_arguments(arguments)) {
        return false;
    }
    GodotStringName signal;
    godot.new_name_bytes(&signal, (const char *)name.data, name.len);
    GDExtensionPropertyInfo arg_info[GOOSE_MAX_ARGUMENTS];
    for (int64_t i = 0; i < arguments.len; i++) {
        arg_info[i] = property_info(arguments.data[i], &argument_names[i]);
    }
    godot.register_signal(library, &definition->name, &signal, arg_info, arguments.len);
    godot.destroy_name(&signal);
    return true;
}

uint64_t goose_host_argument_at(int64_t index)
{
    return index >= 0 && (size_t)index < current_argument_count
        ? goose_value_copy(current_arguments[index]) : 0;
}

void goose_host_return_variant(uint64_t id)
{
    GDExtensionVariantPtr value = goose_value_lookup(id);
    if (current_result && value) {
        godot.destroy_variant(current_result);
        godot.copy_variant(current_result, value);
    }
}

// Typed access to the current callback's arguments and result: no Variant handles are created.
static bool argument_as(int64_t index, GDExtensionVariantType type, void *out)
{
    if (index < 0 || (size_t)index >= current_argument_count || godot.variant_type(current_arguments[index]) != type) {
        return false;
    }
    godot.type_from_variant(type)(out, (GDExtensionVariantPtr)current_arguments[index]);
    return true;
}

int64_t goose_host_argument_int(int64_t index)
{
    int64_t value = 0;
    argument_as(index, GDEXTENSION_VARIANT_TYPE_INT, &value);
    return value;
}

double goose_host_argument_float(int64_t index)
{
    double value = 0;
    argument_as(index, GDEXTENSION_VARIANT_TYPE_FLOAT, &value);
    return value;
}

uint8_t goose_host_argument_bool(int64_t index)
{
    GDExtensionBool value = false;
    argument_as(index, GDEXTENSION_VARIANT_TYPE_BOOL, &value);
    return value;
}

typedef struct {
    double *data;
    int64_t len;
} GooseOutReals;

uint8_t goose_host_argument_vector2(int64_t index, GooseOutReals out)
{
    float parts[2];
    if (out.len < 2 || !argument_as(index, GDEXTENSION_VARIANT_TYPE_VECTOR2, parts)) {
        return false;
    }
    out.data[0] = parts[0];
    out.data[1] = parts[1];
    return true;
}

static void return_typed(GDExtensionVariantType type, void *value)
{
    if (current_result) {
        godot.destroy_variant(current_result);
        godot.variant_from_type(type)(current_result, value);
    }
}

void goose_host_return_int(int64_t value)
{
    return_typed(GDEXTENSION_VARIANT_TYPE_INT, &value);
}

void goose_host_return_float(double value)
{
    return_typed(GDEXTENSION_VARIANT_TYPE_FLOAT, &value);
}

void goose_host_return_bool(uint8_t value)
{
    GDExtensionBool flag = value;
    return_typed(GDEXTENSION_VARIANT_TYPE_BOOL, &flag);
}

void goose_host_return_vector2(double x, double y)
{
    float parts[2] = { (float)x, (float)y };
    return_typed(GDEXTENSION_VARIANT_TYPE_VECTOR2, parts);
}

static void initialize(void *userdata, GDExtensionInitializationLevel level)
{
    if (level != GDEXTENSION_INITIALIZATION_SCENE || !goose_godot_load_api(lookup_api)) {
        return;
    }
    notification = goose_godot_bind("Object", "notification", 4023243586);
    GDExtensionMethodBindPtr editor_hint = goose_godot_bind("Engine", "is_editor_hint", 36873697);
    GodotStringName engine_name;
    godot.new_name(&engine_name, "Engine", false);
    GDExtensionObjectPtr engine = godot.get_singleton(&engine_name);
    godot.destroy_name(&engine_name);
    if (!notification || !editor_hint || !engine) {
        goose_host_error("Could not load the Goose project host methods");
        return;
    }
    GDExtensionBool editor;
    godot.ptrcall(editor_hint, engine, NULL, &editor);
    in_editor = editor;
    scene_thread = true;
    godot.new_name(&empty_name, "", false);
    godot.new_name(&argument_names[0], "value", false);
    for (size_t i = 1; i < GOOSE_MAX_ARGUMENTS; i++) {
        char name[] = "value2";
        name[5] = (char)('1' + i);
        godot.new_name(&argument_names[i], name, false);
    }
    godot.new_string(&empty_string, "");
    for (size_t i = 0; i < EVENT_COUNT; i++) {
        if (goose_event_names[i]) {
            godot.new_name(&virtual_names[i], goose_event_names[i], false);
        }
    }
    goose_init(0, NULL);
    registered = true;
    defining = true;
    const bool success = goose_project_register();
    defining = false;
    goose_values_cleanup(false);
    const GDExtensionMainLoopCallbacks loop = { .frame_func = frame };
    godot.register_loop(library, &loop);
    if (!success || !goose_scripts_start(lookup_api, library, in_editor)) {
        goose_host_error("Goose project registration failed");
    }
}

static void deinitialize(void *userdata, GDExtensionInitializationLevel level)
{
    if (level != GDEXTENSION_INITIALIZATION_SCENE || !registered) {
        return;
    }
    registered = false;
    frame();
    goose_values_cleanup(true);
    goose_scripts_stop();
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
    for (size_t i = 0; i < EVENT_COUNT; i++) {
        if (goose_event_names[i]) {
            godot.destroy_name(&virtual_names[i]);
        }
    }
    godot.destroy_string(&empty_string);
    for (size_t i = 0; i < GOOSE_MAX_ARGUMENTS; i++) {
        godot.destroy_name(&argument_names[i]);
    }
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
