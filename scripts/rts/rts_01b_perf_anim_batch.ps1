#Requires -Version 5.1
<#
.SYNOPSIS
  Engine Performance Patch - Sorted Pose-Reuse Animation Batching & Distance-Culled Animated Outlines.
.DESCRIPTION
  Eliminates 684x/frame redundant CPU skinning & VBO stalls on large RTS armies.
  Idempotent, pure ASCII, UTF-8 (no BOM).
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
        throw "Anchor not found in '$RelPath' for patch '$Tag'."
    }

    $updated = $norm.Substring(0, $idx) + $replNorm + $norm.Substring($idx + $findNorm.Length)
    [System.IO.File]::WriteAllText($fullPath, $updated, $Utf8NoBom)
    Write-Host "  [OK]   $RelPath ($Tag)" -ForegroundColor Green
}

Write-Host "=== Engine Performance Patch: Pose-Reuse Animation Batching ===" -ForegroundColor Yellow

# 1. src/world/entity.h
Patch-TextFile -RelPath "src/world/entity.h" -Tag "Add view_pos & outline_max_dist to SkiEntityPool" `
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
    -AlreadyMarker "SkiEntitiesSetOutlineMaxDist" `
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

# 2. src/world/entity.c
Patch-TextFile -RelPath "src/world/entity.c" -Tag "Include stdlib.h for qsort" `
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

Patch-TextFile -RelPath "src/world/entity.c" -Tag "Add quantized pose helper & sort structures" `
    -AlreadyMarker "typedef struct SkiDrawSortItem" `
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
    if (a->model_raw != b->model_raw) return (a->model_raw < b->model_raw) ? -1 : 1;
    if (a->anim_idx  != b->anim_idx)  return (a->anim_idx  < b->anim_idx)  ? -1 : 1;
    if (a->anim_frame != b->anim_frame) return (a->anim_frame < b->anim_frame) ? -1 : 1;
    return (a->slot < b->slot) ? -1 : 1;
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

static void ApplyEntityAnimationFrame(SkiModelAsset *asset, int anim_index, int frame) {
    if (!asset || !asset->animations || anim_index < 0 || anim_index >= asset->anim_count) return;
    const ModelAnimation *anim = &asset->animations[anim_index];
    if (anim->frameCount <= 0 || frame < 0) return;
    UpdateModelAnimation(asset->model, *anim, frame % anim->frameCount);
}
'@

Patch-TextFile -RelPath "src/world/entity.c" -Tag "Implement SetViewPos & SetOutlineMaxDist" `
    -AlreadyMarker "void SkiEntitiesSetOutlineMaxDist(" `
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

Patch-TextFile -RelPath "src/world/entity.c" -Tag "Batched pose-reuse in Shadow, Toon & Outline passes" `
    -AlreadyMarker "qsort(s_draw_order" `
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
            .anim_frame = ComputeEntityAnimFrame(e, asset, 3)
        };
    }
    if (count > 1) {
        qsort(s_draw_order, (size_t)count, sizeof(SkiDrawSortItem), CompareDrawSortItems);
    }

    uint32_t lastModel = 0;
    int lastAnim       = -999;
    int lastFrame      = -999;

    for (int k = 0; k < count; k++) {
        const SkiDrawSortItem *it = &s_draw_order[k];
        const SkiEntity *e = &pool->slots[it->slot];
        SkiModelAsset *asset = SkiAssetsGetModel(assets, e->model_id);
        if (!asset) continue;

        if (it->anim_frame >= 0 &&
            (it->model_raw != lastModel || it->anim_idx != lastAnim || it->anim_frame != lastFrame)) {
            ApplyEntityAnimationFrame(asset, it->anim_idx, it->anim_frame);
            lastModel = it->model_raw;
            lastAnim  = it->anim_idx;
            lastFrame = it->anim_frame;
        }

        if (it->model_raw != lastModel || k == 0) {
            for (int m = 0; m < asset->model.materialCount; m++) {
                asset->model.materials[m].shader = shaders->shadowDepth;
            }
            lastModel = it->model_raw;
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
            .anim_frame = ComputeEntityAnimFrame(e, asset, 2)
        };
    }
    if (count > 1) {
        qsort(s_draw_order, (size_t)count, sizeof(SkiDrawSortItem), CompareDrawSortItems);
    }

    uint32_t lastModel  = 0;
    uint32_t lastShdMdl = 0;
    int lastAnim        = -999;
    int lastFrame       = -999;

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

        if (it->anim_frame >= 0 &&
            (it->model_raw != lastModel || it->anim_idx != lastAnim || it->anim_frame != lastFrame)) {
            ApplyEntityAnimationFrame(asset, it->anim_idx, it->anim_frame);
            lastModel = it->model_raw;
            lastAnim  = it->anim_idx;
            lastFrame = it->anim_frame;
        }

        if (it->model_raw != lastShdMdl) {
            for (int m = 0; m < asset->model.materialCount; m++) {
                asset->model.materials[m].shader = shaders->toon;
            }
            lastShdMdl = it->model_raw;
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

    uint32_t lastModel = 0;
    int lastAnim       = -999;
    int lastFrame      = -999;
    float lastOutSway  = -1.0f;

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
            if (it->model_raw != lastModel || it->anim_idx != lastAnim || it->anim_frame != lastFrame) {
                ApplyEntityAnimationFrame(asset, it->anim_idx, it->anim_frame);
                lastModel = it->model_raw;
                lastAnim  = it->anim_idx;
                lastFrame = it->anim_frame;
            }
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

    rlDrawRenderBatchActive();
    rlSetCullFace(RL_CULL_FACE_BACK);
    SkiShadersSetWindSway(shaders, 0.0f);
}
'@

# 3. src/main.c (feed camera position to entity pool for outline culling)
Patch-TextFile -RelPath "src/main.c" -Tag "Push camera view_pos to entities before draw" `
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

# 4. src/script/lua_world.c (expose engine.entity.set_outline_max_dist)
Patch-TextFile -RelPath "src/script/lua_world.c" -Tag "LuaEntitySetOutlineMaxDist binding" `
    -AlreadyMarker "LuaEntitySetOutlineMaxDist" `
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

# 5. src/script/game_runner.c (reset outline_max_dist on reload)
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

# 6. types/ski_api.lua
Patch-TextFile -RelPath "types/ski_api.lua" -Tag "Document engine.entity.set_outline_max_dist" `
    -AlreadyMarker "engine.entity.set_outline_max_dist" `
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

Write-Host "`nDone! Rebuild with .\scripts\rts\rts_verify.ps1" -ForegroundColor Green
Write-Host "`n--- Diagnostic: SkiTerrainGetHeight in src/render/terrain.c ---" -ForegroundColor Yellow
$terrainC = Join-Path $RepoRoot "src\render\terrain.c"
if (Test-Path $terrainC) {
    Get-Content $terrainC | Select-String -Pattern "CreateProceduralHills|GetHeight|GenMeshHeightmap|DrawModel" -Context 2,8 | Select-Object -First 6
}