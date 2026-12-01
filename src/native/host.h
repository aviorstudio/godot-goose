#pragma once

#include "godot_api.h"

#if defined(_WIN32)
#define GOOSE_EXTENSION_EXPORT __declspec(dllexport)
#define GOOSE_THREAD_LOCAL __declspec(thread)
#else
#define GOOSE_EXTENSION_EXPORT __attribute__((visibility("default")))
#define GOOSE_THREAD_LOCAL _Thread_local
#endif

// Goose's ABI for a borrowed byte slice.
#pragma pack(push, 1)
typedef struct {
    const uint8_t *data;
    int64_t len;
} GooseBytes;
typedef struct {
    const uint64_t *data;
    int64_t len;
} GooseWords;
#pragma pack(pop)

// This header is shared by the ABI adapters, independent of any game.
enum { GOOSE_MAX_ARGUMENTS = 8 };
enum { READY, PROCESS, PHYSICS_PROCESS, EXIT_TREE, METHOD, ENTER_TREE, INPUT, DRAW, UNHANDLED_INPUT, EVENT_COUNT };
enum { GOOSE_CALLBACKS = ((1 << EVENT_COUNT) - 1) & ~(1 << METHOD) };
extern const char *const goose_event_names[EVENT_COUNT];
bool goose_host_running(void);
bool goose_host_enter(void);
void goose_host_leave(void);
void goose_host_lifecycle(int64_t class_id, uint64_t object_id, int64_t event, double delta,
    GDExtensionConstVariantPtr argument);
GDExtensionObjectPtr goose_host_object(uint64_t id);
GDExtensionMethodBindPtr goose_host_method(const char *class_name, const char *name, uint32_t hash);
void goose_host_error(const char *message);
void goose_values_cleanup(bool include_retained);
GDExtensionVariantPtr goose_value_lookup(uint64_t id);
uint64_t goose_value_copy(GDExtensionConstVariantPtr value);
bool goose_scripts_start(GDExtensionInterfaceGetProcAddress lookup, GDExtensionClassLibraryPtr owner, bool editor);
void goose_scripts_stop(void);
