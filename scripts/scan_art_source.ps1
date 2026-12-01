param(
    [Parameter(Mandatory = $false)]
    [string]$SourceDir = "art_source",

    [Parameter(Mandatory = $false)]
    [string]$OutFile = "art_source_manifest.txt",

    [switch]$IncludeObj
)

$ErrorActionPreference = "Stop"
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path

$ResolvedSource = if ([System.IO.Path]::IsPathRooted($SourceDir)) {
    (Resolve-Path $SourceDir).Path
} else {
    (Resolve-Path (Join-Path $RepoRoot $SourceDir)).Path
}

if (-not (Test-Path $ResolvedSource -PathType Container)) {
    throw "Source folder not found: $ResolvedSource"
}

$Extensions = @(
    ".glb", ".gltf", ".fbx", ".blend",
    ".png", ".ttf", ".otf",
    ".wav", ".ogg", ".mp3"
)
if ($IncludeObj) { $Extensions += ".obj" }

$IgnoredDirs = @("__MACOSX", ".git", ".idea", ".vscode", "saves")

$Files = Get-ChildItem -Path $ResolvedSource -Recurse -File | Where-Object {
    $ext = $_.Extension.ToLowerInvariant()
    if ($Extensions -notcontains $ext) { return $false }

    $parts = $_.FullName.Substring($ResolvedSource.Length).Split(@('\', '/'), [System.StringSplitOptions]::RemoveEmptyEntries)
    foreach ($p in $parts) {
        if ($IgnoredDirs -contains $p) { return $false }
    }
    return $true
} | Sort-Object FullName

$RelPaths = foreach ($f in $Files) {
    $f.FullName.Substring($ResolvedSource.Length).TrimStart('\', '/').Replace('\', '/')
}

# Summary header grouped by top-level pack folder and extension
$Lines = [System.Collections.Generic.List[string]]::new()
$Lines.Add("# SOURCE_ROOT: $($ResolvedSource.Replace('\', '/'))")
$Lines.Add("# TOTAL_FILES: $($RelPaths.Count)")
$Lines.Add("# PACK_SUMMARY:")

$RelPaths | Group-Object { ($_ -split '/')[0] } | Sort-Object Name | ForEach-Object {
    $extSummary = ($_.Group | Group-Object { [System.IO.Path]::GetExtension($_).ToLowerInvariant() } |
        Sort-Object Name | ForEach-Object { "$($_.Name):$($_.Count)" }) -join ", "
    $Lines.Add("#   $($_.Name) ($($_.Count)) -> $extSummary")
}

$Lines.Add("")
$Lines.Add("=== ASSET_PATHS ===")
foreach ($p in $RelPaths) {
    $Lines.Add($p)
}

$OutPath = Join-Path $RepoRoot $OutFile
$Lines | Set-Content -Path $OutPath -Encoding UTF8
$Lines | Set-Clipboard

Write-Host "[Ski Scan] Indexed $($RelPaths.Count) files from $ResolvedSource"
Write-Host "[Ski Scan] Saved to: $OutPath"
Write-Host "[Ski Scan] Copied full list to clipboard. Paste it into chat (or attach $OutFile if very large)."