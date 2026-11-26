#include "render/terrain.h"
#include "raymath.h"
#include "rlgl.h"
#include <math.h>
#include <stdio.h>
#include <string.h>

static bool ResolveHeightmapPath(const SkiPaths *paths, const char *rel_path, char *out_buf, size_t out_size) {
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

static inline float SampleGrid(const SkiTerrain *t, int ix, int iz) {
    if (ix < 0) ix = 0;
    if (ix >= t->grid_w) ix = t->grid_w - 1;
    if (iz < 0) iz = 0;
    if (iz >= t->grid_h) iz = t->grid_h - 1;
    return t->heights[iz * t->grid_w + ix];
}

// Builds a centered, smooth-normal, 16-bit indexed GPU mesh matching SkiTerrainGetHeight() exactly
static bool BuildHeightmapModel(SkiTerrain *t) {
    if (t->headless || !t->heights || t->grid_w < 2 || t->grid_h < 2) return true;

    int w = t->grid_w;
    int h = t->grid_h;
    int vertCount = w * h;
    int triCount  = (w - 1) * (h - 1) * 2;

    Mesh mesh = { 0 };
    mesh.vertexCount   = vertCount;
    mesh.triangleCount = triCount;
    mesh.vertices  = (float *)MemAlloc((unsigned int)(vertCount * 3) * sizeof(float));
    mesh.normals   = (float *)MemAlloc((unsigned int)(vertCount * 3) * sizeof(float));
    mesh.texcoords = (float *)MemAlloc((unsigned int)(vertCount * 2) * sizeof(float));
    mesh.indices   = (unsigned short *)MemAlloc((unsigned int)(triCount * 3) * sizeof(unsigned short));

    float halfX = t->size.x * 0.5f;
    float halfZ = t->size.z * 0.5f;
    float cellX = t->size.x / (float)(w - 1);
    float cellZ = t->size.z / (float)(h - 1);
    float uvScale = (t->uv_tiling > 0.0f) ? t->uv_tiling : 1.0f;

    for (int iz = 0; iz < h; iz++) {
        float vz = -halfZ + (float)iz * cellZ;
        float tv = ((float)iz / (float)(h - 1)) * uvScale;

        for (int ix = 0; ix < w; ix++) {
            int idx = iz * w + ix;
            float vx = -halfX + (float)ix * cellX;
            float vy = t->heights[idx];
            float tu = ((float)ix / (float)(w - 1)) * uvScale;

            mesh.vertices[idx * 3 + 0] = vx;
            mesh.vertices[idx * 3 + 1] = vy;
            mesh.vertices[idx * 3 + 2] = vz;

            mesh.texcoords[idx * 2 + 0] = tu;
            mesh.texcoords[idx * 2 + 1] = tv;

            // Central-difference smooth normal for clean cel-shaded slopes
            float hL = SampleGrid(t, ix - 1, iz);
            float hR = SampleGrid(t, ix + 1, iz);
            float hD = SampleGrid(t, ix, iz - 1);
            float hU = SampleGrid(t, ix, iz + 1);
            float dx = (ix == 0 || ix == w - 1) ? cellX : (2.0f * cellX);
            float dz = (iz == 0 || iz == h - 1) ? cellZ : (2.0f * cellZ);

            Vector3 n = Vector3Normalize((Vector3){ -(hR - hL) / dx, 1.0f, -(hU - hD) / dz });
            mesh.normals[idx * 3 + 0] = n.x;
            mesh.normals[idx * 3 + 1] = n.y;
            mesh.normals[idx * 3 + 2] = n.z;
        }
    }

    int k = 0;
    for (int iz = 0; iz < h - 1; iz++) {
        for (int ix = 0; ix < w - 1; ix++) {
            unsigned short v00 = (unsigned short)(iz * w + ix);
            unsigned short v10 = (unsigned short)(iz * w + (ix + 1));
            unsigned short v01 = (unsigned short)((iz + 1) * w + ix);
            unsigned short v11 = (unsigned short)((iz + 1) * w + (ix + 1));

            // CCW winding facing +Y (matches SkiTerrainGetHeight barycentric diagonal)
            mesh.indices[k++] = v00;
            mesh.indices[k++] = v01;
            mesh.indices[k++] = v10;

            mesh.indices[k++] = v10;
            mesh.indices[k++] = v01;
            mesh.indices[k++] = v11;
        }
    }

    UploadMesh(&mesh, false);
    t->model = LoadModelFromMesh(mesh);
    if (t->model.meshCount <= 0) return false;

    if (t->shaders && t->shaders->loaded) {
        t->model.materials[0].shader = t->shaders->toon;
    }
    return true;
}

SkiTerrain SkiTerrainInit(const SkiPaths *paths, const SkiShaderBundle *shaders,
                          Shader defaultShader, bool headless) {
    SkiTerrain terrain = { 0 };
    terrain.headless       = headless;
    terrain.paths          = paths;
    terrain.shaders        = shaders;
    terrain.default_shader = defaultShader;
    terrain.uv_tiling      = 1.0f;
    return terrain;
}

void SkiTerrainBindShaders(SkiTerrain *terrain, const SkiShaderBundle *shaders) {
    if (!terrain) return;
    terrain->shaders = shaders;
    if (terrain->headless || !terrain->loaded || !shaders || !shaders->loaded) return;
    if (terrain->model.meshCount > 0) {
        terrain->model.materials[0].shader = shaders->toon;
    }
}

bool SkiTerrainCreateFlat(SkiTerrain *terrain, float size_x, float size_z,
                          float base_y, Color tint) {
    if (!terrain) return false;
    SkiTerrainUnload(terrain);

    terrain->type             = SKI_TERRAIN_FLAT;
    terrain->size             = (Vector3){ fmaxf(size_x, 1.0f), 0.0f, fmaxf(size_z, 1.0f) };
    terrain->base_y           = base_y;
    terrain->tint             = tint;
    terrain->procedural_grass = true;
    terrain->uv_tiling        = 1.0f;

    if (!terrain->headless) {
        Mesh plane = GenMeshPlane(terrain->size.x, terrain->size.z, 1, 1);
        terrain->model = LoadModelFromMesh(plane);
        if (terrain->model.meshCount <= 0) return false;
        if (terrain->shaders && terrain->shaders->loaded) {
            terrain->model.materials[0].shader = terrain->shaders->toon;
        }
    }

    terrain->loaded = true;
    return true;
}

bool SkiTerrainLoadHeightmap(SkiTerrain *terrain, const char *rel_img_path,
                             float size_x, float max_y, float size_z,
                             float base_y, Color tint) {
    if (!terrain || !rel_img_path) return false;

    char full_path[SKI_PATH_MAX];
    if (!ResolveHeightmapPath(terrain->paths, rel_img_path, full_path, sizeof(full_path))) {
        TraceLog(LOG_WARNING, "SKI TERRAIN: Heightmap image not found: %s", rel_img_path);
        return false;
    }

    Image img = LoadImage(full_path);
    if (img.data == NULL || img.width < 2 || img.height < 2) {
        TraceLog(LOG_WARNING, "SKI TERRAIN: Failed to load heightmap image: %s", full_path);
        return false;
    }

    // Clamp grid resolution to stay safely within 16-bit Mesh index limits
    if (img.width > SKI_TERRAIN_MAX_GRID || img.height > SKI_TERRAIN_MAX_GRID) {
        int newW = (img.width > SKI_TERRAIN_MAX_GRID) ? SKI_TERRAIN_MAX_GRID : img.width;
        int newH = (img.height > SKI_TERRAIN_MAX_GRID) ? SKI_TERRAIN_MAX_GRID : img.height;
        ImageResize(&img, newW, newH);
    }

    SkiTerrainUnload(terrain);

    terrain->type             = SKI_TERRAIN_HEIGHTMAP;
    terrain->size             = (Vector3){ fmaxf(size_x, 1.0f), max_y, fmaxf(size_z, 1.0f) };
    terrain->base_y           = base_y;
    terrain->tint             = tint;
    terrain->procedural_grass = true;
    terrain->uv_tiling        = 1.0f;
    terrain->grid_w           = img.width;
    terrain->grid_h           = img.height;
    terrain->heights          = (float *)MemAlloc((unsigned int)(img.width * img.height) * sizeof(float));

    Color *pixels = LoadImageColors(img);
    for (int i = 0; i < img.width * img.height; i++) {
        float lum = (0.299f * pixels[i].r + 0.587f * pixels[i].g + 0.114f * pixels[i].b) / 255.0f;
        terrain->heights[i] = base_y + lum * max_y;
    }
    UnloadImageColors(pixels);
    UnloadImage(img);

    if (!BuildHeightmapModel(terrain)) {
        SkiTerrainUnload(terrain);
        return false;
    }

    terrain->loaded = true;
    TraceLog(LOG_INFO, "SKI TERRAIN: Loaded heightmap '%s' (%dx%d grid, %.1fx%.1fx%.1f)",
             rel_img_path, terrain->grid_w, terrain->grid_h, size_x, max_y, size_z);
    return true;
}

bool SkiTerrainCreateProceduralHills(SkiTerrain *terrain, int grid_res,
                                     float size_x, float max_y, float size_z,
                                     float base_y, Color tint) {
    if (!terrain) return false;
    if (grid_res < 4) grid_res = 4;
    if (grid_res > SKI_TERRAIN_MAX_GRID) grid_res = SKI_TERRAIN_MAX_GRID;

    SkiTerrainUnload(terrain);

    terrain->type             = SKI_TERRAIN_HEIGHTMAP;
    terrain->size             = (Vector3){ fmaxf(size_x, 1.0f), max_y, fmaxf(size_z, 1.0f) };
    terrain->base_y           = base_y;
    terrain->tint             = tint;
    terrain->procedural_grass = true;
    terrain->uv_tiling        = 1.0f;
    terrain->grid_w           = grid_res;
    terrain->grid_h           = grid_res;
    terrain->heights          = (float *)MemAlloc((unsigned int)(grid_res * grid_res) * sizeof(float));

    float halfX = terrain->size.x * 0.5f;
    float halfZ = terrain->size.z * 0.5f;

    for (int iz = 0; iz < grid_res; iz++) {
        float vz = -halfZ + ((float)iz / (float)(grid_res - 1)) * terrain->size.z;
        for (int ix = 0; ix < grid_res; ix++) {
            float vx = -halfX + ((float)ix / (float)(grid_res - 1)) * terrain->size.x;

            // Gentle rolling hills with a flatter central arena around (0, 0)
            float radial = sqrtf(vx * vx + vz * vz);
            float arenaBlend = Clamp((radial - 6.0f) / 14.0f, 0.0f, 1.0f);
            float h = (sinf(vx * 0.11f) * cosf(vz * 0.11f) * 0.55f
                     + sinf(vx * 0.23f + vz * 0.17f) * 0.25f
                     + 0.50f) * arenaBlend;

            terrain->heights[iz * grid_res + ix] = base_y + Clamp(h, 0.0f, 1.0f) * max_y;
        }
    }

    if (!BuildHeightmapModel(terrain)) {
        SkiTerrainUnload(terrain);
        return false;
    }

    terrain->loaded = true;
    return true;
}

bool SkiTerrainSetDiffuseTexture(SkiTerrain *terrain, SkiAssetCache *assets,
                                 SkiAssetId tex_id, bool keep_procedural_grass) {
    if (!terrain || !terrain->loaded || !assets) return false;
    Texture2D *tex = SkiAssetsGetTexture(assets, tex_id);
    if (!tex) return false;

    terrain->procedural_grass = keep_procedural_grass;
    if (terrain->headless || terrain->model.meshCount <= 0) return true;

    terrain->model.materials[0].maps[MATERIAL_MAP_DIFFUSE].texture = *tex;
    terrain->diffuse_overridden = true;
    return true;
}

void SkiTerrainUnload(SkiTerrain *terrain) {
    if (!terrain) return;

    if (!terrain->headless && terrain->model.meshCount > 0) {
        if (terrain->diffuse_overridden && terrain->model.materialCount > 0) {
            terrain->model.materials[0].maps[MATERIAL_MAP_DIFFUSE].texture.id = rlGetTextureIdDefault();
        }
        for (int i = 0; i < terrain->model.materialCount; i++) {
            terrain->model.materials[i].shader = terrain->default_shader;
        }
        UnloadModel(terrain->model);
        memset(&terrain->model, 0, sizeof(terrain->model));
    }

    if (terrain->heights != NULL) {
        MemFree(terrain->heights);
        terrain->heights = NULL;
    }

    terrain->loaded             = false;
    terrain->type               = SKI_TERRAIN_NONE;
    terrain->grid_w             = 0;
    terrain->grid_h             = 0;
    terrain->diffuse_overridden = false;
}

bool SkiTerrainIsInside(const SkiTerrain *terrain, float x, float z) {
    if (!terrain || !terrain->loaded) return false;
    float halfX = terrain->size.x * 0.5f;
    float halfZ = terrain->size.z * 0.5f;
    return (x >= -halfX && x <= halfX && z >= -halfZ && z <= halfZ);
}

float SkiTerrainGetHeight(const SkiTerrain *terrain, float x, float z) {
    if (!terrain || !terrain->loaded) return 0.0f;
    if (terrain->type == SKI_TERRAIN_FLAT || !terrain->heights || terrain->grid_w < 2 || terrain->grid_h < 2) {
        return terrain->base_y;
    }

    float halfX = terrain->size.x * 0.5f;
    float halfZ = terrain->size.z * 0.5f;

    float u = Clamp((x + halfX) / terrain->size.x, 0.0f, 1.0f);
    float v = Clamp((z + halfZ) / terrain->size.z, 0.0f, 1.0f);

    float gx = u * (float)(terrain->grid_w - 1);
    float gz = v * (float)(terrain->grid_h - 1);

    int ix = (int)floorf(gx);
    int iz = (int)floorf(gz);
    if (ix >= terrain->grid_w - 1) ix = terrain->grid_w - 2;
    if (iz >= terrain->grid_h - 1) iz = terrain->grid_h - 2;

    float fx = gx - (float)ix;
    float fz = gz - (float)iz;

    float h00 = SampleGrid(terrain, ix,     iz);
    float h10 = SampleGrid(terrain, ix + 1, iz);
    float h01 = SampleGrid(terrain, ix,     iz + 1);
    float h11 = SampleGrid(terrain, ix + 1, iz + 1);

    // Exact barycentric interpolation matching the GPU mesh triangle diagonal
    if (fx + fz <= 1.0f) {
        return h00 + fx * (h10 - h00) + fz * (h01 - h00);
    }
    return h11 + (1.0f - fx) * (h01 - h11) + (1.0f - fz) * (h10 - h11);
}

Vector3 SkiTerrainGetNormal(const SkiTerrain *terrain, float x, float z) {
    if (!terrain || !terrain->loaded || terrain->type != SKI_TERRAIN_HEIGHTMAP) {
        return (Vector3){ 0.0f, 1.0f, 0.0f };
    }

    float eps = fminf(terrain->size.x / (float)(terrain->grid_w - 1),
                      terrain->size.z / (float)(terrain->grid_h - 1)) * 0.5f;
    if (eps < 0.05f) eps = 0.05f;

    float hL = SkiTerrainGetHeight(terrain, x - eps, z);
    float hR = SkiTerrainGetHeight(terrain, x + eps, z);
    float hD = SkiTerrainGetHeight(terrain, x, z - eps);
    float hU = SkiTerrainGetHeight(terrain, x, z + eps);

    return Vector3Normalize((Vector3){ -(hR - hL) / (2.0f * eps), 1.0f, -(hU - hD) / (2.0f * eps) });
}

bool SkiTerrainRaycast(const SkiTerrain *terrain, Ray ray, float max_dist,
                       Vector3 *out_hit, Vector3 *out_normal) {
    if (!terrain || !terrain->loaded || max_dist <= 0.0f) return false;
    if (Vector3LengthSqr(ray.direction) < 1e-8f) return false;

    Vector3 dir = Vector3Normalize(ray.direction);

    // Exact analytical intersection for flat terrain
    if (terrain->type == SKI_TERRAIN_FLAT) {
        if (fabsf(dir.y) < 1e-6f) return false;
        float t = (terrain->base_y - ray.position.y) / dir.y;
        if (t < 0.0f || t > max_dist) return false;

        Vector3 hit = Vector3Add(ray.position, Vector3Scale(dir, t));
        if (!SkiTerrainIsInside(terrain, hit.x, hit.z)) return false;

        if (out_hit)    *out_hit = hit;
        if (out_normal) *out_normal = (Vector3){ 0.0f, 1.0f, 0.0f };
        return true;
    }

    // Coarse march + 8-step binary refinement for heightmap terrain
    float cell = fminf(terrain->size.x / (float)(terrain->grid_w - 1),
                       terrain->size.z / (float)(terrain->grid_h - 1));
    float step = fmaxf(cell * 0.5f, 0.25f);

    float prevT = 0.0f;
    for (float t = step; t <= max_dist; t += step) {
        Vector3 p = Vector3Add(ray.position, Vector3Scale(dir, t));
        if (SkiTerrainIsInside(terrain, p.x, p.z) && p.y <= SkiTerrainGetHeight(terrain, p.x, p.z)) {
            float lo = prevT;
            float hi = t;
            for (int iter = 0; iter < 8; iter++) {
                float mid = (lo + hi) * 0.5f;
                Vector3 mp = Vector3Add(ray.position, Vector3Scale(dir, mid));
                if (SkiTerrainIsInside(terrain, mp.x, mp.z) &&
                    mp.y <= SkiTerrainGetHeight(terrain, mp.x, mp.z)) {
                    hi = mid;
                } else {
                    lo = mid;
                }
            }

            Vector3 hit = Vector3Add(ray.position, Vector3Scale(dir, hi));
            hit.y = SkiTerrainGetHeight(terrain, hit.x, hit.z);
            if (out_hit)    *out_hit = hit;
            if (out_normal) *out_normal = SkiTerrainGetNormal(terrain, hit.x, hit.z);
            return true;
        }
        prevT = t;
    }

    return false;
}

void SkiTerrainDrawShadowPass(SkiTerrain *terrain, const SkiShaderBundle *shaders) {
    if (!terrain || terrain->headless || !terrain->loaded || !shaders || !shaders->loaded) return;
    // Flat planes don't cast shadows onto themselves; steep heightmap hills can
    if (terrain->type != SKI_TERRAIN_HEIGHTMAP || terrain->model.meshCount <= 0) return;

    terrain->model.materials[0].shader = shaders->shadowDepth;
    DrawModel(terrain->model, (Vector3){ 0.0f, 0.0f, 0.0f }, 1.0f, WHITE);
}

void SkiTerrainDraw(SkiTerrain *terrain, const SkiShaderBundle *shaders) {
    if (!terrain || terrain->headless || !terrain->loaded || !shaders || !shaders->loaded) return;
    if (terrain->model.meshCount <= 0) return;

    terrain->model.materials[0].shader = shaders->toon;
    SkiShadersSetMaterialFinish(shaders, 0.0f, 1.0f, 0.0f, terrain->procedural_grass ? 1 : 0);

    Vector3 pos = (terrain->type == SKI_TERRAIN_FLAT)
        ? (Vector3){ 0.0f, terrain->base_y, 0.0f }
        : (Vector3){ 0.0f, 0.0f, 0.0f };

    DrawModel(terrain->model, pos, 1.0f, terrain->tint);
}