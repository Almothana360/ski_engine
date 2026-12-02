$p = ".\scripts\rts\rts_02_tactical_overlay.ps1"
$c = [System.IO.File]::ReadAllText($p) -replace "`r`n", "`n"

$c = $c.Replace(
    '-AlreadyMarker "        .terrain   = &terrain,`n        .tactical  = &tactical,`n        .camera    = &camera,`n        .ui        = &ui,"',
    '-AlreadyMarker ".shaders   = &shaders,`n        .env       = &env,`n        .particles = &particles,`n        .assets    = &assets,`n        .terrain   = &terrain,`n        .tactical  = &tactical,"'
)
$c = $c.Replace(
    '-AlreadyMarker "SkiTacticalDraw(&tactical, &terrain);"',
    '-AlreadyMarker "SkiTerrainDraw(&terrain, &shaders);`n                    SkiTacticalDraw(&tactical, &terrain);"'
)

[System.IO.File]::WriteAllText($p, $c, (New-Object System.Text.UTF8Encoding($false)))
powershell -ExecutionPolicy Bypass -File $p