# World Entities, GPU Skinning Batching & Jolt Physics

Covers `src/world/entity.h/.c`, `src/world/scene.h/.c`, `src/physics/physics.h`, and `src/physics/physics_jolt.cpp`.

## 1. Entity Pool (`src/world/entity.h/.c`)

* **Capacity & Handles:** Heap-allocated pool of `SKI_MAX_ENTITIES = 4096` `SkiEntity` slots with an O(1) `free_stack`, generational `SkiEntityId` handles, deferred `destroy_queue` flushed via `SkiEntitiesFlushDestroy()`, and `highest_used_slot` iteration bound.
* **Per-Entity State (`SkiEntity`):**
  * Transforms: `position`, `rotation` (Euler degrees), `prev_position`, `prev_rotation`, `scale`.
  * Material & VFX: `tint`, `spec_strength` (`0.24`), `spec_shininess` (`96.0`), `rim_strength` (`0.22`), `emissive` (`0.0..4.0`), `hit_flash` (`0.0..1.0`), `hit_flash_color`, `wind_sway` (`0.0..2.0`).
  * Animation: `anim_index` (`-1` = static/none), `anim_frame`, `anim_fps` (`30.0`), flags `SKI_ENTITY_ANIM_PLAYING` / `SKI_ENTITY_ANIM_LOOP`.
  * Links & tags: `model_id`, `body_id`, `tag`, `flags` (`VISIBLE`, `CAST_SHADOW`, `OUTLINE`, `PERSISTENT`).
* **Pool-Level Render State (`SkiEntityPool`):**
  * `float render_alpha` â€” fixed-step interpolation factor `[0..1]`, reset to `1.0f` on init/reload.
  * `Vector3 view_pos` â€” updated per frame via `SkiEntitiesSetViewPos()` for outline distance culling.
  * `float outline_max_dist` â€” `> 0` culls entity outlines beyond this world distance (`0` = unlimited, reset on reload).

### 144 Hz Transform Interpolation
* Before each fixed-step Jolt update in `main.c`, `SkiEntitiesSnapshotPrevTransforms(&entities)` copies `position -> prev_position` and `rotation -> prev_rotation`.
* After fixed ticks finish, `entities.render_alpha = Clamp(fixedAccum / fixedDt, 0.0f, 1.0f)`.
* `ComputeInterpolatedTransform()` interpolates entities that have a valid Jolt `body_id` (linear `Vector3Lerp` on position, `QuaternionSlerp` on rotation to avoid `-180/+180` Euler flips). Entities without physics bodies draw directly at their current transform (`alpha = 1.0`).
* Direct script teleports (`SkiEntitiesSetPosition`, `SkiEntitiesSetRotation`) snap `prev_position` / `prev_rotation` to match so instant aim turns and spawns never smear.
* `SkiEntitiesGetRenderPosition()` exposes the same interpolated position to `camera_ctrl.c`.

### GPU Skinning & Pose-Sorted Draw Batching
All three render passes (`SkiEntitiesDrawShadowPass`, `SkiEntitiesDrawToonPass`, `SkiEntitiesDrawOutlinePass`) batch animated armies to eliminate redundant bone updates and CPU VBO uploads:

1. **Collect & Sort:** Active drawable entities are collected into `static SkiDrawSortItem s_draw_order[SKI_MAX_ENTITIES]` and sorted via `qsort` by `(model_raw, anim_idx, anim_frame, slot)`.
   * *Frame Quantization:* `ComputeEntityAnimFrame()` quantizes `anim_frame` to step `2` in Shadow and Outline passes (halving pose switches for distant crowds) and step `1` in the Toon pass.
   * *Concurrency Note:* `s_draw_order` is a file-scope static buffer â€” safe for the current single-threaded render loop, but must move onto `SkiEntityPool` or a frame scratch buffer if multi-threaded rendering or multiple pools are added later.
2. **GPU vs. CPU Skinning Dispatch:**
   * `ModelSupportsGpuSkinning(asset)` returns `true` when `meshCount > 0`, `1 <= boneCount <= 128`, and at least one mesh has non-null `boneMatrices`.
   * `ApplyEntityAnimationPoseFast()` calls Raylib 5.5's **`UpdateModelAnimationBones()`** (uploads bone matrices to `boneMatrices[128]` on GPU with zero vertex buffer stall) when GPU skinning is supported, or falls back to CPU `UpdateModelAnimation()` otherwise.
   * Consecutive entities matching `(model_raw, anim_idx, anim_frame)` skip pose recomputation entirely.
3. **Uniform State Caching & Cleanup:**
   * `SkiShadersSetUseSkinning()`, `SkiShadersSetMaterialFinish()`, `SkiShadersSetEntityFx()`, and `SkiShadersSetWindSway()` are only pushed when values change between draws, and reset cleanly at the end of each pass.
4. **Animated Outlines & Distance Culling (`SkiEntitiesDrawOutlinePass`):**
   * Entities further than `outline_max_dist` from `pool->view_pos` are skipped before sorting.
   * Animated entities (`it->anim_frame >= 0`) render the posed `asset->model` with `shaders->outline` (so outlines track moving limbs instead of rest T-pose). Static entities render the welded smooth-normal `asset->outline_model` with `useSkinning = 0`.
   * *(Known optimization item: inside the animated outline loop, `asset->model.materials[m].shader` is still swapped to `shaders->outline` and restored to `shaders->toon` per entity rather than once per `model_raw` group.)*
5. **Desynchronized Regiment Animations:**
   * `SkiEntitiesPlayAnimationEx(pool, id, anim_index, loop, fps, start_frame)` lets Lua seed each soldier with a staggered `start_frame >= 0` (while `SkiEntitiesPlayAnimation` passes `-1.0f` to preserve existing frame on same-clip re-calls).

## 2. Scene & Overlay Manager (`src/world/scene.h/.c`)

* Deferred command queue (`SKI_MAX_PENDING_OPS`) processed once per frame via `SkiSceneProcessPending()`.
* Supports up to `SKI_MAX_SCENES` registered scenes and a stack of `SKI_MAX_OVERLAYS` overlays (`pauses_world = true | false`).
* Base scene switches exit overlays top-to-bottom, exit the current base scene, run `RunScopedCleanup()` (entities, physics, particles, terrain, scene-scoped assets), and enter the new scene.
* `SkiSceneDrawUI()` draws the base scene HUD first, then overlays bottom-to-top; only the topmost overlay receives `on_update()` when the world is paused.

## 3. Jolt Physics 5.5 Bridge (`physics.h`, `physics_jolt.cpp`)

All Jolt C++17 headers are encapsulated inside `src/physics/physics_jolt.cpp` behind the opaque `SkiPhysicsWorld *` C99 API.

* **Budgets:** `SKI_PHYSICS_MAX_BODIES = 4096`, `SKI_PHYSICS_MAX_EVENTS = 2048`, 16 MiB `TempAllocatorImpl`, auto-sized `JobSystemThreadPool` (clamped 1-8 worker threads), global ref-counted `JPH::Factory`.
* **Shapes (`SkiBodyShape`):** `SKI_SHAPE_BOX`, `SKI_SHAPE_SPHERE`, `SKI_SHAPE_CAPSULE`, `SKI_SHAPE_STATIC_MESH` (forced static, extracts triangles from `SkiModelAsset`).
* **Motion Types (`SkiBodyMotion`):** `SKI_BODY_STATIC`, `SKI_BODY_KINEMATIC`, `SKI_BODY_DYNAMIC`, `SKI_BODY_TRIGGER` (kinematic sensor with `mCollideKinematicVsNonDynamic = true`).
* **8 Object Layers (`SkiPhysicsLayer`):** `default`, `terrain`, `player`, `enemy`, `projectile`, `pickup`, `prop`, `trigger` â€” mapped to two BroadPhase layers (`NON_MOVING` for terrain, `MOVING` for everything else) and a symmetric runtime-configurable `SkiObjectLayerPairFilter` matrix.
* **LinearCast CCD:** Dynamic bodies support `desc.ccd = true` and runtime `SkiPhysicsSetCCD()` / `SkiPhysicsGetCCD()` (`JPH::EMotionQuality::LinearCast`) to prevent fast projectiles or dashes from tunneling thin geometry.
* **Entity Sync (`SkiPhysicsStep`):**
  1. Pre-step pushes script-modified entity positions/rotations into Jolt (applying `slot.offset`).
  2. Steps `physics_system.Update(fixed_dt, ...)`, buffering thread-safe `COLLISION_ENTER/EXIT` and `TRIGGER_ENTER/EXIT` events in `SkiContactListener` (deduplicated per body pair across subshapes).
  3. Post-step pulls simulated transforms back into `SkiEntity` (subtracting `slot.offset`; skipping rotation when `lock_rotation = true`).
* **Terrain Sync & Queries:** `SkiPhysicsSyncTerrain()` builds a `BoxShape` for flat terrain or a `MeshShape` matching `SkiTerrain`'s exact CCW triangle winding for heightmaps, then calls `OptimizeBroadPhase()`. `SkiPhysicsRaycast()` and `SkiPhysicsOverlapSphere()` support `SkiLayerMask` and `ignore_entity`.
* **RTS Scaling Note:** For large multi-regiment battles (100-250+ soldiers), avoid attaching Jolt rigid bodies to every individual soldier; drive soldier ground placement via `SkiTerrainGetHeight()` and reserve Jolt bodies for cover, projectiles, or coarse collision proxies.