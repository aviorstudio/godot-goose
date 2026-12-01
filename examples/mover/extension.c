#include <math.h>
#include <pthread.h>
#include <stdlib.h>

#include "godot_api.h"
#include "mover.h"

enum {
    OBJECT_NOTIFICATION_POSTINITIALIZE = 0,
    PROPERTY_USAGE_DEFAULT = 6,
};

typedef struct {
    MoverState_g state;
    uint64_t id;
    double speed;
    int64_t pending_steps;
    int64_t received_steps;
    bool freed;
} Mover;

static GDExtensionInterfaceGetProcAddress lookup_api;
static GDExtensionClassLibraryPtr library;
static GodotStringName mover_name, parent_name, process_name, advanced_name;
static GDExtensionMethodBindPtr notify, emit_signal;
static pthread_t scene_thread;
static Mover *active_mover;
static bool registered, in_editor, goose_started;

static bool on_scene_thread(void)
{
    return pthread_equal(pthread_self(), scene_thread);
}

static void start_goose(void)
{
    if (!goose_started) {
        goose_init(0, NULL);
        goose_started = true;
    }
}

static GDExtensionObjectPtr create_mover(void *userdata, GDExtensionBool postinitialize)
{
    Mover *mover = calloc(1, sizeof(*mover));
    if (!mover) {
        return NULL;
    }

    GDExtensionObjectPtr node = godot.construct(&parent_name);
    if (!node) {
        free(mover);
        return NULL;
    }

    mover->id = godot.get_instance_id(node);
    mover->speed = 48.0;
    godot.set_instance(node, &mover_name, mover);
    if (postinitialize) {
        const int64_t notification = OBJECT_NOTIFICATION_POSTINITIALIZE;
        const GDExtensionBool reversed = false;
        const GDExtensionConstTypePtr args[] = { &notification, &reversed };
        godot.ptrcall(notify, node, args, NULL);
    }
    return node;
}

static void free_mover(void *userdata, GDExtensionClassInstancePtr instance)
{
    Mover *mover = instance;
    if (mover == active_mover) {
        // A synchronous signal listener can dispose of the node during a Goose call.
        mover->freed = true;
        return;
    }
    free(mover);
}

static void process(GDExtensionClassInstancePtr instance, const GDExtensionConstTypePtr *args,
    GDExtensionTypePtr result)
{
    if (in_editor || !on_scene_thread() || active_mover) {
        return;
    }

    Mover *mover = instance;
    const int64_t pending = mover->pending_steps;
    mover->pending_steps = 0;
    start_goose();
    active_mover = mover;
    mover->received_steps = goose_mover_process(&mover->state, mover->id, mover->speed,
        *(const double *)args[0], pending);
    active_mover = NULL;
    if (mover->freed) {
        free(mover);
    }
}

static GDExtensionClassCallVirtual get_virtual(void *userdata, GDExtensionConstStringNamePtr name,
    uint32_t hash)
{
    GDExtensionBool matches;
    godot.names_equal(name, &process_name, &matches);
    return matches && hash == 373806689 ? process : NULL;
}

void goose_mover_emit_advanced(uint64_t id)
{
    GDExtensionObjectPtr node = godot.get_instance(id);
    if (!node) {
        return;
    }

    GodotVariant signal, result;
    godot.variant_from_type(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&signal, &advanced_name);
    const GDExtensionConstVariantPtr args[] = { &signal };
    GDExtensionCallError error;
    godot.call(emit_signal, node, args, 1, &result, &error);
    godot.destroy_variant(&result);
    godot.destroy_variant(&signal);
    if (error.error != GDEXTENSION_CALL_OK) {
        godot.print_error("Could not emit GooseMover.advanced", __func__, __FILE__, __LINE__, false);
    }
}

static void set_speed(void *userdata, GDExtensionClassInstancePtr instance,
    const GDExtensionConstTypePtr *args, GDExtensionTypePtr result)
{
    Mover *mover = instance;
    const double speed = *(const double *)args[0];
    if (isfinite(speed)) {
        mover->speed = speed;
    }
}

static void get_speed(void *userdata, GDExtensionClassInstancePtr instance,
    const GDExtensionConstTypePtr *args, GDExtensionTypePtr result)
{
    *(double *)result = ((Mover *)instance)->speed;
}

static void on_advanced(void *userdata, GDExtensionClassInstancePtr instance,
    const GDExtensionConstTypePtr *args, GDExtensionTypePtr result)
{
    if (on_scene_thread()) {
        // Signals are synchronous. Goose consumes the event on its next frame.
        ((Mover *)instance)->pending_steps++;
    }
}

static void get_received_steps(void *userdata, GDExtensionClassInstancePtr instance,
    const GDExtensionConstTypePtr *args, GDExtensionTypePtr result)
{
    *(int64_t *)result = ((Mover *)instance)->received_steps;
}

static void can_move_node(void *userdata, GDExtensionClassInstancePtr instance,
    const GDExtensionConstTypePtr *args, GDExtensionTypePtr result)
{
    GDExtensionBool valid = false;
    if (!in_editor && on_scene_thread() && !active_mover) {
        start_goose();
        valid = goose_mover_can_move((uint64_t)*(const int64_t *)args[0]);
    }
    *(GDExtensionBool *)result = valid;
}

typedef struct {
    const char *name;
    GDExtensionVariantType argument;
    GDExtensionVariantType result;
    GDExtensionClassMethodPtrCall ptrcall;
} MoverMethod;

// Only scalar signatures are used by the demo.
static MoverMethod methods[] = {
    { "set_speed", GDEXTENSION_VARIANT_TYPE_FLOAT, GDEXTENSION_VARIANT_TYPE_NIL, set_speed },
    { "get_speed", GDEXTENSION_VARIANT_TYPE_NIL, GDEXTENSION_VARIANT_TYPE_FLOAT, get_speed },
    { "on_advanced", GDEXTENSION_VARIANT_TYPE_NIL, GDEXTENSION_VARIANT_TYPE_NIL, on_advanced },
    { "get_received_steps", GDEXTENSION_VARIANT_TYPE_NIL, GDEXTENSION_VARIANT_TYPE_INT, get_received_steps },
    { "can_move_node", GDEXTENSION_VARIANT_TYPE_INT, GDEXTENSION_VARIANT_TYPE_BOOL, can_move_node },
};

typedef union {
    double floating;
    int64_t integer;
    GDExtensionBool boolean;
} Scalar;

static void call_mover_method(void *userdata, GDExtensionClassInstancePtr instance,
    const GDExtensionConstVariantPtr *args, GDExtensionInt count, GDExtensionVariantPtr result,
    GDExtensionCallError *error)
{
    const MoverMethod *method = userdata;
    const int expected = method->argument != GDEXTENSION_VARIANT_TYPE_NIL;
    if (count != expected) {
        error->error = count < expected ? GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS :
            GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS;
        error->expected = expected;
        return;
    }
    Scalar argument, returned;
    if (expected) {
        if (godot.variant_type(args[0]) != method->argument) {
            error->error = GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;
            error->argument = 0;
            error->expected = method->argument;
            return;
        }
        godot.type_from_variant(method->argument)(&argument, (GDExtensionVariantPtr)args[0]);
    }

    const GDExtensionConstTypePtr native_args[] = { &argument };
    method->ptrcall(userdata, instance, native_args, &returned);
    if (method->result != GDEXTENSION_VARIANT_TYPE_NIL) {
        godot.variant_from_type(method->result)(result, &returned);
    }
    error->error = GDEXTENSION_CALL_OK;
}

static GDExtensionClassMethodArgumentMetadata scalar_metadata(GDExtensionVariantType type)
{
    switch (type) {
        case GDEXTENSION_VARIANT_TYPE_FLOAT:
            return GDEXTENSION_METHOD_ARGUMENT_METADATA_REAL_IS_DOUBLE;
        case GDEXTENSION_VARIANT_TYPE_INT:
            return GDEXTENSION_METHOD_ARGUMENT_METADATA_INT_IS_INT64;
        default:
            return GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE;
    }
}

static void register_methods(void)
{
    GodotStringName empty, value;
    GodotString hint;
    godot.new_name(&empty, "", false);
    godot.new_name(&value, "value", false);
    godot.new_string(&hint, "");

    for (size_t i = 0; i < sizeof(methods) / sizeof(methods[0]); i++) {
        MoverMethod *method = &methods[i];
        GodotStringName name;
        godot.new_name(&name, method->name, false);
        GDExtensionPropertyInfo argument = {method->argument, &value, &empty, 0, &hint, PROPERTY_USAGE_DEFAULT};
        GDExtensionPropertyInfo result = {method->result, &empty, &empty, 0, &hint, PROPERTY_USAGE_DEFAULT};
        GDExtensionClassMethodArgumentMetadata arg_metadata = scalar_metadata(method->argument);
        GDExtensionClassMethodInfo info = {
            .name = &name,
            .method_userdata = method,
            .call_func = call_mover_method,
            .ptrcall_func = method->ptrcall,
            .method_flags = GDEXTENSION_METHOD_FLAG_NORMAL,
            .has_return_value = method->result != GDEXTENSION_VARIANT_TYPE_NIL,
            .return_value_info = &result,
            .return_value_metadata = scalar_metadata(method->result),
            .argument_count = method->argument != GDEXTENSION_VARIANT_TYPE_NIL,
            .arguments_info = &argument,
            .arguments_metadata = &arg_metadata,
        };
        godot.register_method(library, &mover_name, &info);
        godot.destroy_name(&name);
    }

    GodotStringName speed, setter, getter;
    godot.new_name(&speed, "speed", false);
    godot.new_name(&setter, "set_speed", false);
    godot.new_name(&getter, "get_speed", false);
    GDExtensionPropertyInfo property = {
        GDEXTENSION_VARIANT_TYPE_FLOAT, &speed, &empty, 0, &hint, PROPERTY_USAGE_DEFAULT,
    };
    godot.register_property(library, &mover_name, &property, &setter, &getter);
    godot.register_signal(library, &mover_name, &advanced_name, NULL, 0);

    godot.destroy_name(&getter);
    godot.destroy_name(&setter);
    godot.destroy_name(&speed);
    godot.destroy_string(&hint);
    godot.destroy_name(&value);
    godot.destroy_name(&empty);
}

static void initialize(void *userdata, GDExtensionInitializationLevel level)
{
    if (level != GDEXTENSION_INITIALIZATION_SCENE || !goose_godot_load_api(lookup_api)) {
        return;
    }

    // Method hashes are from the Godot 4.7.2 extension API dump.
    notify = goose_godot_bind("Object", "notification", 4023243586);
    emit_signal = goose_godot_bind("Object", "emit_signal", 4047867050);
    GDExtensionMethodBindPtr editor_hint = goose_godot_bind("Engine", "is_editor_hint", 36873697);
    GodotStringName engine_name;
    godot.new_name(&engine_name, "Engine", false);
    GDExtensionObjectPtr engine = godot.get_singleton(&engine_name);
    godot.destroy_name(&engine_name);
    if (!notify || !emit_signal || !editor_hint || !engine) {
        godot.print_error("Could not initialize GooseMover method bindings", __func__, __FILE__, __LINE__, false);
        return;
    }

    GDExtensionBool editor;
    godot.ptrcall(editor_hint, engine, NULL, &editor);
    in_editor = editor;
    scene_thread = pthread_self();
    godot.new_name(&mover_name, "GooseMover", false);
    godot.new_name(&parent_name, "Node2D", false);
    godot.new_name(&process_name, "_process", false);
    godot.new_name(&advanced_name, "advanced", false);

    GDExtensionClassCreationInfo6 info = {
        .is_exposed = true,
        .create_instance_func = create_mover,
        .free_instance_func = free_mover,
        .get_virtual_func = get_virtual,
    };
    godot.register_class(library, &mover_name, &parent_name, &info);
    register_methods();
    registered = true;
}

static void deinitialize(void *userdata, GDExtensionInitializationLevel level)
{
    if (level != GDEXTENSION_INITIALIZATION_SCENE || !registered) {
        return;
    }

    godot.unregister_class(library, &mover_name);
    godot.destroy_name(&advanced_name);
    godot.destroy_name(&process_name);
    godot.destroy_name(&parent_name);
    godot.destroy_name(&mover_name);
    if (goose_started) {
        goose_exit();
        goose_started = false;
    }
    registered = false;
}

__attribute__((visibility("default")))
GDExtensionBool goose_mover_init(GDExtensionInterfaceGetProcAddress lookup,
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
