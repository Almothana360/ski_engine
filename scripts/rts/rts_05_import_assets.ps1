#Requires -Version 5.1
<#
.SYNOPSIS
  Phase 2B - Imports 3D models (via Blender CLI), Sprite UI, alpha-keyed Icons/Cursors, Fonts, and SFX for Ski Total War.
.PARAMETER DryRun
  Prints planned operations without writing files.
.PARAMETER SkipBlender
  Skips Blender .glb conversion (fast re-run when iterating only on UI/SFX/Fonts).
#>
param(
    [switch] $DryRun,
    [switch] $SkipBlender
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RepoRoot  = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$ArtSrc    = Join-Path $RepoRoot "art_source"
$RtsSrc    = Join-Path $RepoRoot "art_source_rts"
$UnzipRoot = Join-Path $RtsSrc "unzip"
$GameRoot  = Join-Path $RepoRoot "games\ski_total_war"
$AssetsDir = Join-Path $GameRoot "assets"
$Blender   = "C:\Users\ALMOTHANA\Desktop\blender-5.3.0-windows-x64\blender.exe"
$PyScript  = Join-Path $PSScriptRoot "rts_convert_blender.py"

$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

Add-Type -AssemblyName System.Drawing

function Ensure-Dir([string]$path) {
    if (-not $DryRun -and -not (Test-Path $path)) {
        New-Item -ItemType Directory -Path $path -Force | Out-Null
    }
}

function Copy-AssetFile([string]$Src, [string]$DstRel) {
    $dst = Join-Path $AssetsDir $DstRel
    if (-not (Test-Path $Src)) {
        Write-Host "  [WARN] Missing source: $Src" -ForegroundColor Yellow
        return $false
    }
    if ($DryRun) {
        Write-Host "  [DRY-COPY] $DstRel" -ForegroundColor DarkGray
        return $true
    }
    Ensure-Dir (Split-Path -Parent $dst)
    Copy-Item -Path $Src -Destination $dst -Force
    Write-Host "  [OK]   $DstRel" -ForegroundColor Green
    return $true
}

# Indexes game_icons PNGs once (ignoring macOS ._ stubs)
$IconIndex = @{}
$GameIconsRoot = Join-Path $ArtSrc "game_icons"
if (Test-Path $GameIconsRoot) {
    Get-ChildItem -Path $GameIconsRoot -Recurse -Filter "*.png" -File | ForEach-Object {
        if (-not $_.Name.StartsWith("._")) {
            $key = $_.Name.ToLowerInvariant()
            if (-not $IconIndex.ContainsKey($key)) {
                $IconIndex[$key] = $_.FullName
            }
        }
    }
}

function Convert-BlackBgIconToTransparentPng {
    param(
        [string[]] $CandidateNames,
        [string]   $DstRel,
        [int]      $TargetSize = 128,
        [int]      $TintR = 255,
        [int]      $TintG = 255,
        [int]      $TintB = 255
    )

    $srcPath = $null
    foreach ($cand in $CandidateNames) {
        $k = $cand.ToLowerInvariant()
        if ($IconIndex.ContainsKey($k)) {
            $srcPath = $IconIndex[$k]
            break
        }
    }

    if (-not $srcPath) {
        Write-Host "  [WARN] No game-icon match for $DstRel (tried: $($CandidateNames -join ', '))" -ForegroundColor Yellow
        return $false
    }

    if ($DryRun) {
        Write-Host "  [DRY-ICON] $([System.IO.Path]::GetFileName($srcPath)) -> $DstRel (${TargetSize}px)" -ForegroundColor DarkGray
        return $true
    }

    $dstPath = Join-Path $AssetsDir $DstRel
    Ensure-Dir (Split-Path -Parent $dstPath)

    $srcBmp = [System.Drawing.Bitmap]::FromFile($srcPath)
    $resized = New-Object System.Drawing.Bitmap($TargetSize, $TargetSize, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $gfx = [System.Drawing.Graphics]::FromImage($resized)
    $gfx.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $gfx.SmoothingMode     = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
    $gfx.Clear([System.Drawing.Color]::Transparent)
    $gfx.DrawImage($srcBmp, 0, 0, $TargetSize, $TargetSize)
    $gfx.Dispose()
    $srcBmp.Dispose()

    # Fast LockBits luminance-to-alpha conversion (turns solid black bg into crisp alpha)
    $rect = New-Object System.Drawing.Rectangle(0, 0, $TargetSize, $TargetSize)
    $data = $resized.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadWrite, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $byteCount = [Math]::Abs($data.Stride) * $TargetSize
    $buf = New-Object byte[] $byteCount
    [System.Runtime.InteropServices.Marshal]::Copy($data.Scan0, $buf, 0, $byteCount)

    for ($i = 0; $i -lt $byteCount; $i += 4) {
        $b = [int]$buf[$i]
        $g = [int]$buf[$i + 1]
        $r = [int]$buf[$i + 2]
        $a = [int]$buf[$i + 3]

        $lum = [Math]::Max($r, [Math]::Max($g, $b))
        $newA = [int](($lum * $a) / 255)
        if ($newA -lt 10) { $newA = 0 }

        $buf[$i]     = [byte]$TintB
        $buf[$i + 1] = [byte]$TintG
        $buf[$i + 2] = [byte]$TintR
        $buf[$i + 3] = [byte]$newA
    }

    [System.Runtime.InteropServices.Marshal]::Copy($buf, 0, $data.Scan0, $byteCount)
    $resized.UnlockBits($data)
    $resized.Save($dstPath, [System.Drawing.Imaging.ImageFormat]::Png)
    $resized.Dispose()

    Write-Host "  [ICON] $DstRel <- $([System.IO.Path]::GetFileName($srcPath))" -ForegroundColor Cyan
    return $true
}

Write-Host "=================================================================" -ForegroundColor Yellow
Write-Host "SKI TOTAL WAR - PHASE 2B ASSET IMPORT PIPELINE" -ForegroundColor Yellow
Write-Host "=================================================================" -ForegroundColor Yellow

# -----------------------------------------------------------------------------
# 1. Blender 3D Model Conversion & anim_clips.lua Generation
# -----------------------------------------------------------------------------
if (-not $SkipBlender) {
    if (-not (Test-Path $Blender)) {
        throw "Blender CLI not found at: $Blender"
    }
    if (-not (Test-Path $PyScript)) {
        throw "Missing Blender script: $PyScript"
    }

    Write-Host "`n[1/5] Running Blender CLI 3D Model Converter..." -ForegroundColor Yellow
    $bArgs = @("--background", "--python", $PyScript, "--", $ArtSrc, $RtsSrc, $GameRoot)
    if ($DryRun) { $bArgs += "--dry-run" }
    & $Blender @bArgs
    if ($LASTEXITCODE -ne 0) {
        throw "Blender conversion failed with exit code $LASTEXITCODE"
    }
} else {
    Write-Host "`n[1/5] Skipping Blender conversion (-SkipBlender)." -ForegroundColor DarkGray
}

# -----------------------------------------------------------------------------
# 2. 2D Sprite UI Skin (Gothic UI + Dark Fantasy UI + Medieval UI Meters)
# -----------------------------------------------------------------------------
Write-Host "`n[2/5] Importing Sprite UI Skin..." -ForegroundColor Yellow
$UiCopies = @(
    @((Join-Path $UnzipRoot "Gothic UI\PNG\BUTTONS\menu box_01.png"),                                       "textures\ui\panel.png"),
    @((Join-Path $UnzipRoot "Gothic UI\PNG\BUTTONS\menu box_02.png"),                                       "textures\ui\panel_alt.png"),
    @((Join-Path $UnzipRoot "Gothic UI\PNG\BUTTONS\button 01_off.png"),                                     "textures\ui\btn_normal.png"),
    @((Join-Path $UnzipRoot "Gothic UI\PNG\BUTTONS\button 01_hover.png"),                                   "textures\ui\btn_hover.png"),
    @((Join-Path $UnzipRoot "Gothic UI\PNG\BUTTONS\button 01_press.png"),                                   "textures\ui\btn_pressed.png"),
    @((Join-Path $UnzipRoot "Gothic UI\PNG\BUTTONS\button 01_locked.png"),                                  "textures\ui\btn_disabled.png"),
    @((Join-Path $UnzipRoot "Medieval UI\PNG\METERS\progress bar.png"),                                     "textures\ui\bar_bg.png"),
    @((Join-Path $UnzipRoot "Medieval UI\PNG\METERS\progress meter.png"),                                   "textures\ui\bar_fill.png"),
    @((Join-Path $UnzipRoot "Dark Fantasy ui\DARK FANTASY USER INTERFACE\PNG\1-SILVER\FRAMES\frame_silver-01.png"),  "textures\ui\card_normal.png"),
    @((Join-Path $UnzipRoot "Dark Fantasy ui\DARK FANTASY USER INTERFACE\PNG\2-GOLDEN\FRAMES\frame_golden-01.png"),  "textures\ui\card_hover.png"),
    @((Join-Path $UnzipRoot "Dark Fantasy ui\DARK FANTASY USER INTERFACE\PNG\2-GOLDEN\FRAMES\frame_golden-02.png"),  "textures\ui\card_selected.png"),
    @((Join-Path $UnzipRoot "Dark Fantasy ui\DARK FANTASY USER INTERFACE\PNG\2-GOLDEN\FRAMES\border_golden-01.png"), "textures\ui\marquee.png"),
    @((Join-Path $UnzipRoot "Fantasy Map 1\Fantasy Map 1 -by Acasas-\PNG\Rose of the winds.png"),           "textures\ui\compass_rose.png")
)
foreach ($pair in $UiCopies) {
    [void](Copy-AssetFile $pair[0] $pair[1])
}

# -----------------------------------------------------------------------------
# 3. Alpha-Keyed Portraits, Stance/HUD Icons & 32x32 Contextual Cursors
# -----------------------------------------------------------------------------
Write-Host "`n[3/5] Generating Transparent Portraits, Stance Icons & Cursors..." -ForegroundColor Yellow

# Unit Portraits (128x128 crisp alpha silhouettes, tinted in-game by faction/gold)
[void](Convert-BlackBgIconToTransparentPng -CandidateNames @("swordman.png", "broadsword.png", "ancient-sword.png")             -DstRel "textures\icons\portrait_swordsman.png" -TargetSize 128)
[void](Convert-BlackBgIconToTransparentPng -CandidateNames @("spear-hook.png", "pikeman.png", "halberd.png", "round-shield.png") -DstRel "textures\icons\portrait_spearman.png"  -TargetSize 128)
[void](Convert-BlackBgIconToTransparentPng -CandidateNames @("bowman.png", "bow-arrow.png", "crossbow.png", "archery-target.png") -DstRel "textures\icons\portrait_archer.png"    -TargetSize 128)
[void](Convert-BlackBgIconToTransparentPng -CandidateNames @("cavalry.png", "cloaked-figure-on-horseback.png", "chess-knight.png") -DstRel "textures\icons\portrait_cavalry.png"   -TargetSize 128)

# Stance & HUD Icons (64x64)
[void](Convert-BlackBgIconToTransparentPng -CandidateNames @("walking-boot.png", "boots.png", "running-ninja.png")       -DstRel "textures\icons\stance_run.png"          -TargetSize 64)
[void](Convert-BlackBgIconToTransparentPng -CandidateNames @("shield.png", "round-shield.png", "defensive-wall.png")     -DstRel "textures\icons\stance_guard.png"        -TargetSize 64)
[void](Convert-BlackBgIconToTransparentPng -CandidateNames @("dodge.png", "acrobatic.png", "arrow-flights.png")          -DstRel "textures\icons\stance_skirmish.png"     -TargetSize 64)
[void](Convert-BlackBgIconToTransparentPng -CandidateNames @("archery-target.png", "arrow-cluster.png", "arrowhead.png") -DstRel "textures\icons\stance_fire_at_will.png" -TargetSize 64)
[void](Convert-BlackBgIconToTransparentPng -CandidateNames @("hand.png", "cancel.png")                                   -DstRel "textures\icons\stance_halt.png"         -TargetSize 64)
[void](Convert-BlackBgIconToTransparentPng -CandidateNames @("pause-button.png")                                         -DstRel "textures\icons\hud_pause.png"           -TargetSize 64)
[void](Convert-BlackBgIconToTransparentPng -CandidateNames @("play-button.png")                                          -DstRel "textures\icons\hud_play.png"            -TargetSize 64)
[void](Convert-BlackBgIconToTransparentPng -CandidateNames @("castle.png", "elven-castle.png", "oppidum.png")            -DstRel "textures\icons\hud_settlement.png"      -TargetSize 64)
[void](Convert-BlackBgIconToTransparentPng -CandidateNames @("boar-ensign.png", "allied-star.png", "brutal-helm.png")    -DstRel "textures\icons\hud_banner.png"          -TargetSize 64)

# Contextual Cursors (32x32)
[void](Convert-BlackBgIconToTransparentPng -CandidateNames @("click.png", "arrowhead.png")               -DstRel "textures\cursors\cursor_pointer.png" -TargetSize 32 -TintR 245 -TintG 235 -TintB 205)
[void](Convert-BlackBgIconToTransparentPng -CandidateNames @("bullseye.png", "archery-target.png")       -DstRel "textures\cursors\cursor_move.png"    -TargetSize 32 -TintR 125 -TintG 242 -TintB 150)
[void](Convert-BlackBgIconToTransparentPng -CandidateNames @("crossed-swords.png", "duel.png", "ancient-sword.png") -DstRel "textures\cursors\cursor_attack.png" -TargetSize 32 -TintR 245 -TintG 98 -TintB 88)
[void](Convert-BlackBgIconToTransparentPng -CandidateNames @("arrow-flights.png", "crossbow.png")        -DstRel "textures\cursors\cursor_shoot.png"   -TargetSize 32 -TintR 250 -TintG 212 -TintB 95)

# -----------------------------------------------------------------------------
# 4. Fonts (Cinzel + Libre Caslon Text)
# -----------------------------------------------------------------------------
Write-Host "`n[4/5] Importing Typography (Cinzel & Libre Caslon Text)..." -ForegroundColor Yellow
$FontCopies = @(
    @((Join-Path $UnzipRoot "Cinzel\static\Cinzel-Bold.ttf"),                 "fonts\cinzel_bold.ttf"),
    @((Join-Path $UnzipRoot "Cinzel\static\Cinzel-SemiBold.ttf"),             "fonts\cinzel_semibold.ttf"),
    @((Join-Path $UnzipRoot "Libre_Caslon_Text\LibreCaslonText-Regular.ttf"), "fonts\caslon_regular.ttf"),
    @((Join-Path $UnzipRoot "Libre_Caslon_Text\LibreCaslonText-Bold.ttf"),    "fonts\caslon_bold.ttf")
)
foreach ($pair in $FontCopies) {
    [void](Copy-AssetFile $pair[0] $pair[1])
}

# -----------------------------------------------------------------------------
# 5. Battlefield & UI Audio SFX (No Music; ignores macOS __MACOSX / ._ stubs)
# -----------------------------------------------------------------------------
Write-Host "`n[5/5] Importing Battlefield & UI SFX (SFX Only)..." -ForegroundColor Yellow
$KImpact = Join-Path $UnzipRoot "kenney_impact-sounds\Audio"
$KRpg    = Join-Path $UnzipRoot "kenney_rpg-audio\Audio"
$KUi     = Join-Path $UnzipRoot "kenney_ui-audio\Audio"
$Smacks  = Join-Path $UnzipRoot "Smacks & Scuffles Pack 1\Smacks-And-Scuffles_Pack01\Audio\SFX\Wave"

$AudioCopies = @(
    # Atmosphere & Battle Signals
    @((Join-Path $UnzipRoot "Massive Horn.wav"),                  "audio\sfx\war_horn.wav"),
    @((Join-Path $UnzipRoot "wind woosh loop.ogg"),               "audio\sfx\wind_loop.ogg"),
    @((Join-Path $KImpact   "impactBell_heavy_000.ogg"),          "audio\sfx\settlement_capture.ogg"),

    # Ranged Volleys (Bow release + arrow whoosh + arrow impacts)
    @((Join-Path $UnzipRoot "shoot.ogg"),                         "audio\sfx\bow_shoot.ogg"),
    @((Join-Path $UnzipRoot "swishes\swishes\swish-1.wav"),       "audio\sfx\arrow_whoosh_01.wav"),
    @((Join-Path $UnzipRoot "swishes\swishes\swish-2.wav"),       "audio\sfx\arrow_whoosh_02.wav"),
    @((Join-Path $UnzipRoot "swishes\swishes\swish-3.wav"),       "audio\sfx\arrow_whoosh_03.wav"),
    @((Join-Path $UnzipRoot "swishes\swishes\swish-4.wav"),       "audio\sfx\arrow_whoosh_04.wav"),
    @((Join-Path $UnzipRoot "arrowhits\arrowHit\arrowHit01.wav"), "audio\sfx\arrow_hit_01.wav"),
    @((Join-Path $UnzipRoot "arrowhits\arrowHit\arrowHit02.wav"), "audio\sfx\arrow_hit_02.wav"),
    @((Join-Path $UnzipRoot "arrowhits\arrowHit\arrowHit03.wav"), "audio\sfx\arrow_hit_03.wav"),
    @((Join-Path $UnzipRoot "arrowhits\arrowHit\arrowHit04.wav"), "audio\sfx\arrow_hit_04.wav"),

    # Melee Clashes, Shield Thuds & Hits
    @((Join-Path $KImpact "impactMetal_medium_000.ogg"),          "audio\sfx\sword_clash_01.ogg"),
    @((Join-Path $KImpact "impactMetal_medium_001.ogg"),          "audio\sfx\sword_clash_02.ogg"),
    @((Join-Path $KImpact "impactMetal_medium_002.ogg"),          "audio\sfx\sword_clash_03.ogg"),
    @((Join-Path $KImpact "impactMetal_medium_003.ogg"),          "audio\sfx\sword_clash_04.ogg"),
    @((Join-Path $KImpact "impactMetal_heavy_000.ogg"),           "audio\sfx\sword_heavy_01.ogg"),
    @((Join-Path $KImpact "impactMetal_heavy_001.ogg"),           "audio\sfx\sword_heavy_02.ogg"),
    @((Join-Path $KImpact "impactPlank_medium_000.ogg"),          "audio\sfx\shield_thud_01.ogg"),
    @((Join-Path $KImpact "impactPlank_medium_001.ogg"),          "audio\sfx\shield_thud_02.ogg"),
    @((Join-Path $KImpact "impactPlank_medium_002.ogg"),          "audio\sfx\shield_thud_03.ogg"),
    @((Join-Path $Smacks  "0_Wound-Hit_SAS_1.wav"),               "audio\sfx\melee_hit_01.wav"),
    @((Join-Path $Smacks  "0_Wound-Hit_SAS_2.wav"),               "audio\sfx\melee_hit_02.wav"),
    @((Join-Path $Smacks  "0_Wound-Hit_SAS_3.wav"),               "audio\sfx\melee_hit_03.wav"),
    @((Join-Path $KRpg    "drawKnife1.ogg"),                      "audio\sfx\blade_draw_01.ogg"),
    @((Join-Path $KRpg    "drawKnife2.ogg"),                      "audio\sfx\blade_draw_02.ogg"),

    # Movement (Infantry March + Cavalry Gallop)
    @((Join-Path $KImpact   "footstep_grass_000.ogg"),            "audio\sfx\march_grass_01.ogg"),
    @((Join-Path $KImpact   "footstep_grass_001.ogg"),            "audio\sfx\march_grass_02.ogg"),
    @((Join-Path $KImpact   "footstep_grass_002.ogg"),            "audio\sfx\march_grass_03.ogg"),
    @((Join-Path $KImpact   "footstep_grass_003.ogg"),            "audio\sfx\march_grass_04.ogg"),
    @((Join-Path $UnzipRoot "gallop\gallop_01.ogg"),              "audio\sfx\gallop_01.ogg"),
    @((Join-Path $UnzipRoot "gallop\gallop_02.ogg"),              "audio\sfx\gallop_02.ogg"),

    # UI Feedback
    @((Join-Path $KUi  "click1.ogg"),                             "audio\sfx\ui_click.ogg"),
    @((Join-Path $KUi  "rollover1.ogg"),                          "audio\sfx\ui_hover.ogg"),
    @((Join-Path $KUi  "switch1.ogg"),                            "audio\sfx\ui_switch.ogg"),
    @((Join-Path $KRpg "metalClick.ogg"),                         "audio\sfx\ui_order.ogg")
)
foreach ($pair in $AudioCopies) {
    [void](Copy-AssetFile $pair[0] $pair[1])
}

# -----------------------------------------------------------------------------
# Write games/ski_total_war/shared/assets_manifest.lua
# -----------------------------------------------------------------------------
if (-not $DryRun) {
    $manifestPath = Join-Path $GameRoot "shared\assets_manifest.lua"
    Ensure-Dir (Split-Path -Parent $manifestPath)
    $manifest = @'
-- Auto-generated by scripts/rts/rts_05_import_assets.ps1
return {
    models = {
        units = {
            swordsman     = "assets/models/units/unit_swordsman.glb",
            spearman      = "assets/models/units/unit_spearman.glb",
            archer        = "assets/models/units/unit_archer.glb",
            cavalry       = "assets/models/units/unit_cavalry.glb",
            cavalry_white = "assets/models/units/unit_cavalry_white.glb",
        },
        combat = {
            arrow = "assets/models/combat/arrow.glb",
        },
        banners = {
            blue          = "assets/models/banners/banner_blue.glb",
            red           = "assets/models/banners/banner_red.glb",
            gold          = "assets/models/banners/banner_gold.glb",
            green         = "assets/models/banners/banner_green.glb",
            white         = "assets/models/banners/banner_white.glb",
            regiment_blue = "assets/models/banners/regiment_blue.glb",
            regiment_red  = "assets/models/banners/regiment_red.glb",
        },
        env = {
            tree_oak_1  = "assets/models/env/tree_oak_1.glb",
            tree_oak_2  = "assets/models/env/tree_oak_2.glb",
            tree_pine_1 = "assets/models/env/tree_pine_1.glb",
            tree_pine_2 = "assets/models/env/tree_pine_2.glb",
            bush_1      = "assets/models/env/bush_1.glb",
            rock_1      = "assets/models/env/rock_1.glb",
            rock_2      = "assets/models/env/rock_2.glb",
        },
        settlements = {
            capital        = "assets/models/settlements/settlement_capital.glb",
            fort           = "assets/models/settlements/settlement_fort.glb",
            town           = "assets/models/settlements/settlement_town.glb",
            village        = "assets/models/settlements/settlement_village.glb",
            mountain       = "assets/models/settlements/map_mountain.glb",
            mountain_group = "assets/models/settlements/map_mountain_group.glb",
            forest_group   = "assets/models/settlements/map_forest_group.glb",
        },
    },
    ui = {
        panel         = "assets/textures/ui/panel.png",
        panel_alt     = "assets/textures/ui/panel_alt.png",
        btn_normal    = "assets/textures/ui/btn_normal.png",
        btn_hover     = "assets/textures/ui/btn_hover.png",
        btn_pressed   = "assets/textures/ui/btn_pressed.png",
        btn_disabled  = "assets/textures/ui/btn_disabled.png",
        bar_bg        = "assets/textures/ui/bar_bg.png",
        bar_fill      = "assets/textures/ui/bar_fill.png",
        card_normal   = "assets/textures/ui/card_normal.png",
        card_hover    = "assets/textures/ui/card_hover.png",
        card_selected = "assets/textures/ui/card_selected.png",
        marquee       = "assets/textures/ui/marquee.png",
        compass_rose  = "assets/textures/ui/compass_rose.png",
    },
    icons = {
        portrait_swordsman = "assets/textures/icons/portrait_swordsman.png",
        portrait_spearman  = "assets/textures/icons/portrait_spearman.png",
        portrait_archer    = "assets/textures/icons/portrait_archer.png",
        portrait_cavalry   = "assets/textures/icons/portrait_cavalry.png",
        stance_run         = "assets/textures/icons/stance_run.png",
        stance_guard       = "assets/textures/icons/stance_guard.png",
        stance_skirmish    = "assets/textures/icons/stance_skirmish.png",
        stance_fire        = "assets/textures/icons/stance_fire_at_will.png",
        stance_halt        = "assets/textures/icons/stance_halt.png",
        hud_pause          = "assets/textures/icons/hud_pause.png",
        hud_play           = "assets/textures/icons/hud_play.png",
        hud_settlement     = "assets/textures/icons/hud_settlement.png",
        hud_banner         = "assets/textures/icons/hud_banner.png",
    },
    cursors = {
        pointer = "assets/textures/cursors/cursor_pointer.png",
        move    = "assets/textures/cursors/cursor_move.png",
        attack  = "assets/textures/cursors/cursor_attack.png",
        shoot   = "assets/textures/cursors/cursor_shoot.png",
    },
    fonts = {
        title    = "assets/fonts/cinzel_bold.ttf",
        header   = "assets/fonts/cinzel_semibold.ttf",
        body     = "assets/fonts/caslon_regular.ttf",
        body_b   = "assets/fonts/caslon_bold.ttf",
    },
    sfx = {
        war_horn           = "assets/audio/sfx/war_horn.wav",
        wind_loop          = "assets/audio/sfx/wind_loop.ogg",
        settlement_capture = "assets/audio/sfx/settlement_capture.ogg",
        bow_shoot          = "assets/audio/sfx/bow_shoot.ogg",
        arrow_whoosh = {
            "assets/audio/sfx/arrow_whoosh_01.wav",
            "assets/audio/sfx/arrow_whoosh_02.wav",
            "assets/audio/sfx/arrow_whoosh_03.wav",
            "assets/audio/sfx/arrow_whoosh_04.wav",
        },
        arrow_hit = {
            "assets/audio/sfx/arrow_hit_01.wav",
            "assets/audio/sfx/arrow_hit_02.wav",
            "assets/audio/sfx/arrow_hit_03.wav",
            "assets/audio/sfx/arrow_hit_04.wav",
        },
        sword_clash = {
            "assets/audio/sfx/sword_clash_01.ogg",
            "assets/audio/sfx/sword_clash_02.ogg",
            "assets/audio/sfx/sword_clash_03.ogg",
            "assets/audio/sfx/sword_clash_04.ogg",
        },
        sword_heavy = {
            "assets/audio/sfx/sword_heavy_01.ogg",
            "assets/audio/sfx/sword_heavy_02.ogg",
        },
        shield_thud = {
            "assets/audio/sfx/shield_thud_01.ogg",
            "assets/audio/sfx/shield_thud_02.ogg",
            "assets/audio/sfx/shield_thud_03.ogg",
        },
        melee_hit = {
            "assets/audio/sfx/melee_hit_01.wav",
            "assets/audio/sfx/melee_hit_02.wav",
            "assets/audio/sfx/melee_hit_03.wav",
        },
        blade_draw = {
            "assets/audio/sfx/blade_draw_01.ogg",
            "assets/audio/sfx/blade_draw_02.ogg",
        },
        march_grass = {
            "assets/audio/sfx/march_grass_01.ogg",
            "assets/audio/sfx/march_grass_02.ogg",
            "assets/audio/sfx/march_grass_03.ogg",
            "assets/audio/sfx/march_grass_04.ogg",
        },
        gallop = {
            "assets/audio/sfx/gallop_01.ogg",
            "assets/audio/sfx/gallop_02.ogg",
        },
        ui_click  = "assets/audio/sfx/ui_click.ogg",
        ui_hover  = "assets/audio/sfx/ui_hover.ogg",
        ui_switch = "assets/audio/sfx/ui_switch.ogg",
        ui_order  = "assets/audio/sfx/ui_order.ogg",
    },
}
'@
    [System.IO.File]::WriteAllText($manifestPath, ($manifest -replace "`r`n", "`n"), $Utf8NoBom)
    Write-Host "`n[WRITE] games/ski_total_war/shared/assets_manifest.lua" -ForegroundColor Cyan
}

Write-Host "`nPhase 2B asset import complete!" -ForegroundColor Green