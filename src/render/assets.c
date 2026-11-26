#include "render/assets.h"
#include "raymath.h"
#include "rlgl.h"
#include <math.h>
#include <stdio.h>
#include <string.h>

static bool ResolveAssetPath(const SkiPaths *paths, const char *rel_path, char *out_buf, size_t out_size) {
    if (!paths || !rel_path || rel_path[0] == '\0') return false;

    if (SkiPathsResolveGame(paths, rel_path, out_buf, out_size) && FileExists(out_buf)) {
        return true;
    }
    if (SkiPathsResolveEngine(paths, rel_path, out_buf, out_size) && FileExists(out_buf)) {
        return true;
    }
    if (FileExists(rel_path)) {
        snprintf(out_buf, out_size, "%s", rel_path);
        return true;
    }

    out_buf[0] = '\0';
    return false;
}

static SkiAssetSlot *LookupSlot(SkiAssetCache *cache, SkiAssetId id) {
    if (!cache || !SKI_HANDLE_VALID(id)) return NULL;
    uint16_t idx = SkiHandleIndex(id.raw);
    uint16_t gen = SkiHandleGen(id.raw);
    if (idx >= SKI_MAX_ASSETS) return NULL;

    SkiAssetSlot *slot = &cache->slots[idx];
    if (!slot->occupied || slot->generation != gen) return NULL;
    return slot;
}

static const SkiAssetSlot *LookupSlotConst(const SkiAssetCache *cache, SkiAssetId id) {
    if (!cache || !SKI_HANDLE_VALID(id)) return NULL;
    uint16_t idx = SkiHandleIndex(id.raw);
    uint16_t gen = SkiHandleGen(id.raw);
    if (idx >= SKI_MAX_ASSETS) return NULL;

    const SkiAssetSlot *slot = &cache->slots[idx];
    if (!slot->occupied || slot->generation != gen) return NULL;
    return slot;
}

static SkiAssetId FindCachedByKey(SkiAssetCache *cache, SkiAssetType type,
                                  const char *key, SkiAssetScope requested_scope) {
    for (int i = 0; i < SKI_MAX_ASSETS; i++) {
        SkiAssetSlot *s = &cache->slots[i];
        if (s->occupied && s->type == type && strcmp(s->key, key) == 0) {
            if (requested_scope == SKI_ASSET_SCOPE_PERSISTENT) {
                s->scope = SKI_ASSET_SCOPE_PERSISTENT;
            }
            s->ref_count++;
            return (SkiAssetId){ SkiHandlePack((uint16_t)i, s->generation) };
        }
    }
    return SKI_INVALID_ASSET;
}

static int FindFreeSlotIndex(const SkiAssetCache *cache) {
    for (int i = 0; i < SKI_MAX_ASSETS; i++) {
        if (!cache->slots[i].occupied) return i;
    }
    return -1;
}

static void AttachToonShaderToModel(Model *model, const SkiShaderBundle *shaders) {
    if (!model || !shaders || !shaders->loaded) return;
    for (int m = 0; m < model->materialCount; m++) {
        model->materials[m].shader = shaders->toon;
    }
}

// Builds a multi-mesh outline hull compatible with raylib's UnloadModel()
static bool BuildOutlineModelFromSource(const Model *src, const SkiShaderBundle *shaders, Model *out_model) {
    memset(out_model, 0, sizeof(*out_model));
    if (!src || src->meshCount <= 0) return false;

    out_model->transform     = src->transform;
    out_model->meshCount     = src->meshCount;
    out_model->meshes        = (Mesh *)MemAlloc((unsigned int)src->meshCount * sizeof(Mesh));
    out_model->meshMaterial  = (int *)MemAlloc((unsigned int)src->meshCount * sizeof(int));
    out_model->materialCount = 1;
    out_model->materials     = (Material *)MemAlloc(sizeof(Material));
    out_model->materials[0]  = LoadMaterialDefault();

    if (shaders && shaders->loaded) {
        out_model->materials[0].shader = shaders->outline;
    }

    int built = 0;
    for (int i = 0; i < src->meshCount; i++) {
        out_model->meshes[i] = SkiShadersCreateSmoothOutlineMesh(src->meshes[i]);
        out_model->meshMaterial[i] = 0;
        if (out_model->meshes[i].vertexCount > 0) built++;
    }

    if (built == 0) {
        out_model->materials[0].shader = LoadMaterialDefault().shader;
        UnloadModel(*out_model);
        memset(out_model, 0, sizeof(*out_model));
        return false;
    }

    return true;
}

static BoundingBox EstimatePrimitiveBounds(SkiPrimitiveDesc d) {
    switch (d.shape) {
        case SKI_PRIM_CUBE: {
            float hx = fmaxf(d.a, 0.01f) * 0.5f;
            float hy = fmaxf(d.b, 0.01f) * 0.5f;
            float hz = fmaxf(d.c, 0.01f) * 0.5f;
            return (BoundingBox){ { -hx, -hy, -hz }, { hx, hy, hz } };
        }
        case SKI_PRIM_SPHERE: {
            float r = fmaxf(d.a, 0.01f);
            return (BoundingBox){ { -r, -r, -r }, { r, r, r } };
        }
        case SKI_PRIM_CYLINDER:
        case SKI_PRIM_CONE: {
            float r = fmaxf(d.a, 0.01f);
            float h = fmaxf(d.b, 0.01f);
            return (BoundingBox){ { -r, 0.0f, -r }, { r, h, r } };
        }
        case SKI_PRIM_TORUS:
        case SKI_PRIM_KNOT: {
            float r = fmaxf(d.b, 0.1f) * 0.65f;
            return (BoundingBox){ { -r, -r, -r }, { r, r, r } };
        }
        case SKI_PRIM_PLANE: {
            float hx = fmaxf(d.a, 0.01f) * 0.5f;
            float hz = fmaxf(d.b, 0.01f) * 0.5f;
            return (BoundingBox){ { -hx, 0.0f, -hz }, { hx, 0.01f, hz } };
        }
        default:
            return (BoundingBox){ { -0.5f, -0.5f, -0.5f }, { 0.5f, 0.5f, 0.5f } };
    }
}

static Mesh GeneratePrimitiveMesh(SkiPrimitiveDesc d) {
    switch (d.shape) {
        case SKI_PRIM_CUBE:
            return GenMeshCube(fmaxf(d.a, 0.01f), fmaxf(d.b, 0.01f), fmaxf(d.c, 0.01f));
        case SKI_PRIM_SPHERE:
            return GenMeshSphere(fmaxf(d.a, 0.01f), d.seg_a > 3 ? d.seg_a : 24, d.seg_b > 3 ? d.seg_b : 24);
        case SKI_PRIM_CYLINDER:
            return GenMeshCylinder(fmaxf(d.a, 0.01f), fmaxf(d.b, 0.01f), d.seg_a > 3 ? d.seg_a : 24);
        case SKI_PRIM_CONE:
            return GenMeshCone(fmaxf(d.a, 0.01f), fmaxf(d.b, 0.01f), d.seg_a > 3 ? d.seg_a : 24);
        case SKI_PRIM_TORUS:
            return GenMeshTorus(fmaxf(d.a, 0.01f), fmaxf(d.b, 0.02f),
                                d.seg_a > 3 ? d.seg_a : 16, d.seg_b > 3 ? d.seg_b : 32);
        case SKI_PRIM_KNOT:
            return GenMeshKnot(fmaxf(d.a, 0.01f), fmaxf(d.b, 0.02f),
                               d.seg_a > 3 ? d.seg_a : 16, d.seg_b > 8 ? d.seg_b : 96);
        case SKI_PRIM_PLANE:
        default:
            return GenMeshPlane(fmaxf(d.a, 0.1f), fmaxf(d.b, 0.1f),
                                d.seg_a > 0 ? d.seg_a : 1, d.seg_b > 0 ? d.seg_b : 1);
    }
}

static int *BuildCharsetCodepoints(uint32_t flags, int *out_count) {
    // Upper bound: ASCII (95) + Latin-1/Punct (116) + Arabic (256) + Presentation-B (144) = 611
    int *cps = (int *)MemAlloc(640 * sizeof(int));
    int count = 0;

    // Basic printable ASCII always included
    for (int cp = 0x0020; cp <= 0x007E; cp++) {
        cps[count++] = cp;
    }

    if (flags & SKI_CHARSET_LATIN_EXT) {
        for (int cp = 0x00A0; cp <= 0x00FF; cp++) cps[count++] = cp;
        for (int cp = 0x2013; cp <= 0x2026; cp++) cps[count++] = cp;
    }

    if (flags & SKI_CHARSET_ARABIC) {
        for (int cp = 0x0600; cp <= 0x06FF; cp++) cps[count++] = cp;
        for (int cp = 0xFE70; cp <= 0xFEFF; cp++) cps[count++] = cp;
    }

    *out_count = count;
    return cps;
}

static void FreeSlotResources(SkiAssetCache *cache, SkiAssetSlot *slot) {
    if (!slot->occupied) return;

    if (!cache->headless) {
        if (slot->type == SKI_ASSET_MODEL) {
            SkiModelAsset *m = &slot->u.model_data;
            if (m->animations != NULL && m->anim_count > 0) {
                UnloadModelAnimations(m->animations, m->anim_count);
                m->animations = NULL;
                m->anim_count = 0;
            }
            if (m->has_outline && m->outline_model.meshCount > 0) {
                for (int i = 0; i < m->outline_model.materialCount; i++) {
                    m->outline_model.materials[i].shader = cache->default_shader;
                }
                UnloadModel(m->outline_model);
                m->has_outline = false;
            }
            if (m->model.meshCount > 0) {
                if (m->diffuse_overridden && m->model.materialCount > 0) {
                    m->model.materials[0].maps[MATERIAL_MAP_DIFFUSE].texture.id = rlGetTextureIdDefault();
                }
                for (int i = 0; i < m->model.materialCount; i++) {
                    m->model.materials[i].shader = cache->default_shader;
                }
                UnloadModel(m->model);
            }
        } else if (slot->type == SKI_ASSET_TEXTURE) {
            if (slot->u.texture.id != 0) {
                UnloadTexture(slot->u.texture);
            }
        } else if (slot->type == SKI_ASSET_FONT) {
            if (slot->u.font_data.font.texture.id != 0) {
                UnloadFont(slot->u.font_data.font);
            }
        }
    }

    if (slot->type == SKI_ASSET_MODEL)        cache->model_count--;
    else if (slot->type == SKI_ASSET_TEXTURE) cache->texture_count--;
    else if (slot->type == SKI_ASSET_FONT)    cache->font_count--;
    cache->active_count--;

    uint16_t next_gen = SkiHandleNextGen(slot->generation);
    memset(slot, 0, sizeof(*slot));
    slot->generation = next_gen;
}

SkiAssetCache SkiAssetsInit(const SkiPaths *paths, const SkiShaderBundle *shaders,
                            Shader defaultShader, bool headless) {
    SkiAssetCache cache = { 0 };
    cache.headless       = headless;
    cache.paths          = paths;
    cache.shaders        = shaders;
    cache.default_shader = defaultShader;

    for (int i = 0; i < SKI_MAX_ASSETS; i++) {
        cache.slots[i].generation = 1;
    }
    return cache;
}

void SkiAssetsBindShaders(SkiAssetCache *cache, const SkiShaderBundle *shaders) {
    if (!cache) return;
    cache->shaders = shaders;
    if (cache->headless || !shaders || !shaders->loaded) return;

    for (int i = 0; i < SKI_MAX_ASSETS; i++) {
        SkiAssetSlot *s = &cache->slots[i];
        if (!s->occupied || s->type != SKI_ASSET_MODEL) continue;

        AttachToonShaderToModel(&s->u.model_data.model, shaders);
        if (s->u.model_data.has_outline && s->u.model_data.outline_model.materialCount > 0) {
            s->u.model_data.outline_model.materials[0].shader = shaders->outline;
        }
    }
}

SkiAssetId SkiAssetsLoadModel(SkiAssetCache *cache, const char *rel_path, SkiModelLoadOpts opts) {
    if (!cache || !rel_path || rel_path[0] == '\0') return SKI_INVALID_ASSET;

    char key[SKI_PATH_MAX];
    snprintf(key, sizeof(key), "model:%s|out=%d|anim=%d",
             rel_path, opts.build_outline ? 1 : 0, opts.load_animations ? 1 : 0);

    SkiAssetId existing = FindCachedByKey(cache, SKI_ASSET_MODEL, key, opts.scope);
    if (SKI_HANDLE_VALID(existing)) return existing;

    char full_path[SKI_PATH_MAX];
    if (!ResolveAssetPath(cache->paths, rel_path, full_path, sizeof(full_path))) {
        TraceLog(LOG_WARNING, "SKI ASSETS: Model file not found: %s", rel_path);
        return SKI_INVALID_ASSET;
    }

    int idx = FindFreeSlotIndex(cache);
    if (idx < 0) {
        TraceLog(LOG_ERROR, "SKI ASSETS: Asset cache full (%d)", SKI_MAX_ASSETS);
        return SKI_INVALID_ASSET;
    }

    SkiAssetSlot *slot = &cache->slots[idx];
    uint16_t gen = slot->generation;
    memset(slot, 0, sizeof(*slot));
    slot->generation = gen;
    slot->type       = SKI_ASSET_MODEL;
    slot->scope      = opts.scope;
    slot->ref_count  = 1;
    snprintf(slot->key, sizeof(slot->key), "%s", key);

    if (cache->headless) {
        slot->u.model_data.local_bounds = (BoundingBox){ { -0.5f, 0.0f, -0.5f }, { 0.5f, 1.0f, 0.5f } };
        slot->occupied = true;
        cache->active_count++;
        cache->model_count++;
        return (SkiAssetId){ SkiHandlePack((uint16_t)idx, gen) };
    }

    Model model = LoadModel(full_path);
    if (model.meshCount <= 0) {
        TraceLog(LOG_WARNING, "SKI ASSETS: Failed to load model: %s", full_path);
        return SKI_INVALID_ASSET;
    }

    AttachToonShaderToModel(&model, cache->shaders);
    slot->u.model_data.model        = model;
    slot->u.model_data.local_bounds = GetModelBoundingBox(model);

    if (opts.build_outline) {
        slot->u.model_data.has_outline =
            BuildOutlineModelFromSource(&model, cache->shaders, &slot->u.model_data.outline_model);
    }

    if (opts.load_animations) {
        int anim_count = 0;
        ModelAnimation *anims = LoadModelAnimations(full_path, &anim_count);
        if (anims && anim_count > 0) {
            slot->u.model_data.animations = anims;
            slot->u.model_data.anim_count = anim_count;
        }
    }

    slot->occupied = true;
    cache->active_count++;
    cache->model_count++;
    TraceLog(LOG_INFO, "SKI ASSETS: Loaded model '%s' (meshes=%d, anims=%d, outline=%d)",
             rel_path, model.meshCount, slot->u.model_data.anim_count,
             slot->u.model_data.has_outline ? 1 : 0);

    return (SkiAssetId){ SkiHandlePack((uint16_t)idx, gen) };
}

SkiAssetId SkiAssetsLoadPrimitive(SkiAssetCache *cache, SkiPrimitiveDesc desc, SkiModelLoadOpts opts) {
    if (!cache) return SKI_INVALID_ASSET;

    char key[SKI_PATH_MAX];
    snprintf(key, sizeof(key), "prim:%d:%.3f,%.3f,%.3f,%d,%d|out=%d",
             (int)desc.shape, desc.a, desc.b, desc.c, desc.seg_a, desc.seg_b,
             opts.build_outline ? 1 : 0);

    SkiAssetId existing = FindCachedByKey(cache, SKI_ASSET_MODEL, key, opts.scope);
    if (SKI_HANDLE_VALID(existing)) return existing;

    int idx = FindFreeSlotIndex(cache);
    if (idx < 0) {
        TraceLog(LOG_ERROR, "SKI ASSETS: Asset cache full (%d)", SKI_MAX_ASSETS);
        return SKI_INVALID_ASSET;
    }

    SkiAssetSlot *slot = &cache->slots[idx];
    uint16_t gen = slot->generation;
    memset(slot, 0, sizeof(*slot));
    slot->generation = gen;
    slot->type       = SKI_ASSET_MODEL;
    slot->scope      = opts.scope;
    slot->ref_count  = 1;
    snprintf(slot->key, sizeof(slot->key), "%s", key);

    if (cache->headless) {
        slot->u.model_data.local_bounds = EstimatePrimitiveBounds(desc);
        slot->occupied = true;
        cache->active_count++;
        cache->model_count++;
        return (SkiAssetId){ SkiHandlePack((uint16_t)idx, gen) };
    }

    Mesh mesh = GeneratePrimitiveMesh(desc);
    Model model = LoadModelFromMesh(mesh);
    if (model.meshCount <= 0) {
        TraceLog(LOG_WARNING, "SKI ASSETS: Failed to generate primitive shape %d", (int)desc.shape);
        return SKI_INVALID_ASSET;
    }

    AttachToonShaderToModel(&model, cache->shaders);
    slot->u.model_data.model        = model;
    slot->u.model_data.local_bounds = GetModelBoundingBox(model);

    if (opts.build_outline) {
        slot->u.model_data.has_outline =
            BuildOutlineModelFromSource(&model, cache->shaders, &slot->u.model_data.outline_model);
    }

    slot->occupied = true;
    cache->active_count++;
    cache->model_count++;
    return (SkiAssetId){ SkiHandlePack((uint16_t)idx, gen) };
}

SkiAssetId SkiAssetsLoadTexture(SkiAssetCache *cache, const char *rel_path,
                                SkiAssetScope scope, bool bilinear) {
    if (!cache || !rel_path || rel_path[0] == '\0') return SKI_INVALID_ASSET;

    char key[SKI_PATH_MAX];
    snprintf(key, sizeof(key), "tex:%s|flt=%d", rel_path, bilinear ? 1 : 0);

    SkiAssetId existing = FindCachedByKey(cache, SKI_ASSET_TEXTURE, key, scope);
    if (SKI_HANDLE_VALID(existing)) return existing;

    char full_path[SKI_PATH_MAX];
    if (!ResolveAssetPath(cache->paths, rel_path, full_path, sizeof(full_path))) {
        TraceLog(LOG_WARNING, "SKI ASSETS: Texture file not found: %s", rel_path);
        return SKI_INVALID_ASSET;
    }

    int idx = FindFreeSlotIndex(cache);
    if (idx < 0) return SKI_INVALID_ASSET;

    SkiAssetSlot *slot = &cache->slots[idx];
    uint16_t gen = slot->generation;
    memset(slot, 0, sizeof(*slot));
    slot->generation = gen;
    slot->type       = SKI_ASSET_TEXTURE;
    slot->scope      = scope;
    slot->ref_count  = 1;
    snprintf(slot->key, sizeof(slot->key), "%s", key);

    if (!cache->headless) {
        Texture2D tex = LoadTexture(full_path);
        if (tex.id == 0) {
            TraceLog(LOG_WARNING, "SKI ASSETS: Failed to load texture: %s", full_path);
            return SKI_INVALID_ASSET;
        }
        SetTextureFilter(tex, bilinear ? TEXTURE_FILTER_BILINEAR : TEXTURE_FILTER_POINT);
        slot->u.texture = tex;
    }

    slot->occupied = true;
    cache->active_count++;
    cache->texture_count++;
    return (SkiAssetId){ SkiHandlePack((uint16_t)idx, gen) };
}

SkiAssetId SkiAssetsLoadFont(SkiAssetCache *cache, const char *rel_path, int font_size,
                             uint32_t charset_flags, SkiAssetScope scope) {
    if (!cache || !rel_path || rel_path[0] == '\0') return SKI_INVALID_ASSET;
    if (font_size < 8) font_size = 8;
    if (font_size > 160) font_size = 160;
    charset_flags |= SKI_CHARSET_ASCII;

    char key[SKI_PATH_MAX];
    snprintf(key, sizeof(key), "font:%s|sz=%d|cs=%u", rel_path, font_size, charset_flags);

    SkiAssetId existing = FindCachedByKey(cache, SKI_ASSET_FONT, key, scope);
    if (SKI_HANDLE_VALID(existing)) return existing;

    char full_path[SKI_PATH_MAX];
    if (!ResolveAssetPath(cache->paths, rel_path, full_path, sizeof(full_path))) {
        TraceLog(LOG_WARNING, "SKI ASSETS: Font file not found: %s", rel_path);
        return SKI_INVALID_ASSET;
    }

    int idx = FindFreeSlotIndex(cache);
    if (idx < 0) return SKI_INVALID_ASSET;

    SkiAssetSlot *slot = &cache->slots[idx];
    uint16_t gen = slot->generation;
    memset(slot, 0, sizeof(*slot));
    slot->generation               = gen;
    slot->type                     = SKI_ASSET_FONT;
    slot->scope                    = scope;
    slot->ref_count                = 1;
    slot->u.font_data.font_size     = font_size;
    slot->u.font_data.charset_flags = charset_flags;
    snprintf(slot->key, sizeof(slot->key), "%s", key);

    if (!cache->headless) {
        int cp_count = 0;
        int *codepoints = BuildCharsetCodepoints(charset_flags, &cp_count);
        Font font = LoadFontEx(full_path, font_size, codepoints, cp_count);
        MemFree(codepoints);

        if (font.texture.id == 0 || font.glyphCount <= 0) {
            TraceLog(LOG_WARNING, "SKI ASSETS: Failed to load font: %s", full_path);
            return SKI_INVALID_ASSET;
        }
        SetTextureFilter(font.texture, TEXTURE_FILTER_BILINEAR);
        slot->u.font_data.font = font;
    }

    slot->occupied = true;
    cache->active_count++;
    cache->font_count++;
    TraceLog(LOG_INFO, "SKI ASSETS: Loaded font '%s' (size=%d, charset=0x%X)",
             rel_path, font_size, charset_flags);

    return (SkiAssetId){ SkiHandlePack((uint16_t)idx, gen) };
}

bool SkiAssetsSetModelDiffuseTexture(SkiAssetCache *cache, SkiAssetId model_id, SkiAssetId tex_id) {
    SkiModelAsset *m = SkiAssetsGetModel(cache, model_id);
    Texture2D *tex   = SkiAssetsGetTexture(cache, tex_id);
    if (!m || !tex) return false;
    if (cache->headless || m->model.materialCount <= 0) return true;

    m->model.materials[0].maps[MATERIAL_MAP_DIFFUSE].texture = *tex;
    m->diffuse_overridden = true;
    return true;
}

bool SkiAssetsIsValid(const SkiAssetCache *cache, SkiAssetId id) {
    return LookupSlotConst(cache, id) != NULL;
}

SkiAssetType SkiAssetsGetType(const SkiAssetCache *cache, SkiAssetId id) {
    const SkiAssetSlot *s = LookupSlotConst(cache, id);
    return s ? s->type : SKI_ASSET_NONE;
}

bool SkiAssetsUnload(SkiAssetCache *cache, SkiAssetId id) {
    SkiAssetSlot *s = LookupSlot(cache, id);
    if (!s) return false;
    FreeSlotResources(cache, s);
    return true;
}

void SkiAssetsUnloadScope(SkiAssetCache *cache, SkiAssetScope scope) {
    if (!cache) return;
    for (int i = 0; i < SKI_MAX_ASSETS; i++) {
        if (cache->slots[i].occupied && cache->slots[i].scope == scope) {
            FreeSlotResources(cache, &cache->slots[i]);
        }
    }
}

void SkiAssetsUnloadAll(SkiAssetCache *cache) {
    if (!cache) return;
    for (int i = 0; i < SKI_MAX_ASSETS; i++) {
        if (cache->slots[i].occupied) {
            FreeSlotResources(cache, &cache->slots[i]);
        }
    }
}

SkiModelAsset *SkiAssetsGetModel(SkiAssetCache *cache, SkiAssetId id) {
    SkiAssetSlot *s = LookupSlot(cache, id);
    if (!s || s->type != SKI_ASSET_MODEL) return NULL;
    return &s->u.model_data;
}

const SkiModelAsset *SkiAssetsGetModelConst(const SkiAssetCache *cache, SkiAssetId id) {
    const SkiAssetSlot *s = LookupSlotConst(cache, id);
    if (!s || s->type != SKI_ASSET_MODEL) return NULL;
    return &s->u.model_data;
}

Texture2D *SkiAssetsGetTexture(SkiAssetCache *cache, SkiAssetId id) {
    SkiAssetSlot *s = LookupSlot(cache, id);
    if (!s || s->type != SKI_ASSET_TEXTURE) return NULL;
    return &s->u.texture;
}

Font *SkiAssetsGetFont(SkiAssetCache *cache, SkiAssetId id) {
    SkiAssetSlot *s = LookupSlot(cache, id);
    if (!s || s->type != SKI_ASSET_FONT) return NULL;
    return &s->u.font_data.font;
}