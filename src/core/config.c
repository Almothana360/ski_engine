#include "core/config.h"
#include "raylib.h"
#include "lua.h"
#include "lauxlib.h"
#include "lualib.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int ClampInt(int v, int lo, int hi) {
    if (v < lo) return lo;
    if (v > hi) return hi;
    return v;
}

static void ReadLuaInt(lua_State *L, int table_idx, const char *key, int *dst, int lo, int hi) {
    lua_getfield(L, table_idx, key);
    if (lua_isinteger(L, -1) || lua_isnumber(L, -1)) {
        *dst = ClampInt((int)lua_tointeger(L, -1), lo, hi);
    }
    lua_pop(L, 1);
}

static void ReadLuaFloat(lua_State *L, int table_idx, const char *key, float *dst, float lo, float hi) {
    lua_getfield(L, table_idx, key);
    if (lua_isnumber(L, -1)) {
        float v = (float)lua_tonumber(L, -1);
        if (v < lo) v = lo;
        if (v > hi) v = hi;
        *dst = v;
    }
    lua_pop(L, 1);
}

static void ReadLuaBool(lua_State *L, int table_idx, const char *key, bool *dst) {
    lua_getfield(L, table_idx, key);
    if (lua_isboolean(L, -1)) {
        *dst = lua_toboolean(L, -1) != 0;
    }
    lua_pop(L, 1);
}

static void ReadLuaString(lua_State *L, int table_idx, const char *key, char *dst, size_t dst_size) {
    lua_getfield(L, table_idx, key);
    if (lua_isstring(L, -1)) {
        const char *s = lua_tostring(L, -1);
        if (s && s[0] != '\0') {
            snprintf(dst, dst_size, "%s", s);
        }
    }
    lua_pop(L, 1);
}

void SkiConfigSetDefaults(SkiConfig *cfg) {
    memset(cfg, 0, sizeof(*cfg));
    snprintf(cfg->title, sizeof(cfg->title), "Ski Engine");
    snprintf(cfg->entry_script, sizeof(cfg->entry_script), "main.lua");

    cfg->window_width        = 1280;
    cfg->window_height       = 720;
    cfg->target_fps          = 60;
    cfg->fixed_hz            = 60;
    cfg->shadow_resolution   = 2048;
    cfg->fullscreen          = false;
    cfg->vsync               = true;
    cfg->msaa_4x             = true;
    cfg->resizable           = true;
    cfg->show_fps            = false;
    cfg->ui_reference_height = 720.0f;
    cfg->ui_max_aspect       = 16.0f / 9.0f;
    cfg->headless            = false;
}

static void PrintUsage(const char *exe_name) {
    printf("Usage: %s [options] [game_folder]\n\n", exe_name ? exe_name : "ski");
    printf("Options:\n");
    printf("  --headless          Run without opening a window/GPU (dedicated server mode)\n");
    printf("  --width <px>        Override window width\n");
    printf("  --height <px>       Override window height\n");
    printf("  --fps <n>           Override target FPS (0 = uncapped)\n");
    printf("  --fullscreen        Start in fullscreen mode\n");
    printf("  -h, --help          Show this help message\n");
}

bool SkiConfigParseCLI(SkiConfig *cfg, int argc, char **argv) {
    for (int i = 1; i < argc; i++) {
        const char *arg = argv[i];

        if (strcmp(arg, "-h") == 0 || strcmp(arg, "--help") == 0) {
            PrintUsage(argc > 0 ? argv[0] : "ski");
            return false;
        } else if (strcmp(arg, "--headless") == 0) {
            cfg->headless = true;
            cfg->cli_set_headless = true;
        } else if (strcmp(arg, "--fullscreen") == 0) {
            cfg->fullscreen = true;
            cfg->cli_set_fullscreen = true;
        } else if (strcmp(arg, "--width") == 0 && i + 1 < argc) {
            cfg->window_width = ClampInt(atoi(argv[++i]), 320, 7680);
            cfg->cli_set_width = true;
        } else if (strcmp(arg, "--height") == 0 && i + 1 < argc) {
            cfg->window_height = ClampInt(atoi(argv[++i]), 240, 4320);
            cfg->cli_set_height = true;
        } else if (strcmp(arg, "--fps") == 0 && i + 1 < argc) {
            cfg->target_fps = ClampInt(atoi(argv[++i]), 0, 1000);
            cfg->cli_set_fps = true;
        } else if (arg[0] != '-') {
            snprintf(cfg->game_dir_arg, sizeof(cfg->game_dir_arg), "%s", arg);
        } else {
            printf("[Ski] Warning: unknown CLI flag '%s'\n", arg);
        }
    }
    return true;
}

bool SkiConfigLoadConfLua(SkiConfig *cfg, const SkiPaths *paths, char *err_buf, size_t err_size) {
    if (err_buf && err_size > 0) err_buf[0] = '\0';
    if (!paths || !paths->has_conf) return true;

    char conf_path[SKI_PATH_MAX];
    if (!SkiPathsResolveGame(paths, "conf.lua", conf_path, sizeof(conf_path))) {
        return true;
    }

    lua_State *L = luaL_newstate();
    if (!L) {
        if (err_buf) snprintf(err_buf, err_size, "Failed to allocate Lua state for conf.lua");
        return false;
    }

    // Minimal safe stdlib subset for config files (no io/os/package access)
    luaL_requiref(L, "_G", luaopen_base, 1);         lua_pop(L, 1);
    luaL_requiref(L, LUA_MATHLIBNAME, luaopen_math, 1);   lua_pop(L, 1);
    luaL_requiref(L, LUA_STRLIBNAME, luaopen_string, 1);  lua_pop(L, 1);
    luaL_requiref(L, LUA_TABLIBNAME, luaopen_table, 1);   lua_pop(L, 1);

    if (luaL_loadfile(L, conf_path) != LUA_OK || lua_pcall(L, 0, 1, 0) != LUA_OK) {
        const char *msg = lua_tostring(L, -1);
        if (err_buf) snprintf(err_buf, err_size, "conf.lua error: %s", msg ? msg : "unknown");
        lua_close(L);
        return false;
    }

    if (!lua_istable(L, -1)) {
        if (err_buf) snprintf(err_buf, err_size, "conf.lua must return a config table");
        lua_close(L);
        return false;
    }

    int tbl = lua_gettop(L);

    ReadLuaString(L, tbl, "title", cfg->title, sizeof(cfg->title));
    ReadLuaString(L, tbl, "entry", cfg->entry_script, sizeof(cfg->entry_script));

    if (!cfg->cli_set_width)      ReadLuaInt(L, tbl, "width", &cfg->window_width, 320, 7680);
    if (!cfg->cli_set_height)     ReadLuaInt(L, tbl, "height", &cfg->window_height, 240, 4320);
    if (!cfg->cli_set_fps)        ReadLuaInt(L, tbl, "target_fps", &cfg->target_fps, 0, 1000);
    if (!cfg->cli_set_fullscreen) ReadLuaBool(L, tbl, "fullscreen", &cfg->fullscreen);
    if (!cfg->cli_set_headless)   ReadLuaBool(L, tbl, "headless", &cfg->headless);

    ReadLuaInt(L, tbl, "fixed_hz", &cfg->fixed_hz, 20, 240);
    ReadLuaInt(L, tbl, "shadow_resolution", &cfg->shadow_resolution, 512, 4096);
    ReadLuaBool(L, tbl, "vsync", &cfg->vsync);
    ReadLuaBool(L, tbl, "msaa", &cfg->msaa_4x);
    ReadLuaBool(L, tbl, "resizable", &cfg->resizable);
    ReadLuaBool(L, tbl, "show_fps", &cfg->show_fps);
    ReadLuaFloat(L, tbl, "ui_reference_height", &cfg->ui_reference_height, 360.0f, 2160.0f);
    ReadLuaFloat(L, tbl, "ui_max_aspect", &cfg->ui_max_aspect, 1.25f, 4.0f);

    lua_close(L);
    return true;
}

unsigned int SkiConfigBuildWindowFlags(const SkiConfig *cfg) {
    unsigned int flags = 0;
    if (cfg->resizable)  flags |= FLAG_WINDOW_RESIZABLE;
    if (cfg->msaa_4x)    flags |= FLAG_MSAA_4X_HINT;
    if (cfg->vsync)      flags |= FLAG_VSYNC_HINT;
    if (cfg->fullscreen) flags |= FLAG_FULLSCREEN_MODE;
    return flags;
}