#Requires -Version 5.1
<#
.SYNOPSIS
  Patch 01 - OpenGL 3.3 Hardware GPU Skinning, Pose-Sorted Batching & Outline Culling.
.DESCRIPTION
  Eliminates 3 FPS CPU-skinning VBO stalls using Raylib 5.5 UpdateModelAnimationBones + boneMatrices[128].
  Pure ASCII, UTF-8 (no BOM), idempotent, and self-healing over clean Phase 1C or partial previous runs.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
if (-not (Test-Path (Join-Path $RepoRoot "CMakeLists.txt"))) {
    throw "Expected ski_engine repo root at '$RepoRoot'."
}

$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Patch-TextFile {
    param(
        [Parameter(Mandatory)] [string] $RelPath,
        [Parameter(Mandatory)] [string] $Tag,
        [Parameter(Mandatory)] [string] $AlreadyMarker,
        [Parameter(Mandatory)] [string] $Find,
        [Parameter(Mandatory)] [string] $Replace
    )

    $fullPath = Join-Path $RepoRoot $RelPath
    if (-not (Test-Path $fullPath)) { throw "Missing file: $RelPath" }

    $norm = [System.IO.File]::ReadAllText($fullPath) -replace "`r`n", "`n"
    if ($norm.Contains($AlreadyMarker)) {
        Write-Host "  [SKIP] $RelPath ($Tag)" -ForegroundColor DarkGray
        return
    }

    $findNorm = $Find -replace "`r`n", "`n"
    $replNorm = $Replace -replace "`r`n", "`n"
    $idx = $norm.IndexOf($findNorm, [System.StringComparison]::Ordinal)
    if ($idx -lt 0) {
        throw "Anchor not found in '$RelPath' for patch '$Tag'. Aborting."
    }

    $updated = $norm.Substring(0, $idx) + $replNorm + $norm.Substring($idx + $findNorm.Length)
    [System.IO.File]::WriteAllText($fullPath, $updated, $Utf8NoBom)
    Write-Host "  [OK]   $RelPath ($Tag)" -ForegroundColor Green
}

function Write-TextFile {
    param(
        [Parameter(Mandatory)] [string] $RelPath,
        [Parameter(Mandatory)] [string] $Content
    )
    $fullPath = Join-Path $RepoRoot $RelPath
    $dir = Split-Path -Parent $fullPath
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $norm = ($Content -replace "`r`n", "`n").TrimStart("`n")
    [System.IO.File]::WriteAllText($fullPath, $norm, $Utf8NoBom)
    Write-Host "  [WRITE] $RelPath" -ForegroundColor Cyan
}

Write-Host "=== Patch 01: GPU Skinning + Pose-Sorted Batching + Outline Culling ===" -ForegroundColor Yellow

# -----------------------------------------------------------------------------
# 1. GLSL 330 Vertex Shaders (shadow_depth.vs, toon.vs, outline.vs)
# -----------------------------------------------------------------------------
Write-TextFile -RelPath "shaders/shadow_depth.vs" -Content @'
#version 330

#define MAX_BONE_NUM 128

in vec3 vertexPosition;
in vec2 vertexTexCoord;
in vec4 vertexBoneIds;
in vec4 vertexBoneWeights;

uniform mat4 mvp;
uniform int useSkinning;
uniform mat4 boneMatrices[MAX_BONE_NUM];

out vec2 fragTexCoord;

void main() {
    vec3 localPos = vertexPosition;
    if (useSkinning == 1) {
        int b0 = clamp(int(vertexBoneIds.x), 0, MAX_BONE_NUM - 1);
        int b1 = clamp(int(vertexBoneIds.y), 0, MAX_BONE_NUM - 1);
        int b2 = clamp(int(vertexBoneIds.z), 0, MAX_BONE_NUM - 1);
        int b3 = clamp(int(vertexBoneIds.w), 0, MAX_BONE_NUM - 1);
        vec4 w = vertexBoneWeights;
        float wSum = w.x + w.y + w.z + w.w;
        if (wSum > 0.0001) {
            w /= wSum;
            mat4 skinMat = w.x * boneMatrices[b0]
                         + w.y * boneMatrices[b1]
                         + w.z * boneMatrices[b2]
                         + w.w * boneMatrices[b3];
            localPos = (skinMat * vec4(localPos, 1.0)).xyz;
        }
    }
    fragTexCoord = vertexTexCoord;
    gl_Position  = mvp * vec4(localPos, 1.0);
}
'@

Write-TextFile -RelPath "shaders/toon.vs" -Content @'
#version 330

#define MAX_BONE_NUM 128

in vec3 vertexPosition;
in vec2 vertexTexCoord;
in vec3 vertexNormal;
in vec4 vertexColor;
in vec4 vertexBoneIds;
in vec4 vertexBoneWeights;

uniform mat4 mvp;
uniform mat4 matModel;
uniform mat4 matNormal;
uniform float time;
uniform float windSway;
uniform int useSkinning;
uniform mat4 boneMatrices[MAX_BONE_NUM];

out vec3 fragPosition;
out vec3 fragNormal;
out vec2 fragTexCoord;

void main() {
    vec3 localPos  = vertexPosition;
    vec3 localNorm = vertexNormal;

    if (useSkinning == 1) {
        int b0 = clamp(int(vertexBoneIds.x), 0, MAX_BONE_NUM - 1);
        int b1 = clamp(int(vertexBoneIds.y), 0, MAX_BONE_NUM - 1);
        int b2 = clamp(int(vertexBoneIds.z), 0, MAX_BONE_NUM - 1);
        int b3 = clamp(int(vertexBoneIds.w), 0, MAX_BONE_NUM - 1);
        vec4 w = vertexBoneWeights;
        float wSum = w.x + w.y + w.z + w.w;
        if (wSum > 0.0001) {
            w /= wSum;
            mat4 skinMat = w.x * boneMatrices[b0]
                         + w.y * boneMatrices[b1]
                         + w.z * boneMatrices[b2]
                         + w.w * boneMatrices[b3];
            localPos  = (skinMat * vec4(localPos, 1.0)).xyz;
            localNorm = normalize(mat3(skinMat) * localNorm);
        }
    }

    if (windSway > 0.0001) {
        vec3 objOrigin = vec3(matModel[3][0], matModel[3][1], matModel[3][2]);
        float phase = objOrigin.x * 0.37 + objOrigin.z * 0.53;
        float heightWeight = clamp(max(localPos.y, 0.0) * 0.45, 0.0, 2.5);
        float gust = sin(time * 2.1 + phase + localPos.y * 0.7) * 0.70
                   + sin(time * 4.7 + phase * 1.9 + localPos.x * 2.1) * 0.30;
        float sway = gust * windSway * heightWeight;
        localPos.x += sway;
        localPos.z += sway * 0.45;
    }

    vec4 worldPos = matModel * vec4(localPos, 1.0);
    fragPosition = worldPos.xyz;
    fragNormal   = normalize(mat3(matNormal) * localNorm);
    fragTexCoord = vertexTexCoord;
    gl_Position  = mvp * vec4(localPos, 1.0);
}
'@

Write-TextFile -RelPath "shaders/outline.vs" -Content @'
#version 330

#define MAX_BONE_NUM 128

in vec3 vertexPosition;
in vec3 vertexNormal;
in vec4 vertexBoneIds;
in vec4 vertexBoneWeights;

uniform mat4 mvp;
uniform mat4 matModel;
uniform vec3 viewPos;
uniform float outlineWidth;
uniform float time;
uniform float windSway;
uniform int useSkinning;
uniform mat4 boneMatrices[MAX_BONE_NUM];

out vec3 fragPosition;

void main() {
    vec3 localPos  = vertexPosition;
    vec3 localNorm = vertexNormal;

    if (useSkinning == 1) {
        int b0 = clamp(int(vertexBoneIds.x), 0, MAX_BONE_NUM - 1);
        int b1 = clamp(int(vertexBoneIds.y), 0, MAX_BONE_NUM - 1);
        int b2 = clamp(int(vertexBoneIds.z), 0, MAX_BONE_NUM - 1);
        int b3 = clamp(int(vertexBoneIds.w), 0, MAX_BONE_NUM - 1);
        vec4 w = vertexBoneWeights;
        float wSum = w.x + w.y + w.z + w.w;
        if (wSum > 0.0001) {
            w /= wSum;
            mat4 skinMat = w.x * boneMatrices[b0]
                         + w.y * boneMatrices[b1]
                         + w.z * boneMatrices[b2]
                         + w.w * boneMatrices[b3];
            localPos  = (skinMat * vec4(localPos, 1.0)).xyz;
            localNorm = normalize(mat3(skinMat) * localNorm);
        }
    }

    if (windSway > 0.0001) {
        vec3 objOrigin = vec3(matModel[3][0], matModel[3][1], matModel[3][2]);
        float phase = objOrigin.x * 0.37 + objOrigin.z * 0.53;
        float heightWeight = clamp(max(localPos.y, 0.0) * 0.45, 0.0, 2.5);
        float gust = sin(time * 2.1 + phase + localPos.y * 0.7) * 0.70
                   + sin(time * 4.7 + phase * 1.9 + localPos.x * 2.1) * 0.30;
        float sway = gust * windSway * heightWeight;
        localPos.x += sway;
        localPos.z += sway * 0.45;
    }

    vec4 worldPos = matModel * vec4(localPos, 1.0);
    fragPosition = worldPos.xyz;

    float dist = length(viewPos - worldPos.xyz);
    float distFade = 1.0 - smoothstep(26.0, 64.0, dist);
    float scale = outlineWidth * clamp(dist, 2.0, 26.0) * distFade;
    vec3 extrudedPos = localPos + normalize(localNorm) * scale;

    gl_Position = mvp * vec4(extrudedPos, 1.0);
}
'@

# -----------------------------------------------------------------------------
# 2. src/render/shaders.h & src/render/shaders.c
# -----------------------------------------------------------------------------
Patch-TextFile -RelPath "src/render/shaders.h" -Tag "Add skinning uniform locs" `
    -AlreadyMarker "int shadowUseSkinLoc;" `
    -Find @'
    SkiToonUniforms toonLoc;
    SkiSkyUniforms skyLoc;
    SkiOutlineUniforms outLoc;
    bool loaded;
} SkiShaderBundle;
'@ `
    -Replace @'
    SkiToonUniforms toonLoc;
    SkiSkyUniforms skyLoc;
    SkiOutlineUniforms outLoc;
    int shadowUseSkinLoc;
    int toonUseSkinLoc;
    int outUseSkinLoc;
    bool loaded;
} SkiShaderBundle;
'@

Patch-TextFile -RelPath "src/render/shaders.h" -Tag "Declare SkiShadersSetUseSkinning" `
    -AlreadyMarker "void SkiShadersSetUseSkinning(" `
    -Find @'
void SkiShadersSetWindSway(const SkiShaderBundle *b, float windSway);
'@ `
    -Replace @'
void SkiShadersSetWindSway(const SkiShaderBundle *b, float windSway);
void SkiShadersSetUseSkinning(const SkiShaderBundle *b, int useSkinning);
'@

Patch-TextFile -RelPath "src/render/shaders.c" -Tag "Helper BindSkinningLocations" `
    -AlreadyMarker "static void BindSkinningLocations(" `
    -Find @'
static bool IsCustomShaderCompiled(Shader s, Shader defaultShader) {
    return (s.id != 0 && s.id != defaultShader.id);
}
'@ `
    -Replace @'
static bool IsCustomShaderCompiled(Shader s, Shader defaultShader) {
    return (s.id != 0 && s.id != defaultShader.id);
}

static void BindSkinningLocations(Shader *sh, int *outUseSkinLoc) {
    int idLoc = GetShaderLocationAttrib(*sh, "vertexBoneIds");
    if (idLoc >= 0) sh->locs[SHADER_LOC_VERTEX_BONEIDS] = idLoc;
    int wtLoc = GetShaderLocationAttrib(*sh, "vertexBoneWeights");
    if (wtLoc >= 0) sh->locs[SHADER_LOC_VERTEX_BONEWEIGHTS] = wtLoc;
    int bmLoc = GetShaderLocation(*sh, "boneMatrices");
    if (bmLoc < 0) bmLoc = GetShaderLocation(*sh, "boneMatrices[0]");
    if (bmLoc >= 0) sh->locs[SHADER_LOC_BONE_MATRICES] = bmLoc;
    if (outUseSkinLoc) *outUseSkinLoc = GetShaderLocation(*sh, "useSkinning");
}
'@

Patch-TextFile -RelPath "src/render/shaders.c" -Tag "Wire skinning locs in SkiShadersReload" `
    -AlreadyMarker "BindSkinningLocations(&b->shadowDepth" `
    -Find @'
    b->toon.locs[SHADER_LOC_MATRIX_NORMAL] = GetShaderLocation(b->toon, "matNormal");
    b->toon.locs[SHADER_LOC_MAP_DIFFUSE]   = GetShaderLocation(b->toon, "texture0");
'@ `
    -Replace @'
    b->toon.locs[SHADER_LOC_MATRIX_NORMAL] = GetShaderLocation(b->toon, "matNormal");
    b->toon.locs[SHADER_LOC_MAP_DIFFUSE]   = GetShaderLocation(b->toon, "texture0");

    BindSkinningLocations(&b->shadowDepth, &b->shadowUseSkinLoc);
    BindSkinningLocations(&b->toon,        &b->toonUseSkinLoc);
    BindSkinningLocations(&b->outline,     &b->outUseSkinLoc);
'@

Patch-TextFile -RelPath "src/render/shaders.c" -Tag "Init useSkinning=0 in SkiShadersReload" `
    -AlreadyMarker "SkiShadersSetUseSkinning(b, 0);" `
    -Find @'
    SkiShadersSetWindSway(b, 0.0f);

    SetShaderValue(b->sky, b->skyLoc.horizonColor, horizonColor, SHADER_UNIFORM_VEC3);
'@ `
    -Replace @'
    SkiShadersSetWindSway(b, 0.0f);
    SkiShadersSetUseSkinning(b, 0);

    SetShaderValue(b->sky, b->skyLoc.horizonColor, horizonColor, SHADER_UNIFORM_VEC3);
'@

Patch-TextFile -RelPath "src/render/shaders.c" -Tag "Implement SkiShadersSetUseSkinning" `
    -AlreadyMarker "void SkiShadersSetUseSkinning(const SkiShaderBundle *b, int useSkinning)" `
    -Find @'
void SkiShadersBindExtraTextures(RenderTexture2D shadowMap, Texture2D toonRamp) {
'@ `
    -Replace @'
void SkiShadersSetUseSkinning(const SkiShaderBundle *b, int useSkinning) {
    if (!b || !b->loaded) return;
    if (b->shadowUseSkinLoc >= 0) {
        SetShaderValue(b->shadowDepth, b->shadowUseSkinLoc, &useSkinning, SHADER_UNIFORM_INT);
    }
    if (b->toonUseSkinLoc >= 0) {
        SetShaderValue(b->toon, b->toonUseSkinLoc, &useSkinning, SHADER_UNIFORM_INT);
    }
    if (b->outUseSkinLoc >= 0) {
        SetShaderValue(b->outline, b->outUseSkinLoc, &useSkinning, SHADER_UNIFORM_INT);
    }
}

void SkiShadersBindExtraTextures(RenderTexture2D shadowMap, Texture2D toonRamp) {
'@

# -----------------------------------------------------------------------------
# 3. src/world/entity.h & src/world/entity.c
# -----------------------------------------------------------------------------
Patch-TextFile -RelPath "src/world/entity.h" -Tag "Add view_pos & outline_max_dist" `
    -AlreadyMarker "float outline_max_dist;" `
    -Find @'
    int active_count;
    int highest_used_slot;         // Bounds iteration when pool is sparsely populated

    SkiEntityDestroyCallback on_destroy;
    void *on_destroy_user;
} SkiEntityPool;
'@ `
    -Replace @'
    int active_count;
    int highest_used_slot;         // Bounds iteration when pool is sparsely populated

    Vector3 view_pos;              // Camera world position for outline distance culling
    float outline_max_dist;        // >0 culls entity outlines beyond this distance (0 = unlimited)

    SkiEntityDestroyCallback on_destroy;
    void *on_destroy_user;
} SkiEntityPool;
'@

Patch-TextFile -RelPath "src/world/entity.h" -Tag "Declare SkiEntitiesSetViewPos & SetOutlineMaxDist" `
    -AlreadyMarker "void SkiEntitiesSetOutlineMaxDist(" `
    -Find @'
void SkiEntitiesSnapshotPrevTransforms(SkiEntityPool *pool);
Vector3 SkiEntitiesGetRenderPosition(const SkiEntityPool *pool, SkiEntityId id);
'@ `
    -Replace @'
void SkiEntitiesSnapshotPrevTransforms(SkiEntityPool *pool);
Vector3 SkiEntitiesGetRenderPosition(const SkiEntityPool *pool, SkiEntityId id);
void SkiEntitiesSetViewPos(SkiEntityPool *pool, Vector3 view_pos);
void SkiEntitiesSetOutlineMaxDist(SkiEntityPool *pool, float max_dist);
'@

Patch-TextFile -RelPath "src/world/entity.c" -Tag "Include stdlib.h" `
    -AlreadyMarker "#include <stdlib.h>" `
    -Find @'
#include <math.h>
#include <string.h>
'@ `
    -Replace @'
#include <math.h>
#include <stdlib.h>
#include <string.h>
'@

Patch-TextFile -RelPath "src/world/entity.c" -Tag "Pose sort + GPU bone-matrix helpers" `
    -AlreadyMarker "static int CompareDrawSortItems(" `
    -Find @'
static void ApplyEntityAnimationPose(const SkiEntity *e, SkiModelAsset *asset) {
    if (!asset || !asset->animations || asset->anim_count <= 0) return;
    if (e->anim_index < 0 || e->anim_index >= asset->anim_count) return;

    const ModelAnimation *anim = &asset->animations[e->anim_index];
    if (anim->frameCount <= 0) return;

    int frame = (int)e->anim_frame % anim->frameCount;
    if (frame < 0) frame += anim->frameCount;
    UpdateModelAnimation(asset->model, *anim, frame);
}
'@ `
    -Replace @'
typedef struct SkiDrawSortItem {
    int slot;
    uint32_t model_raw;
    int anim_idx;
    int anim_frame;
} SkiDrawSortItem;

static SkiDrawSortItem s_draw_order[SKI_MAX_ENTITIES];

static int CompareDrawSortItems(const void *pa, const void *pb) {
    const SkiDrawSortItem *a = (const SkiDrawSortItem *)pa;
    const SkiDrawSortItem *b = (const SkiDrawSortItem *)pb;
    if (a->model_raw  != b->model_raw)  return (a->model_raw  < b->model_raw)  ? -1 : 1;
    if (a->anim_idx   != b->anim_idx)   return (a->anim_idx   < b->anim_idx)   ? -1 : 1;
    if (a->anim_frame != b->anim_frame) return (a->anim_frame < b->anim_frame) ? -1 : 1;
    return (a->slot < b->slot) ? -1 : 1;
}

static bool ModelSupportsGpuSkinning(const SkiModelAsset *asset) {
    if (!asset || asset->model.meshCount <= 0) return false;
    if (asset->model.boneCount <= 0 || asset->model.boneCount > 128) return false;
    for (int m = 0; m < asset->model.meshCount; m++) {
        if (asset->model.meshes[m].boneMatrices != NULL) return true;
    }
    return false;
}

static int ComputeEntityAnimFrame(const SkiEntity *e, const SkiModelAsset *asset, int step) {
    if (!asset || !asset->animations || asset->anim_count <= 0) return -1;
    if (e->anim_index < 0 || e->anim_index >= asset->anim_count) return -1;
    int fc = asset->animations[e->anim_index].frameCount;
    if (fc <= 0) return -1;

    int frame = (int)e->anim_frame % fc;
    if (frame < 0) frame += fc;
    if (step > 1 && fc > step) {
        frame = (frame / step) * step;
    }
    return frame;
}

static bool ApplyEntityAnimationPoseFast(SkiModelAsset *asset, int anim_index, int frame) {
    if (!asset || !asset->animations || anim_index < 0 || anim_index >= asset->anim_count) return false;
    const ModelAnimation *anim = &asset->animations[anim_index];
    if (anim->frameCount <= 0 || frame < 0) return false;
    int f = frame % anim->frameCount;

    if (ModelSupportsGpuSkinning(asset)) {
        UpdateModelAnimationBones(asset->model, *anim, f);
        return true;
    }
    UpdateModelAnimation(asset->model, *anim, f);
    return false;
}
'@

Patch-TextFile -RelPath "src/world/entity.c" -Tag "Implement SetViewPos & SetOutlineMaxDist" `
    -AlreadyMarker "void SkiEntitiesSetOutlineMaxDist(SkiEntityPool *pool, float max_dist)" `
    -Find @'
Vector3 SkiEntitiesGetRenderPosition(const SkiEntityPool *pool, SkiEntityId id) {
    const SkiEntity *e = SkiEntitiesGetConst(pool, id);
    if (!e) return (Vector3){ 0.0f, 0.0f, 0.0f };
    if (!SKI_HANDLE_VALID(e->body_id) || pool->render_alpha >= 0.999f) {
        return e->position;
    }
    return Vector3Lerp(e->prev_position, e->position, Clamp(pool->render_alpha, 0.0f, 1.0f));
}
'@ `
    -Replace @'
Vector3 SkiEntitiesGetRenderPosition(const SkiEntityPool *pool, SkiEntityId id) {
    const SkiEntity *e = SkiEntitiesGetConst(pool, id);
    if (!e) return (Vector3){ 0.0f, 0.0f, 0.0f };
    if (!SKI_HANDLE_VALID(e->body_id) || pool->render_alpha >= 0.999f) {
        return e->position;
    }
    return Vector3Lerp(e->prev_position, e->position, Clamp(pool->render_alpha, 0.0f, 1.0f));
}

void SkiEntitiesSetViewPos(SkiEntityPool *pool, Vector3 view_pos) {
    if (!pool) return;
    pool->view_pos = view_pos;
}

void SkiEntitiesSetOutlineMaxDist(SkiEntityPool *pool, float max_dist) {
    if (!pool) return;
    pool->outline_max_dist = (max_dist > 0.0f) ? max_dist : 0.0f;
}
'@

Patch-TextFile -RelPath "src/world/entity.c" -Tag "GPU-skinned pose-sorted Shadow, Toon & Outline passes" `
    -AlreadyMarker "uint32_t lastPoseModel = 0;" `
    -Find @'
void SkiEntitiesDrawShadowPass(const SkiEntityPool *pool, SkiAssetCache *assets,
                               const SkiShaderBundle *shaders) {
    if (!pool || pool->headless || !pool->slots || !assets || !shaders || !shaders->loaded) return;

    for (int i = 0; i <= pool->highest_used_slot; i++) {
        const SkiEntity *e = &pool->slots[i];
        if (!e->occupied || e->pending_destroy) continue;
        if (!(e->flags & SKI_ENTITY_VISIBLE) || !(e->flags & SKI_ENTITY_CAST_SHADOW)) continue;

        SkiModelAsset *asset = SkiAssetsGetModel(assets, e->model_id);
        if (!asset || asset->model.meshCount <= 0) continue;

        ApplyEntityAnimationPose(e, asset);

        for (int m = 0; m < asset->model.materialCount; m++) {
            asset->model.materials[m].shader = shaders->shadowDepth;
        }

        Vector3 drawPos, axis;
        float angleDeg;
        ComputeInterpolatedTransform(pool, e, &drawPos, &axis, &angleDeg);
        DrawModelEx(asset->model, drawPos, axis, angleDeg, e->scale, WHITE);
    }
}

void SkiEntitiesDrawToonPass(const SkiEntityPool *pool, SkiAssetCache *assets,
                             const SkiShaderBundle *shaders) {
    if (!pool || pool->headless || !pool->slots || !assets || !shaders || !shaders->loaded) return;

    float lastSpec  = -1.0f;
    float lastShin  = -1.0f;
    float lastRim   = -1.0f;
    float lastEmis  = -1.0f;
    float lastFlash = -1.0f;
    float lastSway  = -1.0f;
    Vector3 lastFlashCol = { -1.0f, -1.0f, -1.0f };

    for (int i = 0; i <= pool->highest_used_slot; i++) {
        const SkiEntity *e = &pool->slots[i];
        if (!e->occupied || e->pending_destroy) continue;
        if (!(e->flags & SKI_ENTITY_VISIBLE)) continue;

        SkiModelAsset *asset = SkiAssetsGetModel(assets, e->model_id);
        if (!asset || asset->model.meshCount <= 0) continue;

        ApplyEntityAnimationPose(e, asset);

        for (int m = 0; m < asset->model.materialCount; m++) {
            asset->model.materials[m].shader = shaders->toon;
        }

        if (fabsf(e->spec_strength - lastSpec) > 1e-4f ||
            fabsf(e->spec_shininess - lastShin) > 1e-4f ||
            fabsf(e->rim_strength - lastRim) > 1e-4f) {
            SkiShadersSetMaterialFinish(shaders, e->spec_strength, e->spec_shininess, e->rim_strength, 0);
            lastSpec = e->spec_strength;
            lastShin = e->spec_shininess;
            lastRim  = e->rim_strength;
        }

        if (fabsf(e->emissive - lastEmis) > 1e-4f ||
            fabsf(e->hit_flash - lastFlash) > 1e-4f ||
            Vector3DistanceSqr(e->hit_flash_color, lastFlashCol) > 1e-5f) {
            SkiShadersSetEntityFx(shaders, e->emissive, e->hit_flash, e->hit_flash_color);
            lastEmis     = e->emissive;
            lastFlash    = e->hit_flash;
            lastFlashCol = e->hit_flash_color;
        }

        if (fabsf(e->wind_sway - lastSway) > 1e-4f) {
            SkiShadersSetWindSway(shaders, e->wind_sway);
            lastSway = e->wind_sway;
        }

        Vector3 drawPos, axis;
        float angleDeg;
        ComputeInterpolatedTransform(pool, e, &drawPos, &axis, &angleDeg);
        DrawModelEx(asset->model, drawPos, axis, angleDeg, e->scale, e->tint);
    }

    // Reset per-entity FX so subsequent toon particle draws stay unaffected
    SkiShadersSetEntityFx(shaders, 0.0f, 0.0f, (Vector3){ 1.0f, 1.0f, 1.0f });
    SkiShadersSetWindSway(shaders, 0.0f);
}

void SkiEntitiesDrawOutlinePass(const SkiEntityPool *pool, SkiAssetCache *assets,
                                const SkiShaderBundle *shaders, const SkiEnv *env) {
    if (!pool || pool->headless || !pool->slots || !assets || !shaders || !shaders->loaded) return;
    if (env && !env->outlines_enabled) return;

    bool batchStarted = false;
    float lastOutSway = -1.0f;

    for (int i = 0; i <= pool->highest_used_slot; i++) {
        const SkiEntity *e = &pool->slots[i];
        if (!e->occupied || e->pending_destroy) continue;
        if (!(e->flags & SKI_ENTITY_VISIBLE) || !(e->flags & SKI_ENTITY_OUTLINE)) continue;

        SkiModelAsset *asset = SkiAssetsGetModel(assets, e->model_id);
        if (!asset || !asset->has_outline) continue;

        bool useAnimatedModel = (asset->animations != NULL && asset->anim_count > 0 && e->anim_index >= 0);
        if (!useAnimatedModel && asset->outline_model.meshCount <= 0) continue;

        if (!batchStarted) {
            rlDrawRenderBatchActive();
            rlSetCullFace(RL_CULL_FACE_FRONT);
            batchStarted = true;
        }

        if (fabsf(e->wind_sway - lastOutSway) > 1e-4f) {
            SkiShadersSetWindSway(shaders, e->wind_sway);
            lastOutSway = e->wind_sway;
        }

        Vector3 drawPos, axis;
        float angleDeg;
        ComputeInterpolatedTransform(pool, e, &drawPos, &axis, &angleDeg);

        if (useAnimatedModel) {
            // Draw the CPU-skinned pose so outlines track moving limbs instead of rest T-pose
            ApplyEntityAnimationPose(e, asset);
            for (int m = 0; m < asset->model.materialCount; m++) {
                asset->model.materials[m].shader = shaders->outline;
            }
            DrawModelEx(asset->model, drawPos, axis, angleDeg, e->scale, e->tint);
            for (int m = 0; m < asset->model.materialCount; m++) {
                asset->model.materials[m].shader = shaders->toon;
            }
        } else {
            asset->outline_model.materials[0].shader = shaders->outline;
            DrawModelEx(asset->outline_model, drawPos, axis, angleDeg, e->scale, e->tint);
        }
    }

    if (batchStarted) {
        rlDrawRenderBatchActive();
        rlSetCullFace(RL_CULL_FACE_BACK);
        SkiShadersSetWindSway(shaders, 0.0f);
    }
}
'@ `
    -Replace @'
void SkiEntitiesDrawShadowPass(const SkiEntityPool *pool, SkiAssetCache *assets,
                               const SkiShaderBundle *shaders) {
    if (!pool || pool->headless || !pool->slots || !assets || !shaders || !shaders->loaded) return;

    int count = 0;
    for (int i = 0; i <= pool->highest_used_slot; i++) {
        const SkiEntity *e = &pool->slots[i];
        if (!e->occupied || e->pending_destroy) continue;
        if (!(e->flags & SKI_ENTITY_VISIBLE) || !(e->flags & SKI_ENTITY_CAST_SHADOW)) continue;

        const SkiModelAsset *asset = SkiAssetsGetModelConst(assets, e->model_id);
        if (!asset || asset->model.meshCount <= 0) continue;

        s_draw_order[count++] = (SkiDrawSortItem){
            .slot       = i,
            .model_raw  = e->model_id.raw,
            .anim_idx   = e->anim_index,
            .anim_frame = ComputeEntityAnimFrame(e, asset, 2)
        };
    }
    if (count > 1) {
        qsort(s_draw_order, (size_t)count, sizeof(SkiDrawSortItem), CompareDrawSortItems);
    }

    uint32_t lastPoseModel = 0;
    uint32_t lastShdModel  = 0;
    int lastAnim           = -999;
    int lastFrame          = -999;
    int lastSkinFlag       = -1;

    for (int k = 0; k < count; k++) {
        const SkiDrawSortItem *it = &s_draw_order[k];
        const SkiEntity *e = &pool->slots[it->slot];
        SkiModelAsset *asset = SkiAssetsGetModel(assets, e->model_id);
        if (!asset) continue;

        int useSkin = 0;
        if (it->anim_frame >= 0) {
            if (it->model_raw != lastPoseModel || it->anim_idx != lastAnim || it->anim_frame != lastFrame) {
                useSkin = ApplyEntityAnimationPoseFast(asset, it->anim_idx, it->anim_frame) ? 1 : 0;
                lastPoseModel = it->model_raw;
                lastAnim      = it->anim_idx;
                lastFrame     = it->anim_frame;
            } else {
                useSkin = ModelSupportsGpuSkinning(asset) ? 1 : 0;
            }
        }

        if (useSkin != lastSkinFlag) {
            SkiShadersSetUseSkinning(shaders, useSkin);
            lastSkinFlag = useSkin;
        }

        if (it->model_raw != lastShdModel) {
            for (int m = 0; m < asset->model.materialCount; m++) {
                asset->model.materials[m].shader = shaders->shadowDepth;
            }
            lastShdModel = it->model_raw;
        }

        Vector3 drawPos, axis;
        float angleDeg;
        ComputeInterpolatedTransform(pool, e, &drawPos, &axis, &angleDeg);
        DrawModelEx(asset->model, drawPos, axis, angleDeg, e->scale, WHITE);
    }

    SkiShadersSetUseSkinning(shaders, 0);
}

void SkiEntitiesDrawToonPass(const SkiEntityPool *pool, SkiAssetCache *assets,
                             const SkiShaderBundle *shaders) {
    if (!pool || pool->headless || !pool->slots || !assets || !shaders || !shaders->loaded) return;

    int count = 0;
    for (int i = 0; i <= pool->highest_used_slot; i++) {
        const SkiEntity *e = &pool->slots[i];
        if (!e->occupied || e->pending_destroy) continue;
        if (!(e->flags & SKI_ENTITY_VISIBLE)) continue;

        const SkiModelAsset *asset = SkiAssetsGetModelConst(assets, e->model_id);
        if (!asset || asset->model.meshCount <= 0) continue;

        s_draw_order[count++] = (SkiDrawSortItem){
            .slot       = i,
            .model_raw  = e->model_id.raw,
            .anim_idx   = e->anim_index,
            .anim_frame = ComputeEntityAnimFrame(e, asset, 1)
        };
    }
    if (count > 1) {
        qsort(s_draw_order, (size_t)count, sizeof(SkiDrawSortItem), CompareDrawSortItems);
    }

    uint32_t lastPoseModel = 0;
    uint32_t lastShdModel  = 0;
    int lastAnim           = -999;
    int lastFrame          = -999;
    int lastSkinFlag       = -1;

    float lastSpec  = -1.0f;
    float lastShin  = -1.0f;
    float lastRim   = -1.0f;
    float lastEmis  = -1.0f;
    float lastFlash = -1.0f;
    float lastSway  = -1.0f;
    Vector3 lastFlashCol = { -1.0f, -1.0f, -1.0f };

    for (int k = 0; k < count; k++) {
        const SkiDrawSortItem *it = &s_draw_order[k];
        const SkiEntity *e = &pool->slots[it->slot];
        SkiModelAsset *asset = SkiAssetsGetModel(assets, e->model_id);
        if (!asset) continue;

        int useSkin = 0;
        if (it->anim_frame >= 0) {
            if (it->model_raw != lastPoseModel || it->anim_idx != lastAnim || it->anim_frame != lastFrame) {
                useSkin = ApplyEntityAnimationPoseFast(asset, it->anim_idx, it->anim_frame) ? 1 : 0;
                lastPoseModel = it->model_raw;
                lastAnim      = it->anim_idx;
                lastFrame     = it->anim_frame;
            } else {
                useSkin = ModelSupportsGpuSkinning(asset) ? 1 : 0;
            }
        }

        if (useSkin != lastSkinFlag) {
            SkiShadersSetUseSkinning(shaders, useSkin);
            lastSkinFlag = useSkin;
        }

        if (it->model_raw != lastShdModel) {
            for (int m = 0; m < asset->model.materialCount; m++) {
                asset->model.materials[m].shader = shaders->toon;
            }
            lastShdModel = it->model_raw;
        }

        if (fabsf(e->spec_strength - lastSpec) > 1e-4f ||
            fabsf(e->spec_shininess - lastShin) > 1e-4f ||
            fabsf(e->rim_strength - lastRim) > 1e-4f) {
            SkiShadersSetMaterialFinish(shaders, e->spec_strength, e->spec_shininess, e->rim_strength, 0);
            lastSpec = e->spec_strength;
            lastShin = e->spec_shininess;
            lastRim  = e->rim_strength;
        }

        if (fabsf(e->emissive - lastEmis) > 1e-4f ||
            fabsf(e->hit_flash - lastFlash) > 1e-4f ||
            Vector3DistanceSqr(e->hit_flash_color, lastFlashCol) > 1e-5f) {
            SkiShadersSetEntityFx(shaders, e->emissive, e->hit_flash, e->hit_flash_color);
            lastEmis     = e->emissive;
            lastFlash    = e->hit_flash;
            lastFlashCol = e->hit_flash_color;
        }

        if (fabsf(e->wind_sway - lastSway) > 1e-4f) {
            SkiShadersSetWindSway(shaders, e->wind_sway);
            lastSway = e->wind_sway;
        }

        Vector3 drawPos, axis;
        float angleDeg;
        ComputeInterpolatedTransform(pool, e, &drawPos, &axis, &angleDeg);
        DrawModelEx(asset->model, drawPos, axis, angleDeg, e->scale, e->tint);
    }

    SkiShadersSetEntityFx(shaders, 0.0f, 0.0f, (Vector3){ 1.0f, 1.0f, 1.0f });
    SkiShadersSetWindSway(shaders, 0.0f);
    SkiShadersSetUseSkinning(shaders, 0);
}

void SkiEntitiesDrawOutlinePass(const SkiEntityPool *pool, SkiAssetCache *assets,
                                const SkiShaderBundle *shaders, const SkiEnv *env) {
    if (!pool || pool->headless || !pool->slots || !assets || !shaders || !shaders->loaded) return;
    if (env && !env->outlines_enabled) return;

    float maxDistSq = (pool->outline_max_dist > 0.0f)
        ? (pool->outline_max_dist * pool->outline_max_dist)
        : 0.0f;

    int count = 0;
    for (int i = 0; i <= pool->highest_used_slot; i++) {
        const SkiEntity *e = &pool->slots[i];
        if (!e->occupied || e->pending_destroy) continue;
        if (!(e->flags & SKI_ENTITY_VISIBLE) || !(e->flags & SKI_ENTITY_OUTLINE)) continue;

        if (maxDistSq > 0.0f && Vector3DistanceSqr(e->position, pool->view_pos) > maxDistSq) {
            continue;
        }

        const SkiModelAsset *asset = SkiAssetsGetModelConst(assets, e->model_id);
        if (!asset || !asset->has_outline) continue;

        int qFrame = ComputeEntityAnimFrame(e, asset, 2);
        if (qFrame < 0 && asset->outline_model.meshCount <= 0) continue;

        s_draw_order[count++] = (SkiDrawSortItem){
            .slot       = i,
            .model_raw  = e->model_id.raw,
            .anim_idx   = e->anim_index,
            .anim_frame = qFrame
        };
    }
    if (count == 0) return;

    if (count > 1) {
        qsort(s_draw_order, (size_t)count, sizeof(SkiDrawSortItem), CompareDrawSortItems);
    }

    rlDrawRenderBatchActive();
    rlSetCullFace(RL_CULL_FACE_FRONT);

    uint32_t lastPoseModel = 0;
    int lastAnim           = -999;
    int lastFrame          = -999;
    int lastSkinFlag       = -1;
    float lastOutSway      = -1.0f;

    for (int k = 0; k < count; k++) {
        const SkiDrawSortItem *it = &s_draw_order[k];
        const SkiEntity *e = &pool->slots[it->slot];
        SkiModelAsset *asset = SkiAssetsGetModel(assets, e->model_id);
        if (!asset) continue;

        if (fabsf(e->wind_sway - lastOutSway) > 1e-4f) {
            SkiShadersSetWindSway(shaders, e->wind_sway);
            lastOutSway = e->wind_sway;
        }

        Vector3 drawPos, axis;
        float angleDeg;
        ComputeInterpolatedTransform(pool, e, &drawPos, &axis, &angleDeg);

        if (it->anim_frame >= 0) {
            int useSkin = 0;
            if (it->model_raw != lastPoseModel || it->anim_idx != lastAnim || it->anim_frame != lastFrame) {
                useSkin = ApplyEntityAnimationPoseFast(asset, it->anim_idx, it->anim_frame) ? 1 : 0;
                lastPoseModel = it->model_raw;
                lastAnim      = it->anim_idx;
                lastFrame     = it->anim_frame;
            } else {
                useSkin = ModelSupportsGpuSkinning(asset) ? 1 : 0;
            }
            if (useSkin != lastSkinFlag) {
                SkiShadersSetUseSkinning(shaders, useSkin);
                lastSkinFlag = useSkin;
            }
            for (int m = 0; m < asset->model.materialCount; m++) {
                asset->model.materials[m].shader = shaders->outline;
            }
            DrawModelEx(asset->model, drawPos, axis, angleDeg, e->scale, e->tint);
            for (int m = 0; m < asset->model.materialCount; m++) {
                asset->model.materials[m].shader = shaders->toon;
            }
        } else {
            if (lastSkinFlag != 0) {
                SkiShadersSetUseSkinning(shaders, 0);
                lastSkinFlag = 0;
            }
            asset->outline_model.materials[0].shader = shaders->outline;
            DrawModelEx(asset->outline_model, drawPos, axis, angleDeg, e->scale, e->tint);
        }
    }

    rlDrawRenderBatchActive();
    rlSetCullFace(RL_CULL_FACE_BACK);
    SkiShadersSetWindSway(shaders, 0.0f);
    SkiShadersSetUseSkinning(shaders, 0);
}
'@

# -----------------------------------------------------------------------------
# 4. src/main.c, src/script/lua_world.c, src/script/game_runner.c, types/ski_api.lua
# -----------------------------------------------------------------------------
Patch-TextFile -RelPath "src/main.c" -Tag "Push camera view_pos to entities" `
    -AlreadyMarker "SkiEntitiesSetViewPos(&entities, renderCam.position);" `
    -Find @'
        BeginDrawing();
            ClearBackground(SkiEnvGetClearColor(&env));
            SkiEnvPushUniforms(&env, &shaders, renderCam.position, lightVP);
'@ `
    -Replace @'
        SkiEntitiesSetViewPos(&entities, renderCam.position);

        BeginDrawing();
            ClearBackground(SkiEnvGetClearColor(&env));
            SkiEnvPushUniforms(&env, &shaders, renderCam.position, lightVP);
'@

Patch-TextFile -RelPath "src/script/lua_world.c" -Tag "LuaEntitySetOutlineMaxDist" `
    -AlreadyMarker "static int LuaEntitySetOutlineMaxDist(" `
    -Find @'
// engine.entity.set_wind_sway(id, amount) -> bool
static int LuaEntitySetWindSway(lua_State *L) {
'@ `
    -Replace @'
// engine.entity.set_outline_max_dist(max_dist)
static int LuaEntitySetOutlineMaxDist(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->entities) return luaL_error(L, "engine.entity unavailable");
    SkiEntitiesSetOutlineMaxDist(ctx->entities, (float)luaL_checknumber(L, 1));
    return 0;
}

// engine.entity.set_wind_sway(id, amount) -> bool
static int LuaEntitySetWindSway(lua_State *L) {
'@

Patch-TextFile -RelPath "src/script/lua_world.c" -Tag "Register set_outline_max_dist" `
    -AlreadyMarker '"set_outline_max_dist"' `
    -Find @'
        { "set_wind_sway",       LuaEntitySetWindSway },
'@ `
    -Replace @'
        { "set_wind_sway",        LuaEntitySetWindSway },
        { "set_outline_max_dist", LuaEntitySetOutlineMaxDist },
'@

Patch-TextFile -RelPath "src/script/game_runner.c" -Tag "Reset outline_max_dist on reload" `
    -AlreadyMarker "SkiEntitiesSetOutlineMaxDist(ctx->entities, 0.0f);" `
    -Find @'
    if (ctx->entities) {
        ctx->entities->render_alpha = 1.0f;
        SkiEntitiesClearAll(ctx->entities);
        SkiEntitiesFlushDestroy(ctx->entities);
    }
'@ `
    -Replace @'
    if (ctx->entities) {
        ctx->entities->render_alpha = 1.0f;
        SkiEntitiesSetOutlineMaxDist(ctx->entities, 0.0f);
        SkiEntitiesClearAll(ctx->entities);
        SkiEntitiesFlushDestroy(ctx->entities);
    }
'@

Patch-TextFile -RelPath "types/ski_api.lua" -Tag "Document set_outline_max_dist" `
    -AlreadyMarker "function engine.entity.set_outline_max_dist(" `
    -Find @'
---@param id SkiEntityId
---@param amount number 0.0 - 2.0 vertex wind sway amplitude (trees/banners)
---@return boolean
function engine.entity.set_wind_sway(id, amount) end
'@ `
    -Replace @'
---@param id SkiEntityId
---@param amount number 0.0 - 2.0 vertex wind sway amplitude (trees/banners)
---@return boolean
function engine.entity.set_wind_sway(id, amount) end

---Culls entity inverted-hull outlines beyond max_dist world units (0 = unlimited).
---@param max_dist number
function engine.entity.set_outline_max_dist(max_dist) end
'@

Write-Host "`nPatch 01 complete! Next: run .\scripts\rts\rts_verify.ps1" -ForegroundColor Green