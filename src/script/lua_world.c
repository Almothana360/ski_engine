#include "script/lua_world.h"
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

static SkiAssetScope ReadAssetScope(lua_State *L, int idx, SkiAssetScope def_scope) {
    if (lua_gettop(L) < idx || lua_isnoneornil(L, idx)) return def_scope;
    if (lua_isboolean(L, idx)) {
        return lua_toboolean(L, idx) ? SKI_ASSET_SCOPE_PERSISTENT : SKI_ASSET_SCOPE_SCENE;
    }
    if (lua_isstring(L, idx)) {
        const char *s = lua_tostring(L, idx);
        if (StrEqNoCase(s, "persistent")) return SKI_ASSET_SCOPE_PERSISTENT;
        if (StrEqNoCase(s, "scene"))      return SKI_ASSET_SCOPE_SCENE;
    }
    return def_scope;
}

// Reads { x, y, z } or { x=..., y=..., z=... } (and optionally a uniform scalar)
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
    if (lua_isnumber(L, -1)) {
        out.x = (float)lua_tonumber(L, -1);
    } else {
        lua_rawgeti(L, abs_idx, 1);
        if (lua_isnumber(L, -1)) out.x = (float)lua_tonumber(L, -1);
        lua_pop(L, 1);
    }
    lua_pop(L, 1);

    lua_getfield(L, abs_idx, "y");
    if (lua_isnumber(L, -1)) {
        out.y = (float)lua_tonumber(L, -1);
    } else {
        lua_rawgeti(L, abs_idx, 2);
        if (lua_isnumber(L, -1)) out.y = (float)lua_tonumber(L, -1);
        lua_pop(L, 1);
    }
    lua_pop(L, 1);

    lua_getfield(L, abs_idx, "z");
    if (lua_isnumber(L, -1)) {
        out.z = (float)lua_tonumber(L, -1);
    } else {
        lua_rawgeti(L, abs_idx, 3);
        if (lua_isnumber(L, -1)) out.z = (float)lua_tonumber(L, -1);
        lua_pop(L, 1);
    }
    lua_pop(L, 1);

    return out;
}

// Reads { r, g, b [, a] }, { r=..., g=..., b=... [, a=...] }, or a named color string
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
    else { lua_rawgeti(L, abs_idx, 1); if (lua_isnumber(L, -1)) out.x = (float)lua_tonumber(L, -1); lua_pop(L, 1); }
    lua_pop(L, 1);

    lua_getfield(L, abs_idx, "g");
    if (lua_isnumber(L, -1)) out.y = (float)lua_tonumber(L, -1);
    else { lua_rawgeti(L, abs_idx, 2); if (lua_isnumber(L, -1)) out.y = (float)lua_tonumber(L, -1); lua_pop(L, 1); }
    lua_pop(L, 1);

    lua_getfield(L, abs_idx, "b");
    if (lua_isnumber(L, -1)) out.z = (float)lua_tonumber(L, -1);
    else { lua_rawgeti(L, abs_idx, 3); if (lua_isnumber(L, -1)) out.z = (float)lua_tonumber(L, -1); lua_pop(L, 1); }
    lua_pop(L, 1);

    if (out.x > 1.0f || out.y > 1.0f || out.z > 1.0f) {
        out.x /= 255.0f; out.y /= 255.0f; out.z /= 255.0f;
    }
    return out;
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

static int ReadOptFieldInt(lua_State *L, int tbl_idx, const char *field, int def_val) {
    int out = def_val;
    lua_getfield(L, tbl_idx, field);
    if (lua_isnumber(L, -1)) out = (int)lua_tointeger(L, -1);
    lua_pop(L, 1);
    return out;
}

// =============================================================================
// 1. engine.assets.*
// =============================================================================
static SkiModelLoadOpts ReadModelLoadOpts(lua_State *L, int idx) {
    SkiModelLoadOpts opts = {
        .scope           = SKI_ASSET_SCOPE_SCENE,
        .build_outline   = true,
        .load_animations = false
    };
    if (lua_gettop(L) < idx || !lua_istable(L, idx)) return opts;

    lua_getfield(L, idx, "scope");
    opts.scope = ReadAssetScope(L, -1, opts.scope);
    lua_pop(L, 1);

    lua_getfield(L, idx, "persistent");
    if (lua_isboolean(L, -1) && lua_toboolean(L, -1)) {
        opts.scope = SKI_ASSET_SCOPE_PERSISTENT;
    }
    lua_pop(L, 1);

    opts.build_outline   = ReadOptFieldBool(L, idx, "build_outline",   opts.build_outline);
    opts.load_animations = ReadOptFieldBool(L, idx, "load_animations", opts.load_animations);
    return opts;
}

static bool ParsePrimitiveShape(const char *name, SkiPrimitiveShape *out_shape) {
    if (!name || !out_shape) return false;
    if (StrEqNoCase(name, "cube") || StrEqNoCase(name, "box")) { *out_shape = SKI_PRIM_CUBE;     return true; }
    if (StrEqNoCase(name, "sphere"))                           { *out_shape = SKI_PRIM_SPHERE;   return true; }
    if (StrEqNoCase(name, "cylinder"))                         { *out_shape = SKI_PRIM_CYLINDER; return true; }
    if (StrEqNoCase(name, "cone"))                             { *out_shape = SKI_PRIM_CONE;     return true; }
    if (StrEqNoCase(name, "torus"))                            { *out_shape = SKI_PRIM_TORUS;    return true; }
    if (StrEqNoCase(name, "knot"))                             { *out_shape = SKI_PRIM_KNOT;     return true; }
    if (StrEqNoCase(name, "plane"))                            { *out_shape = SKI_PRIM_PLANE;    return true; }
    return false;
}

// engine.assets.load_model(rel_path [, opts]) -> asset_id | nil
static int LuaAssetsLoadModel(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->assets) return luaL_error(L, "engine.assets unavailable");

    const char *rel_path = luaL_checkstring(L, 1);
    SkiModelLoadOpts opts = ReadModelLoadOpts(L, 2);
    SkiAssetId id = SkiAssetsLoadModel(ctx->assets, rel_path, opts);
    if (!SKI_HANDLE_VALID(id)) lua_pushnil(L);
    else lua_pushinteger(L, (lua_Integer)id.raw);
    return 1;
}

// engine.assets.load_primitive(shape_name [, desc_tbl [, opts_tbl]]) -> asset_id | nil
static int LuaAssetsLoadPrimitive(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->assets) return luaL_error(L, "engine.assets unavailable");

    const char *shape_name = luaL_checkstring(L, 1);
    SkiPrimitiveShape shape = SKI_PRIM_CUBE;
    if (!ParsePrimitiveShape(shape_name, &shape)) {
        return luaL_argerror(L, 1, "unknown primitive shape (cube, sphere, cylinder, cone, torus, knot, plane)");
    }

    SkiPrimitiveDesc desc = { 0 };
    desc.shape = shape;
    switch (shape) {
        case SKI_PRIM_CUBE:     desc.a = 1.0f; desc.b = 1.0f; desc.c = 1.0f; break;
        case SKI_PRIM_SPHERE:   desc.a = 0.5f; desc.seg_a = 16; desc.seg_b = 16; break;
        case SKI_PRIM_CYLINDER: desc.a = 0.5f; desc.b = 1.5f; desc.seg_a = 16; break;
        case SKI_PRIM_CONE:     desc.a = 0.5f; desc.b = 1.5f; desc.seg_a = 16; break;
        case SKI_PRIM_TORUS:    desc.a = 0.35f; desc.b = 1.0f; desc.seg_a = 16; desc.seg_b = 24; break;
        case SKI_PRIM_KNOT:     desc.a = 0.35f; desc.b = 1.0f; desc.seg_a = 16; desc.seg_b = 64; break;
        case SKI_PRIM_PLANE:    desc.a = 4.0f; desc.b = 4.0f; desc.seg_a = 1; desc.seg_b = 1; break;
    }

    if (lua_gettop(L) >= 2 && lua_istable(L, 2)) {
        // Support both generic (a, b, c, seg_a, seg_b) and intuitive shape-specific keys
        desc.a     = ReadOptFieldFloat(L, 2, "a",      desc.a);
        desc.b     = ReadOptFieldFloat(L, 2, "b",      desc.b);
        desc.c     = ReadOptFieldFloat(L, 2, "c",      desc.c);
        desc.seg_a = ReadOptFieldInt(L,   2, "seg_a",  desc.seg_a);
        desc.seg_b = ReadOptFieldInt(L,   2, "seg_b",  desc.seg_b);

        desc.a     = ReadOptFieldFloat(L, 2, "width",  desc.a);
        desc.a     = ReadOptFieldFloat(L, 2, "radius", desc.a);
        desc.b     = ReadOptFieldFloat(L, 2, "height", desc.b);
        desc.b     = ReadOptFieldFloat(L, 2, "size",   desc.b);
        if (shape == SKI_PRIM_PLANE) {
            desc.b = ReadOptFieldFloat(L, 2, "length", desc.b);
            desc.b = ReadOptFieldFloat(L, 2, "depth",  desc.b);
            desc.seg_a = ReadOptFieldInt(L, 2, "res_x", desc.seg_a);
            desc.seg_b = ReadOptFieldInt(L, 2, "res_z", desc.seg_b);
        } else {
            desc.c = ReadOptFieldFloat(L, 2, "length", desc.c);
            desc.c = ReadOptFieldFloat(L, 2, "depth",  desc.c);
        }
        desc.seg_a = ReadOptFieldInt(L, 2, "rings",   desc.seg_a);
        desc.seg_a = ReadOptFieldInt(L, 2, "rad_seg", desc.seg_a);
        if (shape == SKI_PRIM_CYLINDER || shape == SKI_PRIM_CONE) {
            desc.seg_a = ReadOptFieldInt(L, 2, "slices", desc.seg_a);
        } else {
            desc.seg_b = ReadOptFieldInt(L, 2, "slices", desc.seg_b);
        }
        desc.seg_b = ReadOptFieldInt(L, 2, "sides",   desc.seg_b);
    }

    // Allow opts either as 3rd table or inline on the 2nd table
    SkiModelLoadOpts opts = (lua_gettop(L) >= 3 && lua_istable(L, 3))
        ? ReadModelLoadOpts(L, 3)
        : ReadModelLoadOpts(L, 2);

    SkiAssetId id = SkiAssetsLoadPrimitive(ctx->assets, desc, opts);
    if (!SKI_HANDLE_VALID(id)) lua_pushnil(L);
    else lua_pushinteger(L, (lua_Integer)id.raw);
    return 1;
}

// engine.assets.load_texture(rel_path [, opts_or_scope [, bilinear]]) -> asset_id | nil
static int LuaAssetsLoadTexture(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->assets) return luaL_error(L, "engine.assets unavailable");

    const char *rel_path = luaL_checkstring(L, 1);
    SkiAssetScope scope = SKI_ASSET_SCOPE_SCENE;
    bool bilinear = true;

    if (lua_gettop(L) >= 2 && lua_istable(L, 2)) {
        lua_getfield(L, 2, "scope");
        scope = ReadAssetScope(L, -1, scope);
        lua_pop(L, 1);
        if (ReadOptFieldBool(L, 2, "persistent", false)) scope = SKI_ASSET_SCOPE_PERSISTENT;
        bilinear = ReadOptFieldBool(L, 2, "bilinear", bilinear);
    } else {
        scope = ReadAssetScope(L, 2, scope);
        if (lua_gettop(L) >= 3 && !lua_isnil(L, 3)) {
            bilinear = (lua_toboolean(L, 3) != 0);
        }
    }

    SkiAssetId id = SkiAssetsLoadTexture(ctx->assets, rel_path, scope, bilinear);
    if (!SKI_HANDLE_VALID(id)) lua_pushnil(L);
    else lua_pushinteger(L, (lua_Integer)id.raw);
    return 1;
}

static uint32_t ParseCharsetFlags(lua_State *L, int idx) {
    if (lua_isnoneornil(L, idx)) return SKI_CHARSET_ASCII;
    if (lua_isinteger(L, idx))   return (uint32_t)lua_tointeger(L, idx);

    uint32_t flags = SKI_CHARSET_ASCII;
    if (lua_isstring(L, idx)) {
        const char *s = lua_tostring(L, idx);
        if (StrEqNoCase(s, "latin_ext") || StrEqNoCase(s, "latin")) flags |= SKI_CHARSET_LATIN_EXT;
        else if (StrEqNoCase(s, "arabic"))                          flags |= SKI_CHARSET_ARABIC;
        else if (StrEqNoCase(s, "all"))                             flags |= SKI_CHARSET_LATIN_EXT | SKI_CHARSET_ARABIC;
        return flags;
    }

    if (lua_istable(L, idx)) {
        int abs_idx = lua_absindex(L, idx);
        lua_Integer len = (lua_Integer)lua_rawlen(L, abs_idx);
        for (lua_Integer i = 1; i <= len; i++) {
            lua_rawgeti(L, abs_idx, i);
            if (lua_isstring(L, -1)) {
                const char *s = lua_tostring(L, -1);
                if (StrEqNoCase(s, "latin_ext") || StrEqNoCase(s, "latin")) flags |= SKI_CHARSET_LATIN_EXT;
                else if (StrEqNoCase(s, "arabic"))                          flags |= SKI_CHARSET_ARABIC;
            }
            lua_pop(L, 1);
        }
    }
    return flags;
}

// engine.assets.load_font(rel_path [, font_size [, opts_tbl]]) -> asset_id | nil
static int LuaAssetsLoadFont(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->assets) return luaL_error(L, "engine.assets unavailable");

    const char *rel_path = luaL_checkstring(L, 1);
    int font_size = (int)luaL_optinteger(L, 2, 32);
    uint32_t charset = SKI_CHARSET_ASCII;
    SkiAssetScope scope = SKI_ASSET_SCOPE_SCENE;

    if (lua_gettop(L) >= 3 && lua_istable(L, 3)) {
        lua_getfield(L, 3, "charset");
        charset = ParseCharsetFlags(L, -1);
        lua_pop(L, 1);

        lua_getfield(L, 3, "scope");
        scope = ReadAssetScope(L, -1, scope);
        lua_pop(L, 1);

        if (ReadOptFieldBool(L, 3, "persistent", false)) scope = SKI_ASSET_SCOPE_PERSISTENT;
    }

    SkiAssetId id = SkiAssetsLoadFont(ctx->assets, rel_path, font_size, charset, scope);
    if (!SKI_HANDLE_VALID(id)) lua_pushnil(L);
    else lua_pushinteger(L, (lua_Integer)id.raw);
    return 1;
}

static int LuaAssetsSetModelTexture(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->assets) return luaL_error(L, "engine.assets unavailable");
    SkiAssetId model_id = ReadAssetId(L, 1);
    SkiAssetId tex_id   = ReadAssetId(L, 2);
    lua_pushboolean(L, SkiAssetsSetModelDiffuseTexture(ctx->assets, model_id, tex_id) ? 1 : 0);
    return 1;
}

static int LuaAssetsIsValid(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    SkiAssetId id = ReadAssetId(L, 1);
    lua_pushboolean(L, (ctx && ctx->assets && SkiAssetsIsValid(ctx->assets, id)) ? 1 : 0);
    return 1;
}

static int LuaAssetsGetType(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    SkiAssetId id = ReadAssetId(L, 1);
    SkiAssetType t = (ctx && ctx->assets) ? SkiAssetsGetType(ctx->assets, id) : SKI_ASSET_NONE;
    switch (t) {
        case SKI_ASSET_MODEL:   lua_pushstring(L, "model");   break;
        case SKI_ASSET_TEXTURE: lua_pushstring(L, "texture"); break;
        case SKI_ASSET_FONT:    lua_pushstring(L, "font");    break;
        default:                lua_pushstring(L, "none");    break;
    }
    return 1;
}

static int LuaAssetsUnload(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->assets) return luaL_error(L, "engine.assets unavailable");
    SkiAssetId id = ReadAssetId(L, 1);
    lua_pushboolean(L, SkiAssetsUnload(ctx->assets, id) ? 1 : 0);
    return 1;
}

static int LuaAssetsUnloadScope(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->assets) return luaL_error(L, "engine.assets unavailable");
    SkiAssetScope scope = ReadAssetScope(L, 1, SKI_ASSET_SCOPE_SCENE);
    SkiAssetsUnloadScope(ctx->assets, scope);
    return 0;
}

static int LuaAssetsModelAnimCount(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    SkiAssetId id = ReadAssetId(L, 1);
    const SkiModelAsset *m = (ctx && ctx->assets) ? SkiAssetsGetModelConst(ctx->assets, id) : NULL;
    lua_pushinteger(L, m ? m->anim_count : 0);
    return 1;
}

static int LuaAssetsTextureSize(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    SkiAssetId id = ReadAssetId(L, 1);
    Texture2D *t = (ctx && ctx->assets) ? SkiAssetsGetTexture(ctx->assets, id) : NULL;
    lua_pushinteger(L, t ? t->width : 0);
    lua_pushinteger(L, t ? t->height : 0);
    return 2;
}

static int LuaAssetsCounts(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    lua_newtable(L);
    lua_pushinteger(L, (ctx && ctx->assets) ? ctx->assets->active_count  : 0); lua_setfield(L, -2, "total");
    lua_pushinteger(L, (ctx && ctx->assets) ? ctx->assets->model_count   : 0); lua_setfield(L, -2, "models");
    lua_pushinteger(L, (ctx && ctx->assets) ? ctx->assets->texture_count : 0); lua_setfield(L, -2, "textures");
    lua_pushinteger(L, (ctx && ctx->assets) ? ctx->assets->font_count    : 0); lua_setfield(L, -2, "fonts");
    return 1;
}

// =============================================================================
// 2. engine.entity.*
// =============================================================================
// engine.entity.spawn([desc_table]) -> entity_id | nil
static int LuaEntitySpawn(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->entities) return luaL_error(L, "engine.entity unavailable");

    SkiEntitySpawnDesc desc = SkiEntityDefaultSpawnDesc(SKI_INVALID_ASSET);

    if (lua_gettop(L) >= 1 && lua_istable(L, 1)) {
        lua_getfield(L, 1, "model");
        if (!lua_isnil(L, -1)) desc.model_id = ReadAssetId(L, -1);
        lua_pop(L, 1);

        lua_getfield(L, 1, "position");
        desc.position = ReadVec3Value(L, -1, desc.position, false);
        lua_pop(L, 1);

        lua_getfield(L, 1, "rotation");
        desc.rotation = ReadVec3Value(L, -1, desc.rotation, false);
        lua_pop(L, 1);

        lua_getfield(L, 1, "scale");
        desc.scale = ReadVec3Value(L, -1, desc.scale, true);
        lua_pop(L, 1);

        lua_getfield(L, 1, "tint");
        desc.tint = ReadColorValue(L, -1, desc.tint);
        lua_pop(L, 1);

        desc.spec_strength  = ReadOptFieldFloat(L, 1, "spec_strength",  desc.spec_strength);
        desc.spec_shininess = ReadOptFieldFloat(L, 1, "spec_shininess", desc.spec_shininess);
        desc.rim_strength   = ReadOptFieldFloat(L, 1, "rim_strength",   desc.rim_strength);

        lua_getfield(L, 1, "tag");
        if (lua_isinteger(L, -1)) desc.tag = (uint32_t)lua_tointeger(L, -1);
        lua_pop(L, 1);

        lua_getfield(L, 1, "flags");
        if (lua_isinteger(L, -1)) desc.flags = (uint32_t)lua_tointeger(L, -1);
        lua_pop(L, 1);

        // Ergonomic boolean flag overrides
        if (!ReadOptFieldBool(L, 1, "visible", true))       desc.flags &= ~SKI_ENTITY_VISIBLE;
        if (!ReadOptFieldBool(L, 1, "cast_shadow", true))   desc.flags &= ~SKI_ENTITY_CAST_SHADOW;
        if (!ReadOptFieldBool(L, 1, "outline", true))       desc.flags &= ~SKI_ENTITY_OUTLINE;
        if (ReadOptFieldBool(L,  1, "persistent", false))   desc.flags |=  SKI_ENTITY_PERSISTENT;
    } else if (lua_gettop(L) >= 1 && lua_isinteger(L, 1)) {
        desc.model_id = ReadAssetId(L, 1);
    }

    SkiEntityId id = SkiEntitiesSpawn(ctx->entities, desc);
    if (SKI_HANDLE_VALID(id) && lua_gettop(L) >= 1 && lua_istable(L, 1)) {
        float emis = ReadOptFieldFloat(L, 1, "emissive", 0.0f);
        if (emis > 0.0f) SkiEntitiesSetEmissive(ctx->entities, id, emis);
        float sway = ReadOptFieldFloat(L, 1, "wind_sway", 0.0f);
        if (sway > 0.0f) SkiEntitiesSetWindSway(ctx->entities, id, sway);
    }
    if (!SKI_HANDLE_VALID(id)) lua_pushnil(L);
    else lua_pushinteger(L, (lua_Integer)id.raw);
    return 1;
}

static int LuaEntityDestroy(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->entities) return luaL_error(L, "engine.entity unavailable");
    SkiEntityId id = ReadEntityId(L, 1);
    lua_pushboolean(L, SkiEntitiesDestroy(ctx->entities, id) ? 1 : 0);
    return 1;
}

static int LuaEntityIsValid(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    SkiEntityId id = ReadEntityId(L, 1);
    lua_pushboolean(L, (ctx && ctx->entities && SkiEntitiesIsValid(ctx->entities, id)) ? 1 : 0);
    return 1;
}

static int LuaEntityCount(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    lua_pushinteger(L, (ctx && ctx->entities) ? ctx->entities->active_count : 0);
    return 1;
}

static int LuaEntitySetPosition(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->entities) return luaL_error(L, "engine.entity unavailable");
    SkiEntityId id = ReadEntityId(L, 1);
    Vector3 pos = {
        (float)luaL_checknumber(L, 2),
        (float)luaL_checknumber(L, 3),
        (float)luaL_checknumber(L, 4)
    };
    lua_pushboolean(L, SkiEntitiesSetPosition(ctx->entities, id, pos) ? 1 : 0);
    return 1;
}

static int LuaEntityGetPosition(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    SkiEntityId id = ReadEntityId(L, 1);
    const SkiEntity *e = (ctx && ctx->entities) ? SkiEntitiesGetConst(ctx->entities, id) : NULL;
    if (!e) { lua_pushnil(L); return 1; }
    lua_pushnumber(L, (lua_Number)e->position.x);
    lua_pushnumber(L, (lua_Number)e->position.y);
    lua_pushnumber(L, (lua_Number)e->position.z);
    return 3;
}

static int LuaEntitySetRotation(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->entities) return luaL_error(L, "engine.entity unavailable");
    SkiEntityId id = ReadEntityId(L, 1);
    Vector3 rot = {
        (float)luaL_checknumber(L, 2),
        (float)luaL_checknumber(L, 3),
        (float)luaL_checknumber(L, 4)
    };
    lua_pushboolean(L, SkiEntitiesSetRotation(ctx->entities, id, rot) ? 1 : 0);
    return 1;
}

static int LuaEntityGetRotation(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    SkiEntityId id = ReadEntityId(L, 1);
    const SkiEntity *e = (ctx && ctx->entities) ? SkiEntitiesGetConst(ctx->entities, id) : NULL;
    if (!e) { lua_pushnil(L); return 1; }
    lua_pushnumber(L, (lua_Number)e->rotation.x);
    lua_pushnumber(L, (lua_Number)e->rotation.y);
    lua_pushnumber(L, (lua_Number)e->rotation.z);
    return 3;
}

// engine.entity.set_scale(id, sx [, sy, sz])
static int LuaEntitySetScale(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->entities) return luaL_error(L, "engine.entity unavailable");
    SkiEntityId id = ReadEntityId(L, 1);
    float sx = (float)luaL_checknumber(L, 2);
    float sy = (lua_gettop(L) >= 3) ? (float)luaL_checknumber(L, 3) : sx;
    float sz = (lua_gettop(L) >= 4) ? (float)luaL_checknumber(L, 4) : sx;
    lua_pushboolean(L, SkiEntitiesSetScale(ctx->entities, id, (Vector3){ sx, sy, sz }) ? 1 : 0);
    return 1;
}

static int LuaEntityGetScale(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    SkiEntityId id = ReadEntityId(L, 1);
    const SkiEntity *e = (ctx && ctx->entities) ? SkiEntitiesGetConst(ctx->entities, id) : NULL;
    if (!e) { lua_pushnil(L); return 1; }
    lua_pushnumber(L, (lua_Number)e->scale.x);
    lua_pushnumber(L, (lua_Number)e->scale.y);
    lua_pushnumber(L, (lua_Number)e->scale.z);
    return 3;
}

// engine.entity.set_tint(id, r, g, b [, a]) or engine.entity.set_tint(id, color_tbl_or_name)
static int LuaEntitySetTint(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->entities) return luaL_error(L, "engine.entity unavailable");
    SkiEntityId id = ReadEntityId(L, 1);

    Color c = WHITE;
    if (lua_isnumber(L, 2)) {
        c.r = ClampByte(luaL_checknumber(L, 2));
        c.g = ClampByte(luaL_checknumber(L, 3));
        c.b = ClampByte(luaL_checknumber(L, 4));
        c.a = ClampByte(luaL_optnumber(L, 5, 255.0));
    } else {
        c = ReadColorValue(L, 2, WHITE);
    }

    lua_pushboolean(L, SkiEntitiesSetTint(ctx->entities, id, c) ? 1 : 0);
    return 1;
}

static int LuaEntityGetTint(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    SkiEntityId id = ReadEntityId(L, 1);
    const SkiEntity *e = (ctx && ctx->entities) ? SkiEntitiesGetConst(ctx->entities, id) : NULL;
    if (!e) { lua_pushnil(L); return 1; }
    lua_pushinteger(L, e->tint.r);
    lua_pushinteger(L, e->tint.g);
    lua_pushinteger(L, e->tint.b);
    lua_pushinteger(L, e->tint.a);
    return 4;
}

static int LuaEntitySetMaterialFinish(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->entities) return luaL_error(L, "engine.entity unavailable");
    SkiEntityId id = ReadEntityId(L, 1);
    float spec = (float)luaL_checknumber(L, 2);
    float shin = (float)luaL_checknumber(L, 3);
    float rim  = (float)luaL_checknumber(L, 4);
    lua_pushboolean(L, SkiEntitiesSetMaterialFinish(ctx->entities, id, spec, shin, rim) ? 1 : 0);
    return 1;
}

// engine.entity.set_emissive(id, strength) -> bool
static int LuaEntitySetEmissive(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->entities) return luaL_error(L, "engine.entity unavailable");
    SkiEntityId id = ReadEntityId(L, 1);
    float strength = (float)luaL_checknumber(L, 2);
    lua_pushboolean(L, SkiEntitiesSetEmissive(ctx->entities, id, strength) ? 1 : 0);
    return 1;
}

// engine.entity.set_hit_flash(id, amount [, color]) -> bool
static int LuaEntitySetHitFlash(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->entities) return luaL_error(L, "engine.entity unavailable");
    SkiEntityId id = ReadEntityId(L, 1);
    float amount   = (float)luaL_checknumber(L, 2);
    Vector3 col    = { 1.0f, 1.0f, 1.0f };
    if (lua_gettop(L) >= 5 && lua_isnumber(L, 3)) {
        col = (Vector3){
            (float)luaL_checknumber(L, 3),
            (float)luaL_checknumber(L, 4),
            (float)luaL_checknumber(L, 5)
        };
        if (col.x > 1.0f || col.y > 1.0f || col.z > 1.0f) {
            col.x /= 255.0f; col.y /= 255.0f; col.z /= 255.0f;
        }
    } else if (lua_gettop(L) >= 3 && !lua_isnil(L, 3)) {
        col = ReadRgb01Value(L, 3, col);
    }
    lua_pushboolean(L, SkiEntitiesSetHitFlash(ctx->entities, id, amount, col) ? 1 : 0);
    return 1;
}

// engine.entity.set_outline_max_dist(max_dist)
static int LuaEntitySetOutlineMaxDist(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->entities) return luaL_error(L, "engine.entity unavailable");
    SkiEntitiesSetOutlineMaxDist(ctx->entities, (float)luaL_checknumber(L, 1));
    return 0;
}

// engine.entity.set_wind_sway(id, amount) -> bool
static int LuaEntitySetWindSway(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->entities) return luaL_error(L, "engine.entity unavailable");
    SkiEntityId id = ReadEntityId(L, 1);
    float amount   = (float)luaL_checknumber(L, 2);
    lua_pushboolean(L, SkiEntitiesSetWindSway(ctx->entities, id, amount) ? 1 : 0);
    return 1;
}

static int LuaEntitySetVisible(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->entities) return luaL_error(L, "engine.entity unavailable");
    SkiEntityId id = ReadEntityId(L, 1);
    SkiEntity *e = SkiEntitiesGet(ctx->entities, id);
    if (!e) { lua_pushboolean(L, 0); return 1; }

    if (lua_toboolean(L, 2)) e->flags |=  SKI_ENTITY_VISIBLE;
    else                     e->flags &= ~SKI_ENTITY_VISIBLE;
    lua_pushboolean(L, 1);
    return 1;
}

static int LuaEntitySetPersistent(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->entities) return luaL_error(L, "engine.entity unavailable");
    SkiEntityId id = ReadEntityId(L, 1);
    SkiEntity *e = SkiEntitiesGet(ctx->entities, id);
    if (!e) { lua_pushboolean(L, 0); return 1; }

    if (lua_toboolean(L, 2)) e->flags |=  SKI_ENTITY_PERSISTENT;
    else                     e->flags &= ~SKI_ENTITY_PERSISTENT;
    lua_pushboolean(L, 1);
    return 1;
}

static int LuaEntitySetFlags(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->entities) return luaL_error(L, "engine.entity unavailable");
    SkiEntityId id = ReadEntityId(L, 1);
    uint32_t flags = (uint32_t)luaL_checkinteger(L, 2);
    lua_pushboolean(L, SkiEntitiesSetFlags(ctx->entities, id, flags) ? 1 : 0);
    return 1;
}

static int LuaEntityGetFlags(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    SkiEntityId id = ReadEntityId(L, 1);
    const SkiEntity *e = (ctx && ctx->entities) ? SkiEntitiesGetConst(ctx->entities, id) : NULL;
    lua_pushinteger(L, e ? (lua_Integer)e->flags : 0);
    return 1;
}

static int LuaEntitySetTag(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->entities) return luaL_error(L, "engine.entity unavailable");
    SkiEntityId id = ReadEntityId(L, 1);
    SkiEntity *e = SkiEntitiesGet(ctx->entities, id);
    if (!e) { lua_pushboolean(L, 0); return 1; }
    e->tag = (uint32_t)luaL_checkinteger(L, 2);
    lua_pushboolean(L, 1);
    return 1;
}

static int LuaEntityGetTag(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    SkiEntityId id = ReadEntityId(L, 1);
    const SkiEntity *e = (ctx && ctx->entities) ? SkiEntitiesGetConst(ctx->entities, id) : NULL;
    lua_pushinteger(L, e ? (lua_Integer)e->tag : 0);
    return 1;
}

static int LuaEntitySetModel(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->entities) return luaL_error(L, "engine.entity unavailable");
    SkiEntityId id = ReadEntityId(L, 1);
    SkiEntity *e = SkiEntitiesGet(ctx->entities, id);
    if (!e) { lua_pushboolean(L, 0); return 1; }
    e->model_id = ReadAssetId(L, 2);
    lua_pushboolean(L, 1);
    return 1;
}

static int LuaEntityGetModel(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    SkiEntityId id = ReadEntityId(L, 1);
    const SkiEntity *e = (ctx && ctx->entities) ? SkiEntitiesGetConst(ctx->entities, id) : NULL;
    if (!e || !SKI_HANDLE_VALID(e->model_id)) lua_pushnil(L);
    else lua_pushinteger(L, (lua_Integer)e->model_id.raw);
    return 1;
}

// engine.entity.play_anim(id, anim_index [, loop [, fps [, start_frame]]]) -> bool
static int LuaEntityPlayAnim(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->entities) return luaL_error(L, "engine.entity unavailable");
    SkiEntityId id = ReadEntityId(L, 1);
    int anim_idx   = (int)luaL_checkinteger(L, 2);
    bool loop      = (lua_gettop(L) >= 3 && !lua_isnil(L, 3)) ? (lua_toboolean(L, 3) != 0) : true;
    float fps      = (float)luaL_optnumber(L, 4, 30.0);
    if (lua_gettop(L) >= 5 && !lua_isnil(L, 5)) {
        float start_frame = (float)luaL_checknumber(L, 5);
        lua_pushboolean(L, SkiEntitiesPlayAnimationEx(ctx->entities, id, anim_idx, loop, fps, start_frame) ? 1 : 0);
    } else {
        lua_pushboolean(L, SkiEntitiesPlayAnimation(ctx->entities, id, anim_idx, loop, fps) ? 1 : 0);
    }
    return 1;
}

static int LuaEntityStopAnim(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->entities) return luaL_error(L, "engine.entity unavailable");
    SkiEntityId id = ReadEntityId(L, 1);
    lua_pushboolean(L, SkiEntitiesStopAnimation(ctx->entities, id) ? 1 : 0);
    return 1;
}

// engine.entity.get_bounds(id) -> min_x, min_y, min_z, max_x, max_y, max_z
static int LuaEntityGetBounds(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    SkiEntityId id = ReadEntityId(L, 1);
    if (!ctx || !ctx->entities || !SkiEntitiesIsValid(ctx->entities, id)) {
        lua_pushnil(L);
        return 1;
    }
    BoundingBox bb = SkiEntitiesGetWorldBounds(ctx->entities, ctx->assets, id);
    lua_pushnumber(L, (lua_Number)bb.min.x);
    lua_pushnumber(L, (lua_Number)bb.min.y);
    lua_pushnumber(L, (lua_Number)bb.min.z);
    lua_pushnumber(L, (lua_Number)bb.max.x);
    lua_pushnumber(L, (lua_Number)bb.max.y);
    lua_pushnumber(L, (lua_Number)bb.max.z);
    return 6;
}

// engine.entity.find_by_tag(tag) -> { id1, id2, ... }
static int LuaEntityFindByTag(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    uint32_t tag = (uint32_t)luaL_checkinteger(L, 1);
    lua_newtable(L);
    if (!ctx || !ctx->entities || !ctx->entities->slots) return 1;

    lua_Integer out_i = 1;
    for (int i = 0; i <= ctx->entities->highest_used_slot; i++) {
        const SkiEntity *e = &ctx->entities->slots[i];
        if (e->occupied && !e->pending_destroy && e->tag == tag) {
            uint32_t raw = SkiHandlePack((uint16_t)i, e->generation);
            lua_pushinteger(L, (lua_Integer)raw);
            lua_rawseti(L, -2, out_i++);
        }
    }
    return 1;
}

// =============================================================================
// 3. engine.terrain.*
// =============================================================================
// engine.terrain.create_flat(size_x, size_z [, base_y [, tint [, sync_physics]]]) -> bool
static int LuaTerrainCreateFlat(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->terrain) return luaL_error(L, "engine.terrain unavailable");

    float sx   = (float)luaL_checknumber(L, 1);
    float sz   = (float)luaL_checknumber(L, 2);
    float by   = (float)luaL_optnumber(L, 3, 0.0);
    Color tint = (lua_gettop(L) >= 4) ? ReadColorValue(L, 4, GREEN) : GREEN;
    bool sync  = (lua_gettop(L) >= 5 && !lua_isnil(L, 5)) ? (lua_toboolean(L, 5) != 0) : true;

    bool ok = SkiTerrainCreateFlat(ctx->terrain, sx, sz, by, tint);
    if (ok && sync && ctx->physics) {
        ok = SkiPhysicsSyncTerrain(ctx->physics, ctx->terrain);
    }
    lua_pushboolean(L, ok ? 1 : 0);
    return 1;
}

// engine.terrain.load_heightmap(rel_path, size_x, max_y, size_z [, base_y [, tint [, sync_physics]]]) -> bool
static int LuaTerrainLoadHeightmap(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->terrain) return luaL_error(L, "engine.terrain unavailable");

    const char *path = luaL_checkstring(L, 1);
    float sx   = (float)luaL_checknumber(L, 2);
    float my   = (float)luaL_checknumber(L, 3);
    float sz   = (float)luaL_checknumber(L, 4);
    float by   = (float)luaL_optnumber(L, 5, 0.0);
    Color tint = (lua_gettop(L) >= 6) ? ReadColorValue(L, 6, GREEN) : GREEN;
    bool sync  = (lua_gettop(L) >= 7 && !lua_isnil(L, 7)) ? (lua_toboolean(L, 7) != 0) : true;

    bool ok = SkiTerrainLoadHeightmap(ctx->terrain, path, sx, my, sz, by, tint);
    if (ok && sync && ctx->physics) {
        ok = SkiPhysicsSyncTerrain(ctx->physics, ctx->terrain);
    }
    lua_pushboolean(L, ok ? 1 : 0);
    return 1;
}

// engine.terrain.create_hills(grid_res, size_x, max_y, size_z [, base_y [, tint [, sync_physics]]]) -> bool
static int LuaTerrainCreateHills(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->terrain) return luaL_error(L, "engine.terrain unavailable");

    int res    = (int)luaL_checkinteger(L, 1);
    float sx   = (float)luaL_checknumber(L, 2);
    float my   = (float)luaL_checknumber(L, 3);
    float sz   = (float)luaL_checknumber(L, 4);
    float by   = (float)luaL_optnumber(L, 5, 0.0);
    Color tint = (lua_gettop(L) >= 6) ? ReadColorValue(L, 6, GREEN) : GREEN;
    bool sync  = (lua_gettop(L) >= 7 && !lua_isnil(L, 7)) ? (lua_toboolean(L, 7) != 0) : true;

    bool ok = SkiTerrainCreateProceduralHills(ctx->terrain, res, sx, my, sz, by, tint);
    if (ok && sync && ctx->physics) {
        ok = SkiPhysicsSyncTerrain(ctx->physics, ctx->terrain);
    }
    lua_pushboolean(L, ok ? 1 : 0);
    return 1;
}

static int LuaTerrainSetTexture(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->terrain || !ctx->assets) return luaL_error(L, "engine.terrain unavailable");
    SkiAssetId tex_id = ReadAssetId(L, 1);
    bool keep_grass = (lua_gettop(L) >= 2 && !lua_isnil(L, 2)) ? (lua_toboolean(L, 2) != 0) : false;
    lua_pushboolean(L, SkiTerrainSetDiffuseTexture(ctx->terrain, ctx->assets, tex_id, keep_grass) ? 1 : 0);
    return 1;
}

static int LuaTerrainSyncPhysics(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->terrain || !ctx->physics) {
        lua_pushboolean(L, 0);
        return 1;
    }
    lua_pushboolean(L, SkiPhysicsSyncTerrain(ctx->physics, ctx->terrain) ? 1 : 0);
    return 1;
}

static int LuaTerrainUnload(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (ctx && ctx->terrain) SkiTerrainUnload(ctx->terrain);
    if (ctx && ctx->physics) SkiPhysicsClearTerrain(ctx->physics);
    return 0;
}

static int LuaTerrainIsLoaded(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    lua_pushboolean(L, (ctx && ctx->terrain && ctx->terrain->loaded) ? 1 : 0);
    return 1;
}

static int LuaTerrainIsInside(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    float x = (float)luaL_checknumber(L, 1);
    float z = (float)luaL_checknumber(L, 2);
    lua_pushboolean(L, (ctx && ctx->terrain && SkiTerrainIsInside(ctx->terrain, x, z)) ? 1 : 0);
    return 1;
}

static int LuaTerrainGetHeight(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    float x = (float)luaL_checknumber(L, 1);
    float z = (float)luaL_checknumber(L, 2);
    float y = (ctx && ctx->terrain) ? SkiTerrainGetHeight(ctx->terrain, x, z) : 0.0f;
    lua_pushnumber(L, (lua_Number)y);
    return 1;
}

static int LuaTerrainGetNormal(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    float x = (float)luaL_checknumber(L, 1);
    float z = (float)luaL_checknumber(L, 2);
    Vector3 n = (ctx && ctx->terrain) ? SkiTerrainGetNormal(ctx->terrain, x, z) : (Vector3){ 0.0f, 1.0f, 0.0f };
    lua_pushnumber(L, (lua_Number)n.x);
    lua_pushnumber(L, (lua_Number)n.y);
    lua_pushnumber(L, (lua_Number)n.z);
    return 3;
}

// engine.terrain.raycast(ox, oy, oz, dx, dy, dz [, max_dist]) -> hit, hx, hy, hz, nx, ny, nz
static int LuaTerrainRaycast(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    Ray ray = {
        .position  = { (float)luaL_checknumber(L, 1), (float)luaL_checknumber(L, 2), (float)luaL_checknumber(L, 3) },
        .direction = { (float)luaL_checknumber(L, 4), (float)luaL_checknumber(L, 5), (float)luaL_checknumber(L, 6) }
    };
    float max_dist = (float)luaL_optnumber(L, 7, 250.0);

    Vector3 hit = { 0 }, nrm = { 0.0f, 1.0f, 0.0f };
    bool ok = (ctx && ctx->terrain) && SkiTerrainRaycast(ctx->terrain, ray, max_dist, &hit, &nrm);
    lua_pushboolean(L, ok ? 1 : 0);
    if (!ok) return 1;

    lua_pushnumber(L, (lua_Number)hit.x);
    lua_pushnumber(L, (lua_Number)hit.y);
    lua_pushnumber(L, (lua_Number)hit.z);
    lua_pushnumber(L, (lua_Number)nrm.x);
    lua_pushnumber(L, (lua_Number)nrm.y);
    lua_pushnumber(L, (lua_Number)nrm.z);
    return 7;
}

static int LuaTerrainGetSize(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    Vector3 s = (ctx && ctx->terrain) ? ctx->terrain->size : (Vector3){ 0.0f, 0.0f, 0.0f };
    lua_pushnumber(L, (lua_Number)s.x);
    lua_pushnumber(L, (lua_Number)s.y);
    lua_pushnumber(L, (lua_Number)s.z);
    return 3;
}

static int LuaTerrainSetUvTiling(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->terrain) return luaL_error(L, "engine.terrain unavailable");
    float t = (float)luaL_checknumber(L, 1);
    if (t > 0.0f) ctx->terrain->uv_tiling = t;
    return 0;
}

// =============================================================================
// 4. engine.camera.*
// =============================================================================
static int LuaCameraReset(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (ctx && ctx->camera) SkiCameraReset(ctx->camera);
    return 0;
}

static int LuaCameraSetMode(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->camera) return luaL_error(L, "engine.camera unavailable");

    const char *m = luaL_checkstring(L, 1);
    if (StrEqNoCase(m, "topdown") || StrEqNoCase(m, "top_down")) {
        SkiCameraSetMode(ctx->camera, SKI_CAM_TOPDOWN);
    } else if (StrEqNoCase(m, "orbital") || StrEqNoCase(m, "orbit")) {
        SkiCameraSetMode(ctx->camera, SKI_CAM_ORBITAL);
    } else if (StrEqNoCase(m, "free")) {
        SkiCameraSetMode(ctx->camera, SKI_CAM_FREE);
    } else if (StrEqNoCase(m, "fixed")) {
        SkiCameraSetMode(ctx->camera, SKI_CAM_FIXED);
    } else if (StrEqNoCase(m, "rts")) {
        SkiCameraSetMode(ctx->camera, SKI_CAM_RTS);
    } else {
        return luaL_argerror(L, 1, "expected 'topdown', 'orbital', 'free', 'fixed', or 'rts'");
    }
    return 0;
}

static int LuaCameraSetRts(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->camera) return luaL_error(L, "engine.camera unavailable");
    luaL_checktype(L, 1, LUA_TTABLE);

    SkiRtsCamParams p = ctx->camera->rts;
    p.altitude           = ReadOptFieldFloat(L, 1, "altitude",           p.altitude);
    p.min_altitude       = ReadOptFieldFloat(L, 1, "min_altitude",       p.min_altitude);
    p.max_altitude       = ReadOptFieldFloat(L, 1, "max_altitude",       p.max_altitude);
    p.pitch_low_deg      = ReadOptFieldFloat(L, 1, "pitch_low_deg",      p.pitch_low_deg);
    p.pitch_high_deg     = ReadOptFieldFloat(L, 1, "pitch_high_deg",     p.pitch_high_deg);
    p.pitch_offset_deg   = ReadOptFieldFloat(L, 1, "pitch_offset_deg",   p.pitch_offset_deg);
    p.yaw_deg            = ReadOptFieldFloat(L, 1, "yaw_deg",            p.yaw_deg);
    p.pan_speed_min      = ReadOptFieldFloat(L, 1, "pan_speed_min",      p.pan_speed_min);
    p.pan_speed_max      = ReadOptFieldFloat(L, 1, "pan_speed_max",      p.pan_speed_max);
    p.fast_pan_mult      = ReadOptFieldFloat(L, 1, "fast_pan_mult",      p.fast_pan_mult);
    p.zoom_speed         = ReadOptFieldFloat(L, 1, "zoom_speed",         p.zoom_speed);
    p.rotate_speed_deg   = ReadOptFieldFloat(L, 1, "rotate_speed_deg",   p.rotate_speed_deg);
    p.mmb_yaw_sens       = ReadOptFieldFloat(L, 1, "mmb_yaw_sens",       p.mmb_yaw_sens);
    p.mmb_pitch_sens     = ReadOptFieldFloat(L, 1, "mmb_pitch_sens",     p.mmb_pitch_sens);
    p.edge_scroll_margin = ReadOptFieldFloat(L, 1, "edge_scroll_margin", p.edge_scroll_margin);
    p.damping            = ReadOptFieldFloat(L, 1, "damping",            p.damping);
    p.target_y_offset    = ReadOptFieldFloat(L, 1, "target_y_offset",    p.target_y_offset);
    p.min_x              = ReadOptFieldFloat(L, 1, "min_x",              p.min_x);
    p.max_x              = ReadOptFieldFloat(L, 1, "max_x",              p.max_x);
    p.min_z              = ReadOptFieldFloat(L, 1, "min_z",              p.min_z);
    p.max_z              = ReadOptFieldFloat(L, 1, "max_z",              p.max_z);
    p.clamp_to_bounds    = ReadOptFieldBool(L,  1, "clamp_to_bounds",    p.clamp_to_bounds);
    p.clamp_to_terrain   = ReadOptFieldBool(L,  1, "clamp_to_terrain",   p.clamp_to_terrain);
    p.allow_wasd         = ReadOptFieldBool(L,  1, "allow_wasd",         p.allow_wasd);
    p.allow_qe_rotate    = ReadOptFieldBool(L,  1, "allow_qe_rotate",    p.allow_qe_rotate);
    p.allow_edge_scroll  = ReadOptFieldBool(L,  1, "allow_edge_scroll",  p.allow_edge_scroll);
    p.allow_mmb_orbit    = ReadOptFieldBool(L,  1, "allow_mmb_orbit",    p.allow_mmb_orbit);
    p.allow_wheel_zoom   = ReadOptFieldBool(L,  1, "allow_wheel_zoom",   p.allow_wheel_zoom);

    SkiCameraSetRtsParams(ctx->camera, p);
    return 0;
}

static int LuaCameraGetRts(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    lua_newtable(L);
    if (!ctx || !ctx->camera) return 1;

    const SkiCameraCtrl *c = ctx->camera;
    float span = fmaxf(0.01f, c->rts.max_altitude - c->rts.min_altitude);
    float zoomT = (c->rts_smooth_altitude - c->rts.min_altitude) / span;
    if (zoomT < 0.0f) zoomT = 0.0f;
    if (zoomT > 1.0f) zoomT = 1.0f;

    lua_pushnumber(L, (lua_Number)c->rts_smooth_altitude);  lua_setfield(L, -2, "altitude");
    lua_pushnumber(L, (lua_Number)c->rts_smooth_pitch_deg); lua_setfield(L, -2, "pitch_deg");
    lua_pushnumber(L, (lua_Number)c->rts_smooth_yaw_deg);   lua_setfield(L, -2, "yaw_deg");
    lua_pushnumber(L, (lua_Number)c->rts.pitch_offset_deg); lua_setfield(L, -2, "pitch_offset_deg");
    lua_pushnumber(L, (lua_Number)c->rts.min_altitude);     lua_setfield(L, -2, "min_altitude");
    lua_pushnumber(L, (lua_Number)c->rts.max_altitude);     lua_setfield(L, -2, "max_altitude");
    lua_pushnumber(L, (lua_Number)zoomT);                   lua_setfield(L, -2, "zoom_t");
    return 1;
}

// engine.camera.jump_to(x, z [, snap])
static int LuaCameraJumpTo(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->camera) return luaL_error(L, "engine.camera unavailable");
    float x = (float)luaL_checknumber(L, 1);
    float z = (float)luaL_checknumber(L, 2);
    bool snap = (lua_gettop(L) >= 3 && !lua_isnil(L, 3)) ? (lua_toboolean(L, 3) != 0) : false;
    SkiCameraJumpTo(ctx->camera, ctx->terrain, x, z, snap);
    return 0;
}

static int LuaCameraGetMode(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    const char *name = (ctx && ctx->camera) ? SkiCameraGetModeName(ctx->camera->mode) : "fixed";
    lua_pushstring(L, name ? name : "fixed");
    return 1;
}

static int LuaCameraFollowEntity(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->camera) return luaL_error(L, "engine.camera unavailable");
    SkiEntityId id = ReadEntityId(L, 1);
    bool snap = (lua_gettop(L) >= 2 && !lua_isnil(L, 2)) ? (lua_toboolean(L, 2) != 0) : false;
    SkiCameraFollowEntity(ctx->camera, id, snap);
    return 0;
}

static int LuaCameraClearFollow(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (ctx && ctx->camera) SkiCameraClearFollow(ctx->camera);
    return 0;
}

static int LuaCameraSetTopDown(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->camera) return luaL_error(L, "engine.camera unavailable");
    luaL_checktype(L, 1, LUA_TTABLE);

    SkiTopDownParams p = ctx->camera->topdown;
    p.distance           = ReadOptFieldFloat(L, 1, "distance",           p.distance);
    p.pitch_deg          = ReadOptFieldFloat(L, 1, "pitch_deg",          p.pitch_deg);
    p.yaw_deg            = ReadOptFieldFloat(L, 1, "yaw_deg",            p.yaw_deg);
    p.follow_damping     = ReadOptFieldFloat(L, 1, "follow_damping",     p.follow_damping);
    p.look_ahead_dist    = ReadOptFieldFloat(L, 1, "look_ahead_dist",    p.look_ahead_dist);
    p.look_ahead_damping = ReadOptFieldFloat(L, 1, "look_ahead_damping", p.look_ahead_damping);
    p.target_y_offset    = ReadOptFieldFloat(L, 1, "target_y_offset",    p.target_y_offset);
    p.zoom_min           = ReadOptFieldFloat(L, 1, "zoom_min",           p.zoom_min);
    p.zoom_max           = ReadOptFieldFloat(L, 1, "zoom_max",           p.zoom_max);
    p.zoom_speed         = ReadOptFieldFloat(L, 1, "zoom_speed",         p.zoom_speed);
    p.allow_wheel_zoom   = ReadOptFieldBool(L,  1, "allow_wheel_zoom",   p.allow_wheel_zoom);

    SkiCameraSetTopDownParams(ctx->camera, p);
    return 0;
}

static int LuaCameraSetOrbital(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->camera) return luaL_error(L, "engine.camera unavailable");
    luaL_checktype(L, 1, LUA_TTABLE);

    ctx->camera->orbit_yaw_deg    = ReadOptFieldFloat(L, 1, "yaw_deg",    ctx->camera->orbit_yaw_deg);
    ctx->camera->orbit_pitch_deg  = ReadOptFieldFloat(L, 1, "pitch_deg",  ctx->camera->orbit_pitch_deg);
    ctx->camera->orbit_distance   = ReadOptFieldFloat(L, 1, "distance",   ctx->camera->orbit_distance);
    ctx->camera->orbit_auto_speed = ReadOptFieldFloat(L, 1, "auto_speed", ctx->camera->orbit_auto_speed);
    return 0;
}

static int LuaCameraSetPosition(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->camera) return luaL_error(L, "engine.camera unavailable");
    Vector3 pos = {
        (float)luaL_checknumber(L, 1),
        (float)luaL_checknumber(L, 2),
        (float)luaL_checknumber(L, 3)
    };
    SkiCameraSetPosition(ctx->camera, pos);
    return 0;
}

static int LuaCameraGetPosition(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    Camera3D c = (ctx && ctx->camera) ? SkiCameraGetBase(ctx->camera) : (Camera3D){ 0 };
    lua_pushnumber(L, (lua_Number)c.position.x);
    lua_pushnumber(L, (lua_Number)c.position.y);
    lua_pushnumber(L, (lua_Number)c.position.z);
    return 3;
}

static int LuaCameraSetTarget(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->camera) return luaL_error(L, "engine.camera unavailable");
    Vector3 tgt = {
        (float)luaL_checknumber(L, 1),
        (float)luaL_checknumber(L, 2),
        (float)luaL_checknumber(L, 3)
    };
    SkiCameraSetTarget(ctx->camera, tgt);
    return 0;
}

static int LuaCameraGetTarget(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    Camera3D c = (ctx && ctx->camera) ? SkiCameraGetBase(ctx->camera) : (Camera3D){ 0 };
    lua_pushnumber(L, (lua_Number)c.target.x);
    lua_pushnumber(L, (lua_Number)c.target.y);
    lua_pushnumber(L, (lua_Number)c.target.z);
    return 3;
}

static int LuaCameraSetFov(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->camera) return luaL_error(L, "engine.camera unavailable");
    SkiCameraSetFov(ctx->camera, (float)luaL_checknumber(L, 1));
    return 0;
}

static int LuaCameraGetFov(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    float fov = (ctx && ctx->camera) ? ctx->camera->base_cam.fovy : 45.0f;
    lua_pushnumber(L, (lua_Number)fov);
    return 1;
}

static int LuaCameraSnap(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (ctx && ctx->camera) SkiCameraSnap(ctx->camera);
    return 0;
}

static int LuaCameraAddShake(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->camera) return luaL_error(L, "engine.camera unavailable");
    SkiCameraAddShake(ctx->camera, (float)luaL_checknumber(L, 1));
    return 0;
}

static int LuaCameraGetMoveSpeed(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    float spd = (ctx && ctx->camera) ? SkiCameraGetMoveSpeed(ctx->camera) : 0.0f;
    lua_pushnumber(L, (lua_Number)spd);
    return 1;
}

// Returns rx, rz, fx, fz (screen-aligned XZ movement basis)
static int LuaCameraPlanarBasis(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    Vector3 right = { 1.0f, 0.0f, 0.0f };
    Vector3 fwd   = { 0.0f, 0.0f, -1.0f };
    if (ctx && ctx->camera) {
        SkiCameraGetPlanarBasis(ctx->camera, &right, &fwd);
    }
    lua_pushnumber(L, (lua_Number)right.x);
    lua_pushnumber(L, (lua_Number)right.z);
    lua_pushnumber(L, (lua_Number)fwd.x);
    lua_pushnumber(L, (lua_Number)fwd.z);
    return 4;
}

// engine.camera.world_to_screen(x, y, z) -> visible, sx, sy
static int LuaCameraWorldToScreen(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    Vector3 wp = {
        (float)luaL_checknumber(L, 1),
        (float)luaL_checknumber(L, 2),
        (float)luaL_checknumber(L, 3)
    };
    Vector2 sp = { 0.0f, 0.0f };
    bool ok = (ctx && ctx->camera) && SkiCameraWorldToScreen(ctx->camera, ctx->particles, wp, &sp);
    lua_pushboolean(L, ok ? 1 : 0);
    lua_pushnumber(L, (lua_Number)sp.x);
    lua_pushnumber(L, (lua_Number)sp.y);
    return 3;
}

// engine.camera.screen_to_ray(sx, sy) -> ox, oy, oz, dx, dy, dz
static int LuaCameraScreenToRay(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    Vector2 sp = { (float)luaL_checknumber(L, 1), (float)luaL_checknumber(L, 2) };
    Ray r = (ctx && ctx->camera)
        ? SkiCameraScreenToWorldRay(ctx->camera, sp)
        : (Ray){ .position = { 0, 0, 0 }, .direction = { 0, -1, 0 } };
    lua_pushnumber(L, (lua_Number)r.position.x);
    lua_pushnumber(L, (lua_Number)r.position.y);
    lua_pushnumber(L, (lua_Number)r.position.z);
    lua_pushnumber(L, (lua_Number)r.direction.x);
    lua_pushnumber(L, (lua_Number)r.direction.y);
    lua_pushnumber(L, (lua_Number)r.direction.z);
    return 6;
}

// =============================================================================
// Public Registration
// =============================================================================
bool SkiLuaBindWorld(SkiLuaVM *vm) {
    if (!vm || !vm->L) return false;

    static const luaL_Reg kAssetsFuncs[] = {
        { "load_model",        LuaAssetsLoadModel },
        { "load_primitive",    LuaAssetsLoadPrimitive },
        { "load_texture",      LuaAssetsLoadTexture },
        { "load_font",         LuaAssetsLoadFont },
        { "set_model_texture", LuaAssetsSetModelTexture },
        { "is_valid",          LuaAssetsIsValid },
        { "get_type",          LuaAssetsGetType },
        { "unload",            LuaAssetsUnload },
        { "unload_scope",      LuaAssetsUnloadScope },
        { "model_anim_count",  LuaAssetsModelAnimCount },
        { "texture_size",      LuaAssetsTextureSize },
        { "counts",            LuaAssetsCounts },
        { NULL, NULL }
    };

    static const luaL_Reg kEntityFuncs[] = {
        { "spawn",               LuaEntitySpawn },
        { "destroy",             LuaEntityDestroy },
        { "is_valid",            LuaEntityIsValid },
        { "count",               LuaEntityCount },
        { "set_position",        LuaEntitySetPosition },
        { "get_position",        LuaEntityGetPosition },
        { "set_rotation",        LuaEntitySetRotation },
        { "get_rotation",        LuaEntityGetRotation },
        { "set_scale",           LuaEntitySetScale },
        { "get_scale",           LuaEntityGetScale },
        { "set_tint",            LuaEntitySetTint },
        { "get_tint",            LuaEntityGetTint },
        { "set_material_finish", LuaEntitySetMaterialFinish },
        { "set_emissive",        LuaEntitySetEmissive },
        { "set_hit_flash",       LuaEntitySetHitFlash },
        { "set_wind_sway",        LuaEntitySetWindSway },
        { "set_outline_max_dist", LuaEntitySetOutlineMaxDist },
        { "set_visible",         LuaEntitySetVisible },
        { "set_persistent",      LuaEntitySetPersistent },
        { "set_flags",           LuaEntitySetFlags },
        { "get_flags",           LuaEntityGetFlags },
        { "set_tag",             LuaEntitySetTag },
        { "get_tag",             LuaEntityGetTag },
        { "set_model",           LuaEntitySetModel },
        { "get_model",           LuaEntityGetModel },
        { "play_anim",           LuaEntityPlayAnim },
        { "stop_anim",           LuaEntityStopAnim },
        { "get_bounds",          LuaEntityGetBounds },
        { "find_by_tag",         LuaEntityFindByTag },
        { NULL, NULL }
    };

    static const luaL_Reg kTerrainFuncs[] = {
        { "create_flat",    LuaTerrainCreateFlat },
        { "load_heightmap", LuaTerrainLoadHeightmap },
        { "create_hills",   LuaTerrainCreateHills },
        { "set_texture",    LuaTerrainSetTexture },
        { "sync_physics",   LuaTerrainSyncPhysics },
        { "unload",         LuaTerrainUnload },
        { "is_loaded",      LuaTerrainIsLoaded },
        { "is_inside",      LuaTerrainIsInside },
        { "get_height",     LuaTerrainGetHeight },
        { "get_normal",     LuaTerrainGetNormal },
        { "raycast",        LuaTerrainRaycast },
        { "get_size",       LuaTerrainGetSize },
        { "set_uv_tiling",  LuaTerrainSetUvTiling },
        { NULL, NULL }
    };

    static const luaL_Reg kCameraFuncs[] = {
        { "reset",           LuaCameraReset },
        { "set_mode",        LuaCameraSetMode },
        { "get_mode",        LuaCameraGetMode },
        { "follow_entity",   LuaCameraFollowEntity },
        { "clear_follow",    LuaCameraClearFollow },
        { "set_topdown",     LuaCameraSetTopDown },
        { "set_rts",         LuaCameraSetRts },
        { "get_rts",         LuaCameraGetRts },
        { "jump_to",         LuaCameraJumpTo },
        { "set_orbital",     LuaCameraSetOrbital },
        { "set_position",    LuaCameraSetPosition },
        { "get_position",    LuaCameraGetPosition },
        { "set_target",      LuaCameraSetTarget },
        { "get_target",      LuaCameraGetTarget },
        { "set_fov",         LuaCameraSetFov },
        { "get_fov",         LuaCameraGetFov },
        { "snap",            LuaCameraSnap },
        { "add_shake",       LuaCameraAddShake },
        { "get_move_speed",  LuaCameraGetMoveSpeed },
        { "planar_basis",    LuaCameraPlanarBasis },
        { "world_to_screen", LuaCameraWorldToScreen },
        { "screen_to_ray",   LuaCameraScreenToRay },
        { NULL, NULL }
    };

    return SkiLuaRegisterModule(vm, "assets",  kAssetsFuncs)
        && SkiLuaRegisterModule(vm, "entity",  kEntityFuncs)
        && SkiLuaRegisterModule(vm, "terrain", kTerrainFuncs)
        && SkiLuaRegisterModule(vm, "camera",  kCameraFuncs);
}