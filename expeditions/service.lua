-- Battle-local experience, with a separate unlock schedule for finite waves.
local M={}
local min,max,floor=math.min,math.max,math.floor
local thresholds={180,480,1000,1900,3300}
local gates={.06,.20,.40,.60,.80}
-- Final bonuses in percent: reserve HP, damage (relative to stock), attacks/s,
-- recovery rate, attack reach, skill recharge reduction, aimed skill reach.
local kits={
    bolin   ={90,55,48,30,27,17,14,"late"},
    illiana ={67,43,52,36,19,23,14,"swift"},
    zefira  ={74,40,34,65,16,29,12,"caster"},
    myriath ={69,47,37,48,20,25,14,"late"},
    osnir   ={52,45,47,44,17,19,11,"swift"},
    ashbite ={65,42,29,51,13,22,10,"guard"},
    drakkan ={55,49,32,39,13,15,12,"late"},
    faustus ={59,36,29,50,16,27,17,"caster"},
    gerald  ={82,31,24,64,0,24,0,"guard"},
    rhodes  ={70,34,21,34,0,21,10,"guard"},
    malik   ={80,45,31,24,0,20,0,"guard"},
    connor  ={54,51,33,38,0,20,0,"swift"},
    oni     ={52,56,22,36,0,18,0,"late"},
    ignus   ={59,45,30,42,0,16,11,"swift"},
    princess={64,42,27,45,0,24,10,"caster"},
}
local fallback={56,35,25,35,12,16,8,"guard"}
local pace={
    swift={.24,.39,.61,.79,1}, guard={.34,.49,.65,.82,1},
    caster={.16,.33,.62,.77,1},late={.10,.22,.38,.67,1},
}
local function values(e,v)
    local name=(e.template_name or ""):gsub("^hero_","")
    local k=kits[name] or fallback
    local rank=v.rank
    local growth=pace[k[8]][rank] or 0
    local reserve=(k[8]=="guard" and pace.guard or pace.caster)[rank] or 0
    local speed=(k[8]=="swift" and pace.swift or pace.late)[rank] or 0
    local casting=({0,.14,.56,.67,1})[rank] or 0
    local reach=({.24,.34,.50,.83,1})[rank] or 0
    v.hpPct=(name=="malik" and .45 or 0)+k[1]*reserve/100
    v.dmg=(.80+(.20+k[2]/100)*growth)*(name=="malik" and .75 or 1)
    v.haste=k[3]*speed/100
    v.sustain=k[4]*growth/100
    v.reach=k[5]*reach/100
    v.hasteSkill=k[6]*casting/100
    v.castRange=k[7]*casting/100
end
local function schedule(R,st)
    local W=package.loaded.wave_db
    local start=tonumber(st.player_gold) or 0
    if W and W.initial_gold then
        local ok,g=pcall(W.initial_gold,W)
        if ok and tonumber(g) then start=max(start,tonumber(g)) end
    end
    R.fastRanks=start>=5000
    R.waves=tonumber(st.wave_group_total) or 0
    if R.waves<=0 and W and W.groups_count then
        local ok,n=pcall(W.groups_count,W)
        if ok then R.waves=tonumber(n) or 0 end
    end
    R.wave=tonumber(st.wave_group_number) or 0
end
local function limits(R,rank)
    local n=R.waves or 0
    local scale=n>0 and min(1.35,max(.25,n/15)) or 1
    if R.fastRanks then scale=scale*.36 end
    local gate=not R.fastRanks and n>0 and math.ceil(n*gates[rank]-1e-8) or 0
    return math.ceil(thresholds[rank]*scale),gate
end
local function advance(R,e,v)
    while v.rank<5 do
        local cost,gate=limits(R,v.rank+1)
        if v.xp<cost or (R.wave or 0)<gate then break end
        v.rank=v.rank+1
        R.pack.trace.event(R,e,"rank",nil,string.format("%d xp=%d kills=%d wave=%d",v.rank,v.xp,v.kills,R.wave))
    end
end
-- Per-instance fields only. An external buff or a level-up can replace a base.
local function field(v,o,key,mul,lower)
    if type(o[key])~="number" or o[key]<=0 then return end
    local r=v.fields[o]
    if not r then r={} v.fields[o]=r end
    local a=r[key]
    if not a then a={base=o[key]} r[key]=a end
    if a.out and o[key]~=a.out then a.base=o[key] end
    a.out=max(min(lower or 0,a.base),a.base*mul)
    o[key]=a.out
end
local function attacks(e,v)
    if v.rank==0 then return end
    v.fields=v.fields or setmetatable({},{__mode="k"})
    if e.template_name=="hero_osnir" then
        if type(e.walk_attack)=="table" then
            field(v,e.walk_attack,"cooldown",1/(1+v.haste),.25)
            field(v,e.walk_attack,"max_range",1+v.reach)
        end
        for _,id in ipairs({"antler_slam","stampede"}) do
            local a=e[id]
            if type(a)=="table" and not a.disabled then field(v,a,"cooldown",1-v.hasteSkill,1.5) end
        end
    end
    for _,key in ipairs({"ranged","melee","timed_attacks"}) do
        local lane=e[key]
        local list=lane and (lane.attacks or lane.list)
        if list then
            local marked=false
            for _,a in ipairs(list) do if a.basic_attack then marked=true break end end
            local shared=false
            for i,a in ipairs(list) do
                local entry=v.fields[a]
                local saved=entry and entry.cooldown
                local cd=saved and a.cooldown==saved.out and saved.base or a.cooldown
                local basic=key~="timed_attacks" and (a.basic_attack or not marked and i==1)
                if not a.disabled and not a.ultimate and not a.is_ultimate and not a.revive and not a.teleport then
                    if basic then
                        if a.shared_cooldown then shared=true end
                        local wind=tonumber(a.shoot_time) or tonumber(a.hit_time) or 0
                        field(v,a,"cooldown",1/(1+v.haste),wind+.08)
                        if key=="ranged" then field(v,a,"max_range",1+v.reach) end
                    elseif type(cd)=="number" and cd>=2 and cd<=45
                        and not a.shared_cooldown and not a.instakill then
                        field(v,a,"cooldown",1-v.hasteSkill,1.5)
                        if key~="melee" and type(a.max_range)=="number" and a.max_range>=70 and a.max_range<=450 then
                            field(v,a,"max_range",1+v.castRange)
                        end
                    end
                end
            end
            if shared then field(v,lane,"cooldown",1/(1+v.haste),.25) end
        end
    end
end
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
    if v.last~=v.rank or not v.dmg then values(e,v) end
    local factor=v.dmg
    if v.last~=v.rank or v.level~=e.hero.level or (R.battle.tick_ts>=(v.refresh or 0)) then
        attacks(e,v)
        v.refresh=R.battle.tick_ts+.35
    end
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
        local bonus=floor(natural*v.hpPct+.50000001)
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
    advance(R,e,v)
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
    R.swings={}
    schedule(R,st)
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
                        if R.pack.strike and not R.failed.strike then
                            local ok,err=pcall(R.pack.strike.before,R,store)
                            if not ok then R.failed.strike=tostring(err) R.log(err) end
                        end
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
    local wave=tonumber(st.wave_group_number) or 0
    local n=tonumber(st.wave_group_total) or 0
    if n>0 then R.waves=n end
    if wave~=R.wave then
        R.wave=wave
        R.pack.trace.event(R,nil,"wave",nil,tostring(wave).."/"..R.waves.." fast="..tostring(R.fastRanks))
    end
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
            if not R.failed.damage and not e.health.dead then advance(R,e,v) attributes(R,e,v) end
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
    if v.rank>=5 then return 5,0 end
    local base=v.rank==0 and 0 or limits(R,v.rank)
    local cost,gate=limits(R,v.rank+1)
    local frac=max(0,(v.xp-base)/max(1,cost-base))
    return v.rank,min(frac,.90),gate,cost
end
return M
