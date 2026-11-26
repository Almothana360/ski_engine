#ifndef SKI_CONFIG_H
#define SKI_CONFIG_H

#include "core/paths.h"
#include <stdbool.h>
#include <stddef.h>

typedef struct SkiConfig {
    // Window & rendering settings
    char title[128];
    int window_width;
    int window_height;
    int target_fps;
    int fixed_hz;
    int shadow_resolution;
    bool fullscreen;
    bool vsync;
    bool msaa_4x;
    bool resizable;
    bool show_fps;

    // UI scaling defaults (720p virtual reference height + ultrawide safe-margin)
    float ui_reference_height;
    float ui_max_aspect;

    // Runtime & entry settings
    bool headless;
    char entry_script[128];
    char game_dir_arg[SKI_PATH_MAX];

    // Tracks explicit CLI overrides so CLI flags always beat conf.lua
    bool cli_set_width;
    bool cli_set_height;
    bool cli_set_fps;
    bool cli_set_fullscreen;
    bool cli_set_headless;
} SkiConfig;

void SkiConfigSetDefaults(SkiConfig *cfg);

// Parses CLI flags and positional <game_dir>. Returns false if --help was printed.
bool SkiConfigParseCLI(SkiConfig *cfg, int argc, char **argv);

// Executes <game_root>/conf.lua in a sandboxed Lua 5.4 state before InitWindow().
bool SkiConfigLoadConfLua(SkiConfig *cfg, const SkiPaths *paths, char *err_buf, size_t err_size);

// Translates SkiConfig toggles into raylib SetConfigFlags() bitmask.
unsigned int SkiConfigBuildWindowFlags(const SkiConfig *cfg);

#endif