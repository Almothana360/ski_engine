#include "script/lua_gameplay.h"
#include "raylib.h"
#include <ctype.h>
#include <math.h>
#include <stdint.h>
#include <string.h>

// -----------------------------------------------------------------------------
// Shared Parsing Helpers
// -----------------------------------------------------------------------------
static bool StrEqNoCase(const char *a, const char *b) {
    if (!a || !b) return false;
    while (*a && *b) {
        if (tolower((unsigned char)*a) != tolower((unsigned char)*b)) return false;
        a++;
        b++;
    }
    return (*a == '\0' && *b == '\0');
}

static unsigned char ClampByte(double v) {
    if (v <= 0.0) return 0;
    if (v >= 255.0) return 255;
    return (unsigned char)(v + 0.5);
}

static SkiAssetId ReadAssetId(lua_State *L, int idx) {
    if (lua_isnoneornil(L, idx) || !lua_isinteger(L, idx)) return SKI_INVALID_ASSET;
    lua_Integer raw = lua_tointeger(L, idx);
    if (raw <= 0 || raw > (lua_Integer)UINT32_MAX) return SKI_INVALID_ASSET;
    return (SkiAssetId){ (uint32_t)raw };
}

static SkiEntityId ReadEntityId(lua_State *L, int idx) {
    if (lua_isnoneornil(L, idx) || !lua_isinteger(L, idx)) return SKI_INVALID_ENTITY;
    lua_Integer raw = lua_tointeger(L, idx);
    if (raw <= 0 || raw > (lua_Integer)UINT32_MAX) return SKI_INVALID_ENTITY;
    return (SkiEntityId){ (uint32_t)raw };
}

static SkiBodyId ReadBodyId(lua_State *L, int idx) {
    if (lua_isnoneornil(L, idx) || !lua_isinteger(L, idx)) return SKI_INVALID_BODY;
    lua_Integer raw = lua_tointeger(L, idx);
    if (raw <= 0 || raw > (lua_Integer)UINT32_MAX) return SKI_INVALID_BODY;
    return (SkiBodyId){ (uint32_t)raw };
}

static SkiSoundId ReadSoundId(lua_State *L, int idx) {
    if (lua_isnoneornil(L, idx) || !lua_isinteger(L, idx)) return SKI_INVALID_SOUND;
    lua_Integer raw = lua_tointeger(L, idx);
    if (raw <= 0 || raw > (lua_Integer)UINT32_MAX) return SKI_INVALID_SOUND;
    return (SkiSoundId){ (uint32_t)raw };
}

static bool ReadOptFieldBool(lua_State *L, int tbl_idx, const char *field, bool def_val) {
    bool out = def_val;
    lua_getfield(L, tbl_idx, field);
    if (!lua_isnil(L, -1)) out = (lua_toboolean(L, -1) != 0);
    lua_pop(L, 1);
    return out;
}

static float ReadOptFieldFloat(lua_State *L, int tbl_idx, const char *field, float def_val) {
    float out = def_val;
    lua_getfield(L, tbl_idx, field);
    if (lua_isnumber(L, -1)) out = (float)lua_tonumber(L, -1);
    lua_pop(L, 1);
    return out;
}

static const char *ReadOptFieldString(lua_State *L, int tbl_idx, const char *field, const char *def_val) {
    const char *out = def_val;
    lua_getfield(L, tbl_idx, field);
    if (lua_isstring(L, -1)) out = lua_tostring(L, -1);
    lua_pop(L, 1);
    return out;
}

static Vector3 ReadVec3Value(lua_State *L, int idx, Vector3 def_val, bool allow_scalar) {
    if (lua_isnoneornil(L, idx)) return def_val;
    int abs_idx = lua_absindex(L, idx);

    if (allow_scalar && lua_isnumber(L, abs_idx)) {
        float s = (float)lua_tonumber(L, abs_idx);
        return (Vector3){ s, s, s };
    }
    if (!lua_istable(L, abs_idx)) return def_val;

    Vector3 out = def_val;

    lua_getfield(L, abs_idx, "x");
    if (lua_isnumber(L, -1)) out.x = (float)lua_tonumber(L, -1);
    else {
        lua_rawgeti(L, abs_idx, 1);
        if (lua_isnumber(L, -1)) out.x = (float)lua_tonumber(L, -1);
        lua_pop(L, 1);
    }
    lua_pop(L, 1);

    lua_getfield(L, abs_idx, "y");
    if (lua_isnumber(L, -1)) out.y = (float)lua_tonumber(L, -1);
    else {
        lua_rawgeti(L, abs_idx, 2);
        if (lua_isnumber(L, -1)) out.y = (float)lua_tonumber(L, -1);
        lua_pop(L, 1);
    }
    lua_pop(L, 1);

    lua_getfield(L, abs_idx, "z");
    if (lua_isnumber(L, -1)) out.z = (float)lua_tonumber(L, -1);
    else {
        lua_rawgeti(L, abs_idx, 3);
        if (lua_isnumber(L, -1)) out.z = (float)lua_tonumber(L, -1);
        lua_pop(L, 1);
    }
    lua_pop(L, 1);

    return out;
}

// Reads { r, g, b [, a] } in 0..255 or a named color string
static Color ReadColorValue(lua_State *L, int idx, Color def_col) {
    if (lua_isnoneornil(L, idx)) return def_col;
    int abs_idx = lua_absindex(L, idx);

    if (lua_isstring(L, abs_idx)) {
        const char *name = lua_tostring(L, abs_idx);
        if (StrEqNoCase(name, "white"))   return WHITE;
        if (StrEqNoCase(name, "black"))   return BLACK;
        if (StrEqNoCase(name, "red"))     return RED;
        if (StrEqNoCase(name, "green"))   return GREEN;
        if (StrEqNoCase(name, "blue"))    return BLUE;
        if (StrEqNoCase(name, "yellow"))  return YELLOW;
        if (StrEqNoCase(name, "gold"))    return GOLD;
        if (StrEqNoCase(name, "orange"))  return ORANGE;
        if (StrEqNoCase(name, "purple"))  return PURPLE;
        if (StrEqNoCase(name, "magenta")) return MAGENTA;
        if (StrEqNoCase(name, "skyblue")) return SKYBLUE;
        if (StrEqNoCase(name, "gray"))    return GRAY;
        if (StrEqNoCase(name, "lime"))    return LIME;
        if (StrEqNoCase(name, "blank"))   return BLANK;
        return def_col;
    }

    if (!lua_istable(L, abs_idx)) return def_col;

    Color out = def_col;
    out.a = 255;

    lua_getfield(L, abs_idx, "r");
    if (lua_isnumber(L, -1)) out.r = ClampByte(lua_tonumber(L, -1));
    else {
        lua_rawgeti(L, abs_idx, 1);
        if (lua_isnumber(L, -1)) out.r = ClampByte(lua_tonumber(L, -1));
        lua_pop(L, 1);
    }
    lua_pop(L, 1);

    lua_getfield(L, abs_idx, "g");
    if (lua_isnumber(L, -1)) out.g = ClampByte(lua_tonumber(L, -1));
    else {
        lua_rawgeti(L, abs_idx, 2);
        if (lua_isnumber(L, -1)) out.g = ClampByte(lua_tonumber(L, -1));
        lua_pop(L, 1);
    }
    lua_pop(L, 1);

    lua_getfield(L, abs_idx, "b");
    if (lua_isnumber(L, -1)) out.b = ClampByte(lua_tonumber(L, -1));
    else {
        lua_rawgeti(L, abs_idx, 3);
        if (lua_isnumber(L, -1)) out.b = ClampByte(lua_tonumber(L, -1));
        lua_pop(L, 1);
    }
    lua_pop(L, 1);

    lua_getfield(L, abs_idx, "a");
    if (lua_isnumber(L, -1)) out.a = ClampByte(lua_tonumber(L, -1));
    else {
        lua_rawgeti(L, abs_idx, 4);
        if (lua_isnumber(L, -1)) out.a = ClampByte(lua_tonumber(L, -1));
        lua_pop(L, 1);
    }
    lua_pop(L, 1);

    return out;
}

// Reads normalized 0..1 RGB vector (automatically normalizes if passed 0..255 values)
static Vector3 ReadRgb01Value(lua_State *L, int idx, Vector3 def_val) {
    if (lua_isnoneornil(L, idx)) return def_val;
    int abs_idx = lua_absindex(L, idx);

    if (lua_isstring(L, abs_idx)) {
        Color c = ReadColorValue(L, abs_idx, WHITE);
        return (Vector3){ c.r / 255.0f, c.g / 255.0f, c.b / 255.0f };
    }
    if (!lua_istable(L, abs_idx)) return def_val;

    Vector3 out = def_val;

    lua_getfield(L, abs_idx, "r");
    if (lua_isnumber(L, -1)) out.x = (float)lua_tonumber(L, -1);
    else {
        lua_rawgeti(L, abs_idx, 1);
        if (lua_isnumber(L, -1)) out.x = (float)lua_tonumber(L, -1);
        lua_pop(L, 1);
    }
    lua_pop(L, 1);

    lua_getfield(L, abs_idx, "g");
    if (lua_isnumber(L, -1)) out.y = (float)lua_tonumber(L, -1);
    else {
        lua_rawgeti(L, abs_idx, 2);
        if (lua_isnumber(L, -1)) out.y = (float)lua_tonumber(L, -1);
        lua_pop(L, 1);
    }
    lua_pop(L, 1);

    lua_getfield(L, abs_idx, "b");
    if (lua_isnumber(L, -1)) out.z = (float)lua_tonumber(L, -1);
    else {
        lua_rawgeti(L, abs_idx, 3);
        if (lua_isnumber(L, -1)) out.z = (float)lua_tonumber(L, -1);
        lua_pop(L, 1);
    }
    lua_pop(L, 1);

    if (out.x > 1.0f || out.y > 1.0f || out.z > 1.0f) {
        out.x /= 255.0f;
        out.y /= 255.0f;
        out.z /= 255.0f;
    }
    return out;
}

// Reads { x, y, w, h } or { x=..., y=..., width=..., height=... }
static Rectangle ReadRectValue(lua_State *L, int idx) {
    luaL_checktype(L, idx, LUA_TTABLE);
    int abs_idx = lua_absindex(L, idx);
    Rectangle r = { 0.0f, 0.0f, 0.0f, 0.0f };

    lua_getfield(L, abs_idx, "x");
    if (lua_isnumber(L, -1)) r.x = (float)lua_tonumber(L, -1);
    else {
        lua_rawgeti(L, abs_idx, 1);
        if (lua_isnumber(L, -1)) r.x = (float)lua_tonumber(L, -1);
        lua_pop(L, 1);
    }
    lua_pop(L, 1);

    lua_getfield(L, abs_idx, "y");
    if (lua_isnumber(L, -1)) r.y = (float)lua_tonumber(L, -1);
    else {
        lua_rawgeti(L, abs_idx, 2);
        if (lua_isnumber(L, -1)) r.y = (float)lua_tonumber(L, -1);
        lua_pop(L, 1);
    }
    lua_pop(L, 1);

    lua_getfield(L, abs_idx, "w");
    if (lua_isnumber(L, -1)) {
        r.width = (float)lua_tonumber(L, -1);
    } else {
        lua_getfield(L, abs_idx, "width");
        if (lua_isnumber(L, -1)) {
            r.width = (float)lua_tonumber(L, -1);
        } else {
            lua_rawgeti(L, abs_idx, 3);
            if (lua_isnumber(L, -1)) r.width = (float)lua_tonumber(L, -1);
            lua_pop(L, 1);
        }
        lua_pop(L, 1);
    }
    lua_pop(L, 1);

    lua_getfield(L, abs_idx, "h");
    if (lua_isnumber(L, -1)) {
        r.height = (float)lua_tonumber(L, -1);
    } else {
        lua_getfield(L, abs_idx, "height");
        if (lua_isnumber(L, -1)) {
            r.height = (float)lua_tonumber(L, -1);
        } else {
            lua_rawgeti(L, abs_idx, 4);
            if (lua_isnumber(L, -1)) r.height = (float)lua_tonumber(L, -1);
            lua_pop(L, 1);
        }
        lua_pop(L, 1);
    }
    lua_pop(L, 1);

    return r;
}

static void PushRectTable(lua_State *L, Rectangle r) {
    lua_newtable(L);
    lua_pushnumber(L, (lua_Number)r.x);      lua_setfield(L, -2, "x");
    lua_pushnumber(L, (lua_Number)r.y);      lua_setfield(L, -2, "y");
    lua_pushnumber(L, (lua_Number)r.width);  lua_setfield(L, -2, "w");
    lua_pushnumber(L, (lua_Number)r.height); lua_setfield(L, -2, "h");
}

// =============================================================================
// 1. engine.physics.*
// =============================================================================
static SkiPhysicsLayer ReadPhysicsLayer(lua_State *L, int idx, SkiPhysicsLayer def_layer) {
    if (lua_isnoneornil(L, idx)) return def_layer;
    if (lua_isinteger(L, idx)) {
        lua_Integer v = lua_tointeger(L, idx);
        if (v >= 0 && v < SKI_LAYER_COUNT) return (SkiPhysicsLayer)v;
        return def_layer;
    }
    if (lua_isstring(L, idx)) {
        return SkiPhysicsLayerFromName(lua_tostring(L, idx));
    }
    return def_layer;
}

// Accepts nil (ALL), integer bitmask, single layer name, or { "enemy", "prop" }
static uint32_t ReadLayerMask(lua_State *L, int idx) {
    if (lua_gettop(L) < idx || lua_isnoneornil(L, idx)) return SKI_LAYER_MASK_ALL;
    if (lua_isinteger(L, idx)) return (uint32_t)lua_tointeger(L, idx);
    if (lua_isstring(L, idx)) {
        const char *s = lua_tostring(L, idx);
        if (StrEqNoCase(s, "all")) return SKI_LAYER_MASK_ALL;
        return SKI_LAYER_BIT(SkiPhysicsLayerFromName(s));
    }
    if (lua_istable(L, idx)) {
        uint32_t mask = 0u;
        int abs_idx = lua_absindex(L, idx);
        lua_Integer len = (lua_Integer)lua_rawlen(L, abs_idx);
        for (lua_Integer i = 1; i <= len; i++) {
            lua_rawgeti(L, abs_idx, i);
            if (lua_isstring(L, -1)) {
                mask |= SKI_LAYER_BIT(SkiPhysicsLayerFromName(lua_tostring(L, -1)));
            } else if (lua_isinteger(L, -1)) {
                lua_Integer v = lua_tointeger(L, -1);
                if (v >= 0 && v < SKI_LAYER_COUNT) mask |= SKI_LAYER_BIT((SkiPhysicsLayer)v);
            }
            lua_pop(L, 1);
        }
        return mask;
    }
    return SKI_LAYER_MASK_ALL;
}

static bool ParseBodyShape(const char *s, SkiBodyShape *out) {
    if (!s || !out) return false;
    if (StrEqNoCase(s, "box") || StrEqNoCase(s, "cube"))               { *out = SKI_SHAPE_BOX;         return true; }
    if (StrEqNoCase(s, "sphere"))                                      { *out = SKI_SHAPE_SPHERE;      return true; }
    if (StrEqNoCase(s, "capsule"))                                     { *out = SKI_SHAPE_CAPSULE;     return true; }
    if (StrEqNoCase(s, "static_mesh") || StrEqNoCase(s, "mesh"))       { *out = SKI_SHAPE_STATIC_MESH; return true; }
    return false;
}

static bool ParseBodyMotion(const char *s, SkiBodyMotion *out) {
    if (!s || !out) return false;
    if (StrEqNoCase(s, "static"))    { *out = SKI_BODY_STATIC;    return true; }
    if (StrEqNoCase(s, "kinematic")) { *out = SKI_BODY_KINEMATIC; return true; }
    if (StrEqNoCase(s, "dynamic"))   { *out = SKI_BODY_DYNAMIC;   return true; }
    if (StrEqNoCase(s, "trigger"))   { *out = SKI_BODY_TRIGGER;   return true; }
    return false;
}

static const char *PhysicsEventTypeName(SkiPhysicsEventType t) {
    switch (t) {
        case SKI_PHYS_EVENT_COLLISION_ENTER: return "collision_enter";
        case SKI_PHYS_EVENT_COLLISION_EXIT:  return "collision_exit";
        case SKI_PHYS_EVENT_TRIGGER_ENTER:   return "trigger_enter";
        case SKI_PHYS_EVENT_TRIGGER_EXIT:    return "trigger_exit";
        default:                             return "unknown";
    }
}

static int LuaPhysicsSetGravity(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->physics) return luaL_error(L, "engine.physics unavailable");
    Vector3 g = {
        (float)luaL_checknumber(L, 1),
        (float)luaL_checknumber(L, 2),
        (float)luaL_checknumber(L, 3)
    };
    SkiPhysicsSetGravity(ctx->physics, g);
    return 0;
}

static int LuaPhysicsGetGravity(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    Vector3 g = (ctx && ctx->physics) ? SkiPhysicsGetGravity(ctx->physics) : (Vector3){ 0.0f, -20.0f, 0.0f };
    lua_pushnumber(L, (lua_Number)g.x);
    lua_pushnumber(L, (lua_Number)g.y);
    lua_pushnumber(L, (lua_Number)g.z);
    return 3;
}

static int LuaPhysicsSetLayerCollision(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->physics) return luaL_error(L, "engine.physics unavailable");
    SkiPhysicsLayer a = ReadPhysicsLayer(L, 1, SKI_LAYER_DEFAULT);
    SkiPhysicsLayer b = ReadPhysicsLayer(L, 2, SKI_LAYER_DEFAULT);
    bool can = (lua_toboolean(L, 3) != 0);
    SkiPhysicsSetLayerCollision(ctx->physics, a, b, can);
    return 0;
}

static int LuaPhysicsCanLayersCollide(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    SkiPhysicsLayer a = ReadPhysicsLayer(L, 1, SKI_LAYER_DEFAULT);
    SkiPhysicsLayer b = ReadPhysicsLayer(L, 2, SKI_LAYER_DEFAULT);
    lua_pushboolean(L, (ctx && ctx->physics && SkiPhysicsCanLayersCollide(ctx->physics, a, b)) ? 1 : 0);
    return 1;
}

static int LuaPhysicsSyncTerrain(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    bool ok = (ctx && ctx->physics && ctx->terrain) && SkiPhysicsSyncTerrain(ctx->physics, ctx->terrain);
    lua_pushboolean(L, ok ? 1 : 0);
    return 1;
}

static int LuaPhysicsClearTerrain(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (ctx && ctx->physics) SkiPhysicsClearTerrain(ctx->physics);
    return 0;
}

// engine.physics.attach(entity_id, desc_tbl) -> body_id | nil
static int LuaPhysicsAttach(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->physics || !ctx->entities) return luaL_error(L, "engine.physics unavailable");

    SkiEntityId eid = ReadEntityId(L, 1);
    luaL_checktype(L, 2, LUA_TTABLE);

    SkiBodyShape shape = SKI_SHAPE_BOX;
    SkiBodyMotion motion = SKI_BODY_STATIC;

    const char *shape_str = ReadOptFieldString(L, 2, "shape", "box");
    if (!ParseBodyShape(shape_str, &shape)) {
        return luaL_argerror(L, 2, "invalid physics shape (box, sphere, capsule, static_mesh)");
    }

    const char *motion_str = ReadOptFieldString(L, 2, "motion", "static");
    if (!ParseBodyMotion(motion_str, &motion)) {
        return luaL_argerror(L, 2, "invalid physics motion (static, kinematic, dynamic, trigger)");
    }

    SkiBodyDesc desc = SkiBodyDefaultDesc(shape, motion);

    lua_getfield(L, 2, "layer");
    if (!lua_isnil(L, -1)) desc.layer = ReadPhysicsLayer(L, -1, desc.layer);
    lua_pop(L, 1);

    lua_getfield(L, 2, "half_extents");
    desc.half_extents = ReadVec3Value(L, -1, desc.half_extents, true);
    lua_pop(L, 1);

    lua_getfield(L, 2, "offset");
    desc.offset = ReadVec3Value(L, -1, desc.offset, false);
    lua_pop(L, 1);

    desc.radius          = ReadOptFieldFloat(L, 2, "radius",          desc.radius);
    desc.height          = ReadOptFieldFloat(L, 2, "height",          desc.height);
    desc.mass            = ReadOptFieldFloat(L, 2, "mass",            desc.mass);
    desc.friction        = ReadOptFieldFloat(L, 2, "friction",        desc.friction);
    desc.restitution     = ReadOptFieldFloat(L, 2, "restitution",     desc.restitution);
    desc.linear_damping  = ReadOptFieldFloat(L, 2, "linear_damping",  desc.linear_damping);
    desc.angular_damping = ReadOptFieldFloat(L, 2, "angular_damping", desc.angular_damping);
    desc.gravity_factor  = ReadOptFieldFloat(L, 2, "gravity_factor",  desc.gravity_factor);
    desc.is_trigger      = ReadOptFieldBool(L,  2, "is_trigger",      desc.is_trigger);
    desc.lock_rotation   = ReadOptFieldBool(L,  2, "lock_rotation",   desc.lock_rotation);
    desc.allow_sleeping  = ReadOptFieldBool(L,  2, "allow_sleeping",  desc.allow_sleeping);
    desc.ccd             = ReadOptFieldBool(L,  2, "ccd",             desc.ccd);

    SkiBodyId bid = SkiPhysicsAttachBody(ctx->physics, ctx->entities, ctx->assets, eid, desc);
    if (!SKI_HANDLE_VALID(bid)) lua_pushnil(L);
    else lua_pushinteger(L, (lua_Integer)bid.raw);
    return 1;
}

static int LuaPhysicsDetach(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->physics || !ctx->entities) return luaL_error(L, "engine.physics unavailable");
    SkiEntityId eid = ReadEntityId(L, 1);
    lua_pushboolean(L, SkiPhysicsDetachBody(ctx->physics, ctx->entities, eid) ? 1 : 0);
    return 1;
}

static int LuaPhysicsDestroyBody(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->physics) return luaL_error(L, "engine.physics unavailable");
    SkiBodyId bid = ReadBodyId(L, 1);
    lua_pushboolean(L, SkiPhysicsDestroyBody(ctx->physics, bid) ? 1 : 0);
    return 1;
}

static int LuaPhysicsIsValid(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    SkiBodyId bid = ReadBodyId(L, 1);
    lua_pushboolean(L, (ctx && ctx->physics && SkiPhysicsIsBodyValid(ctx->physics, bid)) ? 1 : 0);
    return 1;
}

static int LuaPhysicsGetBody(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    SkiEntityId eid = ReadEntityId(L, 1);
    const SkiEntity *e = (ctx && ctx->entities) ? SkiEntitiesGetConst(ctx->entities, eid) : NULL;
    if (!e || !SKI_HANDLE_VALID(e->body_id)) lua_pushnil(L);
    else lua_pushinteger(L, (lua_Integer)e->body_id.raw);
    return 1;
}

static int LuaPhysicsSetPosition(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->physics) return luaL_error(L, "engine.physics unavailable");
    SkiBodyId bid = ReadBodyId(L, 1);
    Vector3 pos = {
        (float)luaL_checknumber(L, 2),
        (float)luaL_checknumber(L, 3),
        (float)luaL_checknumber(L, 4)
    };
    bool activate = (lua_gettop(L) >= 5 && !lua_isnil(L, 5)) ? (lua_toboolean(L, 5) != 0) : true;
    lua_pushboolean(L, SkiPhysicsSetPosition(ctx->physics, bid, pos, activate) ? 1 : 0);
    return 1;
}

static int LuaPhysicsGetPosition(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    SkiBodyId bid = ReadBodyId(L, 1);
    Vector3 pos = { 0 };
    if (!ctx || !ctx->physics || !SkiPhysicsGetPosition(ctx->physics, bid, &pos)) {
        lua_pushnil(L);
        return 1;
    }
    lua_pushnumber(L, (lua_Number)pos.x);
    lua_pushnumber(L, (lua_Number)pos.y);
    lua_pushnumber(L, (lua_Number)pos.z);
    return 3;
}

static int LuaPhysicsSetRotation(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->physics) return luaL_error(L, "engine.physics unavailable");
    SkiBodyId bid = ReadBodyId(L, 1);
    Vector3 rot = {
        (float)luaL_checknumber(L, 2),
        (float)luaL_checknumber(L, 3),
        (float)luaL_checknumber(L, 4)
    };
    bool activate = (lua_gettop(L) >= 5 && !lua_isnil(L, 5)) ? (lua_toboolean(L, 5) != 0) : true;
    lua_pushboolean(L, SkiPhysicsSetRotation(ctx->physics, bid, rot, activate) ? 1 : 0);
    return 1;
}

static int LuaPhysicsSetVelocity(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->physics) return luaL_error(L, "engine.physics unavailable");
    SkiBodyId bid = ReadBodyId(L, 1);
    Vector3 vel = {
        (float)luaL_checknumber(L, 2),
        (float)luaL_checknumber(L, 3),
        (float)luaL_checknumber(L, 4)
    };
    lua_pushboolean(L, SkiPhysicsSetLinearVelocity(ctx->physics, bid, vel) ? 1 : 0);
    return 1;
}

static int LuaPhysicsGetVelocity(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    SkiBodyId bid = ReadBodyId(L, 1);
    Vector3 vel = { 0 };
    if (!ctx || !ctx->physics || !SkiPhysicsGetLinearVelocity(ctx->physics, bid, &vel)) {
        lua_pushnil(L);
        return 1;
    }
    lua_pushnumber(L, (lua_Number)vel.x);
    lua_pushnumber(L, (lua_Number)vel.y);
    lua_pushnumber(L, (lua_Number)vel.z);
    return 3;
}

static int LuaPhysicsSetAngularVelocity(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->physics) return luaL_error(L, "engine.physics unavailable");
    SkiBodyId bid = ReadBodyId(L, 1);
    Vector3 w = {
        (float)luaL_checknumber(L, 2),
        (float)luaL_checknumber(L, 3),
        (float)luaL_checknumber(L, 4)
    };
    lua_pushboolean(L, SkiPhysicsSetAngularVelocity(ctx->physics, bid, w) ? 1 : 0);
    return 1;
}

static int LuaPhysicsApplyImpulse(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->physics) return luaL_error(L, "engine.physics unavailable");
    SkiBodyId bid = ReadBodyId(L, 1);
    Vector3 imp = {
        (float)luaL_checknumber(L, 2),
        (float)luaL_checknumber(L, 3),
        (float)luaL_checknumber(L, 4)
    };
    lua_pushboolean(L, SkiPhysicsApplyImpulse(ctx->physics, bid, imp) ? 1 : 0);
    return 1;
}

static int LuaPhysicsApplyForce(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->physics) return luaL_error(L, "engine.physics unavailable");
    SkiBodyId bid = ReadBodyId(L, 1);
    Vector3 frc = {
        (float)luaL_checknumber(L, 2),
        (float)luaL_checknumber(L, 3),
        (float)luaL_checknumber(L, 4)
    };
    lua_pushboolean(L, SkiPhysicsApplyForce(ctx->physics, bid, frc) ? 1 : 0);
    return 1;
}

static int LuaPhysicsSetLayer(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->physics) return luaL_error(L, "engine.physics unavailable");
    SkiBodyId bid = ReadBodyId(L, 1);
    SkiPhysicsLayer layer = ReadPhysicsLayer(L, 2, SKI_LAYER_DEFAULT);
    lua_pushboolean(L, SkiPhysicsSetLayer(ctx->physics, bid, layer) ? 1 : 0);
    return 1;
}

static int LuaPhysicsSetGravityFactor(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->physics) return luaL_error(L, "engine.physics unavailable");
    SkiBodyId bid = ReadBodyId(L, 1);
    float f = (float)luaL_checknumber(L, 2);
    lua_pushboolean(L, SkiPhysicsSetGravityFactor(ctx->physics, bid, f) ? 1 : 0);
    return 1;
}

static int LuaPhysicsSetCCD(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->physics) return luaL_error(L, "engine.physics unavailable");
    SkiBodyId bid = ReadBodyId(L, 1);
    bool enabled  = (lua_toboolean(L, 2) != 0);
    lua_pushboolean(L, SkiPhysicsSetCCD(ctx->physics, bid, enabled) ? 1 : 0);
    return 1;
}

static int LuaPhysicsGetCCD(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    SkiBodyId bid = ReadBodyId(L, 1);
    lua_pushboolean(L, (ctx && ctx->physics && SkiPhysicsGetCCD(ctx->physics, bid)) ? 1 : 0);
    return 1;
}

static int LuaPhysicsGetEvents(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    lua_newtable(L);
    if (!ctx || !ctx->physics) return 1;

    int count = 0;
    const SkiPhysicsEvent *evs = SkiPhysicsGetEvents(ctx->physics, &count);
    for (int i = 0; i < count; i++) {
        const SkiPhysicsEvent *e = &evs[i];
        lua_newtable(L);

        lua_pushstring(L, PhysicsEventTypeName(e->type));
        lua_setfield(L, -2, "type");

        if (SKI_HANDLE_VALID(e->entity_a)) lua_pushinteger(L, (lua_Integer)e->entity_a.raw);
        else lua_pushnil(L);
        lua_setfield(L, -2, "entity_a");

        if (SKI_HANDLE_VALID(e->entity_b)) lua_pushinteger(L, (lua_Integer)e->entity_b.raw);
        else lua_pushnil(L);
        lua_setfield(L, -2, "entity_b");

        lua_pushstring(L, SkiPhysicsLayerToName(e->layer_a));
        lua_setfield(L, -2, "layer_a");

        lua_pushstring(L, SkiPhysicsLayerToName(e->layer_b));
        lua_setfield(L, -2, "layer_b");

        lua_newtable(L);
        lua_pushnumber(L, (lua_Number)e->contact_point.x); lua_setfield(L, -2, "x");
        lua_pushnumber(L, (lua_Number)e->contact_point.y); lua_setfield(L, -2, "y");
        lua_pushnumber(L, (lua_Number)e->contact_point.z); lua_setfield(L, -2, "z");
        lua_setfield(L, -2, "point");

        lua_newtable(L);
        lua_pushnumber(L, (lua_Number)e->contact_normal.x); lua_setfield(L, -2, "x");
        lua_pushnumber(L, (lua_Number)e->contact_normal.y); lua_setfield(L, -2, "y");
        lua_pushnumber(L, (lua_Number)e->contact_normal.z); lua_setfield(L, -2, "z");
        lua_setfield(L, -2, "normal");

        lua_rawseti(L, -2, (lua_Integer)(i + 1));
    }
    return 1;
}

static int LuaPhysicsClearEvents(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (ctx && ctx->physics) SkiPhysicsClearEvents(ctx->physics);
    return 0;
}

// engine.physics.raycast(ox, oy, oz, dx, dy, dz [, max_dist [, layer_mask [, ignore_entity]]]) -> table | nil
static int LuaPhysicsRaycast(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->physics) {
        lua_pushnil(L);
        return 1;
    }

    Vector3 orig = {
        (float)luaL_checknumber(L, 1),
        (float)luaL_checknumber(L, 2),
        (float)luaL_checknumber(L, 3)
    };
    Vector3 dir = {
        (float)luaL_checknumber(L, 4),
        (float)luaL_checknumber(L, 5),
        (float)luaL_checknumber(L, 6)
    };
    float max_dist = (float)luaL_optnumber(L, 7, 200.0);
    uint32_t mask  = ReadLayerMask(L, 8);
    SkiEntityId ignore = (lua_gettop(L) >= 9) ? ReadEntityId(L, 9) : SKI_INVALID_ENTITY;

    SkiRaycastHit hit = { 0 };
    if (!SkiPhysicsRaycast(ctx->physics, orig, dir, max_dist, mask, ignore, &hit) || !hit.hit) {
        lua_pushnil(L);
        return 1;
    }

    lua_newtable(L);
    if (SKI_HANDLE_VALID(hit.entity_id)) lua_pushinteger(L, (lua_Integer)hit.entity_id.raw);
    else lua_pushnil(L);
    lua_setfield(L, -2, "entity");

    if (SKI_HANDLE_VALID(hit.body_id)) lua_pushinteger(L, (lua_Integer)hit.body_id.raw);
    else lua_pushnil(L);
    lua_setfield(L, -2, "body");

    lua_pushstring(L, SkiPhysicsLayerToName(hit.layer)); lua_setfield(L, -2, "layer");
    lua_pushboolean(L, hit.hit_terrain ? 1 : 0);         lua_setfield(L, -2, "hit_terrain");
    lua_pushnumber(L, (lua_Number)hit.distance);         lua_setfield(L, -2, "distance");
    lua_pushnumber(L, (lua_Number)hit.point.x);          lua_setfield(L, -2, "x");
    lua_pushnumber(L, (lua_Number)hit.point.y);          lua_setfield(L, -2, "y");
    lua_pushnumber(L, (lua_Number)hit.point.z);          lua_setfield(L, -2, "z");
    lua_pushnumber(L, (lua_Number)hit.normal.x);         lua_setfield(L, -2, "nx");
    lua_pushnumber(L, (lua_Number)hit.normal.y);         lua_setfield(L, -2, "ny");
    lua_pushnumber(L, (lua_Number)hit.normal.z);         lua_setfield(L, -2, "nz");
    return 1;
}

// engine.physics.overlap_sphere(cx, cy, cz, radius [, layer_mask [, ignore_entity [, max_results]]]) -> { entity_id, ... }
static int LuaPhysicsOverlapSphere(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    lua_newtable(L);
    if (!ctx || !ctx->physics) return 1;

    Vector3 center = {
        (float)luaL_checknumber(L, 1),
        (float)luaL_checknumber(L, 2),
        (float)luaL_checknumber(L, 3)
    };
    float radius = (float)luaL_checknumber(L, 4);
    uint32_t mask = ReadLayerMask(L, 5);
    SkiEntityId ignore = (lua_gettop(L) >= 6) ? ReadEntityId(L, 6) : SKI_INVALID_ENTITY;
    int max_res = (int)luaL_optinteger(L, 7, 64);
    if (max_res < 1) max_res = 1;
    if (max_res > 256) max_res = 256;

    SkiEntityId hits[256];
    int count = SkiPhysicsOverlapSphere(ctx->physics, center, radius, mask, ignore, hits, max_res);
    for (int i = 0; i < count; i++) {
        lua_pushinteger(L, (lua_Integer)hits[i].raw);
        lua_rawseti(L, -2, (lua_Integer)(i + 1));
    }
    return 1;
}

static int LuaPhysicsStats(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    SkiPhysicsStats st = (ctx && ctx->physics) ? SkiPhysicsGetStats(ctx->physics) : (SkiPhysicsStats){ 0 };
    lua_newtable(L);
    lua_pushinteger(L, st.total_bodies);                 lua_setfield(L, -2, "total_bodies");
    lua_pushinteger(L, st.active_bodies);                lua_setfield(L, -2, "active_bodies");
    lua_pushinteger(L, st.event_count);                  lua_setfield(L, -2, "event_count");
    lua_pushinteger(L, st.dropped_events);               lua_setfield(L, -2, "dropped_events");
    lua_pushboolean(L, st.has_terrain_body ? 1 : 0);     lua_setfield(L, -2, "has_terrain_body");
    lua_pushnumber(L, (lua_Number)st.last_step_ms);      lua_setfield(L, -2, "last_step_ms");
    return 1;
}

// =============================================================================
// 2. engine.env.*
// =============================================================================
static int LuaEnvApplyPreset(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->env) return luaL_error(L, "engine.env unavailable");

    const char *name = luaL_checkstring(L, 1);
    if (StrEqNoCase(name, "day"))         SkiEnvApplyPreset(ctx->env, SKI_ENV_DAY);
    else if (StrEqNoCase(name, "sunset")) SkiEnvApplyPreset(ctx->env, SKI_ENV_SUNSET);
    else if (StrEqNoCase(name, "night"))  SkiEnvApplyPreset(ctx->env, SKI_ENV_NIGHT);
    else return luaL_argerror(L, 1, "expected 'day', 'sunset', or 'night'");
    return 0;
}

static int LuaEnvSetSunDirection(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->env) return luaL_error(L, "engine.env unavailable");
    Vector3 dir = {
        (float)luaL_checknumber(L, 1),
        (float)luaL_checknumber(L, 2),
        (float)luaL_checknumber(L, 3)
    };
    SkiEnvSetSunDirection(ctx->env, dir);
    return 0;
}

// engine.env.set_sun_angles(azimuth_deg, elevation_deg)
static int LuaEnvSetSunAngles(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->env) return luaL_error(L, "engine.env unavailable");
    float az_deg = (float)luaL_checknumber(L, 1);
    float el_deg = (float)luaL_checknumber(L, 2);
    SkiEnvSetSunAngles(ctx->env, az_deg * DEG2RAD, el_deg * DEG2RAD);
    return 0;
}

static int LuaEnvSetSunOrbit(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->env) return luaL_error(L, "engine.env unavailable");
    ctx->env->sun_orbit = (lua_toboolean(L, 1) != 0);
    if (lua_gettop(L) >= 2 && lua_isnumber(L, 2)) {
        ctx->env->sun_orbit_speed = (float)lua_tonumber(L, 2);
    }
    return 0;
}

// engine.env.set_sun_color(r, g, b) or engine.env.set_sun_color({ r, g, b })
static int LuaEnvSetSunColor(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->env) return luaL_error(L, "engine.env unavailable");
    Vector3 rgb;
    if (lua_isnumber(L, 1)) {
        rgb = (Vector3){
            (float)luaL_checknumber(L, 1),
            (float)luaL_checknumber(L, 2),
            (float)luaL_checknumber(L, 3)
        };
        if (rgb.x > 1.0f || rgb.y > 1.0f || rgb.z > 1.0f) {
            rgb.x /= 255.0f; rgb.y /= 255.0f; rgb.z /= 255.0f;
        }
    } else {
        rgb = ReadRgb01Value(L, 1, ctx->env->sun_color);
    }
    SkiEnvSetSunColor(ctx->env, rgb);
    return 0;
}

static int LuaEnvSetSkyColors(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->env) return luaL_error(L, "engine.env unavailable");
    Vector3 hor = ReadRgb01Value(L, 1, ctx->env->horizon_color);
    Vector3 mid = ReadRgb01Value(L, 2, ctx->env->mid_sky_color);
    Vector3 zen = ReadRgb01Value(L, 3, ctx->env->zenith_color);
    SkiEnvSetSkyColors(ctx->env, hor, mid, zen);
    return 0;
}

static int LuaEnvSetGroundBounce(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->env) return luaL_error(L, "engine.env unavailable");
    Vector3 rgb = ReadRgb01Value(L, 1, ctx->env->ground_bounce_color);
    SkiEnvSetGroundBounce(ctx->env, rgb);
    return 0;
}

static int LuaEnvSetFog(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->env) return luaL_error(L, "engine.env unavailable");
    bool enabled  = (lua_toboolean(L, 1) != 0);
    float start   = (float)luaL_optnumber(L, 2, ctx->env->fog_start);
    float density = (float)luaL_optnumber(L, 3, ctx->env->fog_density);
    SkiEnvSetFog(ctx->env, enabled, start, density);
    return 0;
}

static int LuaEnvSetClouds(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->env) return luaL_error(L, "engine.env unavailable");
    SkiEnvSetClouds(ctx->env, lua_toboolean(L, 1) != 0);
    return 0;
}

static int LuaEnvSetOutline(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->env) return luaL_error(L, "engine.env unavailable");
    bool enabled = (lua_toboolean(L, 1) != 0);
    float width  = (float)luaL_optnumber(L, 2, ctx->env->outline_width);
    Vector3 col  = (lua_gettop(L) >= 3) ? ReadRgb01Value(L, 3, ctx->env->outline_color) : ctx->env->outline_color;
    SkiEnvSetOutline(ctx->env, enabled, width, col);
    return 0;
}

static int LuaEnvSetStyle(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->env) return luaL_error(L, "engine.env unavailable");
    int mode = SKI_STYLE_CLEAN_CEL;
    if (lua_isinteger(L, 1)) {
        mode = (int)lua_tointeger(L, 1);
    } else if (lua_isstring(L, 1)) {
        const char *s = lua_tostring(L, 1);
        if (StrEqNoCase(s, "clean_cel") || StrEqNoCase(s, "cel"))           mode = SKI_STYLE_CLEAN_CEL;
        else if (StrEqNoCase(s, "comic_hatch") || StrEqNoCase(s, "hatch"))  mode = SKI_STYLE_COMIC_HATCH;
        else if (StrEqNoCase(s, "halftone"))                                mode = SKI_STYLE_HALFTONE;
        else return luaL_argerror(L, 1, "expected 'clean_cel', 'comic_hatch', or 'halftone'");
    }
    SkiEnvSetStyleMode(ctx->env, mode);
    return 0;
}

// engine.env.set_toon_ramp({ {r,g,b,a}, {r,g,b,a}, {r,g,b,a}, {r,g,b,a} })
static int LuaEnvSetToonRamp(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->env) return luaL_error(L, "engine.env unavailable");
    luaL_checktype(L, 1, LUA_TTABLE);

    Vector4 bands[4];
    for (int i = 0; i < 4; i++) {
        bands[i] = ctx->env->ramp_bands[i];
        lua_rawgeti(L, 1, (lua_Integer)(i + 1));
        if (lua_istable(L, -1)) {
            Vector3 rgb = ReadRgb01Value(L, -1, (Vector3){ bands[i].x, bands[i].y, bands[i].z });
            float w = bands[i].w;
            lua_rawgeti(L, -1, 4);
            if (lua_isnumber(L, -1)) w = (float)lua_tonumber(L, -1);
            lua_pop(L, 1);
            bands[i] = (Vector4){ rgb.x, rgb.y, rgb.z, w };
        }
        lua_pop(L, 1);
    }
    SkiEnvSetToonRamp(ctx->env, bands);
    return 0;
}

static int LuaEnvSetShadowBounds(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->env) return luaL_error(L, "engine.env unavailable");
    ctx->env->shadow_frustum_size = (float)luaL_checknumber(L, 1);
    if (lua_gettop(L) >= 2 && lua_isnumber(L, 2)) ctx->env->shadow_distance = (float)lua_tonumber(L, 2);
    if (lua_gettop(L) >= 3 && lua_isnumber(L, 3)) ctx->env->shadow_near     = (float)lua_tonumber(L, 3);
    if (lua_gettop(L) >= 4 && lua_isnumber(L, 4)) ctx->env->shadow_far      = (float)lua_tonumber(L, 4);
    return 0;
}

static int LuaEnvClearPointLights(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (ctx && ctx->env) SkiEnvClearPointLights(ctx->env);
    return 0;
}

// engine.env.add_point_light(x, y, z, color, radius, intensity) -> bool
static int LuaEnvAddPointLight(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->env) return luaL_error(L, "engine.env unavailable");
    Vector3 pos = {
        (float)luaL_checknumber(L, 1),
        (float)luaL_checknumber(L, 2),
        (float)luaL_checknumber(L, 3)
    };
    Vector3 col     = ReadRgb01Value(L, 4, (Vector3){ 1.0f, 0.9f, 0.5f });
    float radius    = (float)luaL_optnumber(L, 5, 6.0);
    float intensity = (float)luaL_optnumber(L, 6, 1.0);
    lua_pushboolean(L, SkiEnvAddPointLight(ctx->env, pos, col, radius, intensity) ? 1 : 0);
    return 1;
}

// =============================================================================
// 3. engine.particles.*
// =============================================================================
static int LuaParticlesClear(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (ctx && ctx->particles) SkiParticlesClear(ctx->particles);
    return 0;
}

static int LuaParticlesCount(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    lua_pushinteger(L, (ctx && ctx->particles) ? ctx->particles->active_count : 0);
    return 1;
}

static int LuaParticlesSetSmokeEmitter(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->particles) return luaL_error(L, "engine.particles unavailable");
    bool enabled = (lua_toboolean(L, 1) != 0);
    Vector3 orig = ctx->particles->smoke_origin;
    if (lua_gettop(L) >= 4) {
        orig.x = (float)luaL_checknumber(L, 2);
        orig.y = (float)luaL_checknumber(L, 3);
        orig.z = (float)luaL_checknumber(L, 4);
    }
    SkiParticlesSetSmokeEmitter(ctx->particles, enabled, orig);
    return 0;
}

static int LuaParticlesSetWind(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->particles) return luaL_error(L, "engine.particles unavailable");
    bool enabled = (lua_toboolean(L, 1) != 0);
    Vector3 dir = ctx->particles->wind_direction;
    if (lua_gettop(L) >= 4) {
        dir.x = (float)luaL_checknumber(L, 2);
        dir.y = (float)luaL_checknumber(L, 3);
        dir.z = (float)luaL_checknumber(L, 4);
    }
    float strength = (float)luaL_optnumber(L, 5, ctx->particles->wind_strength);
    SkiParticlesSetWind(ctx->particles, enabled, dir, strength);
    return 0;
}

static int LuaParticlesPrewarmLeaves(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->particles) return luaL_error(L, "engine.particles unavailable");
    Vector3 focus = {
        (float)luaL_checknumber(L, 1),
        (float)luaL_checknumber(L, 2),
        (float)luaL_checknumber(L, 3)
    };
    int count = (int)luaL_optinteger(L, 4, 24);
    SkiParticlesPrewarmLeaves(ctx->particles, focus, count);
    return 0;
}

static int LuaParticlesSetSpeedLines(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->particles) return luaL_error(L, "engine.particles unavailable");
    SkiParticlesSetSpeedLines(ctx->particles, lua_toboolean(L, 1) != 0);
    return 0;
}

static int LuaParticlesAddShake(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->particles) return luaL_error(L, "engine.particles unavailable");
    SkiParticlesAddShake(ctx->particles, (float)luaL_checknumber(L, 1));
    return 0;
}

static int LuaParticlesSpawnSmoke(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->particles) return luaL_error(L, "engine.particles unavailable");
    Vector3 orig = {
        (float)luaL_checknumber(L, 1),
        (float)luaL_checknumber(L, 2),
        (float)luaL_checknumber(L, 3)
    };
    float scale = (float)luaL_optnumber(L, 4, 1.0);
    Color tint  = (lua_gettop(L) >= 5) ? ReadColorValue(L, 5, LIGHTGRAY) : LIGHTGRAY;
    SkiParticlesSpawnSmoke(ctx->particles, orig, scale, tint);
    return 0;
}

static int LuaParticlesSpawnSmallExplosion(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->particles) return luaL_error(L, "engine.particles unavailable");
    Vector3 orig = {
        (float)luaL_checknumber(L, 1),
        (float)luaL_checknumber(L, 2),
        (float)luaL_checknumber(L, 3)
    };
    SkiParticlesSpawnSmallExplosion(ctx->particles, orig);
    return 0;
}

static int LuaParticlesSpawnBigExplosion(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->particles) return luaL_error(L, "engine.particles unavailable");
    Vector3 orig = {
        (float)luaL_checknumber(L, 1),
        (float)luaL_checknumber(L, 2),
        (float)luaL_checknumber(L, 3)
    };
    SkiParticlesSpawnBigExplosion(ctx->particles, orig);
    return 0;
}

static int LuaParticlesSpawnMuzzleFlash(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->particles) return luaL_error(L, "engine.particles unavailable");
    Vector3 orig = {
        (float)luaL_checknumber(L, 1),
        (float)luaL_checknumber(L, 2),
        (float)luaL_checknumber(L, 3)
    };
    Vector3 fwd = {
        (float)luaL_checknumber(L, 4),
        (float)luaL_checknumber(L, 5),
        (float)luaL_checknumber(L, 6)
    };
    SkiParticlesSpawnMuzzleFlash(ctx->particles, orig, fwd);
    return 0;
}

static int LuaParticlesBindSfx(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->particles || !ctx->audio) return luaL_error(L, "engine.particles/audio unavailable");
    luaL_checktype(L, 1, LUA_TTABLE);

    SkiParticleSfxBank bank = ctx->particles->sfx;

    lua_getfield(L, 1, "smoke_puff");       if (!lua_isnil(L, -1)) bank.smoke_puff       = ReadSoundId(L, -1); lua_pop(L, 1);
    lua_getfield(L, 1, "smoke_loop");       if (!lua_isnil(L, -1)) bank.smoke_loop       = ReadSoundId(L, -1); lua_pop(L, 1);
    lua_getfield(L, 1, "small_explosion");  if (!lua_isnil(L, -1)) bank.small_explosion  = ReadSoundId(L, -1); lua_pop(L, 1);
    lua_getfield(L, 1, "big_explosion");    if (!lua_isnil(L, -1)) bank.big_explosion    = ReadSoundId(L, -1); lua_pop(L, 1);
    lua_getfield(L, 1, "muzzle_flash");     if (!lua_isnil(L, -1)) bank.muzzle_flash     = ReadSoundId(L, -1); lua_pop(L, 1);
    lua_getfield(L, 1, "debris_bounce");    if (!lua_isnil(L, -1)) bank.debris_bounce    = ReadSoundId(L, -1); lua_pop(L, 1);
    lua_getfield(L, 1, "wind_loop");        if (!lua_isnil(L, -1)) bank.wind_loop        = ReadSoundId(L, -1); lua_pop(L, 1);
    lua_getfield(L, 1, "wind_gust");        if (!lua_isnil(L, -1)) bank.wind_gust        = ReadSoundId(L, -1); lua_pop(L, 1);
    lua_getfield(L, 1, "speed_lines_loop"); if (!lua_isnil(L, -1)) bank.speed_lines_loop = ReadSoundId(L, -1); lua_pop(L, 1);

    SkiParticlesBindAudio(ctx->particles, ctx->audio, bank);
    return 0;
}

// =============================================================================
// 4. engine.ui.*
// =============================================================================
static SkiUIAnchor ParseAnchor(const char *s) {
    if (!s) return SKI_ANCHOR_TOP_LEFT;
    if (StrEqNoCase(s, "top_left"))      return SKI_ANCHOR_TOP_LEFT;
    if (StrEqNoCase(s, "top_center"))    return SKI_ANCHOR_TOP_CENTER;
    if (StrEqNoCase(s, "top_right"))     return SKI_ANCHOR_TOP_RIGHT;
    if (StrEqNoCase(s, "center_left"))   return SKI_ANCHOR_CENTER_LEFT;
    if (StrEqNoCase(s, "center"))        return SKI_ANCHOR_CENTER;
    if (StrEqNoCase(s, "center_right"))  return SKI_ANCHOR_CENTER_RIGHT;
    if (StrEqNoCase(s, "bottom_left"))   return SKI_ANCHOR_BOTTOM_LEFT;
    if (StrEqNoCase(s, "bottom_center")) return SKI_ANCHOR_BOTTOM_CENTER;
    if (StrEqNoCase(s, "bottom_right"))  return SKI_ANCHOR_BOTTOM_RIGHT;
    return SKI_ANCHOR_TOP_LEFT;
}

static SkiUITextAlign ParseTextAlign(const char *s) {
    if (!s) return SKI_TEXT_ALIGN_LEFT;
    if (StrEqNoCase(s, "center")) return SKI_TEXT_ALIGN_CENTER;
    if (StrEqNoCase(s, "right"))  return SKI_TEXT_ALIGN_RIGHT;
    return SKI_TEXT_ALIGN_LEFT;
}

static int LuaUIVirtualSize(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    lua_pushnumber(L, (lua_Number)SkiUIGetVirtualWidth(ctx ? ctx->ui : NULL));
    lua_pushnumber(L, (lua_Number)SkiUIGetVirtualHeight(ctx ? ctx->ui : NULL));
    return 2;
}

static int LuaUIScale(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    lua_pushnumber(L, (lua_Number)SkiUIGetScale(ctx ? ctx->ui : NULL));
    return 1;
}

static int LuaUIAnchorRect(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->ui) return luaL_error(L, "engine.ui unavailable");

    SkiUIAnchor anchor = ParseAnchor(luaL_checkstring(L, 1));
    float ox = (float)luaL_checknumber(L, 2);
    float oy = (float)luaL_checknumber(L, 3);
    float w  = (float)luaL_checknumber(L, 4);
    float h  = (float)luaL_checknumber(L, 5);

    PushRectTable(L, SkiUIAnchorRect(ctx->ui, anchor, ox, oy, w, h));
    return 1;
}

static int LuaUIMeasureText(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->ui) return luaL_error(L, "engine.ui unavailable");

    const char *text = luaL_checkstring(L, 1);
    float font_sz    = (float)luaL_optnumber(L, 2, 20.0);
    SkiAssetId font  = (lua_gettop(L) >= 3) ? ReadAssetId(L, 3) : SKI_INVALID_ASSET;

    Vector2 sz = SkiUIMeasureText(ctx->ui, ctx->assets, font, text, font_sz);
    lua_pushnumber(L, (lua_Number)sz.x);
    lua_pushnumber(L, (lua_Number)sz.y);
    return 2;
}

static int LuaUISetDefaultFont(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->ui) return luaL_error(L, "engine.ui unavailable");
    SkiUISetDefaultFont(ctx->ui, ReadAssetId(L, 1));
    return 0;
}

static int LuaUISetFocus(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (ctx && ctx->ui) SkiUISetFocus(ctx->ui, (int)luaL_checkinteger(L, 1));
    return 0;
}

static int LuaUIResetFocus(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (ctx && ctx->ui) SkiUIResetFocus(ctx->ui);
    return 0;
}

static int LuaUIGetFocus(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    lua_pushinteger(L, (ctx && ctx->ui) ? SkiUIGetFocus(ctx->ui) : -1);
    return 1;
}

static int LuaUIDimBackdrop(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->ui) return luaL_error(L, "engine.ui unavailable");
    float alpha = (float)luaL_optnumber(L, 1, 0.55);
    SkiUIDrawDimBackdrop(ctx->ui, alpha);
    return 0;
}

// engine.ui.panel(rect [, opts])
static int LuaUIPanel(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->ui) return luaL_error(L, "engine.ui unavailable");

    Rectangle r = ReadRectValue(L, 1);
    Color bg     = ctx->ui->theme.panel_bg;
    Color border = ctx->ui->theme.panel_border;
    float thick  = ctx->ui->theme.border_thickness;
    float round  = ctx->ui->theme.corner_roundness;

    Color tint = (Color){ 0, 0, 0, 0 };

    if (lua_gettop(L) >= 2 && lua_istable(L, 2)) {
        lua_getfield(L, 2, "bg");     bg     = ReadColorValue(L, -1, bg);     lua_pop(L, 1);
        lua_getfield(L, 2, "border"); border = ReadColorValue(L, -1, border); lua_pop(L, 1);
        lua_getfield(L, 2, "tint");   tint   = ReadColorValue(L, -1, tint);   lua_pop(L, 1);
        thick = ReadOptFieldFloat(L, 2, "border_thickness", thick);
        round = ReadOptFieldFloat(L, 2, "roundness",        round);
    }

    SkiUIPanelSkinned(ctx->ui, ctx->assets, r, bg, border, thick, round, tint);
    return 0;
}

// engine.ui.nine_slice(tex_id, rect, left, top, right, bottom [, tint])
static int LuaUINineSlice(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->ui) return luaL_error(L, "engine.ui unavailable");

    SkiAssetId tex = ReadAssetId(L, 1);
    Rectangle r    = ReadRectValue(L, 2);
    int left       = (int)luaL_checkinteger(L, 3);
    int top        = (int)luaL_checkinteger(L, 4);
    int right      = (int)luaL_checkinteger(L, 5);
    int bottom     = (int)luaL_checkinteger(L, 6);
    Color tint     = (lua_gettop(L) >= 7) ? ReadColorValue(L, 7, WHITE) : WHITE;

    SkiUINineSlice(ctx->ui, ctx->assets, tex, r, left, top, right, bottom, tint);
    return 0;
}

// engine.ui.image(tex_id, rect [, tint])
static int LuaUIImage(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->ui) return luaL_error(L, "engine.ui unavailable");

    SkiAssetId tex = ReadAssetId(L, 1);
    Rectangle r    = ReadRectValue(L, 2);
    Color tint     = (lua_gettop(L) >= 3) ? ReadColorValue(L, 3, WHITE) : WHITE;

    SkiUIImage(ctx->ui, ctx->assets, tex, r, tint);
    return 0;
}

// engine.ui.label(text, x, y [, font_size [, color [, align [, font_id]]]])
static int LuaUILabel(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->ui) return luaL_error(L, "engine.ui unavailable");

    const char *text = luaL_checkstring(L, 1);
    float x          = (float)luaL_checknumber(L, 2);
    float y          = (float)luaL_checknumber(L, 3);
    float font_sz    = (float)luaL_optnumber(L, 4, 20.0);
    Color col        = (lua_gettop(L) >= 5) ? ReadColorValue(L, 5, ctx->ui->theme.text_primary)
                                            : ctx->ui->theme.text_primary;
    SkiUITextAlign align = (lua_gettop(L) >= 6 && lua_isstring(L, 6))
        ? ParseTextAlign(lua_tostring(L, 6))
        : SKI_TEXT_ALIGN_LEFT;
    SkiAssetId font  = (lua_gettop(L) >= 7) ? ReadAssetId(L, 7) : SKI_INVALID_ASSET;

    SkiUILabel(ctx->ui, ctx->assets, font, text, x, y, font_sz, col, align);
    return 0;
}

// engine.ui.progress_bar(rect, value_01 [, opts])
static int LuaUIProgressBar(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->ui) return luaL_error(L, "engine.ui unavailable");

    Rectangle r  = ReadRectValue(L, 1);
    float val    = (float)luaL_checknumber(L, 2);
    Color fill   = LIME;
    Color bg     = ctx->ui->theme.bar_bg;
    const char *text = NULL;
    SkiAssetId font  = SKI_INVALID_ASSET;

    if (lua_gettop(L) >= 3 && lua_istable(L, 3)) {
        lua_getfield(L, 3, "fill_color"); fill = ReadColorValue(L, -1, fill); lua_pop(L, 1);
        lua_getfield(L, 3, "bg_color");   bg   = ReadColorValue(L, -1, bg);   lua_pop(L, 1);
        text = ReadOptFieldString(L, 3, "text", NULL);
        lua_getfield(L, 3, "font");       font = ReadAssetId(L, -1);          lua_pop(L, 1);
    }

    SkiUIProgressBar(ctx->ui, ctx->assets, font, r, val, fill, bg, text);
    return 0;
}

// engine.ui.button(rect, label [, opts_or_enabled]) -> bool
static int LuaUIButton(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->ui) return luaL_error(L, "engine.ui unavailable");

    Rectangle r      = ReadRectValue(L, 1);
    const char *lbl  = luaL_checkstring(L, 2);
    bool enabled     = true;
    SkiAssetId font  = SKI_INVALID_ASSET;

    if (lua_gettop(L) >= 3) {
        if (lua_isboolean(L, 3)) {
            enabled = (lua_toboolean(L, 3) != 0);
        } else if (lua_istable(L, 3)) {
            enabled = ReadOptFieldBool(L, 3, "enabled", true);
            lua_getfield(L, 3, "font"); font = ReadAssetId(L, -1); lua_pop(L, 1);
        }
    }

    bool clicked = SkiUIButton(ctx->ui, ctx->assets, font, r, lbl, enabled);
    lua_pushboolean(L, clicked ? 1 : 0);
    return 1;
}

// engine.ui.card(rect, opts) -> bool
static int LuaUICard(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->ui) return luaL_error(L, "engine.ui unavailable");

    Rectangle r = ReadRectValue(L, 1);
    luaL_checktype(L, 2, LUA_TTABLE);

    const char *title    = ReadOptFieldString(L, 2, "title",    "");
    const char *subtitle = ReadOptFieldString(L, 2, "subtitle", "");
    const char *body     = ReadOptFieldString(L, 2, "body",     "");

    lua_getfield(L, 2, "accent");
    Color accent = ReadColorValue(L, -1, SKYBLUE);
    lua_pop(L, 1);

    lua_getfield(L, 2, "icon");
    SkiAssetId icon = ReadAssetId(L, -1);
    lua_pop(L, 1);

    lua_getfield(L, 2, "font");
    SkiAssetId font = ReadAssetId(L, -1);
    lua_pop(L, 1);

    bool picked = SkiUICard(ctx->ui, ctx->assets, font, r, title, subtitle, body, accent, icon);
    lua_pushboolean(L, picked ? 1 : 0);
    return 1;
}

static SkiUISlice ReadSliceValue(lua_State *L, int idx, SkiUISlice def_val) {
    if (lua_isnoneornil(L, idx)) return def_val;
    int abs_idx = lua_absindex(L, idx);
    if (lua_isnumber(L, abs_idx)) {
        int s = (int)lua_tointeger(L, abs_idx);
        return (SkiUISlice){ s, s, s, s };
    }
    if (!lua_istable(L, abs_idx)) return def_val;

    SkiUISlice out = def_val;
    lua_getfield(L, abs_idx, "left");
    if (lua_isnumber(L, -1)) out.left = (int)lua_tointeger(L, -1);
    else { lua_rawgeti(L, abs_idx, 1); if (lua_isnumber(L, -1)) out.left = (int)lua_tointeger(L, -1); lua_pop(L, 1); }
    lua_pop(L, 1);

    lua_getfield(L, abs_idx, "top");
    if (lua_isnumber(L, -1)) out.top = (int)lua_tointeger(L, -1);
    else { lua_rawgeti(L, abs_idx, 2); if (lua_isnumber(L, -1)) out.top = (int)lua_tointeger(L, -1); lua_pop(L, 1); }
    lua_pop(L, 1);

    lua_getfield(L, abs_idx, "right");
    if (lua_isnumber(L, -1)) out.right = (int)lua_tointeger(L, -1);
    else { lua_rawgeti(L, abs_idx, 3); if (lua_isnumber(L, -1)) out.right = (int)lua_tointeger(L, -1); lua_pop(L, 1); }
    lua_pop(L, 1);

    lua_getfield(L, abs_idx, "bottom");
    if (lua_isnumber(L, -1)) out.bottom = (int)lua_tointeger(L, -1);
    else { lua_rawgeti(L, abs_idx, 4); if (lua_isnumber(L, -1)) out.bottom = (int)lua_tointeger(L, -1); lua_pop(L, 1); }
    lua_pop(L, 1);

    return out;
}

// engine.ui.set_skin(skin_tbl | nil)
static int LuaUISetSkin(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->ui) return luaL_error(L, "engine.ui unavailable");

    if (lua_gettop(L) < 1 || lua_isnil(L, 1)) {
        SkiUIClearSkin(ctx->ui);
        return 0;
    }
    luaL_checktype(L, 1, LUA_TTABLE);

    SkiUISkin s = SkiUIDefaultSkin();
    s.enabled = ReadOptFieldBool(L, 1, "enabled", true);

    lua_getfield(L, 1, "panel_tex");         if (!lua_isnil(L, -1)) s.panel_tex         = ReadAssetId(L, -1); lua_pop(L, 1);
    lua_getfield(L, 1, "panel_slice");       s.panel_slice = ReadSliceValue(L, -1, s.panel_slice);             lua_pop(L, 1);
    lua_getfield(L, 1, "panel_tint");        s.panel_tint  = ReadColorValue(L, -1, s.panel_tint);              lua_pop(L, 1);

    lua_getfield(L, 1, "btn_normal_tex");    if (!lua_isnil(L, -1)) s.btn_normal_tex    = ReadAssetId(L, -1); lua_pop(L, 1);
    lua_getfield(L, 1, "btn_hover_tex");     if (!lua_isnil(L, -1)) s.btn_hover_tex     = ReadAssetId(L, -1); lua_pop(L, 1);
    lua_getfield(L, 1, "btn_pressed_tex");   if (!lua_isnil(L, -1)) s.btn_pressed_tex   = ReadAssetId(L, -1); lua_pop(L, 1);
    lua_getfield(L, 1, "btn_disabled_tex");  if (!lua_isnil(L, -1)) s.btn_disabled_tex  = ReadAssetId(L, -1); lua_pop(L, 1);
    lua_getfield(L, 1, "btn_slice");         s.btn_slice = ReadSliceValue(L, -1, s.btn_slice);                 lua_pop(L, 1);

    lua_getfield(L, 1, "bar_bg_tex");        if (!lua_isnil(L, -1)) s.bar_bg_tex        = ReadAssetId(L, -1); lua_pop(L, 1);
    lua_getfield(L, 1, "bar_fill_tex");      if (!lua_isnil(L, -1)) s.bar_fill_tex      = ReadAssetId(L, -1); lua_pop(L, 1);
    lua_getfield(L, 1, "bar_slice");         s.bar_slice = ReadSliceValue(L, -1, s.bar_slice);                 lua_pop(L, 1);
    s.bar_pad_x = ReadOptFieldFloat(L, 1, "bar_pad_x", s.bar_pad_x);
    s.bar_pad_y = ReadOptFieldFloat(L, 1, "bar_pad_y", s.bar_pad_y);

    lua_getfield(L, 1, "card_tex");          if (!lua_isnil(L, -1)) s.card_tex          = ReadAssetId(L, -1); lua_pop(L, 1);
    lua_getfield(L, 1, "card_hover_tex");    if (!lua_isnil(L, -1)) s.card_hover_tex    = ReadAssetId(L, -1); lua_pop(L, 1);
    lua_getfield(L, 1, "card_selected_tex"); if (!lua_isnil(L, -1)) s.card_selected_tex = ReadAssetId(L, -1); lua_pop(L, 1);
    lua_getfield(L, 1, "card_slice");        s.card_slice = ReadSliceValue(L, -1, s.card_slice);               lua_pop(L, 1);

    lua_getfield(L, 1, "marquee_tex");       if (!lua_isnil(L, -1)) s.marquee_tex       = ReadAssetId(L, -1); lua_pop(L, 1);
    lua_getfield(L, 1, "marquee_slice");     s.marquee_slice  = ReadSliceValue(L, -1, s.marquee_slice);        lua_pop(L, 1);
    lua_getfield(L, 1, "marquee_tint");      s.marquee_tint   = ReadColorValue(L, -1, s.marquee_tint);         lua_pop(L, 1);
    lua_getfield(L, 1, "marquee_fill");      s.marquee_fill   = ReadColorValue(L, -1, s.marquee_fill);         lua_pop(L, 1);
    lua_getfield(L, 1, "marquee_border");    s.marquee_border = ReadColorValue(L, -1, s.marquee_border);       lua_pop(L, 1);

    SkiUISetSkin(ctx->ui, s);
    return 0;
}

static int LuaUIClearSkin(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (ctx && ctx->ui) SkiUIClearSkin(ctx->ui);
    return 0;
}

static int LuaUIHasSkin(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    lua_pushboolean(L, (ctx && ctx->ui && SkiUIHasSkin(ctx->ui)) ? 1 : 0);
    return 1;
}

// engine.ui.set_cursor(tex_id | nil [, opts])
static int LuaUISetCursor(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->ui) return luaL_error(L, "engine.ui unavailable");

    if (lua_gettop(L) < 1 || lua_isnil(L, 1)) {
        SkiUIClearCursor(ctx->ui);
        return 0;
    }

    SkiAssetId tex = ReadAssetId(L, 1);
    float hx = 0.0f, hy = 0.0f, w = 0.0f, h = 0.0f;
    Color tint = WHITE;

    if (lua_gettop(L) >= 2 && lua_istable(L, 2)) {
        hx = ReadOptFieldFloat(L, 2, "hotspot_x", 0.0f);
        hy = ReadOptFieldFloat(L, 2, "hotspot_y", 0.0f);
        w  = ReadOptFieldFloat(L, 2, "width",     0.0f);
        h  = ReadOptFieldFloat(L, 2, "height",    0.0f);
        lua_getfield(L, 2, "tint"); tint = ReadColorValue(L, -1, tint); lua_pop(L, 1);
    }

    SkiUISetCursor(ctx->ui, tex, hx, hy, w, h, tint);
    return 0;
}

static int LuaUIClearCursor(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (ctx && ctx->ui) SkiUIClearCursor(ctx->ui);
    return 0;
}

// engine.ui.is_hovered(rect) -> bool
static int LuaUIIsHovered(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->ui) return luaL_error(L, "engine.ui unavailable");
    Rectangle r = ReadRectValue(L, 1);
    lua_pushboolean(L, SkiUIIsRectHovered(ctx->ui, r) ? 1 : 0);
    return 1;
}

// engine.ui.marquee(rect [, opts])
static int LuaUIMarquee(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->ui) return luaL_error(L, "engine.ui unavailable");

    Rectangle r = ReadRectValue(L, 1);
    SkiAssetId tex = SKI_INVALID_ASSET;
    Color tint   = (Color){ 0, 0, 0, 0 };
    Color fill   = (Color){ 0, 0, 0, 0 };
    Color border = (Color){ 0, 0, 0, 0 };

    if (lua_gettop(L) >= 2 && lua_istable(L, 2)) {
        lua_getfield(L, 2, "tex");    tex    = ReadAssetId(L, -1);          lua_pop(L, 1);
        lua_getfield(L, 2, "tint");   tint   = ReadColorValue(L, -1, tint); lua_pop(L, 1);
        lua_getfield(L, 2, "fill");   fill   = ReadColorValue(L, -1, fill); lua_pop(L, 1);
        lua_getfield(L, 2, "border"); border = ReadColorValue(L, -1, border); lua_pop(L, 1);
    }

    SkiUIMarquee(ctx->ui, ctx->assets, r, tex, tint, fill, border);
    return 0;
}

// engine.ui.unit_card(rect, opts) -> clicked, hovered
static int LuaUIUnitCard(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->ui) return luaL_error(L, "engine.ui unavailable");

    Rectangle r = ReadRectValue(L, 1);
    luaL_checktype(L, 2, LUA_TTABLE);

    SkiUIUnitCardDesc desc = SkiUIDefaultUnitCardDesc();
    SkiAssetId font = SKI_INVALID_ASSET;

    lua_getfield(L, 2, "portrait");     if (!lua_isnil(L, -1)) desc.portrait_id  = ReadAssetId(L, -1); lua_pop(L, 1);
    lua_getfield(L, 2, "banner");       if (!lua_isnil(L, -1)) desc.banner_id    = ReadAssetId(L, -1); lua_pop(L, 1);
    lua_getfield(L, 2, "font");         if (!lua_isnil(L, -1)) font              = ReadAssetId(L, -1); lua_pop(L, 1);
    desc.label      = ReadOptFieldString(L, 2, "label",      NULL);
    desc.count_text = ReadOptFieldString(L, 2, "count_text", NULL);
    desc.hp_01      = ReadOptFieldFloat(L,  2, "hp",         desc.hp_01);
    desc.morale_01  = ReadOptFieldFloat(L,  2, "morale",     desc.morale_01);
    desc.selected   = ReadOptFieldBool(L,   2, "selected",   desc.selected);
    desc.routing    = ReadOptFieldBool(L,   2, "routing",    desc.routing);
    desc.enabled    = ReadOptFieldBool(L,   2, "enabled",    desc.enabled);

    lua_getfield(L, 2, "hp_color");     desc.hp_color     = ReadColorValue(L, -1, desc.hp_color);     lua_pop(L, 1);
    lua_getfield(L, 2, "morale_color"); desc.morale_color = ReadColorValue(L, -1, desc.morale_color); lua_pop(L, 1);
    lua_getfield(L, 2, "accent");       desc.accent_color = ReadColorValue(L, -1, desc.accent_color); lua_pop(L, 1);

    bool hovered = false;
    bool clicked = SkiUIUnitCard(ctx->ui, ctx->assets, font, r, desc, &hovered);
    lua_pushboolean(L, clicked ? 1 : 0);
    lua_pushboolean(L, hovered ? 1 : 0);
    return 2;
}

// =============================================================================
// 5. engine.tactical.*
// =============================================================================
static int ReadOptFieldInt(lua_State *L, int tbl_idx, const char *field, int def_val) {
    int out = def_val;
    lua_getfield(L, tbl_idx, field);
    if (lua_isnumber(L, -1)) out = (int)lua_tointeger(L, -1);
    lua_pop(L, 1);
    return out;
}

static int LuaTacticalClear(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (ctx && ctx->tactical) SkiTacticalClear(ctx->tactical);
    return 0;
}

static int LuaTacticalCount(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    lua_pushinteger(L, (ctx && ctx->tactical) ? SkiTacticalCount(ctx->tactical) : 0);
    return 1;
}

static int LuaTacticalSetHeightOffset(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->tactical) return luaL_error(L, "engine.tactical unavailable");
    SkiTacticalSetHeightOffset(ctx->tactical, (float)luaL_checknumber(L, 1));
    return 0;
}

static int LuaTacticalGetHeightOffset(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    lua_pushnumber(L, (lua_Number)SkiTacticalGetHeightOffset(ctx ? ctx->tactical : NULL));
    return 1;
}

// engine.tactical.ring(x, z, radius [, opts]) -> bool
static int LuaTacticalRing(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->tactical) return luaL_error(L, "engine.tactical unavailable");

    float x = (float)luaL_checknumber(L, 1);
    float z = (float)luaL_checknumber(L, 2);
    float r = (float)luaL_checknumber(L, 3);

    float thickness = 0.18f;
    Color col       = (Color){ 90, 235, 130, 215 };
    Color fill_col  = BLANK;
    int segments    = 0;
    bool dashed     = false;
    float y_offset  = -1.0f;

    if (lua_gettop(L) >= 4 && lua_istable(L, 4)) {
        thickness = ReadOptFieldFloat(L, 4, "thickness", thickness);
        segments  = ReadOptFieldInt(L,   4, "segments",  segments);
        dashed    = ReadOptFieldBool(L,  4, "dashed",    dashed);
        y_offset  = ReadOptFieldFloat(L, 4, "y_offset",  y_offset);
        lua_getfield(L, 4, "color");      col      = ReadColorValue(L, -1, col);      lua_pop(L, 1);
        lua_getfield(L, 4, "fill_color"); fill_col = ReadColorValue(L, -1, fill_col); lua_pop(L, 1);
    } else if (lua_gettop(L) >= 4 && !lua_isnil(L, 4)) {
        col = ReadColorValue(L, 4, col);
    }

    lua_pushboolean(L, SkiTacticalAddRing(ctx->tactical, x, z, r, thickness, col, fill_col,
                                          segments, dashed, y_offset) ? 1 : 0);
    return 1;
}

// engine.tactical.dot(x, z, radius [, opts]) -> bool
static int LuaTacticalDot(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->tactical) return luaL_error(L, "engine.tactical unavailable");

    float x = (float)luaL_checknumber(L, 1);
    float z = (float)luaL_checknumber(L, 2);
    float r = (float)luaL_checknumber(L, 3);

    Color col        = (Color){ 120, 240, 150, 205 };
    Color border_col = BLANK;
    int segments     = 12;
    float y_offset   = -1.0f;

    if (lua_gettop(L) >= 4 && lua_istable(L, 4)) {
        segments = ReadOptFieldInt(L,   4, "segments", segments);
        y_offset = ReadOptFieldFloat(L, 4, "y_offset", y_offset);
        lua_getfield(L, 4, "color");        col        = ReadColorValue(L, -1, col);        lua_pop(L, 1);
        lua_getfield(L, 4, "border_color"); border_col = ReadColorValue(L, -1, border_col); lua_pop(L, 1);
    } else if (lua_gettop(L) >= 4 && !lua_isnil(L, 4)) {
        col = ReadColorValue(L, 4, col);
    }

    lua_pushboolean(L, SkiTacticalAddDot(ctx->tactical, x, z, r, col, border_col,
                                         segments, y_offset) ? 1 : 0);
    return 1;
}

// engine.tactical.line(x1, z1, x2, z2 [, opts]) -> bool
static int LuaTacticalLine(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->tactical) return luaL_error(L, "engine.tactical unavailable");

    float x1 = (float)luaL_checknumber(L, 1);
    float z1 = (float)luaL_checknumber(L, 2);
    float x2 = (float)luaL_checknumber(L, 3);
    float z2 = (float)luaL_checknumber(L, 4);

    float width     = 0.16f;
    Color col       = (Color){ 235, 240, 250, 210 };
    bool dashed     = false;
    float dash_len  = 1.2f;
    float y_offset  = -1.0f;

    if (lua_gettop(L) >= 5 && lua_istable(L, 5)) {
        width    = ReadOptFieldFloat(L, 5, "width",       width);
        dashed   = ReadOptFieldBool(L,  5, "dashed",      dashed);
        dash_len = ReadOptFieldFloat(L, 5, "dash_length", dash_len);
        y_offset = ReadOptFieldFloat(L, 5, "y_offset",    y_offset);
        lua_getfield(L, 5, "color"); col = ReadColorValue(L, -1, col); lua_pop(L, 1);
    } else if (lua_gettop(L) >= 5 && !lua_isnil(L, 5)) {
        col = ReadColorValue(L, 5, col);
    }

    lua_pushboolean(L, SkiTacticalAddLine(ctx->tactical, x1, z1, x2, z2, width, col,
                                          dashed, dash_len, y_offset) ? 1 : 0);
    return 1;
}

// engine.tactical.arrow(x1, z1, x2, z2 [, opts]) -> bool
static int LuaTacticalArrow(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->tactical) return luaL_error(L, "engine.tactical unavailable");

    float x1 = (float)luaL_checknumber(L, 1);
    float z1 = (float)luaL_checknumber(L, 2);
    float x2 = (float)luaL_checknumber(L, 3);
    float z2 = (float)luaL_checknumber(L, 4);

    float width      = 0.28f;
    float head_width = 0.0f;
    float head_len   = 0.0f;
    Color col        = (Color){ 95, 230, 130, 220 };
    bool dashed      = false;
    float dash_len   = 1.2f;
    float y_offset   = -1.0f;

    if (lua_gettop(L) >= 5 && lua_istable(L, 5)) {
        width      = ReadOptFieldFloat(L, 5, "width",       width);
        head_width = ReadOptFieldFloat(L, 5, "head_width",  head_width);
        head_len   = ReadOptFieldFloat(L, 5, "head_length", head_len);
        dashed     = ReadOptFieldBool(L,  5, "dashed",      dashed);
        dash_len   = ReadOptFieldFloat(L, 5, "dash_length", dash_len);
        y_offset   = ReadOptFieldFloat(L, 5, "y_offset",    y_offset);
        lua_getfield(L, 5, "color"); col = ReadColorValue(L, -1, col); lua_pop(L, 1);
    } else if (lua_gettop(L) >= 5 && !lua_isnil(L, 5)) {
        col = ReadColorValue(L, 5, col);
    }

    lua_pushboolean(L, SkiTacticalAddArrow(ctx->tactical, x1, z1, x2, z2,
                                           width, head_width, head_len,
                                           col, dashed, dash_len, y_offset) ? 1 : 0);
    return 1;
}

// engine.tactical.arc(x, z, inner_radius, outer_radius, yaw_deg, sweep_deg [, opts]) -> bool
static int LuaTacticalArc(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->tactical) return luaL_error(L, "engine.tactical unavailable");

    float x        = (float)luaL_checknumber(L, 1);
    float z        = (float)luaL_checknumber(L, 2);
    float r_in     = (float)luaL_checknumber(L, 3);
    float r_out    = (float)luaL_checknumber(L, 4);
    float yaw_deg  = (float)luaL_checknumber(L, 5);
    float sweep    = (float)luaL_checknumber(L, 6);

    float thickness = 0.16f;
    Color col       = (Color){ 255, 215, 90, 210 };
    Color fill_col  = (Color){ 255, 215, 90, 55 };
    int segments    = 0;
    float y_offset  = -1.0f;

    if (lua_gettop(L) >= 7 && lua_istable(L, 7)) {
        thickness = ReadOptFieldFloat(L, 7, "thickness", thickness);
        segments  = ReadOptFieldInt(L,   7, "segments",  segments);
        y_offset  = ReadOptFieldFloat(L, 7, "y_offset",  y_offset);
        lua_getfield(L, 7, "color");      col      = ReadColorValue(L, -1, col);      lua_pop(L, 1);
        lua_getfield(L, 7, "fill_color"); fill_col = ReadColorValue(L, -1, fill_col); lua_pop(L, 1);
    } else if (lua_gettop(L) >= 7 && !lua_isnil(L, 7)) {
        col = ReadColorValue(L, 7, col);
    }

    lua_pushboolean(L, SkiTacticalAddArc(ctx->tactical, x, z, r_in, r_out,
                                         yaw_deg, sweep, thickness,
                                         col, fill_col, segments, y_offset) ? 1 : 0);
    return 1;
}

static bool ReadXZPoint(lua_State *L, int idx, float *out_x, float *out_z) {
    int abs_idx = lua_absindex(L, idx);
    if (!lua_istable(L, abs_idx)) return false;

    bool got_x = false, got_z = false;
    lua_getfield(L, abs_idx, "x");
    if (lua_isnumber(L, -1)) { *out_x = (float)lua_tonumber(L, -1); got_x = true; }
    else {
        lua_rawgeti(L, abs_idx, 1);
        if (lua_isnumber(L, -1)) { *out_x = (float)lua_tonumber(L, -1); got_x = true; }
        lua_pop(L, 1);
    }
    lua_pop(L, 1);

    lua_getfield(L, abs_idx, "z");
    if (lua_isnumber(L, -1)) { *out_z = (float)lua_tonumber(L, -1); got_z = true; }
    else {
        lua_rawgeti(L, abs_idx, 2);
        if (lua_isnumber(L, -1)) { *out_z = (float)lua_tonumber(L, -1); got_z = true; }
        lua_pop(L, 1);
    }
    lua_pop(L, 1);

    return got_x && got_z;
}

// engine.tactical.polyline(points [, opts]) -> bool
static int LuaTacticalPolyline(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->tactical) return luaL_error(L, "engine.tactical unavailable");
    luaL_checktype(L, 1, LUA_TTABLE);

    lua_Integer n = (lua_Integer)lua_rawlen(L, 1);
    if (n < 2) {
        lua_pushboolean(L, 0);
        return 1;
    }

    float width      = 0.20f;
    float head_width = 0.0f;
    float head_len   = 0.0f;
    Color col        = (Color){ 95, 230, 130, 215 };
    bool dashed      = false;
    bool arrow_end   = false;
    float dash_len   = 1.2f;
    float y_offset   = -1.0f;

    if (lua_gettop(L) >= 2 && lua_istable(L, 2)) {
        width      = ReadOptFieldFloat(L, 2, "width",       width);
        head_width = ReadOptFieldFloat(L, 2, "head_width",  head_width);
        head_len   = ReadOptFieldFloat(L, 2, "head_length", head_len);
        dashed     = ReadOptFieldBool(L,  2, "dashed",      dashed);
        arrow_end  = ReadOptFieldBool(L,  2, "arrow_end",   arrow_end);
        dash_len   = ReadOptFieldFloat(L, 2, "dash_length", dash_len);
        y_offset   = ReadOptFieldFloat(L, 2, "y_offset",    y_offset);
        lua_getfield(L, 2, "color"); col = ReadColorValue(L, -1, col); lua_pop(L, 1);
    }

    bool all_added = true;
    float px = 0.0f, pz = 0.0f;
    lua_rawgeti(L, 1, 1);
    bool prev_ok = ReadXZPoint(L, -1, &px, &pz);
    lua_pop(L, 1);
    if (!prev_ok) {
        lua_pushboolean(L, 0);
        return 1;
    }

    for (lua_Integer i = 2; i <= n; i++) {
        float nx = 0.0f, nz = 0.0f;
        lua_rawgeti(L, 1, i);
        bool cur_ok = ReadXZPoint(L, -1, &nx, &nz);
        lua_pop(L, 1);
        if (!cur_ok) { all_added = false; break; }

        bool ok = (arrow_end && i == n)
            ? SkiTacticalAddArrow(ctx->tactical, px, pz, nx, nz, width, head_width, head_len,
                                  col, dashed, dash_len, y_offset)
            : SkiTacticalAddLine(ctx->tactical, px, pz, nx, nz, width, col,
                                 dashed, dash_len, y_offset);
        if (!ok) { all_added = false; break; }
        px = nx;
        pz = nz;
    }

    lua_pushboolean(L, all_added ? 1 : 0);
    return 1;
}

// =============================================================================
// Public Registration
// =============================================================================
bool SkiLuaBindGameplay(SkiLuaVM *vm) {
    if (!vm || !vm->L) return false;

    static const luaL_Reg kPhysicsFuncs[] = {
        { "set_gravity",          LuaPhysicsSetGravity },
        { "get_gravity",          LuaPhysicsGetGravity },
        { "set_layer_collision",  LuaPhysicsSetLayerCollision },
        { "can_layers_collide",   LuaPhysicsCanLayersCollide },
        { "sync_terrain",         LuaPhysicsSyncTerrain },
        { "clear_terrain",        LuaPhysicsClearTerrain },
        { "attach",               LuaPhysicsAttach },
        { "detach",               LuaPhysicsDetach },
        { "destroy_body",         LuaPhysicsDestroyBody },
        { "is_valid",             LuaPhysicsIsValid },
        { "get_body",             LuaPhysicsGetBody },
        { "set_position",         LuaPhysicsSetPosition },
        { "get_position",         LuaPhysicsGetPosition },
        { "set_rotation",         LuaPhysicsSetRotation },
        { "set_velocity",         LuaPhysicsSetVelocity },
        { "get_velocity",         LuaPhysicsGetVelocity },
        { "set_angular_velocity", LuaPhysicsSetAngularVelocity },
        { "apply_impulse",        LuaPhysicsApplyImpulse },
        { "apply_force",          LuaPhysicsApplyForce },
        { "set_layer",            LuaPhysicsSetLayer },
        { "set_gravity_factor",   LuaPhysicsSetGravityFactor },
        { "get_events",           LuaPhysicsGetEvents },
        { "clear_events",         LuaPhysicsClearEvents },
        { "raycast",              LuaPhysicsRaycast },
        { "overlap_sphere",       LuaPhysicsOverlapSphere },
        { "stats",                LuaPhysicsStats },
        { "set_ccd",              LuaPhysicsSetCCD },
        { "get_ccd",              LuaPhysicsGetCCD },
        { NULL, NULL }
    };

    static const luaL_Reg kEnvFuncs[] = {
        { "apply_preset",      LuaEnvApplyPreset },
        { "set_sun_direction", LuaEnvSetSunDirection },
        { "set_sun_angles",    LuaEnvSetSunAngles },
        { "set_sun_orbit",     LuaEnvSetSunOrbit },
        { "set_sun_color",     LuaEnvSetSunColor },
        { "set_sky_colors",    LuaEnvSetSkyColors },
        { "set_ground_bounce", LuaEnvSetGroundBounce },
        { "set_fog",           LuaEnvSetFog },
        { "set_clouds",        LuaEnvSetClouds },
        { "set_outline",       LuaEnvSetOutline },
        { "set_style",         LuaEnvSetStyle },
        { "set_toon_ramp",     LuaEnvSetToonRamp },
        { "set_shadow_bounds", LuaEnvSetShadowBounds },
        { "clear_point_lights", LuaEnvClearPointLights },
        { "add_point_light",    LuaEnvAddPointLight },
        { NULL, NULL }
    };

    static const luaL_Reg kParticlesFuncs[] = {
        { "clear",                 LuaParticlesClear },
        { "count",                 LuaParticlesCount },
        { "set_smoke_emitter",     LuaParticlesSetSmokeEmitter },
        { "set_wind",              LuaParticlesSetWind },
        { "prewarm_leaves",        LuaParticlesPrewarmLeaves },
        { "set_speed_lines",       LuaParticlesSetSpeedLines },
        { "add_shake",             LuaParticlesAddShake },
        { "spawn_smoke",           LuaParticlesSpawnSmoke },
        { "spawn_small_explosion", LuaParticlesSpawnSmallExplosion },
        { "spawn_big_explosion",   LuaParticlesSpawnBigExplosion },
        { "spawn_muzzle_flash",    LuaParticlesSpawnMuzzleFlash },
        { "bind_sfx",              LuaParticlesBindSfx },
        { NULL, NULL }
    };

    static const luaL_Reg kUIFuncs[] = {
        { "virtual_size",     LuaUIVirtualSize },
        { "scale",            LuaUIScale },
        { "anchor_rect",      LuaUIAnchorRect },
        { "measure_text",     LuaUIMeasureText },
        { "set_default_font", LuaUISetDefaultFont },
        { "set_focus",        LuaUISetFocus },
        { "reset_focus",      LuaUIResetFocus },
        { "get_focus",        LuaUIGetFocus },
        { "dim_backdrop",     LuaUIDimBackdrop },
        { "panel",            LuaUIPanel },
        { "nine_slice",       LuaUINineSlice },
        { "image",            LuaUIImage },
        { "label",            LuaUILabel },
        { "progress_bar",     LuaUIProgressBar },
        { "button",           LuaUIButton },
        { "card",             LuaUICard },
        { "unit_card",        LuaUIUnitCard },
        { "marquee",          LuaUIMarquee },
        { "is_hovered",       LuaUIIsHovered },
        { "set_skin",         LuaUISetSkin },
        { "clear_skin",       LuaUIClearSkin },
        { "has_skin",         LuaUIHasSkin },
        { "set_cursor",       LuaUISetCursor },
        { "clear_cursor",     LuaUIClearCursor },
        { NULL, NULL }
    };

    static const luaL_Reg kTacticalFuncs[] = {
        { "clear",             LuaTacticalClear },
        { "count",             LuaTacticalCount },
        { "set_height_offset", LuaTacticalSetHeightOffset },
        { "get_height_offset", LuaTacticalGetHeightOffset },
        { "ring",              LuaTacticalRing },
        { "dot",               LuaTacticalDot },
        { "line",              LuaTacticalLine },
        { "arrow",             LuaTacticalArrow },
        { "arc",               LuaTacticalArc },
        { "polyline",          LuaTacticalPolyline },
        { NULL, NULL }
    };

    return SkiLuaRegisterModule(vm, "physics",   kPhysicsFuncs)
        && SkiLuaRegisterModule(vm, "env",       kEnvFuncs)
        && SkiLuaRegisterModule(vm, "particles", kParticlesFuncs)
        && SkiLuaRegisterModule(vm, "ui",        kUIFuncs)
        && SkiLuaRegisterModule(vm, "tactical",  kTacticalFuncs);
}