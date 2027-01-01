-- Battle-local veterancy. Read damage *after* the native health system.
local M={}
local min,max,floor=math.min,math.max,math.floor
local thresholds={180,480,1000,1900,3300}
local factors={.8,.90,1,1.08,1.16,1.24}
local function hero(R,e)
    return e and not e.enemy and type(e.hero)=="table" and not e.hero.is_clone and not e.is_clone and (R.pack.tactics.profiles[e.template_name] or R.pack.tactics.guests and R.pack.tactics.guests[e.template_name])
end
local function roster(R,e)
    local v=R.roster[e]
    if v then return v end
    v={rank=0,xp=0,done=0,taken=0,kills=0,applied=1,bonus=0,report=0}
    -- A respawn can replace the table. Carry counters only, never the old
    -- entity's modifiers, HP, animation state or recent attack timestamps.
    local prior=R.fallen[e.template_name]
    if prior and prior.dead and not e.health.dead then
        v.rank,v.xp,v.done,v.taken,v.kills=prior.rank,prior.xp,prior.done,prior.taken,prior.kills
        v.healed,v.peak,v.deaths=prior.healed,prior.peak,prior.deaths
        R.fallen[e.template_name]=nil
    end
    R.roster[e]=v
    return v
end
local function attributes(R,e,v)
    if not e.unit or not e.health or e.health.dead or e.health.hp<=0 then return end
    local h=e.health
    local wall=e.template_name=="hero_malik"
    local factor=factors[v.rank+1]*(wall and .75 or 1)
    if wall then
        local seconds=14-v.rank
        h.dead_lifetime=min(tonumber(h.dead_lifetime) or seconds,seconds)
    end
    if factor~=v.applied and type(e.unit.damage_factor)=="number" then
        e.unit.damage_factor=e.unit.damage_factor/v.applied*factor
        v.applied=factor
    end
    -- Rank health is a flat reserve. Keep permanent level-ups and temporary buffs.
    if v.level~=e.hero.level or v.rank~=v.last then
        local stats=package.loaded["data.balance.balance"]
        local spec=type(stats)=="table" and stats.heroes and stats.heroes[e.template_name]
        local hp=spec and spec.hp_max[e.hero.level or 1]
        if hp and h.hp_max==hp then v.bonus=0 end
        local natural=hp or max(1,h.hp_max-v.bonus)
        local bonus=floor(natural*(wall and (.45+.10*v.rank) or .025*v.rank)+.50000001)
        local gain=bonus-v.bonus
        local previous=h.hp_max
        h.hp_max=max(1,previous+gain)
        if wall and v.bonus==0 and previous>0 then
            -- Preserve the health fraction of an already wounded spawn.
            h.hp=max(1,min(h.hp_max,floor(h.hp*h.hp_max/previous+.5)))
        else
            h.hp=min(h.hp_max,h.hp+max(0,gain))
        end
        v.bonus,v.level,v.last=bonus,e.hero.level,v.rank
    end
end
local function award(R,e,v,credit)
    v.xp=v.xp+credit
    while v.rank<5 and v.xp>=thresholds[v.rank+1] do
        v.rank=v.rank+1
        R.pack.trace.event(R,e,"rank",nil,string.format("%d xp=%d kills=%d",v.rank,v.xp,v.kills))
    end
end
local function resolve(R,st,d)
    local units=st.entities
    local target=units[d.target_id]
    if not (target and target.health) then return end
    local source=units[d.source_id]
    local owner=units[d.xp_dest_id]
    if not hero(R,owner) then owner=source end
    if not hero(R,owner) and source then
        local credit=source.bullet or source.aura or source.modifier
        if credit then owner=units[credit.xp_dest_id or credit.source_id] end
    end
    local amount=min(tonumber(d.damage_applied) or 0,target.health.hp_max)
    if amount<=0 then return end
    local now=st.tick_ts
    local trace=R.pack.trace
    local body=target.enemy and R.recovery and R.recovery[target]
    if body and not target.health.ignore_damage and not target.health.invulnerable then
        body.incoming=(body.incoming or 0)+amount
    end
    if source and source.bullet and not source.enemy then
        source=units[source.bullet.source_id] or source
    end
    if hero(R,target) and source and source.enemy then
        local v=roster(R,target)
        v.taken=v.taken+amount
        v.attacker,v.hit=source,now
        if source.ranged then v.volley=now end
        award(R,target,v,min(amount,80)*.4)
        trace.event(R,target,"hurt",source,"loss="..amount)
    elseif target.enemy and hero(R,owner) then
        local v=roster(R,owner)
        local kill=target.health.hp<=0 or target.health.dead
        v.done=v.done+amount
        if kill then v.kills=v.kills+1 end
        local a,b=owner.pos,target.pos
        local dist=a and b and math.sqrt((a.x-b.x)^2+((a.y-b.y)/.7)^2) or 0
        if dist<62 then v.close=now else v.far=now end
        if v.lastTarget and v.lastTarget~=target.id and now-v.attack<.65 then v.group=now end
        v.lastTarget,v.attack,v.distance=target.id,now,dist
        if kill then v.kill=now end
        award(R,owner,v,amount+(kill and 12 or 0))
        if kill or now>=(v.nextLog or 0) then
            trace.event(R,owner,kill and "kill" or "hit",target,string.format("dealt=%d d=%d",amount,dist))
            v.nextLog=now+.65
        end
    end
end
function M.damage(R,st)
    if R.battle~=st or st.paused then return end
    for _,d in ipairs(st.damage_queue or {}) do
        if not R.counted[d] and (tonumber(d.damage_applied) or 0)>0 then
            R.counted[d]=true
            resolve(R,st,d)
        end
    end
end
function M.start(R,st)
    if R.serviceStore==st then return end
    R.serviceStore=st
    R.roster,R.fallen={},{}
    R.counted=setmetatable({},{__mode="k"})
    local sim=package.loaded["klove.simulation"]
    local list=sim and sim.systems_on_update
    R.observer=false
    if list then
        for i,system in ipairs(list) do
            if system.name=="health" then
                if not (list[i+1] and list[i+1].name=="genesis_service") then
                    table.insert(list,i+1,{name="genesis_service",on_update=function(_,dt,ts,store)
                        local ok,err=pcall(M.damage,R,store)
                        if not ok and not R.failed.damage then R.failed.damage=tostring(err) R.log(err) end
                    end})
                end
                if R.pack.recovery and R.pack.recovery.before_damage and
                    not (list[i-1] and list[i-1].name=="genesis_healing") then
                    table.insert(list,i,{name="genesis_healing",on_update=function(_,dt,ts,store)
                        if R.failed.preheal then return end
                        local ok,err=pcall(R.pack.recovery.before_damage,R,store)
                        if not ok then R.failed.preheal=tostring(err) R.log(err) end
                    end})
                end
                R.observer=true
                break
            end
        end
    end
    R.pack.trace.event(R,nil,"observer",nil,R.observer and "simulation" or "gui")
end
function M.tick(R,st)
    if not R.observer or R.failed.damage then M.damage(R,st) end
    for _,e in pairs(st.entities) do
        if hero(R,e) and e.health and e.id then
            local v=roster(R,e)
            if v.dead and not e.health.dead then
                v.close,v.far,v.group,v.kill,v.hit,v.volley=nil,nil,nil,nil,nil,nil
                v.lastTarget,v.attack,v.distance,v.attacker=nil,nil,nil,nil
                if R.fallen[e.template_name]==v then R.fallen[e.template_name]=nil end
                if e.unit and e.unit.damage_factor==1 then v.applied=1 end
                v.last=nil
                local stats=package.loaded["data.balance.balance"]
                local spec=type(stats)=="table" and stats.heroes and stats.heroes[e.template_name]
                if spec and e.health.hp_max==spec.hp_max[e.hero.level or 1] then v.bonus=0 end
            end
            if e.health.dead and not v.dead then R.fallen[e.template_name]=v end
            if not R.failed.damage then attributes(R,e,v) end
            if e.health.dead and not v.dead then
                v.deaths=(v.deaths or 0)+1
                R.pack.trace.event(R,e,"death",v.attacker,"revive="..tostring(e.health.dead_lifetime))
            end
            v.dead=e.health.dead
            if st.tick_ts>=v.report then
                R.pack.trace.event(R,e,"totals",nil,string.format("rank=%d xp=%d kills=%d dealt=%d taken=%d maxhp=%d healed=%d peak=%.1f deaths=%d",
                    v.rank,v.xp,v.kills,v.done,v.taken,e.health.hp_max,v.healed or 0,v.peak or 0,v.deaths or 0))
                v.report=st.tick_ts+15
            end
        end
    end
end
function M.progress(R,e)
    local v=R.roster[e]
    if not v then return end
    local base=thresholds[v.rank] or 0
    return v.rank,v.rank<5 and (v.xp-base)/(thresholds[v.rank+1]-base) or 0
end
return M
