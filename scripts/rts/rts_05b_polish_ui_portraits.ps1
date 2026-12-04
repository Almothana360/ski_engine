#Requires -Version 5.1
<#
.SYNOPSIS
  Visual & Feel Overhaul - Fixes inverted icons/cursors, renders 3D unit portraits with radial glow,
  builds pixel-accurate 9-slice medieval UI chrome, lowers terrain to semi-flat, and buckets soldier anims.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RepoRoot  = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$ArtSrc    = Join-Path $RepoRoot "art_source"
$RtsSrc    = Join-Path $RepoRoot "art_source_rts"
$UnzipRoot = Join-Path $RtsSrc "unzip"
$GameRoot  = Join-Path $RepoRoot "games\ski_total_war"
$AssetsDir = Join-Path $GameRoot "assets"
$Blender   = "C:\Users\ALMOTHANA\Desktop\blender-5.3.0-windows-x64\blender.exe"
$PortPy    = Join-Path $PSScriptRoot "rts_render_portraits.py"
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

Add-Type -AssemblyName System.Drawing

function Ensure-Dir([string]$path) {
    if (-not (Test-Path $path)) { New-Item -ItemType Directory -Path $path -Force | Out-Null }
}

function Write-GameFile([string]$RelPath, [string]$Content) {
    $full = Join-Path $GameRoot $RelPath
    Ensure-Dir (Split-Path -Parent $full)
    [System.IO.File]::WriteAllText($full, (($Content -replace "`r`n", "`n").TrimStart("`n")), $Utf8NoBom)
    Write-Host "  [WRITE] games/ski_total_war/$RelPath" -ForegroundColor Cyan
}

# -----------------------------------------------------------------------------
# 1. Fixed Polarity-Aware Game-Icon Converter (handles 000000/ffffff properly!)
# -----------------------------------------------------------------------------
$IconIndex = @{}
$GameIconsRoot = Join-Path $ArtSrc "game_icons"
if (Test-Path $GameIconsRoot) {
    Get-ChildItem -Path $GameIconsRoot -Recurse -Filter "*.png" -File | ForEach-Object {
        if (-not $_.Name.StartsWith("._")) {
            $key = $_.Name.ToLowerInvariant()
            if (-not $IconIndex.ContainsKey($key)) { $IconIndex[$key] = $_.FullName }
        }
    }
}

function Export-CleanIconPng {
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
        Write-Host "  [WARN] Missing icon for $DstRel" -ForegroundColor Yellow
        return
    }

    $dstPath = Join-Path $AssetsDir $DstRel
    Ensure-Dir (Split-Path -Parent $dstPath)

    $srcBmp = [System.Drawing.Bitmap]::FromFile($srcPath)
    $bmp = New-Object System.Drawing.Bitmap($TargetSize, $TargetSize, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $gfx = [System.Drawing.Graphics]::FromImage($bmp)
    $gfx.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $gfx.SmoothingMode     = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
    $gfx.Clear([System.Drawing.Color]::Transparent)
    $pad = if ($DarkOutline) { 2 } else { 0 }
    $gfx.DrawImage($srcBmp, $pad, $pad, $TargetSize - $pad * 2, $TargetSize - $pad * 2)
    $gfx.Dispose()
    $srcBmp.Dispose()

    # Detect background polarity from corner pixel
    $corner = $bmp.GetPixel($pad, $pad)
    $cornerLum = [Math]::Max($corner.R, [Math]::Max($corner.G, $corner.B))
    $bgIsWhite = ($corner.A -gt 128 -and $cornerLum -gt 128)
    $alreadyTransparent = ($corner.A -le 128)

    $rect = New-Object System.Drawing.Rectangle(0, 0, $TargetSize, $TargetSize)
    $data = $bmp.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadWrite, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $byteCount = [Math]::Abs($data.Stride) * $TargetSize
    $buf = New-Object byte[] $byteCount
    [System.Runtime.InteropServices.Marshal]::Copy($data.Scan0, $buf, 0, $byteCount)

    $alphaGrid = New-Object byte[] ($TargetSize * $TargetSize)
    for ($y = 0; $y -lt $TargetSize; $y++) {
        for ($x = 0; $x -lt $TargetSize; $x++) {
            $idx = $y * $data.Stride + $x * 4
            $b = [int]$buf[$idx]
            $g = [int]$buf[$idx + 1]
            $r = [int]$buf[$idx + 2]
            $a = [int]$buf[$idx + 3]

            if ($alreadyTransparent) {
                $newA = $a
            } else {
                $lum = [Math]::Max($r, [Math]::Max($g, $b))
                $newA = if ($bgIsWhite) { 255 - $lum } else { $lum }
                $newA = [int](($newA * $a) / 255)
            }
            if ($newA -lt 14) { $newA = 0 }
            $alphaGrid[$y * $TargetSize + $x] = [byte]$newA

            $buf[$idx]     = [byte]$TintB
            $buf[$idx + 1] = [byte]$TintG
            $buf[$idx + 2] = [byte]$TintR
            $buf[$idx + 3] = [byte]$newA
        }
    }

    # Optional crisp 1px dark outline so cursors pop over bright meadow & dark trees
    if ($DarkOutline) {
        for ($y = 1; $y -lt ($TargetSize - 1); $y++) {
            for ($x = 1; $x -lt ($TargetSize - 1); $x++) {
                $curA = [int]$alphaGrid[$y * $TargetSize + $x]
                if ($curA -lt 80) {
                    $maxNbr = 0
                    for ($oy = -1; $oy -le 1; $oy++) {
                        for ($ox = -1; $ox -le 1; $ox++) {
                            $na = [int]$alphaGrid[($y + $oy) * $TargetSize + ($x + $ox)]
                            if ($na -gt $maxNbr) { $maxNbr = $na }
                        }
                    }
                    if ($maxNbr -gt 90) {
                        $idx = $y * $data.Stride + $x * 4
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
    Write-Host "  [ICON] $DstRel (inverted_bg=$bgIsWhite)" -ForegroundColor Green
}

# -----------------------------------------------------------------------------
# 2. Resolution-Normalized 9-Slice Medieval Iron & Antique-Gold Sprite Chrome
# -----------------------------------------------------------------------------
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
        [bool]   $FillCenter = $true,
        [string] $PatternPath = $null
    )
    $dstPath = Join-Path $AssetsDir $DstRel
    Ensure-Dir (Split-Path -Parent $dstPath)

    $bmp = New-Object System.Drawing.Bitmap($W, $H, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g   = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.Clear([System.Drawing.Color]::Transparent)

    $fullRect = New-Object System.Drawing.Rectangle(0, 0, $W, $H)
    if ($FillCenter) {
        $grad = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
            (New-Object System.Drawing.Point(0, 0)),
            (New-Object System.Drawing.Point(0, $H)),
            $TopCol, $BotCol
        )
        $g.FillRectangle($grad, 2, 2, $W - 4, $H - 4)
        $grad.Dispose()

        # Blend subtle gothic stone/parchment pattern if present
        if ($PatternPath -and (Test-Path $PatternPath)) {
            $pat = [System.Drawing.Image]::FromFile($PatternPath)
            $ia  = New-Object System.Drawing.Imaging.ImageAttributes
            $cm  = New-Object System.Drawing.Imaging.ColorMatrix
            $cm.Matrix33 = 0.09
            $ia.SetColorMatrix($cm)
            $g.DrawImage($pat, (New-Object System.Drawing.Rectangle(3, 3, $W - 6, $H - 6)), 0, 0, $pat.Width, $pat.Height, [System.Drawing.GraphicsUnit]::Pixel, $ia)
            $ia.Dispose()
            $pat.Dispose()
        }
    }

    # Crisp double metallic bevel border (exact 12px 9-slice margin)
    $penDark  = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(245, 12, 10, 9), 2)
    $penOuter = New-Object System.Drawing.Pen($OuterBorder, 2)
    $penInner = New-Object System.Drawing.Pen($InnerBorder, 1)

    $g.DrawRectangle($penDark,  1, 1, $W - 3, $H - 3)
    $g.DrawRectangle($penOuter, 3, 3, $W - 7, $H - 7)
    $g.DrawRectangle($penInner, 5, 5, $W - 11, $H - 11)

    # Corner brass/iron corner studs inside the 12px corner slice
    $rivetBrush = New-Object System.Drawing.SolidBrush($RivetCol)
    foreach ($pt in @(@(4,4), @(($W-8),4), @(4,($H-8)), @(($W-8),($H-8)))) {
        $g.FillRectangle($rivetBrush, $pt[0], $pt[1], 4, 4)
    }

    $rivetBrush.Dispose(); $penDark.Dispose(); $penOuter.Dispose(); $penInner.Dispose(); $g.Dispose()
    $bmp.Save($dstPath, [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
    Write-Host "  [UI]   $DstRel (${W}x${H})" -ForegroundColor Green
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
    $dstPath = Join-Path $AssetsDir $DstRel
    Ensure-Dir (Split-Path -Parent $dstPath)

    $bmp = New-Object System.Drawing.Bitmap($W, $H, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g   = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode     = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic

    # 1. Moody medieval vertical gradient backdrop
    $bgBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
        (New-Object System.Drawing.Point(0, 0)),
        (New-Object System.Drawing.Point(0, $H)),
        $BgTop, $BgBot
    )
    $g.FillRectangle($bgBrush, 0, 0, $W, $H)
    $bgBrush.Dispose()

    # 2. Radial golden/heraldic backlight halo behind the soldier
    $gp = New-Object System.Drawing.Drawing2D.GraphicsPath
    $gp.AddEllipse(-30, -10, $W + 60, $H + 20)
    $pgb = New-Object System.Drawing.Drawing2D.PathGradientBrush($gp)
    $pgb.CenterPoint = New-Object System.Drawing.PointF(($W * 0.5), ($H * 0.44))
    $pgb.CenterColor = $GlowCol
    $pgb.SurroundColors = @([System.Drawing.Color]::FromArgb(0, $GlowCol.R, $GlowCol.G, $GlowCol.B))
    $g.FillRectangle($pgb, 0, 0, $W, $H)
    $pgb.Dispose(); $gp.Dispose()

    # 3. Overlay 3D Blender studio render (or clean icon fallback)
    $rawPath = Join-Path $AssetsDir $RawRenderRel
    if (Test-Path $rawPath) {
        $fg = [System.Drawing.Image]::FromFile($rawPath)
        $g.DrawImage($fg, -12, 4, $W + 24, $H + 10)
        $fg.Dispose()
    } else {
        $fb = Join-Path $AssetsDir $FallbackIconRel
        if (Test-Path $fb) {
            $fg = [System.Drawing.Image]::FromFile($fb)
            $g.DrawImage($fg, 46, 56, 128, 128)
            $fg.Dispose()
        }
    }

    # 4. Subtle bottom vignette so white headcount numbers always pop cleanly
    $vigBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
        (New-Object System.Drawing.Point(0, [int]($H * 0.62))),
        (New-Object System.Drawing.Point(0, $H)),
        [System.Drawing.Color]::FromArgb(0, 10, 10, 12),
        [System.Drawing.Color]::FromArgb(215, 10, 10, 12)
    )
    $g.FillRectangle($vigBrush, 0, [int]($H * 0.62), $W, [int]($H * 0.38))
    $vigBrush.Dispose()

    $g.Dispose()
    $bmp.Save($dstPath, [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
    Write-Host "  [CARD] $DstRel" -ForegroundColor Cyan
}

Write-Host "=== Phase 2C/3A Polish: Portraits, Cursors, UI Chrome & Semi-Flat Terrain ===" -ForegroundColor Yellow

# A. Fix all icons & cursors (auto-invert white-bg icons + dark outline on cursors)
Write-Host "`n[1/4] Regenerating Transparent Icons & Outlined Cursors..." -ForegroundColor Yellow
Export-CleanIconPng @("walking-boot.png", "boots.png", "running-ninja.png")       "textures\icons\stance_run.png"          64 242 232 206 $false
Export-CleanIconPng @("shield.png", "round-shield.png", "defensive-wall.png")     "textures\icons\stance_guard.png"        64 242 232 206 $false
Export-CleanIconPng @("dodge.png", "acrobatic.png", "arrow-flights.png")          "textures\icons\stance_skirmish.png"     64 242 232 206 $false
Export-CleanIconPng @("archery-target.png", "arrow-cluster.png", "arrowhead.png") "textures\icons\stance_fire_at_will.png" 64 242 232 206 $false
Export-CleanIconPng @("hand.png", "cancel.png")                                   "textures\icons\stance_halt.png"         64 242 232 206 $false
Export-CleanIconPng @("pause-button.png")                                         "textures\icons\hud_pause.png"           64 242 232 206 $false
Export-CleanIconPng @("play-button.png")                                          "textures\icons\hud_play.png"            64 242 232 206 $false
Export-CleanIconPng @("castle.png", "elven-castle.png", "oppidum.png")            "textures\icons\hud_settlement.png"      64 242 232 206 $false
Export-CleanIconPng @("boar-ensign.png", "allied-star.png", "brutal-helm.png")    "textures\icons\hud_banner.png"          64 242 232 206 $false

Export-CleanIconPng @("swordman.png", "broadsword.png", "ancient-sword.png")      "textures\icons\icon_swordsman.png"      64 255 255 255 $false
Export-CleanIconPng @("spear-hook.png", "pikeman.png", "halberd.png", "round-shield.png") "textures\icons\icon_spearman.png" 64 255 255 255 $false
Export-CleanIconPng @("bowman.png", "bow-arrow.png", "crossbow.png")              "textures\icons\icon_archer.png"         64 255 255 255 $false
Export-CleanIconPng @("cavalry.png", "cloaked-figure-on-horseback.png", "chess-knight.png") "textures\icons\icon_cavalry.png" 64 255 255 255 $false

Export-CleanIconPng @("click.png", "arrowhead.png")                               "textures\cursors\cursor_pointer.png"    32 248 232 188 $true
Export-CleanIconPng @("bullseye.png", "archery-target.png")                       "textures\cursors\cursor_move.png"       32 122 246 150 $true
Export-CleanIconPng @("crossed-swords.png", "duel.png", "ancient-sword.png")      "textures\cursors\cursor_attack.png"     32 252 102 92  $true
Export-CleanIconPng @("arrow-flights.png", "crossbow.png")                        "textures\cursors\cursor_shoot.png"      32 252 214 96  $true

# B. Render 3D Studio Unit Portraits via Blender CLI & composite gradient-glow cards
Write-Host "`n[2/4] Rendering 3D Studio Unit Portraits via Blender CLI..." -ForegroundColor Yellow
if ((Test-Path $Blender) -and (Test-Path $PortPy)) {
    & $Blender --background --python $PortPy -- $AssetsDir
}

Build-UnitCardPortrait "textures\portraits\raw_swordsman.png" "textures\icons\icon_swordsman.png" "textures\icons\portrait_swordsman.png" `
    ([System.Drawing.Color]::FromArgb(255, 34, 48, 72)) ([System.Drawing.Color]::FromArgb(255, 16, 22, 34)) ([System.Drawing.Color]::FromArgb(165, 108, 174, 245))
Build-UnitCardPortrait "textures\portraits\raw_spearman.png"  "textures\icons\icon_spearman.png"  "textures\icons\portrait_spearman.png" `
    ([System.Drawing.Color]::FromArgb(255, 38, 52, 62)) ([System.Drawing.Color]::FromArgb(255, 16, 24, 28)) ([System.Drawing.Color]::FromArgb(165, 118, 212, 188))
Build-UnitCardPortrait "textures\portraits\raw_archer.png"    "textures\icons\icon_archer.png"    "textures\icons\portrait_archer.png" `
    ([System.Drawing.Color]::FromArgb(255, 38, 56, 38)) ([System.Drawing.Color]::FromArgb(255, 16, 26, 18)) ([System.Drawing.Color]::FromArgb(165, 152, 220, 112))
Build-UnitCardPortrait "textures\portraits\raw_cavalry.png"   "textures\icons\icon_cavalry.png"   "textures\icons\portrait_cavalry.png" `
    ([System.Drawing.Color]::FromArgb(255, 68, 52, 28)) ([System.Drawing.Color]::FromArgb(255, 26, 18, 12)) ([System.Drawing.Color]::FromArgb(180, 245, 198, 92))

# C. Build crisp 9-slice medieval iron & antique-gold UI chrome (exact 12px slice borders)
Write-Host "`n[3/4] Building Calibrated 9-Slice Medieval Sprite UI Chrome..." -ForegroundColor Yellow
$Pat = Join-Path $UnzipRoot "Gothic UI\PNG\background pattern_01.png"

New-MedievalNineSlice "textures\ui\panel.png" 128 128 `
    ([System.Drawing.Color]::FromArgb(236, 30, 28, 26)) ([System.Drawing.Color]::FromArgb(244, 18, 16, 15)) `
    ([System.Drawing.Color]::FromArgb(255, 148, 122, 76)) ([System.Drawing.Color]::FromArgb(210, 82, 68, 46)) `
    ([System.Drawing.Color]::FromArgb(255, 224, 186, 108)) $true $Pat

New-MedievalNineSlice "textures\ui\btn_normal.png" 128 48 `
    ([System.Drawing.Color]::FromArgb(245, 58, 50, 42)) ([System.Drawing.Color]::FromArgb(250, 34, 29, 24)) `
    ([System.Drawing.Color]::FromArgb(255, 164, 134, 82)) ([System.Drawing.Color]::FromArgb(200, 94, 78, 50)) `
    ([System.Drawing.Color]::FromArgb(255, 222, 186, 110)) $true $Pat

New-MedievalNineSlice "textures\ui\btn_hover.png" 128 48 `
    ([System.Drawing.Color]::FromArgb(250, 88, 72, 48)) ([System.Drawing.Color]::FromArgb(252, 52, 42, 28)) `
    ([System.Drawing.Color]::FromArgb(255, 242, 204, 112)) ([System.Drawing.Color]::FromArgb(235, 184, 142, 74)) `
    ([System.Drawing.Color]::FromArgb(255, 255, 234, 164)) $true $Pat

New-MedievalNineSlice "textures\ui\btn_pressed.png" 128 48 `
    ([System.Drawing.Color]::FromArgb(250, 32, 26, 20)) ([System.Drawing.Color]::FromArgb(252, 46, 38, 28)) `
    ([System.Drawing.Color]::FromArgb(255, 214, 174, 88)) ([System.Drawing.Color]::FromArgb(220, 128, 102, 58)) `
    ([System.Drawing.Color]::FromArgb(255, 232, 194, 106)) $true $Pat

New-MedievalNineSlice "textures\ui\btn_disabled.png" 128 48 `
    ([System.Drawing.Color]::FromArgb(185, 36, 35, 34)) ([System.Drawing.Color]::FromArgb(190, 24, 23, 22)) `
    ([System.Drawing.Color]::FromArgb(165, 86, 82, 76)) ([System.Drawing.Color]::FromArgb(120, 58, 56, 52)) `
    ([System.Drawing.Color]::FromArgb(165, 112, 106, 98)) $true $null

New-MedievalNineSlice "textures\ui\card_normal.png" 96 128 `
    ([System.Drawing.Color]::FromArgb(245, 28, 28, 32)) ([System.Drawing.Color]::FromArgb(250, 18, 18, 22)) `
    ([System.Drawing.Color]::FromArgb(255, 138, 126, 98)) ([System.Drawing.Color]::FromArgb(200, 74, 68, 56)) `
    ([System.Drawing.Color]::FromArgb(255, 198, 180, 136)) $true $null

New-MedievalNineSlice "textures\ui\card_hover.png" 96 128 `
    ([System.Drawing.Color]::FromArgb(250, 42, 40, 36)) ([System.Drawing.Color]::FromArgb(252, 24, 22, 20)) `
    ([System.Drawing.Color]::FromArgb(255, 236, 198, 102)) ([System.Drawing.Color]::FromArgb(220, 166, 134, 68)) `
    ([System.Drawing.Color]::FromArgb(255, 255, 232, 154)) $true $null

New-MedievalNineSlice "textures\ui\card_selected.png" 96 128 `
    ([System.Drawing.Color]::FromArgb(252, 54, 48, 32)) ([System.Drawing.Color]::FromArgb(255, 28, 24, 18)) `
    ([System.Drawing.Color]::FromArgb(255, 255, 218, 96)) ([System.Drawing.Color]::FromArgb(255, 218, 174, 72)) `
    ([System.Drawing.Color]::FromArgb(255, 255, 246, 186)) $true $null

New-MedievalNineSlice "textures\ui\marquee.png" 64 64 `
    ([System.Drawing.Color]::FromArgb(44, 98, 236, 142)) ([System.Drawing.Color]::FromArgb(44, 98, 236, 142)) `
    ([System.Drawing.Color]::FromArgb(238, 138, 252, 168)) ([System.Drawing.Color]::FromArgb(140, 92, 218, 128)) `
    ([System.Drawing.Color]::FromArgb(255, 210, 255, 222)) $true $null

New-MedievalNineSlice "textures\ui\bar_bg.png" 64 20 `
    ([System.Drawing.Color]::FromArgb(235, 14, 14, 16)) ([System.Drawing.Color]::FromArgb(242, 22, 20, 18)) `
    ([System.Drawing.Color]::FromArgb(220, 118, 102, 72)) ([System.Drawing.Color]::FromArgb(160, 52, 46, 36)) `
    ([System.Drawing.Color]::FromArgb(220, 166, 142, 92)) $true $null

# Clean white bevel gradient fill bar (tinted dynamically by hp_color / morale_color)
$barFillDst = Join-Path $AssetsDir "textures\ui\bar_fill.png"
$bfBmp = New-Object System.Drawing.Bitmap(64, 14, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$bfG   = [System.Drawing.Graphics]::FromImage($bfBmp)
$bfBr  = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
    (New-Object System.Drawing.Point(0, 0)),
    (New-Object System.Drawing.Point(0, 14)),
    [System.Drawing.Color]::FromArgb(255, 255, 255, 255),
    [System.Drawing.Color]::FromArgb(255, 178, 178, 178)
)
$bfG.FillRectangle($bfBr, 0, 0, 64, 14)
$bfBr.Dispose(); $bfG.Dispose()
$bfBmp.Save($barFillDst, [System.Drawing.Imaging.ImageFormat]::Png)
$bfBmp.Dispose()
Write-Host "  [UI]   textures\ui\bar_fill.png (64x14)" -ForegroundColor Green

# D. Update Lua files: 12px 9-slice margins, semi-flat terrain (max_y=2.0), 4-bucket anims, outline cull & clean Hub
Write-Host "`n[4/4] Updating Lua UI Skin, Semi-Flat Terrain & 4-Bucket Animation Batching..." -ForegroundColor Yellow

# Update shared/ui_skin.lua with exact 12px 9-slice borders
$skinPath = Join-Path $GameRoot "shared\ui_skin.lua"
$skinTxt  = ([System.IO.File]::ReadAllText($skinPath) -replace "`r`n", "`n")
$skinTxt  = $skinTxt -replace "panel_slice\s*=\s*\{[^}]+\}",   "panel_slice       = { 12, 12, 12, 12 }"
$skinTxt  = $skinTxt -replace "btn_slice\s*=\s*\{[^}]+\}",     "btn_slice         = { 12, 12, 12, 12 }"
$skinTxt  = $skinTxt -replace "bar_slice\s*=\s*\{[^}]+\}",     "bar_slice         = { 6, 4, 6, 4 }"
$skinTxt  = $skinTxt -replace "bar_pad_x\s*=\s*4",             "bar_pad_x         = 2"
$skinTxt  = $skinTxt -replace "bar_pad_y\s*=\s*3",             "bar_pad_y         = 2"
$skinTxt  = $skinTxt -replace "card_slice\s*=\s*\{[^}]+\}",    "card_slice        = { 12, 12, 12, 12 }"
$skinTxt  = $skinTxt -replace "marquee_slice\s*=\s*\{[^}]+\}", "marquee_slice     = { 10, 10, 10, 10 }"
$skinTxt  = $skinTxt -replace "marquee_tint\s*=\s*\{[^}]+\}",  "marquee_tint      = { 255, 255, 255, 255 }"
[System.IO.File]::WriteAllText($skinPath, $skinTxt, $Utf8NoBom)
Write-Host "  [PATCH] shared/ui_skin.lua (12px 9-slice margins)" -ForegroundColor Cyan

# Update shared/tuning.lua: semi-flat terrain (max_y = 2.0)
$tuningPath = Join-Path $GameRoot "shared\tuning.lua"
$tuningTxt  = ([System.IO.File]::ReadAllText($tuningPath) -replace "`r`n", "`n")
$tuningTxt  = $tuningTxt -replace "max_y\s*=\s*6\.5,", "max_y           = 2.0,"
[System.IO.File]::WriteAllText($tuningPath, $tuningTxt, $Utf8NoBom)
Write-Host "  [PATCH] shared/tuning.lua (semi-flat terrain max_y = 2.0)" -ForegroundColor Cyan

# Update shared/battlefield.lua: enable outline distance cull (26m)
$bfPath = Join-Path $GameRoot "shared\battlefield.lua"
$bfTxt  = ([System.IO.File]::ReadAllText($bfPath) -replace "`r`n", "`n")
if (-not $bfTxt.Contains("set_outline_max_dist")) {
    $bfTxt = $bfTxt.Replace(
        "engine.env.clear_point_lights()",
        "engine.env.clear_point_lights()`n    if engine.entity.set_outline_max_dist then engine.entity.set_outline_max_dist(26.0) end"
    )
    [System.IO.File]::WriteAllText($bfPath, $bfTxt, $Utf8NoBom)
    Write-Host "  [PATCH] shared/battlefield.lua (outline_max_dist = 26m)" -ForegroundColor Cyan
}

# Update shared/regiment.lua: 4 shared animation phase buckets per archetype (20x faster skinning!)
$regPath = Join-Path $GameRoot "shared\regiment.lua"
$regTxt  = ([System.IO.File]::ReadAllText($regPath) -replace "`r`n", "`n")
$oldAnim = @'
        -- Desynchronized idle phase & slight speed variance per soldier
        local start_frame = ((i * 7.31) % math.max(1, max_idle_frames - 1))
        local anim_fps    = (clip_info and clip_info.fps or 30.0) * (0.90 + (i % 5) * 0.045)
'@ -replace "`r`n", "`n"
$newAnim = @'
        -- 4 staggered phase buckets per archetype: looks organic while sharing GPU skin poses!
        local bucket      = (i % 4)
        local start_frame = math.floor((bucket * 0.25) * math.max(1, max_idle_frames - 1))
        local anim_fps    = (clip_info and clip_info.fps or 30.0)
'@ -replace "`r`n", "`n"
if ($regTxt.Contains($oldAnim)) {
    $regTxt = $regTxt.Replace($oldAnim, $newAnim)
    [System.IO.File]::WriteAllText($regPath, $regTxt, $Utf8NoBom)
    Write-Host "  [PATCH] shared/regiment.lua (4-bucket pose sharing)" -ForegroundColor Cyan
}

# Polish scenes/hub.lua (cleaner Total War-style dark iron & gold layout)
Write-GameFile -RelPath "scenes/hub.lua" -Content @'
-- Ski Total War - Main Hub & Test-Scene Ladder (100% Sprite UI)
local tuning  = require("shared.tuning")
local ui_skin = require("shared.ui_skin")
local sfx     = require("shared.sfx")

local scene = {}

local LADDER = {
    { id = "t01_battlefield_cam", title = "T01  Battlefield & RTS Camera",     ready = true,  desc = "Semi-flat hills, swaying banners, RTS zoom & pitch" },
    { id = "t02_mouse_selection", title = "T02  Mouse Selection & Groups",     ready = true,  desc = "Marquee drag, Shift/Ctrl/2xClick, 1-6, unit cards" },
    { id = "t03_formations_drag", title = "T03  RMB Formations & March",       ready = false, desc = "RMB drag width/facing ghosting & marching" },
    { id = "t04_hud_unit_cards",  title = "T04  Battle HUD & Minimap",         ready = false, desc = "Minimap, balance bar, speed controls & stances" },
    { id = "t05_melee_cavalry",   title = "T05  Melee Clash & Cavalry Charge", ready = false, desc = "Front-rank pairing, spear brace, flank shock" },
    { id = "t06_archers_volleys", title = "T06  Archers & Parabolic Volleys",  ready = false, desc = "Firing arcs, arrow trails & stuck arrows" },
    { id = "t07_morale_audio_ai", title = "T07  Morale, Audio & Skirmish AI",  ready = false, desc = "Routing, diegetic SFX & tactical AI opponent" },
    { id = "t08_campaign_map",    title = "T08  3D Campaign Map & Army Prep",  ready = false, desc = "Turn map, settlement flags, recruit/disband/merge" },
}

function scene:on_enter()
    engine.time.set_scale(1.0)
    engine.tactical.clear()
    ui_skin.apply()
    sfx.stop_battlefield_wind()

    -- Semi-flat sunlit valley backdrop
    engine.terrain.create_hills(48, 120.0, 2.2, 120.0, 0.0, tuning.colors.terrain_tint, false)
    engine.env.apply_preset("day")
    engine.env.set_sun_angles(44.0, 34.0)
    engine.env.set_fog(true, 42.0, 0.014)
    engine.env.set_style("clean_cel")

    engine.camera.set_mode("orbital")
    engine.camera.set_target(0.0, 1.5, 0.0)
    engine.camera.set_orbital({ yaw_deg = 25.0, pitch_deg = 22.0, distance = 36.0, auto_speed = 5.0 })
end

function scene:on_update(dt)
    if engine.input.is_pressed("esc") then
        engine.scene.quit()
    end
end

function scene:on_draw_ui()
    local vw, vh = engine.ui.virtual_size()
    engine.ui.dim_backdrop(0.42)

    local panel_w, panel_h = 820, 600
    local box = engine.ui.anchor_rect("center", 0, 0, panel_w, panel_h)
    engine.ui.panel(box)

    -- Header bar
    local hdr = { x = box.x + 20, y = box.y + 18, w = panel_w - 40, h = 76 }
    engine.ui.panel(hdr, { tint = { 215, 198, 165, 255 } })

    local icon = ui_skin.get_icon("hud_banner")
    if icon then
        engine.ui.image(icon, { x = hdr.x + 20, y = hdr.y + 16, w = 44, h = 44 }, tuning.colors.gold)
        engine.ui.image(icon, { x = hdr.x + hdr.w - 64, y = hdr.y + 16, w = 44, h = 44 }, tuning.colors.gold)
    end
    engine.ui.label("SKI TOTAL WAR", vw * 0.5, hdr.y + 12, 34, tuning.colors.gold, "center", ui_skin.fonts.title)
    engine.ui.label("TACTICAL ENGINE & TEST-SCENE LADDER",
                    vw * 0.5, hdr.y + 50, 13, tuning.colors.parchment, "center", ui_skin.fonts.header)

    -- 2-column grid of test-scene entries
    local col_w = 374
    local row_h = 92
    local gap_x = 24
    local gap_y = 14
    local start_x = box.x + (panel_w - (col_w * 2 + gap_x)) * 0.5
    local start_y = hdr.y + hdr.h + 18

    for idx, item in ipairs(LADDER) do
        local col = (idx - 1) % 2
        local row = math.floor((idx - 1) / 2)
        local rx = start_x + col * (col_w + gap_x)
        local ry = start_y + row * (row_h + gap_y)

        local slot_rect = { x = rx, y = ry, w = col_w, h = row_h }
        engine.ui.panel(slot_rect, { tint = item.ready and { 255, 255, 255, 235 } or { 170, 165, 160, 165 } })

        local btn_rect = { x = rx + 12, y = ry + 12, w = col_w - 24, h = 42 }
        local label = item.ready and item.title or (item.title .. "  [WIP]")
        if engine.ui.button(btn_rect, label, { enabled = item.ready, font = ui_skin.fonts.header }) then
            sfx.play_horn(0.45)
            engine.scene.load(item.id)
        end
        engine.ui.label(item.desc, rx + 16, ry + 62, 13,
                        item.ready and tuning.colors.parchment or { 148, 144, 138, 200 },
                        "left", ui_skin.fonts.body)
    end

    local quit_rect = { x = vw * 0.5 - 120, y = box.y + panel_h - 56, w = 240, h = 38 }
    if engine.ui.button(quit_rect, "QUIT TO DESKTOP", { font = ui_skin.fonts.header }) then
        sfx.play_ui("ui_click")
        engine.scene.quit()
    end
end

return scene
'@

Write-Host "`nPolish complete!" -ForegroundColor Green