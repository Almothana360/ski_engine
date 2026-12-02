param(
    [string]$BranchName = "rts-engine",
    [switch]$SkipGitBranch
)

$ErrorActionPreference = "Stop"
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
Push-Location $RepoRoot

try {
    # 1. Create or switch to dedicated RTS engine branch safely (preserves working tree edits)
    if (-not $SkipGitBranch) {
        $gitCmd = Get-Command git -ErrorAction SilentlyContinue
        if ($gitCmd -and (Test-Path (Join-Path $RepoRoot ".git"))) {
            $existing = git branch --list $BranchName
            if ($existing) {
                Write-Host "[RTS Bootstrap] Switching to existing branch '$BranchName'..."
                git checkout $BranchName
            } else {
                Write-Host "[RTS Bootstrap] Creating new branch '$BranchName' from current HEAD..."
                git checkout -b $BranchName
            }
            if ($LASTEXITCODE -ne 0) { throw "git checkout failed." }
        } else {
            Write-Warning "[RTS Bootstrap] Git repo not found; skipping branch creation."
        }
    }

    # 2. Ensure raw asset staging folders are ignored by Git
    $gitignorePath = Join-Path $RepoRoot ".gitignore"
    $ignoreEntries = @("art_source/", "art_source_rts/", "*_manifest.txt")
    $existingIgnore = if (Test-Path $gitignorePath) { Get-Content $gitignorePath } else { @() }
    $added = @()
    foreach ($entry in $ignoreEntries) {
        if ($existingIgnore -notcontains $entry) {
            Add-Content -Path $gitignorePath -Value $entry
            $added += $entry
        }
    }
    if ($added.Count -gt 0) {
        Write-Host "[RTS Bootstrap] Added to .gitignore: $($added -join ', ')"
    }

    # 3. Scaffold RTS staging folders & clean shipping game tree
    $dirs = @(
        "scripts/rts",
        "art_source_rts/kaykit_animations",
        "art_source_rts/quaternius_animals",
        "art_source_rts/settlements_raw",
        "art_source_rts/medieval_ui_raw",
        "art_source_rts/medieval_sfx_raw",
        "art_source_rts/fonts_raw",
        "games/ski_total_war/shared",
        "games/ski_total_war/scenes/tests",
        "games/ski_total_war/assets/models/units",
        "games/ski_total_war/assets/models/banners",
        "games/ski_total_war/assets/models/combat",
        "games/ski_total_war/assets/models/campaign",
        "games/ski_total_war/assets/models/env",
        "games/ski_total_war/assets/textures/ui/skin",
        "games/ski_total_war/assets/textures/ui/cursors",
        "games/ski_total_war/assets/textures/ui/icons",
        "games/ski_total_war/assets/textures/ui/portraits",
        "games/ski_total_war/assets/fonts",
        "games/ski_total_war/assets/audio/sfx"
    )

    foreach ($d in $dirs) {
        New-Item -ItemType Directory -Path (Join-Path $RepoRoot $d) -Force | Out-Null
    }

    Write-Host "[RTS Bootstrap] Done. Branch '$BranchName' and folder structure are ready." -ForegroundColor Green
}
finally {
    Pop-Location
}