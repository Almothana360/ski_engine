#Requires -Version 5.1
<#
.SYNOPSIS
  Patch 07C - Tunes Cav-vs-Cav Charge Physics (Grounded Heavy Clash, Mutual Recoil, Zero Horse Launching).
.DESCRIPTION
  Adds a dedicated Cav-vs-Cav collision branch in shared/combat.lua and balances charging cavalry
  collision mass in shared/regiment.lua. Pure ASCII, UTF-8 (no BOM), idempotent.
#>
param(
    [string] $GameRoot = ""
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

function Resolve-OptPath([string]$Val, [string]$DefaultPath) {
    if ([string]::IsNullOrWhiteSpace($Val)) { return $DefaultPath }
    if (Test-Path $Val) { return (Resolve-Path $Val).Path }
    if ([System.IO.Path]::IsPathRooted($Val)) { return $Val }
    return [System.IO.Path]::GetFullPath((Join-Path (Get-Location).Path $Val))
}

$RepoRoot  = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$GameRoot  = Resolve-OptPath $GameRoot (Join-Path $RepoRoot "games\ski_total_war")
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Patch-LuaFile {
    param(
        [Parameter(Mandatory)] [string] $RelPath,
        [Parameter(Mandatory)] [string] $Tag,
        [Parameter(Mandatory)] [string] $AlreadyMarker,
        [Parameter(Mandatory)] [string] $Find,
        [Parameter(Mandatory)] [string] $Replace
    )

    $full = Join-Path $GameRoot $RelPath
    if (-not (Test-Path $full)) { throw "Missing file: $full" }

    $norm = [System.IO.File]::ReadAllText($full) -replace "`r`n", "`n"
    if ($norm.Contains($AlreadyMarker)) {
        Write-Host "  [SKIP] $RelPath ($Tag)" -ForegroundColor DarkGray
        return
    }

    $findNorm = $Find -replace "`r`n", "`n"
    $replNorm = $Replace -replace "`r`n", "`n"
    $idx = $norm.IndexOf($findNorm, [System.StringComparison]::Ordinal)
    if ($idx -lt 0) {
        throw "Anchor not found in '$RelPath' for patch '$Tag'. Aborting."
    }

    $updated = $norm.Substring(0, $idx) + $replNorm + $norm.Substring($idx + $findNorm.Length)
    [System.IO.File]::WriteAllText($full, $updated, $Utf8NoBom)
    Write-Host "  [OK]   $RelPath ($Tag)" -ForegroundColor Green
}

Write-Host "=== Patch 07C: Cav-vs-Cav Heavy Clash & Balanced Charge Mass ===" -ForegroundColor Yellow

# 1. shared/combat.lua: dedicated Cav-vs-Cav branch (grounded recoil, trample stop, mutual lance clash)
Patch-LuaFile -RelPath "shared/combat.lua" -Tag "Dedicated Cav-vs-Cav kinetic clash" `
    -AlreadyMarker "CASE 2: CAVALRY VS CAVALRY" `
    -Find @'
    local atk_cav = is_cavalry(attacker)
    local angle   = classify_impact_angle(attacker, defender)
    local def_braced_spears = (defender.archetype == "spearman") and (defender.braced or defender.moving_count <= 2) and (angle == "front")

    local atk_mass   = attacker.arch.mass or 1.2
    local def_mass   = def_braced_spears and (defender.arch.braced_mass or 4.8) or (defender.arch.mass or 1.2)
    local mass_ratio = atk_mass / math.max(0.4, def_mass)
    local angle_mult = (angle == "rear") and 1.75 or ((angle == "flank") and 1.40 or 1.0)

    -- Trigger impact slightly outside combined solid body radii so knockback fires cleanly before PBD pushout
    local atk_br = attacker.arch.body_radius or 0.54
    local def_br = defender.arch.body_radius or 0.54
    local col_r  = atk_br + def_br + (atk_cav and 0.42 or 0.26)
    local col_r2 = col_r * col_r

    local dir_x = attacker.charge_dir_x or math.sin(math.rad(attacker.yaw_deg))
    local dir_z = attacker.charge_dir_z or math.cos(math.rad(attacker.yaw_deg))

    local any_impale = false
    local any_slam   = false

    for _, s in ipairs(atk_living) do
        if s.alive and (s.trample_hits or 0) > 0 and (s.knocked_t or 0.0) <= 0.0 then
            for _, es in ipairs(def_living) do
                if es.alive and (es.slam_cd or 0.0) <= 0.0 then
                    local dx = es.x - s.x
                    local dz = es.z - s.z
                    local d2 = dx * dx + dz * dz
                    if d2 <= col_r2 then
                        es.slam_cd = 0.52

                        -- CASE 1: CAVALRY CHARGING FRONTALLY INTO BRACED SPEARS -> IMPALED & RECOILED
                        if atk_cav and def_braced_spears then
                            s.trample_hits = 0
                            any_impale     = true

                            regiment.apply_impulse(attacker, s, -dir_x * 3.8, 0.85, -dir_z * 3.8, 0.52)

                            local anti_mult  = defender.arch.anti_cav_mult or 2.6
                            local impale_dmg = (defender.arch.attack * anti_mult) * (0.95 + mom * 1.25) + math.random(14, 28)
                            regiment.damage_soldier(attacker, s, impale_dmg, defender, { 0.45, 0.92, 1.0 })

                            es.anim_lock = 0.60
                            regiment.set_soldier_anim(defender, es, "attack", true)

                            attacker.morale          = math.max(0.0, attacker.morale - 6.5)
                            attacker.charge_momentum = math.max(0.0, attacker.charge_momentum - 0.28)
                            break

                        -- CASE 2: CAVALRY BOWLING THROUGH INFANTRY / ARCHERS / FLANKED SPEARS
                        elseif atk_cav then
                            s.trample_hits = s.trample_hits - 1
                            any_slam       = true

                            local side = (math.random() - 0.5) * 0.82
                            local px = dir_x - dir_z * side
                            local pz = dir_z + dir_x * side
                            local plen = math.max(0.01, math.sqrt(px * px + pz * pz))
                            px, pz = px / plen, pz / plen

                            local launch_spd = math.min(16.0, (5.4 + mom * 6.8) * math.sqrt(mass_ratio * 0.55))
                            local launch_vy  = math.min(6.6, 2.5 + mom * 3.2)
                            regiment.apply_impulse(defender, es, px * launch_spd, launch_vy, pz * launch_spd, 0.90)

                            local raw_dmg = (attacker.arch.attack * 0.55 + (attacker.arch.charge_bonus or 44) * mom) * angle_mult
                            local mit = math.max(0.45, 1.0 - (defender.arch.defense * 0.014))
                            local dmg = raw_dmg * mit * (0.85 + math.random() * 0.35)
                            regiment.damage_soldier(defender, es, dmg, attacker, { 1.0, 0.72, 0.28 })

                            defender.morale = math.max(0.0, defender.morale - (2.8 * angle_mult))
                            if s.trample_hits <= 0 then break end

                        -- CASE 3: INFANTRY SPRINT-CHARGE SLAM
                        else
                            s.trample_hits = 0
                            any_slam       = true

                            local shove_spd = math.min(7.5, (2.6 + mom * 3.4) * mass_ratio)
                            local shove_vy  = 1.25 + mom * 0.85
                            regiment.apply_impulse(defender, es, dir_x * shove_spd, shove_vy, dir_z * shove_spd, 0.36)

                            if defender.charging or def_mass >= atk_mass then
                                regiment.apply_impulse(attacker, s, -dir_x * 1.4, 0.0, -dir_z * 1.4, 0.16)
                            end

                            local raw_dmg = (attacker.arch.attack * 0.45 + (attacker.arch.charge_bonus or 16) * mom) * angle_mult
                            local mit = math.max(0.38, 1.0 - (defender.arch.defense * 0.018))
                            local dmg = raw_dmg * mit * (0.85 + math.random() * 0.30)
                            regiment.damage_soldier(defender, es, dmg, attacker, { 1.0, 0.86, 0.48 })

                            s.anim_lock = 0.55
                            regiment.set_soldier_anim(attacker, s, "attack", true)
                            defender.morale = math.max(0.0, defender.morale - (1.2 * angle_mult))
                            break
                        end
                    end
                end
            end
        end
    end

    if any_impale then
        if state.impact_sfx_cd <= 0.0 then
            state.impact_sfx_cd = 0.24
            sfx.play_pool_3d("shield_thud", defender.x, defender.y, defender.z, 0.85)
            sfx.play_pool_3d("sword_heavy", defender.x, defender.y, defender.z, 0.78)
            engine.camera.add_shake(0.32)
            engine.particles.spawn_smoke(defender.x, defender.y + 0.35, defender.z, 1.20, { 200, 190, 165, 175 })
        end
        post_banner(state, "BRACED SPEARS IMPALE CAVALRY CHARGE!", { 128, 224, 250, 255 })
    elseif any_slam then
'@ `
    -Replace @'
    local atk_cav = is_cavalry(attacker)
    local def_cav = is_cavalry(defender)
    local angle   = classify_impact_angle(attacker, defender)
    local def_braced_spears = (defender.archetype == "spearman") and (defender.braced or defender.moving_count <= 2) and (angle == "front")
    local def_charging      = defender.charging or ((defender.charge_timer or 0.0) > 0.0)

    local atk_mass   = attacker.arch.mass or 1.2
    local def_mass   = def_braced_spears and (defender.arch.braced_mass or 4.8) or (defender.arch.mass or 1.2)
    local mass_ratio = atk_mass / math.max(0.4, def_mass)
    local angle_mult = (angle == "rear") and 1.75 or ((angle == "flank") and 1.40 or 1.0)

    -- Trigger impact slightly outside combined solid body radii so knockback fires cleanly before PBD pushout
    local atk_br = attacker.arch.body_radius or 0.54
    local def_br = defender.arch.body_radius or 0.54
    local col_r  = atk_br + def_br + (atk_cav and 0.42 or 0.26)
    local col_r2 = col_r * col_r

    local dir_x = attacker.charge_dir_x or math.sin(math.rad(attacker.yaw_deg))
    local dir_z = attacker.charge_dir_z or math.cos(math.rad(attacker.yaw_deg))

    local any_impale    = false
    local any_cav_clash = false
    local any_slam      = false

    for _, s in ipairs(atk_living) do
        if s.alive and (s.trample_hits or 0) > 0 and (s.knocked_t or 0.0) <= 0.0 then
            for _, es in ipairs(def_living) do
                if es.alive and (es.slam_cd or 0.0) <= 0.0 then
                    local dx = es.x - s.x
                    local dz = es.z - s.z
                    local d2 = dx * dx + dz * dz
                    if d2 <= col_r2 then
                        es.slam_cd = 0.52

                        -- CASE 1: CAVALRY CHARGING FRONTALLY INTO BRACED SPEARS -> IMPALED & RECOILED
                        if atk_cav and def_braced_spears then
                            s.trample_hits = 0
                            any_impale     = true

                            regiment.apply_impulse(attacker, s, -dir_x * 3.8, 0.85, -dir_z * 3.8, 0.52)

                            local anti_mult  = defender.arch.anti_cav_mult or 2.6
                            local impale_dmg = (defender.arch.attack * anti_mult) * (0.95 + mom * 1.25) + math.random(14, 28)
                            regiment.damage_soldier(attacker, s, impale_dmg, defender, { 0.45, 0.92, 1.0 })

                            es.anim_lock = 0.60
                            regiment.set_soldier_anim(defender, es, "attack", true)

                            attacker.morale          = math.max(0.0, attacker.morale - 6.5)
                            attacker.charge_momentum = math.max(0.0, attacker.charge_momentum - 0.28)
                            break

                        -- CASE 2: CAVALRY VS CAVALRY -> HEAVY GROUNDED CLASH, MUTUAL RECOIL, ZERO LAUNCH
                        elseif atk_cav and def_cav then
                            s.trample_hits = 0
                            any_cav_clash  = true

                            local shove_base = (angle == "rear") and 3.4 or ((angle == "flank") and 2.5 or 1.55)
                            local def_shove  = math.min(4.0, shove_base * mass_ratio * (0.65 + mom * 0.45))
                            local atk_recoil = (angle == "front")
                                and ((def_charging and 2.25 or 1.75) / math.max(0.65, mass_ratio))
                                or  0.85

                            -- Strictly grounded (vy = 0): heavy warhorses check each other instead of flying
                            regiment.apply_impulse(defender, es, dir_x * def_shove, 0.0, dir_z * def_shove, (angle == "front") and 0.24 or 0.36)
                            regiment.apply_impulse(attacker, s, -dir_x * atk_recoil, 0.0, -dir_z * atk_recoil, 0.22)

                            local raw_dmg = (attacker.arch.attack * 0.65 + (attacker.arch.charge_bonus or 44) * 0.55 * mom) * angle_mult
                            local mit     = math.max(0.40, 1.0 - (defender.arch.defense * 0.016))
                            local dmg     = raw_dmg * mit * (0.85 + math.random() * 0.30)
                            regiment.damage_soldier(defender, es, dmg, attacker, { 1.0, 0.84, 0.45 })

                            -- Frontal counter-lance impact when defending horsemen meet the charge head-on
                            if angle == "front" and es.alive then
                                local c_bonus = def_charging and ((defender.arch.charge_bonus or 44) * 0.45) or 0.0
                                local c_raw   = defender.arch.attack * 0.55 + c_bonus
                                local c_mit   = math.max(0.40, 1.0 - (attacker.arch.defense * 0.016))
                                regiment.damage_soldier(attacker, s, c_raw * c_mit * (0.85 + math.random() * 0.30), defender, { 1.0, 0.84, 0.45 })
                                es.anim_lock = 0.55
                                regiment.set_soldier_anim(defender, es, "attack", true)
                            end

                            s.anim_lock = 0.55
                            regiment.set_soldier_anim(attacker, s, "attack", true)
                            defender.morale          = math.max(0.0, defender.morale - (1.8 * angle_mult))
                            attacker.charge_momentum = math.max(0.0, attacker.charge_momentum - 0.30)
                            break

                        -- CASE 3: CAVALRY BOWLING THROUGH INFANTRY / ARCHERS / FLANKED SPEARS
                        elseif atk_cav then
                            s.trample_hits = s.trample_hits - 1
                            any_slam       = true

                            local side = (math.random() - 0.5) * 0.82
                            local px = dir_x - dir_z * side
                            local pz = dir_z + dir_x * side
                            local plen = math.max(0.01, math.sqrt(px * px + pz * pz))
                            px, pz = px / plen, pz / plen

                            local launch_spd = math.min(16.0, (5.4 + mom * 6.8) * math.sqrt(mass_ratio * 0.55))
                            local launch_vy  = math.min(6.6, (2.2 + mom * 2.8) * math.min(1.25, mass_ratio * 0.35))
                            regiment.apply_impulse(defender, es, px * launch_spd, launch_vy, pz * launch_spd, 0.90)

                            local raw_dmg = (attacker.arch.attack * 0.55 + (attacker.arch.charge_bonus or 44) * mom) * angle_mult
                            local mit = math.max(0.45, 1.0 - (defender.arch.defense * 0.014))
                            local dmg = raw_dmg * mit * (0.85 + math.random() * 0.35)
                            regiment.damage_soldier(defender, es, dmg, attacker, { 1.0, 0.72, 0.28 })

                            defender.morale = math.max(0.0, defender.morale - (2.8 * angle_mult))
                            if s.trample_hits <= 0 then break end

                        -- CASE 4: INFANTRY SPRINT-CHARGE SLAM
                        else
                            s.trample_hits = 0
                            any_slam       = true

                            local shove_spd = math.min(7.5, (2.6 + mom * 3.4) * mass_ratio)
                            local shove_vy  = def_cav and 0.0 or (1.25 + mom * 0.85) * math.min(1.0, mass_ratio)
                            regiment.apply_impulse(defender, es, dir_x * shove_spd, shove_vy, dir_z * shove_spd, def_cav and 0.14 or 0.36)

                            if defender.charging or def_mass >= atk_mass then
                                regiment.apply_impulse(attacker, s, -dir_x * 1.4, 0.0, -dir_z * 1.4, 0.16)
                            end

                            local raw_dmg = (attacker.arch.attack * 0.45 + (attacker.arch.charge_bonus or 16) * mom) * angle_mult
                            local mit = math.max(0.38, 1.0 - (defender.arch.defense * 0.018))
                            local dmg = raw_dmg * mit * (0.85 + math.random() * 0.30)
                            regiment.damage_soldier(defender, es, dmg, attacker, { 1.0, 0.86, 0.48 })

                            s.anim_lock = 0.55
                            regiment.set_soldier_anim(attacker, s, "attack", true)
                            defender.morale = math.max(0.0, defender.morale - (1.2 * angle_mult))
                            break
                        end
                    end
                end
            end
        end
    end

    if any_impale then
        if state.impact_sfx_cd <= 0.0 then
            state.impact_sfx_cd = 0.24
            sfx.play_pool_3d("shield_thud", defender.x, defender.y, defender.z, 0.85)
            sfx.play_pool_3d("sword_heavy", defender.x, defender.y, defender.z, 0.78)
            engine.camera.add_shake(0.32)
            engine.particles.spawn_smoke(defender.x, defender.y + 0.35, defender.z, 1.20, { 200, 190, 165, 175 })
        end
        post_banner(state, "BRACED SPEARS IMPALE CAVALRY CHARGE!", { 128, 224, 250, 255 })
    elseif any_cav_clash then
        if state.impact_sfx_cd <= 0.0 then
            state.impact_sfx_cd = 0.22
            sfx.play_pool_3d("sword_heavy", defender.x, defender.y, defender.z, 0.82)
            sfx.play_pool_3d("shield_thud", defender.x, defender.y, defender.z, 0.78)
            engine.camera.add_shake(0.24)
            engine.particles.spawn_smoke(defender.x, defender.y + 0.30, defender.z, 1.15, { 196, 186, 160, 165 })
        end
        if angle == "rear" or angle == "flank" then
            post_banner(state, "CAVALRY FLANK INTERCEPT!", { 255, 192, 82, 255 })
        else
            post_banner(state, "HEAVY CAVALRY CLASH!", { 248, 214, 92, 255 })
        end
    elseif any_slam then
'@

# 2. shared/regiment.lua: moderate charging cavalry PBD mass boost so cav-vs-cav stays rock-solid
Patch-LuaFile -RelPath "shared/regiment.lua" -Tag "Balance charging cavalry collision mass" `
    -AlreadyMarker "local charge_mass_mult =" `
    -Find @'
            -- Charging units carry extra effective mass so they physically bowl through stationary lines
            if reg.charging then
                m = m * (1.0 + (reg.charge_momentum or 0.0) * 1.15)
            end
'@ `
    -Replace @'
            -- Charging units gain modest kinetic mass (bowls through infantry without tossing fellow cavalry)
            local charge_mass_mult = (reg.archetype == "cavalry" or reg.archetype == "general") and 0.35 or 0.65
            if reg.charging then
                m = m * (1.0 + (reg.charge_momentum or 0.0) * charge_mass_mult)
            end
'@

Write-Host "`nPatch 07C complete! Test Cav vs Cav in T05." -ForegroundColor Green