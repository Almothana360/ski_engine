local State = {}

State.PROFILE_FILE = "profile.json"
State.THEMES = { "day", "sunset", "night" }
State.STYLES = { "clean_cel", "comic_hatch", "halftone" }

State.profile = {
    best_score = 0,
    best_wave  = 1,
    total_kills = 0,
    runs_played = 0,
    theme_idx  = 1,
    style_idx  = 1,
}

State.run = {}

function State.load_profile()
    local data = engine.storage.load_json(State.PROFILE_FILE)
    if type(data) == "table" then
        State.profile.best_score  = tonumber(data.best_score)  or 0
        State.profile.best_wave   = tonumber(data.best_wave)   or 1
        State.profile.total_kills = tonumber(data.total_kills) or 0
        State.profile.runs_played = tonumber(data.runs_played) or 0
        State.profile.theme_idx   = tonumber(data.theme_idx)   or 1
        State.profile.style_idx   = tonumber(data.style_idx)   or 1
    end
end

function State.save_profile()
    return engine.storage.save_json(State.PROFILE_FILE, State.profile, true)
end

function State.current_theme()
    return State.THEMES[State.profile.theme_idx] or "day"
end

function State.current_style()
    return State.STYLES[State.profile.style_idx] or "clean_cel"
end

function State.cycle_theme()
    State.profile.theme_idx = (State.profile.theme_idx % #State.THEMES) + 1
    engine.env.apply_preset(State.current_theme())
    engine.env.set_outline(true, 0.0025, { 0.08, 0.09, 0.14 })
    State.save_profile()
end

function State.cycle_style()
    State.profile.style_idx = (State.profile.style_idx % #State.STYLES) + 1
    engine.env.set_style(State.current_style())
    State.save_profile()
end

function State.reset_run()
    State.run = {
        hp = 100,
        max_hp = 100,
        xp = 0,
        xp_next = 40,
        level = 1,
        wave = 1,
        kills = 0,
        score = 0,
        elapsed = 0.0,

        -- Upgradeable combat stats
        move_speed = 13.5,
        dash_speed = 46.0,
        dash_cooldown = 1.6,
        dash_blast = false,
        fire_rate = 3.2,       -- Shots per second
        bullet_speed = 65.0,
        bullet_damage = 28,
        multishot = 1,
        orbit_blades = 0,
        pickup_radius = 4.2,

        -- Upgrade level tracking
        upgrade_ranks = {},
        new_record = false,
    }
end

function State.commit_run_to_profile()
    local r = State.run
    State.profile.runs_played = State.profile.runs_played + 1
    State.profile.total_kills = State.profile.total_kills + (r.kills or 0)
    if (r.score or 0) > State.profile.best_score then
        State.profile.best_score = r.score
        r.new_record = true
    end
    if (r.wave or 1) > State.profile.best_wave then
        State.profile.best_wave = r.wave
    end
    State.save_profile()
end

return State