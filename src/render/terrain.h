#ifndef SKI_TERRAIN_H
#define SKI_TERRAIN_H

#include "raylib.h"
#include "core/handles.h"
#include "core/paths.h"
#include "render/shaders.h"
#include "render/assets.h"
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif
// Max samples per axis (254 * 254 = 64,516 vertices, safely within 16-bit Mesh indices)
#define SKI_TERRAIN_MAX_GRID 254

typedef enum SkiTerrainType {
    SKI_TERRAIN_NONE = 0,
    SKI_TERRAIN_FLAT,
    SKI_TERRAIN_HEIGHTMAP
} SkiTerrainType;

typedef struct SkiTerrain {
    bool headless;
    bool loaded;
    SkiTerrainType type;

    const SkiPaths *paths;
    const SkiShaderBundle *shaders;
    Shader default_shader;

    // World bounds: centered on X/Z in [-size.x/2, +size.x/2] x [-size.z/2, +size.z/2]
    Vector3 size;
    float base_y;
    Color tint;
    bool procedural_grass;
    float uv_tiling;

    // CPU height grid (kept in both windowed and --headless modes for grounding & physics)
    int grid_w;
    int grid_h;
    float *heights; // grid_w * grid_h world-space Y values

    // GPU mesh (unused in headless mode)
    Model model;
    bool diffuse_overridden;
} SkiTerrain;

SkiTerrain SkiTerrainInit(const SkiPaths *paths, const SkiShaderBundle *shaders,
                          Shader defaultShader, bool headless);
void SkiTerrainBindShaders(SkiTerrain *terrain, const SkiShaderBundle *shaders);

// Creators (automatically unload any previous terrain first)
bool SkiTerrainCreateFlat(SkiTerrain *terrain, float size_x, float size_z,
                          float base_y, Color tint);
bool SkiTerrainLoadHeightmap(SkiTerrain *terrain, const char *rel_img_path,
                             float size_x, float max_y, float size_z,
                             float base_y, Color tint);
bool SkiTerrainCreateProceduralHills(SkiTerrain *terrain, int grid_res,
                                     float size_x, float max_y, float size_z,
                                     float base_y, Color tint);

// Optional diffuse albedo texture from SkiAssetCache
bool SkiTerrainSetDiffuseTexture(SkiTerrain *terrain, SkiAssetCache *assets,
                                 SkiAssetId tex_id, bool keep_procedural_grass);

void SkiTerrainUnload(SkiTerrain *terrain);

// Fast CPU spatial queries (work identically in windowed and --headless modes)
bool SkiTerrainIsInside(const SkiTerrain *terrain, float x, float z);
float SkiTerrainGetHeight(const SkiTerrain *terrain, float x, float z);
Vector3 SkiTerrainGetNormal(const SkiTerrain *terrain, float x, float z);
bool SkiTerrainRaycast(const SkiTerrain *terrain, Ray ray, float max_dist,
                       Vector3 *out_hit, Vector3 *out_normal);

// Render passes
void SkiTerrainDrawShadowPass(SkiTerrain *terrain, const SkiShaderBundle *shaders);
void SkiTerrainDraw(SkiTerrain *terrain, const SkiShaderBundle *shaders);

#ifdef __cplusplus
}
#endif
#endif