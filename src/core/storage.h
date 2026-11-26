#ifndef SKI_STORAGE_H
#define SKI_STORAGE_H

#include "core/paths.h"
#include "cJSON.h"
#include <stdbool.h>
#include <stddef.h>

typedef struct SkiStorage {
    const SkiPaths *paths;
    size_t max_file_bytes; // Safety cap for LoadText/LoadJSON (default 16 MiB)
} SkiStorage;

// Initializes storage sandboxed to paths->save_root (safe in windowed and --headless modes)
SkiStorage SkiStorageInit(const SkiPaths *paths);

// Ensures the root saves/ directory exists on disk
bool SkiStorageEnsureRoot(const SkiStorage *st);

// Sandboxed file queries (rel_path must stay inside saves/, e.g. "settings.json" or "slots/run1.json")
bool SkiStorageExists(const SkiStorage *st, const char *rel_path);
bool SkiStorageDelete(const SkiStorage *st, const char *rel_path);

// Sandboxed plain-text persistence (atomic write via .tmp + rename)
bool SkiStorageSaveText(const SkiStorage *st, const char *rel_path, const char *text);

// Returns a heap-allocated NUL-terminated string, or NULL on failure. Free with SkiStorageFreeText().
char *SkiStorageLoadText(const SkiStorage *st, const char *rel_path, size_t *out_len);
void SkiStorageFreeText(char *text);

// Sandboxed JSON persistence backed by cJSON
bool SkiStorageSaveJSON(const SkiStorage *st, const char *rel_path, const cJSON *root, bool pretty);

// Parses JSON file into a cJSON tree, or returns NULL on missing/invalid file. Free with cJSON_Delete().
cJSON *SkiStorageLoadJSON(const SkiStorage *st, const char *rel_path);

#endif