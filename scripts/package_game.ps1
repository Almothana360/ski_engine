param(
    [Parameter(Mandatory = $false)]
    [string]$GameDir = "games/ski_survivors",

    [Parameter(Mandatory = $false)]
    [string]$Name = "",

    [Parameter(Mandatory = $false)]
    [string]$ExePath = "",

    [Parameter(Mandatory = $false)]
    [string]$OutRoot = "dist",

    [switch]$SkipHeadlessVerify,
    [switch]$NoZip
)

$ErrorActionPreference = "Stop"
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path

$ResolvedGame = if ([System.IO.Path]::IsPathRooted($GameDir)) { $GameDir } else { Join-Path $RepoRoot $GameDir }
if (-not (Test-Path $ResolvedGame -PathType Container)) {
    throw "Game folder not found: $ResolvedGame"
}

if ([string]::IsNullOrWhiteSpace($Name)) {
    $Name = Split-Path $ResolvedGame -Leaf
}

# Locate built ski.exe (prefers shipping -> release -> debug, or explicit -ExePath)
if ([string]::IsNullOrWhiteSpace($ExePath)) {
    $Candidates = @(
        (Join-Path $RepoRoot "cmake-build-shipping/ski.exe"),
        (Join-Path $RepoRoot "cmake-build-release/ski.exe"),
        (Join-Path $RepoRoot "cmake-build-debug/ski.exe")
    )
    foreach ($c in $Candidates) {
        if (Test-Path $c -PathType Leaf) {
            $ExePath = $c
            break
        }
    }
}

if ([string]::IsNullOrWhiteSpace($ExePath) -or -not (Test-Path $ExePath -PathType Leaf)) {
    throw "Could not find ski.exe. Build the 'shipping' (or 'release') preset in CLion first, or pass -ExePath."
}

$ShadersSrc = Join-Path $RepoRoot "shaders"
if (-not (Test-Path $ShadersSrc -PathType Container)) {
    throw "Engine shaders folder not found: $ShadersSrc"
}

$StageDir = Join-Path (Join-Path $RepoRoot $OutRoot) $Name
$ZipPath  = Join-Path (Join-Path $RepoRoot $OutRoot) "$Name.zip"

Write-Host "[Ski Package] Source exe:   $ExePath"
Write-Host "[Ski Package] Source game:  $ResolvedGame"
Write-Host "[Ski Package] Output dir:   $StageDir"

# Clean previous staging output
if (Test-Path $StageDir) { Remove-Item $StageDir -Recurse -Force }
if (Test-Path $ZipPath)  { Remove-Item $ZipPath -Force }
New-Item -ItemType Directory -Path $StageDir | Out-Null

# 1. Copy executable (renamed to <Name>.exe) + any sibling DLLs if SKI_STATIC_MINGW was OFF
$StagedExe = Join-Path $StageDir "$Name.exe"
Copy-Item $ExePath $StagedExe
$ExeDir = Split-Path $ExePath -Parent
Get-ChildItem -Path $ExeDir -Filter "*.dll" -ErrorAction SilentlyContinue | ForEach-Object {
    Copy-Item $_.FullName (Join-Path $StageDir $_.Name)
}

# 2. Copy built-in shaders
Copy-Item $ShadersSrc (Join-Path $StageDir "shaders") -Recurse

# 3. Copy game folder into <StageDir>/game (excluding local saves/ and editor leftovers)
$StagedGame = Join-Path $StageDir "game"
New-Item -ItemType Directory -Path $StagedGame | Out-Null
Get-ChildItem -Path $ResolvedGame | Where-Object {
    $_.Name -notin @("saves", ".git", ".vscode", ".idea")
} | ForEach-Object {
    Copy-Item $_.FullName (Join-Path $StagedGame $_.Name) -Recurse
}

# 4. Verify zero-argument shipping boot in --headless mode
if (-not $SkipHeadlessVerify) {
    Write-Host "[Ski Package] Verifying staged bundle via --headless..."
    $proc = Start-Process -FilePath $StagedExe -ArgumentList "--headless" -WorkingDirectory $StageDir -Wait -PassThru
    if ($proc.ExitCode -ne 0) {
        throw "Headless verification failed with exit code $($proc.ExitCode)"
    }
    # Remove any profile/save file created during the verification run so the archive ships clean
    $TestSaves = Join-Path $StagedGame "saves"
    if (Test-Path $TestSaves) { Remove-Item $TestSaves -Recurse -Force }
    Write-Host "[Ski Package] Headless verification PASSED (exit code 0)"
}

# 5. Create portable ZIP archive
if (-not $NoZip) {
    Compress-Archive -Path "$StageDir\*" -DestinationPath $ZipPath -Force
    $SizeMB = [math]::Round((Get-Item $ZipPath).Length / 1MB, 2)
    Write-Host "[Ski Package] Created portable archive: $ZipPath ($SizeMB MB)"
}

Write-Host "[Ski Package] Done! Double-click '$StagedExe' to launch."