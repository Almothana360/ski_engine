# World Entities, Scene Stack & Jolt Physics (`src/world/`, `src/physics/`)

---

## 1. Entity Pool (`src/world/entity.h`, `entity.c`)

`SkiEntityPool` stores up to `SKI_MAX_ENTITIES = 4096` entities in heap-allocated contiguous arrays (`slots`, O(1) `free_stack`, and `destroy_queue`) with `highest_used_slot` bounding per-frame iteration.

### Flags & Defaults (`SkiEntityFlags`)
| Flag | Bit | Meaning |
|---|---|---|
| `SKI_ENTITY_VISIBLE` | `1 << 0` | Rendered in toon pass |
| `SKI_ENTITY_CAST_SHADOW` | `1 << 1` | Rendered in shadow depth pass |
| `SKI_ENTITY_OUTLINE` | `1 << 2` | Rendered in inverted-hull outline pass |
| `SKI_ENTITY_PERSISTENT` | `1 << 3` | Survives `SkiEntitiesClearScene()` on scene transitions |
| `SKI_ENTITY_ANIM_PLAYING` | `1 << 4` | Advances `anim_frame` during `SkiEntitiesUpdateAnimations()` |
| `SKI_ENTITY_ANIM_LOOP` | `1 << 5` | Wraps animation frame count cleanly |

* Spawning with `flags == 0` applies `VISIBLE | CAST_SHADOW | OUTLINE`.
* Default toon finish: `spec_strength = 0.24f`, `spec_shininess = 96.0f`, `rim_strength = 0.22f`.
* Rotations are stored as Euler degrees `(pitch X, yaw Y, roll Z)`.

### Deferred Destruction & Physics Auto-Detach
1. `SkiEntitiesDestroy(pool, id)` immediately marks `slot->pending_destroy = true` and appends `id` to `destroy_queue`. `SkiEntitiesIsValid` / `SkiEntitiesGet` immediately treat the handle as invalid.
2. At the end of the frame, `SkiEntitiesFlushDestroy(pool)` iterates `destroy_queue`, invokes `on_destroy(id, slot->body_id, on_destroy_user)` (wired to `SkiPhysicsOnEntityDestroyed`), increments `slot->generation`, and pushes the slot index back onto `free_stack`.
3. `SkiEntitiesClearScene(pool)` immediately frees all non-persistent entities (also firing `on_destroy`); `SkiEntitiesClearAll(pool)` frees everything including persistent entities (used on `F6` full hot-reload).

---

## 2. Scene & Overlay Manager (`src/world/scene.h`, `scene.c`)

`SkiSceneManager` tracks up to `SKI_MAX_SCENES = 64` registered scenes, one active base scene (`active_index`), up to `SKI_MAX_OVERLAYS = 8` stacked overlays, and a queue of `SKI_MAX_PENDING_OPS = 16` deferred commands.

### Deferred Transitions
* Lua callbacks call `SkiSceneRequestLoad`, `Reload`, `PushOverlay`, `PopOverlay`, or `ClearOverlays`, which append `SkiSceneOp` records instead of mutating state mid-update.
* `SkiSceneProcessPending()` drains the queue at the top of the frame:
    * **On full `LOAD` / `RELOAD`:** Exits all overlays (top-to-bottom), exits the active base scene, runs automatic scoped cleanup if `auto_cleanup_on_switch` is true (`SkiEntitiesClearScene`, `SkiAssetsUnloadScope(SCENE)`, `SkiTerrainUnload`, `SkiParticlesClear`, `cleanup.clear_physics`), then enters the new base scene.
    * **On `PUSH_OVERLAY` / `POP_OVERLAY`:** Leaves the base scene and world intact.

### Pause Semantics (`SkiSceneIsWorldPaused`)
Returns `true` if `manual_paused` is set **or** any active overlay has `pauses_world == true`.
* When paused: `main.c` skips `SkiSceneFixedUpdate`, `SkiPhysicsStep`, animations, env, camera, and particles, while `SkiSceneUpdate` ticks **only** the active overlay stack with unscaled `dt`.
* `SkiSceneDrawUI` always draws the base scene's UI first, followed by overlays bottom-to-top.

---

## 3. Jolt Physics C++17 Adapter (`src/physics/physics.h`, `physics_jolt.cpp`)

`src/physics/physics_jolt.cpp` is the **only C++17 translation unit** in Ski Engine. It wraps Jolt Physics v5.5.0 behind an opaque `SkiPhysicsWorld *` handle with a pure C99 ABI (`extern "C"`).

### Runtime & Allocator Setup
* Global Jolt factory/type registration is reference-counted via `AcquireJoltGlobal()` / `ReleaseJoltGlobal()` under `g_jolt_init_mutex`.
* Each `SkiPhysicsWorld` allocates a **16 MiB** `JPH::TempAllocatorImpl` and a `JPH::JobSystemThreadPool` (`clamp(hw_threads - 1, 1, 8)` workers by default), supporting up to `SKI_PHYSICS_MAX_BODIES = 4096` bodies, `32768` body pairs, and `16384` contact constraints.
* **No `raymath.h` in C++:** `physics_jolt.cpp` uses local inline math helpers (`ToJoltVec`, `ToJoltRVec`, `ToRayVec`, `AddVec3`, `SubVec3`) to avoid C99 compound-literal warnings/errors in C++17.

### Broadphase & Object Layers
* **Broadphase Layers (2):** `NON_MOVING (0)` for `SKI_LAYER_TERRAIN`; `MOVING (1)` for all other layers.
* **Object Layers (8 — `SkiPhysicsLayer`):**
  `DEFAULT (0)`, `TERRAIN (1)`, `PLAYER (2)`, `ENEMY (3)`, `PROJECTILE (4)`, `PICKUP (5)`, `PROP (6)`, `TRIGGER (7)`.
* **Default Collision Matrix (`SkiObjectLayerPairFilter`):**
    * All pairs collide by default, **except:**
    * `TERRAIN` vs `TERRAIN` = `false`
    * `PICKUP` collides **only** with `PLAYER` and `TERRAIN`
    * `PROJECTILE` vs `PROJECTILE` = `false`
    * Reconfigurable at runtime via `SkiPhysicsSetLayerCollision(world, a, b, bool)`.

### Shapes, Motions, Offsets & CCD
* **Shapes (`SkiBodyShape`):** `BOX` (`half_extents`), `SPHERE` (`radius`), `CAPSULE` (`radius`, total `height >= 2*radius`), `STATIC_MESH` (extracted from `SkiModelAsset` scaled by `ent->scale`; forced `STATIC`, `is_trigger = false`).
* **Motions (`SkiBodyMotion`):** `STATIC`, `KINEMATIC`, `DYNAMIC`, `TRIGGER` (Jolt `Kinematic` + `mIsSensor = true`). Both `KINEMATIC` and `TRIGGER` set `mCollideKinematicVsNonDynamic = true`.
* **Local Offset (`desc.offset`):** Stored on `BodySlot`. Every position write adds `slot.offset` (`world_pos = ent->position + offset`), and every read/post-step sync subtracts `slot.offset`—keeping foot-pivoted meshes (like `GenMeshCylinder`) aligned with center-pivoted capsules.
* **Rotation Lock (`desc.lock_rotation`):** On `DYNAMIC` bodies, sets `mAllowedDOFs = TranslationX | TranslationY | TranslationZ` so top-down characters never tip over while still allowing Lua to control visual yaw via `entity.set_rotation()`.
* **Continuous Collision Detection (`desc.ccd`):** On `DYNAMIC` bodies, maps to `JPH::EMotionQuality::LinearCast` (otherwise `Discrete`). Can be toggled at runtime via `SkiPhysicsSetCCD()` / `SkiPhysicsGetCCD()` (e.g., enabled only during high-speed player dashes or permanently on fast projectiles).

### Two-Way Entity Synchronization (`SkiPhysicsStep`)
1. **Pre-Step:** Compares each `SkiEntity`'s `position`/`rotation` against `slot.last_synced_entity_pos`/`rot`. Any script-side edits are pushed into Jolt via `SetPositionAndRotation()`.
2. **Jolt Step:** Calls `physics_system.Update(fixed_dt, collision_steps, temp_allocator, job_system)`.
3. **Post-Step:** For all non-static bodies, pulls simulated Jolt transforms back into `SkiEntityPool` (subtracting `slot.offset`, skipping rotation overwrite when `lock_rotation` is true) and updates `last_synced_entity_*`.

### Thread-Safe Contact & Trigger Events
* `SkiContactListener` runs on Jolt worker threads.
* `meta_mutex` protects `jolt_meta_map` (`Jolt BodyID -> JoltBodyMeta`).
* `event_mutex` protects `active_pairs` (ref-counted by subshape count so multi-subshape contacts fire exactly one `ENTER` and one `EXIT`) and the fixed ring buffer `events[SKI_PHYSICS_MAX_EVENTS = 2048]`.
* `SkiPhysicsGetEvents()` exposes buffered events to Lua during `on_update()`; `SkiPhysicsClearEvents()` flushes the buffer after `SkiSceneUpdate()`.
* Releasing a body (`ReleaseSlotImmediate`) purges its entries from `jolt_meta_map` and `active_pairs` immediately.