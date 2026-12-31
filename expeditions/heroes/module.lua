-- Battle recovery is independent of idle regen. Neither template stats nor saves change.
local M = {}
local band = require("bit").band
local min, max, floor = math.min, math.max, math.floor
local db
local step = 0.25
local function flagged(e, flag)
    local f = e.vis and e.vis.flags
    return type(f) == "number" and type(flag) == "number" and band(f,flag) ~= 0
end

function M.is_ally(e)
    if not e or e.enemy or e.tower or e.tower_holder or e.barrack or flagged(e,F_ENEMY) then return false end
    local h = e.health
    if not h or h.dead or type(h.hp) ~= "number" or h.hp <= 0 or
       type(h.hp_max) ~= "number" or h.hp_max <= 0 then return false end
    return not not (e.soldier or e.hero or e.reinforcement or (e.unit and flagged(e,F_FRIEND)))
end

-- Percent of maximum HP per second. These are deliberately below native rest rates.
M.rates = {
    hero_gerald=.30, hero_rhodes=.29, hero_malik=.76, hero_connor=.55,
    hero_oni=.45, hero_princess=.50, hero_bolin=.70, hero_zefira=.70,
    hero_myriath=.76, hero_illiana=.68, hero_ignus=.52, hero_osnir=.40,
    hero_ashbite=.22, hero_drakkan=.27, hero_faustus=.24
}

local function base_rate(e)
    if e.expedition_role then
        return ({forge=.53,fern=.72,gale=.63,rock=.46,jay=.77})[e.expedition_role] or .6
    end
    if e.hero then return M.rates[e.template_name] or .55 end
    if e.expedition_unit then return ({.76,1.04,.85,.92})[e.expedition_unit] or .90 end
    if e.reinforcement then return .90 end
    if e.soldier and e.soldier.tower_id then
        if e.ranged then return .58 end
        return (e.health.armor or 0) >= .35 and .45 or .72
    end
    return .82
end

local function latest(list, now, result)
    if list then
        for _,a in pairs(list) do
            local ts = type(a) == "table" and a.ts
            if type(ts) == "number" and ts > result and ts <= now then result = ts end
        end
    end
    return result
end

local function live_enemy(e)
    return e and e.enemy and not e.pending_removal and not (e.hero or e.soldier or e.tower or flagged(e,F_FRIEND))
        and e.health and not e.health.dead and (e.health.hp or 0)>0
end

local function observe(store, e, state, now)
    local h = e.health
    local target = e.soldier and store.entities[e.soldier.target_id]
    if not live_enemy(target) then target = nil end
    if state.target ~= target then state.target, state.since = target, now end
    local hit = e.regen and e.regen.last_hit_ts
    local attack = latest(e.melee and e.melee.attacks, now, 0)
    attack = latest(e.ranged and e.ranged.attacks, now, attack)
    attack = latest(e.timed_attacks and e.timed_attacks.list, now, attack)
    if e.expedition_role or e.expedition_unit then attack=max(attack,e.expedition_strike or 0) end
    -- Snapshot pre-existing timestamps on spawn. Several skills start on cooldown.
    if state.hp then
        if (h.hp < state.hp and h.hp_max == state.hp_max) or
           (type(hit)=="number" and hit > 0 and hit <= now and hit ~= state.hit) then
            state.wound = now
        end
        if attack > state.attack then state.fired = now end
    end
    state.hp, state.hp_max, state.hit, state.attack = h.hp, h.hp_max, hit, attack
    if target then state.blocked = now end
    state.active = now - max(state.wound or -99, state.fired or -99, state.blocked or -99) <= 3.25
    state.rate = base_rate(e)
    state.support = 0
    if not state.active or h.hp >= h.hp_max then state.bank = 0 end
end

local function dist2(a,b)
    if not (a.pos and b.pos) then return math.huge end
    local x,y = a.pos.x-b.pos.x, a.pos.y-b.pos.y
    return x*x+y*y
end

local function assist(s, bonus)
    -- Overlapping banners keep the best effect.
    s.support = max(s.support, bonus)
end

local function strike(store, source, s, enemy, now, interval, scale)
    if not db or not store.damage_queue or not DAMAGE_PHYSICAL or not live_enemy(enemy)
        or enemy.health.ignore_damage or flagged(enemy,F_FLYING) or now < (s.ready or 0)
        or (source.unit and source.unit.is_stunned) or source.health.ignore_damage
        or not source.id or not enemy.id then return end
    local hit = db:create_entity("damage")
    local level = min(10, max(1, tonumber(source.hero.level) or 1))
    hit.source_id, hit.target_id, hit.damage_type = source.id, enemy.id, DAMAGE_PHYSICAL
    hit.value = floor((8 + level*2) * scale + .5)
    table.insert(store.damage_queue,hit)
    s.ready = now + interval
end

local function traits(store, e, states, allies, now)
    local s, name = states[e], e.template_name
    local hp = e.health.hp / e.health.hp_max
    local block = s.target and now-s.since or 0
    if name == "hero_oni" then
        if block >= 1 and block < 4 then s.rate = s.rate+.40 end
    elseif name == "hero_connor" then
        if hp < .4 then s.rate = s.rate+.50 end
    elseif name == "hero_malik" then
        if block >= 2 then s.rate = s.rate+.50 end
        if block >= 3 and (s.target.health.hp_max or 0) >= e.health.hp_max*1.5 and dist2(e,s.target)<=94^2 then
            strike(store,e,s,s.target,now,7,1.3)
        end
    elseif name == "hero_princess" then
        if s.target and s.wound and now-s.wound <= .5 and dist2(e,s.target)<=94^2 then
            strike(store,e,s,s.target,now,4,1)
        end
    elseif name == "hero_ignus" then
        if not s.target and s.blocked and now-s.blocked <= 2 then s.rate = s.rate+.60 end
        if block>=2 and dist2(e,s.target)<=94^2 and hp<.6 then
            strike(store,e,s,s.target,now,5,1.1)
        end
    elseif name == "hero_zefira" then
        if e.pos then
            if not s.anchorX then s.anchorX,s.anchorY = e.pos.x,e.pos.y end
            if (e.pos.x-s.anchorX)^2+(e.pos.y-s.anchorY)^2 >= 100^2 then
                s.anchorX,s.anchorY,s.mobile = e.pos.x,e.pos.y,now
            end
        end
        if s.mobile and now-s.mobile<=4 then s.rate=s.rate+.65 end
    else
        local paired, focus, best = false, nil, math.huge
        for i=1,#allies do
            local other = allies[i]
            local t = states[other]
            if e ~= other and t.active then
                local d = dist2(e,other)
                local kind = other.template_name or ""
                if name=="hero_bolin" and t.target and now-t.since >= 1 then
                    local distance = dist2(e,t.target)
                    if distance >= 70^2 and distance <= 200^2 and
                       (distance < best or distance == best and t.target.id < focus.id) then
                        focus,best=t.target,distance
                    end
                elseif name=="hero_gerald" and d<=105^2 and t.target then
                    assist(t,.45)
                    paired = true
                elseif name=="hero_rhodes" and d<=90^2 and block>=3 and other.health.hp<other.health.hp_max*.5 then
                    assist(t,.55)
                elseif name=="hero_myriath" and d<=130^2 and kind:find("^soldier_myriath_") then
                    assist(t,.95)
                    if t.target and dist2(e,t.target)<best and dist2(e,t.target)<=175^2 then
                        focus,best=t.target,dist2(e,t.target)
                    end
                    paired = true
                elseif name=="hero_drakkan" and d<=160^2 and kind=="soldier_drakkan_clone" then
                    assist(t,.55)
                    paired = true
                elseif name=="hero_illiana" and d<=165^2 and t.target and not s.target then
                    paired = true
                elseif name=="hero_osnir" and d<=120^2 and other.reinforcement then
                    assist(t,.55)
                elseif name=="hero_faustus" and d<=140^2 and kind:find("^soldier_faustus_husk") then
                    assist(t,.65)
                elseif name=="hero_ashbite" and d<=95^2 and t.target and other.health.hp<other.health.hp_max*.35 then
                    assist(t,.35)
                end
            end
        end
        if paired then
            local bonus = name=="hero_myriath" and .75 or name=="hero_illiana" and .45 or .20
            s.rate = s.rate + bonus
        end
        if focus then strike(store,e,s,focus,now,name=="hero_myriath" and 5 or 4,name=="hero_myriath" and .85 or 1.25) end
    end
end

function M.install(R)
    db = require("entity_db")
end

local session

-- UI and battle checks read the rate actually used by the last simulation tick.
function M.recovery(e)
    local s = session and session.states[e]
    if not s or not M.is_ally(e) then return end
    return s.per_second, s.active and e.health.hp < e.health.hp_max, s.restored or 0
end

function M.start(R, game)
    session = {store=game.store, elapsed=0, now=0, states=setmetatable({}, {__mode="k"})}
end

function M.tick(R, game, dt)
    local store = game and game.store
    if not store or not store.entities or store.paused or not dt or dt<=0 then return end
    if not session or session.store~=store then M.start(R,game) end
    local q = session
    q.elapsed = q.elapsed + dt
    if q.elapsed + 1e-8 < step then return end
    -- A long frame cannot retroactively credit several seconds of combat.
    local elapsed = min(.5,q.elapsed)
    q.now, q.elapsed = q.now + q.elapsed, 0
    local now = store.tick_ts or q.now
    local allies, states = {}, q.states
    for _,e in pairs(store.entities) do
        if e.enemy and R.pressure then R.pack.levels.spawn(R,e) end
        -- Disable only natural enemy recovery. Keep spell healing and unit scripts intact.
        if e.regen and type(e.regen.health)=="number" and e.regen.health~=0 then
            local owner=e.aura and e.ignore_base_regen and game.store.entities[e.aura.source_id]
            if e.enemy or (owner and owner.enemy) then e.regen.health=0 end
        end
        if not e.pending_removal and M.is_ally(e) then
            local s = states[e] or {bank=0}
            states[e],allies[#allies+1] = s,e
            observe(store,e,s,now)
            if s.target and not e.hero and e.soldier and now-s.since>=2 then
                local owner=store.entities[e.soldier.tower_id]
                local group=owner and owner.tower and owner.tower.type
                if group=="knights" or group=="elven_barrack" then assist(s,.28) end
            end
        else
            states[e]=nil
        end
    end
    for i=1,#allies do
        local e=allies[i]
        if e.hero and states[e].active and M.rates[e.template_name] then
            traits(store,e,states,allies,now)
        end
    end
    for i=1,#allies do
        local e=allies[i]
        local h,s=e.health,states[e]
        local factor = R.healing_factor and R.healing_factor(e) or 1
        if type(factor) ~= "number" or factor ~= factor then factor = 1 end
        local rate = min(2.5, (s.rate + s.support) * max(0, min(3, factor)))
        s.per_second = h.hp_max * rate / 100
        if s.active and h.hp < h.hp_max then
            s.bank = s.bank + s.per_second * elapsed
            local gain = min(floor(s.bank + 1e-8), h.hp_max - h.hp)
            if gain > 0 then
                s.bank = max(0, s.bank - gain)
                h.hp = h.hp + gain
                s.hp = h.hp
                s.restored = (s.restored or 0) + gain
            end
        end
    end
end
return M
