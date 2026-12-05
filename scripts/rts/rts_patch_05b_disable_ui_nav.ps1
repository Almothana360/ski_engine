#Requires -Version 5.1
<#
.SYNOPSIS
  Patch 05B - Disables keyboard/gamepad UI focus & confirm triggers in Lua (zero engine edits).
.DESCRIPTION
  Pure ASCII, UTF-8 (no BOM), idempotent. Clears default "confirm"/"cancel" actions, raises
  gamepad deadzone to ignore stick drift, and resets UI focus to -1 before HUD draw calls.
#>
param(
    [string] $GameRoot = ""
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

function Resolve-OptPath([string]$Val, [string]$DefaultPath) {
    if ([string]::IsNullOrWhiteSpace($Val)) { return $DefaultPath }
    if (Test-Path $Val) { return (Resolve-Path $Val).Path }
    if ([System.IO.Path]::IsPathRooted($Val)) { return $Val }
    return [System.IO.Path]::GetFullPath((Join-Path (Get-Location).Path $Val))
}

$RepoRoot  = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$GameRoot  = Resolve-OptPath $GameRoot (Join-Path $RepoRoot "games\ski_total_war")
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Patch-LuaFile {
    param(
        [Parameter(Mandatory)] [string] $RelPath,
        [Parameter(Mandatory)] [string] $Tag,
        [Parameter(Mandatory)] [string] $AlreadyMarker,
        [Parameter(Mandatory)] [string] $Find,
        [Parameter(Mandatory)] [string] $Replace
    )

    $full = Join-Path $GameRoot $RelPath
    if (-not (Test-Path $full)) {
        Write-Host "  [WARN] Missing file: $RelPath" -ForegroundColor Yellow
        return
    }

    $norm = [System.IO.File]::ReadAllText($full) -replace "`r`n", "`n"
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
    [System.IO.File]::WriteAllText($full, $updated, $Utf8NoBom)
    Write-Host "  [OK]   $RelPath ($Tag)" -ForegroundColor Green
}

Write-Host "=== Patch 05B: Mouse-Only UI Mode (Disable UI Focus & Confirm in Lua) ===" -ForegroundColor Yellow

# 1. Clear default confirm/cancel actions & mute idle gamepad drift in main.lua
Patch-LuaFile -RelPath "main.lua" -Tag "Disable confirm/cancel & raise gamepad deadzone" `
    -AlreadyMarker 'engine.input.clear_action("confirm")' `
    -Find @'
local function setup_rts_bindings()
    bind_any("lmb",   { "mouse_left" })
'@ `
    -Replace @'
local function setup_rts_bindings()
    -- Mouse-only PC RTS: disable engine's default gamepad/keyboard UI confirm & stick drift
    engine.input.clear_action("confirm")
    engine.input.clear_action("cancel")
    engine.input.set_deadzone(0.85)

    bind_any("lmb",   { "mouse_left" })
'@

# 2. Reset UI focus to -1 at top of battle_hud.draw_all (covers T04 and all future battle scenes)
Patch-LuaFile -RelPath "shared/battle_hud.lua" -Tag "Clear UI focus before HUD buttons" `
    -AlreadyMarker "engine.ui.set_focus(-1)" `
    -Find @'
function M.draw_all(hud, regiments, selected, hovered_reg, order_state, draw_state, deploy_opts, title_text)
    hud.hud_rects = {}
'@ `
    -Replace @'
function M.draw_all(hud, regiments, selected, hovered_reg, order_state, draw_state, deploy_opts, title_text)
    engine.ui.set_focus(-1)
    hud.hud_rects = {}
'@

# 3. Reset UI focus in hub, t01, t02, t03 on_draw_ui()
foreach ($sceneFile in @(
    "scenes/hub.lua",
    "scenes/tests/t01_battlefield_cam.lua",
    "scenes/tests/t02_mouse_selection.lua",
    "scenes/tests/t03_formations_drag.lua"
)) {
    Patch-LuaFile -RelPath $sceneFile -Tag "Clear UI focus before buttons" `
        -AlreadyMarker "engine.ui.set_focus(-1)" `
        -Find "function scene:on_draw_ui()" `
        -Replace "function scene:on_draw_ui()`n    engine.ui.set_focus(-1)"
}

Write-Host "`nPatch 05B complete! No C++ rebuild needed - launch ski.exe to test immediately." -ForegroundColor Green