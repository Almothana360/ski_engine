#Requires -Version 5.1
<#
.SYNOPSIS
  Phase 3D - Hammer & Anvil Flank/Rear Charge Tuning, Staged Non-Freezing Loading Screens,
  Morale/Routing + General Abilities + Skirmish AI (T07), and 3D Campaign Map + Army Prep (T08).
.DESCRIPTION
  Pure ASCII, UTF-8 (no BOM), idempotent. No engine rebuild required. Supports optional -GameRoot.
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

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
if (-not (Test-Path (Join-Path $RepoRoot "CMakeLists.txt"))) {
    throw "Expected ski_engine repo root at '$RepoRoot'."
}

$GameRoot  = Resolve-OptPath $GameRoot (Join-Path $RepoRoot "games\ski_total_war")
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Write-GameFile {
    param(
        [Parameter(Mandatory)] [string] $RelPath,
        [Parameter(Mandatory)] [string] $Content
    )
    $full = Join-Path $GameRoot $RelPath
    $dir  = Split-Path -Parent $full
    if (-not (Test-Path $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    $norm = ($Content -replace "`r`n", "`n").TrimStart("`n")
    [System.IO.File]::WriteAllText($full, $norm, $Utf8NoBom)
    Write-Host "  [WRITE] games/ski_total_war/$RelPath" -ForegroundColor Cyan
}

Write-Host "=== Phase 3D: Hammer & Anvil Tuning, Loading Screens, T07 (Morale/AI) & T08 (Campaign) ===" -ForegroundColor Yellow

# =============================================================================
# 1. shared/loader.lua (NEW - Staged Non-Freezing Frame-by-Frame Loading Screen)
# =============================================================================
Write-GameFile -RelPath "shared/loader.lua" -Content @'
-- Staged Non-Freezing Loading Screen (100% Sprite UI; instant flush in --headless CI)
local tuning  = require("shared.tuning")
local ui_skin = require("shared.ui_skin")

local M = {}

local TIPS = {
    "HAMMER & ANVIL: Pin enemy infantry in front, then charge their rear with Knights for maximum morale shatter.",
    "BRACED SPEARS: Stationary Spearmen hard-counter frontal cavalry charges by reflecting kinetic impact damage.",
    "FORMATIONS: Hold RMB and drag across the terrain to set regiment width, depth, and facing direction.",
    "BIRD'S-EYE DEPLOYMENT: Press [V] for an overhead tactical view and [M] to draw fading battle plans.",
    "GENERAL AURA: Keep your Lord Commander within 18m of the battle line to steady morale and trigger Rally.",
    "SKIRMISH ARCHERS: Toggle [K] so Longbowmen automatically fall back behind your shield wall when charged.",
}

function M.new(opts)
    opts = opts or {}
    local tip_idx = (math.floor(engine.time.unscaled_elapsed() * 3.0) % #TIPS) + 1
    return {
        title        = opts.title or "PREPARING BATTLEFIELD",
        subtitle     = opts.subtitle or "Mustering regiments and surveying terrain...",
        steps        = {},
        idx          = 1,
        done         = false,
        painted_once = false,
        tip          = opts.tip or TIPS[tip_idx],
    }
end

function M:add(label, fn)
    self.steps[#self.steps + 1] = { label = label, fn = fn }
end

function M:step()
    if self.done then return true end
    if #self.steps == 0 then
        self.done = true
        return true
    end

    -- Headless CI runs all steps immediately so smoke tests finish in milliseconds
    if engine.headless then
        while self.idx <= #self.steps do
            self.steps[self.idx].fn()
            self.idx = self.idx + 1
        end
        self.done = true
        return true
    end

    -- Wait until Frame 1 paints the loading screen so the window never freezes on the prior menu
    if not self.painted_once then
        return false
    end

    local cur = self.steps[self.idx]
    if cur and cur.fn then
        cur.fn()
    end
    self.idx = self.idx + 1
    if self.idx > #self.steps then
        self.done = true
    end
    return self.done
end

function M:draw_ui()
    self.painted_once = true
    engine.ui.set_focus(-1)

    local vw, vh = engine.ui.virtual_size()
    engine.ui.dim_backdrop(0.88)

    local pw, ph = 660, 270
    local box = engine.ui.anchor_rect("center", 0, 0, pw, ph)
    engine.ui.panel(box)

    local icon = ui_skin.get_icon("hud_banner")
    if icon then
        engine.ui.image(icon, { x = box.x + 26, y = box.y + 22, w = 40, h = 40 }, tuning.colors.gold)
        engine.ui.image(icon, { x = box.x + pw - 66, y = box.y + 22, w = 40, h = 40 }, tuning.colors.gold)
    end

    engine.ui.label(self.title, vw * 0.5, box.y + 22, 26, tuning.colors.gold, "center", ui_skin.fonts.title)
    engine.ui.label(self.subtitle, vw * 0.5, box.y + 58, 14, tuning.colors.parchment, "center", ui_skin.fonts.body)

    local total = math.max(1, #self.steps)
    local ratio = math.max(0.05, math.min(1.0, (self.idx - 1) / total))
    local step_label = (self.steps[self.idx] and self.steps[self.idx].label) or "Finalizing..."

    engine.ui.progress_bar({ x = box.x + 38, y = box.y + 106, w = pw - 76, h = 28 }, ratio, {
        fill_color = tuning.colors.gold,
        text       = string.format("%s  (%d%%)", step_label, math.floor(ratio * 100 + 0.5)),
        font       = ui_skin.fonts.header,
    })

    local tip_box = { x = box.x + 32, y = box.y + 156, w = pw - 64, h = 84 }
    engine.ui.panel(tip_box, { tint = { 195, 184, 160, 225 } })
    engine.ui.label("TACTICAL DOCTRINE", vw * 0.5, tip_box.y + 10, 12, tuning.colors.gold, "center", ui_skin.fonts.header)
    engine.ui.label(self.tip, vw * 0.5, tip_box.y + 36, 13, tuning.colors.parchment, "center", ui_skin.fonts.body)
end

-- Attach metatable so loader:add / :step / :draw_ui work cleanly
M.__index = M
local orig_new = M.new
function M.new(opts)
    return setmetatable(orig_new(opts), M)
end

return M
'@

# =============================================================================
# 2. scenes/loading.lua (NEW - Lightweight Transition Screen for T01-T06)
# =============================================================================
Write-GameFile -RelPath "scenes/loading.lua" -Content @'
-- Quick Transition Loading Screen (prevents UI freeze when launching T01-T06 from Hub)
local loader  = require("shared.loader")
local ui_skin = require("shared.ui_skin")

local scene = {}

function scene:on_enter(params)
    params = params or {}
    ui_skin.apply()
    self.target        = params.target or "hub"
    self.target_params = params.target_params
    self.frames        = 0
    self.ui            = loader.new({
        title    = params.title or "LOADING SCENE",
        subtitle = params.subtitle or "Preparing battlefield assets...",
    })
    self.ui:add("Loading models & terrain...", function() end)
end

function scene:on_update(dt)
    self.frames = self.frames + 1
    if engine.headless or self.frames >= 2 then
        engine.scene.load(self.target, self.target_params)
    end
end

function scene:on_draw_ui()
    self.ui:draw_ui()
end

return scene
'@

# =============================================================================
# 3. shared/combat.lua (Final Tune: Hammer & Anvil Rear > Flank > Front while pinned + Routing/Inspire)
# =============================================================================
Write-GameFile -RelPath "shared/combat.lua" -Content @'
-- Production Melee & Charge Physics Engine (Hammer & Anvil Flank/Rear Multipliers, Solid Contact & Inspire)
local regiment = require("shared.regiment")
local sfx      = require("shared.sfx")

local M = {}

function M.new()
    return {
        clash_sfx_cd  = 0.0,
        impact_sfx_cd = 0.0,
        banner_text   = "",
        banner_color  = { 248, 212, 92, 255 },
        banner_time   = 0.0,
    }
end

local function post_banner(state, text, color)
    state.banner_text  = text
    state.banner_color = color or { 248, 212, 92, 255 }
    state.banner_time  = 2.5
end

local function is_cavalry(reg)
    return reg.archetype == "cavalry" or reg.archetype == "general"
end

-- Returns "rear", "flank", or "front" based on attacker position relative to defender facing
local function classify_impact_angle(attacker, defender)
    local dx = attacker.x - defender.x
    local dz = attacker.z - defender.z
    local len = math.sqrt(dx * dx + dz * dz)
    if len < 0.01 then return "front" end
    local rad = math.rad(defender.yaw_deg)
    local fx, fz = math.sin(rad), math.cos(rad)
    local dot = (dx / len) * fx + (dz / len) * fz
    if dot < -0.28 then return "rear" end
    if dot <  0.38 then return "flank" end
    return "front"
end

-- Hammer & Anvil multiplier table:
-- Rear (largest) > Flank (next) > Front (baseline), amplified further when defender is pinned in another combat!
local function compute_tactical_multipliers(attacker, defender)
    local angle = classify_impact_angle(attacker, defender)
    local pinned = (defender.engaged_with ~= nil and defender.engaged_with ~= attacker and defender.engaged_with.alive_count > 0)
    local routing_bonus = defender.routing and 1.35 or 1.0

    local dmg_mult, kb_mult, morale_mult = 1.0, 1.0, 1.0
    if angle == "rear" then
        dmg_mult    = pinned and 2.90 or 2.15
        kb_mult     = pinned and 1.65 or 1.40
        morale_mult = pinned and 3.90 or 2.55
    elseif angle == "flank" then
        dmg_mult    = pinned and 2.10 or 1.55
        kb_mult     = pinned and 1.45 or 1.25
        morale_mult = pinned and 2.75 or 1.75
    else
        dmg_mult    = 1.00
        kb_mult     = 1.00
        morale_mult = 1.00
    end

    return angle, pinned, dmg_mult * routing_bonus, kb_mult, morale_mult
end

local function collect_living(reg)
    local out = {}
    for _, s in ipairs(reg.soldiers) do
        if s.alive then out[#out + 1] = s end
    end
    return out
end

local function begin_charge(reg, target_reg)
    if reg.charging or reg.routing then return end
    local dx = target_reg.x - reg.x
    local dz = target_reg.z - reg.z
    local len = math.max(0.01, math.sqrt(dx * dx + dz * dz))

    reg.charging        = true
    reg.stance_run      = true
    reg.charge_dir_x    = dx / len
    reg.charge_dir_z    = dz / len
    reg.charge_momentum = math.max(reg.charge_momentum or 0.0, 0.25)

    local hits_per_man = reg.arch.trample_hits or 1
    for _, s in ipairs(reg.soldiers) do
        if s.alive then
            s.trample_hits = hits_per_man
            s.step_delay   = 0.0
        end
    end

    if is_cavalry(reg) then
        sfx.play_horn(0.34)
        sfx.play_pool_3d("gallop", reg.x, reg.y, reg.z, 0.65)
    else
        sfx.play_pool_3d("blade_draw", reg.x, reg.y, reg.z, 0.50)
    end
end

-- Resolves per-soldier physical mass & Hammer-and-Anvil charge impacts
local function resolve_kinetic_collisions(state, attacker, defender, atk_living, def_living)
    local mom = attacker.charge_momentum or 0.0
    if mom < 0.20 then return end

    local atk_cav = is_cavalry(attacker)
    local def_cav = is_cavalry(defender)
    local angle, pinned, dmg_mult, kb_mult, morale_mult = compute_tactical_multipliers(attacker, defender)
    local def_braced_spears = (defender.archetype == "spearman")
                          and (defender.braced or defender.moving_count <= 2)
                          and (angle == "front")
                          and (not pinned)
                          and (not defender.routing)
    local def_charging      = defender.charging or ((defender.charge_timer or 0.0) > 0.0)
    local inspire_mult      = ((attacker.inspire_timer or 0.0) > 0.0) and 1.25 or 1.0

    local atk_mass   = attacker.arch.mass or 1.2
    local def_mass   = def_braced_spears and (defender.arch.braced_mass or 4.8) or (defender.arch.mass or 1.2)
    local mass_ratio = atk_mass / math.max(0.4, def_mass)

    local atk_br = attacker.arch.body_radius or 0.54
    local def_br = defender.arch.body_radius or 0.54
    local col_r  = atk_br + def_br + (atk_cav and 0.44 or 0.28)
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
                        es.slam_cd = 0.50

                        -- CASE 1: CAVALRY FRONTALLY INTO UNPINNED BRACED SPEARS -> IMPALED & RECOILED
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

                        -- CASE 2: CAVALRY VS CAVALRY -> HEAVY GROUNDED CLASH, REAR/FLANK STILL DEVASTATING
                        elseif atk_cav and def_cav then
                            s.trample_hits = 0
                            any_cav_clash  = true

                            local shove_base = (angle == "rear") and 3.6 or ((angle == "flank") and 2.7 or 1.55)
                            local def_shove  = math.min(4.8, shove_base * mass_ratio * kb_mult * (0.65 + mom * 0.45))
                            local atk_recoil = (angle == "front")
                                and ((def_charging and 2.25 or 1.75) / math.max(0.65, mass_ratio))
                                or  0.75

                            regiment.apply_impulse(defender, es, dir_x * def_shove, 0.0, dir_z * def_shove, (angle == "front") and 0.24 or 0.42)
                            regiment.apply_impulse(attacker, s, -dir_x * atk_recoil, 0.0, -dir_z * atk_recoil, 0.22)

                            local raw_dmg = (attacker.arch.attack * 0.65 + (attacker.arch.charge_bonus or 44) * 0.55 * mom) * dmg_mult * inspire_mult
                            local mit     = math.max(0.40, 1.0 - (defender.arch.defense * 0.016))
                            local dmg     = raw_dmg * mit * (0.85 + math.random() * 0.30)
                            regiment.damage_soldier(defender, es, dmg, attacker, { 1.0, 0.84, 0.45 })

                            if angle == "front" and (not defender.routing) and es.alive then
                                local c_bonus = def_charging and ((defender.arch.charge_bonus or 44) * 0.45) or 0.0
                                local c_raw   = defender.arch.attack * 0.55 + c_bonus
                                local c_mit   = math.max(0.40, 1.0 - (attacker.arch.defense * 0.016))
                                regiment.damage_soldier(attacker, s, c_raw * c_mit * (0.85 + math.random() * 0.30), defender, { 1.0, 0.84, 0.45 })
                                es.anim_lock = 0.55
                                regiment.set_soldier_anim(defender, es, "attack", true)
                            end

                            s.anim_lock = 0.55
                            regiment.set_soldier_anim(attacker, s, "attack", true)
                            defender.morale          = math.max(0.0, defender.morale - (2.4 * morale_mult))
                            attacker.charge_momentum = math.max(0.0, attacker.charge_momentum - 0.30)
                            break

                        -- CASE 3: CAVALRY TRAMPLE VS INFANTRY / ARCHERS / FLANKED-OR-REAR SPEARS
                        elseif atk_cav then
                            s.trample_hits = s.trample_hits - 1
                            any_slam       = true

                            local side = (math.random() - 0.5) * 0.82
                            local px = dir_x - dir_z * side
                            local pz = dir_z + dir_x * side
                            local plen = math.max(0.01, math.sqrt(px * px + pz * pz))
                            px, pz = px / plen, pz / plen

                            local launch_spd = math.min(18.5, (5.2 + mom * 6.6) * math.sqrt(mass_ratio * 0.55) * kb_mult)
                            local launch_vy  = math.min(7.6, (2.2 + mom * 2.8) * math.min(1.25, mass_ratio * 0.35) * math.min(1.4, kb_mult))
                            regiment.apply_impulse(defender, es, px * launch_spd, launch_vy, pz * launch_spd, 0.92)

                            local raw_dmg = (attacker.arch.attack * 0.55 + (attacker.arch.charge_bonus or 44) * mom) * dmg_mult * inspire_mult
                            local mit = math.max(0.45, 1.0 - (defender.arch.defense * 0.014))
                            local dmg = raw_dmg * mit * (0.85 + math.random() * 0.35)
                            regiment.damage_soldier(defender, es, dmg, attacker, { 1.0, 0.72, 0.28 })

                            defender.morale = math.max(0.0, defender.morale - (3.4 * morale_mult))
                            if s.trample_hits <= 0 then break end

                        -- CASE 4: INFANTRY SPRINT-CHARGE SLAM (amplified heavily on pinned flank/rear!)
                        else
                            s.trample_hits = 0
                            any_slam       = true

                            local shove_spd = math.min(9.5, (2.6 + mom * 3.4) * mass_ratio * kb_mult)
                            local shove_vy  = def_cav and 0.0 or (1.25 + mom * 0.85) * math.min(1.0, mass_ratio) * math.min(1.35, kb_mult)
                            regiment.apply_impulse(defender, es, dir_x * shove_spd, shove_vy, dir_z * shove_spd, def_cav and 0.14 or 0.40)

                            if angle == "front" and (defender.charging or def_mass >= atk_mass) then
                                regiment.apply_impulse(attacker, s, -dir_x * 1.4, 0.0, -dir_z * 1.4, 0.16)
                            end

                            local raw_dmg = (attacker.arch.attack * 0.45 + (attacker.arch.charge_bonus or 16) * mom) * dmg_mult * inspire_mult
                            local mit = math.max(0.38, 1.0 - (defender.arch.defense * 0.018))
                            local dmg = raw_dmg * mit * (0.85 + math.random() * 0.30)
                            regiment.damage_soldier(defender, es, dmg, attacker, { 1.0, 0.86, 0.48 })

                            s.anim_lock = 0.55
                            regiment.set_soldier_anim(attacker, s, "attack", true)
                            defender.morale = math.max(0.0, defender.morale - (1.8 * morale_mult))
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
            engine.camera.add_shake(pinned and 0.32 or 0.24)
            engine.particles.spawn_smoke(defender.x, defender.y + 0.30, defender.z, 1.15, { 196, 186, 160, 165 })
        end
        if angle == "rear" then
            post_banner(state, pinned and "HAMMER & ANVIL! REAR CAVALRY SHATTER!" or "REAR CAVALRY AMBUSH!", { 255, 108, 74, 255 })
        elseif angle == "flank" then
            post_banner(state, pinned and "HAMMER & ANVIL: CAVALRY FLANK CRUSH!" or "CAVALRY FLANK INTERCEPT!", { 255, 192, 82, 255 })
        else
            post_banner(state, "HEAVY CAVALRY CLASH!", { 248, 214, 92, 255 })
        end
    elseif any_slam then
        if state.impact_sfx_cd <= 0.0 then
            state.impact_sfx_cd = 0.20
            sfx.play_pool_3d("sword_heavy", defender.x, defender.y, defender.z, atk_cav and 0.86 or 0.68)
            sfx.play_pool_3d("shield_thud", defender.x, defender.y, defender.z, atk_cav and 0.78 or 0.70)
            engine.particles.spawn_smoke(defender.x, defender.y + 0.28, defender.z, atk_cav and 1.30 or 0.95, { 196, 186, 158, 175 })
            engine.camera.add_shake((pinned and angle == "rear") and 0.40 or (atk_cav and 0.30 or 0.16))
        end
        if angle == "rear" then
            post_banner(state, pinned and "HAMMER & ANVIL! REAR CHARGE SHATTER!" or "DEVASTATING REAR CHARGE!", { 255, 104, 72, 255 })
        elseif angle == "flank" then
            post_banner(state, pinned and "HAMMER & ANVIL: FLANK CRUSH!" or "FLANK CHARGE SHOCK!", { 255, 188, 78, 255 })
        elseif atk_cav then
            post_banner(state, "HEAVY CAVALRY TRAMPLE IMPACT!", { 248, 214, 92, 255 })
        end
    end
end

-- Drives solid-contact organic melee scrum & ongoing flanking/rear encirclement penalties
local function step_melee_scrum(state, reg, enemy, dt)
    if reg.routing then return end

    local my_living = collect_living(reg)
    local en_living = collect_living(enemy)
    if #my_living == 0 or #en_living == 0 then return end

    if reg.charging or (reg.charge_timer or 0.0) > 0.0 then
        resolve_kinetic_collisions(state, reg, enemy, my_living, en_living)
    end

    local has_terrain = engine.terrain.is_loaded()
    local arch        = reg.arch
    local atk_cav     = is_cavalry(reg)
    local my_br       = arch.body_radius or 0.54
    local en_br       = (enemy.arch and enemy.arch.body_radius) or 0.54
    local contact_min = my_br + en_br + 0.06
    local reach       = math.max(contact_min + 0.55, (arch.range or 1.9) + 0.35)
    local reach2      = reach * reach

    local inspire_spd = ((reg.inspire_timer or 0.0) > 0.0) and 1.15 or 1.0
    local inspire_atk = ((reg.inspire_timer or 0.0) > 0.0) and 1.25 or 1.0
    local press_speed = (atk_cav and (arch.walk_speed * 1.25) or (arch.walk_speed * 1.32)) * inspire_spd
    local charge_spd  = (arch.charge_speed or arch.run_speed) * inspire_spd
    local turn_rate   = arch.turn_rate_deg or 230.0

    local sep_d  = (my_br * 2.0) + 0.24
    local sep_d2 = sep_d * sep_d

    local angle, pinned, dmg_mult, _, morale_mult = compute_tactical_multipliers(reg, enemy)
    local melee_angle_mult = (angle == "rear") and (pinned and 1.95 or 1.60)
                          or ((angle == "flank") and (pinned and 1.55 or 1.30) or 1.0)
    if enemy.routing then melee_angle_mult = melee_angle_mult * 1.45 end

    -- Continuous flank/rear morale erosion while encircling a pinned unit!
    if angle == "rear" then
        enemy.morale = math.max(0.0, enemy.morale - (pinned and 6.8 or 3.8) * dt)
    elseif angle == "flank" then
        enemy.morale = math.max(0.0, enemy.morale - (pinned and 4.0 or 2.0) * dt)
    end

    local charge_add = ((reg.charge_timer or 0.0) > 0.0) and ((arch.charge_bonus or 10) * 0.55 * (reg.charge_momentum or 0.6)) or 0.0
    local anti_cav   = (reg.archetype == "spearman" and is_cavalry(enemy)) and (arch.anti_cav_mult or 2.4) or 1.0

    local ln = #my_living
    for i = 1, ln do
        local s = my_living[i]
        if s.alive then
            s.in_melee = true

            if (s.knocked_t or 0.0) <= 0.0 and (s.air_y or 0.0) <= 0.01 then
                if atk_cav and (s.trample_hits or 0) > 0 and (reg.charge_timer or 0.0) > 0.0 and (reg.charge_momentum or 0.0) > 0.25 then
                    local dx = reg.charge_dir_x
                    local dz = reg.charge_dir_z
                    local spd = charge_spd * (0.65 + 0.35 * reg.charge_momentum)
                    s.x = s.x + dx * spd * dt
                    s.z = s.z + dz * spd * dt
                    s.y = has_terrain and engine.terrain.get_height(s.x, s.z) or 0.0
                    s.yaw_deg = math.deg(math.atan(dx, dz))
                    s.moving = true
                    if s.entity then
                        engine.entity.set_position(s.entity, s.x, s.y, s.z)
                        engine.entity.set_rotation(s.entity, 0.0, s.yaw_deg, 0.0)
                    end
                    regiment.set_soldier_anim(reg, s, "run")
                else
                    local nearest = nil
                    local best_d2 = 1e9
                    for _, es in ipairs(en_living) do
                        if es.alive then
                            local d2 = (es.x - s.x) ^ 2 + (es.z - s.z) ^ 2
                            if d2 < best_d2 then
                                best_d2 = d2
                                nearest = es
                            end
                        end
                    end

                    if nearest then
                        local dx = nearest.x - s.x
                        local dz = nearest.z - s.z
                        local dist = math.max(0.01, math.sqrt(best_d2))
                        local nx, nz = dx / dist, dz / dist
                        local face_yaw = math.deg(math.atan(dx, dz))
                        s.yaw_deg = regiment.step_angle_deg(s.yaw_deg, face_yaw, turn_rate * dt)

                        if best_d2 <= reach2 then
                            s.moving = false
                            if s.entity then
                                engine.entity.set_rotation(s.entity, 0.0, s.yaw_deg, 0.0)
                            end

                            s.attack_cd = s.attack_cd - dt
                            if s.attack_cd <= 0.0 then
                                s.attack_cd = 0.80 + math.random() * 0.48
                                s.anim_lock = 0.62
                                regiment.set_soldier_anim(reg, s, "attack", true)

                                local raw_atk = (arch.attack + charge_add) * anti_cav * melee_angle_mult * inspire_atk
                                local mit     = math.max(0.35, 1.0 - (enemy.arch.defense * 0.018))
                                local dmg     = raw_atk * mit * (0.80 + math.random() * 0.40)
                                regiment.damage_soldier(enemy, nearest, dmg, reg)

                                if state.clash_sfx_cd <= 0.0 then
                                    state.clash_sfx_cd = 0.13 + math.random() * 0.10
                                    local roll = math.random()
                                    if roll < 0.50 then
                                        sfx.play_pool_3d("sword_clash", s.x, s.y, s.z, 0.42)
                                    elseif roll < 0.78 then
                                        sfx.play_pool_3d("shield_thud", s.x, s.y, s.z, 0.40)
                                    else
                                        sfx.play_pool_3d("melee_hit", s.x, s.y, s.z, 0.40)
                                    end
                                end
                            elseif s.anim_lock <= 0.0 then
                                regiment.set_soldier_anim(reg, s, "block")
                            end
                        else
                            local cdx = enemy.x - s.x
                            local cdz = enemy.z - s.z
                            local cdist = math.max(0.01, math.sqrt(cdx * cdx + cdz * cdz))
                            local vx = (nx * 0.76 + (cdx / cdist) * 0.24) * press_speed
                            local vz = (nz * 0.76 + (cdz / cdist) * 0.24) * press_speed

                            local blocked = 0.0
                            for j = 1, ln do
                                if j ~= i then
                                    local o = my_living[j]
                                    if o.alive then
                                        local ox = s.x - o.x
                                        local oz = s.z - o.z
                                        local od2 = ox * ox + oz * oz
                                        if od2 > 0.0001 and od2 < sep_d2 then
                                            local od = math.sqrt(od2)
                                            local push = ((sep_d - od) / sep_d) * press_speed * 1.05
                                            vx = vx + (ox / od) * push
                                            vz = vz + (oz / od) * push
                                            if ((-ox / od) * nx + (-oz / od) * nz) > 0.42 then
                                                blocked = blocked + 1.0
                                            end
                                        end
                                    end
                                end
                            end

                            if blocked > 0.0 then
                                local sign = s.flank_sign or 1.0
                                vx = vx + (-nz * sign) * press_speed * 0.78
                                vz = vz + ( nx * sign) * press_speed * 0.78
                            end

                            local spd = math.sqrt(vx * vx + vz * vz)
                            if spd > press_speed then
                                vx = (vx / spd) * press_speed
                                vz = (vz / spd) * press_speed
                            end

                            local step_cap = math.max(0.0, dist - contact_min)
                            local move_d   = math.min(step_cap, math.sqrt(vx * vx + vz * vz) * dt)
                            local scale_m  = (spd > 0.001) and (move_d / (spd * dt)) or 0.0

                            s.x = s.x + vx * dt * scale_m
                            s.z = s.z + vz * dt * scale_m
                            s.y = has_terrain and engine.terrain.get_height(s.x, s.z) or 0.0
                            s.moving = (move_d > 0.002)

                            if s.entity then
                                engine.entity.set_position(s.entity, s.x, s.y, s.z)
                                engine.entity.set_rotation(s.entity, 0.0, s.yaw_deg, 0.0)
                            end
                            if s.anim_lock <= 0.0 then
                                regiment.set_soldier_anim(reg, s, (dist > 3.5) and "run" or "walk")
                            end
                        end
                    end
                end
            end
        end
    end
end

function M.update(state, regiments, dt)
    if state.banner_time > 0.0 then
        state.banner_time = math.max(0.0, state.banner_time - engine.time.unscaled_dt())
    end
    if dt <= 0.0 then return end
    if state.clash_sfx_cd  > 0.0 then state.clash_sfx_cd  = state.clash_sfx_cd  - dt end
    if state.impact_sfx_cd > 0.0 then state.impact_sfx_cd = state.impact_sfx_cd - dt end

    for _, reg in ipairs(regiments) do
        if (reg.inspire_timer or 0.0) > 0.0 then
            reg.inspire_timer = math.max(0.0, reg.inspire_timer - dt)
        end
        if reg.attack_target and reg.attack_target.alive_count <= 0 then
            reg.attack_target   = nil
            reg.charging        = false
            reg.charge_momentum = 0.0
        end
        if reg.engaged_with and (reg.engaged_with.alive_count <= 0 or reg.engaged_with.routing) then
            reg.engaged_with = nil
            for _, s in ipairs(reg.soldiers) do s.in_melee = false end
        end
    end

    for _, reg in ipairs(regiments) do
        if reg.alive_count > 0 and not reg.routing then
            local best_enemy = nil
            local best_dist  = 1e9
            for _, other in ipairs(regiments) do
                if other.alive_count > 0 and other.faction ~= reg.faction then
                    local d = math.sqrt((other.x - reg.x) ^ 2 + (other.z - reg.z) ^ 2)
                    local engage_r = (reg.half_d + other.half_d) * 0.96 + (is_cavalry(reg) and 3.4 or 2.4)
                    if d <= engage_r and d < best_dist then
                        best_dist  = d
                        best_enemy = other
                    end
                end
            end

            if best_enemy then
                if reg.engaged_with ~= best_enemy then
                    if reg.charging or reg.stance_run then
                        if not reg.charging then
                            begin_charge(reg, best_enemy)
                            reg.charge_momentum = math.max(reg.charge_momentum, 0.45)
                        end
                        reg.charge_timer = is_cavalry(reg) and 1.35 or 0.75
                    end
                    reg.engaged_with = best_enemy
                    -- Keep defender's primary front engagement intact so flanking/rear attackers see defender as PINNED!
                    if (not best_enemy.engaged_with) and (not best_enemy.routing) then
                        best_enemy.engaged_with = reg
                    end
                end

                step_melee_scrum(state, reg, best_enemy, dt)

                if reg.charge_timer <= 0.0 then
                    reg.charging = false
                    reg.charge_momentum = math.max(0.0, (reg.charge_momentum or 0.0) - dt * 1.4)
                else
                    reg.charge_momentum = math.max(0.0, (reg.charge_momentum or 0.0) - dt * 0.55)
                end
            else
                if reg.engaged_with then
                    reg.engaged_with = nil
                    for _, s in ipairs(reg.soldiers) do s.in_melee = false end
                end

                if reg.attack_target and reg.attack_target.alive_count > 0 and reg.archetype ~= "archer" then
                    local tgt = reg.attack_target
                    local dx, dz = tgt.x - reg.x, tgt.z - reg.z
                    local dist = math.sqrt(dx * dx + dz * dz)
                    local c_dist = reg.arch.charge_dist or 15.0

                    if dist <= c_dist and c_dist > 0.0 then
                        begin_charge(reg, tgt)
                        local build_rate = is_cavalry(reg) and 0.62 or 0.85
                        reg.charge_momentum = math.min(1.0, (reg.charge_momentum or 0.0) + dt * build_rate)
                        local len = math.max(0.01, dist)
                        reg.charge_dir_x = dx / len
                        reg.charge_dir_z = dz / len
                    end

                    reg.pursuit_timer = (reg.pursuit_timer or 0.0) - dt
                    if reg.pursuit_timer <= 0.0 then
                        reg.pursuit_timer = 0.28
                        if reg.stance_guard and dist > 18.0 then
                            reg.attack_target   = nil
                            reg.charging        = false
                            reg.charge_momentum = 0.0
                        else
                            local yaw = math.deg(math.atan(dx, dz))
                            local push_through = reg.charging and (is_cavalry(reg) and 4.5 or 1.8) or 0.0
                            local len = math.max(0.01, dist)
                            local tx = tgt.x + (dx / len) * push_through
                            local tz = tgt.z + (dz / len) * push_through
                            regiment.issue_move_order(reg, tx, tz, yaw, reg.cols, reg.charging or reg.stance_run, true)
                        end
                    end
                elseif reg.charging then
                    reg.charging        = false
                    reg.charge_momentum = math.max(0.0, (reg.charge_momentum or 0.0) - dt * 1.2)
                end
            end
        end
    end
end

return M
'@

# =============================================================================
# 4. shared/morale.lua (NEW - Routing, Chain-Rout, General Aura/Death, Rally & Inspire, Victory/Defeat)
# =============================================================================
Write-GameFile -RelPath "shared/morale.lua" -Content @'
-- Production Morale, Routing, General Active Abilities (Rally & Inspire) & Battle Outcome
local regiment = require("shared.regiment")
local sfx      = require("shared.sfx")

local M = {}

function M.new()
    return {
        player_general_fallen = false,
        enemy_general_fallen  = false,
        outcome               = nil,   -- nil | "victory" | "defeat"
        outcome_reason        = "",
        event_text            = "",
        event_color           = { 248, 212, 92, 255 },
        event_time            = 0.0,
        pulse_rings           = {},
    }
end

local function post_event(st, text, color)
    st.event_text  = text
    st.event_color = color or { 248, 212, 92, 255 }
    st.event_time  = 2.6
end

local function begin_rout(st, reg)
    if reg.routing then return end
    reg.routing         = true
    reg.rout_count      = (reg.rout_count or 0) + 1
    reg.shattered       = (reg.rout_count >= 3) or (reg.alive_count <= math.max(2, math.floor(reg.max_count * 0.22)))
    reg.selected        = false
    reg.attack_target   = nil
    reg.engaged_with    = nil
    reg.charging        = false
    reg.charge_momentum = 0.0
    reg.stance_run      = true
    reg.morale_state    = reg.shattered and "SHATTERED" or "ROUTING"

    for _, s in ipairs(reg.soldiers) do
        if s.alive then
            s.in_melee = false
            if s.entity then
                engine.entity.set_tint(s.entity, { 215, 215, 215, 255 })
            end
        end
    end

    local home_z = reg.is_player and 72.0 or -72.0
    local flee_x = math.max(-60.0, math.min(60.0, reg.x + (math.random() - 0.5) * 14.0))
    local yaw    = reg.is_player and 0.0 or 180.0
    regiment.issue_move_order(reg, flee_x, home_z, yaw, reg.cols, true, false)

    if reg.is_player then
        post_event(st, reg.name .. (reg.shattered and " SHATTERED!" or " IS ROUTING!"), { 255, 118, 96, 255 })
    else
        post_event(st, "ENEMY " .. reg.name .. " BROKEN!", { 122, 242, 148, 255 })
    end
end

local function rally_regiment(st, reg)
    if not reg.routing or reg.shattered or reg.alive_count <= 0 then return false end
    reg.routing      = false
    reg.morale       = math.max(reg.morale, 42.0)
    reg.morale_state = "STEADY"
    regiment.halt(reg)

    local tint = reg.is_player
        and (reg.is_general and { 255, 240, 196, 255 } or { 215, 232, 255, 255 })
        or  (reg.is_general and { 255, 188, 176, 255 } or { 255, 208, 204, 255 })
    for _, s in ipairs(reg.soldiers) do
        if s.alive and s.entity then
            engine.entity.set_tint(s.entity, tint)
        end
    end
    post_event(st, reg.name .. " RALLIED!", { 248, 224, 108, 255 })
    return true
end

-- Triggers General active abilities ("rally" or "inspire") with real cooldowns & aura pulse
function M.trigger_ability(st, gen_reg, ability_id, regiments)
    if not st or not gen_reg or not gen_reg.is_general or gen_reg.alive_count <= 0 or gen_reg.routing then
        return false
    end
    if not gen_reg.abilities then return false end

    local ab = nil
    for _, item in ipairs(gen_reg.abilities) do
        if item.id == ability_id then ab = item; break end
    end
    if not ab or (ab.timer or 0.0) > 0.0 then return false end

    ab.timer = ab.cooldown
    local radius = (ability_id == "rally") and 28.0 or (gen_reg.aura_radius + 6.0)
    local r2 = radius * radius

    if ability_id == "rally" then
        local rallied_n = 0
        for _, r in ipairs(regiments) do
            if r.alive_count > 0 and r.faction == gen_reg.faction then
                local d2 = (r.x - gen_reg.x) ^ 2 + (r.z - gen_reg.z) ^ 2
                if d2 <= r2 then
                    r.morale = math.min(r.max_morale, r.morale + 38.0)
                    if r.routing and not r.shattered then
                        if rally_regiment(st, r) then rallied_n = rallied_n + 1 end
                    end
                end
            end
        end
        st.pulse_rings[#st.pulse_rings + 1] = {
            x = gen_reg.x, z = gen_reg.z, max_r = radius, age = 0.0, ttl = 1.1,
            r = 250, g = 216, b = 92,
        }
        sfx.play_horn(0.60)
        post_event(st,
            gen_reg.name .. ": RALLY THE LINE!" .. (rallied_n > 0 and (" (" .. rallied_n .. " rallied)") or ""),
            { 252, 224, 96, 255 }
        )
        return true
    elseif ability_id == "inspire" then
        for _, r in ipairs(regiments) do
            if r.alive_count > 0 and r.faction == gen_reg.faction and not r.routing then
                local d2 = (r.x - gen_reg.x) ^ 2 + (r.z - gen_reg.z) ^ 2
                if d2 <= r2 then
                    r.inspire_timer = 15.0
                    r.morale = math.min(r.max_morale, r.morale + 18.0)
                end
            end
        end
        st.pulse_rings[#st.pulse_rings + 1] = {
            x = gen_reg.x, z = gen_reg.z, max_r = radius, age = 0.0, ttl = 1.1,
            r = 122, g = 228, b = 255,
        }
        sfx.play_horn(0.55)
        post_event(st, gen_reg.name .. ": INSPIRE! (+25% ATTACK / +15% SPEED)", { 132, 232, 255, 255 })
        return true
    end
    return false
end

function M.update(st, regiments, dt)
    local dt_u = engine.time.unscaled_dt()
    if st.event_time > 0.0 then
        st.event_time = math.max(0.0, st.event_time - dt_u)
    end

    for i = #st.pulse_rings, 1, -1 do
        local p = st.pulse_rings[i]
        p.age = p.age + dt_u
        if p.age >= p.ttl then table.remove(st.pulse_rings, i) end
    end

    if dt <= 0.0 then return end

    -- 1. Locate living Generals & check for General death shock
    local p_gen, e_gen = nil, nil
    for _, r in ipairs(regiments) do
        if r.is_general then
            if r.is_player then
                if r.alive_count > 0 and not r.routing then
                    p_gen = r
                elseif r.alive_count == 0 and not st.player_general_fallen then
                    st.player_general_fallen = true
                    for _, ally in ipairs(regiments) do
                        if ally.is_player and ally.alive_count > 0 then
                            ally.morale = math.max(0.0, ally.morale - 28.0)
                        end
                    end
                    sfx.play_horn(0.65)
                    post_event(st, "OUR GENERAL HAS FALLEN! MORALE PLUNGING!", { 255, 86, 76, 255 })
                end
            else
                if r.alive_count > 0 and not r.routing then
                    e_gen = r
                elseif r.alive_count == 0 and not st.enemy_general_fallen then
                    st.enemy_general_fallen = true
                    for _, foe in ipairs(regiments) do
                        if (not foe.is_player) and foe.alive_count > 0 then
                            foe.morale = math.max(0.0, foe.morale - 28.0)
                        end
                    end
                    sfx.play_horn(0.65)
                    post_event(st, "ENEMY WARLORD SLAIN! THEIR LINE WAVERS!", { 252, 218, 86, 255 })
                end
            end
        end
    end

    -- 2. Update every regiment's morale, routing flight & natural recovery
    local p_fighting, e_fighting = 0, 0

    for _, reg in ipairs(regiments) do
        if reg.alive_count > 0 then
            local my_gen = reg.is_player and p_gen or e_gen
            local in_gen_aura = false
            if my_gen and my_gen ~= reg then
                local ar = my_gen.aura_radius or 18.0
                if ((reg.x - my_gen.x) ^ 2 + (reg.z - my_gen.z) ^ 2) <= (ar * ar) then
                    in_gen_aura = true
                end
            end

            local delta = 0.0
            local loss_ratio = 1.0 - (reg.alive_count / math.max(1, reg.max_count))
            if loss_ratio > 0.55 then
                delta = delta - (loss_ratio - 0.50) * 6.0
            end

            -- Chain-rout check: nearby routing allies sap morale
            for _, other in ipairs(regiments) do
                if other ~= reg and other.faction == reg.faction and other.routing and other.alive_count > 0 then
                    local d2 = (other.x - reg.x) ^ 2 + (other.z - reg.z) ^ 2
                    if d2 <= (16.0 * 16.0) then
                        delta = delta - 2.6
                    end
                end
            end

            -- General aura steadies the line; disengaged units slowly recover
            if in_gen_aura then
                delta = delta + 3.2
            end
            if not reg.engaged_with then
                delta = delta + (reg.routing and 2.4 or 2.8)
            end

            reg.morale = math.max(0.0, math.min(reg.max_morale, reg.morale + delta * dt))

            if reg.routing then
                -- Keep routing men sprinting toward home edge; flee off map past |z| > 64
                if (reg.is_player and reg.z >= 64.0) or ((not reg.is_player) and reg.z <= -64.0) then
                    reg.fled_off_map = true
                    reg.alive_count  = 0
                    reg.selected     = false
                    for _, s in ipairs(reg.soldiers) do
                        if s.alive then
                            s.alive = false
                            if s.entity then engine.entity.set_flags(s.entity, 0) end
                        end
                    end
                    if reg.banner_entity then engine.entity.set_flags(reg.banner_entity, 0) end
                else
                    -- Re-issue flee waypoint if order finished before map edge
                    if not reg.order.active then
                        local home_z = reg.is_player and 72.0 or -72.0
                        regiment.issue_move_order(reg, reg.x, home_z, reg.is_player and 0.0 or 180.0, reg.cols, true, false)
                    end
                    -- Natural rally if far from danger and not shattered
                    if (not reg.shattered) and reg.morale >= 44.0 then
                        rally_regiment(st, reg)
                    end
                end
            else
                if reg.morale <= 12.0 then
                    begin_rout(st, reg)
                elseif reg.morale <= 32.0 then
                    reg.morale_state = "WAVERING"
                elseif reg.morale <= 60.0 then
                    reg.morale_state = "SHAKEN"
                else
                    reg.morale_state = ((reg.inspire_timer or 0.0) > 0.0) and "INSPIRED" or "STEADY"
                end
            end

            if reg.alive_count > 0 and not reg.routing then
                if reg.is_player then p_fighting = p_fighting + 1
                else e_fighting = e_fighting + 1 end
            end
        end
    end

    -- 3. Victory / Defeat detection
    if not st.outcome then
        if e_fighting == 0 and p_fighting > 0 then
            st.outcome        = "victory"
            st.outcome_reason = "All enemy regiments have been routed or destroyed."
            sfx.play_horn(0.75)
        elseif p_fighting == 0 and e_fighting > 0 then
            st.outcome        = "defeat"
            st.outcome_reason = "Your army has broken from the field."
            sfx.play_horn(0.65)
        end
    end
end

function M.draw_overlays(st)
    for _, p in ipairs(st.pulse_rings) do
        local t = p.age / math.max(0.01, p.ttl)
        local r = 2.0 + t * p.max_r
        local a = math.floor((1.0 - t) * 225)
        engine.tactical.ring(p.x, p.z, r, {
            thickness = 0.42,
            color     = { p.r, p.g, p.b, a },
            segments  = 36,
            y_offset  = 0.16,
        })
    end
end

return M
'@

# =============================================================================
# 5. shared/skirmish_ai.lua (NEW - Tactical Skirmish AI with Hammer & Anvil Flanking)
# =============================================================================
Write-GameFile -RelPath "shared/skirmish_ai.lua" -Content @'
-- Tactical Skirmish AI Opponent
-- Coordinates infantry pinning, spear anti-cav defense, archer focus-fire,
-- cavalry Hammer & Anvil flank/rear charges, and General Rally/Inspire abilities.
local regiment = require("shared.regiment")
local morale   = require("shared.morale")

local M = {}

function M.new()
    return {
        think_cd = 0.65,
    }
end

local function dist_xz(ax, az, bx, bz)
    return math.sqrt((ax - bx) ^ 2 + (az - bz) ^ 2)
end

local function find_nearest_player(reg, players, filter_fn)
    local best, best_d = nil, 1e9
    for _, p in ipairs(players) do
        if p.alive_count > 0 and (not p.routing) and ((not filter_fn) or filter_fn(p)) then
            local d = dist_xz(reg.x, reg.z, p.x, p.z)
            if d < best_d then
                best_d = d
                best   = p
            end
        end
    end
    return best, best_d
end

function M.update(ai, regiments, morale_st, dt)
    if dt <= 0.0 then return end
    ai.think_cd = ai.think_cd - dt
    if ai.think_cd > 0.0 then return end
    ai.think_cd = 0.90

    local players, enemies = {}, {}
    for _, r in ipairs(regiments) do
        if r.alive_count > 0 and not r.routing then
            if r.is_player then players[#players + 1] = r
            else enemies[#enemies + 1] = r end
        end
    end
    if #players == 0 or #enemies == 0 then return end

    -- Compute enemy frontline center so General stays safely behind the shield wall
    local line_x, line_z, line_n = 0.0, 0.0, 0
    for _, e in ipairs(enemies) do
        if e.archetype == "swordsman" or e.archetype == "spearman" then
            line_x = line_x + e.x
            line_z = line_z + e.z
            line_n = line_n + 1
        end
    end
    if line_n > 0 then
        line_x = line_x / line_n
        line_z = line_z / line_n
    end

    for _, e in ipairs(enemies) do
        if not e.engaged_with then
            -- 1. SWORDSMEN: Advance and pin player frontline infantry
            if e.archetype == "swordsman" then
                local tgt = find_nearest_player(e, players, function(p)
                    return p.archetype == "swordsman" or p.archetype == "spearman"
                end) or find_nearest_player(e, players)
                if tgt then
                    regiment.issue_attack_order(e, tgt, false)
                end

            -- 2. SPEARMEN: Guard flanks against player cavalry; halt & brace when knights approach!
            elseif e.archetype == "spearman" then
                local cav, cav_d = find_nearest_player(e, players, function(p)
                    return p.archetype == "cavalry" or p.archetype == "general"
                end)
                if cav and cav_d < 30.0 then
                    local yaw = math.deg(math.atan(cav.x - e.x, cav.z - e.z))
                    if cav_d < 20.0 then
                        -- Stand fast and face incoming horses to trigger Braced Spear Wall!
                        regiment.issue_move_order(e, e.x, e.z, yaw, e.cols, false, false)
                    else
                        local mx = e.x + (cav.x - e.x) * 0.35
                        local mz = e.z + (cav.z - e.z) * 0.35
                        regiment.issue_move_order(e, mx, mz, yaw, e.cols, false, false)
                    end
                else
                    local tgt = find_nearest_player(e, players)
                    if tgt then regiment.issue_attack_order(e, tgt, false) end
                end

            -- 3. ARCHERS: Focus-fire player archers or nearest infantry at optimal range
            elseif e.archetype == "archer" then
                e.stance_fire     = true
                e.stance_skirmish = true
                local tgt, d = find_nearest_player(e, players, function(p) return p.archetype == "archer" end)
                if not tgt or d > 36.0 then
                    tgt, d = find_nearest_player(e, players)
                end
                if tgt then
                    if d <= (e.arch.range or 34.0) * 0.94 then
                        e.attack_target = tgt
                        local yaw = math.deg(math.atan(tgt.x - e.x, tgt.z - e.z))
                        if math.abs(regiment.wrap_angle_deg(yaw - e.yaw_deg)) > 20.0 then
                            regiment.issue_move_order(e, e.x, e.z, yaw, e.cols, false, true)
                        end
                    else
                        regiment.issue_attack_order(e, tgt, false)
                    end
                end

            -- 4. CAVALRY: Hammer & Anvil! Swing behind pinned player infantry, or raid archers
            elseif e.archetype == "cavalry" then
                local pinned_tgt = find_nearest_player(e, players, function(p)
                    return (p.engaged_with ~= nil) and (p.archetype ~= "spearman")
                end)
                if pinned_tgt then
                    -- Plot a wide rear staging point behind the pinned player unit before charging home
                    local rad = math.rad(pinned_tgt.yaw_deg)
                    local back_x = pinned_tgt.x - math.sin(rad) * 11.0
                    local back_z = pinned_tgt.z - math.cos(rad) * 11.0
                    local d_back = dist_xz(e.x, e.z, back_x, back_z)
                    local d_tgt  = dist_xz(e.x, e.z, pinned_tgt.x, pinned_tgt.z)
                    if d_back < 10.0 or d_tgt < 14.0 then
                        regiment.issue_attack_order(e, pinned_tgt, true)
                    else
                        local yaw = math.deg(math.atan(back_x - e.x, back_z - e.z))
                        regiment.issue_move_order(e, back_x, back_z, yaw, e.cols, true, false)
                    end
                else
                    local archers = find_nearest_player(e, players, function(p) return p.archetype == "archer" end)
                    local tgt = archers or find_nearest_player(e, players, function(p) return p.archetype ~= "spearman" end) or find_nearest_player(e, players)
                    if tgt then
                        regiment.issue_attack_order(e, tgt, true)
                    end
                end

            -- 5. ENEMY GENERAL: Maintain aura behind line; fire Rally/Inspire; counter-charge when needed
            elseif e.is_general then
                local any_wavering = false
                local any_clashing = false
                for _, ally in ipairs(enemies) do
                    if ally.morale < 45.0 then any_wavering = true end
                    if ally.engaged_with  then any_clashing = true end
                end
                if morale_st then
                    if any_wavering then morale.trigger_ability(morale_st, e, "rally", regiments) end
                    if any_clashing then morale.trigger_ability(morale_st, e, "inspire", regiments) end
                end

                if line_n > 0 then
                    local gx = line_x
                    local gz = line_z - 12.0
                    if dist_xz(e.x, e.z, gx, gz) > 6.0 then
                        regiment.issue_move_order(e, gx, gz, 0.0, e.cols, false, false)
                    end
                else
                    local tgt = find_nearest_player(e, players)
                    if tgt then regiment.issue_attack_order(e, tgt, true) end
                end
            end
        end
    end
end

return M
'@

# =============================================================================
# 6. shared/battle_hud.lua (wire real General Rally/Inspire buttons + Morale state + Battle Outcome Modal)
# =============================================================================
Write-GameFile -RelPath "shared/battle_hud.lua" -Content @'
-- Production Total War Battle HUD (100% Asset-Driven Sprite UI)
-- Includes: Balance of Power + Speed Controls, Clickable Minimap + Bird's-Eye & Marker tools,
-- Elevating Unit Cards (double-click jump), Hideable Unit Stats Panel with live General Rally/Inspire,
-- Stance Tray, and Victory/Defeat Summary Modal.
local tuning        = require("shared.tuning")
local ui_skin       = require("shared.ui_skin")
local sfx           = require("shared.sfx")
local regiment      = require("shared.regiment")
local selection     = require("shared.selection")
local orders        = require("shared.orders")
local battlefield   = require("shared.battlefield")
local tactical_draw = require("shared.tactical_draw")
local morale_mod    = require("shared.morale")

local M = {}

function M.new()
    return {
        hud_rects            = {},
        speed_scale          = 1.0,
        last_nonzero_scale   = 1.0,
        last_card_click_id   = nil,
        last_card_click_time = -10.0,
        minimap_dragging     = false,
        show_stats_panel     = true,
    }
end

function M.is_mouse_over_hud(hud)
    for _, r in ipairs(hud.hud_rects) do
        if engine.ui.is_hovered(r) then
            return true
        end
    end
    return hud.minimap_dragging
end

function M.set_speed(hud, scale)
    if scale > 0.01 then
        hud.last_nonzero_scale = scale
    end
    hud.speed_scale = scale
    engine.time.set_scale(scale)
end

function M.toggle_pause(hud)
    if hud.speed_scale <= 0.01 then
        M.set_speed(hud, hud.last_nonzero_scale or 1.0)
    else
        M.set_speed(hud, 0.0)
    end
    sfx.play_ui("ui_switch", 0.48)
end

function M.toggle_birdseye()
    local rts = engine.camera.get_rts()
    if battlefield.is_birdseye(rts) then
        engine.camera.set_rts({ altitude = tuning.camera_battle.tactical_altitude })
    else
        engine.camera.set_rts({ altitude = tuning.camera_battle.birdseye_altitude })
    end
    sfx.play_ui("ui_switch", 0.45)
end

local function compute_balance(regiments)
    local p_men, e_men = 0, 0
    local p_pwr, e_pwr = 0.0, 0.0
    for _, r in ipairs(regiments) do
        if r.alive_count > 0 then
            local w = (r.archetype == "general") and 2.8 or ((r.archetype == "cavalry") and 2.2 or 1.0)
            local rout_mult = r.routing and 0.25 or 1.0
            local pwr = r.alive_count * w * rout_mult * (0.4 + 0.6 * regiment.get_hp_ratio(r))
            if r.is_player then
                p_men = p_men + r.alive_count
                p_pwr = p_pwr + pwr
            else
                e_men = e_men + r.alive_count
                e_pwr = e_pwr + pwr
            end
        end
    end
    local total = p_pwr + e_pwr
    local ratio = (total > 0.001) and (p_pwr / total) or 0.5
    return ratio, p_men, e_men
end

function M.draw_top_bar(hud, regiments, order_state, deploy_opts)
    local ratio, p_men, e_men = compute_balance(regiments)
    local deploying = deploy_opts and deploy_opts.active

    local bar_w, bar_h = 430, 76
    local box = engine.ui.anchor_rect("top_center", 0, 10, bar_w, bar_h)
    hud.hud_rects[#hud.hud_rects + 1] = box
    engine.ui.panel(box)

    local bp = { x = box.x + 18, y = box.y + 11, w = bar_w - 36, h = 16 }
    engine.ui.panel(bp, { tint = { 185, 170, 140, 255 } })
    local inner_x = bp.x + 3
    local inner_y = bp.y + 3
    local inner_w = bp.w - 6
    local inner_h = bp.h - 6
    local split_w = math.floor(inner_w * ratio + 0.5)
    if ui_skin.tex.bar_fill then
        if split_w > 1 then
            engine.ui.image(ui_skin.tex.bar_fill, { x = inner_x, y = inner_y, w = split_w, h = inner_h }, tuning.colors.player_primary)
        end
        if inner_w - split_w > 1 then
            engine.ui.image(ui_skin.tex.bar_fill, { x = inner_x + split_w, y = inner_y, w = inner_w - split_w, h = inner_h }, tuning.colors.enemy_primary)
        end
        engine.ui.image(ui_skin.tex.bar_fill, { x = inner_x + split_w - 1, y = inner_y - 1, w = 3, h = inner_h + 2 }, tuning.colors.gold)
    end

    engine.ui.label("BLUE  " .. tostring(p_men), bp.x + 4, bp.y + 18, 12, { 155, 208, 255, 255 }, "left", ui_skin.fonts.header)
    engine.ui.label(tostring(e_men) .. "  RED",  bp.x + bp.w - 4, bp.y + 18, 12, { 255, 152, 148, 255 }, "right", ui_skin.fonts.header)

    if deploying then
        local start_r = { x = box.x + (bar_w - 190) * 0.5, y = box.y + 37, w = 190, h = 30 }
        if engine.ui.button(start_r, "START BATTLE", { font = ui_skin.fonts.header }) then
            if deploy_opts.on_start then deploy_opts.on_start() end
        end
    else
        local speeds = {
            { label = "II",   val = 0.0 },
            { label = "0.5x", val = 0.5 },
            { label = "1x",   val = 1.0 },
            { label = "2x",   val = 2.0 },
        }
        local bw, bh, gap = 54, 26, 6
        local total_bw = #speeds * bw + (#speeds - 1) * gap
        local sx = box.x + (bar_w - total_bw) * 0.5
        local sy = box.y + 39

        for i, sp in ipairs(speeds) do
            local r = { x = sx + (i - 1) * (bw + gap), y = sy, w = bw, h = bh }
            local active = (math.abs(hud.speed_scale - sp.val) < 0.05)
            local lbl = active and ("[" .. sp.label .. "]") or sp.label
            if engine.ui.button(r, lbl, { font = ui_skin.fonts.header }) then
                M.set_speed(hud, sp.val)
                sfx.play_ui("ui_switch", 0.48)
            end
        end
    end

    if order_state and order_state.order_status_time > 0.0 and order_state.order_status_text ~= "" then
        local vw = engine.ui.virtual_size()
        engine.ui.label(order_state.order_status_text, vw * 0.5, box.y + bar_h + 6, 15,
                        tuning.colors.gold, "center", ui_skin.fonts.header)
    end
end

function M.draw_minimap(hud, regiments, selected, order_state, draw_state, deploy_opts)
    local map_sz = 166
    local frame_w, frame_h = map_sz + 20, map_sz + 74
    local box = engine.ui.anchor_rect("top_right", 12, 10, frame_w, frame_h)
    hud.hud_rects[#hud.hud_rects + 1] = box
    engine.ui.panel(box)

    local rts = engine.camera.get_rts()
    local is_be = battlefield.is_birdseye(rts)
    engine.ui.label(is_be and "BIRD'S-EYE PLAN" or "TACTICAL MAP",
                    box.x + frame_w * 0.5, box.y + 7, 12, tuning.colors.gold, "center", ui_skin.fonts.header)

    local inner = { x = box.x + 10, y = box.y + 26, w = map_sz, h = map_sz }
    local fill_tex = ui_skin.tex.bar_fill

    if fill_tex then
        engine.ui.image(fill_tex, inner, { 52, 66, 44, 240 })
        engine.ui.image(fill_tex, { x = inner.x + map_sz * 0.5, y = inner.y, w = 1, h = map_sz }, { 195, 185, 145, 45 })
        engine.ui.image(fill_tex, { x = inner.x, y = inner.y + map_sz * 0.5, w = map_sz, h = 1 }, { 195, 185, 145, 45 })
    end

    if ui_skin.tex.compass_rose then
        engine.ui.image(ui_skin.tex.compass_rose, { x = inner.x + map_sz - 28, y = inner.y + 4, w = 24, h = 24 }, { 255, 240, 200, 120 })
    end

    local size_x = tuning.battlefield.size_x
    local size_z = tuning.battlefield.size_z

    local function world_to_map(wx, wz)
        local nx = math.max(0.02, math.min(0.98, (wx / size_x) + 0.5))
        local nz = math.max(0.02, math.min(0.98, (wz / size_z) + 0.5))
        return inner.x + nx * inner.w, inner.y + nz * inner.h
    end

    local function map_to_world(vmx, vmy)
        local nx = math.max(0.0, math.min(1.0, (vmx - inner.x) / inner.w))
        local nz = math.max(0.0, math.min(1.0, (vmy - inner.y) / inner.h))
        return (nx - 0.5) * size_x, (nz - 0.5) * size_z
    end

    if fill_tex then
        for _, reg in ipairs(regiments) do
            if reg.alive_count > 0 then
                local px, py = world_to_map(reg.x, reg.z)
                local col = reg.routing and { 235, 235, 235, 235 }
                         or (reg.is_player
                             and (reg.selected and { 255, 224, 92, 255 }
                                  or (reg.is_general and { 248, 204, 72, 255 } or { 72, 152, 248, 245 }))
                             or  { 226, 66, 62, 245 })
                local pw = reg.is_general and 10 or 8
                local ph = reg.is_general and 7 or 5
                engine.ui.image(fill_tex, { x = px - pw * 0.5, y = py - ph * 0.5, w = pw, h = ph }, col)
            end
        end

        local tx, _, tz = engine.camera.get_target()
        local cx, cy = world_to_map(tx, tz)
        local box_s = math.min(map_sz - 6, 12 + (rts.zoom_t or 0.3) * 34)
        engine.ui.image(fill_tex, { x = cx - box_s * 0.5, y = cy - box_s * 0.5, w = box_s, h = 1.5 }, tuning.colors.parchment)
        engine.ui.image(fill_tex, { x = cx - box_s * 0.5, y = cy + box_s * 0.5, w = box_s, h = 1.5 }, tuning.colors.parchment)
        engine.ui.image(fill_tex, { x = cx - box_s * 0.5, y = cy - box_s * 0.5, w = 1.5, h = box_s }, tuning.colors.parchment)
        engine.ui.image(fill_tex, { x = cx + box_s * 0.5, y = cy - box_s * 0.5, w = 1.5, h = box_s }, tuning.colors.parchment)
    end

    local btn_y = inner.y + map_sz + 8
    local be_rect = { x = box.x + 10, y = btn_y, w = 80, h = 28 }
    if engine.ui.button(be_rect, is_be and "[V] Close" or "[V] Map", { font = ui_skin.fonts.header }) then
        M.toggle_birdseye()
    end

    if draw_state then
        local mk_rect = { x = box.x + 96, y = btn_y, w = 80, h = 28 }
        local mk_lbl  = draw_state.enabled and "[M] Draw*" or "[M] Draw"
        if engine.ui.button(mk_rect, mk_lbl, { font = ui_skin.fonts.header }) then
            tactical_draw.toggle(draw_state)
        end
    end

    local hovered = engine.ui.is_hovered(inner)
    local sc = engine.ui.scale()
    if sc <= 0.001 then sc = 1.0 end
    local mx, my = engine.input.mouse_pos()
    local vmx, vmy = mx / sc, my / sc

    if hovered and engine.input.is_pressed("lmb") then
        hud.minimap_dragging = true
    end
    if hud.minimap_dragging then
        if engine.input.is_down("lmb") then
            local wx, wz = map_to_world(vmx, vmy)
            engine.camera.jump_to(wx, wz, false)
        else
            hud.minimap_dragging = false
        end
    elseif hovered and engine.input.is_pressed("rmb") and selected and #selected > 0 and order_state then
        local wx, wz = map_to_world(vmx, vmy)
        orders.issue_quick_move(order_state, selected, wx, wz, nil, deploy_opts)
    end
end

function M.draw_unit_card_strip(hud, regiments)
    local player_regs = {}
    for _, reg in ipairs(regiments) do
        if reg.is_player then player_regs[#player_regs + 1] = reg end
    end
    if #player_regs == 0 then return end

    local card_w, card_h, gap = 78, 110, 7
    local strip_w = #player_regs * card_w + math.max(0, #player_regs - 1) * gap + 22
    local tray = engine.ui.anchor_rect("bottom_center", 0, 10, strip_w, card_h + 20)
    hud.hud_rects[#hud.hud_rects + 1] = tray
    engine.ui.panel(tray)

    local shift_down = engine.input.is_down("shift")
    local ctrl_down  = engine.input.is_down("ctrl")
    local now        = engine.time.unscaled_elapsed()

    for i, reg in ipairs(player_regs) do
        local cr = {
            x = tray.x + 11 + (i - 1) * (card_w + gap),
            y = tray.y + 10,
            w = card_w,
            h = card_h,
        }
        local badge = reg.routing and "FLEE" or (reg.is_general and "GEN" or (reg.control_group and tostring(reg.control_group) or ""))
        local clicked, hovered = engine.ui.unit_card(cr, {
            portrait     = ui_skin.get_icon(reg.arch.portrait_key),
            label        = badge,
            count_text   = tostring(reg.alive_count),
            hp           = regiment.get_hp_ratio(reg),
            morale       = reg.morale / math.max(1, reg.max_morale),
            hp_color     = tuning.colors.hp_green,
            morale_color = reg.routing and { 255, 96, 86, 255 } or tuning.colors.morale_gold,
            accent       = reg.is_general and tuning.colors.gold or tuning.colors.player_primary,
            selected     = reg.selected,
            routing      = reg.routing,
            enabled      = (reg.alive_count > 0 and not reg.routing),
            font         = ui_skin.fonts.header,
        })

        if hovered then reg.hovered = true end

        if clicked and not reg.routing then
            local is_double = (hud.last_card_click_id == reg.id) and ((now - hud.last_card_click_time) <= 0.36)
            if is_double then
                if not shift_down then selection.clear_selection(regiments) end
                reg.selected = true
                engine.camera.jump_to(reg.x, reg.z, false)
                sfx.play_ui("ui_order", 0.55)
                hud.last_card_click_id = nil
            else
                if ctrl_down then
                    selection.select_same_type(regiments, reg.archetype, shift_down)
                    sfx.play_ui("ui_switch", 0.55)
                elseif shift_down then
                    reg.selected = not reg.selected
                    sfx.play_ui("ui_click", 0.45)
                else
                    selection.clear_selection(regiments)
                    reg.selected = true
                    sfx.play_ui("ui_click", 0.48)
                end
                hud.last_card_click_id   = reg.id
                hud.last_card_click_time = now
            end
        end
    end
end

function M.draw_unit_stats_panel(hud, regiments, selected, hovered_reg, morale_st)
    local focus = (selected and selected[1]) or hovered_reg
    local panel_w = 310

    if not hud.show_stats_panel then
        local tab = engine.ui.anchor_rect("bottom_left", 12, 112, 134, 30)
        hud.hud_rects[#hud.hud_rects + 1] = tab
        if engine.ui.button(tab, "[I] Show Stats", { font = ui_skin.fonts.header }) then
            hud.show_stats_panel = true
            sfx.play_ui("ui_switch", 0.45)
        end
        return
    end

    if not focus then return end

    local arch    = focus.arch
    local is_gen  = focus.is_general
    local panel_h = is_gen and 236 or 194
    local box     = engine.ui.anchor_rect("bottom_left", 12, 112, panel_w, panel_h)
    hud.hud_rects[#hud.hud_rects + 1] = box
    engine.ui.panel(box)

    local title = focus.name .. (is_gen and "  [GENERAL]" or "")
    engine.ui.label(title, box.x + 14, box.y + 10, 14,
                    is_gen and tuning.colors.gold or tuning.colors.parchment,
                    "left", ui_skin.fonts.header)

    local hide_r = { x = box.x + panel_w - 64, y = box.y + 8, w = 52, h = 22 }
    if engine.ui.button(hide_r, "Hide", { font = ui_skin.fonts.header }) then
        hud.show_stats_panel = false
        sfx.play_ui("ui_switch", 0.45)
    end

    local portrait = ui_skin.get_icon(arch.portrait_key)
    if portrait then
        engine.ui.image(portrait, { x = box.x + 14, y = box.y + 36, w = 58, h = 68 }, { 255, 255, 255, 255 })
    end

    local bx = box.x + 82
    local bw = panel_w - 96
    engine.ui.label(string.format("%s  |  Men: %d/%d  Kills: %d", arch.short, focus.alive_count, focus.max_count, focus.kills or 0),
                    bx, box.y + 36, 12, tuning.colors.gold_soft, "left", ui_skin.fonts.body)

    local hp_r  = regiment.get_hp_ratio(focus)
    local mor_r = focus.morale / math.max(1, focus.max_morale)
    local m_lbl = focus.morale_state or "STEADY"
    engine.ui.progress_bar({ x = bx, y = box.y + 58, w = bw, h = 16 }, hp_r, {
        fill_color = tuning.colors.hp_green,
        text       = string.format("HP  %d%%", math.floor(hp_r * 100 + 0.5)),
        font       = ui_skin.fonts.header,
    })
    engine.ui.progress_bar({ x = bx, y = box.y + 80, w = bw, h = 16 }, mor_r, {
        fill_color = focus.routing and { 242, 82, 76, 255 } or tuning.colors.morale_gold,
        text       = string.format("%s  (%d)", m_lbl, math.floor(focus.morale + 0.5)),
        font       = ui_skin.fonts.header,
    })

    local sy = box.y + 114
    local col2 = box.x + 162
    engine.ui.label("Attack:  " .. tostring(arch.attack),   box.x + 16, sy,      14, tuning.colors.parchment, "left", ui_skin.fonts.body)
    engine.ui.label("Defense: " .. tostring(arch.defense),  col2,       sy,      14, tuning.colors.parchment, "left", ui_skin.fonts.body)
    engine.ui.label(string.format("Speed:   %.1f / %.1f", arch.walk_speed, arch.run_speed),
                    box.x + 16, sy + 22, 14, tuning.colors.parchment, "left", ui_skin.fonts.body)
    local bonus_txt = arch.anti_cav_mult and ("Anti-Cav: x" .. tostring(arch.anti_cav_mult))
                   or ((arch.range and arch.range > 5.0) and ("Range:   " .. tostring(arch.range) .. "m")
                   or (string.format("Chg:+%d  M:%.1f", arch.charge_bonus or 0, arch.mass or 1.0)))
    engine.ui.label(bonus_txt, col2, sy + 22, 13, tuning.colors.gold_soft, "left", ui_skin.fonts.body)

    local stance_str = (focus.stance_run and "Run" or "Walk")
                    .. (focus.stance_guard and " | Guard" or "")
                    .. (focus.archetype == "archer" and (focus.stance_fire and " | Fire" or " | Hold Fire") or "")
    engine.ui.label("Stance:  " .. stance_str, box.x + 16, sy + 46, 13, tuning.colors.parchment, "left", ui_skin.fonts.body)

    -- Live General Abilities (Rally + Inspire) with real cooldowns
    if is_gen and focus.abilities and focus.is_player then
        engine.ui.label(string.format("Command Aura: %.0fm   |   Active Abilities:", focus.aura_radius),
                        box.x + 16, sy + 72, 12, tuning.colors.gold, "left", ui_skin.fonts.body)
        local aw = 132
        for idx, ab in ipairs(focus.abilities) do
            local ready = ((ab.timer or 0.0) <= 0.0) and (not focus.routing)
            local lbl = ready and ab.name or string.format("%s (%ds)", ab.name, math.ceil(ab.timer))
            local ar = { x = box.x + 16 + (idx - 1) * (aw + 12), y = sy + 92, w = aw, h = 24 }
            if engine.ui.button(ar, lbl, { enabled = ready, font = ui_skin.fonts.header }) then
                if morale_st then
                    morale_mod.trigger_ability(morale_st, focus, ab.id, regiments)
                else
                    sfx.play_horn(0.45)
                end
            end
        end
    end
end

function M.draw_stance_tray(hud, selected, order_state)
    local has_sel = (selected and #selected > 0)
    local has_archer = false
    local any_run, any_guard, any_skirm, any_fire = false, false, false, false

    if has_sel then
        for _, r in ipairs(selected) do
            if r.stance_run   then any_run   = true end
            if r.stance_guard then any_guard = true end
            if r.archetype == "archer" then
                has_archer = true
                if r.stance_skirmish then any_skirm = true end
                if r.stance_fire     then any_fire  = true end
            end
        end
    end

    local tray_w, tray_h = 310, 96
    local box = engine.ui.anchor_rect("bottom_left", 12, 10, tray_w, tray_h)
    hud.hud_rects[#hud.hud_rects + 1] = box
    engine.ui.panel(box)

    local hdr_txt = has_sel
        and string.format("ORDERS  (%d SELECTED)", #selected)
        or  "ORDERS  (SELECT A REGIMENT)"
    engine.ui.label(hdr_txt, box.x + 14, box.y + 8, 12, tuning.colors.gold, "left", ui_skin.fonts.header)

    local btns = {
        { key = "run",      icon = "stance_run",      hotkey = "R", active = any_run,   enabled = has_sel },
        { key = "guard",    icon = "stance_guard",    hotkey = "G", active = any_guard, enabled = has_sel },
        { key = "skirmish", icon = "stance_skirmish", hotkey = "K", active = any_skirm, enabled = has_archer },
        { key = "fire",     icon = "stance_fire",     hotkey = "F", active = any_fire,  enabled = has_archer },
        { key = "halt",     icon = "stance_halt",     hotkey = "H", active = false,     enabled = has_sel },
    }

    local bw, bh, gap = 52, 54, 6
    local start_x = box.x + 12
    local start_y = box.y + 30

    for i, b in ipairs(btns) do
        local r = { x = start_x + (i - 1) * (bw + gap), y = start_y, w = bw, h = bh }
        if engine.ui.button(r, "", { enabled = b.enabled }) then
            if order_state then orders.apply_stance_toggle(order_state, selected, b.key) end
        end

        local ic = ui_skin.get_icon(b.icon)
        if ic then
            local ic_col = (not b.enabled) and { 110, 108, 104, 140 }
                        or (b.active and tuning.colors.gold or tuning.colors.parchment)
            engine.ui.image(ic, { x = r.x + 11, y = r.y + 7, w = 30, h = 30 }, ic_col)
        end

        local lbl_col = b.active and tuning.colors.gold or { 190, 184, 170, 220 }
        engine.ui.label(b.hotkey, r.x + bw * 0.5, r.y + 37, 11, lbl_col, "center", ui_skin.fonts.header)
    end
end

-- Post-Battle Victory / Defeat Modal (returns clicked action: "continue" | "rematch" | "hub" | nil)
function M.draw_outcome_modal(hud, regiments, morale_st, is_campaign)
    if not morale_st or not morale_st.outcome then return nil end

    local p_alive, p_lost, e_alive, e_lost = 0, 0, 0, 0
    for _, r in ipairs(regiments) do
        if r.is_player then
            p_alive = p_alive + r.alive_count
            p_lost  = p_lost  + (r.casualties or 0)
        else
            e_alive = e_alive + r.alive_count
            e_lost  = e_lost  + (r.casualties or 0)
        end
    end

    local vw = engine.ui.virtual_size()
    engine.ui.dim_backdrop(0.62)

    local pw, ph = 560, 310
    local box = engine.ui.anchor_rect("center", 0, 0, pw, ph)
    hud.hud_rects[#hud.hud_rects + 1] = box
    engine.ui.panel(box)

    local won = (morale_st.outcome == "victory")
    local title = won and "DECISIVE VICTORY!" or "CRUSHING DEFEAT"
    local t_col = won and tuning.colors.gold or { 255, 98, 88, 255 }
    engine.ui.label(title, vw * 0.5, box.y + 24, 30, t_col, "center", ui_skin.fonts.title)
    engine.ui.label(morale_st.outcome_reason or "", vw * 0.5, box.y + 66, 14, tuning.colors.parchment, "center", ui_skin.fonts.body)

    local stat_box = { x = box.x + 30, y = box.y + 104, w = pw - 60, h = 112 }
    engine.ui.panel(stat_box, { tint = { 195, 186, 165, 230 } })
    engine.ui.label("BLUE ARMY", stat_box.x + 24, stat_box.y + 16, 14, { 150, 206, 255, 255 }, "left", ui_skin.fonts.header)
    engine.ui.label(string.format("Remaining: %d", p_alive),  stat_box.x + 24, stat_box.y + 44, 15, tuning.colors.parchment, "left", ui_skin.fonts.body)
    engine.ui.label(string.format("Casualties: %d", p_lost),  stat_box.x + 24, stat_box.y + 70, 15, { 255, 168, 158, 255 }, "left", ui_skin.fonts.body)

    engine.ui.label("RED ARMY", stat_box.x + stat_box.w - 24, stat_box.y + 16, 14, { 255, 148, 142, 255 }, "right", ui_skin.fonts.header)
    engine.ui.label(string.format("Remaining: %d", e_alive),  stat_box.x + stat_box.w - 24, stat_box.y + 44, 15, tuning.colors.parchment, "right", ui_skin.fonts.body)
    engine.ui.label(string.format("Casualties: %d", e_lost),  stat_box.x + stat_box.w - 24, stat_box.y + 70, 15, { 255, 168, 158, 255 }, "right", ui_skin.fonts.body)

    local by = box.y + ph - 64
    if is_campaign then
        if engine.ui.button({ x = vw * 0.5 - 120, y = by, w = 240, h = 40 }, "RETURN TO CAMPAIGN", { font = ui_skin.fonts.header }) then
            return "continue"
        end
    else
        if engine.ui.button({ x = box.x + 60, y = by, w = 200, h = 40 }, "REMATCH", { font = ui_skin.fonts.header }) then
            return "rematch"
        end
        if engine.ui.button({ x = box.x + pw - 260, y = by, w = 200, h = 40 }, "BACK TO HUB", { font = ui_skin.fonts.header }) then
            return "hub"
        end
    end
    return nil
end

function M.draw_all(hud, regiments, selected, hovered_reg, order_state, draw_state, deploy_opts, title_text, morale_st)
    engine.ui.set_focus(-1)
    hud.hud_rects = {}

    M.draw_top_bar(hud, regiments, order_state, deploy_opts)
    M.draw_minimap(hud, regiments, selected, order_state, draw_state, deploy_opts)
    M.draw_unit_card_strip(hud, regiments)
    M.draw_unit_stats_panel(hud, regiments, selected, hovered_reg, morale_st)
    M.draw_stance_tray(hud, selected, order_state)

    if title_text then
        local badge = engine.ui.anchor_rect("top_left", 12, 10, 310, 74)
        hud.hud_rects[#hud.hud_rects + 1] = badge
        engine.ui.panel(badge)
        local phase_tag = (deploy_opts and deploy_opts.active) and " [DEPLOYMENT]" or ""
        engine.ui.label(title_text .. phase_tag, badge.x + 14, badge.y + 10, 13, tuning.colors.gold, "left", ui_skin.fonts.header)
        local line2 = (draw_state and draw_state.enabled)
            and "MARKER ACTIVE: LMB Drag=Line | Click=Ping"
            or  "[V] Bird's-Eye  [M] Marker  [I] Stats"
        engine.ui.label(line2, badge.x + 14, badge.y + 31, 12,
                        (draw_state and draw_state.enabled) and tuning.colors.gold or tuning.colors.parchment,
                        "left", ui_skin.fonts.body)
        engine.ui.label("2xClick Card: Jump  |  Esc: Hub", badge.x + 14, badge.y + 49, 12, tuning.colors.gold_soft, "left", ui_skin.fonts.body)
    end
end

return M
'@

# =============================================================================
# 7. shared/campaign_state.lua (NEW - Persistent 3D Turn-Based Campaign State & Army Prep)
# =============================================================================
Write-GameFile -RelPath "shared/campaign_state.lua" -Content @'
-- Persistent 3D Turn-Based Campaign State (Settlements, Roads, Armies, Recruitment, Merge & Battle Bridge)
local tuning = require("shared.tuning")

local M = {
    initialized = false,
}

M.RECRUIT_CATALOG = {
    { archetype = "swordsman", name = "Swordsmen", cost = 240, upkeep = 30 },
    { archetype = "spearman",  name = "Spearmen",  cost = 210, upkeep = 25 },
    { archetype = "archer",    name = "Archers",   cost = 230, upkeep = 28 },
    { archetype = "cavalry",   name = "Knights",   cost = 380, upkeep = 50 },
}

local function make_unit(archetype, name, men)
    local arch = tuning.archetypes[archetype] or tuning.archetypes.swordsman
    return {
        archetype = archetype,
        name      = name or arch.name,
        men       = men or arch.men,
        max_men   = arch.men,
    }
end

function M.reset()
    M.turn        = 1
    M.gold        = 950
    M.enemy_gold  = 900
    M.banner_msg  = "Turn 1: Click your army to march along roads, or recruit units at friendly towns."
    M.banner_time = 4.0

    M.settlements = {
        { id = "highkeep",   name = "Highkeep",   kind = "capital", owner = "player",  x = -46, z =  42, income = 360, links = { "oakhaven", "ironwatch" } },
        { id = "oakhaven",   name = "Oakhaven",   kind = "town",    owner = "player",  x = -10, z =  34, income = 240, links = { "highkeep", "ironwatch", "millbrook" } },
        { id = "ironwatch",  name = "Ironwatch",  kind = "fort",    owner = "player",  x = -26, z =   4, income = 160, links = { "highkeep", "oakhaven", "redford" } },
        { id = "millbrook",  name = "Millbrook",  kind = "village", owner = "neutral", x =  24, z =  12, income = 200, links = { "oakhaven", "redford", "dreadspire" } },
        { id = "redford",    name = "Redford",    kind = "town",    owner = "enemy",   x =   4, z = -22, income = 260, links = { "ironwatch", "millbrook", "dreadspire" } },
        { id = "dreadspire", name = "Dreadspire", kind = "capital", owner = "enemy",   x =  44, z = -42, income = 380, links = { "millbrook", "redford" } },
    }

    M.armies = {
        {
            id            = "player_main",
            name          = "1st Royal Host",
            faction       = "player",
            settlement_id = "oakhaven",
            x             = -10.0,
            z             =  34.0,
            mp            = 2,
            max_mp        = 2,
            roster        = {
                make_unit("general",   "Lord Commander"),
                make_unit("swordsman", "1st Swords"),
                make_unit("swordsman", "2nd Swords"),
                make_unit("spearman",  "Iron Pikes"),
                make_unit("archer",    "Longbowmen"),
                make_unit("cavalry",   "Royal Lancers"),
            },
        },
        {
            id            = "enemy_vanguard",
            name          = "Redford Garrison",
            faction       = "enemy",
            settlement_id = "redford",
            x             =   4.0,
            z             = -22.0,
            mp            = 1,
            max_mp        = 1,
            roster        = {
                make_unit("general",   "Baron Vane"),
                make_unit("swordsman", "Crimson Foot"),
                make_unit("spearman",  "Red Pikes"),
                make_unit("archer",    "Raider Bows"),
                make_unit("cavalry",   "Black Riders"),
            },
        },
        {
            id            = "enemy_capital",
            name          = "Dreadspire Host",
            faction       = "enemy",
            settlement_id = "dreadspire",
            x             =  44.0,
            z             = -42.0,
            mp            = 1,
            max_mp        = 1,
            roster        = {
                make_unit("general",   "Warlord Malrik"),
                make_unit("swordsman", "Iron Guard"),
                make_unit("swordsman", "Blood Blades"),
                make_unit("spearman",  "Pike Wall"),
                make_unit("archer",    "Shadow Bows"),
                make_unit("cavalry",   "Dread Knights"),
            },
        },
    }

    M.initialized = true
end

function M.ensure_init()
    if not M.initialized then M.reset() end
end

function M.get_settlement(id)
    for _, s in ipairs(M.settlements) do
        if s.id == id then return s end
    end
    return nil
end

function M.is_linked(s_a, s_b_id)
    if not s_a or not s_a.links then return false end
    for _, l in ipairs(s_a.links) do
        if l == s_b_id then return true end
    end
    return false
end

function M.get_army_at(settlement_id, faction)
    for _, a in ipairs(M.armies) do
        if #a.roster > 0 and a.settlement_id == settlement_id and ((not faction) or a.faction == faction) then
            return a
        end
    end
    return nil
end

function M.get_player_income()
    local inc = 0
    for _, s in ipairs(M.settlements) do
        if s.owner == "player" then inc = inc + s.income end
    end
    return inc
end

function M.recruit_unit(army, archetype)
    if not army or #army.roster >= 10 then return false, "Army full (max 10 regiments)" end
    local entry = nil
    for _, cat in ipairs(M.RECRUIT_CATALOG) do
        if cat.archetype == archetype then entry = cat; break end
    end
    if not entry then return false, "Unknown unit" end
    if M.gold < entry.cost then return false, "Not enough gold" end

    M.gold = M.gold - entry.cost
    local idx = #army.roster + 1
    army.roster[idx] = make_unit(archetype, entry.name .. " #" .. tostring(idx))
    return true, "Recruited " .. entry.name
end

function M.disband_unit(army, idx)
    if not army or not army.roster[idx] then return false end
    if army.roster[idx].archetype == "general" then return false, "Cannot disband General" end
    if #army.roster <= 1 then return false, "Army must keep at least 1 unit" end
    table.remove(army.roster, idx)
    return true, "Regiment disbanded"
end

function M.reorder_unit(army, idx, delta)
    if not army then return false end
    local dst = idx + delta
    if dst < 1 or dst > #army.roster then return false end
    army.roster[idx], army.roster[dst] = army.roster[dst], army.roster[idx]
    return true, dst
end

-- Merges wounded regiments of the same archetype together to consolidate combat strength
function M.merge_wounded(army)
    if not army then return 0 end
    local merged = 0
    local i = 1
    while i <= #army.roster do
        local a = army.roster[i]
        if a.archetype ~= "general" and a.men < a.max_men then
            local j = i + 1
            while j <= #army.roster and a.men < a.max_men do
                local b = army.roster[j]
                if b.archetype == a.archetype and b.men < b.max_men then
                    local take = math.min(a.max_men - a.men, b.men)
                    a.men = a.men + take
                    b.men = b.men - take
                    merged = merged + 1
                    if b.men <= 0 then
                        table.remove(army.roster, j)
                    else
                        j = j + 1
                    end
                else
                    j = j + 1
                end
            end
        end
        i = i + 1
    end
    return merged
end

function M.apply_battle_result(settlement_id, won, surviving_player_roster)
    local s = M.get_settlement(settlement_id)
    local p_army = M.armies[1]

    if surviving_player_roster and #surviving_player_roster > 0 and p_army then
        p_army.roster = surviving_player_roster
    end

    if won and s then
        s.owner = "player"
        -- Remove defeated enemy garrison at this settlement
        for i = #M.armies, 1, -1 do
            local a = M.armies[i]
            if a.faction == "enemy" and a.settlement_id == settlement_id then
                table.remove(M.armies, i)
            end
        end
        if p_army then
            p_army.settlement_id = settlement_id
            p_army.x = s.x
            p_army.z = s.z
        end
        M.gold        = M.gold + 300
        M.banner_msg  = "CAPTURED " .. string.upper(s.name) .. "! (+300 Gold plunder)"
        M.banner_time = 4.5
    elseif s then
        M.banner_msg  = "Assault on " .. s.name .. " repulsed! Regroup and recruit reinforcements."
        M.banner_time = 4.5
    end
end

function M.end_turn()
    M.turn = M.turn + 1
    M.gold = M.gold + M.get_player_income()

    for _, a in ipairs(M.armies) do
        a.mp = a.max_mp
        -- Replenish 25% of wounded men if stationed in a friendly settlement
        local s = M.get_settlement(a.settlement_id)
        if s and s.owner == a.faction then
            for _, u in ipairs(a.roster) do
                if u.men < u.max_men then
                    u.men = math.min(u.max_men, u.men + math.max(2, math.floor(u.max_men * 0.25)))
                end
            end
        end
    end

    -- Simple enemy turn: reinforce Redford if under 6 units, or claim neutral Millbrook
    local mb = M.get_settlement("millbrook")
    local rf_army = M.get_army_at("redford", "enemy")
    if mb and mb.owner == "neutral" and rf_army and M.turn >= 2 then
        mb.owner = "enemy"
        rf_army.settlement_id = "millbrook"
        rf_army.x = mb.x
        rf_army.z = mb.z
        M.banner_msg = "Turn " .. M.turn .. ": Enemy vanguard seized Millbrook!"
    else
        M.banner_msg = string.format("Turn %d: +%d Gold collected. Garrisons replenished.", M.turn, M.get_player_income())
    end
    M.banner_time = 3.8
end

function M.check_campaign_victory()
    local enemy_towns = 0
    for _, s in ipairs(M.settlements) do
        if s.owner == "enemy" then enemy_towns = enemy_towns + 1 end
    end
    return (enemy_towns == 0)
end

return M
'@

# =============================================================================
# 8. scenes/tests/t07_morale_audio_ai.lua (Full Skirmish Battle + Staged Loader + Campaign Bridge)
# =============================================================================
Write-GameFile -RelPath "scenes/tests/t07_morale_audio_ai.lua" -Content @'
-- T07: Full Skirmish Battle (Staged Loading Screen, Deployment, Morale/Routing,
-- General Rally & Inspire, Hammer & Anvil Charges, Archers & Tactical Skirmish AI)
local tuning         = require("shared.tuning")
local ui_skin        = require("shared.ui_skin")
local sfx            = require("shared.sfx")
local loader_mod     = require("shared.loader")
local battlefield    = require("shared.battlefield")
local regiment       = require("shared.regiment")
local selection      = require("shared.selection")
local orders         = require("shared.orders")
local battle_hud     = require("shared.battle_hud")
local tactical_draw  = require("shared.tactical_draw")
local combat         = require("shared.combat")
local projectiles    = require("shared.projectiles")
local morale         = require("shared.morale")
local skirmish_ai    = require("shared.skirmish_ai")
local campaign_state = require("shared.campaign_state")

local scene = {}

local function spawn_roster_army(models, roster, faction, z_base, yaw_deg)
    local out = {}
    local n = #roster
    local spacing = 14.0
    local start_x = -((n - 1) * spacing) * 0.5
    for i, u in ipairs(roster) do
        local is_gen = (u.archetype == "general")
        local is_arc = (u.archetype == "archer")
        local z_off  = is_gen and (faction == "player" and 14.0 or -14.0)
                    or (is_arc and (faction == "player" and 7.5 or -7.5) or 0.0)
        out[#out + 1] = regiment.spawn(models, {
            archetype     = u.archetype,
            faction       = faction,
            men           = u.men,
            x             = start_x + (i - 1) * spacing,
            z             = z_base + z_off,
            yaw_deg       = yaw_deg,
            name          = u.name,
            control_group = (faction == "player") and math.min(6, i) or nil,
        })
    end
    return out
end

function scene:on_enter(params)
    engine.time.set_scale(1.0)
    engine.tactical.clear()
    ui_skin.apply()

    self.headless_smoke  = params and params.headless_smoke or false
    self.campaign_battle = params and params.campaign_battle or nil
    self.ready           = false
    self.regiments       = {}

    local sub = self.campaign_battle
        and ("Battle for " .. (self.campaign_battle.settlement_name or "Settlement"))
        or  "Mustering armies for full Skirmish Battle (AI + Morale + Routing)"

    self.loader = loader_mod.new({
        title    = self.campaign_battle and "CAMPAIGN BATTLE" or "T07  FULL SKIRMISH BATTLE",
        subtitle = sub,
    })

    -- Staged frame-by-frame loading steps (zero freeze!)
    self.loader:add("Sculpting valley terrain & lighting...", function()
        self.bf = battlefield.build({ cam_x = 0.0, cam_z = 8.0, altitude = 108.0 })
    end)

    self.loader:add("Loading rigged 3D regiments & banners...", function()
        self.models = regiment.load_scene_models()
    end)

    self.loader:add("Loading parabolic arrow meshes...", function()
        self.proj_sys = projectiles.new()
    end)

    self.loader:add("Deploying player & enemy battle lines...", function()
        if self.campaign_battle then
            regiment.reset_ids()
            self.regiments = {}
            local p_list = spawn_roster_army(self.models, self.campaign_battle.player_roster, "player", 20.0, 180.0)
            local e_list = spawn_roster_army(self.models, self.campaign_battle.enemy_roster,  "enemy", -20.0,   0.0)
            for _, r in ipairs(p_list) do self.regiments[#self.regiments + 1] = r end
            for _, r in ipairs(e_list) do self.regiments[#self.regiments + 1] = r end
        else
            self.regiments = regiment.spawn_skirmish_armies(self.models)
        end
    end)

    self.loader:add("Initializing Morale, Combat & Skirmish AI...", function()
        self.sel_state = selection.new()
        self.ord_state = orders.new()
        self.hud       = battle_hud.new()
        self.draw_st   = tactical_draw.new()
        self.combat_st = combat.new()
        self.morale_st = morale.new()
        self.ai_state  = skirmish_ai.new()

        self.deploy_opts = {
            active = true,
            bounds = { min_x = -62.0, max_x = 62.0, min_z = 8.0, max_z = 56.0 },
            on_start = function()
                self.deploy_opts.active = false
                tactical_draw.set_enabled(self.draw_st, false)
                engine.camera.set_rts({ altitude = 34.0 })
                engine.camera.jump_to(0.0, 10.0, false)
                sfx.play_horn(0.60)
                self.ord_state.order_status_text = "BATTLE COMMENCED! HOLD THE LINE!"
                self.ord_state.order_status_time = 2.2
            end,
        }

        for _, r in ipairs(self.regiments) do
            if r.is_player and r.is_general then r.selected = true end
        end
        self.selected = selection.get_selected(self.regiments)

        if self.headless_smoke then
            self.deploy_opts.on_start()
        end

        sfx.start_battlefield_wind()
        self.ready = true
    end)
end

function scene:on_exit()
    engine.tactical.clear()
    sfx.stop_battlefield_wind()
    engine.time.set_scale(1.0)
end

function scene:on_update(dt)
    if not self.ready then
        self.loader:step()
        return
    end

    if self.headless_smoke and _G.SKI_RTS_HEADLESS_SMOKE then
        _G.SKI_RTS_HEADLESS_SMOKE.advance("t07_morale_audio_ai")
    end

    if engine.input.is_pressed("esc") then
        if self.draw_st.enabled then
            tactical_draw.set_enabled(self.draw_st, false)
            return
        end
        sfx.play_ui("ui_click")
        engine.scene.load(self.campaign_battle and "t08_campaign_map" or "hub")
        return
    end

    if engine.input.is_pressed("pause") and not self.deploy_opts.active then
        battle_hud.toggle_pause(self.hud)
    end
    if engine.input.is_pressed("toggle_stats") then
        self.hud.show_stats_panel = not self.hud.show_stats_panel
        sfx.play_ui("ui_switch", 0.45)
    end
    if engine.input.is_pressed("toggle_birdseye") then
        battle_hud.toggle_birdseye()
    end
    if engine.input.is_pressed("toggle_marker") then
        tactical_draw.toggle(self.draw_st)
    end

    local rts   = engine.camera.get_rts()
    local is_be = battlefield.is_birdseye(rts)
    battlefield.update_for_camera(rts)
    sfx.update_wind_for_altitude(rts.zoom_t)

    local hud_blocked = battle_hud.is_mouse_over_hud(self.hud) or (self.morale_st.outcome ~= nil)
    local marker_active = tactical_draw.update(self.draw_st, hud_blocked)
    if marker_active then
        ui_skin.set_cursor("shoot")
        self.selected = selection.get_selected(self.regiments)
    else
        local alt_lock = engine.input.is_down("alt") and (#self.selected > 0)
        if not alt_lock and not self.ord_state.alt_dragging then
            self.selected = selection.update(self.sel_state, self.regiments, hud_blocked)
        else
            self.selected = selection.get_selected(self.regiments)
        end
    end

    if not self.morale_st.outcome then
        orders.update(self.ord_state, self.selected, hud_blocked, self.deploy_opts, self.sel_state.hovered_reg)
    end

    if not self.deploy_opts.active then
        skirmish_ai.update(self.ai_state, self.regiments, self.morale_st, dt)
        combat.update(self.combat_st, self.regiments, dt)
        projectiles.update(self.proj_sys, self.regiments, dt)
        morale.update(self.morale_st, self.regiments, dt)
        regiment.update_all(self.regiments, dt)
    end

    engine.tactical.clear()
    if self.deploy_opts.active then
        tactical_draw.draw_deployment_zone(self.deploy_opts.bounds, tuning.colors.deploy_stroke, tuning.colors.deploy_fill)
    end
    regiment.draw_tactical_overlays(self.regiments, self.sel_state.tactical_peek, is_be)
    orders.draw_ghost_overlays(self.ord_state)
    projectiles.draw_trails(self.proj_sys)
    morale.draw_overlays(self.morale_st)
    tactical_draw.draw_overlays(self.draw_st)
end

function scene:on_draw_ui()
    if not self.ready then
        self.loader:draw_ui()
        return
    end

    regiment.draw_floating_banners(self.regiments)
    if not self.draw_st.enabled and not self.morale_st.outcome then
        selection.draw_marquee(self.sel_state)
    end

    battle_hud.draw_all(
        self.hud,
        self.regiments,
        self.selected,
        self.sel_state.hovered_reg,
        self.ord_state,
        self.draw_st,
        self.deploy_opts,
        self.campaign_battle and ("BATTLE: " .. string.upper(self.campaign_battle.settlement_name)) or "T07: FULL SKIRMISH",
        self.morale_st
    )

    local vw = engine.ui.virtual_size()
    if self.combat_st.banner_time > 0.0 and self.combat_st.banner_text ~= "" then
        engine.ui.label(self.combat_st.banner_text, vw * 0.5, 108, 18, self.combat_st.banner_color, "center", ui_skin.fonts.title)
    elseif self.morale_st.event_time > 0.0 and self.morale_st.event_text ~= "" then
        engine.ui.label(self.morale_st.event_text, vw * 0.5, 108, 17, self.morale_st.event_color, "center", ui_skin.fonts.title)
    end

    -- Post-Battle Victory / Defeat Modal
    if self.morale_st.outcome then
        local action = battle_hud.draw_outcome_modal(self.hud, self.regiments, self.morale_st, self.campaign_battle ~= nil)
        if action == "continue" and self.campaign_battle then
            local survivors = {}
            for _, r in ipairs(self.regiments) do
                if r.is_player and (r.alive_count > 0 or r.is_general) then
                    survivors[#survivors + 1] = {
                        archetype = r.archetype,
                        name      = r.name,
                        men       = math.max(r.is_general and 1 or 0, r.alive_count),
                        max_men   = r.max_count,
                    }
                end
            end
            campaign_state.apply_battle_result(self.campaign_battle.settlement_id, self.morale_st.outcome == "victory", survivors)
            sfx.play_ui("settlement_capture", 0.65)
            engine.scene.load("t08_campaign_map")
        elseif action == "rematch" then
            sfx.play_ui("ui_order")
            engine.scene.reload()
        elseif action == "hub" then
            sfx.play_ui("ui_click")
            engine.scene.load("hub")
        end
    end
end

return scene
'@

# =============================================================================
# 9. scenes/tests/t08_campaign_map.lua (3D Turn-Based Campaign Map + Army Prep + Staged Loader)
# =============================================================================
Write-GameFile -RelPath "scenes/tests/t08_campaign_map.lua" -Content @'
-- T08: 3D Turn-Based Campaign Map, Settlement Flags, Economy, Army Prep (Recruit/Disband/Reorder/Merge)
-- and Seamless Launch into Live 3D Skirmish Battles (T07).
local manifest       = require("shared.assets_manifest")
local tuning         = require("shared.tuning")
local ui_skin        = require("shared.ui_skin")
local sfx            = require("shared.sfx")
local loader_mod     = require("shared.loader")
local campaign_state = require("shared.campaign_state")

local scene = {}

local function dist_xz(ax, az, bx, bz)
    return math.sqrt((ax - bx) ^ 2 + (az - bz) ^ 2)
end

function scene:spawn_settlement_flag(s)
    if s.flag_eid then
        engine.entity.destroy(s.flag_eid)
        s.flag_eid = nil
    end
    local mdl = (s.owner == "player") and self.models.flag_blue
             or ((s.owner == "enemy") and self.models.flag_red or self.models.flag_white)
    if not mdl then return end
    local y = engine.terrain.get_height(s.x + 4.2, s.z - 2.0)
    s.flag_eid = engine.entity.spawn({
        model     = mdl,
        position  = { s.x + 4.2, y, s.z - 2.0 },
        rotation  = { 0, 180, 0 },
        scale     = 1.55,
        wind_sway = 0.22,
    })
end

function scene:rebuild_army_pawns()
    for _, eid in ipairs(self.army_eids or {}) do
        engine.entity.destroy(eid)
    end
    self.army_eids = {}
    for _, a in ipairs(campaign_state.armies) do
        local s = campaign_state.get_settlement(a.settlement_id)
        if s then
            a.x = s.x - 4.4
            a.z = s.z + 3.2
        end
        local y = engine.terrain.get_height(a.x, a.z)
        local mdl = (a.faction == "player") and self.models.pawn_player or self.models.pawn_enemy
        local eid = engine.entity.spawn({
            model    = mdl,
            position = { a.x, y, a.z },
            rotation = { 0, a.faction == "player" and 180 or 0, 0 },
            scale    = 1.15,
            tint     = (a.faction == "player") and tuning.colors.general_tint or tuning.colors.enemy_gen_tint,
        })
        a.pawn_eid = eid
        self.army_eids[#self.army_eids + 1] = eid
    end
end

function scene:on_enter(params)
    engine.time.set_scale(1.0)
    engine.tactical.clear()
    ui_skin.apply()
    campaign_state.ensure_init()

    self.headless_smoke  = params and params.headless_smoke or false
    self.ready           = false
    self.hud_rects       = {}
    self.selected_army   = campaign_state.armies[1]
    self.selected_slot   = 1
    self.pending_battle  = nil
    self.moving_anim     = nil
    self.army_eids       = {}

    self.loader = loader_mod.new({
        title    = "T08  3D CAMPAIGN MAP",
        subtitle = "Charting provinces, fortresses, trade roads & armies...",
    })

    self.loader:add("Sculpting strategic realm terrain...", function()
        engine.terrain.create_hills(64, 170.0, 2.4, 170.0, 0.0, { 126, 144, 92, 255 }, false)
        engine.env.apply_preset("day")
        engine.env.set_sun_angles(38.0, 42.0)
        engine.env.set_fog(true, 115.0, 0.004)
        engine.env.set_clouds(true)
        engine.env.set_outline(true, 0.0028, { 0.09, 0.09, 0.12 })
        engine.env.set_style("clean_cel")
        engine.env.set_shadow_bounds(92.0, 74.0, 2.0, 180.0)
        if engine.entity.set_outline_max_dist then engine.entity.set_outline_max_dist(90.0) end
    end)

    self.loader:add("Loading 3D castles, towns & mountain ranges...", function()
        local sm = manifest.models.settlements
        local bm = manifest.models.banners
        local um = manifest.models.units
        self.models = {
            capital        = engine.assets.load_model(sm.capital,        { scope = "scene", build_outline = true }),
            fort           = engine.assets.load_model(sm.fort,           { scope = "scene", build_outline = true }),
            town           = engine.assets.load_model(sm.town,           { scope = "scene", build_outline = true }),
            village        = engine.assets.load_model(sm.village,        { scope = "scene", build_outline = true }),
            mountain       = engine.assets.load_model(sm.mountain,       { scope = "scene", build_outline = false }),
            mountain_group = engine.assets.load_model(sm.mountain_group, { scope = "scene", build_outline = false }),
            forest_group   = engine.assets.load_model(sm.forest_group,   { scope = "scene", build_outline = false }),
            flag_blue      = engine.assets.load_model(bm.blue,           { scope = "scene", build_outline = true }),
            flag_red       = engine.assets.load_model(bm.red,            { scope = "scene", build_outline = true }),
            flag_white     = engine.assets.load_model(bm.white,          { scope = "scene", build_outline = true }),
            pawn_player    = engine.assets.load_model(um.cavalry,        { scope = "scene", build_outline = true }),
            pawn_enemy     = engine.assets.load_model(um.cavalry_white or um.cavalry, { scope = "scene", build_outline = true }),
        }
    end)

    self.loader:add("Placing settlements, mountains & forest provinces...", function()
        -- Mountains & forests framing the campaign valley
        local decor = {
            { mdl = self.models.mountain_group, x = -62, z = -34, sc = 4.2, yaw = 20 },
            { mdl = self.models.mountain_group, x =  62, z =  32, sc = 4.5, yaw = 140 },
            { mdl = self.models.mountain,       x = -58, z =  10, sc = 3.6, yaw = 60 },
            { mdl = self.models.mountain,       x =  56, z = -12, sc = 3.8, yaw = 210 },
            { mdl = self.models.mountain,       x = -14, z = -54, sc = 4.0, yaw = 90 },
            { mdl = self.models.mountain,       x =  16, z =  58, sc = 3.8, yaw = 10 },
            { mdl = self.models.forest_group,   x = -34, z =  26, sc = 2.6, yaw = 30 },
            { mdl = self.models.forest_group,   x =   8, z =  28, sc = 2.4, yaw = 120 },
            { mdl = self.models.forest_group,   x = -10, z =  -4, sc = 2.5, yaw = 220 },
            { mdl = self.models.forest_group,   x =  32, z = -14, sc = 2.8, yaw = 80 },
            { mdl = self.models.forest_group,   x = -42, z = -16, sc = 2.5, yaw = 300 },
        }
        for _, d in ipairs(decor) do
            if d.mdl then
                local y = engine.terrain.get_height(d.x, d.z)
                engine.entity.spawn({
                    model    = d.mdl,
                    position = { d.x, y - 0.15, d.z },
                    rotation = { 0, d.yaw, 0 },
                    scale    = d.sc,
                    tint     = { 216, 222, 208, 255 },
                    outline  = false,
                })
            end
        end

        -- 6 Interactive 3D Settlements + Ownership Flags
        for _, s in ipairs(campaign_state.settlements) do
            local mdl = self.models[s.kind] or self.models.town
            local y   = engine.terrain.get_height(s.x, s.z)
            local sc  = (s.kind == "capital") and 2.5 or ((s.kind == "fort") and 2.2 or 2.0)
            s.eid = engine.entity.spawn({
                model    = mdl,
                position = { s.x, y - 0.08, s.z },
                rotation = { 0, (s.owner == "player") and 180 or 0, 0 },
                scale    = sc,
            })
            self:spawn_settlement_flag(s)
        end
    end)

    self.loader:add("Mustering campaign armies...", function()
        self:rebuild_army_pawns()
        engine.camera.set_mode("rts")
        local cfg = {}
        for k, v in pairs(tuning.camera_battle) do cfg[k] = v end
        cfg.altitude     = 72.0
        cfg.min_altitude = 24.0
        cfg.max_altitude = 122.0
        cfg.pitch_low_deg  = 34.0
        cfg.pitch_high_deg = 78.0
        engine.camera.set_rts(cfg)
        engine.camera.jump_to(-4.0, 12.0, true)

        sfx.start_battlefield_wind()
        self.ready = true
    end)
end

function scene:on_exit()
    engine.tactical.clear()
    sfx.stop_battlefield_wind()
end

function scene:is_mouse_over_hud()
    for _, r in ipairs(self.hud_rects) do
        if engine.ui.is_hovered(r) then return true end
    end
    return false
end

function scene:pick_settlement(wx, wz)
    local best, best_d = nil, 9.0
    for _, s in ipairs(campaign_state.settlements) do
        local d = dist_xz(wx, wz, s.x, s.z)
        if d < best_d then best_d = d; best = s end
    end
    return best
end

function scene:command_army_to_settlement(army, dst_s)
    if not army or not dst_s or army.settlement_id == dst_s.id then return end
    local src_s = campaign_state.get_settlement(army.settlement_id)
    if not campaign_state.is_linked(src_s, dst_s.id) then
        campaign_state.banner_msg  = "Must march along a connected road!"
        campaign_state.banner_time = 2.2
        sfx.play_ui("ui_click")
        return
    end
    if army.mp <= 0 then
        campaign_state.banner_msg  = "Out of movement points — click END TURN!"
        campaign_state.banner_time = 2.2
        sfx.play_ui("ui_click")
        return
    end

    army.mp = army.mp - 1
    sfx.play_ui("ui_order", 0.55)
    self.moving_anim = {
        army = army,
        dst  = dst_s,
        sx   = army.x, sz = army.z,
        tx   = dst_s.x - 4.4, tz = dst_s.z + 3.2,
        t    = 0.0, dur = 0.65,
    }
end

function scene:on_update(dt)
    if not self.ready then
        self.loader:step()
        return
    end

    if self.headless_smoke and _G.SKI_RTS_HEADLESS_SMOKE then
        _G.SKI_RTS_HEADLESS_SMOKE.advance("t08_campaign_map")
    end

    if engine.input.is_pressed("esc") then
        if self.pending_battle then
            self.pending_battle = nil
            return
        end
        sfx.play_ui("ui_click")
        engine.scene.load("hub")
        return
    end

    if campaign_state.banner_time > 0.0 then
        campaign_state.banner_time = math.max(0.0, campaign_state.banner_time - engine.time.unscaled_dt())
    end

    -- Smooth 3D army pawn march along road
    if self.moving_anim then
        local m = self.moving_anim
        m.t = math.min(1.0, m.t + engine.time.unscaled_dt() / m.dur)
        local k = m.t * m.t * (3.0 - 2.0 * m.t)
        m.army.x = m.sx + (m.tx - m.sx) * k
        m.army.z = m.sz + (m.tz - m.sz) * k
        local y = engine.terrain.get_height(m.army.x, m.army.z)
        local yaw = math.deg(math.atan(m.tx - m.sx, m.tz - m.sz))
        if m.army.pawn_eid then
            engine.entity.set_position(m.army.pawn_eid, m.army.x, y, m.army.z)
            engine.entity.set_rotation(m.army.pawn_eid, 0, yaw, 0)
        end

        if m.t >= 1.0 then
            local dst = m.dst
            local army = m.army
            self.moving_anim = nil

            local enemy_gar = campaign_state.get_army_at(dst.id, "enemy")
            if dst.owner == "enemy" or enemy_gar then
                -- Open Pre-Battle Engagement Modal (Fight in 3D or Auto-Resolve!)
                self.pending_battle = {
                    settlement = dst,
                    player_army = army,
                    enemy_roster = enemy_gar and enemy_gar.roster or {
                        { archetype = "swordsman", name = "Town Watch", men = 20, max_men = 24 },
                        { archetype = "archer",    name = "Militia Bows", men = 14, max_men = 18 },
                    },
                }
                sfx.play_horn(0.50)
            else
                army.settlement_id = dst.id
                if dst.owner == "neutral" then
                    dst.owner = "player"
                    self:spawn_settlement_flag(dst)
                    sfx.play_ui("settlement_capture", 0.65)
                    campaign_state.banner_msg  = "Annexed neutral " .. dst.name .. "! (+" .. dst.income .. "g/turn)"
                    campaign_state.banner_time = 3.5
                end
            end
        end
    end

    -- Mouse picking on 3D Campaign Map
    local hud_blocked = self:is_mouse_over_hud() or (self.pending_battle ~= nil) or (self.moving_anim ~= nil)
    local wx, _, wz, has_world = engine.input.mouse_world()
    self.hovered_settlement = (not hud_blocked and has_world) and self:pick_settlement(wx, wz) or nil

    if not hud_blocked and has_world then
        if engine.input.is_pressed("lmb") then
            if self.hovered_settlement then
                local pa = campaign_state.get_army_at(self.hovered_settlement.id, "player")
                if pa then
                    self.selected_army = pa
                    sfx.play_ui("ui_click")
                end
            end
        elseif engine.input.is_pressed("rmb") and self.selected_army and self.hovered_settlement then
            self:command_army_to_settlement(self.selected_army, self.hovered_settlement)
        end
    end

    -- Draw road network & reachable destination rings on the 3D terrain
    engine.tactical.clear()
    local drawn = {}
    for _, s in ipairs(campaign_state.settlements) do
        for _, lid in ipairs(s.links) do
            local key = (s.id < lid) and (s.id .. "_" .. lid) or (lid .. "_" .. s.id)
            if not drawn[key] then
                drawn[key] = true
                local o = campaign_state.get_settlement(lid)
                if o then
                    engine.tactical.line(s.x, s.z, o.x, o.z, {
                        width       = 0.55,
                        color       = { 216, 198, 152, 165 },
                        dashed      = true,
                        dash_length = 2.8,
                        y_offset    = 0.16,
                    })
                end
            end
        end

        local ring_col = (s.owner == "player") and { 82, 164, 248, 210 }
                      or ((s.owner == "enemy") and { 235, 78, 72, 210 } or { 222, 218, 200, 190 })
        if self.hovered_settlement == s then ring_col = tuning.colors.gold end
        engine.tactical.ring(s.x, s.z, 6.2, {
            thickness = (self.hovered_settlement == s) and 0.40 or 0.24,
            color     = ring_col,
            segments  = 28,
            y_offset  = 0.14,
        })
    end

    -- Highlight reachable linked roads & green destination rings for selected army
    if self.selected_army and self.selected_army.mp > 0 and not self.moving_anim then
        local cur_s = campaign_state.get_settlement(self.selected_army.settlement_id)
        if cur_s then
            engine.tactical.ring(self.selected_army.x, self.selected_army.z, 2.8, {
                thickness = 0.32, color = tuning.colors.gold, segments = 20, y_offset = 0.18,
            })
            for _, lid in ipairs(cur_s.links) do
                local dst = campaign_state.get_settlement(lid)
                if dst then
                    local col = (dst.owner == "enemy") and { 255, 104, 86, 230 } or { 118, 244, 146, 225 }
                    engine.tactical.arrow(cur_s.x, cur_s.z, dst.x, dst.z, {
                        width = 0.45, head_width = 1.6, head_length = 2.2, color = col, y_offset = 0.22,
                    })
                end
            end
        end
    end
end

function scene:on_draw_ui()
    if not self.ready then
        self.loader:draw_ui()
        return
    end

    engine.ui.set_focus(-1)
    self.hud_rects = {}

    local sc = engine.ui.scale()
    if sc <= 0.001 then sc = 1.0 end
    local vw = engine.ui.virtual_size()

    -- 1. Floating Settlement Nameplates above each 3D town/castle
    for _, s in ipairs(campaign_state.settlements) do
        local vis, sx, sy = engine.camera.world_to_screen(s.x, engine.terrain.get_height(s.x, s.z) + 5.8, s.z)
        if vis then
            local vx, vy = sx / sc, sy / sc
            local bw, bh = 122, 34
            local r = { x = vx - bw * 0.5, y = vy - bh, w = bw, h = bh }
            local tint = (s.owner == "player") and { 172, 208, 255, 240 }
                      or ((s.owner == "enemy") and { 255, 162, 158, 240 } or { 224, 218, 204, 230 })
            engine.ui.panel(r, { tint = tint })
            engine.ui.label(s.name, vx, r.y + 4, 13, tuning.colors.gold, "center", ui_skin.fonts.header)
            engine.ui.label(string.format("%s | +%dg", s.kind, s.income), vx, r.y + 18, 11, tuning.colors.parchment, "center", ui_skin.fonts.body)
        end
    end

    -- 2. Top-Center Campaign Treasury & Turn Bar
    local top_w, top_h = 540, 62
    local top = engine.ui.anchor_rect("top_center", 0, 10, top_w, top_h)
    self.hud_rects[#self.hud_rects + 1] = top
    engine.ui.panel(top)
    engine.ui.label(string.format("TURN %d   |   TREASURY: %dg (+%dg/turn)",
                    campaign_state.turn, campaign_state.gold, campaign_state.get_player_income()),
                    top.x + 18, top.y + 12, 15, tuning.colors.gold, "left", ui_skin.fonts.header)
    engine.ui.label("RMB a connected settlement to march/attack   |   Esc: Hub",
                    top.x + 18, top.y + 36, 12, tuning.colors.parchment, "left", ui_skin.fonts.body)

    if engine.ui.button({ x = top.x + top_w - 134, y = top.y + 13, w = 120, h = 36 }, "END TURN", { font = ui_skin.fonts.header }) then
        campaign_state.end_turn()
        for _, s in ipairs(campaign_state.settlements) do self:spawn_settlement_flag(s) end
        self:rebuild_army_pawns()
        sfx.play_horn(0.42)
    end

    if campaign_state.banner_time > 0.0 and campaign_state.banner_msg ~= "" then
        engine.ui.label(campaign_state.banner_msg, vw * 0.5, top.y + top_h + 8, 15, tuning.colors.gold, "center", ui_skin.fonts.header)
    end

    -- 3. Top-Right Reset / Hub Box
    local nav = engine.ui.anchor_rect("top_right", 12, 10, 168, 86)
    self.hud_rects[#self.hud_rects + 1] = nav
    engine.ui.panel(nav)
    if engine.ui.button({ x = nav.x + 12, y = nav.y + 10, w = 144, h = 30 }, "New Campaign", { font = ui_skin.fonts.header }) then
        campaign_state.reset()
        sfx.play_ui("ui_click")
        engine.scene.reload()
    end
    if engine.ui.button({ x = nav.x + 12, y = nav.y + 46, w = 144, h = 30 }, "Back to Hub", { font = ui_skin.fonts.header }) then
        sfx.play_ui("ui_click")
        engine.scene.load("hub")
    end

    -- 4. Bottom-Left Recruitment & Army Management Panel (Recruit, Reorder, Merge, Disband)
    local army = self.selected_army
    if army then
        local cur_s = campaign_state.get_settlement(army.settlement_id)
        local can_recruit = (cur_s and cur_s.owner == "player")

        local rec = engine.ui.anchor_rect("bottom_left", 12, 10, 290, 232)
        self.hud_rects[#self.hud_rects + 1] = rec
        engine.ui.panel(rec)
        engine.ui.label(string.format("%s  (MP: %d/%d)", army.name, army.mp, army.max_mp),
                        rec.x + 14, rec.y + 10, 13, tuning.colors.gold, "left", ui_skin.fonts.header)
        engine.ui.label("RECRUIT AT " .. (cur_s and string.upper(cur_s.name) or "FIELD"),
                        rec.x + 14, rec.y + 30, 12, tuning.colors.gold_soft, "left", ui_skin.fonts.body)

        for idx, cat in ipairs(campaign_state.RECRUIT_CATALOG) do
            local r = { x = rec.x + 14, y = rec.y + 52 + (idx - 1) * 32, w = 262, h = 28 }
            local ok = can_recruit and (campaign_state.gold >= cat.cost) and (#army.roster < 10)
            local lbl = string.format("+ %s  (%dg)", cat.name, cat.cost)
            if engine.ui.button(r, lbl, { enabled = ok, font = ui_skin.fonts.header }) then
                local succ, msg = campaign_state.recruit_unit(army, cat.archetype)
                campaign_state.banner_msg  = msg
                campaign_state.banner_time = 2.2
                sfx.play_ui(succ and "ui_order" or "ui_click", 0.50)
            end
        end

        -- Reorder / Merge / Disband toolbar for currently highlighted army card
        local ty = rec.y + 188
        if engine.ui.button({ x = rec.x + 14, y = ty, w = 44, h = 30 }, "<", { font = ui_skin.fonts.header }) then
            local ok, ni = campaign_state.reorder_unit(army, self.selected_slot, -1)
            if ok then self.selected_slot = ni; sfx.play_ui("ui_click") end
        end
        if engine.ui.button({ x = rec.x + 62, y = ty, w = 44, h = 30 }, ">", { font = ui_skin.fonts.header }) then
            local ok, ni = campaign_state.reorder_unit(army, self.selected_slot, 1)
            if ok then self.selected_slot = ni; sfx.play_ui("ui_click") end
        end
        if engine.ui.button({ x = rec.x + 112, y = ty, w = 78, h = 30 }, "Merge", { font = ui_skin.fonts.header }) then
            local m = campaign_state.merge_wounded(army)
            campaign_state.banner_msg  = (m > 0) and ("Merged " .. m .. " wounded regiment(s).") or "No wounded pairs to merge."
            campaign_state.banner_time = 2.2
            sfx.play_ui("ui_switch")
        end
        if engine.ui.button({ x = rec.x + 196, y = ty, w = 80, h = 30 }, "Disband", { font = ui_skin.fonts.header }) then
            local ok, msg = campaign_state.disband_unit(army, self.selected_slot)
            if ok then self.selected_slot = math.max(1, math.min(#army.roster, self.selected_slot)) end
            campaign_state.banner_msg  = msg or ""
            campaign_state.banner_time = 2.0
            sfx.play_ui("ui_click")
        end

        -- 5. Bottom-Center Army Roster Card Strip
        local card_w, card_h, gap = 74, 104, 6
        local strip_w = math.max(180, #army.roster * card_w + math.max(0, #army.roster - 1) * gap + 22)
        local tray = engine.ui.anchor_rect("bottom_center", 120, 10, strip_w, card_h + 20)
        self.hud_rects[#self.hud_rects + 1] = tray
        engine.ui.panel(tray)

        for i, u in ipairs(army.roster) do
            local arch = tuning.archetypes[u.archetype] or tuning.archetypes.swordsman
            local cr = { x = tray.x + 11 + (i - 1) * (card_w + gap), y = tray.y + 10, w = card_w, h = card_h }
            local clicked = engine.ui.unit_card(cr, {
                portrait     = ui_skin.get_icon(arch.portrait_key),
                label        = (u.archetype == "general") and "GEN" or arch.short,
                count_text   = tostring(u.men),
                hp           = u.men / math.max(1, u.max_men),
                morale       = 1.0,
                hp_color     = tuning.colors.hp_green,
                morale_color = tuning.colors.morale_gold,
                accent       = (u.archetype == "general") and tuning.colors.gold or tuning.colors.player_primary,
                selected     = (self.selected_slot == i),
                font         = ui_skin.fonts.header,
            })
            if clicked then
                self.selected_slot = i
                sfx.play_ui("ui_click")
            end
        end
    end

    -- 6. Pre-Battle Engagement Modal (Fight Live 3D Battle in T07 OR Auto-Resolve!)
    if self.pending_battle then
        local pb = self.pending_battle
        engine.ui.dim_backdrop(0.58)
        local pw, ph = 560, 260
        local box = engine.ui.anchor_rect("center", 0, 0, pw, ph)
        self.hud_rects[#self.hud_rects + 1] = box
        engine.ui.panel(box)

        engine.ui.label("BATTLE FOR " .. string.upper(pb.settlement.name), vw * 0.5, box.y + 22, 26, tuning.colors.gold, "center", ui_skin.fonts.title)
        engine.ui.label(string.format("Your Host (%d regiments) vs. Enemy Garrison (%d regiments)",
                        #pb.player_army.roster, #pb.enemy_roster),
                        vw * 0.5, box.y + 66, 15, tuning.colors.parchment, "center", ui_skin.fonts.body)

        local by = box.y + ph - 72
        if engine.ui.button({ x = box.x + 28, y = by, w = 175, h = 42 }, "FIGHT 3D BATTLE", { font = ui_skin.fonts.header }) then
            sfx.play_horn(0.55)
            engine.scene.load("t07_morale_audio_ai", {
                campaign_battle = {
                    settlement_id   = pb.settlement.id,
                    settlement_name = pb.settlement.name,
                    player_roster   = pb.player_army.roster,
                    enemy_roster    = pb.enemy_roster,
                },
            })
            return
        end
        if engine.ui.button({ x = box.x + 215, y = by, w = 160, h = 42 }, "AUTO-RESOLVE", { font = ui_skin.fonts.header }) then
            local p_str, e_str = #pb.player_army.roster, #pb.enemy_roster
            local won = (p_str >= e_str)
            for _, u in ipairs(pb.player_army.roster) do
                if u.archetype ~= "general" then
                    u.men = math.max(4, math.floor(u.men * (won and 0.80 or 0.55)))
                end
            end
            campaign_state.apply_battle_result(pb.settlement.id, won, pb.player_army.roster)
            self:spawn_settlement_flag(pb.settlement)
            self:rebuild_army_pawns()
            self.pending_battle = nil
            sfx.play_ui("settlement_capture", 0.65)
            return
        end
        if engine.ui.button({ x = box.x + 388, y = by, w = 144, h = 42 }, "RETREAT", { font = ui_skin.fonts.header }) then
            self.pending_battle = nil
            sfx.play_ui("ui_click")
        end
    elseif campaign_state.check_campaign_victory() then
        engine.ui.dim_backdrop(0.58)
        local box = engine.ui.anchor_rect("center", 0, 0, 520, 220)
        self.hud_rects[#self.hud_rects + 1] = box
        engine.ui.panel(box)
        engine.ui.label("REALM CONQUERED!", vw * 0.5, box.y + 28, 30, tuning.colors.gold, "center", ui_skin.fonts.title)
        engine.ui.label("All enemy provinces have fallen under your banner in " .. campaign_state.turn .. " turns!",
                        vw * 0.5, box.y + 78, 15, tuning.colors.parchment, "center", ui_skin.fonts.body)
        if engine.ui.button({ x = vw * 0.5 - 110, y = box.y + 144, w = 220, h = 40 }, "NEW CAMPAIGN", { font = ui_skin.fonts.header }) then
            campaign_state.reset()
            engine.scene.reload()
        end
    end
end

return scene
'@

# =============================================================================
# 10. Update scenes/hub.lua (unlock T07 & T08 + route T01-T06 via non-freezing loading screen)
# =============================================================================
Write-GameFile -RelPath "scenes/hub.lua" -Content @'
-- Ski Total War - Main Hub & Complete 8-Rung Test-Scene Ladder (Non-Freezing Transitions)
local tuning  = require("shared.tuning")
local ui_skin = require("shared.ui_skin")
local sfx     = require("shared.sfx")

local scene = {}

local LADDER = {
    { id = "t01_battlefield_cam", title = "T01  Battlefield & RTS Camera",     staged = false, desc = "Semi-flat valley, GPU skinning, RTS zoom & pitch" },
    { id = "t02_mouse_selection", title = "T02  Mouse Selection & Groups",     staged = false, desc = "Per-soldier rings, gold marquee, 1-6, 3D cards" },
    { id = "t03_formations_drag", title = "T03  RMB Formations & March",       staged = false, desc = "RMB drag width/facing ghosting & 2-opt reforming" },
    { id = "t04_hud_unit_cards",  title = "T04  Battle HUD, Deploy & Marker",  staged = false, desc = "Bird's-Eye deploy, marker chalk, stats & General" },
    { id = "t05_melee_cavalry",   title = "T05  Melee Clash & Cavalry Charge", staged = false, desc = "Mass/momentum knockback, spears & Hammer & Anvil" },
    { id = "t06_archers_volleys", title = "T06  Archers & Parabolic Volleys",  staged = false, desc = "Firing arcs, 3D arrow trails & skirmish mode" },
    { id = "t07_morale_audio_ai", title = "T07  Full Skirmish (Morale & AI)",  staged = true,  desc = "Routing, General Rally/Inspire & tactical AI" },
    { id = "t08_campaign_map",    title = "T08  3D Campaign Map & Army Prep",  staged = true,  desc = "Turn map, flags, recruit/merge & live 3D battles" },
}

function scene:on_enter()
    engine.time.set_scale(1.0)
    engine.tactical.clear()
    ui_skin.apply()
    sfx.stop_battlefield_wind()

    engine.terrain.create_hills(48, 120.0, 1.8, 120.0, 0.0, tuning.colors.terrain_tint, false)
    engine.env.apply_preset("day")
    engine.env.set_sun_angles(44.0, 34.0)
    engine.env.set_fog(true, 42.0, 0.014)
    engine.env.set_style("clean_cel")

    engine.camera.set_mode("orbital")
    engine.camera.set_target(0.0, 1.2, 0.0)
    engine.camera.set_orbital({ yaw_deg = 25.0, pitch_deg = 22.0, distance = 36.0, auto_speed = 5.0 })
end

function scene:on_update(dt)
    if engine.input.is_pressed("esc") then
        engine.scene.quit()
    end
end

function scene:on_draw_ui()
    engine.ui.set_focus(-1)
    local vw = engine.ui.virtual_size()
    engine.ui.dim_backdrop(0.45)

    local panel_w, panel_h = 840, 610
    local box = engine.ui.anchor_rect("center", 0, 0, panel_w, panel_h)
    engine.ui.panel(box)

    local hdr = { x = box.x + 22, y = box.y + 18, w = panel_w - 44, h = 76 }
    engine.ui.panel(hdr, { tint = { 210, 194, 162, 255 } })

    local icon = ui_skin.get_icon("hud_banner")
    if icon then
        engine.ui.image(icon, { x = hdr.x + 22, y = hdr.y + 16, w = 44, h = 44 }, tuning.colors.gold)
        engine.ui.image(icon, { x = hdr.x + hdr.w - 66, y = hdr.y + 16, w = 44, h = 44 }, tuning.colors.gold)
    end
    engine.ui.label("SKI TOTAL WAR", vw * 0.5, hdr.y + 12, 34, tuning.colors.gold, "center", ui_skin.fonts.title)
    engine.ui.label("COMPLETE TEST-SCENE LADDER  |  T01 - T08 READY",
                    vw * 0.5, hdr.y + 52, 13, tuning.colors.parchment, "center", ui_skin.fonts.header)

    local col_w = 382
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
        engine.ui.panel(slot_rect, { tint = { 255, 255, 255, 238 } })

        local btn_rect = { x = rx + 12, y = ry + 12, w = col_w - 24, h = 42 }
        if engine.ui.button(btn_rect, item.title, { enabled = true, font = ui_skin.fonts.header }) then
            sfx.play_horn(0.45)
            if item.staged then
                engine.scene.load(item.id)
            else
                engine.scene.load("loading", {
                    target   = item.id,
                    title    = item.title,
                    subtitle = item.desc,
                })
            end
        end
        engine.ui.label(item.desc, rx + 16, ry + 62, 13, tuning.colors.parchment, "left", ui_skin.fonts.body)
    end

    local quit_rect = { x = vw * 0.5 - 120, y = box.y + panel_h - 56, w = 240, h = 38 }
    if engine.ui.button(quit_rect, "QUIT TO DESKTOP", { font = ui_skin.fonts.header }) then
        sfx.play_ui("ui_click")
        engine.scene.quit()
    end
end

return scene
'@

# =============================================================================
# 11. Update main.lua (register loading, t07, t08 + full t01 -> t08 headless smoke test)
# =============================================================================
Write-GameFile -RelPath "main.lua" -Content @'
-- Ski Total War - Entry Point & Full Scene Registration (T01 -> T08 + Loading Screen)
local ui_skin = require("shared.ui_skin")
local sfx     = require("shared.sfx")

local function bind_any(action, tokens)
    engine.input.clear_action(action)
    for _, tok in ipairs(tokens) do
        engine.input.bind(action, tok)
    end
end

local function setup_rts_bindings()
    -- Mouse-only PC RTS: disable engine's default gamepad/keyboard UI confirm & stick drift
    engine.input.clear_action("confirm")
    engine.input.clear_action("cancel")
    engine.input.set_deadzone(0.85)

    bind_any("lmb",   { "mouse_left" })
    bind_any("rmb",   { "mouse_right" })
    bind_any("mmb",   { "mouse_middle" })
    bind_any("shift", { "key_left_shift", "key_right_shift", "key_lshift", "key_rshift" })
    bind_any("ctrl",  { "key_left_control", "key_right_control", "key_left_ctrl", "key_right_ctrl", "key_lctrl", "key_rctrl" })
    bind_any("alt",   { "key_left_alt", "key_right_alt", "key_lalt", "key_ralt" })
    bind_any("space", { "key_space" })
    bind_any("esc",   { "key_escape", "key_esc" })
    bind_any("pause", { "key_p" })
    bind_any("toggle_run",      { "key_r" })
    bind_any("toggle_guard",    { "key_g" })
    bind_any("toggle_skirmish", { "key_k" })
    bind_any("toggle_fire",     { "key_f" })
    bind_any("halt",            { "key_h", "key_backspace" })
    bind_any("toggle_stats",    { "key_i" })
    bind_any("toggle_marker",   { "key_m" })
    bind_any("toggle_birdseye", { "key_v" })
    bind_any("cycle_style",     { "key_f2" })
    bind_any("select_all",      { "key_tab" })

    for i = 1, 6 do
        bind_any("group_" .. i, { "key_" .. i })
    end
end

setup_rts_bindings()
ui_skin.load_persistent()
sfx.load_persistent()

engine.scene.register("hub",                 "scenes/hub.lua")
engine.scene.register("loading",             "scenes/loading.lua")
engine.scene.register("t01_battlefield_cam", "scenes/tests/t01_battlefield_cam.lua")
engine.scene.register("t02_mouse_selection", "scenes/tests/t02_mouse_selection.lua")
engine.scene.register("t03_formations_drag", "scenes/tests/t03_formations_drag.lua")
engine.scene.register("t04_hud_unit_cards",  "scenes/tests/t04_hud_unit_cards.lua")
engine.scene.register("t05_melee_cavalry",   "scenes/tests/t05_melee_cavalry.lua")
engine.scene.register("t06_archers_volleys", "scenes/tests/t06_archers_volleys.lua")
engine.scene.register("t07_morale_audio_ai", "scenes/tests/t07_morale_audio_ai.lua")
engine.scene.register("t08_campaign_map",    "scenes/tests/t08_campaign_map.lua")

-- Headless CI smoke harness: verifies every single rung t01 -> t08 end-to-end
if engine.headless then
    local order = {
        { name = "t01_battlefield_cam", frames = 4 },
        { name = "t02_mouse_selection", frames = 4 },
        { name = "t03_formations_drag", frames = 6 },
        { name = "t04_hud_unit_cards",  frames = 5 },
        { name = "t05_melee_cavalry",   frames = 12 },
        { name = "t06_archers_volleys", frames = 16 },
        { name = "t07_morale_audio_ai", frames = 20 },
        { name = "t08_campaign_map",    frames = 8 },
    }
    local idx = 1
    local fcnt = 0
    engine.scene.register("_headless_smoke", {
        on_enter = function()
            engine.log("[SkiTotalWar] Headless smoke test starting (t01 -> t08)...")
            engine.scene.load(order[1].name, { headless_smoke = true })
        end,
    })
    _G.SKI_RTS_HEADLESS_SMOKE = {
        advance = function(current_name)
            local cur = order[idx]
            if not cur or current_name ~= cur.name then return end
            fcnt = fcnt + 1
            if fcnt >= cur.frames then
                idx = idx + 1
                fcnt = 0
                if idx <= #order then
                    engine.scene.load(order[idx].name, { headless_smoke = true })
                else
                    engine.log("[SkiTotalWar] Headless smoke test PASSED (all 8 scenes t01 -> t08 verified).")
                    engine.scene.quit()
                end
            end
        end,
    }
    engine.scene.load("_headless_smoke")
else
    engine.scene.load("hub")
end
'@

Write-Host "`nPhase 3D complete!" -ForegroundColor Green
Write-Host "  1) Headless CI check: .\cmake-build-debug\ski.exe --headless games\ski_total_war" -ForegroundColor Yellow
Write-Host "  2) Launch windowed:   .\cmake-build-debug\ski.exe games\ski_total_war" -ForegroundColor Yellow