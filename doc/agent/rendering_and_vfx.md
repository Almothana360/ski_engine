# Rendering, Shaders, Tactical Overlays, Camera & VFX

Covers `shaders/*`, `src/render/shaders.h/.c`, `env.h/.c`, `assets.h/.c`, `terrain.h/.c`, `tactical.h/.c`, `camera_ctrl.h/.c`, and `particles.h/.c`.

## 1. Shader Pipeline & GPU Hardware Skinning (`shaders/`, `shaders.h/.c`)

Ski Engine compiles four GLSL 330 shader pairs resolved via `SkiPathsResolveShader()` (game `shaders/` overrides engine `shaders/`):

| Shader | Files | Key Features |
| :--- | :--- | :--- |
| `shadowDepth` | `shadow_depth.vs / .fs` | Orthographic depth pass with OpenGL 3.3 GPU bone skinning (`MAX_BONE_NUM 128`, `useSkinning`). |
| `sky` | `sky.vs / .fs` | 3-stop vertical gradient (`horizon`, `midSky`, `zenith`) + animated drifting cel clouds. |
| `toon` | `toon.vs / .fs` | GPU skinning (`MAX_BONE_NUM 128`), `windSway`, 1D 256x1 LUT ramp, 12-tap Poisson PCF shadows, cloud shadows, macro-meadow + slope-rock ground, comic hatching / halftone modes, specular, dual Fresnel rims, 12 dynamic 2-band cel point lights, emissive boost, post-lighting hit-flash, aerial fog. |
| `outline` | `outline.vs / .fs` | GPU skinning (`MAX_BONE_NUM 128`), `windSway`, front-face-culled inverted-hull extrusion with distance fade (`smoothstep(26.0, 64.0, dist)`, extrusion scale clamped to `[2.0, 26.0]`), fog-blended ink color. |

### Texture Slots
* Slot `0`: Standard diffuse albedo (`texture0`).
* Slot `10` (`SKI_SHADOW_MAP_SLOT`): Directional 24-bit depth shadow map (`shadowMap`).
* Slot `11` (`SKI_TOON_RAMP_SLOT`): 256x1 RGBA 1D hue-shifted toon ramp LUT (`toonRamp`).
* Bound once per 3D pass via `SkiShadersBindExtraTextures()` and unbound via `SkiShadersUnbindExtraTextures()`.

### GPU Hardware Skinning Plumbing (`shaders.c`)
* `BindSkinningLocations()` runs during `SkiShadersReload()` on `shadowDepth`, `toon`, and `outline`:
  * Maps vertex attributes `vertexBoneIds` -> `SHADER_LOC_VERTEX_BONEIDS` and `vertexBoneWeights` -> `SHADER_LOC_VERTEX_BONEWEIGHTS`.
  * Maps uniform array `boneMatrices` (with `boneMatrices[0]` fallback for AMD/NVIDIA drivers) -> `SHADER_LOC_BONE_MATRICES`.
  * Caches `useSkinning` uniform location in `b->shadowUseSkinLoc`, `b->toonUseSkinLoc`, and `b->outUseSkinLoc`.
* `SkiShadersSetUseSkinning(b, 0 | 1)` toggles skinning across all three shaders.
* Vertex shader skinning normalizes the 4 bone weights (`wSum > 0.0001`), clamps bone indices to `[0, 127]`, and transforms both `localPos` and `localNorm`.

### Living-World Vertex & Ground Shading
* **Wind Sway (`windSway`):** Both `toon.vs` and `outline.vs` displace vertices horizontally by a dual-sine gust (`sin(time * 2.1 + ...)` + `sin(time * 4.7 + ...)`) phased by the entity's world origin (`matModel[3]`) and weighted by local vertex height (`clamp(max(localPos.y, 0.0) * 0.45, 0.0, 2.5)`). `env.c` pushes `env->time` to `outLoc.time` so ink outlines sway in lockstep with foliage/banners. *(Known follow-up: `shadow_depth.vs` does not yet apply `windSway`.)*
* **Foliage Cutout (`toon.fs`):** Discards fragments where `texel.a < 0.5` (or `texel.a * colDiffuse.a < 0.05`) so alpha-cutout leaf cards render crisply without dark boxes.
* **Macro-Meadow & Slope-Rock Ground (`toon.fs`, `isGround == 1`):** Replaces flat grass with multi-scale macro patches (`0.045` & `0.115` noise) blended over fine grass (`0.34` & `1.05`), plus slope-based cliff/rock exposure (`slope = 1.0 - clamp(N.y, 0.0, 1.0)`, `smoothstep(0.14, 0.28, slope + noise)`).
* **Per-Entity Combat FX (`SkiShadersSetEntityFx`):** Uploads `emissiveStrength`, `hitFlash`, and `hitFlashColor` per entity and resets to `(0, 0, white)` after `SkiEntitiesDrawToonPass()` so toon particles are never affected.

## 2. Environment & Dynamic Cel Point Lights (`env.h/.c`)

* **Presets (`SkiEnvApplyPreset`):** `SKI_ENV_DAY`, `SKI_ENV_SUNSET`, `SKI_ENV_NIGHT` configure sun angles, sky gradients, ground bounce, outline color, fog, clouds, and the 4-band hue-shifted toon ramp (`ramp_dirty` uploads the 256x1 LUT in `SkiEnvUpdate`).
* **Style Modes (`SkiStyleMode`):** `0` = Clean Cel, `1` = Comic Hatching, `2` = Halftone Dots.
* **Texel-Snapped Shadows:** `SkiEnvBuildLightCamera` + `SkiEnvBuildSnappedLightProj` snap the shadow frustum origin to shadow-map texel increments to prevent shimmering during camera panning.
* **Dynamic Cel Point Lights (`SKI_MAX_POINT_LIGHTS = 12`):**
  * Managed via `SkiEnvClearPointLights(&env)` and `SkiEnvAddPointLight(&env, pos, color, radius, intensity)` (clamped `intensity <= 8.0`).
  * Pushed each frame in `SkiEnvPushUniforms()` as `pointLightCount`, `pointLightPosRadius[12]` (`vec4`), and `pointLightColorInt[12]` (`vec4`).
  * `toon.fs` evaluates a 2-band stepped cel attenuation curve (`smoothstep(0.06, 0.11, att) * 0.42 + smoothstep(0.38, 0.46, att) * 0.58`) with soft saturation compression so overlapping projectile/explosion light pools match the hand-inked style.

## 3. Asset Cache & Terrain (`assets.h/.c`, `terrain.h/.c`)

* **Asset Cache (`SKI_MAX_ASSETS = 512`):** Deduplicates models, primitives, textures, and UTF-8 fonts (`ASCII`, `LATIN_EXT`, `ARABIC`) by canonical string key, tracks `SKI_ASSET_SCOPE_SCENE` vs `SKI_ASSET_SCOPE_PERSISTENT`, binds `shaders->toon` to every material slot, and builds welded smooth-normal `outline_model` hulls across all submeshes (`BuildOutlineModelFromSource`).
* **Terrain (`terrain.h/.c`):** Supports flat planes (`SKI_TERRAIN_FLAT`), grayscale heightmaps up to `254x254` (`SKI_TERRAIN_HEIGHTMAP`), and procedural rolling hills. Exposes exact barycentric CPU queries (`SkiTerrainGetHeight`, `SkiTerrainGetNormal`, `SkiTerrainRaycast`, `SkiTerrainIsInside`) matching Jolt's triangle diagonal winding.

## 4. 3D Terrain-Hugging Tactical Overlay (`tactical.h/.c`)

Added for RTS selection rings, formation drag previews, order arrows, and archer firing arcs.

* **Command Buffer:** Heap-allocated `SkiTacticalCmd cmds[SKI_MAX_TACTICAL_CMDS]` (`SKI_MAX_TACTICAL_CMDS = 2048`). Commands are **retained until `SkiTacticalClear()`** (typically cleared at the top of `on_update()` and re-queued each frame).
* **Height Sampling:** Every emitted vertex samples `SkiTerrainGetHeight(terrain, x, z)` (or `terrain->base_y` outside bounds) plus `y_offset` (`default_y_offset = 0.09f`, clamped `[0.01, 2.0]`).
* **Render State (`SkiTacticalDraw`):** Invoked in `main.c` immediately after `SkiTerrainDraw()` and before `SkiEntitiesDrawToonPass()`. Flushes batch, calls `rlDisableBackfaceCulling()`, `rlDisableDepthMask()`, `rlSetTexture(0)`, emits colored `RL_TRIANGLES` via `rlgl`, flushes, and restores depth mask and backface culling. No-op in `--headless` mode.
* **Primitives (`SkiTacticalCmdType`):**
  * `SKI_TAC_RING`: Solid or dashed perimeter band + optional radially subdivided translucent interior fill (`fill_color`).
  * `SKI_TAC_DOT`: Filled ground pip (e.g. RMB formation soldier ghost) + optional outer border rim (`fill_color` stores `border_color`).
  * `SKI_TAC_LINE`: Terrain-following ribbon subdivided every `1.25` units (up to 128 quads), solid or dashed (`period = dash_length * 1.65`).
  * `SKI_TAC_ARROW`: Subdivided ribbon shaft + triangle arrowhead (`head_width = width * 2.6`, `head_length = width * 3.2` by default, capped at `0.65 * len`).
  * `SKI_TAC_ARC`: Sector fill (radially subdivided every `4.0` units, up to 10 rings) + outer/inner perimeter arcs + side rays. `yaw_deg` follows engine entity convention (`0 = +Z`, `90 = +X`).
  * Lua's `engine.tactical.polyline(points, opts)` decomposes multi-segment paths into `SKI_TAC_LINE` commands plus a final `SKI_TAC_ARROW` when `arrow_end = true`.

## 5. Camera Controller & RTS Camera (`camera_ctrl.h/.c`)

Supports five modes (`SkiCameraMode`): `SKI_CAM_TOPDOWN`, `SKI_CAM_ORBITAL`, `SKI_CAM_FREE`, `SKI_CAM_FIXED`, and `SKI_CAM_RTS`.

* **Top-Down Follow Interpolation:** `ResolveFollowAnchor()` queries `SkiEntitiesGetRenderPosition(entities, cam->follow_entity)` so high-FPS camera tracking matches interpolated Jolt bodies with zero stutter.
* **RTS Mode (`SKI_CAM_RTS`, `SkiRtsCamParams`):**
  * **Altitude-Coupled Pitch Curve:** `ComputeRtsPitchForAltitude()` maps normalized altitude `t` via `powf(t, 0.72f)` between `pitch_low_deg` (`22 deg`) and `pitch_high_deg` (`68 deg`), adds manual MMB `pitch_offset_deg` (clamped `[-18, +18]` deg), clamps final pitch to `[12, 82]` deg, and computes orbit distance `altitude / max(sin(pitch), 0.18)`.
  * **Controls:** Altitude-scaled WASD/Arrow + mouse screen-edge panning (`pan_speed_min = 14` to `pan_speed_max = 68`, `Shift` multiplies by `fast_pan_mult = 2.0`), proportional scroll-wheel zoom (`zoom_speed = 0.14`, gently relaxes `pitch_offset_deg *= 0.88`), MMB drag orbit/tilt, and Q/E smooth yaw rotation (`75 deg/s`).
  * **Bounds & Terrain Clamping:** `ClampRtsFocusToBounds()` intersects configured `[min_x..max_x, min_z..max_z]` with loaded terrain extents (minus `2.0` margin) and follows terrain height + `target_y_offset` (`1.0`). Camera eye stays at least `max(min_terrain_clearance, 2.0)` above terrain.
  * **Jumping (`SkiCameraJumpTo`):** Moves `rts_target_focus` to `(x, z)` clamped to bounds; when `snap = true` and jump distance exceeds `6.0` units (`distSq > 36` after `cam->time > 0.25s`), sets `rts_snap_fx_timer = 0.22s`.
  * **Speed-Lines VFX Gating:** `SkiCameraUpdate()` sets `cam->move_speed = 0.0f` during normal RTS panning/zooming so 2D anime speed lines do not fire constantly. Speed FX activate (`rts_speed_fx_active`) only during Shift fast-pan, rapid non-snapped focus jumps (`focusLag > 7.5`), or far `jump_to(..., true)` snaps (enforcing `move_speed >= 36.0` during `rts_snap_fx_timer`).

## 6. Particle System (`particles.h/.c`)

Fixed-pool 3D particle renderer split into `SkiParticlesDrawToon` (cel-shaded smoke/debris), `SkiParticlesDrawUnlit` (muzzle flashes, fire cores, drifting leaves), and `SkiParticlesDrawSpeedLines2D` (driven by manual toggle or `SkiCameraGetMoveSpeed`). Supports optional `SkiParticleSfxBank` audio bindings (`SkiParticlesBindAudio`).