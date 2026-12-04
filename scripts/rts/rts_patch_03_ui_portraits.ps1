#Requires -Version 5.1
<#
.SYNOPSIS
  Patch 03 - White-Transparent Icons & Cursors, Blender 3D Studio Unit Portraits,
  Calibrated 12px 9-Slice Medieval UI Chrome & Gold-Accent Marquee Box.
.DESCRIPTION
  Pure ASCII, UTF-8 (no BOM), idempotent. Writes scripts/rts/rts_render_portraits.py automatically.
#>
param(
    [string] $WhiteIconsRoot = "",
    [string] $RtsSrc         = "",
    [string] $UnzipRoot      = "",
    [string] $GameRoot       = "",
    [string] $Blender        = "",
    [switch] $SkipRender
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

function Resolve-OptPath([string]$Val, [string]$DefaultPath) {
    if ([string]::IsNullOrWhiteSpace($Val)) { return $DefaultPath }
    if (Test-Path $Val) { return (Resolve-Path $Val).Path }
    if ([System.IO.Path]::IsPathRooted($Val)) { return $Val }
    return [System.IO.Path]::GetFullPath((Join-Path (Get-Location).Path $Val))
}

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
if (-not (Test-Path (Join-Path $RepoRoot "CMakeLists.txt"))) {
    throw "Expected ski_engine repo root at '$RepoRoot'."
}

$RtsSrc         = Resolve-OptPath $RtsSrc         (Join-Path $RepoRoot "art_source_rts")
$UnzipRoot      = Resolve-OptPath $UnzipRoot      (Join-Path $RtsSrc "unzip")
$WhiteIconsRoot = Resolve-OptPath $WhiteIconsRoot (Join-Path $RtsSrc "game-icons.net.png-white")
$GameRoot       = Resolve-OptPath $GameRoot       (Join-Path $RepoRoot "games\ski_total_war")
$AssetsDir      = Join-Path $GameRoot "assets"
$Blender        = Resolve-OptPath $Blender        "C:\Users\ALMOTHANA\Desktop\blender-5.3.0-windows-x64\blender.exe"
$PortPy         = Join-Path $PSScriptRoot "rts_render_portraits.py"
$Utf8NoBom      = New-Object System.Text.UTF8Encoding($false)

if (-not (Test-Path $WhiteIconsRoot)) {
    throw "White icons folder not found at: $WhiteIconsRoot (override with -WhiteIconsRoot)"
}

Add-Type -AssemblyName System.Drawing

function Ensure-Dir([string]$path) {
    if (-not (Test-Path $path)) { New-Item -ItemType Directory -Path $path -Force | Out-Null }
}

# -----------------------------------------------------------------------------
# 0. Write scripts/rts/rts_render_portraits.py (Blender 5.3.0 Studio Renderer)
# -----------------------------------------------------------------------------
$PortPyContent = @'
import math
import os
import sys
import bpy
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
if len(argv) < 1:
    raise SystemExit("Usage: blender --background --python rts_render_portraits.py -- <game_assets_dir>")

ASSETS_DIR = os.path.abspath(argv[0])

PORTRAITS = [
    ("models/units/unit_swordsman.glb", "textures/portraits/raw_swordsman.png", 0.56, 28.0, 10.0, 2.30),
    ("models/units/unit_spearman.glb",  "textures/portraits/raw_spearman.png",  0.56, 26.0, 10.0, 2.40),
    ("models/units/unit_archer.glb",    "textures/portraits/raw_archer.png",    0.56, 30.0, 10.0, 2.30),
    ("models/units/unit_cavalry.glb",   "textures/portraits/raw_cavalry.png",   0.52, 42.0, 12.0, 2.55),
]


def get_bounds(meshes):
    bmin = Vector((1e9, 1e9, 1e9))
    bmax = Vector((-1e9, -1e9, -1e9))
    for obj in meshes:
        if obj.type != "MESH" or len(obj.data.vertices) == 0:
            continue
        for c in obj.bound_box:
            wc = obj.matrix_world @ Vector(c)
            bmin.x, bmin.y, bmin.z = min(bmin.x, wc.x), min(bmin.y, wc.y), min(bmin.z, wc.z)
            bmax.x, bmax.y, bmax.z = max(bmax.x, wc.x), max(bmax.y, wc.y), max(bmax.z, wc.z)
    return bmin, bmax


def render_one(src_rel, dst_rel, focus_h_ratio, yaw_deg, pitch_deg, dist_mult):
    src = os.path.join(ASSETS_DIR, src_rel)
    dst = os.path.join(ASSETS_DIR, dst_rel)
    if not os.path.isfile(src):
        print(f"  [SKIP] Missing model: {src_rel}")
        return

    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.render.film_transparent = True
    scene.render.resolution_x = 256
    scene.render.resolution_y = 320
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"

    if hasattr(scene, "display") and hasattr(scene.display, "shading"):
        sh = scene.display.shading
        if hasattr(sh, "light"):
            sh.light = "STUDIO"
        if hasattr(sh, "color_type"):
            sh.color_type = "TEXTURE"
        if hasattr(sh, "show_specular_highlight"):
            sh.show_specular_highlight = True
        if hasattr(sh, "show_cavity"):
            sh.show_cavity = True

    bpy.ops.import_scene.gltf(filepath=src)
    meshes = [o for o in bpy.data.objects if o.type == "MESH"]
    if not meshes:
        return

    bmin, bmax = get_bounds(meshes)
    size = bmax - bmin
    radius = max(size.x, size.y, size.z) * 0.5
    target = Vector((
        0.5 * (bmin.x + bmax.x),
        0.5 * (bmin.y + bmax.y),
        bmin.z + size.z * focus_h_ratio,
    ))

    yaw = math.radians(yaw_deg)
    pitch = math.radians(pitch_deg)
    dist = max(1.2, radius * dist_mult)
    cam_pos = target + Vector((
        math.sin(yaw) * math.cos(pitch) * dist,
        -math.cos(yaw) * math.cos(pitch) * dist,
        math.sin(pitch) * dist,
    ))

    cam_data = bpy.data.cameras.new("PortraitCam")
    cam_data.lens = 58.0
    cam_obj = bpy.data.objects.new("PortraitCam", cam_data)
    bpy.context.collection.objects.link(cam_obj)
    cam_obj.location = cam_pos
    direction = (target - cam_pos).normalized()
    cam_obj.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam_obj

    os.makedirs(os.path.dirname(dst), exist_ok=True)
    scene.render.filepath = dst
    bpy.ops.render.render(write_still=True)
    print(f"  [PORTRAIT] Rendered {dst_rel}")


def main():
    print("\n[RTS Portrait Renderer] Rendering 3D unit portraits...")
    for item in PORTRAITS:
        render_one(*item)
    print("[RTS Portrait Renderer] Done.\n")


if __name__ == "__main__":
    main()
'@
[System.IO.File]::WriteAllText($PortPy, (($PortPyContent -replace "`r`n", "`n").TrimStart("`n")), $Utf8NoBom)

# -----------------------------------------------------------------------------
# Helper Functions (Strict PowerShell 5.1 Safe Variable Math)
# -----------------------------------------------------------------------------
$IconIndex = @{}
Get-ChildItem -Path $WhiteIconsRoot -Recurse -Filter "*.png" -File | ForEach-Object {
    if (-not $_.Name.StartsWith("._")) {
        $k = $_.Name.ToLowerInvariant()
        if (-not $IconIndex.ContainsKey($k)) { $IconIndex[$k] = $_.FullName }
    }
}

function Export-WhiteIconPng {
    param(
        [string[]] $CandidateNames,
        [string]   $DstRel,
        [int]      $TargetSize = 64,
        [int]      $TintR = 255,
        [int]      $TintG = 255,
        [int]      $TintB = 255,
        [bool]     $DarkOutline = $false
    )

    $srcPath = $null
    foreach ($c in $CandidateNames) {
        $k = $c.ToLowerInvariant()
        if ($IconIndex.ContainsKey($k)) { $srcPath = $IconIndex[$k]; break }
    }
    if (-not $srcPath) {
        Write-Host "  [WARN] Missing white icon for $DstRel" -ForegroundColor Yellow
        return
    }

    $dstPath = Join-Path $AssetsDir $DstRel
    Ensure-Dir (Split-Path -Parent $dstPath)

    $pad    = if ($DarkOutline) { 2 } else { 0 }
    $drawSz = $TargetSize - ($pad * 2)

    $srcBmp = [System.Drawing.Bitmap]::FromFile($srcPath)
    $bmp    = New-Object System.Drawing.Bitmap($TargetSize, $TargetSize, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $gfx    = [System.Drawing.Graphics]::FromImage($bmp)
    $gfx.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $gfx.SmoothingMode     = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
    $gfx.Clear([System.Drawing.Color]::Transparent)
    $gfx.DrawImage($srcBmp, $pad, $pad, $drawSz, $drawSz)
    $gfx.Dispose()
    $srcBmp.Dispose()

    $rect      = New-Object System.Drawing.Rectangle(0, 0, $TargetSize, $TargetSize)
    $data      = $bmp.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadWrite, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $byteCount = [Math]::Abs($data.Stride) * $TargetSize
    $buf       = New-Object byte[] $byteCount
    [System.Runtime.InteropServices.Marshal]::Copy($data.Scan0, $buf, 0, $byteCount)

    $alphaGrid = New-Object byte[] ($TargetSize * $TargetSize)
    for ($y = 0; $y -lt $TargetSize; $y++) {
        $rowOff = $y * $data.Stride
        $aRow   = $y * $TargetSize
        for ($x = 0; $x -lt $TargetSize; $x++) {
            $idx = $rowOff + ($x * 4)
            $a   = [int]$buf[$idx + 3]
            if ($a -lt 10) { $a = 0 }
            $alphaGrid[$aRow + $x] = [byte]$a
            $buf[$idx]     = [byte]$TintB
            $buf[$idx + 1] = [byte]$TintG
            $buf[$idx + 2] = [byte]$TintR
            $buf[$idx + 3] = [byte]$a
        }
    }

    if ($DarkOutline) {
        $lim = $TargetSize - 1
        for ($y = 1; $y -lt $lim; $y++) {
            $rowOff = $y * $data.Stride
            $aRow   = $y * $TargetSize
            for ($x = 1; $x -lt $lim; $x++) {
                $curA = [int]$alphaGrid[$aRow + $x]
                if ($curA -lt 85) {
                    $maxNbr = 0
                    for ($oy = -1; $oy -le 1; $oy++) {
                        $nyRow = ($y + $oy) * $TargetSize
                        for ($ox = -1; $ox -le 1; $ox++) {
                            $na = [int]$alphaGrid[$nyRow + ($x + $ox)]
                            if ($na -gt $maxNbr) { $maxNbr = $na }
                        }
                    }
                    if ($maxNbr -gt 95) {
                        $idx = $rowOff + ($x * 4)
                        $buf[$idx]     = 14
                        $buf[$idx + 1] = 12
                        $buf[$idx + 2] = 10
                        $buf[$idx + 3] = [byte][Math]::Min(245, $maxNbr)
                    }
                }
            }
        }
    }

    [System.Runtime.InteropServices.Marshal]::Copy($buf, 0, $data.Scan0, $byteCount)
    $bmp.UnlockBits($data)
    $bmp.Save($dstPath, [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
    Write-Host "  [ICON] $DstRel <- $([System.IO.Path]::GetFileName($srcPath))" -ForegroundColor Green
}

function New-MedievalNineSlice {
    param(
        [string] $DstRel,
        [int]    $W,
        [int]    $H,
        [System.Drawing.Color] $TopCol,
        [System.Drawing.Color] $BotCol,
        [System.Drawing.Color] $OuterBorder,
        [System.Drawing.Color] $InnerBorder,
        [System.Drawing.Color] $RivetCol,
        [string] $PatternPath = $null
    )
    $dstPath = Join-Path $AssetsDir $DstRel
    Ensure-Dir (Split-Path -Parent $dstPath)

    $w3  = $W - 3;  $h3  = $H - 3
    $w4  = $W - 4;  $h4  = $H - 4
    $w6  = $W - 6;  $h6  = $H - 6
    $w7  = $W - 7;  $h7  = $H - 7
    $w8  = $W - 8;  $h8  = $H - 8
    $w11 = $W - 11; $h11 = $H - 11

    $bmp = New-Object System.Drawing.Bitmap($W, $H, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g   = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.Clear([System.Drawing.Color]::Transparent)

    $p0 = New-Object System.Drawing.Point(0, 0)
    $p1 = New-Object System.Drawing.Point(0, $H)
    $grad = New-Object System.Drawing.Drawing2D.LinearGradientBrush($p0, $p1, $TopCol, $BotCol)
    $g.FillRectangle($grad, 2, 2, $w4, $h4)
    $grad.Dispose()

    if ($PatternPath -and (Test-Path $PatternPath)) {
        $pat = [System.Drawing.Image]::FromFile($PatternPath)
        $ia  = New-Object System.Drawing.Imaging.ImageAttributes
        $cm  = New-Object System.Drawing.Imaging.ColorMatrix
        $cm.Matrix33 = 0.08
        $ia.SetColorMatrix($cm)
        $patRect = New-Object System.Drawing.Rectangle(3, 3, $w6, $h6)
        $g.DrawImage($pat, $patRect, 0, 0, $pat.Width, $pat.Height, [System.Drawing.GraphicsUnit]::Pixel, $ia)
        $ia.Dispose()
        $pat.Dispose()
    }

    $penDark  = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(245, 12, 10, 9), 2)
    $penOuter = New-Object System.Drawing.Pen($OuterBorder, 2)
    $penInner = New-Object System.Drawing.Pen($InnerBorder, 1)

    $g.DrawRectangle($penDark,  1, 1, $w3,  $h3)
    $g.DrawRectangle($penOuter, 3, 3, $w7,  $h7)
    $g.DrawRectangle($penInner, 5, 5, $w11, $h11)

    $rivetBrush = New-Object System.Drawing.SolidBrush($RivetCol)
    $g.FillRectangle($rivetBrush, 4,   4,   4, 4)
    $g.FillRectangle($rivetBrush, $w8, 4,   4, 4)
    $g.FillRectangle($rivetBrush, 4,   $h8, 4, 4)
    $g.FillRectangle($rivetBrush, $w8, $h8, 4, 4)

    $rivetBrush.Dispose(); $penDark.Dispose(); $penOuter.Dispose(); $penInner.Dispose(); $g.Dispose()
    $bmp.Save($dstPath, [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
    Write-Host "  [UI]   $DstRel (${W}x${H})" -ForegroundColor Green
}

function New-GoldMarqueeSprite([string]$DstRel) {
    $W = 64; $H = 64
    $w1 = $W - 1; $h1 = $H - 1
    $w3 = $W - 3; $h3 = $H - 3
    $w4 = $W - 4; $h4 = $H - 4
    $w5 = $W - 5; $h5 = $H - 5
    $w10 = $W - 10; $h10 = $H - 10

    $dstPath = Join-Path $AssetsDir $DstRel
    Ensure-Dir (Split-Path -Parent $dstPath)

    $bmp = New-Object System.Drawing.Bitmap($W, $H, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g   = [System.Drawing.Graphics]::FromImage($bmp)
    $g.Clear([System.Drawing.Color]::Transparent)

    $fillBr    = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(36, 242, 200, 88))
    $penShade  = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(195, 20, 16, 10), 1)
    $penGold   = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(242, 244, 204, 92), 2)
    $penBright = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(255, 255, 238, 166), 2)

    $g.FillRectangle($fillBr, 2, 2, $w4, $h4)
    $g.DrawRectangle($penShade, 0, 0, $w1, $h1)
    $g.DrawRectangle($penGold,  2, 2, $w5, $h5)

    # Crisp 8px bright-gold corner ticks
    $g.DrawLine($penBright, 2, 2, 9, 2);       $g.DrawLine($penBright, 2, 2, 2, 9)
    $g.DrawLine($penBright, $w10, 2, $w3, 2);  $g.DrawLine($penBright, $w3, 2, $w3, 9)
    $g.DrawLine($penBright, 2, $h3, 9, $h3);   $g.DrawLine($penBright, 2, $h10, 2, $h3)
    $g.DrawLine($penBright, $w10, $h3, $w3, $h3); $g.DrawLine($penBright, $w3, $h10, $w3, $h3)

    $fillBr.Dispose(); $penShade.Dispose(); $penGold.Dispose(); $penBright.Dispose(); $g.Dispose()
    $bmp.Save($dstPath, [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
    Write-Host "  [UI]   $DstRel (Gold-accent marquee 64x64)" -ForegroundColor Green
}

function Build-UnitCardPortrait {
    param(
        [string] $RawRenderRel,
        [string] $FallbackIconRel,
        [string] $DstRel,
        [System.Drawing.Color] $BgTop,
        [System.Drawing.Color] $BgBot,
        [System.Drawing.Color] $GlowCol
    )
    $W = 220; $H = 260
    $elW  = $W + 60; $elH = $H + 20
    $fgW  = $W + 24; $fgH = $H + 10
    $cxF  = [float]($W * 0.5)
    $cyF  = [float]($H * 0.44)
    $vigY = [int]($H * 0.62)
    $vigH = $H - $vigY

    $dstPath = Join-Path $AssetsDir $DstRel
    Ensure-Dir (Split-Path -Parent $dstPath)

    $bmp = New-Object System.Drawing.Bitmap($W, $H, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g   = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode     = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic

    $pTop = New-Object System.Drawing.Point(0, 0)
    $pBot = New-Object System.Drawing.Point(0, $H)
    $bgBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush($pTop, $pBot, $BgTop, $BgBot)
    $g.FillRectangle($bgBrush, 0, 0, $W, $H)
    $bgBrush.Dispose()

    $gp = New-Object System.Drawing.Drawing2D.GraphicsPath
    $gp.AddEllipse(-30, -10, $elW, $elH)
    $pgb = New-Object System.Drawing.Drawing2D.PathGradientBrush($gp)
    $pgb.CenterPoint    = New-Object System.Drawing.PointF($cxF, $cyF)
    $pgb.CenterColor    = $GlowCol
    $pgb.SurroundColors = @([System.Drawing.Color]::FromArgb(0, $GlowCol.R, $GlowCol.G, $GlowCol.B))
    $g.FillRectangle($pgb, 0, 0, $W, $H)
    $pgb.Dispose(); $gp.Dispose()

    $rawPath = Join-Path $AssetsDir $RawRenderRel
    if (Test-Path $rawPath) {
        $fg = [System.Drawing.Image]::FromFile($rawPath)
        $g.DrawImage($fg, -12, 4, $fgW, $fgH)
        $fg.Dispose()
    } else {
        $fb = Join-Path $AssetsDir $FallbackIconRel
        if (Test-Path $fb) {
            $fg = [System.Drawing.Image]::FromFile($fb)
            $g.DrawImage($fg, 46, 56, 128, 128)
            $fg.Dispose()
        }
    }

    $pVig0 = New-Object System.Drawing.Point(0, $vigY)
    $pVig1 = New-Object System.Drawing.Point(0, $H)
    $vigBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
        $pVig0, $pVig1,
        [System.Drawing.Color]::FromArgb(0, 10, 10, 12),
        [System.Drawing.Color]::FromArgb(215, 10, 10, 12)
    )
    $g.FillRectangle($vigBrush, 0, $vigY, $W, $vigH)
    $vigBrush.Dispose()

    $g.Dispose()
    $bmp.Save($dstPath, [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
    Write-Host "  [CARD] $DstRel" -ForegroundColor Cyan
}

Write-Host "=== Patch 03: White Icons/Cursors, 3D Studio Unit Portraits & 9-Slice UI ===" -ForegroundColor Yellow

# -----------------------------------------------------------------------------
# 1. White-on-Transparent Icons & 32x32 Outlined Contextual Cursors
# -----------------------------------------------------------------------------
Write-Host "`n[1/4] Exporting Transparent Icons & Cursors (arrow-cursor.png)..." -ForegroundColor Yellow
Export-WhiteIconPng @("walking-boot.png", "boots.png")                 "textures\icons\stance_run.png"          64 242 232 206 $false
Export-WhiteIconPng @("shield.png", "round-shield.png")                "textures\icons\stance_guard.png"        64 242 232 206 $false
Export-WhiteIconPng @("dodge.png", "acrobatic.png")                    "textures\icons\stance_skirmish.png"     64 242 232 206 $false
Export-WhiteIconPng @("archery-target.png", "bow-arrow.png")           "textures\icons\stance_fire_at_will.png" 64 242 232 206 $false
Export-WhiteIconPng @("hand.png", "cancel.png")                        "textures\icons\stance_halt.png"         64 242 232 206 $false
Export-WhiteIconPng @("pause-button.png")                              "textures\icons\hud_pause.png"           64 242 232 206 $false
Export-WhiteIconPng @("play-button.png")                               "textures\icons\hud_play.png"            64 242 232 206 $false
Export-WhiteIconPng @("castle.png", "elven-castle.png", "oppidum.png") "textures\icons\hud_settlement.png"      64 242 232 206 $false
Export-WhiteIconPng @("boar-ensign.png", "allied-star.png")            "textures\icons\hud_banner.png"          64 242 232 206 $false

Export-WhiteIconPng @("swordman.png", "crossed-swords.png")            "textures\icons\icon_swordsman.png"      64 255 255 255 $false
Export-WhiteIconPng @("spear-hook.png", "spears.png", "shield.png")    "textures\icons\icon_spearman.png"       64 255 255 255 $false
Export-WhiteIconPng @("bow-arrow.png", "archery-target.png")           "textures\icons\icon_archer.png"         64 255 255 255 $false
Export-WhiteIconPng @("cavalry.png", "cloaked-figure-on-horseback.png", "chess-knight.png") "textures\icons\icon_cavalry.png" 64 255 255 255 $false

Export-WhiteIconPng @("arrow-cursor.png", "click.png")                 "textures\cursors\cursor_pointer.png"    32 250 236 196 $true
Export-WhiteIconPng @("bullseye.png", "on-target.png")                 "textures\cursors\cursor_move.png"       32 126 248 152 $true
Export-WhiteIconPng @("crossed-swords.png", "duel.png")                "textures\cursors\cursor_attack.png"     32 252 104 94  $true
Export-WhiteIconPng @("archery-target.png", "target-arrows.png")       "textures\cursors\cursor_shoot.png"      32 252 214 96  $true

# -----------------------------------------------------------------------------
# 2. Render 3D Unit Busts in Blender & Composite Gradient-Glow Card Portraits
# -----------------------------------------------------------------------------
Write-Host "`n[2/4] Rendering 3D Studio Unit Portraits via Blender CLI..." -ForegroundColor Yellow
if (-not $SkipRender) {
    if (-not (Test-Path $Blender)) {
        Write-Host "  [WARN] Blender CLI not found at $Blender - using fallback icons" -ForegroundColor Yellow
    } else {
        & $Blender --background --python $PortPy -- $AssetsDir
        if ($LASTEXITCODE -ne 0) {
            throw "Blender portrait rendering failed with exit code $LASTEXITCODE"
        }
    }
}

Build-UnitCardPortrait "textures\portraits\raw_swordsman.png" "textures\icons\icon_swordsman.png" "textures\icons\portrait_swordsman.png" `
    ([System.Drawing.Color]::FromArgb(255, 34, 48, 72)) ([System.Drawing.Color]::FromArgb(255, 16, 22, 34)) ([System.Drawing.Color]::FromArgb(165, 108, 174, 245))
Build-UnitCardPortrait "textures\portraits\raw_spearman.png"  "textures\icons\icon_spearman.png"  "textures\icons\portrait_spearman.png" `
    ([System.Drawing.Color]::FromArgb(255, 38, 52, 62)) ([System.Drawing.Color]::FromArgb(255, 16, 24, 28)) ([System.Drawing.Color]::FromArgb(165, 118, 212, 188))
Build-UnitCardPortrait "textures\portraits\raw_archer.png"    "textures\icons\icon_archer.png"    "textures\icons\portrait_archer.png" `
    ([System.Drawing.Color]::FromArgb(255, 38, 56, 38)) ([System.Drawing.Color]::FromArgb(255, 16, 26, 18)) ([System.Drawing.Color]::FromArgb(165, 152, 220, 112))
Build-UnitCardPortrait "textures\portraits\raw_cavalry.png"   "textures\icons\icon_cavalry.png"   "textures\icons\portrait_cavalry.png" `
    ([System.Drawing.Color]::FromArgb(255, 68, 52, 28)) ([System.Drawing.Color]::FromArgb(255, 26, 18, 12)) ([System.Drawing.Color]::FromArgb(180, 245, 198, 92))

# -----------------------------------------------------------------------------
# 3. Calibrated 12px 9-Slice Medieval Iron & Gold UI Chrome + Gold Marquee
# -----------------------------------------------------------------------------
Write-Host "`n[3/4] Building Calibrated 9-Slice Medieval Sprite UI & Gold Marquee..." -ForegroundColor Yellow
$Pat = Join-Path $UnzipRoot "Gothic UI\PNG\background pattern_01.png"

New-MedievalNineSlice "textures\ui\panel.png" 128 128 `
    ([System.Drawing.Color]::FromArgb(236, 30, 28, 26)) ([System.Drawing.Color]::FromArgb(244, 18, 16, 15)) `
    ([System.Drawing.Color]::FromArgb(255, 148, 122, 76)) ([System.Drawing.Color]::FromArgb(210, 82, 68, 46)) `
    ([System.Drawing.Color]::FromArgb(255, 224, 186, 108)) $Pat

New-MedievalNineSlice "textures\ui\btn_normal.png" 128 48 `
    ([System.Drawing.Color]::FromArgb(245, 58, 50, 42)) ([System.Drawing.Color]::FromArgb(250, 34, 29, 24)) `
    ([System.Drawing.Color]::FromArgb(255, 164, 134, 82)) ([System.Drawing.Color]::FromArgb(200, 94, 78, 50)) `
    ([System.Drawing.Color]::FromArgb(255, 222, 186, 110)) $Pat

New-MedievalNineSlice "textures\ui\btn_hover.png" 128 48 `
    ([System.Drawing.Color]::FromArgb(250, 88, 72, 48)) ([System.Drawing.Color]::FromArgb(252, 52, 42, 28)) `
    ([System.Drawing.Color]::FromArgb(255, 242, 204, 112)) ([System.Drawing.Color]::FromArgb(235, 184, 142, 74)) `
    ([System.Drawing.Color]::FromArgb(255, 255, 234, 164)) $Pat

New-MedievalNineSlice "textures\ui\btn_pressed.png" 128 48 `
    ([System.Drawing.Color]::FromArgb(250, 32, 26, 20)) ([System.Drawing.Color]::FromArgb(252, 46, 38, 28)) `
    ([System.Drawing.Color]::FromArgb(255, 214, 174, 88)) ([System.Drawing.Color]::FromArgb(220, 128, 102, 58)) `
    ([System.Drawing.Color]::FromArgb(255, 232, 194, 106)) $Pat

New-MedievalNineSlice "textures\ui\btn_disabled.png" 128 48 `
    ([System.Drawing.Color]::FromArgb(185, 36, 35, 34)) ([System.Drawing.Color]::FromArgb(190, 24, 23, 22)) `
    ([System.Drawing.Color]::FromArgb(165, 86, 82, 76)) ([System.Drawing.Color]::FromArgb(120, 58, 56, 52)) `
    ([System.Drawing.Color]::FromArgb(165, 112, 106, 98)) $null

New-MedievalNineSlice "textures\ui\card_normal.png" 96 128 `
    ([System.Drawing.Color]::FromArgb(245, 28, 28, 32)) ([System.Drawing.Color]::FromArgb(250, 18, 18, 22)) `
    ([System.Drawing.Color]::FromArgb(255, 138, 126, 98)) ([System.Drawing.Color]::FromArgb(200, 74, 68, 56)) `
    ([System.Drawing.Color]::FromArgb(255, 198, 180, 136)) $null

New-MedievalNineSlice "textures\ui\card_hover.png" 96 128 `
    ([System.Drawing.Color]::FromArgb(250, 42, 40, 36)) ([System.Drawing.Color]::FromArgb(252, 24, 22, 20)) `
    ([System.Drawing.Color]::FromArgb(255, 236, 198, 102)) ([System.Drawing.Color]::FromArgb(220, 166, 134, 68)) `
    ([System.Drawing.Color]::FromArgb(255, 255, 232, 154)) $null

New-MedievalNineSlice "textures\ui\card_selected.png" 96 128 `
    ([System.Drawing.Color]::FromArgb(252, 54, 48, 32)) ([System.Drawing.Color]::FromArgb(255, 28, 24, 18)) `
    ([System.Drawing.Color]::FromArgb(255, 255, 218, 96)) ([System.Drawing.Color]::FromArgb(255, 218, 174, 72)) `
    ([System.Drawing.Color]::FromArgb(255, 255, 246, 186)) $null

New-GoldMarqueeSprite "textures\ui\marquee.png"

New-MedievalNineSlice "textures\ui\bar_bg.png" 64 20 `
    ([System.Drawing.Color]::FromArgb(235, 14, 14, 16)) ([System.Drawing.Color]::FromArgb(242, 22, 20, 18)) `
    ([System.Drawing.Color]::FromArgb(220, 118, 102, 72)) ([System.Drawing.Color]::FromArgb(160, 52, 46, 36)) `
    ([System.Drawing.Color]::FromArgb(220, 166, 142, 92)) $null

$barFillDst = Join-Path $AssetsDir "textures\ui\bar_fill.png"
$bfBmp = New-Object System.Drawing.Bitmap(64, 14, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$bfG   = [System.Drawing.Graphics]::FromImage($bfBmp)
$bfP0  = New-Object System.Drawing.Point(0, 0)
$bfP1  = New-Object System.Drawing.Point(0, 14)
$bfBr  = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
    $bfP0, $bfP1,
    [System.Drawing.Color]::FromArgb(255, 255, 255, 255),
    [System.Drawing.Color]::FromArgb(255, 178, 178, 178)
)
$bfG.FillRectangle($bfBr, 0, 0, 64, 14)
$bfBr.Dispose(); $bfG.Dispose()
$bfBmp.Save($barFillDst, [System.Drawing.Imaging.ImageFormat]::Png)
$bfBmp.Dispose()
Write-Host "  [UI]   textures\ui\bar_fill.png (64x14)" -ForegroundColor Green

# -----------------------------------------------------------------------------
# 4. Sync exact 12px 9-slice margins & gold marquee colors in shared/ui_skin.lua
# -----------------------------------------------------------------------------
Write-Host "`n[4/4] Syncing shared/ui_skin.lua margins & gold marquee..." -ForegroundColor Yellow
$skinPath = Join-Path $GameRoot "shared\ui_skin.lua"
if (Test-Path $skinPath) {
    $skinTxt = ([System.IO.File]::ReadAllText($skinPath) -replace "`r`n", "`n")
    $skinTxt = $skinTxt -replace "panel_slice\s*=\s*\{[^}]+\}",    "panel_slice       = { 12, 12, 12, 12 }"
    $skinTxt = $skinTxt -replace "btn_slice\s*=\s*\{[^}]+\}",      "btn_slice         = { 12, 12, 12, 12 }"
    $skinTxt = $skinTxt -replace "bar_slice\s*=\s*\{[^}]+\}",      "bar_slice         = { 6, 4, 6, 4 }"
    $skinTxt = $skinTxt -replace "bar_pad_x\s*=\s*\d+",            "bar_pad_x         = 2"
    $skinTxt = $skinTxt -replace "bar_pad_y\s*=\s*\d+",            "bar_pad_y         = 2"
    $skinTxt = $skinTxt -replace "card_slice\s*=\s*\{[^}]+\}",     "card_slice        = { 12, 12, 12, 12 }"
    $skinTxt = $skinTxt -replace "marquee_slice\s*=\s*\{[^}]+\}",  "marquee_slice     = { 12, 12, 12, 12 }"
    $skinTxt = $skinTxt -replace "marquee_tint\s*=\s*\{[^}]+\}",   "marquee_tint      = { 255, 255, 255, 255 }"
    $skinTxt = $skinTxt -replace "marquee_fill\s*=\s*\{[^}]+\}",   "marquee_fill      = { 240, 198, 86, 36 }"
    $skinTxt = $skinTxt -replace "marquee_border\s*=\s*\{[^}]+\}", "marquee_border    = { 248, 212, 96, 240 }"
    [System.IO.File]::WriteAllText($skinPath, $skinTxt, $Utf8NoBom)
    Write-Host "  [PATCH] shared/ui_skin.lua" -ForegroundColor Cyan
}

Write-Host "`nPatch 03 complete! Launch ski.exe games\ski_total_war to preview cursors, 3D unit cards & UI chrome." -ForegroundColor Green