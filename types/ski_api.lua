---@meta ski_api
-- Ski Engine Lua 5.4 API Type Definitions (LuaLS / EmmyLua compatible)
-- Never require() this file at runtime; point .luarc.json workspace.library at `types`.

-- =============================================================================
-- Common Handles, Vectors, Colors & Aliases
-- =============================================================================

---@alias SkiAssetId integer   Generational handle for a cached Model, Texture, or Font
---@alias SkiEntityId integer  Generational handle for an active world entity
---@alias SkiBodyId integer    Generational handle for a Jolt physics body
---@alias SkiSoundId integer   Generational handle for a cached audio sound
---@alias SkiLoopId integer    Generational handle for an active looping sound voice

---@alias SkiVec3 { [1]: number, [2]: number, [3]: number } | { x?: number, y?: number, z?: number }
---@alias SkiRgb01 { [1]: number, [2]: number, [3]: number } | { r?: number, g?: number, b?: number } | SkiColorName
---@alias SkiColorName
---| "white"
---| "black"
---| "red"
---| "green"
---| "blue"
---| "yellow"
---| "gold"
---| "orange"
---| "purple"
---| "magenta"
---| "skyblue"
---| "gray"
---| "lime"
---| "blank"

---@alias SkiColor SkiColorName | { [1]: integer, [2]: integer, [3]: integer, [4]?: integer } | { r?: integer, g?: integer, b?: integer, a?: integer }

---@alias SkiScope "scene" | "persistent"
---@alias SkiPrimitiveShape "cube" | "box" | "sphere" | "cylinder" | "cone" | "torus" | "knot" | "plane"
---@alias SkiCharset "ascii" | "latin" | "latin_ext" | "arabic" | "all"
---@alias SkiCameraMode "topdown" | "top_down" | "orbital" | "orbit" | "free" | "fixed" | "rts"
---@alias SkiPhysicsShape "box" | "cube" | "sphere" | "capsule" | "static_mesh" | "mesh"
---@alias SkiPhysicsMotion "static" | "kinematic" | "dynamic" | "trigger"
---@alias SkiPhysicsLayer "default" | "terrain" | "player" | "enemy" | "projectile" | "pickup" | "prop" | "trigger"
---@alias SkiLayerMask integer | "all" | SkiPhysicsLayer | (SkiPhysicsLayer | integer)[]
---@alias SkiEnvPreset "day" | "sunset" | "night"
---@alias SkiStyleMode "clean_cel" | "cel" | "comic_hatch" | "hatch" | "halftone" | integer
---@alias SkiUIAnchor
---| "top_left"
---| "top_center"
---| "top_right"
---| "center_left"
---| "center"
---| "center_right"
---| "bottom_left"
---| "bottom_center"
---| "bottom_right"
---@alias SkiUITextAlign "left" | "center" | "right"

---@class SkiRect
---@field x number
---@field y number
---@field w number
---@field h number

---@alias SkiRectInput SkiRect | { x?: number, y?: number, width?: number, height?: number } | { [1]: number, [2]: number, [3]: number, [4]: number }

-- =============================================================================
-- conf.lua Schema
-- =============================================================================

---@class SkiGameConfig
---@field title? string
---@field window_width? integer
---@field window_height? integer
---@field target_fps? integer
---@field fixed_hz? integer
---@field shadow_resolution? integer
---@field fullscreen? boolean
---@field vsync? boolean
---@field msaa_4x? boolean
---@field resizable? boolean
---@field show_fps? boolean
---@field ui_reference_height? number
---@field ui_max_aspect? number
---@field entry_script? string

-- =============================================================================
-- Scene Lifecycle Interface
-- =============================================================================

---@class SkiScene
---@field on_enter? fun(self: SkiScene, params?: any, is_overlay?: boolean)
---@field on_exit? fun(self: SkiScene, is_overlay?: boolean)
---@field on_fixed_update? fun(self: SkiScene, fixed_dt: number)
---@field on_update? fun(self: SkiScene, dt: number, is_overlay?: boolean)
---@field on_draw_ui? fun(self: SkiScene, is_overlay?: boolean)

-- =============================================================================
-- Option & Result Descriptors
-- =============================================================================

---@class SkiAudioPlayOpts
---@field volume? number       0.0 - 1.0 (default 1.0)
---@field pitch? number        Base pitch multiplier (default 1.0)
---@field pitch_jitter? number +/- random pitch offset (e.g. 0.08)
---@field min_dist? number     3D full-volume radius (default 4.0)
---@field max_dist? number     3D silence radius (default 42.0)

---@class SkiModelLoadOpts
---@field scope? SkiScope
---@field persistent? boolean
---@field build_outline? boolean   Default true
---@field load_animations? boolean Default false

---@class SkiPrimitiveDesc : SkiModelLoadOpts
---@field a? number
---@field b? number
---@field c? number
---@field seg_a? integer
---@field seg_b? integer
---@field width? number   cube / plane
---@field height? number  cube / cylinder / cone
---@field length? number  cube / plane
---@field depth? number   alias for length
---@field radius? number  sphere / cylinder / cone / torus / knot
---@field size? number    torus / knot
---@field rings? integer  sphere
---@field slices? integer sphere / cylinder / cone
---@field rad_seg? integer torus / knot
---@field sides? integer  torus / knot
---@field res_x? integer  plane
---@field res_z? integer  plane

---@class SkiTextureLoadOpts
---@field scope? SkiScope
---@field persistent? boolean
---@field bilinear? boolean Default true

---@class SkiFontLoadOpts
---@field charset? SkiCharset | SkiCharset[] | integer
---@field scope? SkiScope
---@field persistent? boolean

---@class SkiAssetCounts
---@field total integer
---@field models integer
---@field textures integer
---@field fonts integer

---@class SkiEntitySpawnDesc
---@field emissive? number
---@field wind_sway? number
---@field model? SkiAssetId
---@field position? SkiVec3
---@field rotation? SkiVec3           Euler degrees (pitch, yaw, roll)
---@field scale? SkiVec3 | number     Uniform scalar or { x, y, z }
---@field tint? SkiColor
---@field spec_strength? number
---@field spec_shininess? number
---@field rim_strength? number
---@field tag? integer
---@field flags? integer
---@field visible? boolean            Default true
---@field cast_shadow? boolean        Default true
---@field outline? boolean            Default true
---@field persistent? boolean         Survives scene transitions (default false)

---@class SkiTopDownParams
---@field distance? number
---@field pitch_deg? number
---@field yaw_deg? number
---@field follow_damping? number
---@field look_ahead_dist? number
---@field look_ahead_damping? number
---@field target_y_offset? number
---@field zoom_min? number
---@field zoom_max? number
---@field zoom_speed? number
---@field allow_wheel_zoom? boolean

---@class SkiRtsCamParams
---@field altitude? number
---@field min_altitude? number
---@field max_altitude? number
---@field pitch_low_deg? number
---@field pitch_high_deg? number
---@field pitch_offset_deg? number
---@field yaw_deg? number
---@field pan_speed_min? number
---@field pan_speed_max? number
---@field fast_pan_mult? number
---@field zoom_speed? number
---@field rotate_speed_deg? number
---@field mmb_yaw_sens? number
---@field mmb_pitch_sens? number
---@field edge_scroll_margin? number
---@field damping? number
---@field target_y_offset? number
---@field min_x? number
---@field max_x? number
---@field min_z? number
---@field max_z? number
---@field clamp_to_bounds? boolean
---@field clamp_to_terrain? boolean
---@field allow_wasd? boolean
---@field allow_qe_rotate? boolean
---@field allow_edge_scroll? boolean
---@field allow_mmb_orbit? boolean
---@field allow_wheel_zoom? boolean

---@class SkiRtsCamState
---@field altitude number
---@field pitch_deg number
---@field yaw_deg number
---@field pitch_offset_deg number
---@field min_altitude number
---@field max_altitude number
---@field zoom_t number

---@class SkiOrbitalParams
---@field yaw_deg? number
---@field pitch_deg? number
---@field distance? number
---@field auto_speed? number

---@class SkiBodyDesc
---@field shape? SkiPhysicsShape
---@field motion? SkiPhysicsMotion
---@field layer? SkiPhysicsLayer | integer
---@field half_extents? SkiVec3 | number  Box half-extents
---@field radius? number                  Sphere / capsule radius
---@field height? number                  Capsule total height (>= 2 * radius)
---@field offset? SkiVec3                 Local offset relative to entity origin
---@field mass? number                    Dynamic bodies only (<= 0 uses density)
---@field friction? number
---@field restitution? number
---@field linear_damping? number
---@field angular_damping? number
---@field gravity_factor? number
---@field is_trigger? boolean
---@field lock_rotation? boolean
---@field allow_sleeping? boolean
---@field ccd? boolean

---@class SkiPhysicsEvent
---@field type "collision_enter" | "collision_exit" | "trigger_enter" | "trigger_exit" | "unknown"
---@field entity_a SkiEntityId | nil
---@field entity_b SkiEntityId | nil
---@field layer_a SkiPhysicsLayer
---@field layer_b SkiPhysicsLayer
---@field point { x: number, y: number, z: number }
---@field normal { x: number, y: number, z: number }

---@class SkiRaycastHit
---@field entity SkiEntityId | nil
---@field body SkiBodyId | nil
---@field layer SkiPhysicsLayer
---@field hit_terrain boolean
---@field distance number
---@field x number
---@field y number
---@field z number
---@field nx number
---@field ny number
---@field nz number

---@class SkiPhysicsStats
---@field total_bodies integer
---@field active_bodies integer
---@field event_count integer
---@field dropped_events integer
---@field has_terrain_body boolean
---@field last_step_ms number

---@class SkiParticleSfxBank
---@field smoke_puff? SkiSoundId
---@field smoke_loop? SkiSoundId
---@field small_explosion? SkiSoundId
---@field big_explosion? SkiSoundId
---@field muzzle_flash? SkiSoundId
---@field debris_bounce? SkiSoundId
---@field wind_loop? SkiSoundId
---@field wind_gust? SkiSoundId
---@field speed_lines_loop? SkiSoundId

---@class SkiUIPanelOpts
---@field bg? SkiColor
---@field border? SkiColor
---@field border_thickness? number
---@field roundness? number

---@class SkiUIProgressBarOpts
---@field fill_color? SkiColor
---@field bg_color? SkiColor
---@field text? string
---@field font? SkiAssetId

---@class SkiUIButtonOpts
---@field enabled? boolean
---@field font? SkiAssetId

---@class SkiUICardOpts
---@field title? string
---@field subtitle? string
---@field body? string
---@field accent? SkiColor
---@field icon? SkiAssetId
---@field font? SkiAssetId

---@alias SkiUISliceInput integer | { [1]: integer, [2]: integer, [3]: integer, [4]: integer } | { left?: integer, top?: integer, right?: integer, bottom?: integer }

---@class SkiUISkinOpts
---@field enabled? boolean
---@field panel_tex? SkiAssetId
---@field panel_slice? SkiUISliceInput
---@field panel_tint? SkiColor
---@field btn_normal_tex? SkiAssetId
---@field btn_hover_tex? SkiAssetId
---@field btn_pressed_tex? SkiAssetId
---@field btn_disabled_tex? SkiAssetId
---@field btn_slice? SkiUISliceInput
---@field bar_bg_tex? SkiAssetId
---@field bar_fill_tex? SkiAssetId
---@field bar_slice? SkiUISliceInput
---@field bar_pad_x? number
---@field bar_pad_y? number
---@field card_tex? SkiAssetId
---@field card_hover_tex? SkiAssetId
---@field card_selected_tex? SkiAssetId
---@field card_slice? SkiUISliceInput
---@field marquee_tex? SkiAssetId
---@field marquee_slice? SkiUISliceInput
---@field marquee_tint? SkiColor
---@field marquee_fill? SkiColor
---@field marquee_border? SkiColor

---@class SkiUICursorOpts
---@field hotspot_x? number Virtual X hotspot offset (default 0)
---@field hotspot_y? number Virtual Y hotspot offset (default 0)
---@field width? number     Virtual cursor width (0 = native texture width)
---@field height? number    Virtual cursor height (0 = native texture height)
---@field tint? SkiColor

---@class SkiUIMarqueeOpts
---@field tex? SkiAssetId
---@field tint? SkiColor
---@field fill? SkiColor
---@field border? SkiColor

---@class SkiUIUnitCardOpts
---@field portrait? SkiAssetId
---@field banner? SkiAssetId
---@field label? string       Short top-right badge (e.g. hotkey "1")
---@field count_text? string  Headcount label (e.g. "24/24")
---@field hp? number          0.0 - 1.0 health bar ratio
---@field morale? number      0.0 - 1.0 morale bar ratio (<0 hides morale bar)
---@field hp_color? SkiColor
---@field morale_color? SkiColor
---@field accent? SkiColor
---@field selected? boolean   Elevates card & uses selected frame
---@field routing? boolean    Pulsing warning tint when wavering/routing
---@field enabled? boolean    Default true
---@field font? SkiAssetId

---@class SkiTacticalRingOpts
---@field thickness? number   Ring band width in world units (default 0.18)
---@field color? SkiColor     Perimeter stroke color
---@field fill_color? SkiColor Optional translucent interior fill color
---@field segments? integer   Circle subdivision count (0 = auto)
---@field dashed? boolean     Dashed perimeter ring (default false)
---@field y_offset? number    Height lift above terrain (default global offset)

---@class SkiTacticalDotOpts
---@field color? SkiColor        Filled pip color
---@field border_color? SkiColor Optional crisp outer rim color
---@field segments? integer      Default 12
---@field y_offset? number       Height lift above terrain

---@class SkiTacticalLineOpts
---@field width? number       Ribbon width in world units (default 0.16)
---@field color? SkiColor
---@field dashed? boolean     Default false
---@field dash_length? number World units per dash (default 1.2)
---@field y_offset? number

---@class SkiTacticalArrowOpts
---@field width? number       Shaft width in world units (default 0.28)
---@field head_width? number  Arrowhead base width (default width * 2.6)
---@field head_length? number Arrowhead length (default width * 3.2)
---@field color? SkiColor
---@field dashed? boolean     Default false
---@field dash_length? number World units per dash (default 1.2)
---@field y_offset? number

---@class SkiTacticalArcOpts
---@field thickness? number    Perimeter border width (default 0.16; 0 = fill only)
---@field color? SkiColor      Border color
---@field fill_color? SkiColor Translucent sector fill color
---@field segments? integer    Arc subdivisions (0 = auto)
---@field y_offset? number

---@class SkiTacticalPolylineOpts : SkiTacticalArrowOpts
---@field arrow_end? boolean Draw an arrowhead on the final segment (default false)

---@alias SkiXZPoint { [1]: number, [2]: number } | { x: number, z: number }

-- =============================================================================
-- Root `engine` Table
-- =============================================================================

---@class SkiEngine
---@field version string
---@field headless boolean
engine = {}

---Writes an info line to the Ski Engine log output.
---@param ... any
function engine.log(...) end

-- =============================================================================
-- engine.scene
-- =============================================================================

---@class SkiEngineScene
engine.scene = {}

---Registers a named scene backed by a relative `.lua` script path or inline scene table.
---@param name string
---@param script_or_table string | SkiScene
---@return boolean
function engine.scene.register(name, script_or_table) end

---Queues a full scene transition (processed cleanly at start of next frame).
---@param name string
---@param params? any
---@return boolean
function engine.scene.load(name, params) end

---Queues a clean reload of the currently active base scene.
---@return boolean
function engine.scene.reload() end

---Queues an overlay scene on top of the active base scene (e.g. pause or level-up UI).
---@param name string
---@param pause_world? boolean Default true
---@param params? any
---@return boolean
function engine.scene.push_overlay(name, pause_world, params) end

---Queues removal of the topmost overlay scene.
---@return boolean
function engine.scene.pop_overlay() end

---Queues removal of all active overlay scenes.
---@return boolean
function engine.scene.clear_overlays() end

---Returns the name of the currently active base scene, or nil.
---@return string | nil
function engine.scene.current() end

---Returns the name of the topmost overlay scene, or nil.
---@return string | nil
function engine.scene.top_overlay() end

---Returns the number of active overlays.
---@return integer
function engine.scene.overlay_count() end

---Manually pauses or unpauses world simulation (fixed update & physics).
---@param paused boolean
function engine.scene.set_paused(paused) end

---Returns true if world simulation is paused manually or by a pausing overlay.
---@return boolean
function engine.scene.is_paused() end

---Requests a clean exit from the main loop.
function engine.scene.quit() end

-- =============================================================================
-- engine.input
-- =============================================================================

---@class SkiEngineInput
engine.input = {}

---@param action string
---@return boolean
function engine.input.is_down(action) end

---@param action string
---@return boolean
function engine.input.is_pressed(action) end

---@param action string
---@return boolean
function engine.input.is_released(action) end

---Binds a token (e.g. "key_space", "mouse_left", "pad_a", "pad_rt") to an action.
---@param action string
---@param token string
---@return boolean
function engine.input.bind(action, token) end

---@param action string
function engine.input.clear_action(action) end

---Unified move stick in [-1..1]. Note: Y is screen-space (Up = -1, Down = +1).
---@return number x, number y
function engine.input.move() end

---Right analog aim stick in [-1..1].
---@return number x, number y
function engine.input.aim() end

---Normalized analog triggers in [0..1].
---@return number left_trigger, number right_trigger
function engine.input.triggers() end

---@return number x, number y
function engine.input.mouse_pos() end

---@return number dx, number dy
function engine.input.mouse_delta() end

---@return number
function engine.input.mouse_wheel() end

---World-space intersection of the cursor ray against terrain (or fallback plane).
---@return number x, number y, number z, boolean has_hit
function engine.input.mouse_world() end

---@param locked boolean
function engine.input.set_cursor_locked(locked) end

---@return boolean
function engine.input.is_cursor_locked() end

---@param deadzone number Radial deadzone in [0.02..0.85]
function engine.input.set_deadzone(deadzone) end

---@return "keyboard_mouse" | "gamepad" | "none"
function engine.input.device() end

---@return boolean
function engine.input.is_gamepad_connected() end

---@return string
function engine.input.gamepad_name() end

---@return boolean
function engine.input.nav_up() end

---@return boolean
function engine.input.nav_down() end

---@return boolean
function engine.input.nav_left() end

---@return boolean
function engine.input.nav_right() end

-- =============================================================================
-- engine.audio
-- =============================================================================

---@class SkiEngineAudio
engine.audio = {}

---@param rel_path string
---@param scope? SkiScope | boolean Pass "persistent" or true to survive scene switches
---@return SkiSoundId | nil
function engine.audio.load(rel_path, scope) end

---@param sound_id SkiSoundId | nil
---@return boolean
function engine.audio.is_valid(sound_id) end

---@param sound_id SkiSoundId
---@return boolean
function engine.audio.unload(sound_id) end

---@param sound_id SkiSoundId
---@param opts? SkiAudioPlayOpts
---@return boolean
function engine.audio.play(sound_id, opts) end

---@param sound_id SkiSoundId
---@param x number
---@param y number
---@param z number
---@param opts? SkiAudioPlayOpts
---@return boolean
function engine.audio.play_3d(sound_id, x, y, z, opts) end

---@param sound_id SkiSoundId
---@param volume? number Default 1.0
---@param pitch? number  Default 1.0
---@return SkiLoopId | nil
function engine.audio.play_loop(sound_id, volume, pitch) end

---@param sound_id SkiSoundId
---@param x number
---@param y number
---@param z number
---@param volume? number   Default 1.0
---@param pitch? number    Default 1.0
---@param min_dist? number Default 4.0
---@param max_dist? number Default 42.0
---@return SkiLoopId | nil
function engine.audio.play_loop_3d(sound_id, x, y, z, volume, pitch, min_dist, max_dist) end

---@param loop_id SkiLoopId
---@param volume number
---@return boolean
function engine.audio.set_loop_volume(loop_id, volume) end

---@param loop_id SkiLoopId
---@param x number
---@param y number
---@param z number
---@return boolean
function engine.audio.set_loop_position(loop_id, x, y, z) end

---@param loop_id SkiLoopId | nil
---@return boolean
function engine.audio.is_loop_valid(loop_id) end

---@param loop_id SkiLoopId
---@return boolean
function engine.audio.stop_loop(loop_id) end

function engine.audio.stop_all_loops() end

---@param volume number 0.0 - 1.0
function engine.audio.set_master_volume(volume) end

---@return number
function engine.audio.get_master_volume() end

---@param volume number 0.0 - 1.0
function engine.audio.set_sfx_volume(volume) end

---@return number
function engine.audio.get_sfx_volume() end

---@return boolean
function engine.audio.is_ready() end

---Streams background music (.ogg/.mp3/.wav) with optional crossfade in seconds.
---@param rel_path string
---@param volume? number   0.0 - 1.0 (default 1.0)
---@param loop? boolean    Default true
---@param fade_sec? number Crossfade duration in seconds (default 0.0)
---@return boolean
function engine.audio.play_music(rel_path, volume, loop, fade_sec) end

---@param fade_sec? number Fade-out duration in seconds (default 0.0 = immediate)
function engine.audio.stop_music(fade_sec) end

---@param paused boolean
function engine.audio.pause_music(paused) end

---@return boolean
function engine.audio.is_music_playing() end

---@return string | nil
function engine.audio.current_music() end

---@param volume number 0.0 - 1.0
function engine.audio.set_music_volume(volume) end

---@return number
function engine.audio.get_music_volume() end

-- =============================================================================
-- engine.storage
-- =============================================================================

---@class SkiEngineStorage
engine.storage = {}

---@param rel_path string Relative path inside game's saves/ directory
---@return boolean
function engine.storage.exists(rel_path) end

---@param rel_path string
---@return boolean
function engine.storage.delete(rel_path) end

---@param rel_path string
---@param text string
---@return boolean
function engine.storage.save_text(rel_path, text) end

---@param rel_path string
---@return string | nil
function engine.storage.load_text(rel_path) end

---@param rel_path string
---@param value any Lua table, array, string, number, or boolean
---@param pretty? boolean Default true
---@return boolean
function engine.storage.save_json(rel_path, value, pretty) end

---@param rel_path string
---@return any
function engine.storage.load_json(rel_path) end

-- =============================================================================
-- engine.time
-- =============================================================================

---@class SkiEngineTime
engine.time = {}

---@return number Monotonic seconds since VM boot
function engine.time.now() end

---@return number Scaled frame delta time in seconds
function engine.time.dt() end

---@return number Unscaled frame delta time in seconds
function engine.time.unscaled_dt() end

---@return number Fixed physics timestep in seconds
function engine.time.fixed_dt() end

---@return number Accumulated scaled elapsed seconds
function engine.time.elapsed() end

---@return number Accumulated unscaled elapsed seconds
function engine.time.unscaled_elapsed() end

---@return integer Total frames ticked
function engine.time.frame() end

---@return integer Current FPS
function engine.time.fps() end

---@param scale number Time scale clamped to [0.0..4.0]
function engine.time.set_scale(scale) end

---@return number
function engine.time.get_scale() end

-- =============================================================================
-- engine.assets
-- =============================================================================

---@class SkiEngineAssets
engine.assets = {}

---@param rel_path string
---@param opts? SkiModelLoadOpts
---@return SkiAssetId | nil
function engine.assets.load_model(rel_path, opts) end

---@param shape SkiPrimitiveShape
---@param desc? SkiPrimitiveDesc
---@param opts? SkiModelLoadOpts
---@return SkiAssetId | nil
function engine.assets.load_primitive(shape, desc, opts) end

---@param rel_path string
---@param opts_or_scope? SkiTextureLoadOpts | SkiScope | boolean
---@param bilinear? boolean
---@return SkiAssetId | nil
function engine.assets.load_texture(rel_path, opts_or_scope, bilinear) end

---@param rel_path string
---@param font_size? integer Default 32
---@param opts? SkiFontLoadOpts
---@return SkiAssetId | nil
function engine.assets.load_font(rel_path, font_size, opts) end

---@param model_id SkiAssetId
---@param tex_id SkiAssetId
---@return boolean
function engine.assets.set_model_texture(model_id, tex_id) end

---@param asset_id SkiAssetId | nil
---@return boolean
function engine.assets.is_valid(asset_id) end

---@param asset_id SkiAssetId | nil
---@return "model" | "texture" | "font" | "none"
function engine.assets.get_type(asset_id) end

---@param asset_id SkiAssetId
---@return boolean
function engine.assets.unload(asset_id) end

---@param scope SkiScope | boolean
function engine.assets.unload_scope(scope) end

---@param model_id SkiAssetId
---@return integer
function engine.assets.model_anim_count(model_id) end

---@param tex_id SkiAssetId
---@return integer width, integer height
function engine.assets.texture_size(tex_id) end

---@return SkiAssetCounts
function engine.assets.counts() end

-- =============================================================================
-- engine.entity
-- =============================================================================

---@class SkiEngineEntity
engine.entity = {}

---@param id SkiEntityId
---@param strength number 0.0 - 4.0 unshadowed glow boost
---@return boolean
function engine.entity.set_emissive(id, strength) end

---@overload fun(id: SkiEntityId, amount: number, r: number, g: number, b: number): boolean
---@param id SkiEntityId
---@param amount number 0.0 - 1.0 post-lighting hit-frame flash
---@param color? SkiRgb01 Default white
---@return boolean
function engine.entity.set_hit_flash(id, amount, color) end

---@param id SkiEntityId
---@param amount number 0.0 - 2.0 vertex wind sway amplitude (trees/banners)
---@return boolean
function engine.entity.set_wind_sway(id, amount) end

---Culls entity inverted-hull outlines beyond max_dist world units (0 = unlimited).
---@param max_dist number
function engine.entity.set_outline_max_dist(max_dist) end

---@param desc_or_model? SkiEntitySpawnDesc | SkiAssetId
---@return SkiEntityId | nil
function engine.entity.spawn(desc_or_model) end

---@param id SkiEntityId
---@return boolean
function engine.entity.destroy(id) end

---@param id SkiEntityId | nil
---@return boolean
function engine.entity.is_valid(id) end

---@return integer
function engine.entity.count() end

---@param id SkiEntityId
---@param x number
---@param y number
---@param z number
---@return boolean
function engine.entity.set_position(id, x, y, z) end

---@param id SkiEntityId
---@return number | nil x, number | nil y, number | nil z
function engine.entity.get_position(id) end

---@param id SkiEntityId
---@param pitch_deg number
---@param yaw_deg number
---@param roll_deg number
---@return boolean
function engine.entity.set_rotation(id, pitch_deg, yaw_deg, roll_deg) end

---@param id SkiEntityId
---@return number | nil pitch_deg, number | nil yaw_deg, number | nil roll_deg
function engine.entity.get_rotation(id) end

---@param id SkiEntityId
---@param sx number
---@param sy? number Defaults to sx
---@param sz? number Defaults to sx
---@return boolean
function engine.entity.set_scale(id, sx, sy, sz) end

---@param id SkiEntityId
---@return number | nil sx, number | nil sy, number | nil sz
function engine.entity.get_scale(id) end

---@overload fun(id: SkiEntityId, color: SkiColor): boolean
---@param id SkiEntityId
---@param r integer
---@param g integer
---@param b integer
---@param a? integer Default 255
---@return boolean
function engine.entity.set_tint(id, r, g, b, a) end

---@param id SkiEntityId
---@return integer | nil r, integer | nil g, integer | nil b, integer | nil a
function engine.entity.get_tint(id) end

---@param id SkiEntityId
---@param spec_strength number
---@param spec_shininess number
---@param rim_strength number
---@return boolean
function engine.entity.set_material_finish(id, spec_strength, spec_shininess, rim_strength) end

---@param id SkiEntityId
---@param visible boolean
---@return boolean
function engine.entity.set_visible(id, visible) end

---@param id SkiEntityId
---@param persistent boolean
---@return boolean
function engine.entity.set_persistent(id, persistent) end

---@param id SkiEntityId
---@param flags integer
---@return boolean
function engine.entity.set_flags(id, flags) end

---@param id SkiEntityId
---@return integer
function engine.entity.get_flags(id) end

---@param id SkiEntityId
---@param tag integer
---@return boolean
function engine.entity.set_tag(id, tag) end

---@param id SkiEntityId
---@return integer
function engine.entity.get_tag(id) end

---@param id SkiEntityId
---@param model_id SkiAssetId | nil
---@return boolean
function engine.entity.set_model(id, model_id) end

---@param id SkiEntityId
---@return SkiAssetId | nil
function engine.entity.get_model(id) end

---@param id SkiEntityId
---@param anim_index integer
---@param loop? boolean       Default true
---@param fps? number         Default 30.0
---@param start_frame? number Optional starting frame for desynchronized soldier animations
---@return boolean
function engine.entity.play_anim(id, anim_index, loop, fps, start_frame) end

---@param id SkiEntityId
---@return boolean
function engine.entity.stop_anim(id) end

---@param id SkiEntityId
---@return number | nil min_x, number | nil min_y, number | nil min_z, number | nil max_x, number | nil max_y, number | nil max_z
function engine.entity.get_bounds(id) end

---@param tag integer
---@return SkiEntityId[]
function engine.entity.find_by_tag(tag) end

-- =============================================================================
-- engine.terrain
-- =============================================================================

---@class SkiEngineTerrain
engine.terrain = {}

---@param size_x number
---@param size_z number
---@param base_y? number        Default 0.0
---@param tint? SkiColor        Default "green"
---@param sync_physics? boolean Default true
---@return boolean
function engine.terrain.create_flat(size_x, size_z, base_y, tint, sync_physics) end

---@param rel_path string
---@param size_x number
---@param max_y number
---@param size_z number
---@param base_y? number        Default 0.0
---@param tint? SkiColor        Default "green"
---@param sync_physics? boolean Default true
---@return boolean
function engine.terrain.load_heightmap(rel_path, size_x, max_y, size_z, base_y, tint, sync_physics) end

---@param grid_res integer      Grid samples per axis (max 254)
---@param size_x number
---@param max_y number
---@param size_z number
---@param base_y? number        Default 0.0
---@param tint? SkiColor        Default "green"
---@param sync_physics? boolean Default true
---@return boolean
function engine.terrain.create_hills(grid_res, size_x, max_y, size_z, base_y, tint, sync_physics) end

---@param tex_id SkiAssetId
---@param keep_procedural_grass? boolean Default false
---@return boolean
function engine.terrain.set_texture(tex_id, keep_procedural_grass) end

---@return boolean
function engine.terrain.sync_physics() end

function engine.terrain.unload() end

---@return boolean
function engine.terrain.is_loaded() end

---@param x number
---@param z number
---@return boolean
function engine.terrain.is_inside(x, z) end

---@param x number
---@param z number
---@return number
function engine.terrain.get_height(x, z) end

---@param x number
---@param z number
---@return number nx, number ny, number nz
function engine.terrain.get_normal(x, z) end

---@param ox number
---@param oy number
---@param oz number
---@param dx number
---@param dy number
---@param dz number
---@param max_dist? number Default 250.0
---@return boolean hit, number | nil hx, number | nil hy, number | nil hz, number | nil nx, number | nil ny, number | nil nz
function engine.terrain.raycast(ox, oy, oz, dx, dy, dz, max_dist) end

---@return number size_x, number size_y, number size_z
function engine.terrain.get_size() end

---@param tiling number
function engine.terrain.set_uv_tiling(tiling) end

-- =============================================================================
-- engine.camera
-- =============================================================================

---@class SkiEngineCamera
engine.camera = {}

function engine.camera.reset() end

---@param mode SkiCameraMode
function engine.camera.set_mode(mode) end

---@return string
function engine.camera.get_mode() end

---@param entity_id SkiEntityId
---@param snap? boolean Default false
function engine.camera.follow_entity(entity_id, snap) end

function engine.camera.clear_follow() end

---@param params SkiTopDownParams
function engine.camera.set_topdown(params) end

---@param params SkiRtsCamParams
function engine.camera.set_rts(params) end

---@return SkiRtsCamState
function engine.camera.get_rts() end

---@param x number
---@param z number
---@param snap? boolean Default false
function engine.camera.jump_to(x, z, snap) end

---@param params SkiOrbitalParams
function engine.camera.set_orbital(params) end

---@param x number
---@param y number
---@param z number
function engine.camera.set_position(x, y, z) end

---@return number x, number y, number z
function engine.camera.get_position() end

---@param x number
---@param y number
---@param z number
function engine.camera.set_target(x, y, z) end

---@return number x, number y, number z
function engine.camera.get_target() end

---@param fovy_deg number
function engine.camera.set_fov(fovy_deg) end

---@return number
function engine.camera.get_fov() end

function engine.camera.snap() end

---@param amount number
function engine.camera.add_shake(amount) end

---@return number
function engine.camera.get_move_speed() end

---Screen-aligned XZ basis vectors (right and forward on the horizontal plane).
---@return number rx, number rz, number fx, number fz
function engine.camera.planar_basis() end

---@param x number
---@param y number
---@param z number
---@return boolean visible, number sx, number sy
function engine.camera.world_to_screen(x, y, z) end

---@param sx number
---@param sy number
---@return number ox, number oy, number oz, number dx, number dy, number dz
function engine.camera.screen_to_ray(sx, sy) end

-- =============================================================================
-- engine.physics
-- =============================================================================

---@class SkiEnginePhysics
engine.physics = {}

---@param x number
---@param y number
---@param z number
function engine.physics.set_gravity(x, y, z) end

---@return number x, number y, number z
function engine.physics.get_gravity() end

---@param layer_a SkiPhysicsLayer | integer
---@param layer_b SkiPhysicsLayer | integer
---@param can_collide boolean
function engine.physics.set_layer_collision(layer_a, layer_b, can_collide) end

---@param layer_a SkiPhysicsLayer | integer
---@param layer_b SkiPhysicsLayer | integer
---@return boolean
function engine.physics.can_layers_collide(layer_a, layer_b) end

---@return boolean
function engine.physics.sync_terrain() end

function engine.physics.clear_terrain() end

---@param entity_id SkiEntityId
---@param desc SkiBodyDesc
---@return SkiBodyId | nil
function engine.physics.attach(entity_id, desc) end

---@param entity_id SkiEntityId
---@return boolean
function engine.physics.detach(entity_id) end

---@param body_id SkiBodyId
---@return boolean
function engine.physics.destroy_body(body_id) end

---@param body_id SkiBodyId | nil
---@return boolean
function engine.physics.is_valid(body_id) end

---@param entity_id SkiEntityId
---@return SkiBodyId | nil
function engine.physics.get_body(entity_id) end

---@param body_id SkiBodyId
---@param x number
---@param y number
---@param z number
---@param activate? boolean Default true
---@return boolean
function engine.physics.set_position(body_id, x, y, z, activate) end

---@param body_id SkiBodyId
---@return number | nil x, number | nil y, number | nil z
function engine.physics.get_position(body_id) end

---@param body_id SkiBodyId
---@param pitch_deg number
---@param yaw_deg number
---@param roll_deg number
---@param activate? boolean Default true
---@return boolean
function engine.physics.set_rotation(body_id, pitch_deg, yaw_deg, roll_deg, activate) end

---@param body_id SkiBodyId
---@param vx number
---@param vy number
---@param vz number
---@return boolean
function engine.physics.set_velocity(body_id, vx, vy, vz) end

---@param body_id SkiBodyId
---@return number | nil vx, number | nil vy, number | nil vz
function engine.physics.get_velocity(body_id) end

---@param body_id SkiBodyId
---@param wx number
---@param wy number
---@param wz number
---@return boolean
function engine.physics.set_angular_velocity(body_id, wx, wy, wz) end

---@param body_id SkiBodyId
---@param ix number
---@param iy number
---@param iz number
---@return boolean
function engine.physics.apply_impulse(body_id, ix, iy, iz) end

---@param body_id SkiBodyId
---@param fx number
---@param fy number
---@param fz number
---@return boolean
function engine.physics.apply_force(body_id, fx, fy, fz) end

---@param body_id SkiBodyId
---@param layer SkiPhysicsLayer | integer
---@return boolean
function engine.physics.set_layer(body_id, layer) end

---@param body_id SkiBodyId
---@param factor number
---@return boolean
function engine.physics.set_gravity_factor(body_id, factor) end

---@return SkiPhysicsEvent[]
function engine.physics.get_events() end

function engine.physics.clear_events() end

---@param ox number
---@param oy number
---@param oz number
---@param dx number
---@param dy number
---@param dz number
---@param max_dist? number        Default 200.0
---@param layer_mask? SkiLayerMask Default all layers
---@param ignore_entity? SkiEntityId
---@return SkiRaycastHit | nil
function engine.physics.raycast(ox, oy, oz, dx, dy, dz, max_dist, layer_mask, ignore_entity) end

---@param cx number
---@param cy number
---@param cz number
---@param radius number
---@param layer_mask? SkiLayerMask Default all layers
---@param ignore_entity? SkiEntityId
---@param max_results? integer     Default 64 (max 256)
---@return SkiEntityId[]
function engine.physics.overlap_sphere(cx, cy, cz, radius, layer_mask, ignore_entity, max_results) end

---@return SkiPhysicsStats
function engine.physics.stats() end

---Enables or disables Jolt LinearCast CCD on a dynamic body at runtime.
---@param body_id SkiBodyId
---@param enabled boolean
---@return boolean
function engine.physics.set_ccd(body_id, enabled) end

---@param body_id SkiBodyId
---@return boolean
function engine.physics.get_ccd(body_id) end

-- =============================================================================
-- engine.env
-- =============================================================================

---@class SkiEngineEnv
engine.env = {}

function engine.env.clear_point_lights() end

---@param x number
---@param y number
---@param z number
---@param color SkiRgb01
---@param radius? number    Default 6.0
---@param intensity? number Default 1.0 (max 8.0)
---@return boolean
function engine.env.add_point_light(x, y, z, color, radius, intensity) end

---@param preset SkiEnvPreset
function engine.env.apply_preset(preset) end

---@param x number
---@param y number
---@param z number
function engine.env.set_sun_direction(x, y, z) end

---@param azimuth_deg number
---@param elevation_deg number
function engine.env.set_sun_angles(azimuth_deg, elevation_deg) end

---@param enabled boolean
---@param speed? number Radians per second
function engine.env.set_sun_orbit(enabled, speed) end

---@overload fun(rgb: SkiRgb01)
---@param r number 0..1 or 0..255
---@param g number
---@param b number
function engine.env.set_sun_color(r, g, b) end

---@param horizon SkiRgb01
---@param mid SkiRgb01
---@param zenith SkiRgb01
function engine.env.set_sky_colors(horizon, mid, zenith) end

---@param rgb SkiRgb01
function engine.env.set_ground_bounce(rgb) end

---@param enabled boolean
---@param start? number
---@param density? number
function engine.env.set_fog(enabled, start, density) end

---@param enabled boolean
function engine.env.set_clouds(enabled) end

---Configures inverted-hull ink outlines. Typical width at top-down distance ~18 is 0.002 - 0.004.
---@param enabled boolean
---@param width? number
---@param color? SkiRgb01
function engine.env.set_outline(enabled, width, color) end

---@param mode SkiStyleMode
function engine.env.set_style(mode) end

---Replaces the 4-band 1D toon shading ramp LUT. Each band is { r, g, b, threshold }.
---@param bands { [1]: number[], [2]: number[], [3]: number[], [4]: number[] }
function engine.env.set_toon_ramp(bands) end

---@param frustum_size number
---@param distance? number
---@param near? number
---@param far? number
function engine.env.set_shadow_bounds(frustum_size, distance, near, far) end

-- =============================================================================
-- engine.particles
-- =============================================================================

---@class SkiEngineParticles
engine.particles = {}

function engine.particles.clear() end

---@return integer
function engine.particles.count() end

---@param enabled boolean
---@param x? number
---@param y? number
---@param z? number
function engine.particles.set_smoke_emitter(enabled, x, y, z) end

---@param enabled boolean
---@param dx? number
---@param dy? number
---@param dz? number
---@param strength? number
function engine.particles.set_wind(enabled, dx, dy, dz, strength) end

---@param x number
---@param y number
---@param z number
---@param count? integer Default 24
function engine.particles.prewarm_leaves(x, y, z, count) end

---@param enabled boolean
function engine.particles.set_speed_lines(enabled) end

---@param amount number
function engine.particles.add_shake(amount) end

---@param x number
---@param y number
---@param z number
---@param scale? number Default 1.0
---@param tint? SkiColor
function engine.particles.spawn_smoke(x, y, z, scale, tint) end

---@param x number
---@param y number
---@param z number
function engine.particles.spawn_small_explosion(x, y, z) end

---@param x number
---@param y number
---@param z number
function engine.particles.spawn_big_explosion(x, y, z) end

---@param x number
---@param y number
---@param z number
---@param fx number
---@param fy number
---@param fz number
function engine.particles.spawn_muzzle_flash(x, y, z, fx, fy, fz) end

---@param bank SkiParticleSfxBank
function engine.particles.bind_sfx(bank) end

-- =============================================================================
-- engine.ui
-- =============================================================================

---@class SkiEngineUI
engine.ui = {}

---@return number width, number height
function engine.ui.virtual_size() end

---@return number
function engine.ui.scale() end

---@param anchor SkiUIAnchor
---@param ox number
---@param oy number
---@param w number
---@param h number
---@return SkiRect
function engine.ui.anchor_rect(anchor, ox, oy, w, h) end

---@param text string
---@param font_size? number  Default 20.0
---@param font_id? SkiAssetId
---@return number width, number height
function engine.ui.measure_text(text, font_size, font_id) end

---@param font_id SkiAssetId | nil
function engine.ui.set_default_font(font_id) end

---@param index integer
function engine.ui.set_focus(index) end

function engine.ui.reset_focus() end

---@return integer
function engine.ui.get_focus() end

---@param alpha? number Default 0.55
function engine.ui.dim_backdrop(alpha) end

---@param rect SkiRectInput
---@param opts? SkiUIPanelOpts
function engine.ui.panel(rect, opts) end

---@param tex_id SkiAssetId
---@param rect SkiRectInput
---@param left integer
---@param top integer
---@param right integer
---@param bottom integer
---@param tint? SkiColor
function engine.ui.nine_slice(tex_id, rect, left, top, right, bottom, tint) end

---@param tex_id SkiAssetId
---@param rect SkiRectInput
---@param tint? SkiColor
function engine.ui.image(tex_id, rect, tint) end

---@param text string
---@param x number
---@param y number
---@param font_size? number     Default 20.0
---@param color? SkiColor
---@param align? SkiUITextAlign Default "left"
---@param font_id? SkiAssetId
function engine.ui.label(text, x, y, font_size, color, align, font_id) end

---@param rect SkiRectInput
---@param value_01 number Clamped to [0..1]
---@param opts? SkiUIProgressBarOpts
function engine.ui.progress_bar(rect, value_01, opts) end

---@param rect SkiRectInput
---@param label string
---@param opts_or_enabled? SkiUIButtonOpts | boolean Default true
---@return boolean clicked
function engine.ui.button(rect, label, opts_or_enabled) end

---@param rect SkiRectInput
---@param opts SkiUICardOpts
---@return boolean picked
function engine.ui.card(rect, opts) end

---Renders an elevating Total War-style sprite unit card with HP/morale bars.
---@param rect SkiRectInput
---@param opts SkiUIUnitCardOpts
---@return boolean clicked, boolean hovered
function engine.ui.unit_card(rect, opts) end

---Renders a 9-slice sprite (or fallback vector) drag-selection marquee box.
---@param rect SkiRectInput
---@param opts? SkiUIMarqueeOpts
function engine.ui.marquee(rect, opts) end

---Returns true if the mouse cursor is currently inside `rect` (virtual UI coords).
---@param rect SkiRectInput
---@return boolean
function engine.ui.is_hovered(rect) end

---Configures the active 9-slice sprite skin (pass nil to revert to vector fallback).
---@param skin SkiUISkinOpts | nil
function engine.ui.set_skin(skin) end

---Clears the active sprite skin and reverts to vector fallback.
function engine.ui.clear_skin() end

---@return boolean
function engine.ui.has_skin() end

---Sets a custom sprite cursor and hides the OS cursor (pass nil to restore OS cursor).
---@param tex_id SkiAssetId | nil
---@param opts? SkiUICursorOpts
function engine.ui.set_cursor(tex_id, opts) end

---Clears the custom sprite cursor and restores the OS cursor.
function engine.ui.clear_cursor() end

-- =============================================================================
-- engine.tactical
-- =============================================================================

---@class SkiEngineTactical
engine.tactical = {}

---Clears all queued 3D terrain-hugging tactical overlays.
function engine.tactical.clear() end

---Returns the number of queued tactical overlay primitives.
---@return integer
function engine.tactical.count() end

---Sets the default vertical lift above terrain height (default 0.09).
---@param y_offset number
function engine.tactical.set_height_offset(y_offset) end

---@return number
function engine.tactical.get_height_offset() end

---Draws a terrain-hugging selection/perimeter ring (with optional translucent fill).
---@param x number
---@param z number
---@param radius number
---@param opts? SkiTacticalRingOpts | SkiColor
---@return boolean
function engine.tactical.ring(x, z, radius, opts) end

---Draws a terrain-hugging filled dot (e.g. RMB formation soldier ghost pip).
---@param x number
---@param z number
---@param radius number
---@param opts? SkiTacticalDotOpts | SkiColor
---@return boolean
function engine.tactical.dot(x, z, radius, opts) end

---Draws a terrain-hugging line ribbon subdivided across hills.
---@param x1 number
---@param z1 number
---@param x2 number
---@param z2 number
---@param opts? SkiTacticalLineOpts | SkiColor
---@return boolean
function engine.tactical.line(x1, z1, x2, z2, opts) end

---Draws a terrain-hugging move/attack order arrow.
---@param x1 number
---@param z1 number
---@param x2 number
---@param z2 number
---@param opts? SkiTacticalArrowOpts | SkiColor
---@return boolean
function engine.tactical.arrow(x1, z1, x2, z2, opts) end

---Draws a terrain-hugging firing/facing arc (`yaw_deg`: 0 = +Z, 90 = +X).
---@param x number
---@param z number
---@param inner_radius number
---@param outer_radius number
---@param yaw_deg number
---@param sweep_deg number
---@param opts? SkiTacticalArcOpts | SkiColor
---@return boolean
function engine.tactical.arc(x, z, inner_radius, outer_radius, yaw_deg, sweep_deg, opts) end

---Draws a multi-segment terrain-hugging path (with optional arrowhead on final segment).
---@param points SkiXZPoint[]
---@param opts? SkiTacticalPolylineOpts
---@return boolean
function engine.tactical.polyline(points, opts) end