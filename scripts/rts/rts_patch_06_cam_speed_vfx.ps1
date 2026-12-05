#Requires -Version 5.1
<#
.SYNOPSIS
  Patch 06 - Suppresses speed-lines VFX during normal RTS camera movement.
.DESCRIPTION
  In SKI_CAM_RTS mode, move_speed only feeds SkiParticlesUpdate when Shift-panning,
  performing a rapid jump_to transition, or snapping (not on normal WASD/edge pan or zoom).
  Pure ASCII, UTF-8 (no BOM), idempotent.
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

Write-Host "=== Patch 06: RTS Camera Speed-Lines Only When Speeding or Snapping ===" -ForegroundColor Yellow

# 1. src/render/camera_ctrl.h
Patch-TextFile -RelPath "src/render/camera_ctrl.h" -Tag "Add rts_speed_fx_active & rts_snap_fx_timer" `
    -AlreadyMarker "bool rts_speed_fx_active;" `
    -Find @'
    float rts_smooth_yaw_deg;
    float rts_smooth_pitch_deg;

    // Orbital configuration
'@ `
    -Replace @'
    float rts_smooth_yaw_deg;
    float rts_smooth_pitch_deg;
    bool rts_speed_fx_active;
    float rts_snap_fx_timer;

    // Orbital configuration
'@

# 2. src/render/camera_ctrl.c (brief snap flash on mid-game jump_to snap)
Patch-TextFile -RelPath "src/render/camera_ctrl.c" -Tag "Trigger snap speed FX on mid-game jump_to snap" `
    -AlreadyMarker "cam->rts_snap_fx_timer = 0.22f;" `
    -Find @'
    cam->rts_target_focus = (Vector3){ x, y, z };
    cam->anchor_pos       = cam->rts_target_focus;
    if (snap) {
        cam->snap_next_update = true;
    }
'@ `
    -Replace @'
    float dx = x - cam->smooth_focus.x;
    float dz = z - cam->smooth_focus.z;
    bool farJump = (dx * dx + dz * dz) > 36.0f;

    cam->rts_target_focus = (Vector3){ x, y, z };
    cam->anchor_pos       = cam->rts_target_focus;
    if (snap) {
        cam->snap_next_update = true;
        if (cam->time > 0.25f && farJump) {
            cam->rts_snap_fx_timer = 0.22f;
        }
    }
'@

# 3. src/render/camera_ctrl.c (track Shift-pan & rapid jump lag inside UpdateRts)
Patch-TextFile -RelPath "src/render/camera_ctrl.c" -Tag "Compute rts_speed_fx_active in UpdateRts" `
    -AlreadyMarker "cam->rts_speed_fx_active =" `
    -Find @'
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
'@ `
    -Replace @'
    float lagX     = desiredFocus.x - cam->smooth_focus.x;
    float lagZ     = desiredFocus.z - cam->smooth_focus.z;
    float focusLag = sqrtf(lagX * lagX + lagZ * lagZ);
    bool wasSnap   = cam->snap_next_update;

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

    if (cam->rts_snap_fx_timer > 0.0f) {
        cam->rts_snap_fx_timer = fmaxf(0.0f, cam->rts_snap_fx_timer - dt);
    }
    bool fastPanActive = (panLenSq > 0.0001f && fastPan);
    bool fastJump      = (!wasSnap && focusLag > 7.5f);
    cam->rts_speed_fx_active = fastPanActive || fastJump || (cam->rts_snap_fx_timer > 0.0f);
'@

# 4. src/render/camera_ctrl.c (gate move_speed in SKI_CAM_RTS so normal movement has zero speed VFX)
Patch-TextFile -RelPath "src/render/camera_ctrl.c" -Tag "Gate RTS move_speed for speed-lines VFX" `
    -AlreadyMarker "if (!cam->rts_speed_fx_active)" `
    -Find @'
    cam->move_speed = (dt > 0.0001f)
        ? (Vector3Distance(cam->base_cam.position, cam->prev_pos) / dt)
        : 0.0f;
}
'@ `
    -Replace @'
    cam->move_speed = (dt > 0.0001f)
        ? (Vector3Distance(cam->base_cam.position, cam->prev_pos) / dt)
        : 0.0f;

    if (cam->mode == SKI_CAM_RTS) {
        if (!cam->rts_speed_fx_active) {
            cam->move_speed = 0.0f;
        } else if (cam->rts_snap_fx_timer > 0.0f && cam->move_speed < 36.0f) {
            cam->move_speed = 36.0f;
        }
    }
}
'@

Write-Host "`nPatch 06 complete! Run .\scripts\rts\rts_verify.ps1 to rebuild." -ForegroundColor Green