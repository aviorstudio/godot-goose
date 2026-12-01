#pragma once

#include <stdbool.h>

#include "gdextension_interface.h"

// Sizes for the official 64-bit Godot 4.7.2 single-precision build.
typedef struct { _Alignas(8) unsigned char storage[8]; } GodotStringName;
typedef struct { _Alignas(8) unsigned char storage[8]; } GodotString;
typedef struct { _Alignas(8) unsigned char storage[24]; } GodotVariant;

typedef struct {
    GDExtensionInterfaceStringNameNewWithLatin1Chars new_name;
    GDExtensionInterfaceStringNameNewWithUtf8CharsAndLen new_name_bytes;
    GDExtensionInterfaceStringNewWithUtf8Chars new_string;
    GDExtensionInterfaceStringNewWithUtf8CharsAndLen new_string_bytes;
    GDExtensionInterfaceStringToUtf8Chars string_to_bytes;
    GDExtensionPtrDestructor destroy_name;
    GDExtensionPtrDestructor destroy_string;
    GDExtensionPtrOperatorEvaluator names_equal;
    GDExtensionInterfaceVariantGetPtrOperatorEvaluator get_operator;
    GDExtensionInterfaceGetVariantFromTypeConstructor variant_from_type;
    GDExtensionInterfaceGetVariantToTypeConstructor type_from_variant;
    GDExtensionInterfaceVariantGetType variant_type;
    GDExtensionInterfaceVariantGetObjectInstanceId variant_object_id;
    GDExtensionInterfaceVariantNewNil new_nil;
    GDExtensionInterfaceVariantNewCopy copy_variant;
    GDExtensionInterfaceVariantConstruct construct_variant;
    GDExtensionInterfaceVariantCall call_variant;
    GDExtensionInterfaceVariantGetIndexed get_indexed;
    GDExtensionInterfaceVariantSetIndexed set_indexed;
    GDExtensionInterfaceVariantGetKeyed get_keyed;
    GDExtensionInterfaceVariantSetKeyed set_keyed;
    GDExtensionInterfaceVariantDestroy destroy_variant;
    GDExtensionInterfaceGlobalGetSingleton get_singleton;
    GDExtensionInterfaceObjectMethodBindPtrcall ptrcall;
    GDExtensionInterfaceObjectMethodBindCall call;
    GDExtensionInterfaceObjectGetInstanceFromId get_instance;
    GDExtensionInterfaceObjectGetInstanceId get_instance_id;
    GDExtensionInterfaceObjectCastTo cast_to;
    GDExtensionInterfaceClassdbGetClassTag get_class_tag;
    GDExtensionInterfaceObjectSetInstance set_instance;
    GDExtensionInterfaceObjectDestroy destroy_object;
    GDExtensionInterfaceClassdbConstructObject3 construct;
    GDExtensionInterfaceClassdbRegisterExtensionClass6 register_class;
    GDExtensionInterfaceClassdbUnregisterExtensionClass unregister_class;
    GDExtensionInterfaceClassdbRegisterExtensionClassMethod register_method;
    GDExtensionInterfaceClassdbRegisterExtensionClassProperty register_property;
    GDExtensionInterfaceClassdbRegisterExtensionClassSignal register_signal;
    GDExtensionInterfacePrintError print_error;
    GDExtensionInterfaceRegisterMainLoopCallbacks register_loop;
} GodotApi;

extern GodotApi godot;

bool goose_godot_load_api(GDExtensionInterfaceGetProcAddress lookup);
GDExtensionMethodBindPtr goose_godot_bind(const char *class_name, const char *method_name, GDExtensionInt hash);
uint8_t goose_godot_node2d_is_valid(uint64_t id);
uint8_t goose_godot_node2d_translate(uint64_t id, float x, float y);
GDExtensionPtrOperatorEvaluator goose_godot_variant_equal(GDExtensionVariantType type);
