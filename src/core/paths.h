#ifndef SKI_PATHS_H
#define SKI_PATHS_H

#include <stdbool.h>
#include <stddef.h>

#define SKI_PATH_MAX 512

typedef struct SkiPaths {
    char engine_root[SKI_PATH_MAX];
    char game_root[SKI_PATH_MAX];
    char save_root[SKI_PATH_MAX];
    char entry_script[128];
    bool has_game;
    bool has_conf;
    char status_reason[160];
} SkiPaths;

// Resolves Engine Root (from ski.exe location) and Game Root (from CLI arg or sibling fallback).
// Safe to call before InitWindow() and in --headless mode.
void SkiPathsInit(SkiPaths *paths, const char *game_arg);

// Updates the entry script (e.g. if conf.lua specifies entry = "src/boot.lua") and re-validates.
void SkiPathsApplyEntryScript(SkiPaths *paths, const char *entry_script);

// Resolves a relative path inside the active game folder (rejects ".." traversal and absolute paths).
bool SkiPathsResolveGame(const SkiPaths *paths, const char *rel_path, char *out_buf, size_t out_size);

// Resolves a relative path inside the engine directory.
bool SkiPathsResolveEngine(const SkiPaths *paths, const char *rel_path, char *out_buf, size_t out_size);

// Checks <game_root>/shaders/<name> first, then <engine_root>/shaders/<name>, then CWD shaders/<name>.
bool SkiPathsResolveShader(const SkiPaths *paths, const char *shader_name, char *out_buf, size_t out_size);

// Resolves a sandboxed file path inside the active game's saves/ folder.
bool SkiPathsResolveSave(const SkiPaths *paths, const char *rel_path, char *out_buf, size_t out_size);

// Formats Lua package.path entries so require("scenes.menu") resolves from game_root regardless of CWD.
void SkiPathsBuildLuaPackagePath(const SkiPaths *paths, char *out_buf, size_t out_size);

#endif