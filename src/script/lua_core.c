#include "script/lua_core.h"
#include "raylib.h"
#include "cJSON.h"
#include <ctype.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

#define SKI_JSON_MAX_DEPTH 32

// Collision-free Lua registry key for per-VM time state userdata
static const char kRegKeyTimeState = 0;

typedef struct SkiLuaTimeState {
    double start_clock;
    double elapsed_scaled;
    double elapsed_unscaled;
    float dt;
    float unscaled_dt;
    float fixed_dt;
    float scale;
    uint64_t frame_count;
} SkiLuaTimeState;

static double SampleClockSeconds(bool headless) {
    if (!headless) {
        return GetTime();
    }
    return (double)clock() / (double)CLOCKS_PER_SEC;
}

static SkiLuaTimeState *GetTimeState(lua_State *L) {
    if (!L) return NULL;
    lua_rawgetp(L, LUA_REGISTRYINDEX, &kRegKeyTimeState);
    SkiLuaTimeState *ts = (SkiLuaTimeState *)lua_touserdata(L, -1);
    lua_pop(L, 1);
    return ts;
}

static SkiSoundId ReadSoundId(lua_State *L, int idx) {
    if (lua_isnoneornil(L, idx) || !lua_isinteger(L, idx)) {
        return SKI_INVALID_SOUND;
    }
    lua_Integer raw = lua_tointeger(L, idx);
    if (raw <= 0 || raw > (lua_Integer)UINT32_MAX) {
        return SKI_INVALID_SOUND;
    }
    return (SkiSoundId){ (uint32_t)raw };
}

static SkiLoopId ReadLoopId(lua_State *L, int idx) {
    if (lua_isnoneornil(L, idx) || !lua_isinteger(L, idx)) {
        return SKI_INVALID_LOOP;
    }
    lua_Integer raw = lua_tointeger(L, idx);
    if (raw <= 0 || raw > (lua_Integer)UINT32_MAX) {
        return SKI_INVALID_LOOP;
    }
    return (SkiLoopId){ (uint32_t)raw };
}

static SkiPlayOpts ReadPlayOptsTable(lua_State *L, int idx) {
    SkiPlayOpts opts = SkiAudioDefaultPlayOpts();
    if (lua_gettop(L) < idx || !lua_istable(L, idx)) {
        return opts;
    }

    lua_getfield(L, idx, "volume");
    if (lua_isnumber(L, -1)) opts.volume = (float)lua_tonumber(L, -1);
    lua_pop(L, 1);

    lua_getfield(L, idx, "pitch");
    if (lua_isnumber(L, -1)) opts.pitch = (float)lua_tonumber(L, -1);
    lua_pop(L, 1);

    lua_getfield(L, idx, "pitch_jitter");
    if (lua_isnumber(L, -1)) opts.pitch_jitter = (float)lua_tonumber(L, -1);
    lua_pop(L, 1);

    lua_getfield(L, idx, "min_dist");
    if (lua_isnumber(L, -1)) opts.min_dist = (float)lua_tonumber(L, -1);
    lua_pop(L, 1);

    lua_getfield(L, idx, "max_dist");
    if (lua_isnumber(L, -1)) opts.max_dist = (float)lua_tonumber(L, -1);
    lua_pop(L, 1);

    return opts;
}

static bool StrEqNoCase(const char *a, const char *b) {
    if (!a || !b) return false;
    while (*a && *b) {
        if (tolower((unsigned char)*a) != tolower((unsigned char)*b)) return false;
        a++;
        b++;
    }
    return (*a == '\0' && *b == '\0');
}

// =============================================================================
// 1. engine.input.*
// =============================================================================
static int LuaInputIsDown(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    const char *action = luaL_checkstring(L, 1);
    lua_pushboolean(L, (ctx && ctx->input && SkiInputIsActionDown(ctx->input, action)) ? 1 : 0);
    return 1;
}

static int LuaInputIsPressed(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    const char *action = luaL_checkstring(L, 1);
    lua_pushboolean(L, (ctx && ctx->input && SkiInputIsActionPressed(ctx->input, action)) ? 1 : 0);
    return 1;
}

static int LuaInputIsReleased(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    const char *action = luaL_checkstring(L, 1);
    lua_pushboolean(L, (ctx && ctx->input && SkiInputIsActionReleased(ctx->input, action)) ? 1 : 0);
    return 1;
}

static int LuaInputBind(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->input) return luaL_error(L, "engine.input unavailable");
    const char *action = luaL_checkstring(L, 1);
    const char *token  = luaL_checkstring(L, 2);
    lua_pushboolean(L, SkiInputBindByName(ctx->input, action, token) ? 1 : 0);
    return 1;
}

static int LuaInputClearAction(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->input) return luaL_error(L, "engine.input unavailable");
    const char *action = luaL_checkstring(L, 1);
    SkiInputClearAction(ctx->input, action);
    return 0;
}

// Returns x, y in [-1..1]
static int LuaInputMove(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    Vector2 v = (ctx && ctx->input) ? SkiInputGetMoveStick(ctx->input) : (Vector2){ 0.0f, 0.0f };
    lua_pushnumber(L, (lua_Number)v.x);
    lua_pushnumber(L, (lua_Number)v.y);
    return 2;
}

// Returns x, y in [-1..1]
static int LuaInputAim(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    Vector2 v = (ctx && ctx->input) ? SkiInputGetAimStick(ctx->input) : (Vector2){ 0.0f, 0.0f };
    lua_pushnumber(L, (lua_Number)v.x);
    lua_pushnumber(L, (lua_Number)v.y);
    return 2;
}

// Returns lt, rt in [0..1]
static int LuaInputTriggers(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    float lt = (ctx && ctx->input) ? SkiInputGetLeftTrigger(ctx->input)  : 0.0f;
    float rt = (ctx && ctx->input) ? SkiInputGetRightTrigger(ctx->input) : 0.0f;
    lua_pushnumber(L, (lua_Number)lt);
    lua_pushnumber(L, (lua_Number)rt);
    return 2;
}

// Returns x, y in screen pixels
static int LuaInputMousePos(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    Vector2 p = (ctx && ctx->input) ? ctx->input->mouse_pos : (Vector2){ 0.0f, 0.0f };
    lua_pushnumber(L, (lua_Number)p.x);
    lua_pushnumber(L, (lua_Number)p.y);
    return 2;
}

// Returns dx, dy
static int LuaInputMouseDelta(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    Vector2 d = (ctx && ctx->input) ? ctx->input->mouse_delta : (Vector2){ 0.0f, 0.0f };
    lua_pushnumber(L, (lua_Number)d.x);
    lua_pushnumber(L, (lua_Number)d.y);
    return 2;
}

static int LuaInputMouseWheel(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    float w = (ctx && ctx->input) ? ctx->input->mouse_wheel : 0.0f;
    lua_pushnumber(L, (lua_Number)w);
    return 1;
}

// Returns x, y, z, has_hit
static int LuaInputMouseWorld(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->input) {
        lua_pushnumber(L, 0.0);
        lua_pushnumber(L, 0.0);
        lua_pushnumber(L, 0.0);
        lua_pushboolean(L, 0);
        return 4;
    }
    Vector3 p = ctx->input->mouse_world_pos;
    lua_pushnumber(L, (lua_Number)p.x);
    lua_pushnumber(L, (lua_Number)p.y);
    lua_pushnumber(L, (lua_Number)p.z);
    lua_pushboolean(L, ctx->input->has_world_hit ? 1 : 0);
    return 4;
}

static int LuaInputSetCursorLocked(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->input) return luaL_error(L, "engine.input unavailable");
    SkiInputSetCursorLocked(ctx->input, lua_toboolean(L, 1) != 0);
    return 0;
}

static int LuaInputIsCursorLocked(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    lua_pushboolean(L, (ctx && ctx->input && ctx->input->cursor_locked) ? 1 : 0);
    return 1;
}

static int LuaInputSetDeadzone(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->input) return luaL_error(L, "engine.input unavailable");
    float dz = (float)luaL_checknumber(L, 1);
    SkiInputSetDeadzone(ctx->input, dz);
    return 0;
}

static int LuaInputDevice(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    const char *name = (ctx && ctx->input) ? SkiInputGetActiveDeviceName(ctx->input) : "none";
    lua_pushstring(L, name ? name : "none");
    return 1;
}

static int LuaInputIsGamepadConnected(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    lua_pushboolean(L, (ctx && ctx->input && SkiInputIsGamepadConnected(ctx->input)) ? 1 : 0);
    return 1;
}

static int LuaInputGamepadName(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->input || !ctx->input->gamepad_connected) {
        lua_pushstring(L, "");
        return 1;
    }
    lua_pushstring(L, ctx->input->gamepad_name);
    return 1;
}

static int LuaInputNavUp(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    lua_pushboolean(L, (ctx && ctx->input && SkiInputNavUp(ctx->input)) ? 1 : 0);
    return 1;
}

static int LuaInputNavDown(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    lua_pushboolean(L, (ctx && ctx->input && SkiInputNavDown(ctx->input)) ? 1 : 0);
    return 1;
}

static int LuaInputNavLeft(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    lua_pushboolean(L, (ctx && ctx->input && SkiInputNavLeft(ctx->input)) ? 1 : 0);
    return 1;
}

static int LuaInputNavRight(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    lua_pushboolean(L, (ctx && ctx->input && SkiInputNavRight(ctx->input)) ? 1 : 0);
    return 1;
}

// =============================================================================
// 2. engine.audio.*
// =============================================================================
// engine.audio.load(rel_path [, persistent_or_scope]) -> sound_id | nil
static int LuaAudioLoad(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->audio) return luaL_error(L, "engine.audio unavailable");

    const char *rel_path = luaL_checkstring(L, 1);
    SkiAudioScope scope = SKI_AUDIO_SCOPE_SCENE;

    if (lua_gettop(L) >= 2 && !lua_isnil(L, 2)) {
        if (lua_isboolean(L, 2)) {
            if (lua_toboolean(L, 2)) scope = SKI_AUDIO_SCOPE_PERSISTENT;
        } else if (lua_isstring(L, 2)) {
            if (StrEqNoCase(lua_tostring(L, 2), "persistent")) {
                scope = SKI_AUDIO_SCOPE_PERSISTENT;
            }
        }
    }

    SkiSoundId id = SkiAudioLoadSound(ctx->audio, rel_path, scope);
    if (!SKI_HANDLE_VALID(id)) {
        lua_pushnil(L);
    } else {
        lua_pushinteger(L, (lua_Integer)id.raw);
    }
    return 1;
}

static int LuaAudioIsValid(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    SkiSoundId id = ReadSoundId(L, 1);
    lua_pushboolean(L, (ctx && ctx->audio && SkiAudioIsSoundValid(ctx->audio, id)) ? 1 : 0);
    return 1;
}

static int LuaAudioUnload(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->audio) return luaL_error(L, "engine.audio unavailable");
    SkiSoundId id = ReadSoundId(L, 1);
    lua_pushboolean(L, SkiAudioUnloadSound(ctx->audio, id) ? 1 : 0);
    return 1;
}

// engine.audio.play(sound_id [, opts]) -> bool
static int LuaAudioPlay(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->audio) return luaL_error(L, "engine.audio unavailable");

    SkiSoundId id = ReadSoundId(L, 1);
    SkiPlayOpts opts = ReadPlayOptsTable(L, 2);
    lua_pushboolean(L, SkiAudioPlay(ctx->audio, id, opts) ? 1 : 0);
    return 1;
}

// engine.audio.play_3d(sound_id, x, y, z [, opts]) -> bool
static int LuaAudioPlay3D(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->audio) return luaL_error(L, "engine.audio unavailable");

    SkiSoundId id = ReadSoundId(L, 1);
    Vector3 pos = {
        (float)luaL_checknumber(L, 2),
        (float)luaL_checknumber(L, 3),
        (float)luaL_checknumber(L, 4)
    };
    SkiPlayOpts opts = ReadPlayOptsTable(L, 5);
    lua_pushboolean(L, SkiAudioPlay3D(ctx->audio, id, pos, opts) ? 1 : 0);
    return 1;
}

// engine.audio.play_loop(sound_id [, volume [, pitch]]) -> loop_id | nil
static int LuaAudioPlayLoop(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->audio) return luaL_error(L, "engine.audio unavailable");

    SkiSoundId id = ReadSoundId(L, 1);
    float volume = (float)luaL_optnumber(L, 2, 1.0);
    float pitch  = (float)luaL_optnumber(L, 3, 1.0);

    SkiLoopId lid = SkiAudioPlayLoop(ctx->audio, id, volume, pitch);
    if (!SKI_HANDLE_VALID(lid)) {
        lua_pushnil(L);
    } else {
        lua_pushinteger(L, (lua_Integer)lid.raw);
    }
    return 1;
}

// engine.audio.play_loop_3d(sound_id, x, y, z [, volume [, pitch [, min_dist [, max_dist]]]]) -> loop_id | nil
static int LuaAudioPlayLoop3D(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->audio) return luaL_error(L, "engine.audio unavailable");

    SkiSoundId id = ReadSoundId(L, 1);
    Vector3 pos = {
        (float)luaL_checknumber(L, 2),
        (float)luaL_checknumber(L, 3),
        (float)luaL_checknumber(L, 4)
    };
    float volume   = (float)luaL_optnumber(L, 5, 1.0);
    float pitch    = (float)luaL_optnumber(L, 6, 1.0);
    float min_dist = (float)luaL_optnumber(L, 7, 4.0);
    float max_dist = (float)luaL_optnumber(L, 8, 42.0);

    SkiLoopId lid = SkiAudioPlayLoop3D(ctx->audio, id, pos, volume, pitch, min_dist, max_dist);
    if (!SKI_HANDLE_VALID(lid)) {
        lua_pushnil(L);
    } else {
        lua_pushinteger(L, (lua_Integer)lid.raw);
    }
    return 1;
}

static int LuaAudioSetLoopVolume(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->audio) return luaL_error(L, "engine.audio unavailable");
    SkiLoopId lid = ReadLoopId(L, 1);
    float vol = (float)luaL_checknumber(L, 2);
    lua_pushboolean(L, SkiAudioSetLoopVolume(ctx->audio, lid, vol) ? 1 : 0);
    return 1;
}

static int LuaAudioSetLoopPosition(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->audio) return luaL_error(L, "engine.audio unavailable");
    SkiLoopId lid = ReadLoopId(L, 1);
    Vector3 pos = {
        (float)luaL_checknumber(L, 2),
        (float)luaL_checknumber(L, 3),
        (float)luaL_checknumber(L, 4)
    };
    lua_pushboolean(L, SkiAudioSetLoopPosition(ctx->audio, lid, pos) ? 1 : 0);
    return 1;
}

static int LuaAudioIsLoopValid(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    SkiLoopId lid = ReadLoopId(L, 1);
    lua_pushboolean(L, (ctx && ctx->audio && SkiAudioIsLoopValid(ctx->audio, lid)) ? 1 : 0);
    return 1;
}

static int LuaAudioStopLoop(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->audio) return luaL_error(L, "engine.audio unavailable");
    SkiLoopId lid = ReadLoopId(L, 1);
    lua_pushboolean(L, SkiAudioStopLoop(ctx->audio, lid) ? 1 : 0);
    return 1;
}

static int LuaAudioStopAllLoops(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (ctx && ctx->audio) SkiAudioStopAllLoops(ctx->audio);
    return 0;
}

static int LuaAudioSetMasterVolume(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->audio) return luaL_error(L, "engine.audio unavailable");
    SkiAudioSetMasterVolume(ctx->audio, (float)luaL_checknumber(L, 1));
    return 0;
}

static int LuaAudioGetMasterVolume(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    lua_pushnumber(L, (ctx && ctx->audio) ? (lua_Number)ctx->audio->master_volume : 0.0);
    return 1;
}

static int LuaAudioSetSfxVolume(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->audio) return luaL_error(L, "engine.audio unavailable");
    SkiAudioSetSfxVolume(ctx->audio, (float)luaL_checknumber(L, 1));
    return 0;
}

static int LuaAudioGetSfxVolume(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    lua_pushnumber(L, (ctx && ctx->audio) ? (lua_Number)ctx->audio->sfx_volume : 0.0);
    return 1;
}

static int LuaAudioIsReady(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    lua_pushboolean(L, (ctx && ctx->audio && ctx->audio->device_ready) ? 1 : 0);
    return 1;
}

// =============================================================================
// 3. engine.storage.* (Sandboxed Text & Recursive Lua <-> cJSON)
// =============================================================================
static cJSON *LuaValueToCJSON(lua_State *L, int idx, int depth) {
    if (depth > SKI_JSON_MAX_DEPTH) {
        return NULL;
    }

    int abs_idx = lua_absindex(L, idx);
    int t = lua_type(L, abs_idx);

    switch (t) {
        case LUA_TNIL:
            return cJSON_CreateNull();

        case LUA_TBOOLEAN:
            return cJSON_CreateBool(lua_toboolean(L, abs_idx) != 0);

        case LUA_TNUMBER: {
            double num = (double)lua_tonumber(L, abs_idx);
            return cJSON_CreateNumber(isfinite(num) ? num : 0.0);
        }

        case LUA_TSTRING:
            return cJSON_CreateString(lua_tostring(L, abs_idx));

        case LUA_TTABLE: {
            // Inspect keys to decide between dense 1..N JSON array vs JSON object
            bool all_pos_int = true;
            lua_Integer max_idx = 0;
            lua_Integer count = 0;

            lua_pushnil(L);
            while (lua_next(L, abs_idx) != 0) {
                if (lua_type(L, -2) == LUA_TNUMBER && lua_isinteger(L, -2)) {
                    lua_Integer k = lua_tointeger(L, -2);
                    if (k >= 1) {
                        if (k > max_idx) max_idx = k;
                        count++;
                    } else {
                        all_pos_int = false;
                    }
                } else {
                    all_pos_int = false;
                }
                lua_pop(L, 1); // Pop value, keep key
            }

            if (count > 0 && all_pos_int && max_idx == count) {
                cJSON *arr = cJSON_CreateArray();
                if (!arr) return NULL;

                for (lua_Integer i = 1; i <= count; i++) {
                    lua_rawgeti(L, abs_idx, i);
                    cJSON *elem = LuaValueToCJSON(L, -1, depth + 1);
                    lua_pop(L, 1);
                    if (!elem) {
                        cJSON_Delete(arr);
                        return NULL;
                    }
                    cJSON_AddItemToArray(arr, elem);
                }
                return arr;
            }

            cJSON *obj = cJSON_CreateObject();
            if (!obj) return NULL;

            lua_pushnil(L);
            while (lua_next(L, abs_idx) != 0) {
                const char *key_str = NULL;
                char num_key_buf[64];

                int kt = lua_type(L, -2);
                if (kt == LUA_TSTRING) {
                    key_str = lua_tostring(L, -2);
                } else if (kt == LUA_TNUMBER) {
                    if (lua_isinteger(L, -2)) {
                        snprintf(num_key_buf, sizeof(num_key_buf), "%lld", (long long)lua_tointeger(L, -2));
                    } else {
                        snprintf(num_key_buf, sizeof(num_key_buf), "%.14g", (double)lua_tonumber(L, -2));
                    }
                    key_str = num_key_buf;
                }

                if (key_str) {
                    cJSON *val = LuaValueToCJSON(L, -1, depth + 1);
                    if (!val) {
                        lua_pop(L, 2); // Pop value + key
                        cJSON_Delete(obj);
                        return NULL;
                    }
                    cJSON_AddItemToObject(obj, key_str, val);
                }
                lua_pop(L, 1); // Pop value, keep key
            }
            return obj;
        }

        default:
            return cJSON_CreateNull();
    }
}

static void PushCJSONToLua(lua_State *L, const cJSON *node, int depth) {
    if (!node || depth > SKI_JSON_MAX_DEPTH || cJSON_IsNull(node)) {
        lua_pushnil(L);
        return;
    }

    if (cJSON_IsBool(node)) {
        lua_pushboolean(L, cJSON_IsTrue(node) ? 1 : 0);
        return;
    }

    if (cJSON_IsNumber(node)) {
        double v = node->valuedouble;
        // Preserve integer subtype in Lua 5.4 when exact
        if (isfinite(v) && v >= -9007199254740992.0 && v <= 9007199254740992.0 && floor(v) == v) {
            lua_pushinteger(L, (lua_Integer)v);
        } else {
            lua_pushnumber(L, (lua_Number)v);
        }
        return;
    }

    if (cJSON_IsString(node)) {
        lua_pushstring(L, node->valuestring ? node->valuestring : "");
        return;
    }

    if (cJSON_IsArray(node)) {
        lua_newtable(L);
        lua_Integer i = 1;
        for (const cJSON *child = node->child; child != NULL; child = child->next) {
            PushCJSONToLua(L, child, depth + 1);
            lua_rawseti(L, -2, i++);
        }
        return;
    }

    if (cJSON_IsObject(node)) {
        lua_newtable(L);
        for (const cJSON *child = node->child; child != NULL; child = child->next) {
            if (child->string) {
                PushCJSONToLua(L, child, depth + 1);
                lua_setfield(L, -2, child->string);
            }
        }
        return;
    }

    lua_pushnil(L);
}

static int LuaStorageExists(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    const char *rel_path = luaL_checkstring(L, 1);
    lua_pushboolean(L, (ctx && ctx->storage && SkiStorageExists(ctx->storage, rel_path)) ? 1 : 0);
    return 1;
}

static int LuaStorageDelete(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    const char *rel_path = luaL_checkstring(L, 1);
    lua_pushboolean(L, (ctx && ctx->storage && SkiStorageDelete(ctx->storage, rel_path)) ? 1 : 0);
    return 1;
}

static int LuaStorageSaveText(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->storage) return luaL_error(L, "engine.storage unavailable");
    const char *rel_path = luaL_checkstring(L, 1);
    const char *text     = luaL_checkstring(L, 2);
    lua_pushboolean(L, SkiStorageSaveText(ctx->storage, rel_path, text) ? 1 : 0);
    return 1;
}

static int LuaStorageLoadText(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->storage) return luaL_error(L, "engine.storage unavailable");
    const char *rel_path = luaL_checkstring(L, 1);

    size_t len = 0;
    char *text = SkiStorageLoadText(ctx->storage, rel_path, &len);
    if (!text) {
        lua_pushnil(L);
        return 1;
    }

    lua_pushlstring(L, text, len);
    SkiStorageFreeText(text);
    return 1;
}

// engine.storage.save_json(rel_path, lua_value [, pretty]) -> bool
static int LuaStorageSaveJSON(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->storage) return luaL_error(L, "engine.storage unavailable");

    const char *rel_path = luaL_checkstring(L, 1);
    luaL_checkany(L, 2);
    bool pretty = (lua_gettop(L) >= 3 && !lua_isnil(L, 3)) ? (lua_toboolean(L, 3) != 0) : true;

    cJSON *root = LuaValueToCJSON(L, 2, 0);
    if (!root) {
        return luaL_error(L, "engine.storage.save_json: table nesting exceeded max depth (%d) or failed",
                          SKI_JSON_MAX_DEPTH);
    }

    bool ok = SkiStorageSaveJSON(ctx->storage, rel_path, root, pretty);
    cJSON_Delete(root);
    lua_pushboolean(L, ok ? 1 : 0);
    return 1;
}

// engine.storage.load_json(rel_path) -> lua_value | nil
static int LuaStorageLoadJSON(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->storage) return luaL_error(L, "engine.storage unavailable");

    const char *rel_path = luaL_checkstring(L, 1);
    cJSON *root = SkiStorageLoadJSON(ctx->storage, rel_path);
    if (!root) {
        lua_pushnil(L);
        return 1;
    }

    PushCJSONToLua(L, root, 0);
    cJSON_Delete(root);
    return 1;
}

// =============================================================================
// 4. engine.time.*
// =============================================================================
static int LuaTimeNow(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    SkiLuaTimeState *ts = GetTimeState(L);
    bool headless = ctx ? ctx->headless : true;
    double now = SampleClockSeconds(headless);
    if (ts) now -= ts->start_clock;
    if (now < 0.0) now = 0.0;
    lua_pushnumber(L, (lua_Number)now);
    return 1;
}

static int LuaTimeDt(lua_State *L) {
    SkiLuaTimeState *ts = GetTimeState(L);
    lua_pushnumber(L, ts ? (lua_Number)ts->dt : 0.0);
    return 1;
}

static int LuaTimeUnscaledDt(lua_State *L) {
    SkiLuaTimeState *ts = GetTimeState(L);
    lua_pushnumber(L, ts ? (lua_Number)ts->unscaled_dt : 0.0);
    return 1;
}

static int LuaTimeFixedDt(lua_State *L) {
    SkiLuaTimeState *ts = GetTimeState(L);
    lua_pushnumber(L, ts ? (lua_Number)ts->fixed_dt : (lua_Number)(1.0 / 60.0));
    return 1;
}

static int LuaTimeElapsed(lua_State *L) {
    SkiLuaTimeState *ts = GetTimeState(L);
    lua_pushnumber(L, ts ? (lua_Number)ts->elapsed_scaled : 0.0);
    return 1;
}

static int LuaTimeUnscaledElapsed(lua_State *L) {
    SkiLuaTimeState *ts = GetTimeState(L);
    lua_pushnumber(L, ts ? (lua_Number)ts->elapsed_unscaled : 0.0);
    return 1;
}

static int LuaTimeFrame(lua_State *L) {
    SkiLuaTimeState *ts = GetTimeState(L);
    lua_pushinteger(L, ts ? (lua_Integer)ts->frame_count : 0);
    return 1;
}

static int LuaTimeFPS(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    int fps = (ctx && !ctx->headless) ? GetFPS() : 60;
    lua_pushinteger(L, fps);
    return 1;
}

static int LuaTimeSetScale(lua_State *L) {
    SkiLuaTimeState *ts = GetTimeState(L);
    if (!ts) return 0;
    float s = (float)luaL_checknumber(L, 1);
    if (s < 0.0f) s = 0.0f;
    if (s > 4.0f) s = 4.0f;
    ts->scale = s;
    return 0;
}

static int LuaTimeGetScale(lua_State *L) {
    SkiLuaTimeState *ts = GetTimeState(L);
    lua_pushnumber(L, ts ? (lua_Number)ts->scale : 1.0);
    return 1;
}

// engine.audio.play_music(rel_path [, volume [, loop [, fade_sec]]]) -> bool
static int LuaAudioPlayMusic(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->audio) return luaL_error(L, "engine.audio unavailable");
    const char *rel_path = luaL_checkstring(L, 1);
    float volume   = (float)luaL_optnumber(L, 2, 1.0);
    bool loop      = (lua_gettop(L) >= 3 && !lua_isnil(L, 3)) ? (lua_toboolean(L, 3) != 0) : true;
    float fade_sec = (float)luaL_optnumber(L, 4, 0.0);
    lua_pushboolean(L, SkiAudioPlayMusic(ctx->audio, rel_path, volume, loop, fade_sec) ? 1 : 0);
    return 1;
}

static int LuaAudioStopMusic(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (ctx && ctx->audio) {
        SkiAudioStopMusic(ctx->audio, (float)luaL_optnumber(L, 1, 0.0));
    }
    return 0;
}

static int LuaAudioPauseMusic(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (ctx && ctx->audio) {
        SkiAudioPauseMusic(ctx->audio, lua_toboolean(L, 1) != 0);
    }
    return 0;
}

static int LuaAudioIsMusicPlaying(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    lua_pushboolean(L, (ctx && ctx->audio && SkiAudioIsMusicPlaying(ctx->audio)) ? 1 : 0);
    return 1;
}

static int LuaAudioCurrentMusic(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    const char *path = (ctx && ctx->audio) ? SkiAudioGetMusicPath(ctx->audio) : NULL;
    if (path) lua_pushstring(L, path);
    else      lua_pushnil(L);
    return 1;
}

static int LuaAudioSetMusicVolume(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->audio) return luaL_error(L, "engine.audio unavailable");
    SkiAudioSetMusicVolume(ctx->audio, (float)luaL_checknumber(L, 1));
    return 0;
}

static int LuaAudioGetMusicVolume(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    lua_pushnumber(L, (ctx && ctx->audio) ? (lua_Number)ctx->audio->music_volume : 0.0);
    return 1;
}

// =============================================================================
// Public Registration & Frame Tick
// =============================================================================
bool SkiLuaBindCore(SkiLuaVM *vm) {
    if (!vm || !vm->L) return false;

    lua_State *L = vm->L;

    // Allocate/reset per-VM time state userdata owned by Lua GC
    SkiLuaTimeState *ts = (SkiLuaTimeState *)lua_newuserdatauv(L, sizeof(SkiLuaTimeState), 0);
    memset(ts, 0, sizeof(*ts));
    ts->start_clock = SampleClockSeconds(vm->ctx.headless);
    ts->fixed_dt    = 1.0f / 60.0f;
    ts->scale       = 1.0f;
    lua_rawsetp(L, LUA_REGISTRYINDEX, &kRegKeyTimeState);

    static const luaL_Reg kInputFuncs[] = {
        { "is_down",              LuaInputIsDown },
        { "is_pressed",           LuaInputIsPressed },
        { "is_released",          LuaInputIsReleased },
        { "bind",                 LuaInputBind },
        { "clear_action",         LuaInputClearAction },
        { "move",                 LuaInputMove },
        { "aim",                  LuaInputAim },
        { "triggers",             LuaInputTriggers },
        { "mouse_pos",            LuaInputMousePos },
        { "mouse_delta",          LuaInputMouseDelta },
        { "mouse_wheel",          LuaInputMouseWheel },
        { "mouse_world",          LuaInputMouseWorld },
        { "set_cursor_locked",    LuaInputSetCursorLocked },
        { "is_cursor_locked",     LuaInputIsCursorLocked },
        { "set_deadzone",         LuaInputSetDeadzone },
        { "device",               LuaInputDevice },
        { "is_gamepad_connected", LuaInputIsGamepadConnected },
        { "gamepad_name",         LuaInputGamepadName },
        { "nav_up",               LuaInputNavUp },
        { "nav_down",             LuaInputNavDown },
        { "nav_left",             LuaInputNavLeft },
        { "nav_right",            LuaInputNavRight },
        { NULL, NULL }
    };

    static const luaL_Reg kAudioFuncs[] = {
        { "load",              LuaAudioLoad },
        { "is_valid",          LuaAudioIsValid },
        { "unload",            LuaAudioUnload },
        { "play",              LuaAudioPlay },
        { "play_3d",           LuaAudioPlay3D },
        { "play_loop",         LuaAudioPlayLoop },
        { "play_loop_3d",      LuaAudioPlayLoop3D },
        { "set_loop_volume",   LuaAudioSetLoopVolume },
        { "set_loop_position", LuaAudioSetLoopPosition },
        { "is_loop_valid",     LuaAudioIsLoopValid },
        { "stop_loop",         LuaAudioStopLoop },
        { "stop_all_loops",    LuaAudioStopAllLoops },
        { "set_master_volume", LuaAudioSetMasterVolume },
        { "get_master_volume", LuaAudioGetMasterVolume },
        { "set_sfx_volume",    LuaAudioSetSfxVolume },
        { "get_sfx_volume",    LuaAudioGetSfxVolume },
        { "is_ready",          LuaAudioIsReady },
        { "play_music",       LuaAudioPlayMusic },
        { "stop_music",       LuaAudioStopMusic },
        { "pause_music",      LuaAudioPauseMusic },
        { "is_music_playing", LuaAudioIsMusicPlaying },
        { "current_music",    LuaAudioCurrentMusic },
        { "set_music_volume", LuaAudioSetMusicVolume },
        { "get_music_volume", LuaAudioGetMusicVolume },
        { NULL, NULL }
    };

    static const luaL_Reg kStorageFuncs[] = {
        { "exists",    LuaStorageExists },
        { "delete",    LuaStorageDelete },
        { "save_text", LuaStorageSaveText },
        { "load_text", LuaStorageLoadText },
        { "save_json", LuaStorageSaveJSON },
        { "load_json", LuaStorageLoadJSON },
        { NULL, NULL }
    };

    static const luaL_Reg kTimeFuncs[] = {
        { "now",              LuaTimeNow },
        { "dt",               LuaTimeDt },
        { "unscaled_dt",      LuaTimeUnscaledDt },
        { "fixed_dt",         LuaTimeFixedDt },
        { "elapsed",          LuaTimeElapsed },
        { "unscaled_elapsed", LuaTimeUnscaledElapsed },
        { "frame",            LuaTimeFrame },
        { "fps",              LuaTimeFPS },
        { "set_scale",        LuaTimeSetScale },
        { "get_scale",        LuaTimeGetScale },
        { NULL, NULL }
    };

    return SkiLuaRegisterModule(vm, "input",   kInputFuncs)
        && SkiLuaRegisterModule(vm, "audio",   kAudioFuncs)
        && SkiLuaRegisterModule(vm, "storage", kStorageFuncs)
        && SkiLuaRegisterModule(vm, "time",    kTimeFuncs);
}

float SkiLuaTimeTick(SkiLuaVM *vm, float raw_dt, float fixed_dt) {
    if (!vm || !vm->L) return raw_dt;
    SkiLuaTimeState *ts = GetTimeState(vm->L);
    if (!ts) return raw_dt;

    if (raw_dt < 0.0f) raw_dt = 0.0f;
    ts->unscaled_dt       = raw_dt;
    ts->dt                = raw_dt * ts->scale;
    if (fixed_dt > 0.0f) ts->fixed_dt = fixed_dt;
    ts->elapsed_unscaled += (double)raw_dt;
    ts->elapsed_scaled   += (double)ts->dt;
    ts->frame_count++;
    return ts->dt;
}

float SkiLuaTimeGetScale(const SkiLuaVM *vm) {
    if (!vm || !vm->L) return 1.0f;
    SkiLuaTimeState *ts = GetTimeState(vm->L);
    return ts ? ts->scale : 1.0f;
}