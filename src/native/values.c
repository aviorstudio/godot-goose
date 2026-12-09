#include <stdlib.h>
#include <string.h>

#include "host.h"

// Values are slots in a chunked table. A handle is (generation << 32) | (slot + 1), so a handle
// from an earlier callback, or one that was released, no longer resolves. Slots never move, because
// Godot keeps pointers to them while a call runs. A slot allocated during a callback is recorded in
// `scratch` and freed when the callback ends, unless it was retained.
typedef struct {
    GodotVariant data;
    uint32_t generation, slot;
    bool live, retained;
} Value;

typedef struct {
    const char *class_name;
    const char *method_name;
    uint32_t hash;
    bool singleton;
    // Typed calls: argument codes i b f 2 3 c n s o and a return code V I B F W X C O, or no signature.
    const char *sig;
    char ret;
    const char *arg_class[GOOSE_MAX_ARGUMENTS];
    GDExtensionMethodBindPtr bind;
    void *tag;
    void *arg_tag[GOOSE_MAX_ARGUMENTS];
    GDExtensionObjectPtr singleton_object;
} EngineMethod;

#include "engine_methods.h"

enum { INTERN_SIZE = 128, INTERN_MAX_LENGTH = 64 };
struct Interned {
    uint8_t kind;  // 0 empty, 1 StringName, 2 String
    uint8_t length;
    uint8_t bytes[INTERN_MAX_LENGTH];
    union { GodotStringName name; GodotString string; } value;
};
typedef struct Interned Interned;
static const void *intern_text(uint8_t kind, GooseBytes text, Interned *scratch);
static void interned_clear(Interned *entry);

enum { CHUNK_SHIFT = 8, CHUNK_SIZE = 1 << CHUNK_SHIFT };

static Value **chunks;
static size_t chunk_count, chunk_capacity;
static uint32_t slot_count;
static uint32_t *free_slots, *scratch;
static size_t free_count, free_capacity, scratch_count, scratch_capacity;

static inline Value *slot_at(uint32_t slot)
{
    return &chunks[slot >> CHUNK_SHIFT][slot & (CHUNK_SIZE - 1)];
}

static inline uint64_t value_id(const Value *value)
{
    return ((uint64_t)value->generation << 32) | (value->slot + 1u);
}

static inline Value *find_value(uint64_t id)
{
    const uint32_t slot = (uint32_t)id - 1u;
    if (slot >= slot_count) {
        return NULL;
    }
    Value *value = slot_at(slot);
    return value->live && value->generation == (uint32_t)(id >> 32) ? value : NULL;
}

static bool push_slot(uint32_t **list, size_t *count, size_t *capacity, uint32_t slot)
{
    if (*count == *capacity) {
        const size_t grown = *capacity ? *capacity * 2 : 256;
        uint32_t *resized = realloc(*list, grown * sizeof(**list));
        if (!resized) {
            return false;
        }
        *list = resized;
        *capacity = grown;
    }
    (*list)[(*count)++] = slot;
    return true;
}

static Value *allocate_value(void)
{
    uint32_t slot;
    bool reused = free_count > 0;
    if (reused) {
        slot = free_slots[--free_count];
    } else {
        if ((slot_count >> CHUNK_SHIFT) == chunk_count) {
            if (chunk_count == chunk_capacity) {
                const size_t grown = chunk_capacity ? chunk_capacity * 2 : 16;
                Value **resized = realloc(chunks, grown * sizeof(*chunks));
                if (!resized) {
                    return NULL;
                }
                chunks = resized;
                chunk_capacity = grown;
            }
            Value *chunk = calloc(CHUNK_SIZE, sizeof(*chunk));
            if (!chunk) {
                return NULL;
            }
            chunks[chunk_count++] = chunk;
        }
        slot = slot_count++;
    }
    Value *value = slot_at(slot);
    if (!push_slot(&scratch, &scratch_count, &scratch_capacity, slot)) {
        if (reused) {
            free_slots[free_count++] = slot;
        } else {
            slot_count--;
        }
        return NULL;
    }
    value->slot = slot;
    value->live = true;
    value->retained = false;
    if (!value->generation) {
        value->generation = 1;
    }
    return value;
}

static void delete_value(Value *value)
{
    godot.destroy_variant(&value->data);
    value->live = false;
    value->retained = false;
    value->generation++;
    if (!value->generation) {
        value->generation = 1;
    }
    if (!push_slot(&free_slots, &free_count, &free_capacity, value->slot)) {
        return;  // The slot is lost, which only wastes its memory.
    }
}

static void interned_cleanup(void);

void goose_values_cleanup(bool include_retained)
{
    if (include_retained) {
        interned_cleanup();
        for (uint32_t slot = 0; slot < slot_count; slot++) {
            Value *value = slot_at(slot);
            if (value->live) {
                delete_value(value);
            }
        }
        scratch_count = 0;
        return;
    }
    for (size_t i = 0; i < scratch_count; i++) {
        Value *value = slot_at(scratch[i]);
        if (value->live && !value->retained) {
            delete_value(value);
        }
    }
    scratch_count = 0;
}

GDExtensionVariantPtr goose_value_lookup(uint64_t id)
{
    Value *value = find_value(id);
    return value ? &value->data : NULL;
}

uint8_t goose_value_valid(uint64_t id)
{
    return find_value(id) != NULL;
}

uint64_t goose_value_copy(GDExtensionConstVariantPtr original)
{
    Value *value = original ? allocate_value() : NULL;
    if (!value) {
        return 0;
    }
    godot.copy_variant(&value->data, original);
    return value_id(value);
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
    Value *value = find_value(id);
    if (value) {
        delete_value(value);
    }
}

static uint64_t from_type(GDExtensionVariantType type, void *source)
{
    Value *value = allocate_value();
    if (!value) {
        return 0;
    }
    static GDExtensionVariantFromTypeConstructorFunc constructors[GDEXTENSION_VARIANT_TYPE_VARIANT_MAX];
    if (!constructors[type]) {
        constructors[type] = godot.variant_from_type(type);
    }
    constructors[type](&value->data, source);
    return value_id(value);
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
    if (type != GDEXTENSION_VARIANT_TYPE_STRING_NAME && type != GDEXTENSION_VARIANT_TYPE_STRING) {
        return 0;
    }
    // Literals are converted once and the Variant copies the cached name or string by reference.
    Interned scratch;
    scratch.kind = 0;
    const void *converted = intern_text(type == GDEXTENSION_VARIANT_TYPE_STRING_NAME ? 1 : 2, text, &scratch);
    const uint64_t id = from_type(type, (void *)converted);
    if (scratch.kind) {
        interned_clear(&scratch);
    }
    return id;
}

static bool to_type(uint64_t id, GDExtensionVariantType type, void *result)
{
    GDExtensionVariantPtr value = goose_value_lookup(id);
    if (!value || godot.variant_type(value) != type) {
        return false;
    }
    static GDExtensionTypeFromVariantConstructorFunc extractors[GDEXTENSION_VARIANT_TYPE_VARIANT_MAX];
    if (!extractors[type]) {
        extractors[type] = godot.type_from_variant(type);
    }
    extractors[type](result, value);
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

uint64_t goose_value_at(uint64_t id, int64_t index)
{
    GDExtensionVariantPtr array = goose_value_lookup(id);
    Value *result = array ? allocate_value() : NULL;
    if (!result) {
        return 0;
    }
    GDExtensionBool ok, out_of_bounds;
    godot.get_indexed(array, index, &result->data, &ok, &out_of_bounds);
    return ok && !out_of_bounds ? value_id(result) : 0;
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
    return ok ? value_id(result) : 0;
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

uint64_t goose_value_construct(uint8_t type, GooseWords ids)
{
    GDExtensionConstVariantPtr args[MAX_CALL_ARGUMENTS];
    Value *result = type < GDEXTENSION_VARIANT_TYPE_VARIANT_MAX && prepare_arguments(ids, args)
        ? allocate_value() : NULL;
    if (!result) {
        return 0;
    }
    GDExtensionCallError error;
    godot.construct_variant(type, &result->data, ids.len ? args : NULL, ids.len, &error);
    return error.error == GDEXTENSION_CALL_OK ? value_id(result) : 0;
}

uint64_t goose_value_call(uint64_t id, GooseBytes name, GooseWords ids)
{
    GDExtensionVariantPtr object = goose_value_lookup(id);
    GDExtensionConstVariantPtr args[MAX_CALL_ARGUMENTS];
    Value *result = object && prepare_arguments(ids, args) ? allocate_value() : NULL;
    if (!result) {
        return 0;
    }
    Interned scratch;
    scratch.kind = 0;
    const GodotStringName *method = intern_text(1, name, &scratch);
    GDExtensionCallError error;
    godot.call_variant(object, method, args, ids.len, &result->data, &error);
    if (scratch.kind) {
        interned_clear(&scratch);
    }
    return error.error == GDEXTENSION_CALL_OK ? value_id(result) : 0;
}

static void *class_tag(const char *class_name)
{
    GodotStringName name;
    godot.new_name(&name, class_name, false);
    void *tag = godot.get_class_tag(&name);
    godot.destroy_name(&name);
    return tag;
}

static bool resolve_method(EngineMethod *method)
{
    if (!method->bind) {
        method->bind = goose_godot_bind(method->class_name, method->method_name, method->hash);
        method->tag = class_tag(method->class_name);
        for (int i = 0; i < GOOSE_MAX_ARGUMENTS && method->arg_class[i]; i++) {
            method->arg_tag[i] = class_tag(method->arg_class[i]);
        }
    }
    return method->bind && method->tag;
}

static GDExtensionObjectPtr method_receiver(EngineMethod *method, uint64_t id)
{
    if (!method->singleton) {
        return goose_host_object(id);
    }
    if (!method->singleton_object) {
        GodotStringName name;
        godot.new_name(&name, method->class_name, false);
        method->singleton_object = godot.get_singleton(&name);
        godot.destroy_name(&name);
    }
    return method->singleton_object;
}

// An object that passed a class check keeps passing it: object ids are never reused. This cache avoids
// repeating the engine's inheritance walk when a script keeps calling the same object.
enum { CAST_CACHE_SIZE = 256 };
static struct { uint64_t id; void *tag; } cast_cache[CAST_CACHE_SIZE];

static bool object_has_tag(GDExtensionObjectPtr object, uint64_t id, void *tag)
{
    const size_t slot = (size_t)((id ^ ((uintptr_t)tag >> 4)) * 0x9E3779B97F4A7C15ull >> 56);
    if (cast_cache[slot].id == id && cast_cache[slot].tag == tag) {
        return true;
    }
    if (!godot.cast_to(object, tag)) {
        return false;
    }
    cast_cache[slot].id = id;
    cast_cache[slot].tag = tag;
    return true;
}

uint64_t goose_engine_call(uint32_t method_index, uint64_t id, GooseWords ids)
{
    if (method_index >= sizeof(engine_methods) / sizeof(engine_methods[0])) {
        return 0;
    }
    EngineMethod *method = &engine_methods[method_index];
    GDExtensionObjectPtr object = method_receiver(method, id);
    GDExtensionConstVariantPtr args[MAX_CALL_ARGUMENTS];
    if (!object || !resolve_method(method) || !object_has_tag(object, method->singleton ? 0 : id, method->tag) ||
        !prepare_arguments(ids, args)) {
        return 0;
    }
    Value *result = allocate_value();
    if (!result) {
        return 0;
    }
    GDExtensionCallError error;
    godot.call(method->bind, object, args, ids.len, &result->data, &error);
    return error.error == GDEXTENSION_CALL_OK ? value_id(result) : 0;
}

// Names and strings that scripts pass as literals are converted once. An entry is keyed by the address
// of the text and checked against a copy of its bytes, so a reused buffer can never match stale text.
static Interned interned[INTERN_SIZE];

static void interned_clear(Interned *entry)
{
    if (entry->kind == 1) {
        godot.destroy_name(&entry->value.name);
    } else if (entry->kind == 2) {
        godot.destroy_string(&entry->value.string);
    }
    entry->kind = 0;
}

static const void *intern_text(uint8_t kind, GooseBytes text, Interned *scratch)
{
    Interned *entry = scratch;
    if (text.len <= INTERN_MAX_LENGTH) {
        const size_t slot = (size_t)(((uintptr_t)text.data * 31u + (uintptr_t)text.len * 7u + kind) *
            0x9E3779B97F4A7C15ull >> 57);
        entry = &interned[slot];
        if (entry->kind == kind && entry->length == text.len && !memcmp(entry->bytes, text.data, (size_t)text.len)) {
            return &entry->value;
        }
        interned_clear(entry);
        memcpy(entry->bytes, text.data, (size_t)text.len);
        entry->length = (uint8_t)text.len;
    }
    entry->kind = kind;
    if (kind == 1) {
        godot.new_name_bytes(&entry->value.name, (const char *)text.data, text.len);
    } else {
        godot.new_string_bytes(&entry->value.string, (const char *)text.data, text.len);
    }
    return &entry->value;
}

static void interned_cleanup(void)
{
    for (size_t i = 0; i < INTERN_SIZE; i++) {
        interned_clear(&interned[i]);
    }
    memset(cast_cache, 0, sizeof(cast_cache));
    for (size_t i = 0; i < sizeof(engine_methods) / sizeof(engine_methods[0]); i++) {
        engine_methods[i].singleton_object = NULL;
    }
}

typedef struct {
    double *data;
    int64_t len;
} GooseOutputReals;
typedef struct {
    const double *data;
    int64_t len;
} GooseReals;

typedef union {
    int64_t integer;
    uint8_t flag;
    double real;
    float parts[4];
    GDExtensionObjectPtr object;
} Slot;

// Calls an engine method with ptrcall, with no Variant boxing and no allocation. Integers, flags and
// object ids arrive in `ints`; floats and vector components in `reals`; one name or string in `text`.
// The result is returned (integers, flags, objects), or written to `out` (floats and vectors). A void
// method returns 1 on success. Zero means the call was not made.
uint64_t goose_engine_call_typed(uint32_t method_index, uint64_t id, GooseWords ints, GooseReals reals,
    GooseBytes text, GooseOutputReals out)
{
    if (method_index >= sizeof(engine_methods) / sizeof(engine_methods[0])) {
        return 0;
    }
    EngineMethod *method = &engine_methods[method_index];
    GDExtensionObjectPtr object = method_receiver(method, id);
    if (!object || !method->sig || !resolve_method(method) ||
        !object_has_tag(object, method->singleton ? 0 : id, method->tag)) {
        return 0;
    }
    Slot slots[GOOSE_MAX_ARGUMENTS];
    const void *args[GOOSE_MAX_ARGUMENTS];
    Interned scratch;
    scratch.kind = 0;
    int64_t next_int = 0, next_real = 0;
    uint64_t result = 0;
    size_t count = 0;
    for (const char *code = method->sig; *code; code++, count++) {
        Slot *slot = &slots[count];
        args[count] = slot;
        switch (*code) {
        case 'i': case 'b': case 'o': case 'f': case '2': case '3': case 'c': {
            const int64_t reals_needed = *code == 'f' ? 1 : *code == '2' ? 2 : *code == '3' ? 3 : *code == 'c' ? 4 : 0;
            if (reals_needed ? next_real + reals_needed > reals.len : next_int >= ints.len) {
                goto fail;
            }
            if (*code == 'i') {
                slot->integer = (int64_t)ints.data[next_int++];
            } else if (*code == 'b') {
                slot->flag = ints.data[next_int++] != 0;
            } else if (*code == 'o') {
                const uint64_t object_id = ints.data[next_int++];
                slot->object = goose_host_object(object_id);
                if (!slot->object || (method->arg_tag[count] && !object_has_tag(slot->object, object_id,
                    method->arg_tag[count]))) {
                    goto fail;
                }
            } else if (*code == 'f') {
                slot->real = reals.data[next_real++];
            } else {
                for (int64_t k = 0; k < reals_needed; k++) {
                    slot->parts[k] = (float)reals.data[next_real++];
                }
            }
            break;
        }
        case 'n':
            args[count] = intern_text(1, text, &scratch);
            break;
        case 's':
            args[count] = intern_text(2, text, &scratch);
            break;
        default:
            goto fail;
        }
    }
    {
        Slot ret = { 0 };
        godot.ptrcall(method->bind, object, args, &ret);
        switch (method->ret) {
        case 'V': result = 1; break;
        case 'I': result = (uint64_t)ret.integer; break;
        case 'B': result = ret.flag; break;
        case 'O': result = ret.object ? godot.get_instance_id(ret.object) : 0; break;
        case 'F': if (out.len >= 1) { out.data[0] = ret.real; } result = 1; break;
        case 'W': case 'X': case 'C': {
            const int64_t n = method->ret == 'W' ? 2 : method->ret == 'X' ? 3 : 4;
            for (int64_t k = 0; k < n && k < out.len; k++) {
                out.data[k] = ret.parts[k];
            }
            result = 1;
            break;
        }
        default: break;
        }
    }
fail:
    if (scratch.kind) {
        interned_clear(&scratch);
    }
    return result;
}

uint64_t goose_engine_call_typed_void(uint32_t method_index, uint64_t id, GooseWords ints, GooseReals reals,
    GooseBytes text)
{
    return goose_engine_call_typed(method_index, id, ints, reals, text, (GooseOutputReals){ NULL, 0 });
}

typedef struct {
    uint8_t *data;
    int64_t len;
} GooseOutputBytes;

int64_t goose_value_utf8_slice(uint64_t id, int64_t capacity, GooseOutputBytes output)
{
    GodotString string;
    if (capacity < 0 || capacity > output.len || !to_type(id, GDEXTENSION_VARIANT_TYPE_STRING, &string)) {
        return 0;
    }
    const int64_t size = godot.string_to_bytes(&string, capacity ? (char *)output.data : NULL, capacity);
    godot.destroy_string(&string);
    return size;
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
