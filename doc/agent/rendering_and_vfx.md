# Rendering, Shaders, Terrain, Camera & VFX (`src/render/`, `shaders/`)

Ski Engine implements an OpenGL 3.3 cel-shaded pipeline with texel-snapped directional shadows, 1D hue-shifted toon ramps, position-welded inverted-hull outlines, procedural/heightmap terrain, multi-mode camera control, and 3D/2D particle VFX. Every module accepts `bool headless` and skips GPU allocations/draws when headless.

---

## 1. Shader Bundle & Texture Slots (`shaders.h`, `shaders.c`, `shaders/`)

`SkiShaderBundle` manages four `#version 330` shaders loaded via `SkiPathsResolveShader()` (lookup priority: `<game_root>/shaders/` -> `<engine_root>/shaders/` -> `./shaders/`):

| Shader Field | Purpose | Cached Uniform Struct |
|---|---|---|
| `shadowDepth` | Pass 1 orthographic depth-only shadow map | *(raylib MVP only)* |
| `sky` | Procedural gradient sky dome + animated clouds | `SkiSkyUniforms skyLoc` |
| `toon` | Cel-shaded lighting, shadow sampling, specular, rim, ground bounce, fog, style hatch/halftone | `SkiToonUniforms toonLoc` |
| `outline` | Distance-scaled inverted-hull ink outlines with matching distance fog | `SkiOutlineUniforms outLoc` |

### Reserved Extra Texture Slots
* `SKI_SHADOW_MAP_SLOT = 10` — directional shadow depth texture (`RenderTexture2D`).
* `SKI_TOON_RAMP_SLOT = 11` — 1D 4-band toon shading ramp LUT (`Texture2D`).
* Bound before 3D geometry via `SkiShadersBindExtraTextures(shadowMap, env.toon_ramp)` and unbound after `EndMode3D()` via `SkiShadersUnbindExtraTextures()`.

### Inverted-Hull Outlines (`shaders/outline.vs`)
```glsl
float dist = length(viewPos - worldPos.xyz);
float scale = outlineWidth * clamp(dist, 2.0, 40.0);
vec3 extrudedPos = vertexPosition + normalize(vertexNormal) * scale;
```
* **Position-Welded Normals:** `SkiShadersCreateSmoothOutlineMesh(Mesh src)` averages normals across coincident vertices so hard-edged primitives (such as `GenMeshCube`) extrude as a watertight hull without split corners.
* **Width Calibration:** Because `outlineWidth` multiplies by camera distance (`clamp(dist, 2.0, 40.0)`), typical top-down values at distance `18–24` are **`0.002`–`0.004`** (not `0.03+`).

### Shader Hot-Reload (`F5`)
`SkiShadersReload(&shaders, &paths, defaultShader)` compiles all four shaders into a temporary bundle first; if any shader fails to compile, the previous bundle stays active. On success, `main.c` rebinds shaders across `env`, `particles`, `noGame`, `assets`, and `terrain`.

---

## 2. Environment & Shadow Frustum (`env.h`, `env.c`)

`SkiEnv` owns lighting, sky dome (`sky_model`), aerial fog, outline config, style mode, and the 1D toon ramp LUT (`toon_ramp`):

* **Presets (`SkiEnvPreset`):** `SKI_ENV_DAY`, `SKI_ENV_SUNSET`, `SKI_ENV_NIGHT`.
* **Styles (`SkiStyleMode`):** `SKI_STYLE_CLEAN_CEL` (0), `SKI_STYLE_COMIC_HATCH` (1), `SKI_STYLE_HALFTONE` (2).
* **Live Toon Ramp:** `SkiEnvSetToonRamp` writes `ramp_bands[4]` (each `{ r, g, b, threshold }`) and sets `ramp_dirty = true`; `SkiEnvUpdate()` uploads it to `toon_ramp` on the next tick.
* **Texel-Snapped Shadows:** `SkiEnvBuildLightCamera(env, shadowFocus)` places the directional light camera relative to the gameplay focus; `SkiEnvBuildSnappedLightProj(env, lightView, shadowMapRes)` snaps the orthographic projection in light-view texel increments to eliminate shadow swimming during camera movement.
* **Uniform Push:** `SkiEnvPushUniforms(env, shaders, viewPos, lightVP)` pushes sun, sky, fog, outline, style, time, and `lightVP` uniforms to `sky`, `toon`, and `outline` once per frame before `BeginMode3D()`.

---

## 3. Asset Cache (`assets.h`, `assets.c`)

Generational pool of `SKI_MAX_ASSETS = 512` slots storing `SKI_ASSET_MODEL`, `SKI_ASSET_TEXTURE`, and `SKI_ASSET_FONT`.

* **Deduplication & Scopes:** Repeated loads with identical cache keys (`model:<path>|out=..|anim=..`, `prim:<shape>:...`, `tex:<path>|flt=..`, `font:<path>|sz=..|cs=..`) increment `ref_count` and return the existing `SkiAssetId`. Requesting `SKI_ASSET_SCOPE_PERSISTENT` promotes an existing `SKI_ASSET_SCOPE_SCENE` asset to persistent.
* **Primitive Generation:** `SkiAssetsLoadPrimitive` supports `CUBE`, `SPHERE`, `CYLINDER`, `CONE`, `TORUS`, `KNOT`, and `PLANE`. Note that raylib's `GenMeshCylinder` and `GenMeshCone` have their origin at the **bottom (`y = 0`)**, while `GenMeshCube` and `GenMeshSphere` are **center-pivoted**.
* **Outline & Animation Loading:** `SkiModelLoadOpts.build_outline` constructs a companion `outline_model` using `SkiShadersCreateSmoothOutlineMesh()`. `load_animations` loads skeletal `ModelAnimation *` arrays (for `.glb`/`.iqm`).
* **UTF-8 Font Packing:** `SkiAssetsLoadFont` builds codepoint lists from `SkiFontCharsetFlags` (`SKI_CHARSET_ASCII` always included, plus optional `SKI_CHARSET_LATIN_EXT` and `SKI_CHARSET_ARABIC`).
* **Safe Teardown Rule (`FreeSlotResources`):**
    1. If `diffuse_overridden` is true (from `SkiAssetsSetModelDiffuseTexture`), reset `materials[0].maps[MATERIAL_MAP_DIFFUSE].texture.id = rlGetTextureIdDefault()` so unloading the model does not free the shared cached texture.
    2. Restore `cache->default_shader` on every material of `model` and `outline_model` before calling `UnloadModel()`.

---

## 4. Terrain (`terrain.h`, `terrain.c`)

* **Grid Limit:** `SKI_TERRAIN_MAX_GRID = 254` (`254 * 254 = 64,516` vertices, fitting within raylib's 16-bit mesh indices).
* **Coordinate Bounds:** Always centered at world origin `(0, base_y, 0)` spanning `[-size.x/2, +size.x/2]` by `[-size.z/2, +size.z/2]`.
* **Creators:** `SkiTerrainCreateFlat`, `SkiTerrainLoadHeightmap`, and `SkiTerrainCreateProceduralHills` (each automatically unloads any prior terrain).
* **Headless CPU Grid:** `terrain->heights` (`grid_w * grid_h` floats) is always allocated in both windowed and `--headless` modes so `SkiTerrainGetHeight`, `SkiTerrainGetNormal`, `SkiTerrainRaycast`, and `SkiPhysicsSyncTerrain` produce identical geometry everywhere.
* **Winding Contract:** Terrain triangles use CCW winding with diagonal `(v00, v01, v10)` + `(v10, v01, v11)`, matching both `SkiTerrainGetHeight` barycentric interpolation and `SkiPhysicsSyncTerrain`'s Jolt `MeshShape`.
* **Material Finish:** `SkiTerrainDraw` sets `isGround = 1` when `procedural_grass` is enabled so `toon.fs` applies procedural grass variation.

---

## 5. Camera Controller (`camera_ctrl.h`, `camera_ctrl.c`)

`SkiCameraCtrl` supports four modes (`SKI_CAM_TOPDOWN`, `SKI_CAM_ORBITAL`, `SKI_CAM_FREE`, `SKI_CAM_FIXED`):

* **Base vs Shaken Camera:** `SkiCameraGetBase()` returns the unshaken `base_cam`; `SkiCameraGetRender(&camera, &particles)` blends `cam->shake` with `particles->camera_shake`.
* **Top-Down Mode (`SKI_CAM_TOPDOWN`):** Exponentially damps `smooth_focus` toward `follow_entity` (or `anchor_pos`) plus stick/aim `look_ahead_curr`, supports scroll-wheel zoom (`zoom_min`..`zoom_max`), and clamps camera Y above terrain via `min_terrain_clearance`.
* **Planar Basis (`SkiCameraGetPlanarBasis`):** Returns normalized horizontal `(right, forward)` XZ vectors derived from the current camera yaw so top-down WASD/stick movement stays screen-aligned regardless of camera rotation.
* **Shadow & VFX Feeds:** `SkiCameraGetShadowFocus()` anchors Pass 1 shadow bounds; `SkiCameraGetMoveSpeed()` feeds automatic comic speed-lines in `SkiParticlesUpdate()`.

---

## 6. Particle System & Screen VFX (`particles.h`, `particles.c`)

Fixed-size pool (`SKI_MAX_PARTICLES = 1024`) supporting 8 particle types (`SMOKE`, `FIRE`, `DEBRIS`, `SPARK`, `SHOCKWAVE`, `MUZZLE_FLASH`, `LEAF`, `WIND_STREAK`):

* **Two 3D Render Buckets:**
    1. `SkiParticlesDrawToon` — cel-shaded spheres/cubes (`toon_sphere`, `toon_cube`) for opaque smoke puffs and tumbling debris.
    2. `SkiParticlesDrawUnlit` — bright additive/unlit geometry (`unlit_sphere`) for fire cores, sparks, shockwaves, muzzle flashes, leaves, and wind ribbons.
* **2D Screen Pass:** `SkiParticlesDrawSpeedLines2D` renders animated anime/comic speed lines around the viewport perimeter driven by `speed_lines_manual` or high `cameraMoveSpeed`.
* **Audio Integration:** `SkiParticlesBindAudio` attaches an optional `SkiParticleSfxBank` of `SkiSoundId`s for one-shot impact sounds and managed looping IDs (`active_smoke_loop`, `active_wind_loop`, `active_speed_loop`).