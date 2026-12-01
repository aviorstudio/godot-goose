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
    GDExtensionInterfaceGetVariantFromTypeConstructor variant_from_type;
    GDExtensionInterfaceGetVariantToTypeConstructor type_from_variant;
    GDExtensionInterfaceVariantGetType variant_type;
    GDExtensionInterfaceVariantNewNil new_nil;
    GDExtensionInterfaceVariantNewCopy copy_variant;
    GDExtensionInterfaceVariantDestroy destroy_variant;
    GDExtensionInterfaceGlobalGetSingleton get_singleton;
    GDExtensionInterfaceObjectMethodBindPtrcall ptrcall;
    GDExtensionInterfaceObjectMethodBindCall call;
    GDExtensionInterfaceObjectGetInstanceFromId get_instance;
    GDExtensionInterfaceObjectGetInstanceId get_instance_id;
    GDExtensionInterfaceObjectSetInstance set_instance;
    GDExtensionInterfaceClassdbConstructObject3 construct;
    GDExtensionInterfaceClassdbRegisterExtensionClass6 register_class;
    GDExtensionInterfaceClassdbUnregisterExtensionClass unregister_class;
    GDExtensionInterfaceClassdbRegisterExtensionClassMethod register_method;
    GDExtensionInterfaceClassdbRegisterExtensionClassProperty register_property;
    GDExtensionInterfaceClassdbRegisterExtensionClassSignal register_signal;
    GDExtensionInterfacePrintError print_error;
} GodotApi;

extern GodotApi godot;

bool goose_godot_load_api(GDExtensionInterfaceGetProcAddress lookup);
GDExtensionMethodBindPtr goose_godot_bind(const char *class_name, const char *method_name, GDExtensionInt hash);
uint8_t goose_godot_node2d_is_valid(uint64_t id);
uint8_t goose_godot_node2d_translate(uint64_t id, float x, float y);
