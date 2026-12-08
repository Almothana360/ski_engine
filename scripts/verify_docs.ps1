param(
    [string]$RepoRoot = ""
)

$ErrorActionPreference = "Stop"

if ([string]::IsNullOrWhiteSpace($RepoRoot)) {
    if (Test-Path (Join-Path (Get-Location).Path "CMakeLists.txt")) {
        $RepoRoot = (Get-Location).Path
    } elseif ($PSScriptRoot -and (Test-Path (Join-Path (Split-Path $PSScriptRoot -Parent) "CMakeLists.txt"))) {
        $RepoRoot = (Split-Path $PSScriptRoot -Parent)
    } else {
        throw "Could not locate repo root (CMakeLists.txt not found)."
    }
}

$HtmlDir  = Join-Path $RepoRoot "doc/html"
$ApiTypes = Join-Path $RepoRoot "types/ski_api.lua"
$AppJs    = Join-Path $HtmlDir  "assets/app.js"
$SearchJs = Join-Path $HtmlDir  "assets/search_index.js"

if (-not (Test-Path $HtmlDir -PathType Container)) {
    throw "Missing doc/html directory at $HtmlDir"
}

$errors = 0

# 1. Check for leftover @@FENCE@@ placeholders in agent & html docs
$fenceHits = Get-ChildItem -Path (Join-Path $RepoRoot "AGENT.md"), (Join-Path $RepoRoot "doc") -Recurse -File -Include "*.md","*.html","*.js" |
    Select-String -Pattern "@@FENCE@@"
if ($fenceHits) {
    foreach ($h in $fenceHits) {
        Write-Warning "Unexpanded @@FENCE@@ in $($h.Path):$($h.LineNumber)"
        $errors++
    }
}

# 2. Validate relative hrefs and #anchors across all HTML pages
$htmlFiles = Get-ChildItem -Path $HtmlDir -Recurse -Filter "*.html" -File
$idCache = @{}

foreach ($hf in $htmlFiles) {
    $raw = Get-Content -Path $hf.FullName -Raw
    $ids = [System.Collections.Generic.HashSet[string]]::new()
    foreach ($m in [regex]::Matches($raw, '\bid="([^"]+)"')) {
        [void]$ids.Add($m.Groups[1].Value)
    }
    $idCache[$hf.FullName] = $ids
}

foreach ($hf in $htmlFiles) {
    $raw = Get-Content -Path $hf.FullName -Raw
    $baseDir = Split-Path $hf.FullName -Parent

    foreach ($m in [regex]::Matches($raw, '\bhref="([^"]+)"')) {
        $target = $m.Groups[1].Value
        if ($target -match '^(https?:|mailto:|#)') { continue }

        $parts = $target.Split('#', 2)
        $relFile = $parts[0]
        $anchor  = if ($parts.Count -gt 1) { $parts[1] } else { "" }

        $resolved = if ([string]::IsNullOrEmpty($relFile)) { $hf.FullName } else {
            [System.IO.Path]::GetFullPath((Join-Path $baseDir $relFile))
        }

        if (-not (Test-Path $resolved -PathType Leaf)) {
            Write-Warning "Broken href '$target' in $($hf.FullName)"
            $errors++
            continue
        }

        if (-not [string]::IsNullOrEmpty($anchor)) {
            if (-not $idCache[$resolved].Contains($anchor)) {
                Write-Warning "Missing anchor '#$anchor' in target '$resolved' (referenced from $($hf.FullName))"
                $errors++
            }
        }
    }
}

# 3. Verify every data-page has an entry in app.js NAV_SECTIONS
if (Test-Path $AppJs -PathType Leaf) {
    $appText = Get-Content -Path $AppJs -Raw
    $navIds = [System.Collections.Generic.HashSet[string]]::new()
    foreach ($m in [regex]::Matches($appText, '\bid:\s*"([^"]+)"')) {
        [void]$navIds.Add($m.Groups[1].Value)
    }

    foreach ($hf in $htmlFiles) {
        $raw = Get-Content -Path $hf.FullName -Raw
        $pm = [regex]::Match($raw, '\bdata-page="([^"]+)"')
        if ($pm.Success) {
            $pg = $pm.Groups[1].Value
            if (-not $navIds.Contains($pg)) {
                Write-Warning "Page data-page='$pg' ($($hf.Name)) not listed in app.js NAV_SECTIONS"
                $errors++
            }
        }
    }
}

# 4. Check key new engine.* APIs against api/*.html and search_index.js
$newApis = @(
    "engine.entity.set_emissive",
    "engine.entity.set_hit_flash",
    "engine.entity.set_wind_sway",
    "engine.entity.set_outline_max_dist",
    "engine.camera.set_rts",
    "engine.camera.get_rts",
    "engine.camera.jump_to",
    "engine.env.clear_point_lights",
    "engine.env.add_point_light",
    "engine.ui.unit_card",
    "engine.ui.marquee",
    "engine.ui.is_hovered",
    "engine.ui.set_skin",
    "engine.ui.clear_skin",
    "engine.ui.has_skin",
    "engine.ui.set_cursor",
    "engine.ui.clear_cursor",
    "engine.tactical.clear",
    "engine.tactical.count",
    "engine.tactical.set_height_offset",
    "engine.tactical.get_height_offset",
    "engine.tactical.ring",
    "engine.tactical.dot",
    "engine.tactical.line",
    "engine.tactical.arrow",
    "engine.tactical.arc",
    "engine.tactical.polyline"
)

$apiAllText    = (Get-Content -Path (Join-Path $HtmlDir "api/*.html") -Raw) -join "`n"
$searchAllText = if (Test-Path $SearchJs -PathType Leaf) { Get-Content -Path $SearchJs -Raw } else { "" }

foreach ($apiFn in $newApis) {
    if ($apiAllText -notmatch [regex]::Escape($apiFn)) {
        Write-Warning "Missing '$apiFn' in doc/html/api/*.html"
        $errors++
    }
    if ($searchAllText -notmatch [regex]::Escape($apiFn)) {
        Write-Warning "Missing '$apiFn' in doc/html/assets/search_index.js"
        $errors++
    }
}

if ($errors -eq 0) {
    Write-Host "[VerifyDocs] PASSED: Checked $($htmlFiles.Count) HTML files and $($newApis.Count) new/updated engine.* APIs with 0 errors." -ForegroundColor Green
} else {
    throw "[VerifyDocs] FAILED with $errors warning(s)/error(s)."
}