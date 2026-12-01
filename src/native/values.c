#include <stdlib.h>

#include "host.h"

typedef struct Value {
    struct Value *next;
    uint64_t id;
    bool retained;
    GodotVariant data;
} Value;

typedef struct {
    const char *class_name;
    const char *method_name;
    uint32_t hash;
    bool singleton;
    GDExtensionMethodBindPtr bind;
    void *tag;
} EngineMethod;

#include "engine_methods.h"

static Value *values;
static uint64_t next_id = 1;

static Value *find_value(uint64_t id)
{
    for (Value *value = values; value; value = value->next) {
        if (value->id == id) {
            return value;
        }
    }
    return NULL;
}

static Value *allocate_value(void)
{
    Value *value = calloc(1, sizeof(*value));
    if (value) {
        value->id = next_id++;
        value->next = values;
        values = value;
    }
    return value;
}

static void delete_value(Value **link)
{
    Value *value = *link;
    *link = value->next;
    godot.destroy_variant(&value->data);
    free(value);
}

void goose_values_cleanup(bool include_retained)
{
    Value **link = &values;
    while (*link) {
        if (include_retained || !(*link)->retained) {
            delete_value(link);
        } else {
            link = &(*link)->next;
        }
    }
}

GDExtensionVariantPtr goose_value_lookup(uint64_t id)
{
    Value *value = find_value(id);
    return value ? &value->data : NULL;
}

uint8_t goose_value_valid(uint64_t id)
{
    return goose_value_lookup(id) != NULL;
}

uint64_t goose_value_copy(GDExtensionConstVariantPtr original)
{
    Value *value = original ? allocate_value() : NULL;
    if (!value) {
        return 0;
    }
    godot.copy_variant(&value->data, original);
    return value->id;
}

uint8_t goose_value_retain(uint64_t id)
{
    Value *value = find_value(id);
    if (!value) {
        return false;
    }
    value->retained = true;
    return true;
}

void goose_value_release(uint64_t id)
{
    for (Value **link = &values; *link; link = &(*link)->next) {
        if ((*link)->id == id) {
            delete_value(link);
            return;
        }
    }
}

static uint64_t from_type(GDExtensionVariantType type, void *source)
{
    Value *value = allocate_value();
    if (!value) {
        return 0;
    }
    godot.variant_from_type(type)(&value->data, source);
    return value->id;
}

uint64_t goose_value_int(int64_t number)
{
    return from_type(GDEXTENSION_VARIANT_TYPE_INT, &number);
}

uint64_t goose_value_float(double number)
{
    return from_type(GDEXTENSION_VARIANT_TYPE_FLOAT, &number);
}

uint64_t goose_value_bool(uint8_t flag)
{
    return from_type(GDEXTENSION_VARIANT_TYPE_BOOL, &flag);
}

uint64_t goose_value_object(uint64_t id)
{
    GDExtensionObjectPtr object = goose_host_object(id);
    return object ? from_type(GDEXTENSION_VARIANT_TYPE_OBJECT, &object) : 0;
}

uint64_t goose_value_vector(uint8_t type, float a, float b, float c, float d)
{
    if (type != GDEXTENSION_VARIANT_TYPE_VECTOR2 && type != GDEXTENSION_VARIANT_TYPE_VECTOR3 &&
        type != GDEXTENSION_VARIANT_TYPE_COLOR) {
        return 0;
    }
    float components[] = { a, b, c, d };
    return from_type(type, components);
}

uint64_t goose_value_text(uint8_t type, GooseBytes text)
{
    if (type == GDEXTENSION_VARIANT_TYPE_STRING_NAME) {
        GodotStringName name;
        godot.new_name_bytes(&name, (const char *)text.data, text.len);
        const uint64_t id = from_type(type, &name);
        godot.destroy_name(&name);
        return id;
    }
    GodotString string;
    godot.new_string_bytes(&string, (const char *)text.data, text.len);
    const uint64_t id = from_type(GDEXTENSION_VARIANT_TYPE_STRING, &string);
    godot.destroy_string(&string);
    if (type == GDEXTENSION_VARIANT_TYPE_STRING) {
        return id;
    }
    GDExtensionVariantPtr input = goose_value_lookup(id);
    if (type != GDEXTENSION_VARIANT_TYPE_NODE_PATH || !input) {
        return 0;
    }
    Value *result = allocate_value();
    if (!result) {
        return 0;
    }
    const GDExtensionConstVariantPtr args[] = { input };
    GDExtensionCallError error;
    godot.construct_variant(type, &result->data, args, 1, &error);
    return error.error == GDEXTENSION_CALL_OK ? result->id : 0;
}

uint64_t goose_value_new_collection(uint8_t type)
{
    if (type != GDEXTENSION_VARIANT_TYPE_ARRAY && type != GDEXTENSION_VARIANT_TYPE_DICTIONARY &&
        type != GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY && type != GDEXTENSION_VARIANT_TYPE_PACKED_STRING_ARRAY) {
        return 0;
    }
    Value *result = allocate_value();
    if (!result) {
        return 0;
    }
    GDExtensionCallError error;
    godot.construct_variant(type, &result->data, NULL, 0, &error);
    return error.error == GDEXTENSION_CALL_OK ? result->id : 0;
}

uint64_t goose_value_callable(uint64_t owner, GooseBytes method)
{
    GDExtensionVariantPtr object = goose_value_lookup(goose_value_object(owner));
    GDExtensionVariantPtr name = goose_value_lookup(goose_value_text(GDEXTENSION_VARIANT_TYPE_STRING_NAME, method));
    Value *result = object && name ? allocate_value() : NULL;
    if (!result) {
        return 0;
    }
    const GDExtensionConstVariantPtr args[] = { object, name };
    GDExtensionCallError error;
    godot.construct_variant(GDEXTENSION_VARIANT_TYPE_CALLABLE, &result->data, args, 2, &error);
    return error.error == GDEXTENSION_CALL_OK ? result->id : 0;
}

static bool to_type(uint64_t id, GDExtensionVariantType type, void *result)
{
    GDExtensionVariantPtr value = goose_value_lookup(id);
    if (!value || godot.variant_type(value) != type) {
        return false;
    }
    godot.type_from_variant(type)(result, value);
    return true;
}

int64_t goose_value_as_int(uint64_t id)
{
    int64_t result = 0;
    to_type(id, GDEXTENSION_VARIANT_TYPE_INT, &result);
    return result;
}

double goose_value_as_float(uint64_t id)
{
    double result = 0;
    to_type(id, GDEXTENSION_VARIANT_TYPE_FLOAT, &result);
    return result;
}

float goose_value_component(uint64_t id, uint8_t kind, int64_t index)
{
    const int64_t count = kind == GDEXTENSION_VARIANT_TYPE_VECTOR2 ? 2 :
        kind == GDEXTENSION_VARIANT_TYPE_VECTOR3 ? 3 :
        kind == GDEXTENSION_VARIANT_TYPE_COLOR ? 4 : 0;
    float components[4] = {0};
    if (index >= 0 && index < count && to_type(id, kind, components)) {
        return components[index];
    }
    return 0;
}

uint8_t goose_value_as_bool(uint64_t id)
{
    GDExtensionBool result = false;
    to_type(id, GDEXTENSION_VARIANT_TYPE_BOOL, &result);
    return result;
}

uint64_t goose_value_as_object(uint64_t id)
{
    GDExtensionVariantPtr value = goose_value_lookup(id);
    const uint64_t object_id = value && godot.variant_type(value) == GDEXTENSION_VARIANT_TYPE_OBJECT
        ? godot.variant_object_id(value) : 0;
    return goose_host_object(object_id) ? object_id : 0;
}

uint8_t goose_value_type(uint64_t id)
{
    GDExtensionVariantPtr value = goose_value_lookup(id);
    return value ? (uint8_t)godot.variant_type(value) : GDEXTENSION_VARIANT_TYPE_NIL;
}

int64_t goose_value_utf8(uint64_t id, int64_t capacity, uint8_t *destination)
{
    GodotString string;
    if (!to_type(id, GDEXTENSION_VARIANT_TYPE_STRING, &string)) {
        GDExtensionConstVariantPtr value = goose_value_lookup(id);
        const uint8_t kind = goose_value_type(id);
        if (kind != GDEXTENSION_VARIANT_TYPE_STRING_NAME && kind != GDEXTENSION_VARIANT_TYPE_NODE_PATH) {
            return 0;
        }
        GodotVariant converted;
        GDExtensionCallError error;
        godot.construct_variant(GDEXTENSION_VARIANT_TYPE_STRING, &converted, &value, 1, &error);
        if (error.error != GDEXTENSION_CALL_OK) {
            godot.destroy_variant(&converted);
            return 0;
        }
        godot.type_from_variant(GDEXTENSION_VARIANT_TYPE_STRING)(&string, &converted);
        godot.destroy_variant(&converted);
    }
    const int64_t size = godot.string_to_bytes(&string, (char *)destination, capacity);
    godot.destroy_string(&string);
    return size;
}

uint64_t goose_value_at(uint64_t id, int64_t index)
{
    GDExtensionVariantPtr array = goose_value_lookup(id);
    Value *result = array ? allocate_value() : NULL;
    if (!result) {
        return 0;
    }
    GDExtensionBool ok, out_of_bounds;
    godot.get_indexed(array, index, &result->data, &ok, &out_of_bounds);
    return ok && !out_of_bounds ? result->id : 0;
}

uint8_t goose_value_set_at(uint64_t id, int64_t index, uint64_t item_id)
{
    GDExtensionVariantPtr array = goose_value_lookup(id);
    GDExtensionVariantPtr item = goose_value_lookup(item_id);
    if (!array || !item) {
        return false;
    }
    GDExtensionBool ok, out_of_bounds;
    godot.set_indexed(array, index, item, &ok, &out_of_bounds);
    return ok && !out_of_bounds;
}

uint64_t goose_value_get(uint64_t id, uint64_t key_id)
{
    GDExtensionVariantPtr dictionary = goose_value_lookup(id);
    GDExtensionVariantPtr key = goose_value_lookup(key_id);
    Value *result = dictionary && key ? allocate_value() : NULL;
    if (!result) {
        return 0;
    }
    GDExtensionBool ok;
    godot.get_keyed(dictionary, key, &result->data, &ok);
    return ok ? result->id : 0;
}

uint8_t goose_value_set(uint64_t id, uint64_t key_id, uint64_t item_id)
{
    GDExtensionVariantPtr dictionary = goose_value_lookup(id);
    GDExtensionVariantPtr key = goose_value_lookup(key_id);
    GDExtensionVariantPtr item = goose_value_lookup(item_id);
    if (!dictionary || !key || !item) {
        return false;
    }
    GDExtensionBool ok;
    godot.set_keyed(dictionary, key, item, &ok);
    return ok;
}

enum { MAX_CALL_ARGUMENTS = GOOSE_MAX_ARGUMENTS + 1 };

static bool prepare_arguments(GooseWords ids, GDExtensionConstVariantPtr *args)
{
    if (ids.len < 0 || ids.len > MAX_CALL_ARGUMENTS) {
        return false;
    }
    for (int64_t i = 0; i < ids.len; i++) {
        args[i] = goose_value_lookup(ids.data[i]);
        if (!args[i]) {
            return false;
        }
    }
    return true;
}

uint64_t goose_value_call(uint64_t id, GooseBytes name, GooseWords ids)
{
    GDExtensionVariantPtr object = goose_value_lookup(id);
    GDExtensionConstVariantPtr args[MAX_CALL_ARGUMENTS];
    Value *result = object && prepare_arguments(ids, args) ? allocate_value() : NULL;
    if (!result) {
        return 0;
    }
    GodotStringName method;
    godot.new_name_bytes(&method, (const char *)name.data, name.len);
    GDExtensionCallError error;
    godot.call_variant(object, &method, args, ids.len, &result->data, &error);
    godot.destroy_name(&method);
    return error.error == GDEXTENSION_CALL_OK ? result->id : 0;
}

static void *class_tag(const char *class_name)
{
    GodotStringName name;
    godot.new_name(&name, class_name, false);
    void *tag = godot.get_class_tag(&name);
    godot.destroy_name(&name);
    return tag;
}

uint64_t goose_engine_call(uint32_t method_index, uint64_t id, GooseWords ids)
{
    if (method_index >= sizeof(engine_methods) / sizeof(engine_methods[0])) {
        return 0;
    }
    EngineMethod *method = &engine_methods[method_index];
    GDExtensionObjectPtr object;
    if (method->singleton) {
        GodotStringName name;
        godot.new_name(&name, method->class_name, false);
        object = godot.get_singleton(&name);
        godot.destroy_name(&name);
    } else {
        object = goose_host_object(id);
    }
    if (!method->bind) {
        method->bind = goose_host_method(method->class_name, method->method_name, method->hash);
        method->tag = class_tag(method->class_name);
    }
    GDExtensionConstVariantPtr args[MAX_CALL_ARGUMENTS];
    if (!object || !method->bind || !method->tag || !godot.cast_to(object, method->tag) ||
        !prepare_arguments(ids, args)) {
        return 0;
    }
    Value *result = allocate_value();
    if (!result) {
        return 0;
    }
    GDExtensionCallError error;
    godot.call(method->bind, object, args, ids.len, &result->data, &error);
    return error.error == GDEXTENSION_CALL_OK ? result->id : 0;
}

typedef struct {
    uint8_t *data;
    int64_t len;
} GooseOutputBytes;

int64_t goose_value_utf8_slice(uint64_t id, int64_t capacity, GooseOutputBytes output)
{
    if (capacity < 0 || capacity > output.len) {
        return 0;
    }
    return goose_value_utf8(id, capacity, capacity ? output.data : NULL);
}

uint8_t goose_value_object_is(uint64_t id, GooseBytes class_name)
{
    GDExtensionObjectPtr object = goose_host_object(id);
    if (!object) {
        return false;
    }
    GodotStringName name;
    godot.new_name_bytes(&name, (const char *)class_name.data, class_name.len);
    void *tag = godot.get_class_tag(&name);
    godot.destroy_name(&name);
    return tag && godot.cast_to(object, tag) != NULL;
}
