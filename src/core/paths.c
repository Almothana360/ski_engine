#include "core/paths.h"
#include "raylib.h"
#include <ctype.h>
#include <stdio.h>
#include <string.h>

static void NormalizeSlashes(char *path) {
    for (size_t i = 0; path[i] != '\0'; i++) {
        if (path[i] == '\\') path[i] = '/';
    }
    size_t len = strlen(path);
    while (len > 1 && path[len - 1] == '/') {
        // Keep drive roots like "C:/" intact
        if (len == 3 && isalpha((unsigned char)path[0]) && path[1] == ':') break;
        path[len - 1] = '\0';
        len--;
    }
}

static bool IsAbsolutePath(const char *path) {
    if (!path || path[0] == '\0') return false;
    if (path[0] == '/' || path[0] == '\\') return true;
    if (isalpha((unsigned char)path[0]) && path[1] == ':') return true;
    return false;
}

static bool HasParentTraversal(const char *rel) {
    if (!rel) return true;
    const char *p = rel;
    while (*p != '\0') {
        while (*p == '/' || *p == '\\') p++;
        if (p[0] == '.' && p[1] == '.' && (p[2] == '/' || p[2] == '\\' || p[2] == '\0')) {
            return true;
        }
        while (*p != '\0' && *p != '/' && *p != '\\') p++;
    }
    return false;
}

static bool JoinPath(const char *base, const char *rel, char *out_buf, size_t out_size) {
    if (!base || !rel || !out_buf || out_size == 0) return false;
    while (*rel == '/' || *rel == '\\') rel++;

    int written;
    if (rel[0] == '\0') {
        written = snprintf(out_buf, out_size, "%s", base);
    } else {
        written = snprintf(out_buf, out_size, "%s/%s", base, rel);
    }

    if (written < 0 || (size_t)written >= out_size) {
        out_buf[0] = '\0';
        return false;
    }
    NormalizeSlashes(out_buf);
    return true;
}

static bool EndsWithIgnoreCase(const char *str, const char *suffix) {
    size_t str_len = strlen(str);
    size_t suf_len = strlen(suffix);
    if (str_len < suf_len) return false;

    const char *tail = str + (str_len - suf_len);
    for (size_t i = 0; i < suf_len; i++) {
        if (tolower((unsigned char)tail[i]) != tolower((unsigned char)suffix[i])) return false;
    }
    return true;
}

static void ValidateGameFolder(SkiPaths *paths) {
    char conf_path[SKI_PATH_MAX];
    char entry_path[SKI_PATH_MAX];

    paths->has_conf = false;
    paths->has_game = false;

    if (paths->game_root[0] == '\0' || !DirectoryExists(paths->game_root)) {
        return;
    }

    if (JoinPath(paths->game_root, "conf.lua", conf_path, sizeof(conf_path))) {
        paths->has_conf = FileExists(conf_path);
    }

    if (JoinPath(paths->game_root, paths->entry_script, entry_path, sizeof(entry_path)) &&
        FileExists(entry_path)) {
        paths->has_game = true;
        snprintf(paths->status_reason, sizeof(paths->status_reason), "Loaded game from %s", paths->game_root);
    } else {
        snprintf(paths->status_reason, sizeof(paths->status_reason),
                 "No %s found in folder", paths->entry_script);
    }

    JoinPath(paths->game_root, "saves", paths->save_root, sizeof(paths->save_root));
}

void SkiPathsInit(SkiPaths *paths, const char *game_arg) {
    memset(paths, 0, sizeof(*paths));
    snprintf(paths->entry_script, sizeof(paths->entry_script), "main.lua");

    // 1. Engine root from executable directory
    const char *app_dir = GetApplicationDirectory();
    if (app_dir && app_dir[0] != '\0') {
        snprintf(paths->engine_root, sizeof(paths->engine_root), "%s", app_dir);
    } else {
        snprintf(paths->engine_root, sizeof(paths->engine_root), "%s", GetWorkingDirectory());
    }
    NormalizeSlashes(paths->engine_root);

    // Default save root if no game is loaded
    JoinPath(paths->engine_root, "saves", paths->save_root, sizeof(paths->save_root));

    // 2. Game root from explicit CLI path (or drag-and-drop folder onto ski.exe)
    if (game_arg && game_arg[0] != '\0') {
        char candidate[SKI_PATH_MAX];
        if (IsAbsolutePath(game_arg)) {
            snprintf(candidate, sizeof(candidate), "%s", game_arg);
            NormalizeSlashes(candidate);
        } else {
            char cwd[SKI_PATH_MAX];
            snprintf(cwd, sizeof(cwd), "%s", GetWorkingDirectory());
            NormalizeSlashes(cwd);
            JoinPath(cwd, game_arg, candidate, sizeof(candidate));
        }

        if (FileExists(candidate) && EndsWithIgnoreCase(candidate, ".lua")) {
            // Allow launching directly with: ski.exe path/to/main.lua
            const char *dir = GetDirectoryPath(candidate);
            snprintf(paths->game_root, sizeof(paths->game_root), "%s", dir);
            NormalizeSlashes(paths->game_root);

            const char *fname = GetFileName(candidate);
            snprintf(paths->entry_script, sizeof(paths->entry_script), "%s", fname);
            ValidateGameFolder(paths);
        } else if (DirectoryExists(candidate)) {
            snprintf(paths->game_root, sizeof(paths->game_root), "%s", candidate);
            ValidateGameFolder(paths);
        } else {
            snprintf(paths->status_reason, sizeof(paths->status_reason),
                     "Game folder not found: %s", game_arg);
        }
        return;
    }

    // 3. Zero-argument shipping fallback:
    //    Checks <engine_root>/{main.lua|conf.lua}, then <engine_root>/game/{main.lua|conf.lua}
    char probe_main[SKI_PATH_MAX];
    char probe_conf[SKI_PATH_MAX];
    bool root_has_main = JoinPath(paths->engine_root, "main.lua", probe_main, sizeof(probe_main)) && FileExists(probe_main);
    bool root_has_conf = JoinPath(paths->engine_root, "conf.lua", probe_conf, sizeof(probe_conf)) && FileExists(probe_conf);
    if (root_has_main || root_has_conf) {
        snprintf(paths->game_root, sizeof(paths->game_root), "%s", paths->engine_root);
        ValidateGameFolder(paths);
        return;
    }

    char sibling_game[SKI_PATH_MAX];
    if (JoinPath(paths->engine_root, "game", sibling_game, sizeof(sibling_game)) && DirectoryExists(sibling_game)) {
        bool sub_has_main = JoinPath(sibling_game, "main.lua", probe_main, sizeof(probe_main)) && FileExists(probe_main);
        bool sub_has_conf = JoinPath(sibling_game, "conf.lua", probe_conf, sizeof(probe_conf)) && FileExists(probe_conf);
        if (sub_has_main || sub_has_conf) {
            snprintf(paths->game_root, sizeof(paths->game_root), "%s", sibling_game);
            ValidateGameFolder(paths);
            return;
        }
    }

    snprintf(paths->status_reason, sizeof(paths->status_reason), "No game folder provided");
}

void SkiPathsApplyEntryScript(SkiPaths *paths, const char *entry_script) {
    if (!paths || !entry_script || entry_script[0] == '\0') return;
    if (IsAbsolutePath(entry_script) || HasParentTraversal(entry_script)) return;

    snprintf(paths->entry_script, sizeof(paths->entry_script), "%s", entry_script);
    ValidateGameFolder(paths);
}

bool SkiPathsResolveGame(const SkiPaths *paths, const char *rel_path, char *out_buf, size_t out_size) {
    if (!paths || paths->game_root[0] == '\0' || !rel_path) return false;
    if (IsAbsolutePath(rel_path) || HasParentTraversal(rel_path)) return false;
    return JoinPath(paths->game_root, rel_path, out_buf, out_size);
}

bool SkiPathsResolveEngine(const SkiPaths *paths, const char *rel_path, char *out_buf, size_t out_size) {
    if (!paths || paths->engine_root[0] == '\0' || !rel_path) return false;
    if (IsAbsolutePath(rel_path) || HasParentTraversal(rel_path)) return false;
    return JoinPath(paths->engine_root, rel_path, out_buf, out_size);
}

bool SkiPathsResolveShader(const SkiPaths *paths, const char *shader_name, char *out_buf, size_t out_size) {
    if (!paths || !shader_name || !out_buf || out_size == 0) return false;
    if (IsAbsolutePath(shader_name) || HasParentTraversal(shader_name)) return false;

    char rel[256];
    snprintf(rel, sizeof(rel), "shaders/%s", shader_name);

    // 1. Per-game shader override
    if (paths->game_root[0] != '\0' &&
        JoinPath(paths->game_root, rel, out_buf, out_size) &&
        FileExists(out_buf)) {
        return true;
    }

    // 2. Engine default shader next to ski.exe
    if (JoinPath(paths->engine_root, rel, out_buf, out_size) && FileExists(out_buf)) {
        return true;
    }

    // 3. Working directory fallback (handy when launching from an IDE before post-build sync)
    if (FileExists(rel)) {
        snprintf(out_buf, out_size, "%s", rel);
        return true;
    }

    out_buf[0] = '\0';
    return false;
}

bool SkiPathsResolveSave(const SkiPaths *paths, const char *rel_path, char *out_buf, size_t out_size) {
    if (!paths || paths->save_root[0] == '\0' || !rel_path) return false;
    if (IsAbsolutePath(rel_path) || HasParentTraversal(rel_path)) return false;
    return JoinPath(paths->save_root, rel_path, out_buf, out_size);
}

void SkiPathsBuildLuaPackagePath(const SkiPaths *paths, char *out_buf, size_t out_size) {
    if (!out_buf || out_size == 0) return;
    if (!paths || paths->game_root[0] == '\0') {
        out_buf[0] = '\0';
        return;
    }
    snprintf(out_buf, out_size, "%s/?.lua;%s/?/init.lua", paths->game_root, paths->game_root);
}