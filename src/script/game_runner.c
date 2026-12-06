#include "script/game_runner.h"
#include "raylib.h"
#include <ctype.h>
#include <stdio.h>
#include <string.h>

static uint64_t Fnv1aString(const char *s) {
    uint64_t h = 14695981039346656037ULL;
    if (!s) return h;
    for (const unsigned char *p = (const unsigned char *)s; *p != '\0'; p++) {
        h ^= (uint64_t)(*p);
        h *= 1099511628211ULL;
    }
    return h;
}

static uint64_t Mix64(uint64_t x) {
    x ^= x >> 30;
    x *= 0xbf58476d1ce4e5b9ULL;
    x ^= x >> 27;
    x *= 0x94d049bb133111ebULL;
    x ^= x >> 31;
    return x;
}

static bool PathInSavesFolder(const char *path) {
    if (!path) return false;
    return (strstr(path, "/saves/") != NULL || strstr(path, "\\saves\\") != NULL);
}

// Order-independent 64-bit fingerprint over all .lua paths and mtimes under game_root
static uint64_t ComputeLuaTreeFingerprint(const SkiPaths *paths) {
    if (!paths || !paths->has_game || paths->game_root[0] == '\0') return 0ULL;
    if (!DirectoryExists(paths->game_root)) return 0ULL;

    FilePathList list = LoadDirectoryFilesEx(paths->game_root, ".lua", true);
    uint64_t hash_xor = 0ULL;
    uint64_t hash_sum = 0ULL;
    uint64_t counted  = 0ULL;

    for (unsigned int i = 0; i < list.count; i++) {
        const char *fpath = list.paths[i];
        if (!fpath || PathInSavesFolder(fpath)) continue;

        long mtime = GetFileModTime(fpath);
        uint64_t entry = Fnv1aString(fpath) ^ Mix64((uint64_t)mtime + 0x9e3779b97f4a7c15ULL);
        hash_xor ^= entry;
        hash_sum += entry;
        counted++;
    }

    UnloadDirectoryFiles(list);
    return Mix64(hash_xor ^ (hash_sum * 0x9e3779b97f4a7c15ULL) ^ counted);
}

static void SetStatusNote(SkiGameRunner *runner, const char *msg, float duration) {
    if (!runner) return;
    snprintf(runner->status_note, sizeof(runner->status_note), "%s", msg ? msg : "");
    runner->status_timer = duration;
}

static void ResetGameSubsystemsForReload(SkiEngineContext *ctx) {
    if (!ctx) return;

    // Allow current scene's on_exit to run cleanly before detaching hooks (if VM isn't errored)
    if (ctx->scenes) {
        SkiSceneCleanupTargets saved_cleanup = ctx->scenes->cleanup;
        SkiSceneShutdown(ctx->scenes);
        *ctx->scenes = SkiSceneInit(saved_cleanup);
    }

    if (ctx->entities) {
        ctx->entities->render_alpha = 1.0f;
        SkiEntitiesSetOutlineMaxDist(ctx->entities, 0.0f);
        SkiEntitiesClearAll(ctx->entities);
        SkiEntitiesFlushDestroy(ctx->entities);
    }

    if (ctx->physics) {
        SkiPhysicsClearScene(ctx->physics);
    }

    if (ctx->terrain) {
        SkiTerrainUnload(ctx->terrain);
    }

    if (ctx->tactical) {
        SkiTacticalClear(ctx->tactical);
    }

    if (ctx->particles) {
        SkiParticlesClear(ctx->particles);
        SkiParticlesSetSpeedLines(ctx->particles, false);
        SkiParticlesSetWind(ctx->particles, false, (Vector3){ 1.0f, 0.0f, 0.0f }, 0.0f);
        SkiParticlesSetSmokeEmitter(ctx->particles, false, (Vector3){ 0.0f, 0.0f, 0.0f });
    }

    if (ctx->assets) {
        SkiAssetsUnloadAll(ctx->assets);
    }

    if (ctx->audio) {
        SkiAudioStopMusic(ctx->audio, 0.0f);
        SkiAudioStopAllLoops(ctx->audio);
        SkiAudioUnloadScope(ctx->audio, SKI_AUDIO_SCOPE_SCENE);
    }

    if (ctx->camera) {
        SkiCameraReset(ctx->camera);
    }

    if (ctx->ui) {
        SkiUISetDefaultFont(ctx->ui, SKI_INVALID_ASSET);
        SkiUIClearSkin(ctx->ui);
        SkiUIClearCursor(ctx->ui);
        SkiUIResetFocus(ctx->ui);
    }

    if (ctx->env) {
        SkiEnvClearPointLights(ctx->env);
        SkiEnvApplyPreset(ctx->env, SKI_ENV_DAY);
    }

    if (ctx->input) {
        SkiInputSetCursorLocked(ctx->input, false);
        SkiInputRegisterDefaultActions(ctx->input);
    }
}

// -----------------------------------------------------------------------------
// Public API
// -----------------------------------------------------------------------------
SkiGameRunner SkiGameRunnerInit(bool headless) {
    SkiGameRunner r = { 0 };
    r.headless            = headless;
#ifdef SKI_SHIPPING_BUILD
    r.auto_reload_enabled = false;
#else
    r.auto_reload_enabled = !headless;
#endif
    r.poll_interval       = 0.50f;
    r.debounce_delay      = 0.15f;
    return r;
}

bool SkiGameRunnerBindAll(SkiLuaVM *vm, SkiSceneManager *scenes) {
    if (!vm || !vm->L) return false;
    bool ok = SkiLuaBindScene(vm)
           && SkiLuaBindCore(vm)
           && SkiLuaBindWorld(vm)
           && SkiLuaBindGameplay(vm);
    if (ok && scenes) {
        SkiLuaSceneAttach(vm, scenes);
    }
    return ok;
}

bool SkiGameRunnerBoot(SkiGameRunner *runner, SkiLuaVM *vm) {
    if (!runner || !vm || !vm->L) return false;
    const SkiPaths *paths = vm->ctx.paths;

    if (!paths || !paths->has_game) {
        runner->game_booted = false;
        return false;
    }

    SkiLuaClearError(vm);
    if (!SkiGameRunnerBindAll(vm, vm->ctx.scenes)) {
        return false;
    }

    runner->last_fingerprint = ComputeLuaTreeFingerprint(paths);
    runner->poll_timer       = 0.0f;
    runner->debounce_timer   = 0.0f;
    runner->reload_pending   = false;
    runner->game_booted      = true;

    TraceLog(LOG_INFO, "SKI RUNNER: Booting game '%s' (%s)", paths->game_root, paths->entry_script);

    bool ok = SkiLuaDoFile(vm, paths->entry_script);
    if (ok && vm->ctx.scenes) {
        // Enter initial scene immediately so on_enter errors surface during boot
        SkiSceneProcessPending(vm->ctx.scenes);
        ok = !SkiLuaHasError(vm);
    }

    if (ok) {
        SetStatusNote(runner, "Game booted", 1.8f);
    }
    return ok;
}

bool SkiGameRunnerReload(SkiGameRunner *runner, SkiLuaVM *vm, const char *reason) {
    if (!runner || !vm) return false;
    const SkiPaths *paths = vm->ctx.paths;
    if (!paths || !paths->has_game) return false;

    TraceLog(LOG_INFO, "SKI RUNNER: Reloading game (%s)", reason ? reason : "manual");

    // If VM is already errored, detach Lua hooks first so shutdown won't run broken scripts
    if (SkiLuaHasError(vm) && vm->ctx.scenes) {
        SkiLuaSceneAttach(NULL, vm->ctx.scenes);
    }

    ResetGameSubsystemsForReload(&vm->ctx);

    if (vm->ctx.scenes) {
        SkiLuaSceneAttach(NULL, vm->ctx.scenes);
    }

    if (!SkiLuaReset(vm)) {
        return false;
    }

    runner->reload_count++;
    bool ok = SkiGameRunnerBoot(runner, vm);

    if (ok) {
        char msg[128];
        snprintf(msg, sizeof(msg), "Hot-reloaded Lua game (#%d)", runner->reload_count);
        SetStatusNote(runner, msg, 2.2f);
    } else {
        SetStatusNote(runner, "Reload failed (see Lua error overlay)", 2.5f);
    }
    return ok;
}

bool SkiGameRunnerUpdate(SkiGameRunner *runner, SkiLuaVM *vm, float dt) {
    if (!runner || !vm) return false;

    if (runner->status_timer > 0.0f) {
        runner->status_timer -= dt;
        if (runner->status_timer < 0.0f) runner->status_timer = 0.0f;
    }

    const SkiPaths *paths = vm->ctx.paths;
    if (runner->headless || !paths || !paths->has_game) {
        return false;
    }
#ifdef SKI_SHIPPING_BUILD
    return false;
#endif

    // F7 toggles auto hot-reload watcher
    if (IsKeyPressed(KEY_F7)) {
        runner->auto_reload_enabled = !runner->auto_reload_enabled;
        SetStatusNote(runner,
                      runner->auto_reload_enabled ? "Lua auto-reload: ON" : "Lua auto-reload: OFF",
                      2.0f);
    }

    // F6 forces immediate clean reload
    if (IsKeyPressed(KEY_F6)) {
        SkiGameRunnerReload(runner, vm, "F6 manual");
        return true;
    }

    if (!runner->auto_reload_enabled) {
        return false;
    }

    if (runner->reload_pending) {
        runner->debounce_timer -= dt;
        if (runner->debounce_timer <= 0.0f) {
            runner->reload_pending = false;
            SkiGameRunnerReload(runner, vm, "file changed");
            return true;
        }
        return false;
    }

    runner->poll_timer += dt;
    if (runner->poll_timer >= runner->poll_interval) {
        runner->poll_timer = 0.0f;
        uint64_t fp = ComputeLuaTreeFingerprint(paths);
        if (fp != 0ULL && runner->last_fingerprint != 0ULL && fp != runner->last_fingerprint) {
            runner->last_fingerprint = fp;
            runner->reload_pending   = true;
            runner->debounce_timer   = runner->debounce_delay;
        }
    }

    return false;
}

bool SkiGameRunnerIsGameActive(const SkiGameRunner *runner, const SkiLuaVM *vm) {
    if (!runner || !vm || !vm->ctx.paths) return false;
    return vm->ctx.paths->has_game && runner->game_booted;
}

// Draws multi-line text wrapped cleanly inside a pixel box
static void DrawErrorTextWrapped(const char *text, int x, int y, int max_w, int max_h,
                                 int font_size, Color color) {
    if (!text || text[0] == '\0') return;
    int line_h = font_size + 6;
    int cur_y  = y;
    const char *p = text;

    while (*p != '\0' && (cur_y + font_size) <= (y + max_h)) {
        // Extract up to newline or width limit
        char line[256];
        int len = 0;

        while (*p != '\0' && *p != '\n' && len < (int)sizeof(line) - 1) {
            char ch = (*p == '\t') ? ' ' : *p;
            line[len] = ch;
            line[len + 1] = '\0';

            if (MeasureText(line, font_size) > max_w && len > 0) {
                line[len] = '\0';
                break;
            }
            len++;
            p++;
        }

        if (*p == '\n') p++;

        DrawText(line, x, cur_y, font_size, color);
        cur_y += line_h;
    }
}

void SkiGameRunnerDrawErrorOverlay(const SkiGameRunner *runner, const SkiLuaVM *vm) {
    if (!runner || runner->headless || !vm || !SkiLuaHasError(vm)) return;

    int sw = GetScreenWidth();
    int sh = GetScreenHeight();
    DrawRectangle(0, 0, sw, sh, (Color){ 18, 8, 12, 224 });

    int pad   = 36;
    int box_w = sw - pad * 2;
    int box_h = sh - pad * 2;
    if (box_w < 320) box_w = 320;
    if (box_h < 220) box_h = 220;

    Rectangle box = { (float)pad, (float)pad, (float)box_w, (float)box_h };
    DrawRectangleRec(box, (Color){ 28, 16, 22, 245 });
    DrawRectangleLinesEx(box, 3.0f, (Color){ 235, 78, 92, 255 });

    // Top banner
    DrawRectangle(pad, pad, box_w, 54, (Color){ 165, 34, 48, 255 });
    DrawText("LUA RUNTIME / SYNTAX ERROR", pad + 20, pad + 14, 24, RAYWHITE);

    if (vm->ctx.paths && vm->ctx.paths->entry_script[0] != '\0') {
        char info[256];
        snprintf(info, sizeof(info), "Entry: %s   |   Reloads: %d",
                 vm->ctx.paths->entry_script, runner->reload_count);
        int iw = MeasureText(info, 16);
        DrawText(info, pad + box_w - iw - 20, pad + 19, 16, (Color){ 255, 220, 224, 255 });
    }

    // Error & stack traceback body
    DrawErrorTextWrapped(SkiLuaGetLastError(vm),
                         pad + 22, pad + 72,
                         box_w - 44, box_h - 134,
                         18, (Color){ 255, 232, 232, 255 });

    // Footer instructions
    int footer_y = pad + box_h - 46;
    DrawRectangle(pad + 3, footer_y, box_w - 6, 43, (Color){ 20, 12, 16, 255 });
    const char *hint = runner->auto_reload_enabled
        ? "[F6] Reload Now   |   Save any .lua file to auto-reload   |   [F7] Toggle Auto-Reload"
        : "[F6] Reload Now   |   [F7] Enable Auto-Reload on Save";
    DrawText(hint, pad + 20, footer_y + 13, 17, GOLD);
}