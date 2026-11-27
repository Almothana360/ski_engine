/* Ski Engine Offline Documentation Search Index (works on file:// with zero CORS issues) */
window.SKI_SEARCH_INDEX = [
    // Guides
    { title: "Ski Engine Overview", section: "Guide", href: "index.html", summary: "Feature overview, minimal 3D scene snippet, and module map.", keywords: "home overview start quick peek" },
    { title: "Getting Started", section: "Guide", href: "guide/getting_started.html", summary: "Game folder layout, CLI flags, conf.lua schema, hotkeys, sandbox, and LuaLS setup.", keywords: "cli headless width height fps fullscreen conf.lua f1 f3 f4 f5 f6 f7 sandbox lsp" },
    { title: "Scenes & Frame Loop", section: "Guide", href: "guide/architecture.html", summary: "SkiScene lifecycle hooks, fixed vs variable update order, scoped cleanup, and headless CI.", keywords: "on_enter on_fixed_update on_update on_draw_ui on_exit pause overlay coordinate convention" },
    { title: "Shipping & Packaging", section: "Guide", href: "guide/packaging.html", summary: "CMake presets, shipping builds, package_game.ps1, zero-arg auto-boot, and libwinpthread.", keywords: "cmake shipping release dist zip package_game.ps1 mingw dll portable" },

    // Tutorials
    { title: "Tutorial 1: First 3D Scene", section: "Tutorial", href: "tutorials/01_first_scene.html", summary: "Create conf.lua, main.lua, procedural hills, primitive mesh, camera, and hot-reload.", keywords: "hello world setup first game hills cylinder topdown" },
    { title: "Tutorial 2: Movement & Jolt Hills", section: "Tutorial", href: "tutorials/02_movement_and_physics.html", summary: "Dynamic upright capsule movement, planar_basis, crates, mouse_world, and CCD dash.", keywords: "wasd movement capsule offset velocity slope dash ccd crates" },
    { title: "Tutorial 3: Combat & CCD Events", section: "Tutorial", href: "tutorials/03_combat_and_events.html", summary: "Collision layers, high-speed CCD bullets, physics.get_events(), hit-flash, and shockwaves.", keywords: "projectiles bullet layers collision_enter damage knockback overlap_sphere" },
    { title: "Tutorial 4: UI Overlays & Saves", section: "Tutorial", href: "tutorials/04_ui_overlays_and_saves.html", summary: "Shared JSON profile saves, pausing overlays, focus reset, and 3-card upgrade screens.", keywords: "pause menu levelup card ui overlay save_json load_json profile" },
    { title: "Tutorial 5: Visuals, VFX & Audio", section: "Tutorial", href: "tutorials/05_visuals_and_audio.html", summary: "Cel styles, custom toon ramps, wind leaves, particle SFX bank, and music crossfading.", keywords: "toon ramp comic_hatch halftone wind leaves bind_sfx play_music crossfade glb" },

    // Shared Types & Globals
    { title: "engine.version / engine.headless / engine.log", section: "Globals", href: "api/index.html#globals", summary: "Root engine version string, headless mode flag, and formatted logger.", keywords: "root global log version headless" },
    { title: "Shared Types (SkiVec3, SkiColor, SkiRect, Handles)", section: "API Types", href: "api/index.html#shared-types", summary: "Generational handles, vector/color/rect formats, scopes, and physics layers.", keywords: "vec3 color rgb rect scope persistent scene layer mask handle" },

    // engine.scene
    { title: "engine.scene", section: "API", href: "api/scene.html", summary: "Scene registration, transitions, overlays, pause control, and quit.", keywords: "scene manager hooks lifecycle" },
    { title: "engine.scene.register", section: "engine.scene", href: "api/scene.html#register", summary: "Register a named scene by script path or inline table.", keywords: "register script table" },
    { title: "engine.scene.load / reload", section: "engine.scene", href: "api/scene.html#load", summary: "Queue a full scene transition or clean reload with automatic scoped cleanup.", keywords: "load reload switch transition params" },
    { title: "engine.scene.push_overlay / pop_overlay / clear_overlays", section: "engine.scene", href: "api/scene.html#push-overlay", summary: "Push or pop pausing/non-pausing overlays above the active world.", keywords: "overlay pause levelup modal stack" },
    { title: "engine.scene.current / top_overlay / overlay_count", section: "engine.scene", href: "api/scene.html#queries", summary: "Inspect active base scene and overlay stack.", keywords: "current top_overlay overlay_count" },
    { title: "engine.scene.set_paused / is_paused / quit", section: "engine.scene", href: "api/scene.html#pause", summary: "Control world pause state or request clean engine exit.", keywords: "pause unpause quit exit" },

    // engine.input
    { title: "engine.input", section: "API", href: "api/input.html", summary: "Keyboard, mouse, and gamepad actions, sticks, triggers, and cursor world ray.", keywords: "controls gamepad keyboard mouse bindings tokens" },
    { title: "engine.input.is_down / is_pressed / is_released", section: "engine.input", href: "api/input.html#action-state", summary: "Query held, rising-edge, or falling-edge state of named actions.", keywords: "down pressed released action" },
    { title: "engine.input.bind / clear_action", section: "engine.input", href: "api/input.html#bind", summary: "Bind key, mouse, or gamepad tokens to an action name.", keywords: "bind rebind pad_a key_space mouse_left" },
    { title: "engine.input.move / aim / triggers", section: "engine.input", href: "api/input.html#move", summary: "Unified screen-space move stick, right aim stick, and analog triggers.", keywords: "stick analog wasd triggers deadzone" },
    { title: "engine.input.mouse_world / mouse_pos / mouse_delta / mouse_wheel", section: "engine.input", href: "api/input.html#mouse-world", summary: "Cursor coordinates, wheel delta, and 3D terrain picking ray hit.", keywords: "mouse cursor raycast pick aim" },
    { title: "engine.input.set_cursor_locked / device / nav_up", section: "engine.input", href: "api/input.html#device", summary: "Cursor lock, active input device detection, deadzone, and UI nav pulses.", keywords: "cursor lock gamepad nav_up nav_down nav_left nav_right deadzone" },

    // engine.audio
    { title: "engine.audio", section: "API", href: "api/audio.html", summary: "Polyphonic 2D/3D SFX voices, loops, and dual-deck crossfading streaming music.", keywords: "sound sfx music volume 3d spatial audio" },
    { title: "engine.audio.load / is_valid / unload", section: "engine.audio", href: "api/audio.html#load", summary: "Load cached 8-voice sound effects with scene or persistent scope.", keywords: "load sound wav ogg mp3 scope" },
    { title: "engine.audio.play / play_3d", section: "engine.audio", href: "api/audio.html#play", summary: "Play 2D or 3D attenuated/panned one-shot SFX with pitch jitter.", keywords: "play_3d pitch_jitter attenuation pan" },
    { title: "engine.audio.play_loop / play_loop_3d / stop_loop", section: "engine.audio", href: "api/audio.html#play-loop", summary: "Start, move, adjust volume, or stop looping 2D/3D ambient voices.", keywords: "loop ambient set_loop_position set_loop_volume stop_all_loops" },
    { title: "engine.audio.play_music / stop_music / pause_music", section: "engine.audio", href: "api/audio.html#play-music", summary: "Stream background music with smooth crossfading, pause/resume, and fade-out.", keywords: "music stream crossfade fade_sec current_music is_music_playing" },
    { title: "engine.audio.set_master_volume / set_sfx_volume / set_music_volume", section: "engine.audio", href: "api/audio.html#volumes", summary: "Control independent master, SFX, and music mixer buses.", keywords: "volume mixer bus master sfx music is_ready" },

    // engine.storage
    { title: "engine.storage.save_json / load_json", section: "engine.storage", href: "api/storage.html#json", summary: "Atomically save and load Lua tables as JSON inside saves/.", keywords: "storage save json cjson profile settings" },
    { title: "engine.storage.save_text / load_text / exists / delete", section: "engine.storage", href: "api/storage.html#text", summary: "Sandboxed plain-text file persistence inside saves/.", keywords: "text file exists delete sandbox saves" },

    // engine.time
    { title: "engine.time", section: "API", href: "api/time.html", summary: "Scaled/unscaled dt, fixed_dt, elapsed clocks, frame count, FPS, and time scale.", keywords: "dt unscaled_dt fixed_dt elapsed frame fps now set_scale get_scale slowmo hitstop" },

    // engine.assets
    { title: "engine.assets", section: "API", href: "api/assets.html", summary: "Deduplicated scoped cache for models, primitives, textures, and UTF-8 fonts.", keywords: "assets cache model primitive texture font" },
    { title: "engine.assets.load_model / load_primitive", section: "engine.assets", href: "api/assets.html#load-model", summary: "Load .glb/.obj models or generate cel-shaded primitives with smooth outline hulls.", keywords: "glb obj cube sphere cylinder cone torus knot plane outline animations" },
    { title: "engine.assets.load_texture / load_font / set_model_texture", section: "engine.assets", href: "api/assets.html#load-texture", summary: "Load 2D textures, apply model diffuse maps, or load UTF-8/Arabic fonts.", keywords: "texture png bilinear font ttf arabic latin charset" },
    { title: "engine.assets.unload / unload_scope / counts", section: "engine.assets", href: "api/assets.html#lifecycle-funcs", summary: "Validate, inspect animation/texture metadata, or free cached assets.", keywords: "is_valid get_type unload_scope model_anim_count texture_size counts" },

    // engine.entity
    { title: "engine.entity", section: "API", href: "api/entity.html", summary: "Generational pool of 4,096 3D entities with transforms, tints, animations, and tags.", keywords: "entity spawn destroy transform tint anim tag" },
    { title: "engine.entity.spawn / destroy / is_valid / count", section: "engine.entity", href: "api/entity.html#spawn", summary: "Spawn entities from descriptors and queue deferred removal.", keywords: "spawn destroy valid count persistent" },
    { title: "engine.entity.set_position / set_rotation / set_scale / get_bounds", section: "engine.entity", href: "api/entity.html#transforms", summary: "Read or update world transforms and axis-aligned bounding boxes.", keywords: "position rotation euler scale bounds" },
    { title: "engine.entity.set_tint / set_material_finish / set_visible / set_model", section: "engine.entity", href: "api/entity.html#appearance", summary: "Change entity tint, specular/rim finish, flags, visibility, or swapped model.", keywords: "tint color specular rim flags visible outline shadow model" },
    { title: "engine.entity.play_anim / stop_anim / find_by_tag", section: "engine.entity", href: "api/entity.html#anim-tags", summary: "Control skeletal animations on rigged models and query entities by integer tag.", keywords: "animation glb clip loop fps tag find_by_tag" },

    // engine.terrain
    { title: "engine.terrain", section: "API", href: "api/terrain.html", summary: "Flat ground, heightmaps, procedural hills, and CPU height/normal/raycast queries.", keywords: "terrain ground heightmap hills flat" },
    { title: "engine.terrain.create_flat / load_heightmap / create_hills", section: "engine.terrain", href: "api/terrain.html#creators", summary: "Generate terrain meshes synced automatically to Jolt Physics.", keywords: "create_flat load_heightmap create_hills sync_physics set_texture set_uv_tiling" },
    { title: "engine.terrain.get_height / get_normal / raycast / is_inside", section: "engine.terrain", href: "api/terrain.html#queries", summary: "Barycentric CPU height, surface normal, and heightfield raycast queries.", keywords: "get_height get_normal raycast is_inside is_loaded get_size" },

    // engine.camera
    { title: "engine.camera", section: "API", href: "api/camera.html", summary: "Top-down, orbital, free, and fixed camera modes with follow, shake, and projections.", keywords: "camera topdown orbital free fixed follow shake" },
    { title: "engine.camera.set_mode / follow_entity / set_topdown / set_orbital", section: "engine.camera", href: "api/camera.html#modes", summary: "Configure damped top-down tracking, look-ahead, zoom, or orbital showcase cameras.", keywords: "set_mode follow_entity clear_follow snap set_topdown set_orbital" },
    { title: "engine.camera.planar_basis / world_to_screen / screen_to_ray / add_shake", section: "engine.camera", href: "api/camera.html#projection", summary: "Screen-aligned movement axes, 3D-to-2D projections, ray generation, and camera shake.", keywords: "planar_basis world_to_screen screen_to_ray add_shake set_fov get_move_speed" },

    // engine.physics
    { title: "engine.physics", section: "API", href: "api/physics.html", summary: "Jolt Physics 5.5 rigid bodies, CCD, collision layers, events, raycasts, and sphere overlaps.", keywords: "jolt physics body collider box sphere capsule mesh trigger ccd" },
    { title: "engine.physics.attach / detach / destroy_body / get_body", section: "engine.physics", href: "api/physics.html#attach", summary: "Attach Jolt shapes (box, sphere, capsule, static_mesh) to entities.", keywords: "attach detach body shape motion layer offset lock_rotation ccd" },
    { title: "engine.physics.set_velocity / apply_impulse / apply_force / set_ccd", section: "engine.physics", href: "api/physics.html#kinematics", summary: "Drive velocities, apply knockback impulses, or toggle LinearCast CCD at runtime.", keywords: "velocity impulse force gravity_factor set_ccd get_ccd set_layer" },
    { title: "engine.physics.set_layer_collision / set_gravity / sync_terrain", section: "engine.physics", href: "api/physics.html#world", summary: "Configure gravity, terrain collider sync, and the symmetric 8-layer collision matrix.", keywords: "gravity layer collision matrix player enemy projectile pickup prop trigger" },
    { title: "engine.physics.get_events / raycast / overlap_sphere / stats", section: "engine.physics", href: "api/physics.html#events-queries", summary: "Consume contact/trigger events, cast narrow-phase rays, or query blast radii.", keywords: "get_events collision_enter trigger_enter raycast overlap_sphere stats" },

    // engine.env
    { title: "engine.env", section: "API", href: "api/env.html", summary: "Lighting presets, sun orbit, sky dome, fog, cel styles, toon ramps, and ink outlines.", keywords: "environment lighting preset day sunset night sky fog outline toon ramp" },
    { title: "engine.env.apply_preset / set_style / set_outline", section: "engine.env", href: "api/env.html#presets", summary: "Switch time-of-day palettes, clean_cel/comic_hatch/halftone styles, and ink outlines.", keywords: "apply_preset set_style set_outline clean_cel comic_hatch halftone" },
    { title: "engine.env.set_sun_angles / set_sky_colors / set_fog / set_toon_ramp / set_shadow_bounds", section: "engine.env", href: "api/env.html#lighting", summary: "Fine-tune sun orbit, 3-stop sky gradients, clouds, fog, 4-band toon LUT, and shadows.", keywords: "sun_direction sun_orbit sun_color ground_bounce clouds toon_ramp shadow_bounds" },

    // engine.particles
    { title: "engine.particles", section: "API", href: "api/particles.html", summary: "3D cel/unlit particle pool, wind leaves, comic speed lines, shake, and SFX binding.", keywords: "particles vfx explosion smoke muzzle flash wind leaves speed lines" },
    { title: "engine.particles.spawn_smoke / spawn_small_explosion / spawn_big_explosion / spawn_muzzle_flash", section: "engine.particles", href: "api/particles.html#spawners", summary: "Trigger layered one-shot 3D particle bursts.", keywords: "spawn_smoke explosion muzzle_flash burst" },
    { title: "engine.particles.set_wind / prewarm_leaves / set_speed_lines / bind_sfx", section: "engine.particles", href: "api/particles.html#emitters", summary: "Configure continuous wind/smoke emitters, anime speed lines, and 3D SFX banks.", keywords: "set_wind prewarm_leaves set_smoke_emitter set_speed_lines add_shake bind_sfx clear count" },

    // engine.ui
    { title: "engine.ui", section: "API", href: "api/ui.html", summary: "Immediate-mode virtual 720p UI with anchors, 9-slice, progress bars, buttons, and cards.", keywords: "ui hud panel button card progress_bar label nine_slice focus" },
    { title: "engine.ui.anchor_rect / virtual_size / reset_focus / set_default_font", section: "engine.ui", href: "api/ui.html#layout", summary: "Resolution-independent layout anchors, font selection, and gamepad focus management.", keywords: "anchor_rect virtual_size scale measure_text reset_focus set_focus get_focus" },
    { title: "engine.ui.dim_backdrop / panel / image / nine_slice / label / progress_bar", section: "engine.ui", href: "api/ui.html#primitives", summary: "Draw translucent backdrops, themed panels, stretched 9-slices, text labels, and bars.", keywords: "dim_backdrop panel image nine_slice label progress_bar" },
    { title: "engine.ui.button / card", section: "engine.ui", href: "api/ui.html#interactive", summary: "Mouse + keyboard + gamepad interactive buttons and roguelite upgrade cards.", keywords: "button card interactive click confirm focus" }
];