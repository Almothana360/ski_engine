#Requires -Version 5.1
<#
.SYNOPSIS
  Phase 2A - Scans art_source/ and art_source_rts/ and writes rts_asset_inventory.txt.
.DESCRIPTION
  Read-only inventory script. Verifies Blender CLI, flags unextracted .zip files,
  and lists exact relative paths for 3D models, textures/UI, audio, and fonts.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$OutFile  = Join-Path $RepoRoot "rts_asset_inventory.txt"
$Blender  = "C:\Users\ALMOTHANA\Desktop\blender-5.3.0-windows-x64\blender.exe"

$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$sb = New-Object System.Text.StringBuilder

function Add-Line([string]$text = "") {
    [void]$sb.AppendLine($text)
}

Add-Line "================================================================================"
Add-Line "SKI TOTAL WAR - ASSET INVENTORY REPORT"
Add-Line "Generated: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
Add-Line "RepoRoot:  $RepoRoot"
Add-Line "================================================================================"
Add-Line ""

# 1. Blender CLI check
if (Test-Path $Blender) {
    $bVer = (& $Blender --version 2>&1 | Select-Object -First 1)
    Add-Line "[OK] Blender CLI: $Blender ($bVer)"
} else {
    Add-Line "[WARN] Blender CLI not found at: $Blender"
}
Add-Line ""

# 2. Helper to scan a source root
$ModelExts = @(".glb", ".gltf", ".fbx", ".obj", ".dae", ".blend")
$ImageExts = @(".png", ".jpg", ".jpeg", ".tga", ".bmp", ".svg")
$AudioExts = @(".wav", ".ogg", ".mp3", ".flac")
$FontExts  = @(".ttf", ".otf")
$ArchExts  = @(".zip", ".7z", ".rar")

function Scan-SourceRoot([string]$RelRoot) {
    $absRoot = Join-Path $RepoRoot $RelRoot
    Add-Line "================================================================================"
    Add-Line "SOURCE ROOT: $RelRoot"
    Add-Line "================================================================================"

    if (-not (Test-Path $absRoot)) {
        Add-Line "  (Directory does not exist)"
        Add-Line ""
        return
    }

    $allFiles = @(Get-ChildItem -Path $absRoot -Recurse -File -ErrorAction SilentlyContinue)
    Add-Line "Total files: $($allFiles.Count)"

    # Flag archives first
    $zips = @($allFiles | Where-Object { $ArchExts -contains $_.Extension.ToLowerInvariant() })
    if ($zips.Count -gt 0) {
        Add-Line ""
        Add-Line "[UNEXTRACTED ARCHIVES] ($($zips.Count)):"
        foreach ($z in $zips) {
            $rel = $z.FullName.Substring($RepoRoot.Length + 1).Replace("\", "/")
            $mb  = [math]::Round($z.Length / 1MB, 2)
            Add-Line "  - $rel ($mb MB)"
        }
    }

    # Top-level pack summary
    $topDirs = @(Get-ChildItem -Path $absRoot -Directory -ErrorAction SilentlyContinue | Sort-Object Name)
    if ($topDirs.Count -gt 0) {
        Add-Line ""
        Add-Line "Top-level packs ($($topDirs.Count)):"
        foreach ($d in $topDirs) {
            $df = @(Get-ChildItem -Path $d.FullName -Recurse -File -ErrorAction SilentlyContinue)
            $mC = @($df | Where-Object { $ModelExts -contains $_.Extension.ToLowerInvariant() }).Count
            $iC = @($df | Where-Object { $ImageExts -contains $_.Extension.ToLowerInvariant() }).Count
            $aC = @($df | Where-Object { $AudioExts -contains $_.Extension.ToLowerInvariant() }).Count
            $fC = @($df | Where-Object { $FontExts  -contains $_.Extension.ToLowerInvariant() }).Count
            Add-Line ("  - {0,-42} total={1,4}  models={2,3}  imgs={3,4}  audio={4,3}  fonts={5,2}" -f $d.Name, $df.Count, $mC, $iC, $aC, $fC)
        }
    }

    # Categorized file listings (grouped by folder; cap huge repetitive folders cleanly)
    $categories = @(
        @{ Label = "3D MODELS";  Exts = $ModelExts; PerDirCap = 80 },
        @{ Label = "FONTS";      Exts = $FontExts;  PerDirCap = 50 },
        @{ Label = "AUDIO SFX";  Exts = $AudioExts; PerDirCap = 80 },
        @{ Label = "2D IMAGES / UI / ICONS"; Exts = $ImageExts; PerDirCap = 45 }
    )

    foreach ($cat in $categories) {
        $matched = @($allFiles | Where-Object { $cat.Exts -contains $_.Extension.ToLowerInvariant() } | Sort-Object FullName)
        Add-Line ""
        Add-Line "--- $($cat.Label) ($($matched.Count)) ---"
        if ($matched.Count -eq 0) {
            Add-Line "  (none)"
            continue
        }

        $byDir = $matched | Group-Object { $_.DirectoryName }
        foreach ($grp in $byDir) {
            $relDir = $grp.Name.Substring($RepoRoot.Length + 1).Replace("\", "/")
            $items  = @($grp.Group | Sort-Object Name)
            Add-Line "  [$relDir/] ($($items.Count) files)"
            $cap = $cat.PerDirCap
            $shown = 0
            foreach ($f in $items) {
                if ($shown -ge $cap) {
                    Add-Line "    ... (+$($items.Count - $cap) more files in this folder)"
                    break
                }
                Add-Line "    $($f.Name)"
                $shown++
            }
        }
    }

    Add-Line ""
}

Scan-SourceRoot "art_source"
Scan-SourceRoot "art_source_rts"
Scan-SourceRoot "games/ski_total_war/assets"

[System.IO.File]::WriteAllText($OutFile, $sb.ToString(), $Utf8NoBom)

Write-Host "Asset inventory written to: $OutFile" -ForegroundColor Green
Get-Content $OutFile | Select-Object -First 45