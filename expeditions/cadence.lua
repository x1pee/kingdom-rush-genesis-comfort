-- Match the simulation's internal skill IDs. Some positions in the
-- radial menu have a different ID (for example the archer stun).
local M={}
local slots={archers={a="C",c="A"},culverine={a="C",c="A"},knights={a="B",b="A"}}
local names={light_priestess="PRIESTESS",sunray_master="SUNRAY"}
-- Preserve the first purchase and trim later recovery only where the
-- damage, area or control improvement leaves room for more casts.
local curves={
    archers={a={15,14,13}},
    ranger={a={15,14,13},b={25,23,21}},
    catapult={a={15,14,13}},
    wizard={a={20,18,16},c={25,23,21}},
    forger={a={18,17,16},b={20,19,18}},
    culverine={a={16,15,14}},
    light_priestess={a={12,11,10}},
    alchemist={a={15,14,13}},
    tree={a={20,19,18},c={14,13,12}},
    miners={a={20,19,18}},
    wildcat={a={15,14,13},b={12,11,10}},
    sniper={b={12,11,10}},
}
local function adjust(powers,kind)
    for slot,curve in pairs(curves[kind]) do
        local p=powers["skill_"..slot]
        local cd=p and p.cooldown
        if type(cd)=="table" and cd[1]==curve[1] then
            -- Do not overwrite another mod's custom cooldown table.
            if (cd[2]==cd[1] and cd[3]==cd[1]) then
                cd[2],cd[3]=curve[2],curve[3]
            end
        end
    end
end
local seen=setmetatable({},{__mode="k"})
function M.apply(e)
    local kind=type(e.tower)=="table" and e.tower.type
    if not kind then kind=(e.template_name or ""):match("^[%a]+_(.+)_lvl4$") end
    if not curves[kind] or not e.powers then return end
    if seen[e]~=e.powers then
        adjust(e.powers,kind)
        seen[e]=e.powers
    end
    -- Archers have scalar timers. The second attack belongs to the stun.
    -- Never change the timestamp, the first attack or the other tower.
    if kind=="archers" then
        local power=e.powers.skill_a
        local level=power and power.level
        local shot=e.attacks and e.attacks.list and e.attacks.list[2]
        local cd=shot and shot.cooldown
        if level and (cd==15 or cd==14 or cd==13) then
            local interval=curves.archers.a[level] or 15
            shot.cooldown=interval
            if type(power.cooldown)=="number" then power.cooldown=interval end
        end
    end
end
local function number(n,ru)
    local v=tostring(n)
    if ru then v=v:gsub("%.",",") end
    return v
end
local function value(x,i)
    if type(x)=="table" then return x[i] end
    return x
end
local function seconds(n,ru)
    return number(n,ru)..(ru and " с." or "s.")
end
local function timing(k,slot,p,i,ru,b)
    if k=="knights" and slot=="b" then return end -- continuous recovery
    if k=="elven_barrack" and slot=="a" then
        return (ru and "Шанс " or "Chance ")..math.floor(p.chance[i]*100+.5).."%."
    end
    if k=="sunray_master" and slot=="a" then
        return (ru and "Возрождение " or "Respawn ")..seconds(value(p.soldier.dead_lifetime,i),ru)
    end
    if k=="miners" and slot=="c" then
        return (ru and "Добыча раз в " or "Income every ")..seconds(value(b.gold_generation.tick_cooldown,4),ru)
    end
    local cd=value(p.cooldown,i)
    if type(cd)~="number" then return end
    if k=="archers" and slot=="a" and cd==15 then cd=curves.archers.a[i] end
    -- These descriptions already interpolate the actual cooldown or respawn.
    if k=="catapult" and slot=="c" or k=="tree" and slot=="b" or k=="alchemist" and slot=="b" then return end
    return (ru and "Перезарядка " or "Cooldown ")..seconds(cd,ru)
end
local original=setmetatable({},{__mode="k"})
local function describe(msgs,key,hint)
    local text=msgs and msgs[key]
    if type(text)~="string" or not hint then return end
    local base=original[msgs] or {}
    original[msgs]=base
    if not base[key] or text~=base[key].output then base[key]={input=text} end
    local entry=base[key]
    entry.output=hint.." "..entry.input
    msgs[key]=entry.output
end
function M.install()
    local stats=package.loaded["data.balance.balance"]
    local lang=package.loaded.i18n
    local msgs=lang and lang.msgs
    if not stats or not stats.towers then return end
    -- The stock English rank III trap reads rank II's timer.
    local trap="TOWER_CATAPULT_4_SKILL_C_3_DESCRIPTION"
    if msgs and msgs.en and type(msgs.en[trap])=="string" then
        msgs.en[trap]=msgs.en[trap]:gsub("skill_c%.cooldown%[2%]","skill_c.cooldown[3]")
    end
    if msgs and stats.specials then
        local stage=stats.specials.stage_23
        local bear=stage and stage.druid and stage.druid.bear
        if bear and bear.respawn_time then
            for i=1,2 do
                local key="TOWER_STAGE_23_DRUID_SKILL_B_"..i.."_DESCRIPTION"
                describe(msgs.ru,key,"Возрождение "..seconds(bear.respawn_time,true))
                describe(msgs.en,key,"Respawn "..seconds(bear.respawn_time,false))
            end
        end
    end
    for kind,b in pairs(stats.towers) do
        if curves[kind] then
            adjust(b,kind)
            -- Entity templates can hold copies made before mod initialization.
            local db=package.loaded.entity_db
            if db and db.get_template then
                local ok,tower=pcall(db.get_template,db,"tower_"..kind.."_lvl4")
                if ok and tower and tower.powers then adjust(tower.powers,kind) end
                if kind=="wildcat" or kind=="tree" then
                    local valid,unit=pcall(db.get_template,db,"soldier_"..kind.."_lvl4")
                    if valid and unit and unit.powers then adjust(unit.powers,kind) end
                end
            end
        end
        if type(b)=="table" and b.skill_a and msgs then
            local name=names[kind] or kind:upper()
            for _,slot in ipairs({"a","b","c"}) do
                local p=b["skill_"..slot]
                local ui=slots[kind] and slots[kind][slot] or slot:upper()
                for i=1,p and type(p.price)=="table" and #p.price or 0 do
                    local key="TOWER_"..name.."_4_SKILL_"..ui.."_"..i.."_DESCRIPTION"
                    describe(msgs.ru,key,timing(kind,slot,p,i,true,b))
                    describe(msgs.en,key,timing(kind,slot,p,i,false,b))
                end
            end
        end
    end
end
return M
