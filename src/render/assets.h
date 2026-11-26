#ifndef SKI_ASSETS_H
#define SKI_ASSETS_H

#include "raylib.h"
#include "core/handles.h"
#include "core/paths.h"
#include "render/shaders.h"
#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define SKI_MAX_ASSETS 512

typedef enum SkiAssetType {
    SKI_ASSET_NONE = 0,
    SKI_ASSET_MODEL,
    SKI_ASSET_TEXTURE,
    SKI_ASSET_FONT
} SkiAssetType;

typedef enum SkiAssetScope {
    SKI_ASSET_SCOPE_SCENE = 0,
    SKI_ASSET_SCOPE_PERSISTENT
} SkiAssetScope;

typedef enum SkiPrimitiveShape {
    SKI_PRIM_CUBE = 0,
    SKI_PRIM_SPHERE,
    SKI_PRIM_CYLINDER,
    SKI_PRIM_CONE,
    SKI_PRIM_TORUS,
    SKI_PRIM_KNOT,
    SKI_PRIM_PLANE
} SkiPrimitiveShape;

// Bitflags for UTF-8 font glyph packing
typedef enum SkiFontCharsetFlags {
    SKI_CHARSET_ASCII     = 1u << 0, // Basic ASCII 0x20..0x7E (always included)
    SKI_CHARSET_LATIN_EXT = 1u << 1, // Latin-1 Supplement + common punctuation
    SKI_CHARSET_ARABIC    = 1u << 2  // Arabic block + Presentation Forms-B
} SkiFontCharsetFlags;

typedef struct SkiPrimitiveDesc {
    SkiPrimitiveShape shape;
    float a;      // cube: width  | sphere: radius | cyl/cone: radius | torus: radius | knot: radius | plane: width
    float b;      // cube: height | cyl/cone: height | torus: size | knot: size | plane: length
    float c;      // cube: length
    int seg_a;    // sphere: rings  | cyl/cone: slices | torus/knot: radSeg | plane: resX
    int seg_b;    // sphere: slices | torus/knot: sides | plane: resZ
} SkiPrimitiveDesc;

typedef struct SkiModelLoadOpts {
    SkiAssetScope scope;
    bool build_outline;
    bool load_animations;
} SkiModelLoadOpts;

typedef struct SkiModelAsset {
    Model model;
    Model outline_model;
    bool has_outline;
    bool diffuse_overridden;
    ModelAnimation *animations;
    int anim_count;
    BoundingBox local_bounds;
} SkiModelAsset;

typedef struct SkiAssetSlot {
    bool occupied;
    uint16_t generation;
    SkiAssetType type;
    SkiAssetScope scope;
    int ref_count;
    char key[SKI_PATH_MAX];

    union {
        SkiModelAsset model_data;
        Texture2D texture;
        struct {
            Font font;
            int font_size;
            uint32_t charset_flags;
        } font_data;
    } u;
} SkiAssetSlot;

typedef struct SkiAssetCache {
    bool headless;
    const SkiPaths *paths;
    const SkiShaderBundle *shaders;
    Shader default_shader;

    SkiAssetSlot slots[SKI_MAX_ASSETS];
    int active_count;
    int model_count;
    int texture_count;
    int font_count;
} SkiAssetCache;

SkiAssetCache SkiAssetsInit(const SkiPaths *paths, const SkiShaderBundle *shaders,
                            Shader defaultShader, bool headless);
void SkiAssetsBindShaders(SkiAssetCache *cache, const SkiShaderBundle *shaders);

// Cached loaders (return SKI_INVALID_ASSET on failure)
SkiAssetId SkiAssetsLoadModel(SkiAssetCache *cache, const char *rel_path, SkiModelLoadOpts opts);
SkiAssetId SkiAssetsLoadPrimitive(SkiAssetCache *cache, SkiPrimitiveDesc desc, SkiModelLoadOpts opts);
SkiAssetId SkiAssetsLoadTexture(SkiAssetCache *cache, const char *rel_path,
                                SkiAssetScope scope, bool bilinear);
SkiAssetId SkiAssetsLoadFont(SkiAssetCache *cache, const char *rel_path, int font_size,
                             uint32_t charset_flags, SkiAssetScope scope);

// Attaches a cached texture to a model's primary diffuse map without causing unload double-free
bool SkiAssetsSetModelDiffuseTexture(SkiAssetCache *cache, SkiAssetId model_id, SkiAssetId tex_id);

// Lifetime & validation
bool SkiAssetsIsValid(const SkiAssetCache *cache, SkiAssetId id);
SkiAssetType SkiAssetsGetType(const SkiAssetCache *cache, SkiAssetId id);
bool SkiAssetsUnload(SkiAssetCache *cache, SkiAssetId id);
void SkiAssetsUnloadScope(SkiAssetCache *cache, SkiAssetScope scope);
void SkiAssetsUnloadAll(SkiAssetCache *cache);

// Safe accessors (return NULL if handle is stale or wrong type)
SkiModelAsset *SkiAssetsGetModel(SkiAssetCache *cache, SkiAssetId id);
const SkiModelAsset *SkiAssetsGetModelConst(const SkiAssetCache *cache, SkiAssetId id);
Texture2D *SkiAssetsGetTexture(SkiAssetCache *cache, SkiAssetId id);
Font *SkiAssetsGetFont(SkiAssetCache *cache, SkiAssetId id);

#ifdef __cplusplus
}
#endif

#endif