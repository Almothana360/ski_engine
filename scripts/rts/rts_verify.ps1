param(
    [string]$Preset = "debug",
    [string]$GameDir = ""
)

$ErrorActionPreference = "Stop"
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
Push-Location $RepoRoot

try {
    Write-Host "[RTS Verify] Building preset '$Preset'..." -ForegroundColor Cyan
    cmake --build --preset $Preset
    if ($LASTEXITCODE -ne 0) { throw "CMake build failed." }

    $exe = if ($Preset -eq "shipping") {
        Join-Path $RepoRoot "cmake-build-shipping\ski.exe"
    } else {
        Join-Path $RepoRoot "cmake-build-debug\ski.exe"
    }

    Write-Host "[RTS Verify] Running engine headless self-tests..." -ForegroundColor Cyan
    & $exe --headless
    if ($LASTEXITCODE -ne 0) { throw "Engine headless self-tests failed (exit $LASTEXITCODE)." }

    if (-not [string]::IsNullOrWhiteSpace($GameDir)) {
        Write-Host "[RTS Verify] Running headless game check: $GameDir" -ForegroundColor Cyan
        & $exe --headless $GameDir
        if ($LASTEXITCODE -ne 0) { throw "Headless game check failed (exit $LASTEXITCODE)." }
    }

    Write-Host "[RTS Verify] ALL CHECKS PASSED." -ForegroundColor Green
}
finally {
    Pop-Location
}