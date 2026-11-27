local Upgrades = {}

Upgrades.CATALOG = {
    {
        id = "rapid_fire",
        title = "Overclocked Barrel",
        accent = "gold",
        body = "+25% fire rate and faster projectile speed.",
        apply = function(run)
            run.fire_rate = run.fire_rate * 1.25
            run.bullet_speed = run.bullet_speed + 8.0
        end
    },
    {
        id = "power_shot",
        title = "Heavy Caliber",
        accent = "orange",
        body = "+16 projectile damage with stronger knockback.",
        apply = function(run)
            run.bullet_damage = run.bullet_damage + 16
        end
    },
    {
        id = "multishot",
        title = "Split Volley",
        accent = "skyblue",
        body = "+1 extra projectile fired in a tight fan.",
        max_rank = 3,
        apply = function(run)
            run.multishot = run.multishot + 1
        end
    },
    {
        id = "orbit_blade",
        title = "Orbital Saw",
        accent = "magenta",
        body = "Adds a spinning blade orbiting you that shreds foes.",
        max_rank = 4,
        apply = function(run)
            run.orbit_blades = run.orbit_blades + 1
        end
    },
    {
        id = "turbo_boots",
        title = "Kinetic Thrusters",
        accent = "lime",
        body = "+15% move speed and shorter dash cooldown.",
        max_rank = 4,
        apply = function(run)
            run.move_speed = run.move_speed * 1.15
            run.dash_cooldown = math.max(0.65, run.dash_cooldown * 0.82)
        end
    },
    {
        id = "shock_dash",
        title = "Shockwave Dash",
        accent = "purple",
        body = "Dashing triggers a radial blast that damages nearby enemies.",
        max_rank = 1,
        apply = function(run)
            run.dash_blast = true
        end
    },
    {
        id = "vitality",
        title = "Reinforced Core",
        accent = "red",
        body = "+30 Max HP and immediately restores 45 HP.",
        apply = function(run)
            run.max_hp = run.max_hp + 30
            run.hp = math.min(run.max_hp, run.hp + 45)
        end
    },
    {
        id = "magnet",
        title = "Flux Magnet",
        accent = "yellow",
        body = "+55% XP gem pickup radius.",
        max_rank = 3,
        apply = function(run)
            run.pickup_radius = run.pickup_radius * 1.55
        end
    },
}

function Upgrades.roll(run, count)
    local pool = {}
    for _, u in ipairs(Upgrades.CATALOG) do
        local rank = run.upgrade_ranks[u.id] or 0
        if not u.max_rank or rank < u.max_rank then
            pool[#pool + 1] = u
        end
    end

    -- Fisher-Yates shuffle
    for i = #pool, 2, -1 do
        local j = math.random(1, i)
        pool[i], pool[j] = pool[j], pool[i]
    end

    local picks = {}
    for i = 1, math.min(count, #pool) do
        picks[i] = pool[i]
    end
    return picks
end

function Upgrades.apply(run, upgrade)
    local rank = (run.upgrade_ranks[upgrade.id] or 0) + 1
    run.upgrade_ranks[upgrade.id] = rank
    upgrade.apply(run)
end

return Upgrades