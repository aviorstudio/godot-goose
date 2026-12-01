#include <stdbool.h>
#include <stddef.h>

#include "godot_api.h"

GodotApi godot;
static GDExtensionInterfaceClassdbGetMethodBind get_method_bind;
static void *node2d_tag;
static GDExtensionMethodBindPtr translate;

GDExtensionMethodBindPtr goose_godot_bind(const char *class_name, const char *method_name, GDExtensionInt hash)
{
    GodotStringName class, method;
    godot.new_name(&class, class_name, false);
    godot.new_name(&method, method_name, false);
    GDExtensionMethodBindPtr bind = get_method_bind(&class, &method, hash);
    godot.destroy_name(&method);
    godot.destroy_name(&class);
    return bind;
}

bool goose_godot_load_api(GDExtensionInterfaceGetProcAddress lookup)
{
    #define LOAD(field, type, symbol) \
        field = (type)lookup(#symbol); \
        if (!field) { \
            godot.print_error("Missing Godot API: " #symbol, __func__, __FILE__, __LINE__, false); \
            return false; \
        }

    godot.print_error = (GDExtensionInterfacePrintError)lookup("print_error");
    if (!godot.print_error) {
        return false;
    }

    // Built-in method binds and class tags are available from the scene initializer.
    LOAD(godot.new_name, GDExtensionInterfaceStringNameNewWithLatin1Chars, string_name_new_with_latin1_chars)
    LOAD(godot.new_name_bytes, GDExtensionInterfaceStringNameNewWithUtf8CharsAndLen, string_name_new_with_utf8_chars_and_len)
    LOAD(godot.new_string, GDExtensionInterfaceStringNewWithUtf8Chars, string_new_with_utf8_chars)
    LOAD(godot.new_string_bytes, GDExtensionInterfaceStringNewWithUtf8CharsAndLen, string_new_with_utf8_chars_and_len)
    LOAD(godot.string_to_bytes, GDExtensionInterfaceStringToUtf8Chars, string_to_utf8_chars)
    LOAD(godot.variant_from_type, GDExtensionInterfaceGetVariantFromTypeConstructor, get_variant_from_type_constructor)
    LOAD(godot.type_from_variant, GDExtensionInterfaceGetVariantToTypeConstructor, get_variant_to_type_constructor)
    LOAD(godot.variant_type, GDExtensionInterfaceVariantGetType, variant_get_type)
    LOAD(godot.variant_object_id, GDExtensionInterfaceVariantGetObjectInstanceId, variant_get_object_instance_id)
    LOAD(godot.new_nil, GDExtensionInterfaceVariantNewNil, variant_new_nil)
    LOAD(godot.copy_variant, GDExtensionInterfaceVariantNewCopy, variant_new_copy)
    LOAD(godot.construct_variant, GDExtensionInterfaceVariantConstruct, variant_construct)
    LOAD(godot.call_variant, GDExtensionInterfaceVariantCall, variant_call)
    LOAD(godot.get_indexed, GDExtensionInterfaceVariantGetIndexed, variant_get_indexed)
    LOAD(godot.set_indexed, GDExtensionInterfaceVariantSetIndexed, variant_set_indexed)
    LOAD(godot.get_keyed, GDExtensionInterfaceVariantGetKeyed, variant_get_keyed)
    LOAD(godot.set_keyed, GDExtensionInterfaceVariantSetKeyed, variant_set_keyed)
    LOAD(godot.destroy_variant, GDExtensionInterfaceVariantDestroy, variant_destroy)
    LOAD(godot.get_singleton, GDExtensionInterfaceGlobalGetSingleton, global_get_singleton)
    LOAD(godot.ptrcall, GDExtensionInterfaceObjectMethodBindPtrcall, object_method_bind_ptrcall)
    LOAD(godot.call, GDExtensionInterfaceObjectMethodBindCall, object_method_bind_call)
    LOAD(godot.get_instance, GDExtensionInterfaceObjectGetInstanceFromId, object_get_instance_from_id)
    LOAD(godot.get_instance_id, GDExtensionInterfaceObjectGetInstanceId, object_get_instance_id)
    LOAD(godot.set_instance, GDExtensionInterfaceObjectSetInstance, object_set_instance)
    LOAD(godot.destroy_object, GDExtensionInterfaceObjectDestroy, object_destroy)
    LOAD(godot.construct, GDExtensionInterfaceClassdbConstructObject3, classdb_construct_object3)
    LOAD(godot.register_class, GDExtensionInterfaceClassdbRegisterExtensionClass6, classdb_register_extension_class6)
    LOAD(godot.unregister_class, GDExtensionInterfaceClassdbUnregisterExtensionClass, classdb_unregister_extension_class)
    LOAD(godot.register_method, GDExtensionInterfaceClassdbRegisterExtensionClassMethod, classdb_register_extension_class_method)
    LOAD(godot.register_property, GDExtensionInterfaceClassdbRegisterExtensionClassProperty, classdb_register_extension_class_property)
    LOAD(godot.register_signal, GDExtensionInterfaceClassdbRegisterExtensionClassSignal, classdb_register_extension_class_signal)
    LOAD(get_method_bind, GDExtensionInterfaceClassdbGetMethodBind, classdb_get_method_bind)
    LOAD(godot.cast_to, GDExtensionInterfaceObjectCastTo, object_cast_to)
    LOAD(godot.get_class_tag, GDExtensionInterfaceClassdbGetClassTag, classdb_get_class_tag)
    LOAD(godot.register_loop, GDExtensionInterfaceRegisterMainLoopCallbacks, register_main_loop_callbacks)

    GDExtensionInterfaceVariantGetPtrDestructor get_destructor;
    LOAD(get_destructor, GDExtensionInterfaceVariantGetPtrDestructor, variant_get_ptr_destructor)
    LOAD(godot.get_operator, GDExtensionInterfaceVariantGetPtrOperatorEvaluator, variant_get_ptr_operator_evaluator)
    #undef LOAD

    godot.destroy_name = get_destructor(GDEXTENSION_VARIANT_TYPE_STRING_NAME);
    godot.destroy_string = get_destructor(GDEXTENSION_VARIANT_TYPE_STRING);
    godot.names_equal = goose_godot_variant_equal(GDEXTENSION_VARIANT_TYPE_STRING_NAME);
    if (!godot.destroy_name || !godot.destroy_string || !godot.names_equal) {
        godot.print_error("Could not bind Godot String and StringName helpers", __func__, __FILE__, __LINE__, false);
        return false;
    }

    GodotStringName node2d;
    godot.new_name(&node2d, "Node2D", false);
    node2d_tag = godot.get_class_tag(&node2d);
    godot.destroy_name(&node2d);
    translate = goose_godot_bind("Node2D", "translate", 743155724);
    return node2d_tag && translate;
}

GDExtensionPtrOperatorEvaluator goose_godot_variant_equal(GDExtensionVariantType type)
{
    return godot.get_operator(GDEXTENSION_VARIANT_OP_EQUAL, type, type);
}

static GDExtensionObjectPtr resolve_node2d(uint64_t id)
{
    GDExtensionObjectPtr object = id ? godot.get_instance(id) : NULL;
    return object ? godot.cast_to(object, node2d_tag) : NULL;
}

uint8_t goose_godot_node2d_is_valid(uint64_t id)
{
    return resolve_node2d(id) != NULL;
}

uint8_t goose_godot_node2d_translate(uint64_t id, float x, float y)
{
    GDExtensionObjectPtr node = resolve_node2d(id);
    if (!node) {
        return false;
    }

    const float offset[2] = { x, y };
    const GDExtensionConstTypePtr args[] = { offset };
    godot.ptrcall(translate, node, args, NULL);
    return true;
}
