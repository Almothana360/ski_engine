param(
    [Parameter(Mandatory = $false)]
    [string]$SourceDir = "art_source",

    [Parameter(Mandatory = $false)]
    [string]$TargetGameDir = "games/ski_survivors_v2",

    [Parameter(Mandatory = $false)]
    [string]$BlenderExe = "",

    [switch]$DryRun,
    [switch]$SkipBlender,
    [switch]$Convert3DSfxMono
)

$ErrorActionPreference = "Stop"
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path

$SrcRoot = if ([System.IO.Path]::IsPathRooted($SourceDir)) { $SourceDir } else { Join-Path $RepoRoot $SourceDir }
$DstRoot = if ([System.IO.Path]::IsPathRooted($TargetGameDir)) { $TargetGameDir } else { Join-Path $RepoRoot $TargetGameDir }
$DstAssets = Join-Path $DstRoot "assets"

if (-not (Test-Path $SrcRoot -PathType Container)) {
    throw "Source folder not found: $SrcRoot"
}

# -----------------------------------------------------------------------------
# 1. Direct Copy Map: Fonts, UI Chrome, Icons & SFX (exact manifest paths)
# -----------------------------------------------------------------------------
$CopyMap = @(
    # Fonts (static weights only — avoids variable-font kerning quirks in raylib)
    @{ Src = "fonts_raw/LilitaOne-Regular.ttf";            Dst = "fonts/font_display.ttf" },
    @{ Src = "fonts_raw/static/Rubik-SemiBold.ttf";        Dst = "fonts/font_ui.ttf" },

    # UI Chrome & Reticle
    @{ Src = "kenney_ui/PNG/Grey/Double/button_rectangle_depth_border.png"; Dst = "textures/ui/ui_panel_9slice.png" },
    @{ Src = "game_icons/delapouite/crosshair.png";                         Dst = "textures/ui/ui_crosshair.png" },

    # HUD Status Icons
    @{ Src = "game_icons/delapouite/heart-shield.png";     Dst = "textures/ui/icon_hp.png" },
    @{ Src = "game_icons/lorc/crystal-shine.png";          Dst = "textures/ui/icon_xp.png" },
    @{ Src = "game_icons/lorc/sprint.png";                 Dst = "textures/ui/icon_dash.png" },
    @{ Src = "game_icons/lorc/dread-skull.png";            Dst = "textures/ui/icon_skull.png" },
    @{ Src = "game_icons/lorc/crossed-swords.png";         Dst = "textures/ui/icon_wave.png" },
    @{ Src = "game_icons/delapouite/trophy-cup.png";       Dst = "textures/ui/icon_trophy.png" },

    # 8 Upgrade Card Icons
    @{ Src = "game_icons/lorc/minigun.png";                Dst = "textures/ui/upg_rapid_fire.png" },
    @{ Src = "game_icons/delapouite/heavy-bullets.png";    Dst = "textures/ui/upg_power_shot.png" },
    @{ Src = "game_icons/delapouite/split-arrows.png";     Dst = "textures/ui/upg_multishot.png" },
    @{ Src = "game_icons/lorc/circular-sawblade.png";      Dst = "textures/ui/upg_orbit_blade.png" },
    @{ Src = "game_icons/lorc/wingfoot.png";               Dst = "textures/ui/upg_turbo_boots.png" },
    @{ Src = "game_icons/lorc/lightning-storm.png";        Dst = "textures/ui/upg_shock_dash.png" },
    @{ Src = "game_icons/delapouite/heart-armor.png";      Dst = "textures/ui/upg_vitality.png" },
    @{ Src = "game_icons/lorc/magnet.png";                 Dst = "textures/ui/upg_magnet.png" },

    # 3D World Combat & Ambient SFX (Mono3D = $true for optional ffmpeg mono downmix)
    @{ Src = "kenney_sfx/laserSmall_001.ogg";              Dst = "audio/sfx/sfx_gun_shot.ogg";      Mono3D = $true },
    @{ Src = "kenney_sfx/impactPunch_medium_001.ogg";      Dst = "audio/sfx/sfx_enemy_hit.ogg";     Mono3D = $true },
    @{ Src = "kenney_sfx/knifeSlice.ogg";                  Dst = "audio/sfx/sfx_blade_slice.ogg";   Mono3D = $true },
    @{ Src = "kenney_sfx/thrusterFire_000.ogg";            Dst = "audio/sfx/sfx_dash.ogg";          Mono3D = $true },
    @{ Src = "kenney_sfx/forceField_000.ogg";              Dst = "audio/sfx/sfx_shockwave.ogg";     Mono3D = $true },
    @{ Src = "kenney_sfx/explosionCrunch_000.ogg";         Dst = "audio/sfx/sfx_exp_small.ogg";     Mono3D = $true },
    @{ Src = "kenney_sfx/lowFrequency_explosion_000.ogg";  Dst = "audio/sfx/sfx_exp_big.ogg";       Mono3D = $true },
    @{ Src = "kenney_sfx/impactSoft_medium_000.ogg";       Dst = "audio/sfx/sfx_smoke_puff.ogg";    Mono3D = $true },
    @{ Src = "kenney_sfx/impactWood_light_000.ogg";        Dst = "audio/sfx/sfx_debris_clack.ogg";  Mono3D = $true },
    @{ Src = "kenney_sfx/spaceEngineLow_000.ogg";          Dst = "audio/sfx/sfx_wind_loop.ogg";     Mono3D = $true },
    @{ Src = "kenney_sfx/cloth1.ogg";                      Dst = "audio/sfx/sfx_wind_gust.ogg";     Mono3D = $true },
    @{ Src = "kenney_sfx/thrusterFire_002.ogg";            Dst = "audio/sfx/sfx_speed_whoosh.ogg";  Mono3D = $true },

    # 2D Gameplay & UI SFX (Stereo)
    @{ Src = "kenney_sfx/impactPunch_heavy_000.ogg";       Dst = "audio/sfx/sfx_player_hurt.ogg" },
    @{ Src = "kenney_sfx/handleCoins.ogg";                 Dst = "audio/sfx/sfx_gem_pickup.ogg" },
    @{ Src = "kenney_sfx/impactGlass_light_002.ogg";       Dst = "audio/sfx/sfx_heal.ogg" },
    @{ Src = "kenney_sfx/impactBell_heavy_001.ogg";        Dst = "audio/sfx/sfx_wave_horn.ogg" },
    @{ Src = "kenney_sfx/impactBell_heavy_000.ogg";        Dst = "audio/sfx/sfx_level_up.ogg" },
    @{ Src = "kenney_ui/Sounds/click-a.ogg";               Dst = "audio/sfx/sfx_ui_click.ogg" },
    @{ Src = "kenney_ui/Sounds/tap-a.ogg";                 Dst = "audio/sfx/sfx_ui_hover.ogg" }
)

# Ensure target folders exist
$SubDirs = @(
    "shaders", "shared", "scenes",
    "assets/models/characters", "assets/models/combat", "assets/models/env",
    "assets/textures/terrain", "assets/textures/ui",
    "assets/fonts", "assets/audio/sfx"
)
if (-not $DryRun) {
    foreach ($d in $SubDirs) {
        New-Item -ItemType Directory -Path (Join-Path $DstRoot $d) -Force | Out-Null
    }
}

$FfmpegCmd = $null
if ($Convert3DSfxMono) {
    $FfmpegCmd = Get-Command ffmpeg -ErrorAction SilentlyContinue
    if (-not $FfmpegCmd) {
        Write-Warning "ffmpeg not found on PATH; copying 3D SFX as-is."
    }
}

Write-Host "[Ski Import] Source: $SrcRoot"
Write-Host "[Ski Import] Target: $DstAssets"
if ($DryRun) { Write-Host "[Ski Import] *** DRY RUN (no files will be modified) ***" -ForegroundColor Yellow }

$Copied = 0
$Missing = 0

foreach ($item in $CopyMap) {
    $srcPath = Join-Path $SrcRoot $item.Src
    $dstPath = Join-Path $DstAssets $item.Dst

    if (-not (Test-Path $srcPath -PathType Leaf)) {
        Write-Warning "MISSING source: $($item.Src)"
        $Missing++
        continue
    }

    if ($DryRun) {
        $tag = if ($item.Mono3D -and $FfmpegCmd) { "[MONO]" } else { "[COPY]" }
        Write-Host "  $tag $($item.Src)  ->  $($item.Dst)"
    } else {
        if ($item.Mono3D -and $FfmpegCmd) {
            & $FfmpegCmd.Source -y -loglevel error -i $srcPath -ac 1 -ar 44100 $dstPath
        } else {
            Copy-Item -Path $srcPath -Destination $dstPath -Force
        }
    }
    $Copied++
}

Write-Host "[Ski Import] 2D/Font/Audio items processed: $Copied (missing: $Missing)"

# -----------------------------------------------------------------------------
# 2. 3D Model Export via Headless Blender (.gltf/.glb + KayKit anim merge -> .glb)
# -----------------------------------------------------------------------------
if ($SkipBlender) {
    Write-Host "[Ski Import] -SkipBlender set; skipping 3D model conversion." -ForegroundColor Yellow
    exit 0
}

function Find-Blender {
    param([string]$Hint)
    if (-not [string]::IsNullOrWhiteSpace($Hint) -and (Test-Path $Hint)) { return $Hint }
    $cmd = Get-Command blender -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }

    $SearchRoots = @(
        "C:\Program Files\Blender Foundation",
        "$env:LOCALAPPDATA\Programs\Blender Foundation"
    )
    foreach ($r in $SearchRoots) {
        if (Test-Path $r) {
            $found = Get-ChildItem -Path $r -Filter "blender.exe" -Recurse -ErrorAction SilentlyContinue |
                Sort-Object FullName -Descending | Select-Object -First 1
            if ($found) { return $found.FullName }
        }
    }
    return $null
}

$BlenderPath = Find-Blender -Hint $BlenderExe
$PyScript = Join-Path $PSScriptRoot "convert_models_blender.py"

if (-not $BlenderPath) {
    Write-Warning "Blender not found! Install Blender or pass -BlenderExe 'C:\Path\to\blender.exe'."
    Write-Warning "Copying standalone Ranger.glb & Skeleton_Minion.glb (unmerged) as temporary placeholders..."
    if (-not $DryRun) {
        Copy-Item (Join-Path $SrcRoot "kaykit_adventurers/Characters/gltf/Ranger.glb") (Join-Path $DstAssets "models/characters/hero_ranger.glb") -Force
        Copy-Item (Join-Path $SrcRoot "kaykit_skeletons/characters/gltf/Skeleton_Minion.glb") (Join-Path $DstAssets "models/characters/enemy_runner.glb") -Force
    }
    exit 0
}

if (-not (Test-Path $PyScript)) {
    throw "Missing Blender converter script: $PyScript"
}

Write-Host "[Ski Import] Running Blender headless: $BlenderPath"
$BlenderArgs = @("--background", "--factory-startup", "--python", $PyScript, "--", $SrcRoot, $DstAssets)
if ($DryRun) { $BlenderArgs += "--dry-run" }

& $BlenderPath @BlenderArgs
if ($LASTEXITCODE -ne 0) {
    throw "Blender model conversion failed with exit code $LASTEXITCODE"
}

Write-Host "[Ski Import] Complete! All assets staged in $DstAssets" -ForegroundColor Green