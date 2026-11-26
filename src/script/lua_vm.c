#include "script/lua_vm.h"
#include "raylib.h"
#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// Unique addresses used as collision-free Lua registry keys
static const char kRegKeyVM             = 0;
static const char kRegKeyLoadingSentinel = 0;

static void RecordLuaError(SkiLuaVM *vm, const char *msg) {
    if (!vm) return;
    vm->has_error = true;
    snprintf(vm->last_error, sizeof(vm->last_error), "%s",
             (msg && msg[0] != '\0') ? msg : "Unknown Lua error");
    TraceLog(LOG_ERROR, "SKI LUA: %s", vm->last_error);
}

// Rejects absolute paths, drive prefixes, and directory traversal segments
static bool IsSafeRelativeScriptPath(const char *path) {
    if (!path || path[0] == '\0') return false;
    if (path[0] == '/' || path[0] == '\\') return false;

    for (const char *p = path; *p != '\0'; p++) {
        unsigned char ch = (unsigned char)*p;
        if (ch < 32 || ch == ':') return false;
        if (p[0] == '.' && p[1] == '.') {
            bool left_ok  = (p == path) || (p[-1] == '/') || (p[-1] == '\\');
            bool right_ok = (p[2] == '\0') || (p[2] == '/') || (p[2] == '\\');
            if (left_ok && right_ok) return false;
        }
    }
    return true;
}

static char *ReadScriptFileBytes(const char *full_path, size_t *out_len) {
    if (out_len) *out_len = 0;
    if (!full_path || full_path[0] == '\0') return NULL;

    FILE *fp = fopen(full_path, "rb");
    if (!fp) return NULL;

    if (fseek(fp, 0, SEEK_END) != 0) {
        fclose(fp);
        return NULL;
    }

    long fsize = ftell(fp);
    if (fsize < 0 || (size_t)fsize > SKI_LUA_MAX_SCRIPT_BYTES) {
        fclose(fp);
        return NULL;
    }
    rewind(fp);

    size_t len = (size_t)fsize;
    char *buf = (char *)malloc(len + 1);
    if (!buf) {
        fclose(fp);
        return NULL;
    }

    size_t nread = (len > 0) ? fread(buf, 1, len, fp) : 0;
    fclose(fp);

    if (nread != len) {
        free(buf);
        return NULL;
    }

    buf[len] = '\0';
    if (out_len) *out_len = len;
    return buf;
}

static bool ResolveGameScript(const SkiEngineContext *ctx, const char *rel_path,
                              char *out_full, size_t out_size) {
    if (!ctx || !ctx->paths || !IsSafeRelativeScriptPath(rel_path)) return false;
    if (!SkiPathsResolveGame(ctx->paths, rel_path, out_full, out_size)) return false;
    return FileExists(out_full);
}

static int LuaTracebackHandler(lua_State *L) {
    const char *msg = lua_tostring(L, 1);
    if (!msg) {
        if (luaL_callmeta(L, 1, "__tostring") && lua_type(L, -1) == LUA_TSTRING) {
            return 1;
        }
        msg = lua_pushfstring(L, "(error object is a %s value)", luaL_typename(L, 1));
    }
    luaL_traceback(L, L, msg, 1);
    return 1;
}

// -----------------------------------------------------------------------------
// Sandboxed Global Built-ins: print(), require(), engine.log/warn/error
// -----------------------------------------------------------------------------
static int LuaPrint(lua_State *L) {
    int n = lua_gettop(L);
    char line[1024];
    size_t pos = 0;
    line[0] = '\0';

    for (int i = 1; i <= n; i++) {
        size_t len = 0;
        const char *s = luaL_tolstring(L, i, &len);
        if (i > 1 && pos + 1 < sizeof(line)) {
            line[pos++] = '\t';
        }
        if (s && len > 0 && pos + 1 < sizeof(line)) {
            size_t avail = sizeof(line) - 1 - pos;
            size_t copy = (len < avail) ? len : avail;
            memcpy(line + pos, s, copy);
            pos += copy;
        }
        line[pos] = '\0';
        lua_pop(L, 1); // Pop string pushed by luaL_tolstring
    }

    printf("[Lua] %s\n", line);
    fflush(stdout);
    return 0;
}

static int LuaEngineLog(lua_State *L) {
    const char *msg = luaL_checkstring(L, 1);
    TraceLog(LOG_INFO, "[Lua] %s", msg);
    return 0;
}

static int LuaEngineWarn(lua_State *L) {
    const char *msg = luaL_checkstring(L, 1);
    TraceLog(LOG_WARNING, "[Lua] %s", msg);
    return 0;
}

static int LuaEngineError(lua_State *L) {
    const char *msg = luaL_checkstring(L, 1);
    TraceLog(LOG_ERROR, "[Lua] %s", msg);
    return 0;
}

// Normalizes require("foo.bar") or require("foo/bar.lua") into "foo/bar"
static bool NormalizeModuleName(const char *modname, char *out_base, size_t out_size) {
    if (!modname || modname[0] == '\0') return false;

    size_t len = strlen(modname);
    if (len >= out_size) return false;

    // Strip optional trailing ".lua" before converting dots to slashes
    if (len > 4 && strcmp(modname + len - 4, ".lua") == 0) {
        len -= 4;
    }
    if (len == 0) return false;

    // Reject consecutive dots ("..") anywhere in raw module specifier
    if (strstr(modname, "..") != NULL) return false;

    for (size_t i = 0; i < len; i++) {
        char c = modname[i];
        if ((unsigned char)c < 32 || c == ':') return false;
        if (c == '.' || c == '\\') {
            out_base[i] = '/';
        } else {
            out_base[i] = c;
        }
    }
    out_base[len] = '\0';

    return IsSafeRelativeScriptPath(out_base);
}

static int LuaSandboxedRequire(lua_State *L) {
    const char *modname = luaL_checkstring(L, 1);
    SkiLuaVM *vm = SkiLuaGetVM(L);
    if (!vm) {
        return luaL_error(L, "require() failed: invalid SkiLuaVM context");
    }

    // 1. Check package.loaded cache
    lua_getglobal(L, "package");
    if (!lua_istable(L, -1)) {
        return luaL_error(L, "require() failed: sandboxed package table missing");
    }
    lua_getfield(L, -1, "loaded");
    int loaded_idx = lua_gettop(L);

    lua_getfield(L, loaded_idx, modname);
    if (!lua_isnil(L, -1)) {
        lua_rawgetp(L, LUA_REGISTRYINDEX, &kRegKeyLoadingSentinel);
        bool circular = lua_rawequal(L, -1, -2);
        lua_pop(L, 1);
        if (circular) {
            return luaL_error(L, "circular require() detected for module '%s'", modname);
        }
        return 1; // Return cached module
    }
    lua_pop(L, 1); // Pop nil

    // 2. Sanitize & resolve strictly inside the active game folder
    char base[SKI_PATH_MAX];
    if (!NormalizeModuleName(modname, base, sizeof(base))) {
        return luaL_error(L, "require('%s') blocked by sandbox (unsafe module path)", modname);
    }

    char rel_candidate[SKI_PATH_MAX];
    char full_path[SKI_PATH_MAX];
    bool found = false;

    snprintf(rel_candidate, sizeof(rel_candidate), "%s.lua", base);
    if (ResolveGameScript(&vm->ctx, rel_candidate, full_path, sizeof(full_path))) {
        found = true;
    } else {
        snprintf(rel_candidate, sizeof(rel_candidate), "%s/init.lua", base);
        if (ResolveGameScript(&vm->ctx, rel_candidate, full_path, sizeof(full_path))) {
            found = true;
        }
    }

    if (!found) {
        return luaL_error(L, "module '%s' not found in game folder", modname);
    }

    size_t src_len = 0;
    char *src = ReadScriptFileBytes(full_path, &src_len);
    if (!src) {
        return luaL_error(L, "failed to read module '%s'", rel_candidate);
    }

    char chunk_name[SKI_PATH_MAX + 4];
    snprintf(chunk_name, sizeof(chunk_name), "@%s", rel_candidate);

    // "t" mode strictly forbids precompiled binary bytecode chunks
    int load_status = luaL_loadbufferx(L, src, src_len, chunk_name, "t");
    free(src);

    if (load_status != LUA_OK) {
        return lua_error(L);
    }

    // 3. Mark in-flight sentinel to catch circular imports, then execute module
    lua_rawgetp(L, LUA_REGISTRYINDEX, &kRegKeyLoadingSentinel);
    lua_setfield(L, loaded_idx, modname);

    lua_pushstring(L, modname);
    int call_status = lua_pcall(L, 1, 1, 0);
    if (call_status != LUA_OK) {
        // Clear sentinel so a later hot-reload or retry isn't poisoned
        lua_pushnil(L);
        lua_setfield(L, loaded_idx, modname);
        return lua_error(L);
    }

    if (lua_isnil(L, -1)) {
        lua_pop(L, 1);
        lua_pushboolean(L, 1);
    }

    lua_pushvalue(L, -1);
    lua_setfield(L, loaded_idx, modname);
    vm->loaded_module_count++;
    return 1;
}

static void InstallSandboxAndRootTable(SkiLuaVM *vm) {
    lua_State *L = vm->L;

    // 1. Open only safe standard libraries (no io, os, debug, or raw package)
    static const luaL_Reg kSafeLibs[] = {
        { LUA_GNAME,       luaopen_base },
        { LUA_TABLIBNAME,  luaopen_table },
        { LUA_STRLIBNAME,  luaopen_string },
        { LUA_MATHLIBNAME, luaopen_math },
        { LUA_UTF8LIBNAME, luaopen_utf8 },
        { LUA_COLIBNAME,   luaopen_coroutine },
        { NULL, NULL }
    };

    for (const luaL_Reg *lib = kSafeLibs; lib->func != NULL; lib++) {
        luaL_requiref(L, lib->name, lib->func, 1);
        lua_pop(L, 1);
    }

    // 2. Strip unsafe base functions that could read arbitrary disk files or load bytecode
    static const char *kBlockedGlobals[] = {
        "dofile",
        "loadfile",
        "load",
        "io",
        "os",
        "debug"
    };
    for (size_t i = 0; i < sizeof(kBlockedGlobals) / sizeof(kBlockedGlobals[0]); i++) {
        lua_pushnil(L);
        lua_setglobal(L, kBlockedGlobals[i]);
    }

    // 3. Create unique circular-require sentinel & minimal sandboxed package.loaded table
    lua_newtable(L);
    lua_rawsetp(L, LUA_REGISTRYINDEX, &kRegKeyLoadingSentinel);

    lua_newtable(L);             // package
    lua_newtable(L);             // package.loaded
    lua_setfield(L, -2, "loaded");
    lua_setglobal(L, "package");

    // 4. Install sandboxed print() and require()
    lua_pushcfunction(L, LuaPrint);
    lua_setglobal(L, "print");

    lua_pushcfunction(L, LuaSandboxedRequire);
    lua_setglobal(L, "require");

    // 5. Create global root `engine` table with core diagnostics & metadata
    lua_newtable(L);
    lua_pushstring(L, "0.1.0");
    lua_setfield(L, -2, "version");
    lua_pushboolean(L, vm->ctx.headless ? 1 : 0);
    lua_setfield(L, -2, "headless");

    static const luaL_Reg kEngineCoreFuncs[] = {
        { "log",   LuaEngineLog },
        { "warn",  LuaEngineWarn },
        { "error", LuaEngineError },
        { NULL, NULL }
    };
    luaL_setfuncs(L, kEngineCoreFuncs, 0);
    lua_setglobal(L, "engine");
}

// -----------------------------------------------------------------------------
// Public API
// -----------------------------------------------------------------------------
SkiLuaVM SkiLuaInit(SkiEngineContext ctx) {
    SkiLuaVM vm = { 0 };
    vm.ctx = ctx;

    vm.L = luaL_newstate();
    if (!vm.L) {
        RecordLuaError(&vm, "Failed to allocate Lua 5.4 state");
        return vm;
    }

    // Store VM pointer in registry (updated cleanly if caller copies SkiLuaVM by value later;
    // callers should treat the SkiLuaVM struct at its final stack/heap address — see SkiLuaReset)
    vm.initialized = true;
    InstallSandboxAndRootTable(&vm);
    return vm;
}

static void BindVMRegistryPtr(SkiLuaVM *vm) {
    if (!vm || !vm->L) return;
    lua_pushlightuserdata(vm->L, vm);
    lua_rawsetp(vm->L, LUA_REGISTRYINDEX, &kRegKeyVM);
}

void SkiLuaShutdown(SkiLuaVM *vm) {
    if (!vm) return;
    if (vm->L) {
        lua_close(vm->L);
        vm->L = NULL;
    }
    vm->initialized         = false;
    vm->loaded_module_count = 0;
}

bool SkiLuaReset(SkiLuaVM *vm) {
    if (!vm) return false;
    SkiEngineContext saved_ctx = vm->ctx;
    SkiLuaShutdown(vm);
    *vm = SkiLuaInit(saved_ctx);
    if (vm->initialized) {
        BindVMRegistryPtr(vm);
    }
    return vm->initialized;
}

SkiLuaVM *SkiLuaGetVM(lua_State *L) {
    if (!L) return NULL;
    lua_rawgetp(L, LUA_REGISTRYINDEX, &kRegKeyVM);
    SkiLuaVM *vm = (SkiLuaVM *)lua_touserdata(L, -1);
    lua_pop(L, 1);
    return vm;
}

SkiEngineContext *SkiLuaGetContext(lua_State *L) {
    SkiLuaVM *vm = SkiLuaGetVM(L);
    return vm ? &vm->ctx : NULL;
}

bool SkiLuaRegisterModule(SkiLuaVM *vm, const char *subtable_name, const luaL_Reg *funcs) {
    if (!vm || !vm->L || !subtable_name || subtable_name[0] == '\0' || !funcs) return false;
    BindVMRegistryPtr(vm);

    lua_State *L = vm->L;
    lua_getglobal(L, "engine");
    if (!lua_istable(L, -1)) {
        lua_pop(L, 1);
        return false;
    }

    lua_getfield(L, -1, subtable_name);
    if (!lua_istable(L, -1)) {
        lua_pop(L, 1);
        lua_newtable(L);
        lua_pushvalue(L, -1);
        lua_setfield(L, -3, subtable_name);
    }

    luaL_setfuncs(L, funcs, 0);
    lua_pop(L, 2); // Pop subtable + engine
    return true;
}

bool SkiLuaPCall(SkiLuaVM *vm, int nargs, int nresults) {
    if (!vm || !vm->L) return false;
    BindVMRegistryPtr(vm);

    lua_State *L = vm->L;
    int base = lua_gettop(L) - nargs;
    if (base < 1) {
        RecordLuaError(vm, "SkiLuaPCall called with insufficient stack items");
        return false;
    }

    lua_pushcfunction(L, LuaTracebackHandler);
    lua_insert(L, base);

    int status = lua_pcall(L, nargs, nresults, base);
    lua_remove(L, base); // Remove traceback handler

    if (status != LUA_OK) {
        const char *err = lua_tostring(L, -1);
        RecordLuaError(vm, err);
        lua_pop(L, 1);
        return false;
    }
    return true;
}

bool SkiLuaDoString(SkiLuaVM *vm, const char *code, const char *chunk_name) {
    if (!vm || !vm->L || !code) return false;
    BindVMRegistryPtr(vm);

    const char *label = (chunk_name && chunk_name[0] != '\0') ? chunk_name : "=[inline]";
    int status = luaL_loadbufferx(vm->L, code, strlen(code), label, "t");
    if (status != LUA_OK) {
        RecordLuaError(vm, lua_tostring(vm->L, -1));
        lua_pop(vm->L, 1);
        return false;
    }

    return SkiLuaPCall(vm, 0, 0);
}

bool SkiLuaLoadFileAsFunction(SkiLuaVM *vm, const char *rel_path) {
    if (!vm || !vm->L || !rel_path) return false;
    BindVMRegistryPtr(vm);

    char full_path[SKI_PATH_MAX];
    if (!ResolveGameScript(&vm->ctx, rel_path, full_path, sizeof(full_path))) {
        char msg[SKI_LUA_ERR_MAX];
        snprintf(msg, sizeof(msg), "Script not found or blocked by sandbox: '%s'", rel_path);
        RecordLuaError(vm, msg);
        return false;
    }

    size_t len = 0;
    char *src = ReadScriptFileBytes(full_path, &len);
    if (!src) {
        char msg[SKI_LUA_ERR_MAX];
        snprintf(msg, sizeof(msg), "Failed to read script '%s'", rel_path);
        RecordLuaError(vm, msg);
        return false;
    }

    char chunk_name[SKI_PATH_MAX + 4];
    snprintf(chunk_name, sizeof(chunk_name), "@%s", rel_path);

    int status = luaL_loadbufferx(vm->L, src, len, chunk_name, "t");
    free(src);

    if (status != LUA_OK) {
        RecordLuaError(vm, lua_tostring(vm->L, -1));
        lua_pop(vm->L, 1);
        return false;
    }
    return true;
}

bool SkiLuaDoFile(SkiLuaVM *vm, const char *rel_path) {
    if (!SkiLuaLoadFileAsFunction(vm, rel_path)) return false;
    return SkiLuaPCall(vm, 0, 0);
}

bool SkiLuaHasError(const SkiLuaVM *vm) {
    return vm ? vm->has_error : false;
}

const char *SkiLuaGetLastError(const SkiLuaVM *vm) {
    return (vm && vm->has_error) ? vm->last_error : "";
}

void SkiLuaClearError(SkiLuaVM *vm) {
    if (!vm) return;
    vm->has_error     = false;
    vm->last_error[0] = '\0';
}