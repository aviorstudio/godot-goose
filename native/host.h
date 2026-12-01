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
typedef struct __attribute__((packed)) {
    const uint8_t *data;
    int64_t len;
} GooseBytes;

// This header is shared by the ABI adapters, independent of any game.
bool goose_host_running(void);
bool goose_host_enter(void);
void goose_host_leave(void);
GDExtensionObjectPtr goose_host_object(uint64_t id);
GDExtensionMethodBindPtr goose_host_method(const char *class_name, const char *name, uint32_t hash);
void goose_host_error(const char *message);
