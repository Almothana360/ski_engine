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