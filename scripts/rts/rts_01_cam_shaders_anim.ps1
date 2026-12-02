#Requires -Version 5.1
<#
.SYNOPSIS
  Phase 1A — RTS Camera (SKI_CAM_RTS), Living Battlefield Shaders, Wind Sway & Anim Start-Frame + Step 28 Self-Test.
.DESCRIPTION
  Idempotent patch script for the rts-engine branch of ski_engine.
  Safe to re-run; validates every anchor before writing UTF-8 (no BOM).
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
if (-not (Test-Path (Join-Path $RepoRoot "CMakeLists.txt"))) {
    throw "Expected ski_engine repo root at '$RepoRoot' (CMakeLists.txt not found)."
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
    if (-not (Test-Path $fullPath)) {
        throw "Missing file: $RelPath"
    }

    $raw  = [System.IO.File]::ReadAllText($fullPath)
    $norm = $raw -replace "`r`n", "`n"

    if ($norm.Contains($AlreadyMarker)) {
        Write-Host "  [SKIP] $RelPath ($Tag)" -ForegroundColor DarkGray
        return
    }

    $findNorm = $Find -replace "`r`n", "`n"
    $replNorm = $Replace -replace "`r`n", "`n"

    $idx = $norm.IndexOf($findNorm, [System.StringComparison]::Ordinal)
    if ($idx -lt 0) {
        throw "Anchor not found in '$RelPath' for patch '$Tag'. Aborting to prevent partial edits."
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
    if (-not (Test-Path $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    $norm = ($Content -replace "`r`n", "`n").TrimStart("`n")
    [System.IO.File]::WriteAllText($fullPath, $norm, $Utf8NoBom)
    Write-Host "  [WRITE] $RelPath" -ForegroundColor Cyan
}

Write-Host "=== Phase 1A: RTS Camera, Battlefield Shaders, Wind Sway & Anim Phase ===" -ForegroundColor Yellow

# =============================================================================
# 1. src/render/camera_ctrl.h
# =============================================================================
Patch-TextFile -RelPath "src/render/camera_ctrl.h" -Tag "SKI_CAM_RTS enum" `
    -AlreadyMarker "SKI_CAM_RTS" `
    -Find @'
typedef enum SkiCameraMode {
    SKI_CAM_TOPDOWN = 0, // Primary gameplay mode: angled follow + aim look-ahead
    SKI_CAM_ORBITAL,     // Orbit around a target or entity
    SKI_CAM_FREE,        // Debug / fly camera (WASD/Left-Stick + Mouse/Right-Stick)
    SKI_CAM_FIXED        // Static / scripted camera (menus, cutscenes)
} SkiCameraMode;
'@ `
    -Replace @'
typedef enum SkiCameraMode {
    SKI_CAM_TOPDOWN = 0, // Primary gameplay mode: angled follow + aim look-ahead
    SKI_CAM_ORBITAL,     // Orbit around a target or entity
    SKI_CAM_FREE,        // Debug / fly camera (WASD/Left-Stick + Mouse/Right-Stick)
    SKI_CAM_FIXED,       // Static / scripted camera (menus, cutscenes)
    SKI_CAM_RTS          // Total War-style RTS camera: altitude-to-pitch curve, WASD/edge pan, MMB orbit
} SkiCameraMode;
'@

Patch-TextFile -RelPath "src/render/camera_ctrl.h" -Tag "SkiRtsCamParams struct" `
    -AlreadyMarker "typedef struct SkiRtsCamParams" `
    -Find @'
    bool allow_wheel_zoom;    // Enable scroll zoom in top-down mode (default true)
} SkiTopDownParams;

typedef struct SkiCameraCtrl {
'@ `
    -Replace @'
    bool allow_wheel_zoom;    // Enable scroll zoom in top-down mode (default true)
} SkiTopDownParams;

typedef struct SkiRtsCamParams {
    float altitude;           // Target height above terrain focus (default 28.0)
    float min_altitude;       // Low eye-level clash altitude (default 6.0)
    float max_altitude;       // High tactical overview altitude (default 72.0)
    float pitch_low_deg;      // Pitch at min_altitude (default 22.0)
    float pitch_high_deg;     // Pitch at max_altitude (default 68.0)
    float pitch_offset_deg;   // Manual MMB pitch tilt offset (clamped [-18, +18])
    float yaw_deg;            // Target horizontal yaw in degrees (0 = camera at +Z looking -Z)
    float pan_speed_min;      // Pan speed at min_altitude in units/sec (default 14.0)
    float pan_speed_max;      // Pan speed at max_altitude in units/sec (default 68.0)
    float fast_pan_mult;      // Shift-pan multiplier (default 2.0)
    float zoom_speed;         // Proportional wheel zoom factor per notch (default 0.14)
    float rotate_speed_deg;   // Q/E keyboard yaw speed in deg/sec (default 75.0)
    float mmb_yaw_sens;       // MMB drag yaw sensitivity (default 0.28)
    float mmb_pitch_sens;     // MMB drag pitch sensitivity (default 0.20)
    float edge_scroll_margin; // Edge-pan border in pixels (default 14.0; <=0 disables)
    float damping;            // Exponential smoothing rate (default 10.0)
    float target_y_offset;    // Vertical offset above terrain height (default 1.0)
    float min_x;              // Map clamp bounds
    float max_x;
    float min_z;
    float max_z;
    bool clamp_to_bounds;     // Clamp focus XZ to [min_x..max_x, min_z..max_z] (default true)
    bool clamp_to_terrain;    // Also clamp focus XZ inside loaded terrain extents (default true)
    bool allow_wasd;          // Enable WASD / Arrow panning (default true)
    bool allow_qe_rotate;     // Enable Q/E smooth yaw rotation (default true)
    bool allow_edge_scroll;   // Enable mouse edge panning (default true)
    bool allow_mmb_orbit;     // Enable Middle Mouse Button orbit & tilt (default true)
    bool allow_wheel_zoom;    // Enable scroll wheel altitude zoom (default true)
} SkiRtsCamParams;

typedef struct SkiCameraCtrl {
'@

Patch-TextFile -RelPath "src/render/camera_ctrl.h" -Tag "RTS fields on SkiCameraCtrl" `
    -AlreadyMarker "SkiRtsCamParams rts;" `
    -Find @'
    // Top-down configuration
    SkiTopDownParams topdown;

    // Orbital configuration
'@ `
    -Replace @'
    // Top-down configuration
    SkiTopDownParams topdown;

    // RTS configuration & smoothed state
    SkiRtsCamParams rts;
    Vector3 rts_target_focus;
    float rts_smooth_altitude;
    float rts_smooth_yaw_deg;
    float rts_smooth_pitch_deg;

    // Orbital configuration
'@

Patch-TextFile -RelPath "src/render/camera_ctrl.h" -Tag "RTS API declarations" `
    -AlreadyMarker "SkiCameraDefaultRtsParams" `
    -Find @'
SkiTopDownParams SkiCameraDefaultTopDownParams(void);
SkiCameraCtrl SkiCameraInit(bool headless);
'@ `
    -Replace @'
SkiTopDownParams SkiCameraDefaultTopDownParams(void);
SkiRtsCamParams SkiCameraDefaultRtsParams(void);
SkiCameraCtrl SkiCameraInit(bool headless);
'@

Patch-TextFile -RelPath "src/render/camera_ctrl.h" -Tag "RTS setter declarations" `
    -AlreadyMarker "SkiCameraJumpTo" `
    -Find @'
void SkiCameraSetTopDownParams(SkiCameraCtrl *cam, SkiTopDownParams params);
void SkiCameraSetPosition(SkiCameraCtrl *cam, Vector3 pos);
'@ `
    -Replace @'
void SkiCameraSetTopDownParams(SkiCameraCtrl *cam, SkiTopDownParams params);
void SkiCameraSetRtsParams(SkiCameraCtrl *cam, SkiRtsCamParams params);
void SkiCameraJumpTo(SkiCameraCtrl *cam, const SkiTerrain *terrain, float x, float z, bool snap);
float SkiCameraGetRtsPitchDeg(const SkiCameraCtrl *cam);
void SkiCameraSetPosition(SkiCameraCtrl *cam, Vector3 pos);
'@

# =============================================================================
# 2. src/render/camera_ctrl.c
# =============================================================================
Patch-TextFile -RelPath "src/render/camera_ctrl.c" -Tag "RTS helper functions" `
    -AlreadyMarker "ClampRtsFocusToBounds" `
    -Find @'
SkiTopDownParams SkiCameraDefaultTopDownParams(void) {
'@ `
    -Replace @'
static void ClampRtsFocusToBounds(const SkiCameraCtrl *cam, const SkiTerrain *terrain,
                                  float *x, float *z) {
    if (!cam || !x || !z) return;
    float minX = -1e6f, maxX = 1e6f;
    float minZ = -1e6f, maxZ = 1e6f;

    if (cam->rts.clamp_to_bounds) {
        if (cam->rts.min_x > minX) minX = cam->rts.min_x;
        if (cam->rts.max_x < maxX) maxX = cam->rts.max_x;
        if (cam->rts.min_z > minZ) minZ = cam->rts.min_z;
        if (cam->rts.max_z < maxZ) maxZ = cam->rts.max_z;
    }

    if (cam->rts.clamp_to_terrain && terrain && terrain->loaded) {
        float halfX = fmaxf(0.0f, terrain->size.x * 0.5f - 2.0f);
        float halfZ = fmaxf(0.0f, terrain->size.z * 0.5f - 2.0f);
        if (-halfX > minX) minX = -halfX;
        if ( halfX < maxX) maxX =  halfX;
        if (-halfZ > minZ) minZ = -halfZ;
        if ( halfZ < maxZ) maxZ =  halfZ;
    }

    if (minX > maxX) { float mid = 0.5f * (minX + maxX); minX = maxX = mid; }
    if (minZ > maxZ) { float mid = 0.5f * (minZ + maxZ); minZ = maxZ = mid; }

    *x = Clamp(*x, minX, maxX);
    *z = Clamp(*z, minZ, maxZ);
}

static float ComputeRtsPitchForAltitude(const SkiRtsCamParams *rts, float altitude) {
    float span  = fmaxf(0.01f, rts->max_altitude - rts->min_altitude);
    float t     = Clamp((altitude - rts->min_altitude) / span, 0.0f, 1.0f);
    float curve = powf(t, 0.72f);
    float base  = Lerp(rts->pitch_low_deg, rts->pitch_high_deg, curve);
    return Clamp(base + rts->pitch_offset_deg, 12.0f, 82.0f);
}

SkiRtsCamParams SkiCameraDefaultRtsParams(void) {
    return (SkiRtsCamParams){
        .altitude           = 28.0f,
        .min_altitude       = 6.0f,
        .max_altitude       = 72.0f,
        .pitch_low_deg      = 22.0f,
        .pitch_high_deg     = 68.0f,
        .pitch_offset_deg   = 0.0f,
        .yaw_deg            = 0.0f,
        .pan_speed_min      = 14.0f,
        .pan_speed_max      = 68.0f,
        .fast_pan_mult      = 2.0f,
        .zoom_speed         = 0.14f,
        .rotate_speed_deg   = 75.0f,
        .mmb_yaw_sens       = 0.28f,
        .mmb_pitch_sens     = 0.20f,
        .edge_scroll_margin = 14.0f,
        .damping            = 10.0f,
        .target_y_offset    = 1.0f,
        .min_x              = -120.0f,
        .max_x              = 120.0f,
        .min_z              = -120.0f,
        .max_z              = 120.0f,
        .clamp_to_bounds    = true,
        .clamp_to_terrain   = true,
        .allow_wasd         = true,
        .allow_qe_rotate    = true,
        .allow_edge_scroll  = true,
        .allow_mmb_orbit    = true,
        .allow_wheel_zoom   = true
    };
}

SkiTopDownParams SkiCameraDefaultTopDownParams(void) {
'@

Patch-TextFile -RelPath "src/render/camera_ctrl.c" -Tag "RTS init in SkiCameraReset" `
    -AlreadyMarker "cam->rts      = SkiCameraDefaultRtsParams();" `
    -Find @'
    cam->headless = headless;
    cam->mode     = SKI_CAM_TOPDOWN;
    cam->topdown  = SkiCameraDefaultTopDownParams();
'@ `
    -Replace @'
    cam->headless = headless;
    cam->mode     = SKI_CAM_TOPDOWN;
    cam->topdown  = SkiCameraDefaultTopDownParams();
    cam->rts      = SkiCameraDefaultRtsParams();
    cam->rts_target_focus     = (Vector3){ 0.0f, 0.0f, 0.0f };
    cam->rts_smooth_altitude  = cam->rts.altitude;
    cam->rts_smooth_yaw_deg   = cam->rts.yaw_deg;
    cam->rts_smooth_pitch_deg = ComputeRtsPitchForAltitude(&cam->rts, cam->rts.altitude);
'@

Patch-TextFile -RelPath "src/render/camera_ctrl.c" -Tag "SKI_CAM_RTS in SetMode & GetModeName" `
    -AlreadyMarker 'case SKI_CAM_RTS:' `
    -Find @'
    } else if (mode == SKI_CAM_TOPDOWN) {
        cam->look_ahead_curr = (Vector3){ 0.0f, 0.0f, 0.0f };
    }
}

const char *SkiCameraGetModeName(SkiCameraMode mode) {
    switch (mode) {
        case SKI_CAM_TOPDOWN: return "topdown";
        case SKI_CAM_ORBITAL: return "orbital";
        case SKI_CAM_FREE:    return "free";
        case SKI_CAM_FIXED:   return "fixed";
        default:              return "unknown";
    }
}
'@ `
    -Replace @'
    } else if (mode == SKI_CAM_TOPDOWN) {
        cam->look_ahead_curr = (Vector3){ 0.0f, 0.0f, 0.0f };
    } else if (mode == SKI_CAM_RTS) {
        cam->rts_target_focus     = cam->anchor_pos;
        cam->rts_smooth_altitude  = cam->rts.altitude;
        cam->rts_smooth_yaw_deg   = cam->rts.yaw_deg;
        cam->rts_smooth_pitch_deg = ComputeRtsPitchForAltitude(&cam->rts, cam->rts.altitude);
        cam->snap_next_update     = true;
    }
}

const char *SkiCameraGetModeName(SkiCameraMode mode) {
    switch (mode) {
        case SKI_CAM_TOPDOWN: return "topdown";
        case SKI_CAM_ORBITAL: return "orbital";
        case SKI_CAM_FREE:    return "free";
        case SKI_CAM_FIXED:   return "fixed";
        case SKI_CAM_RTS:     return "rts";
        default:              return "unknown";
    }
}
'@

Patch-TextFile -RelPath "src/render/camera_ctrl.c" -Tag "RTS setters & JumpTo" `
    -AlreadyMarker "void SkiCameraSetRtsParams(" `
    -Find @'
void SkiCameraSetPosition(SkiCameraCtrl *cam, Vector3 pos) {
'@ `
    -Replace @'
void SkiCameraSetRtsParams(SkiCameraCtrl *cam, SkiRtsCamParams params) {
    if (!cam) return;
    params.min_altitude     = fmaxf(2.0f, params.min_altitude);
    params.max_altitude     = fmaxf(params.min_altitude, params.max_altitude);
    params.altitude         = Clamp(params.altitude, params.min_altitude, params.max_altitude);
    params.pitch_low_deg    = Clamp(params.pitch_low_deg, 12.0f, 82.0f);
    params.pitch_high_deg   = Clamp(params.pitch_high_deg, 12.0f, 82.0f);
    params.pitch_offset_deg = Clamp(params.pitch_offset_deg, -18.0f, 18.0f);
    params.pan_speed_min    = fmaxf(1.0f, params.pan_speed_min);
    params.pan_speed_max    = fmaxf(params.pan_speed_min, params.pan_speed_max);
    params.fast_pan_mult    = fmaxf(1.0f, params.fast_pan_mult);
    params.zoom_speed       = Clamp(params.zoom_speed, 0.01f, 0.50f);
    params.rotate_speed_deg = fmaxf(0.0f, params.rotate_speed_deg);
    params.damping          = fmaxf(0.0f, params.damping);
    cam->rts = params;
}

void SkiCameraJumpTo(SkiCameraCtrl *cam, const SkiTerrain *terrain, float x, float z, bool snap) {
    if (!cam) return;
    ClampRtsFocusToBounds(cam, terrain, &x, &z);
    float y = 0.0f;
    if (terrain && terrain->loaded) {
        y = SkiTerrainIsInside(terrain, x, z) ? SkiTerrainGetHeight(terrain, x, z) : terrain->base_y;
    }
    cam->rts_target_focus = (Vector3){ x, y, z };
    cam->anchor_pos       = cam->rts_target_focus;
    if (snap) {
        cam->snap_next_update = true;
    }
}

float SkiCameraGetRtsPitchDeg(const SkiCameraCtrl *cam) {
    return cam ? cam->rts_smooth_pitch_deg : 45.0f;
}

void SkiCameraSetPosition(SkiCameraCtrl *cam, Vector3 pos) {
'@

Patch-TextFile -RelPath "src/render/camera_ctrl.c" -Tag "Sync rts_target_focus in SetTarget" `
    -AlreadyMarker "cam->rts_target_focus = target;" `
    -Find @'
void SkiCameraSetTarget(SkiCameraCtrl *cam, Vector3 target) {
    if (!cam) return;
    cam->anchor_pos      = target;
    cam->smooth_focus    = target;
    cam->base_cam.target = target;
    SyncAnglesFromCurrentCamera(cam);
}
'@ `
    -Replace @'
void SkiCameraSetTarget(SkiCameraCtrl *cam, Vector3 target) {
    if (!cam) return;
    cam->anchor_pos       = target;
    cam->rts_target_focus = target;
    cam->smooth_focus     = target;
    cam->base_cam.target  = target;
    SyncAnglesFromCurrentCamera(cam);
}
'@

Patch-TextFile -RelPath "src/render/camera_ctrl.c" -Tag "PlanarBasis RTS support" `
    -AlreadyMarker "cam->mode == SKI_CAM_RTS" `
    -Find @'
        if (cam->mode == SKI_CAM_TOPDOWN) {
            float yaw = cam->topdown.yaw_deg * DEG2RAD;
            fwd = (Vector3){ -sinf(yaw), 0.0f, -cosf(yaw) };
        } else {
'@ `
    -Replace @'
        if (cam->mode == SKI_CAM_TOPDOWN) {
            float yaw = cam->topdown.yaw_deg * DEG2RAD;
            fwd = (Vector3){ -sinf(yaw), 0.0f, -cosf(yaw) };
        } else if (cam->mode == SKI_CAM_RTS) {
            float yaw = cam->rts_smooth_yaw_deg * DEG2RAD;
            fwd = (Vector3){ -sinf(yaw), 0.0f, -cosf(yaw) };
        } else {
'@

Patch-TextFile -RelPath "src/render/camera_ctrl.c" -Tag "UpdateRts implementation & switch dispatch" `
    -AlreadyMarker "static void UpdateRts(" `
    -Find @'
void SkiCameraUpdate(SkiCameraCtrl *cam, float dt,
                     const SkiEntityPool *entities,
                     const SkiInput *input,
                     const SkiTerrain *terrain) {
    if (!cam) return;
    if (dt < 0.0f) dt = 0.0f;

    cam->time += dt;
    cam->prev_pos = cam->base_cam.position;

    switch (cam->mode) {
        case SKI_CAM_TOPDOWN:
            UpdateTopDown(cam, dt, entities, input, terrain);
            break;
        case SKI_CAM_ORBITAL:
            UpdateOrbital(cam, dt, entities, input, terrain);
            break;
        case SKI_CAM_FREE:
            UpdateFree(cam, dt, input, terrain);
            break;
        case SKI_CAM_FIXED:
        default:
            break;
    }
'@ `
    -Replace @'
static void UpdateRts(SkiCameraCtrl *cam, float dt,
                      const SkiInput *input,
                      const SkiTerrain *terrain) {
    // 1. Proportional scroll-wheel altitude zoom (gently relaxes manual pitch tilt)
    if (input && cam->rts.allow_wheel_zoom && fabsf(input->mouse_wheel) > 0.001f) {
        float zoomMult = Clamp(1.0f - input->mouse_wheel * cam->rts.zoom_speed, 0.65f, 1.45f);
        cam->rts.altitude = Clamp(cam->rts.altitude * zoomMult,
                                  cam->rts.min_altitude, cam->rts.max_altitude);
        cam->rts.pitch_offset_deg *= 0.88f;
    }

    // 2. Smooth MMB orbit/tilt & Q/E yaw rotation
    bool mmbDown = false;
    if (input && !cam->headless) {
        mmbDown = IsMouseButtonDown(MOUSE_BUTTON_MIDDLE);
        if (cam->rts.allow_mmb_orbit && mmbDown) {
            cam->rts.yaw_deg -= input->mouse_delta.x * cam->rts.mmb_yaw_sens;
            cam->rts.pitch_offset_deg = Clamp(
                cam->rts.pitch_offset_deg + input->mouse_delta.y * cam->rts.mmb_pitch_sens,
                -18.0f, 18.0f);
        }
        if (cam->rts.allow_qe_rotate) {
            if (IsKeyDown(KEY_Q)) cam->rts.yaw_deg -= cam->rts.rotate_speed_deg * dt;
            if (IsKeyDown(KEY_E)) cam->rts.yaw_deg += cam->rts.rotate_speed_deg * dt;
        }
    }

    // 3. Altitude-scaled WASD / Arrow / Screen-Edge panning
    float panX   = 0.0f;
    float panFwd = 0.0f;
    bool fastPan = false;

    if (input && !cam->headless) {
        if (cam->rts.allow_wasd) {
            if (IsKeyDown(KEY_W) || IsKeyDown(KEY_UP))    panFwd += 1.0f;
            if (IsKeyDown(KEY_S) || IsKeyDown(KEY_DOWN))  panFwd -= 1.0f;
            if (IsKeyDown(KEY_D) || IsKeyDown(KEY_RIGHT)) panX   += 1.0f;
            if (IsKeyDown(KEY_A) || IsKeyDown(KEY_LEFT))  panX   -= 1.0f;
        }
        if (cam->rts.allow_edge_scroll && !mmbDown && cam->rts.edge_scroll_margin > 0.5f &&
            IsWindowFocused() && IsCursorOnScreen()) {
            float sw = (float)GetScreenWidth();
            float sh = (float)GetScreenHeight();
            float m  = cam->rts.edge_scroll_margin;
            float mx = input->mouse_pos.x;
            float my = input->mouse_pos.y;
            if (mx >= 0.0f && mx < sw && my >= 0.0f && my < sh) {
                if (mx < m)           panX   -= 1.0f;
                else if (mx > sw - m) panX   += 1.0f;
                if (my < m)           panFwd += 1.0f;
                else if (my > sh - m) panFwd -= 1.0f;
            }
        }
        fastPan = IsKeyDown(KEY_LEFT_SHIFT) || IsKeyDown(KEY_RIGHT_SHIFT);
    }

    float panLenSq = panX * panX + panFwd * panFwd;
    if (panLenSq > 0.0001f) {
        if (panLenSq > 1.0f) {
            float invLen = 1.0f / sqrtf(panLenSq);
            panX   *= invLen;
            panFwd *= invLen;
        }
        float span     = fmaxf(0.01f, cam->rts.max_altitude - cam->rts.min_altitude);
        float altT     = Clamp((cam->rts_smooth_altitude - cam->rts.min_altitude) / span, 0.0f, 1.0f);
        float panSpeed = Lerp(cam->rts.pan_speed_min, cam->rts.pan_speed_max, altT);
        if (fastPan) panSpeed *= cam->rts.fast_pan_mult;

        Vector3 right, forward;
        SkiCameraGetPlanarBasis(cam, &right, &forward);
        Vector3 moveDelta = Vector3Add(
            Vector3Scale(right,   panX * panSpeed * dt),
            Vector3Scale(forward, panFwd * panSpeed * dt)
        );
        cam->rts_target_focus.x += moveDelta.x;
        cam->rts_target_focus.z += moveDelta.z;
    }

    // 4. Map boundary clamp & smooth terrain height following
    ClampRtsFocusToBounds(cam, terrain, &cam->rts_target_focus.x, &cam->rts_target_focus.z);

    float groundY = 0.0f;
    if (terrain && terrain->loaded) {
        groundY = SkiTerrainIsInside(terrain, cam->rts_target_focus.x, cam->rts_target_focus.z)
            ? SkiTerrainGetHeight(terrain, cam->rts_target_focus.x, cam->rts_target_focus.z)
            : terrain->base_y;
    }
    cam->rts_target_focus.y = groundY;
    cam->anchor_pos         = cam->rts_target_focus;

    Vector3 desiredFocus = {
        cam->rts_target_focus.x,
        groundY + cam->rts.target_y_offset,
        cam->rts_target_focus.z
    };
    float desiredPitch = ComputeRtsPitchForAltitude(&cam->rts, cam->rts.altitude);

    if (cam->snap_next_update) {
        cam->smooth_focus         = desiredFocus;
        cam->rts_smooth_altitude  = cam->rts.altitude;
        cam->rts_smooth_yaw_deg   = cam->rts.yaw_deg;
        cam->rts_smooth_pitch_deg = desiredPitch;
        cam->snap_next_update     = false;
    } else {
        float alpha = ExpLerpFactor(cam->rts.damping, dt);
        cam->smooth_focus         = Vector3Lerp(cam->smooth_focus, desiredFocus, alpha);
        cam->rts_smooth_altitude  = Lerp(cam->rts_smooth_altitude, cam->rts.altitude, alpha);
        cam->rts_smooth_yaw_deg   = Lerp(cam->rts_smooth_yaw_deg, cam->rts.yaw_deg, alpha);
        float coupledPitch        = ComputeRtsPitchForAltitude(&cam->rts, cam->rts_smooth_altitude);
        cam->rts_smooth_pitch_deg = Lerp(cam->rts_smooth_pitch_deg, coupledPitch, alpha);
    }

    // 5. Coupled altitude-to-pitch orbit placement
    float sinP     = fmaxf(sinf(cam->rts_smooth_pitch_deg * DEG2RAD), 0.18f);
    float distance = cam->rts_smooth_altitude / sinP;
    Vector3 offset = ComputeOffsetFromOrbitAngles(cam->rts_smooth_yaw_deg,
                                                  cam->rts_smooth_pitch_deg,
                                                  distance);

    cam->base_cam.target   = cam->smooth_focus;
    cam->base_cam.position = Vector3Add(cam->smooth_focus, offset);
    cam->base_cam.up       = (Vector3){ 0.0f, 1.0f, 0.0f };

    ClampAboveTerrain(&cam->base_cam, terrain, fmaxf(cam->min_terrain_clearance, 2.0f));
}

void SkiCameraUpdate(SkiCameraCtrl *cam, float dt,
                     const SkiEntityPool *entities,
                     const SkiInput *input,
                     const SkiTerrain *terrain) {
    if (!cam) return;
    if (dt < 0.0f) dt = 0.0f;

    cam->time += dt;
    cam->prev_pos = cam->base_cam.position;

    switch (cam->mode) {
        case SKI_CAM_TOPDOWN:
            UpdateTopDown(cam, dt, entities, input, terrain);
            break;
        case SKI_CAM_ORBITAL:
            UpdateOrbital(cam, dt, entities, input, terrain);
            break;
        case SKI_CAM_FREE:
            UpdateFree(cam, dt, input, terrain);
            break;
        case SKI_CAM_RTS:
            UpdateRts(cam, dt, input, terrain);
            break;
        case SKI_CAM_FIXED:
        default:
            break;
    }
'@

# =============================================================================
# 3. src/render/shaders.h, src/render/shaders.c, src/render/env.c
# =============================================================================
Patch-TextFile -RelPath "src/render/shaders.h" -Tag "windSway & outline time uniforms" `
    -AlreadyMarker "SkiShadersSetWindSway" `
    -Find @'
    int emissiveStrength;
    int hitFlash;
    int hitFlashColor;
    int pointLightCount;
    int pointLightPosRadius;
    int pointLightColorInt;
    int lightVP;
    int shadowMap;
    int toonRamp;
} SkiToonUniforms;

typedef struct SkiSkyUniforms {
    int lightDir;
    int horizonColor;
    int midSkyColor;
    int zenithColor;
    int time;
    int cloudsEnabled;
} SkiSkyUniforms;

typedef struct SkiOutlineUniforms {
    int viewPos;
    int lightDir;
    int horizonColor;
    int fogStart;
    int fogDensity;
    int fogEnabled;
    int outlineWidth;
    int outlineColor;
} SkiOutlineUniforms;
'@ `
    -Replace @'
    int emissiveStrength;
    int hitFlash;
    int hitFlashColor;
    int windSway;
    int pointLightCount;
    int pointLightPosRadius;
    int pointLightColorInt;
    int lightVP;
    int shadowMap;
    int toonRamp;
} SkiToonUniforms;

typedef struct SkiSkyUniforms {
    int lightDir;
    int horizonColor;
    int midSkyColor;
    int zenithColor;
    int time;
    int cloudsEnabled;
} SkiSkyUniforms;

typedef struct SkiOutlineUniforms {
    int viewPos;
    int lightDir;
    int horizonColor;
    int fogStart;
    int fogDensity;
    int fogEnabled;
    int outlineWidth;
    int outlineColor;
    int time;
    int windSway;
} SkiOutlineUniforms;
'@

Patch-TextFile -RelPath "src/render/shaders.h" -Tag "SkiShadersSetWindSway prototype" `
    -AlreadyMarker "void SkiShadersSetWindSway(" `
    -Find @'
void SkiShadersSetEntityFx(const SkiShaderBundle *b,
                           float emissiveStrength, float hitFlash, Vector3 hitFlashColor);
'@ `
    -Replace @'
void SkiShadersSetEntityFx(const SkiShaderBundle *b,
                           float emissiveStrength, float hitFlash, Vector3 hitFlashColor);
void SkiShadersSetWindSway(const SkiShaderBundle *b, float windSway);
'@

Patch-TextFile -RelPath "src/render/shaders.c" -Tag "windSway uniform locations" `
    -AlreadyMarker ".windSway            = GetShaderLocation" `
    -Find @'
        .emissiveStrength    = GetShaderLocation(b->toon, "emissiveStrength"),
        .hitFlash            = GetShaderLocation(b->toon, "hitFlash"),
        .hitFlashColor       = GetShaderLocation(b->toon, "hitFlashColor"),
        .pointLightCount     = GetShaderLocation(b->toon, "pointLightCount"),
'@ `
    -Replace @'
        .emissiveStrength    = GetShaderLocation(b->toon, "emissiveStrength"),
        .hitFlash            = GetShaderLocation(b->toon, "hitFlash"),
        .hitFlashColor       = GetShaderLocation(b->toon, "hitFlashColor"),
        .windSway            = GetShaderLocation(b->toon, "windSway"),
        .pointLightCount     = GetShaderLocation(b->toon, "pointLightCount"),
'@

Patch-TextFile -RelPath "src/render/shaders.c" -Tag "outline time & windSway locations" `
    -AlreadyMarker '.windSway     = GetShaderLocation(b->outline, "windSway")' `
    -Find @'
        .outlineWidth = GetShaderLocation(b->outline, "outlineWidth"),
        .outlineColor = GetShaderLocation(b->outline, "outlineColor")
    };
'@ `
    -Replace @'
        .outlineWidth = GetShaderLocation(b->outline, "outlineWidth"),
        .outlineColor = GetShaderLocation(b->outline, "outlineColor"),
        .time         = GetShaderLocation(b->outline, "time"),
        .windSway     = GetShaderLocation(b->outline, "windSway")
    };
'@

Patch-TextFile -RelPath "src/render/shaders.c" -Tag "Init windSway default & setter" `
    -AlreadyMarker "void SkiShadersSetWindSway(" `
    -Find @'
    SkiShadersSetEntityFx(b, 0.0f, 0.0f, (Vector3){ 1.0f, 1.0f, 1.0f });

    SetShaderValue(b->sky, b->skyLoc.horizonColor, horizonColor, SHADER_UNIFORM_VEC3);
'@ `
    -Replace @'
    SkiShadersSetEntityFx(b, 0.0f, 0.0f, (Vector3){ 1.0f, 1.0f, 1.0f });
    SkiShadersSetWindSway(b, 0.0f);

    SetShaderValue(b->sky, b->skyLoc.horizonColor, horizonColor, SHADER_UNIFORM_VEC3);
'@

Patch-TextFile -RelPath "src/render/shaders.c" -Tag "SkiShadersSetWindSway body" `
    -AlreadyMarker "void SkiShadersSetWindSway(const SkiShaderBundle *b, float windSway)" `
    -Find @'
void SkiShadersBindExtraTextures(RenderTexture2D shadowMap, Texture2D toonRamp) {
'@ `
    -Replace @'
void SkiShadersSetWindSway(const SkiShaderBundle *b, float windSway) {
    if (!b || !b->loaded) return;
    if (b->toonLoc.windSway >= 0) {
        SetShaderValue(b->toon, b->toonLoc.windSway, &windSway, SHADER_UNIFORM_FLOAT);
    }
    if (b->outLoc.windSway >= 0) {
        SetShaderValue(b->outline, b->outLoc.windSway, &windSway, SHADER_UNIFORM_FLOAT);
    }
}

void SkiShadersBindExtraTextures(RenderTexture2D shadowMap, Texture2D toonRamp) {
'@

Patch-TextFile -RelPath "src/render/env.c" -Tag "Push time to outline shader" `
    -AlreadyMarker "shaders->outLoc.time" `
    -Find @'
    SetShaderValue(shaders->outline, shaders->outLoc.outlineWidth, &env->outline_width, SHADER_UNIFORM_FLOAT);
    SetShaderValue(shaders->outline, shaders->outLoc.outlineColor, &env->outline_color, SHADER_UNIFORM_VEC3);
}
'@ `
    -Replace @'
    SetShaderValue(shaders->outline, shaders->outLoc.outlineWidth, &env->outline_width, SHADER_UNIFORM_FLOAT);
    SetShaderValue(shaders->outline, shaders->outLoc.outlineColor, &env->outline_color, SHADER_UNIFORM_VEC3);
    if (shaders->outLoc.time >= 0) {
        SetShaderValue(shaders->outline, shaders->outLoc.time, &env->time, SHADER_UNIFORM_FLOAT);
    }
}
'@

# =============================================================================
# 4. src/world/entity.h & src/world/entity.c
# =============================================================================
Patch-TextFile -RelPath "src/world/entity.h" -Tag "wind_sway field on SkiEntity" `
    -AlreadyMarker "float wind_sway;" `
    -Find @'
    float hit_flash;        // 0.0 - 1.0 post-lighting arcade flash
    Vector3 hit_flash_color;

    // CPU animation playback state (for rigged .glb models)
'@ `
    -Replace @'
    float hit_flash;        // 0.0 - 1.0 post-lighting arcade flash
    Vector3 hit_flash_color;
    float wind_sway;        // 0.0 = rigid, >0 = vertex wind sway amplitude (trees/banners)

    // CPU animation playback state (for rigged .glb models)
'@

Patch-TextFile -RelPath "src/world/entity.h" -Tag "WindSway & PlayAnimationEx declarations" `
    -AlreadyMarker "SkiEntitiesPlayAnimationEx" `
    -Find @'
bool SkiEntitiesSetHitFlash(SkiEntityPool *pool, SkiEntityId id, float amount, Vector3 color);
bool SkiEntitiesSetFlags(SkiEntityPool *pool, SkiEntityId id, uint32_t flags);
bool SkiEntitiesSetBody(SkiEntityPool *pool, SkiEntityId id, SkiBodyId body_id);
bool SkiEntitiesPlayAnimation(SkiEntityPool *pool, SkiEntityId id, int anim_index, bool loop, float fps);
'@ `
    -Replace @'
bool SkiEntitiesSetHitFlash(SkiEntityPool *pool, SkiEntityId id, float amount, Vector3 color);
bool SkiEntitiesSetWindSway(SkiEntityPool *pool, SkiEntityId id, float amount);
bool SkiEntitiesSetFlags(SkiEntityPool *pool, SkiEntityId id, uint32_t flags);
bool SkiEntitiesSetBody(SkiEntityPool *pool, SkiEntityId id, SkiBodyId body_id);
bool SkiEntitiesPlayAnimation(SkiEntityPool *pool, SkiEntityId id, int anim_index, bool loop, float fps);
bool SkiEntitiesPlayAnimationEx(SkiEntityPool *pool, SkiEntityId id, int anim_index,
                                bool loop, float fps, float start_frame);
'@

Patch-TextFile -RelPath "src/world/entity.c" -Tag "Init wind_sway in spawn" `
    -AlreadyMarker "e->wind_sway       = 0.0f;" `
    -Find @'
    e->hit_flash       = 0.0f;
    e->hit_flash_color = (Vector3){ 1.0f, 1.0f, 1.0f };
'@ `
    -Replace @'
    e->hit_flash       = 0.0f;
    e->hit_flash_color = (Vector3){ 1.0f, 1.0f, 1.0f };
    e->wind_sway       = 0.0f;
'@

Patch-TextFile -RelPath "src/world/entity.c" -Tag "SkiEntitiesSetWindSway & PlayAnimationEx" `
    -AlreadyMarker "bool SkiEntitiesSetWindSway(" `
    -Find @'
bool SkiEntitiesSetHitFlash(SkiEntityPool *pool, SkiEntityId id, float amount, Vector3 color) {
    SkiEntity *e = SkiEntitiesGet(pool, id);
    if (!e) return false;
    e->hit_flash       = Clamp(amount, 0.0f, 1.0f);
    e->hit_flash_color = color;
    return true;
}

bool SkiEntitiesSetFlags(SkiEntityPool *pool, SkiEntityId id, uint32_t flags) {
    SkiEntity *e = SkiEntitiesGet(pool, id);
    if (!e) return false;
    e->flags = flags;
    return true;
}

bool SkiEntitiesSetBody(SkiEntityPool *pool, SkiEntityId id, SkiBodyId body_id) {
    SkiEntity *e = SkiEntitiesGet(pool, id);
    if (!e) return false;
    e->body_id = body_id;
    return true;
}

bool SkiEntitiesPlayAnimation(SkiEntityPool *pool, SkiEntityId id, int anim_index, bool loop, float fps) {
    SkiEntity *e = SkiEntitiesGet(pool, id);
    if (!e || anim_index < 0) return false;

    if (e->anim_index != anim_index) {
        e->anim_index = anim_index;
        e->anim_frame = 0.0f;
    }
    e->anim_fps = (fps > 0.1f) ? fps : 30.0f;
    e->flags |= SKI_ENTITY_ANIM_PLAYING;
    if (loop) e->flags |= SKI_ENTITY_ANIM_LOOP;
    else      e->flags &= ~SKI_ENTITY_ANIM_LOOP;
    return true;
}
'@ `
    -Replace @'
bool SkiEntitiesSetHitFlash(SkiEntityPool *pool, SkiEntityId id, float amount, Vector3 color) {
    SkiEntity *e = SkiEntitiesGet(pool, id);
    if (!e) return false;
    e->hit_flash       = Clamp(amount, 0.0f, 1.0f);
    e->hit_flash_color = color;
    return true;
}

bool SkiEntitiesSetWindSway(SkiEntityPool *pool, SkiEntityId id, float amount) {
    SkiEntity *e = SkiEntitiesGet(pool, id);
    if (!e) return false;
    e->wind_sway = Clamp(amount, 0.0f, 2.0f);
    return true;
}

bool SkiEntitiesSetFlags(SkiEntityPool *pool, SkiEntityId id, uint32_t flags) {
    SkiEntity *e = SkiEntitiesGet(pool, id);
    if (!e) return false;
    e->flags = flags;
    return true;
}

bool SkiEntitiesSetBody(SkiEntityPool *pool, SkiEntityId id, SkiBodyId body_id) {
    SkiEntity *e = SkiEntitiesGet(pool, id);
    if (!e) return false;
    e->body_id = body_id;
    return true;
}

bool SkiEntitiesPlayAnimationEx(SkiEntityPool *pool, SkiEntityId id, int anim_index,
                                bool loop, float fps, float start_frame) {
    SkiEntity *e = SkiEntitiesGet(pool, id);
    if (!e || anim_index < 0) return false;

    if (start_frame >= 0.0f) {
        e->anim_index = anim_index;
        e->anim_frame = start_frame;
    } else if (e->anim_index != anim_index) {
        e->anim_index = anim_index;
        e->anim_frame = 0.0f;
    }
    e->anim_fps = (fps > 0.1f) ? fps : 30.0f;
    e->flags |= SKI_ENTITY_ANIM_PLAYING;
    if (loop) e->flags |= SKI_ENTITY_ANIM_LOOP;
    else      e->flags &= ~SKI_ENTITY_ANIM_LOOP;
    return true;
}

bool SkiEntitiesPlayAnimation(SkiEntityPool *pool, SkiEntityId id, int anim_index, bool loop, float fps) {
    return SkiEntitiesPlayAnimationEx(pool, id, anim_index, loop, fps, -1.0f);
}
'@

Patch-TextFile -RelPath "src/world/entity.c" -Tag "Push windSway in ToonPass" `
    -AlreadyMarker "float lastSway  = -1.0f;" `
    -Find @'
    float lastEmis  = -1.0f;
    float lastFlash = -1.0f;
    Vector3 lastFlashCol = { -1.0f, -1.0f, -1.0f };
'@ `
    -Replace @'
    float lastEmis  = -1.0f;
    float lastFlash = -1.0f;
    float lastSway  = -1.0f;
    Vector3 lastFlashCol = { -1.0f, -1.0f, -1.0f };
'@

Patch-TextFile -RelPath "src/world/entity.c" -Tag "Update & reset windSway in ToonPass" `
    -AlreadyMarker "SkiShadersSetWindSway(shaders, e->wind_sway);" `
    -Find @'
        if (fabsf(e->emissive - lastEmis) > 1e-4f ||
            fabsf(e->hit_flash - lastFlash) > 1e-4f ||
            Vector3DistanceSqr(e->hit_flash_color, lastFlashCol) > 1e-5f) {
            SkiShadersSetEntityFx(shaders, e->emissive, e->hit_flash, e->hit_flash_color);
            lastEmis     = e->emissive;
            lastFlash    = e->hit_flash;
            lastFlashCol = e->hit_flash_color;
        }

        Vector3 drawPos, axis;
        float angleDeg;
        ComputeInterpolatedTransform(pool, e, &drawPos, &axis, &angleDeg);
        DrawModelEx(asset->model, drawPos, axis, angleDeg, e->scale, e->tint);
    }

    // Reset per-entity FX so subsequent toon particle draws stay unaffected
    SkiShadersSetEntityFx(shaders, 0.0f, 0.0f, (Vector3){ 1.0f, 1.0f, 1.0f });
}
'@ `
    -Replace @'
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
'@

Patch-TextFile -RelPath "src/world/entity.c" -Tag "Sync windSway in OutlinePass" `
    -AlreadyMarker "float lastOutSway = -1.0f;" `
    -Find @'
    bool batchStarted = false;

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
    }
'@ `
    -Replace @'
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
'@

# =============================================================================
# 5. src/script/lua_world.c
# =============================================================================
Patch-TextFile -RelPath "src/script/lua_world.c" -Tag "wind_sway spawn opt" `
    -AlreadyMarker 'ReadOptFieldFloat(L, 1, "wind_sway"' `
    -Find @'
    if (SKI_HANDLE_VALID(id) && lua_gettop(L) >= 1 && lua_istable(L, 1)) {
        float emis = ReadOptFieldFloat(L, 1, "emissive", 0.0f);
        if (emis > 0.0f) SkiEntitiesSetEmissive(ctx->entities, id, emis);
    }
'@ `
    -Replace @'
    if (SKI_HANDLE_VALID(id) && lua_gettop(L) >= 1 && lua_istable(L, 1)) {
        float emis = ReadOptFieldFloat(L, 1, "emissive", 0.0f);
        if (emis > 0.0f) SkiEntitiesSetEmissive(ctx->entities, id, emis);
        float sway = ReadOptFieldFloat(L, 1, "wind_sway", 0.0f);
        if (sway > 0.0f) SkiEntitiesSetWindSway(ctx->entities, id, sway);
    }
'@

Patch-TextFile -RelPath "src/script/lua_world.c" -Tag "LuaEntitySetWindSway binding" `
    -AlreadyMarker "LuaEntitySetWindSway" `
    -Find @'
static int LuaEntitySetVisible(lua_State *L) {
'@ `
    -Replace @'
// engine.entity.set_wind_sway(id, amount) -> bool
static int LuaEntitySetWindSway(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->entities) return luaL_error(L, "engine.entity unavailable");
    SkiEntityId id = ReadEntityId(L, 1);
    float amount   = (float)luaL_checknumber(L, 2);
    lua_pushboolean(L, SkiEntitiesSetWindSway(ctx->entities, id, amount) ? 1 : 0);
    return 1;
}

static int LuaEntitySetVisible(lua_State *L) {
'@

Patch-TextFile -RelPath "src/script/lua_world.c" -Tag "Optional start_frame on play_anim" `
    -AlreadyMarker "SkiEntitiesPlayAnimationEx" `
    -Find @'
// engine.entity.play_anim(id, anim_index [, loop [, fps]]) -> bool
static int LuaEntityPlayAnim(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->entities) return luaL_error(L, "engine.entity unavailable");
    SkiEntityId id = ReadEntityId(L, 1);
    int anim_idx   = (int)luaL_checkinteger(L, 2);
    bool loop      = (lua_gettop(L) >= 3 && !lua_isnil(L, 3)) ? (lua_toboolean(L, 3) != 0) : true;
    float fps      = (float)luaL_optnumber(L, 4, 30.0);
    lua_pushboolean(L, SkiEntitiesPlayAnimation(ctx->entities, id, anim_idx, loop, fps) ? 1 : 0);
    return 1;
}
'@ `
    -Replace @'
// engine.entity.play_anim(id, anim_index [, loop [, fps [, start_frame]]]) -> bool
static int LuaEntityPlayAnim(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->entities) return luaL_error(L, "engine.entity unavailable");
    SkiEntityId id = ReadEntityId(L, 1);
    int anim_idx   = (int)luaL_checkinteger(L, 2);
    bool loop      = (lua_gettop(L) >= 3 && !lua_isnil(L, 3)) ? (lua_toboolean(L, 3) != 0) : true;
    float fps      = (float)luaL_optnumber(L, 4, 30.0);
    if (lua_gettop(L) >= 5 && !lua_isnil(L, 5)) {
        float start_frame = (float)luaL_checknumber(L, 5);
        lua_pushboolean(L, SkiEntitiesPlayAnimationEx(ctx->entities, id, anim_idx, loop, fps, start_frame) ? 1 : 0);
    } else {
        lua_pushboolean(L, SkiEntitiesPlayAnimation(ctx->entities, id, anim_idx, loop, fps) ? 1 : 0);
    }
    return 1;
}
'@

Patch-TextFile -RelPath "src/script/lua_world.c" -Tag "rts mode & camera.set_rts/get_rts/jump_to" `
    -AlreadyMarker "LuaCameraJumpTo" `
    -Find @'
    } else if (StrEqNoCase(m, "fixed")) {
        SkiCameraSetMode(ctx->camera, SKI_CAM_FIXED);
    } else {
        return luaL_argerror(L, 1, "expected 'topdown', 'orbital', 'free', or 'fixed'");
    }
    return 0;
}
'@ `
    -Replace @'
    } else if (StrEqNoCase(m, "fixed")) {
        SkiCameraSetMode(ctx->camera, SKI_CAM_FIXED);
    } else if (StrEqNoCase(m, "rts")) {
        SkiCameraSetMode(ctx->camera, SKI_CAM_RTS);
    } else {
        return luaL_argerror(L, 1, "expected 'topdown', 'orbital', 'free', 'fixed', or 'rts'");
    }
    return 0;
}

static int LuaCameraSetRts(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->camera) return luaL_error(L, "engine.camera unavailable");
    luaL_checktype(L, 1, LUA_TTABLE);

    SkiRtsCamParams p = ctx->camera->rts;
    p.altitude           = ReadOptFieldFloat(L, 1, "altitude",           p.altitude);
    p.min_altitude       = ReadOptFieldFloat(L, 1, "min_altitude",       p.min_altitude);
    p.max_altitude       = ReadOptFieldFloat(L, 1, "max_altitude",       p.max_altitude);
    p.pitch_low_deg      = ReadOptFieldFloat(L, 1, "pitch_low_deg",      p.pitch_low_deg);
    p.pitch_high_deg     = ReadOptFieldFloat(L, 1, "pitch_high_deg",     p.pitch_high_deg);
    p.pitch_offset_deg   = ReadOptFieldFloat(L, 1, "pitch_offset_deg",   p.pitch_offset_deg);
    p.yaw_deg            = ReadOptFieldFloat(L, 1, "yaw_deg",            p.yaw_deg);
    p.pan_speed_min      = ReadOptFieldFloat(L, 1, "pan_speed_min",      p.pan_speed_min);
    p.pan_speed_max      = ReadOptFieldFloat(L, 1, "pan_speed_max",      p.pan_speed_max);
    p.fast_pan_mult      = ReadOptFieldFloat(L, 1, "fast_pan_mult",      p.fast_pan_mult);
    p.zoom_speed         = ReadOptFieldFloat(L, 1, "zoom_speed",         p.zoom_speed);
    p.rotate_speed_deg   = ReadOptFieldFloat(L, 1, "rotate_speed_deg",   p.rotate_speed_deg);
    p.mmb_yaw_sens       = ReadOptFieldFloat(L, 1, "mmb_yaw_sens",       p.mmb_yaw_sens);
    p.mmb_pitch_sens     = ReadOptFieldFloat(L, 1, "mmb_pitch_sens",     p.mmb_pitch_sens);
    p.edge_scroll_margin = ReadOptFieldFloat(L, 1, "edge_scroll_margin", p.edge_scroll_margin);
    p.damping            = ReadOptFieldFloat(L, 1, "damping",            p.damping);
    p.target_y_offset    = ReadOptFieldFloat(L, 1, "target_y_offset",    p.target_y_offset);
    p.min_x              = ReadOptFieldFloat(L, 1, "min_x",              p.min_x);
    p.max_x              = ReadOptFieldFloat(L, 1, "max_x",              p.max_x);
    p.min_z              = ReadOptFieldFloat(L, 1, "min_z",              p.min_z);
    p.max_z              = ReadOptFieldFloat(L, 1, "max_z",              p.max_z);
    p.clamp_to_bounds    = ReadOptFieldBool(L,  1, "clamp_to_bounds",    p.clamp_to_bounds);
    p.clamp_to_terrain   = ReadOptFieldBool(L,  1, "clamp_to_terrain",   p.clamp_to_terrain);
    p.allow_wasd         = ReadOptFieldBool(L,  1, "allow_wasd",         p.allow_wasd);
    p.allow_qe_rotate    = ReadOptFieldBool(L,  1, "allow_qe_rotate",    p.allow_qe_rotate);
    p.allow_edge_scroll  = ReadOptFieldBool(L,  1, "allow_edge_scroll",  p.allow_edge_scroll);
    p.allow_mmb_orbit    = ReadOptFieldBool(L,  1, "allow_mmb_orbit",    p.allow_mmb_orbit);
    p.allow_wheel_zoom   = ReadOptFieldBool(L,  1, "allow_wheel_zoom",   p.allow_wheel_zoom);

    SkiCameraSetRtsParams(ctx->camera, p);
    return 0;
}

static int LuaCameraGetRts(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    lua_newtable(L);
    if (!ctx || !ctx->camera) return 1;

    const SkiCameraCtrl *c = ctx->camera;
    float span = fmaxf(0.01f, c->rts.max_altitude - c->rts.min_altitude);
    float zoomT = (c->rts_smooth_altitude - c->rts.min_altitude) / span;
    if (zoomT < 0.0f) zoomT = 0.0f;
    if (zoomT > 1.0f) zoomT = 1.0f;

    lua_pushnumber(L, (lua_Number)c->rts_smooth_altitude);  lua_setfield(L, -2, "altitude");
    lua_pushnumber(L, (lua_Number)c->rts_smooth_pitch_deg); lua_setfield(L, -2, "pitch_deg");
    lua_pushnumber(L, (lua_Number)c->rts_smooth_yaw_deg);   lua_setfield(L, -2, "yaw_deg");
    lua_pushnumber(L, (lua_Number)c->rts.pitch_offset_deg); lua_setfield(L, -2, "pitch_offset_deg");
    lua_pushnumber(L, (lua_Number)c->rts.min_altitude);     lua_setfield(L, -2, "min_altitude");
    lua_pushnumber(L, (lua_Number)c->rts.max_altitude);     lua_setfield(L, -2, "max_altitude");
    lua_pushnumber(L, (lua_Number)zoomT);                   lua_setfield(L, -2, "zoom_t");
    return 1;
}

// engine.camera.jump_to(x, z [, snap])
static int LuaCameraJumpTo(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->camera) return luaL_error(L, "engine.camera unavailable");
    float x = (float)luaL_checknumber(L, 1);
    float z = (float)luaL_checknumber(L, 2);
    bool snap = (lua_gettop(L) >= 3 && !lua_isnil(L, 3)) ? (lua_toboolean(L, 3) != 0) : false;
    SkiCameraJumpTo(ctx->camera, ctx->terrain, x, z, snap);
    return 0;
}
'@

Patch-TextFile -RelPath "src/script/lua_world.c" -Tag "Register set_wind_sway" `
    -AlreadyMarker '"set_wind_sway"' `
    -Find @'
        { "set_emissive",        LuaEntitySetEmissive },
        { "set_hit_flash",       LuaEntitySetHitFlash },
'@ `
    -Replace @'
        { "set_emissive",        LuaEntitySetEmissive },
        { "set_hit_flash",       LuaEntitySetHitFlash },
        { "set_wind_sway",       LuaEntitySetWindSway },
'@

Patch-TextFile -RelPath "src/script/lua_world.c" -Tag "Register set_rts, get_rts, jump_to" `
    -AlreadyMarker '"jump_to"' `
    -Find @'
        { "set_topdown",     LuaCameraSetTopDown },
        { "set_orbital",     LuaCameraSetOrbital },
'@ `
    -Replace @'
        { "set_topdown",     LuaCameraSetTopDown },
        { "set_rts",         LuaCameraSetRts },
        { "get_rts",         LuaCameraGetRts },
        { "jump_to",         LuaCameraJumpTo },
        { "set_orbital",     LuaCameraSetOrbital },
'@

# =============================================================================
# 6. src/main.c (unscaled RTS camera dt during tactical pause + Step 28 test)
# =============================================================================
Patch-TextFile -RelPath "src/main.c" -Tag "Unscaled RTS camera dt in RunHeadlessGame" `
    -AlreadyMarker "float camDt = (camera.mode == SKI_CAM_RTS) ? fixedDt : gameDt;" `
    -Find @'
            SkiEnvUpdate(&env, gameDt);
            SkiCameraUpdate(&camera, gameDt, &entities, &input, &terrain);
            SkiParticlesUpdate(&particles, gameDt, SkiCameraGetShadowFocus(&camera), SkiCameraGetMoveSpeed(&camera));
'@ `
    -Replace @'
            SkiEnvUpdate(&env, gameDt);
            float camDt = (camera.mode == SKI_CAM_RTS) ? fixedDt : gameDt;
            SkiCameraUpdate(&camera, camDt, &entities, &input, &terrain);
            SkiParticlesUpdate(&particles, gameDt, SkiCameraGetShadowFocus(&camera), SkiCameraGetMoveSpeed(&camera));
'@

Patch-TextFile -RelPath "src/main.c" -Tag "Unscaled RTS camera dt in windowed main loop" `
    -AlreadyMarker "float camDt = (camera.mode == SKI_CAM_RTS) ? dt : gameDt;" `
    -Find @'
                    SkiEnvUpdate(&env, gameDt);
                    SkiCameraUpdate(&camera, gameDt, &entities, &input, &terrain);
                    SkiParticlesUpdate(&particles, gameDt,
                                       SkiCameraGetShadowFocus(&camera),
                                       SkiCameraGetMoveSpeed(&camera));
'@ `
    -Replace @'
                    SkiEnvUpdate(&env, gameDt);
                    float camDt = (camera.mode == SKI_CAM_RTS) ? dt : gameDt;
                    SkiCameraUpdate(&camera, camDt, &entities, &input, &terrain);
                    SkiParticlesUpdate(&particles, gameDt,
                                       SkiCameraGetShadowFocus(&camera),
                                       SkiCameraGetMoveSpeed(&camera));
'@

Patch-TextFile -RelPath "src/main.c" -Tag "Step 28 headless self-test" `
    -AlreadyMarker "Step 28 headless RTS cam/anim" `
    -Find @'
    printf("[Ski] Step 27 headless interp & FX:   lua=%s, interp=%s, lights=%s\n",
           step27_lua_ok ? "OK" : "FAIL",
           step27_interp_ok ? "OK" : "FAIL",
           step27_lights_ok ? "OK" : "FAIL");

    // -------------------------------------------------------------------------
    // Clean Reverse-Order Teardown
'@ `
    -Replace @'
    printf("[Ski] Step 27 headless interp & FX:   lua=%s, interp=%s, lights=%s\n",
           step27_lua_ok ? "OK" : "FAIL",
           step27_interp_ok ? "OK" : "FAIL",
           step27_lights_ok ? "OK" : "FAIL");

    // -------------------------------------------------------------------------
    // Step 28: RTS Camera (SKI_CAM_RTS), Wind Sway & Anim Start-Frame
    // -------------------------------------------------------------------------
    bool step28_setup_ok = SkiLuaDoString(&luaVM,
        "assert(engine.terrain.create_hills(32, 120, 8, 120, 0, 'green', false))\n"
        "engine.camera.set_mode('rts')\n"
        "assert(engine.camera.get_mode() == 'rts')\n"
        "engine.camera.set_rts({\n"
        "    min_altitude = 6, max_altitude = 70, altitude = 6,\n"
        "    pitch_low_deg = 20, pitch_high_deg = 68,\n"
        "    min_x = -40, max_x = 40, min_z = -40, max_z = 40,\n"
        "    clamp_to_bounds = true, clamp_to_terrain = true\n"
        "})\n"
        "engine.camera.jump_to(12, -15, true)\n"
        "S28_E = engine.entity.spawn({ position = { 0, 0, 0 }, wind_sway = 0.25 })\n"
        "assert(S28_E ~= nil)\n"
        "assert(engine.entity.set_wind_sway(S28_E, 0.65))\n"
        "assert(engine.entity.play_anim(S28_E, 0, true, 24.0, 14.5))\n",
        "step28_setup");

    SkiCameraUpdate(&camCtrl, 1.0f / 60.0f, &entities, &input, &terrain);
    float s28_low_pitch = SkiCameraGetRtsPitchDeg(&camCtrl);
    float s28_ground_y  = SkiTerrainGetHeight(&terrain, 12.0f, -15.0f);
    bool step28_jump_ok = (fabsf(camCtrl.base_cam.target.x - 12.0f) < 0.05f)
                       && (fabsf(camCtrl.base_cam.target.z + 15.0f) < 0.05f)
                       && (fabsf(camCtrl.base_cam.target.y - (s28_ground_y + camCtrl.rts.target_y_offset)) < 0.05f);

    bool step28_high_setup = SkiLuaDoString(&luaVM,
        "engine.camera.set_rts({ altitude = 70 })\n"
        "engine.camera.jump_to(250, -300, true)\n",
        "step28_high");
    SkiCameraUpdate(&camCtrl, 1.0f / 60.0f, &entities, &input, &terrain);
    float s28_high_pitch = SkiCameraGetRtsPitchDeg(&camCtrl);

    bool step28_pitch_ok = (s28_low_pitch < 24.0f) && (s28_high_pitch > 64.0f)
                        && (s28_high_pitch > s28_low_pitch + 35.0f);
    bool step28_clamp_ok = (fabsf(camCtrl.base_cam.target.x - 40.0f) < 0.05f)
                        && (fabsf(camCtrl.base_cam.target.z + 40.0f) < 0.05f);

    bool step28_sway_anim_ok = false;
    for (int i = 0; i <= entities.highest_used_slot; i++) {
        if (entities.slots[i].occupied && !entities.slots[i].pending_destroy &&
            entities.slots[i].wind_sway > 0.60f && entities.slots[i].anim_index == 0 &&
            entities.slots[i].anim_frame > 14.0f) {
            step28_sway_anim_ok = true;
            break;
        }
    }

    bool step28_verify_ok = SkiLuaDoString(&luaVM,
        "local r = engine.camera.get_rts()\n"
        "assert(r ~= nil and r.altitude > 69 and r.pitch_deg > 64 and r.zoom_t > 0.98)\n"
        "assert(engine.entity.destroy(S28_E))\n"
        "engine.camera.reset()\n",
        "step28_cleanup");
    SkiEntitiesFlushDestroy(&entities);

    bool step28_ok = step28_setup_ok && step28_high_setup && step28_jump_ok
                  && step28_pitch_ok && step28_clamp_ok && step28_sway_anim_ok
                  && step28_verify_ok && !SkiLuaHasError(&luaVM);
    all_ok &= step28_ok;
    printf("[Ski] Step 28 headless RTS cam/anim:  rts_cam=%s, pitch_curve=%s, clamp=%s, sway_anim=%s\n",
           (step28_setup_ok && step28_jump_ok && step28_verify_ok) ? "OK" : "FAIL",
           step28_pitch_ok ? "OK" : "FAIL",
           step28_clamp_ok ? "OK" : "FAIL",
           step28_sway_anim_ok ? "OK" : "FAIL");

    // -------------------------------------------------------------------------
    // Clean Reverse-Order Teardown
'@

# =============================================================================
# 7. Shaders: shaders/toon.vs, shaders/toon.fs, shaders/outline.vs
# =============================================================================
Write-TextFile -RelPath "shaders/toon.vs" -Content @'
#version 330

in vec3 vertexPosition;
in vec2 vertexTexCoord;
in vec3 vertexNormal;
in vec4 vertexColor;

uniform mat4 mvp;
uniform mat4 matModel;
uniform mat4 matNormal;
uniform float time;
uniform float windSway;

out vec3 fragPosition;
out vec3 fragNormal;
out vec2 fragTexCoord;

void main() {
    vec3 localPos = vertexPosition;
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
    fragNormal   = normalize(mat3(matNormal) * vertexNormal);
    fragTexCoord = vertexTexCoord;
    gl_Position  = mvp * vec4(localPos, 1.0);
}
'@

Write-TextFile -RelPath "shaders/toon.fs" -Content @'
#version 330

in vec3 fragPosition;
in vec3 fragNormal;
in vec2 fragTexCoord;

uniform sampler2D texture0;
uniform vec4 colDiffuse;

uniform vec3 lightDir;
uniform vec3 sunColor;
uniform vec3 horizonColor;
uniform vec3 groundBounceColor;
uniform vec3 viewPos;
uniform float time;

// Fog controls
uniform float fogStart;
uniform float fogDensity;
uniform int fogEnabled;

// Material finish & stylized mode controls
uniform float specStrength;
uniform float specShininess;
uniform float rimStrength;
uniform int styleMode;     // 0 = Clean Cel, 1 = Comic Hatching, 2 = Halftone Dots
uniform int isGround;      // 1 = procedural macro-meadow grass + slope rock
uniform int cloudsEnabled; // 1 = drifting cloud shadows

// Per-entity combat VFX
uniform float emissiveStrength;
uniform float hitFlash;
uniform vec3 hitFlashColor;

// Dynamic cel-shaded point lights (projectiles, muzzle flashes, explosions)
#define MAX_POINT_LIGHTS 12
uniform int pointLightCount;
uniform vec4 pointLightPosRadius[MAX_POINT_LIGHTS]; // xyz = world pos, w = radius
uniform vec4 pointLightColorInt[MAX_POINT_LIGHTS];  // rgb = color, a = intensity

// Directional shadow map & 1D hue-shifted toon LUT
uniform mat4 lightVP;
uniform sampler2D shadowMap;
uniform sampler2D toonRamp;

out vec4 finalColor;

const vec2 POISSON_DISK[12] = vec2[](
    vec2(-0.326212, -0.405810),
    vec2(-0.840144, -0.073580),
    vec2(-0.695914,  0.457137),
    vec2(-0.203345,  0.620716),
    vec2( 0.962340, -0.194983),
    vec2( 0.473434, -0.480026),
    vec2( 0.519456,  0.767022),
    vec2( 0.185461, -0.893124),
    vec2( 0.507431,  0.064425),
    vec2( 0.896420,  0.412458),
    vec2(-0.321940, -0.932615),
    vec2(-0.791559, -0.597710)
);

float toonStep(float edge, float value) {
    float fw = max(fwidth(value), 0.0005);
    return smoothstep(edge - fw, edge + fw, value);
}

float hash21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float valueNoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(
        mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
        mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x),
        u.y
    );
}

float calcShadow(vec3 worldPos, vec3 N, float NdotL) {
    vec4 lightSpacePos = lightVP * vec4(worldPos + N * 0.015, 1.0);
    vec3 projCoords = lightSpacePos.xyz / lightSpacePos.w;
    projCoords = projCoords * 0.5 + 0.5;

    if (projCoords.x <= 0.0 || projCoords.x >= 1.0 ||
        projCoords.y <= 0.0 || projCoords.y >= 1.0 ||
        projCoords.z <= 0.0 || projCoords.z >= 1.0) {
        return 0.0;
    }

    float currentDepth = projCoords.z;
    float bias = max(0.0020 * (1.0 - max(NdotL, 0.0)), 0.0005);

    vec2 texelSize = 1.0 / vec2(textureSize(shadowMap, 0));
    float pcf = 0.0;
    for (int i = 0; i < 12; i++) {
        float mapDepth = texture(shadowMap, projCoords.xy + POISSON_DISK[i] * texelSize * 1.45).r;
        pcf += (currentDepth - bias > mapDepth) ? 1.0 : 0.0;
    }
    pcf /= 12.0;

    return smoothstep(0.35, 0.65, pcf);
}

float calcCloudShadow(vec3 worldPos, vec3 L) {
    vec2 uv = worldPos.xz + L.xz * ((20.0 - worldPos.y) / max(L.y, 0.25));
    float c1 = valueNoise(uv * 0.068 + vec2(time * 0.060, time * 0.024));
    float c2 = valueNoise(uv * 0.145 - vec2(time * 0.032, time * 0.044));
    return smoothstep(0.58, 0.72, c1 * 0.70 + c2 * 0.30);
}

void main() {
    vec4 texel = texture(texture0, fragTexCoord);
    // Crisp cutout for foliage leaf cards (untextured primitives/smoke have texel.a == 1.0)
    if (texel.a < 0.5) discard;
    float outAlpha = texel.a * colDiffuse.a;
    if (outAlpha < 0.05) discard;

    vec3 N = normalize(fragNormal);
    vec3 L = normalize(lightDir);
    vec3 viewToFrag = fragPosition - viewPos;
    float dist = length(viewToFrag);
    vec3 viewDir = (dist > 0.0001) ? (viewToFrag / dist) : vec3(0.0, 0.0, 1.0);
    vec3 V = -viewDir;

    // Multiply model albedo texture with tint (untextured primitives get 1x1 white automatically)
    vec3 baseColor = texel.rgb * colDiffuse.rgb;
    if (isGround == 1) {
        // Multi-scale macro-meadow + fine grass patches for large RTS battlefields
        float macroN = valueNoise(fragPosition.xz * 0.045) * 0.65
                     + valueNoise(fragPosition.xz * 0.115 + vec2(17.3, -9.1)) * 0.35;
        float fineN  = valueNoise(fragPosition.xz * 0.34) * 0.70
                     + valueNoise(fragPosition.xz * 1.05) * 0.30;

        float macroBand  = toonStep(0.48, macroN);
        float grassPatch = toonStep(0.50, fineN);

        vec3 lushTone = baseColor * mix(0.92, 1.05, grassPatch);
        vec3 dryTone  = mix(baseColor, vec3(0.46, 0.44, 0.30), 0.24) * mix(0.93, 1.04, grassPatch);
        vec3 meadow   = mix(lushTone, dryTone, macroBand * 0.65);

        // Slope-based rock/cliff exposure on steeper hillsides
        float slope     = 1.0 - clamp(N.y, 0.0, 1.0);
        float rockNoise = valueNoise(fragPosition.xz * 0.28 + vec2(4.2, 11.7));
        float rockMask  = smoothstep(0.14, 0.28, slope + (rockNoise - 0.5) * 0.07);
        float rockBand  = toonStep(0.46, valueNoise(fragPosition.xz * 0.55));
        vec3 rockColor  = mix(vec3(0.36, 0.35, 0.33), vec3(0.48, 0.45, 0.41), rockBand);

        baseColor = mix(meadow, rockColor, rockMask);
    }

    float NdotL = dot(N, L);
    float shadow = (NdotL > 0.0) ? calcShadow(fragPosition, N, NdotL) : 0.0;
    float cloudShadow = (cloudsEnabled == 1) ? calcCloudShadow(fragPosition, L) : 0.0;
    float litFactor = (1.0 - shadow) * (1.0 - cloudShadow * 0.52);

    // 1. Hue-shifted 1D LUT ramp (RGB = lighting tint, A = stepped diffuse level)
    float rampU = clamp((NdotL + 0.10) / 1.10, 0.0, 1.0) * litFactor;
    vec4 rampSample = texture(toonRamp, vec2(rampU, 0.5));
    float diffuse = rampSample.a;

    vec3 color = baseColor * rampSample.rgb;

    // 2. Ground bounce light on shaded undersides of objects
    if (isGround == 0) {
        float bounceMask = max(-N.y, 0.0) * (1.0 - diffuse);
        color += groundBounceColor * baseColor * bounceMask * 0.48;
    }

    // 3. Screen-space comic hatching or halftone dots in shadow & terminator bands
    if (styleMode == 1 && diffuse < 0.45) {
        vec2 p = gl_FragCoord.xy;
        float diag1 = (p.x + p.y) * 0.70710678;
        float diag2 = (p.x - p.y) * 0.70710678;

        float dist1 = abs(fract(diag1 / 7.0) - 0.5) * 7.0;
        float hatch = 1.0 - smoothstep(0.55, 1.25, dist1);

        if (diffuse < 0.15 && isGround == 0) {
            float dist2 = abs(fract(diag2 / 7.0) - 0.5) * 7.0;
            float hatch2 = 1.0 - smoothstep(0.55, 1.25, dist2);
            hatch = max(hatch, hatch2 * 0.75);
        }

        float inkStrength = (isGround == 1) ? 0.20 : 0.32;
        color = mix(color, vec3(0.08, 0.10, 0.18), hatch * inkStrength);
    } else if (styleMode == 2 && diffuse < 0.45) {
        vec2 rotP = mat2(0.866025, -0.5, 0.5, 0.866025) * gl_FragCoord.xy;
        float cellSize = 7.0;
        vec2 cellPos = (fract(rotP / cellSize) - 0.5) * cellSize;

        float radiusPx = mix(2.15, 1.20, clamp(diffuse / 0.45, 0.0, 1.0));
        float dotMask = 1.0 - smoothstep(radiusPx - 0.55, radiusPx + 0.55, length(cellPos));

        float dotStrength = (isGround == 1) ? 0.22 : 0.36;
        color = mix(color, vec3(0.08, 0.10, 0.18), dotMask * dotStrength);
    }

    // 4. Crisp specular highlight (suppressed inside object and cloud shadows)
    if (specStrength > 0.0) {
        vec3 H = normalize(L + V);
        float NdotH = max(dot(N, H), 0.0);
        float litMask = smoothstep(0.30, 0.60, NdotL) * (1.0 - shadow) * (1.0 - cloudShadow * 0.85);
        float specRaw = pow(NdotH, specShininess) * litMask;
        float specBand = toonStep(0.50, specRaw);
        color += sunColor * specBand * specStrength;
    }

    // 5. Dual Fresnel rims: warm sun rim on sunlit side + cool sky rim on shadow side
    if (rimStrength > 0.0) {
        float fresnel = 1.0 - max(dot(V, N), 0.0);

        float litRimRaw = fresnel * smoothstep(0.05, 0.50, NdotL) * litFactor;
        float litRimBand = toonStep(0.72, litRimRaw);
        color += sunColor * litRimBand * rimStrength;

        float shadowRimRaw = fresnel * (1.0 - smoothstep(-0.15, 0.25, NdotL));
        float shadowRimBand = toonStep(0.76, shadowRimRaw);
        color += vec3(0.58, 0.80, 1.0) * shadowRimBand * (rimStrength * 0.55);
    }

    // 6. Dynamic 2-band cel point lights (projectiles, flashes, explosions)
    if (pointLightCount > 0) {
        vec3 pointAccum = vec3(0.0);
        int pCount = min(pointLightCount, MAX_POINT_LIGHTS);
        for (int i = 0; i < pCount; i++) {
            vec3 toLight = pointLightPosRadius[i].xyz - fragPosition;
            float pDist = length(toLight);
            float pRad = max(pointLightPosRadius[i].w, 0.001);
            if (pDist < pRad) {
                float att = 1.0 - (pDist / pRad);
                att = att * att;
                float celAtt = smoothstep(0.06, 0.11, att) * 0.42
                             + smoothstep(0.38, 0.46, att) * 0.58;
                vec3 pDir = toLight / max(pDist, 0.0001);
                float pNdotL = (isGround == 1)
                    ? clamp(dot(N, pDir) * 0.65 + 0.35, 0.35, 1.0)
                    : clamp(dot(N, pDir) * 0.70 + 0.30, 0.20, 1.0);
                pointAccum += pointLightColorInt[i].rgb * (pointLightColorInt[i].a * celAtt * pNdotL);
            }
        }
        pointAccum = pointAccum / (vec3(1.0) + pointAccum * 0.90);
        color += baseColor * pointAccum * 0.80;
    }

    // 7. Per-entity emissive boost (keeps bolts, blades & crystals glowing in shadow/night)
    if (emissiveStrength > 0.001) {
        vec3 glowCol = baseColor * (1.0 + emissiveStrength * 0.45);
        color = mix(color, glowCol, clamp(emissiveStrength, 0.0, 1.0));
    }

    // 8. Post-lighting arcade hit-frame flash (pure flash even in deep shadow)
    if (hitFlash > 0.001) {
        color = mix(color, hitFlashColor, clamp(hitFlash, 0.0, 1.0));
    }

    // 9. Aerial daytime distance fog seamlessly blending distant ground into horizon sky
    if (fogEnabled == 1) {
        float fogFactor = 1.0 - exp(-pow(max(dist - fogStart, 0.0) * fogDensity, 2.0));
        float sunScatter = pow(max(dot(viewDir, L), 0.0), 6.0);
        vec3 fogCol = mix(horizonColor, vec3(1.0, 0.96, 0.86), sunScatter * 0.35);
        color = mix(color, fogCol, clamp(fogFactor, 0.0, 1.0));
    }

    finalColor = vec4(clamp(color, 0.0, 1.0), outAlpha);
}
'@

Write-TextFile -RelPath "shaders/outline.vs" -Content @'
#version 330

in vec3 vertexPosition;
in vec3 vertexNormal;

uniform mat4 mvp;
uniform mat4 matModel;
uniform vec3 viewPos;
uniform float outlineWidth;
uniform float time;
uniform float windSway;

out vec3 fragPosition;

void main() {
    vec3 localPos = vertexPosition;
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
    // Taper outline thickness smoothly at high RTS zoom distances so armies stay crisp
    float distFade = 1.0 - smoothstep(26.0, 68.0, dist);
    float scale = outlineWidth * clamp(dist, 2.0, 28.0) * distFade;
    vec3 extrudedPos = localPos + normalize(vertexNormal) * scale;

    gl_Position = mvp * vec4(extrudedPos, 1.0);
}
'@

# =============================================================================
# 8. types/ski_api.lua
# =============================================================================
Patch-TextFile -RelPath "types/ski_api.lua" -Tag "Add rts to SkiCameraMode" `
    -AlreadyMarker '"fixed" | "rts"' `
    -Find @'
---@alias SkiCameraMode "topdown" | "top_down" | "orbital" | "orbit" | "free" | "fixed"
'@ `
    -Replace @'
---@alias SkiCameraMode "topdown" | "top_down" | "orbital" | "orbit" | "free" | "fixed" | "rts"
'@

Patch-TextFile -RelPath "types/ski_api.lua" -Tag "wind_sway on SkiEntitySpawnDesc" `
    -AlreadyMarker "---@field wind_sway? number" `
    -Find @'
---@class SkiEntitySpawnDesc
---@field emissive? number
'@ `
    -Replace @'
---@class SkiEntitySpawnDesc
---@field emissive? number
---@field wind_sway? number
'@

Patch-TextFile -RelPath "types/ski_api.lua" -Tag "SkiRtsCamParams & SkiRtsCamState classes" `
    -AlreadyMarker "---@class SkiRtsCamParams" `
    -Find @'
---@class SkiOrbitalParams
'@ `
    -Replace @'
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
'@

Patch-TextFile -RelPath "types/ski_api.lua" -Tag "entity.set_wind_sway & play_anim start_frame" `
    -AlreadyMarker "engine.entity.set_wind_sway" `
    -Find @'
---@param id SkiEntityId
---@param amount number 0.0 - 1.0 post-lighting hit-frame flash
---@param color? SkiRgb01 Default white
---@return boolean
function engine.entity.set_hit_flash(id, amount, color) end
'@ `
    -Replace @'
---@param id SkiEntityId
---@param amount number 0.0 - 1.0 post-lighting hit-frame flash
---@param color? SkiRgb01 Default white
---@return boolean
function engine.entity.set_hit_flash(id, amount, color) end

---@param id SkiEntityId
---@param amount number 0.0 - 2.0 vertex wind sway amplitude (trees/banners)
---@return boolean
function engine.entity.set_wind_sway(id, amount) end
'@

Patch-TextFile -RelPath "types/ski_api.lua" -Tag "play_anim start_frame signature" `
    -AlreadyMarker "start_frame? number" `
    -Find @'
---@param id SkiEntityId
---@param anim_index integer
---@param loop? boolean Default true
---@param fps? number   Default 30.0
---@return boolean
function engine.entity.play_anim(id, anim_index, loop, fps) end
'@ `
    -Replace @'
---@param id SkiEntityId
---@param anim_index integer
---@param loop? boolean       Default true
---@param fps? number         Default 30.0
---@param start_frame? number Optional starting frame for desynchronized soldier animations
---@return boolean
function engine.entity.play_anim(id, anim_index, loop, fps, start_frame) end
'@

Patch-TextFile -RelPath "types/ski_api.lua" -Tag "camera.set_rts, get_rts, jump_to signatures" `
    -AlreadyMarker "engine.camera.jump_to" `
    -Find @'
---@param params SkiTopDownParams
function engine.camera.set_topdown(params) end
'@ `
    -Replace @'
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
'@

Write-Host "`nPhase 1A patch complete! Next: run .\scripts\rts\rts_verify.ps1" -ForegroundColor Green