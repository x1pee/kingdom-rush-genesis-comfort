-- Battle-local experience, with a separate unlock schedule for finite waves.
local M={}
local min,max,floor=math.min,math.max,math.floor
-- V is the regular goal. The second lap rewards exceptional participation.
local thresholds={500,1100,1775,2500,3300,4090,4850,5620,6610,7880}
M.maxRank=#thresholds
local gates={.06,.20,.40,.60,.80,.83,.86,.90,.93,.97}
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
    caster={.21,.36,.63,.79,1},late={.14,.28,.44,.69,1},
}
-- Final growth relative to rank V. Separate reserve, regeneration and
-- casting curves keep a marksman distinct from a front-line tank.
local mastery={
    bolin   ={.45,.64,.36}, illiana={.46,.65,.27}, zefira={.48,.76,.30},
    myriath ={.47,.72,.28}, osnir={.46,.68,.26}, ashbite={.49,.78,.26},
    drakkan ={.47,.71,.25}, faustus={.46,.77,.30},
    gerald  ={.51,.94,.28}, rhodes={.54,.96,.29}, malik={.55,1.08,.32},
    connor  ={.49,.78,.28}, oni={.48,.80,.30}, ignus={.49,.84,.27},
    princess={.50,.90,.30},
}
local reserveSteps={.16,.33,.52,.74,1}
local meleePower={gerald=.09,rhodes=.11,connor=.08,malik=.10,oni=.07,ignus=.08,princess=.10}
local function values(e,v)
    local name=(e.template_name or ""):gsub("^hero_","")
    local k=kits[name] or fallback
    local curve=mastery[name] or {.47,.72,.25}
    local rank=min(5,v.rank)
    v.castCut=(curve[3]+.08)*v.rank/10
    local growth=pace[k[8]][rank] or 0
    local reserve=(k[8]=="guard" and pace.guard or k[8]=="swift" and pace.swift or pace.caster)[rank] or 0
    local speed=(k[8]=="swift" and pace.swift or k[8]=="caster" and pace.caster or pace.late)[rank] or 0
    local casting=({.12,.28,.56,.72,1})[rank] or 0
    local reach=({.24,.34,.50,.83,1})[rank] or 0
    v.hpPct=(name=="malik" and .45 or 0)+k[1]*reserve/100
    v.dmg=.80+(.20+k[2]/100)*growth
    if meleePower[name] then v.dmg=v.dmg*(1+meleePower[name]*(.5+.5*growth)) end
    v.haste=k[3]*speed/100
    v.sustain=(k[4]/100+(name=="malik" and .22 or 0))*growth
    v.reach=k[5]*reach/100
    v.hasteSkill=(name=="bolin" and 7 or k[6])*casting/100
    v.castRange=k[7]*casting/100
    v.move,v.signature=0,1
    local extra=v.rank-5
    if extra>0 then
        -- VI: reuse and signature sustain. VII: pursuit and reach.
        -- VIII: basic tempo. IX: endurance. X: capstone for the entire kit.
        local top=extra==5
        v.hasteSkill=min(.44,v.hasteSkill+.06+(top and .07 or 0))
        if name=="bolin" then v.hasteSkill=.07+.01*extra end
        v.signature=1.30+(extra>=4 and .20 or 0)+(top and .30 or 0)
        -- No veterancy speed on ranged units. Melee stays inside a 5% band.
        v.move=meleePower[name] and (name=="malik" and .02 or .05)*extra/5 or 0
        v.reach=v.reach+(extra>=2 and k[5]>0 and .08 or 0)
        v.castRange=v.castRange+(extra>=2 and .09 or 0)
        v.haste=v.haste+(extra>=3 and .16 or 0)+(top and .16 or 0)
        if name=="bolin" then v.haste=v.haste+.025*extra end
        v.sustain=v.sustain+curve[2]*reserveSteps[extra]
        v.hpPct=(1+v.hpPct)*(1+curve[1]*reserveSteps[extra])-1
        v.dmg=v.dmg*(1+.055*extra+(top and .27 or 0))
    end
end
-- Read the schedule the game actually loaded, including alternate modes.
-- Ignore one-off scripted summons when budgeting. They still award damage.
local aliases={bandit_tut="bandit",troll_glider_stage_13_suicide="troll_glider"}
local function at(x,i)
    return type(x)=="table" and (x[i] or x[2] or x[1]) or x
end
local function budget(R,st,W)
    local stats=package.loaded["data.balance.balance"]
    if not W or not stats or not stats.enemies then return end
    local hp={}
    for k,f in pairs(stats.enemies) do
        if type(f)=="table" then
            for name,b in pairs(f.hp and {[k]=f} or f) do
                if type(b)=="table" and b.hp then
                    hp[name]=tonumber(at(b.hp,st.level_difficulty or 2))
                end
            end
        end
    end
    local total,count,horizon,seen=0,0,0,0
    local goal=math.ceil(R.waves*.8)
    local function add(name,n,wave)
        if type(name)~="string" or name:find("%s") then return end
        local key=name:gsub("^enemy_",""):gsub("_jumper_stage_%d+$","")
        local health=hp[aliases[key] or key]
        n=tonumber(n) or 1
        if not health or health<=0 or n<=0 then return end
        count,total=count+n,total+health*n
        if wave<=goal then horizon,seen=horizon+health*n,seen+n end
    end
    if W.format~="lua" and W.db_cmds and #W.db_cmds>0 then
        local group=0
        for _,cmd in ipairs(W.db_cmds) do
            if cmd.name=="wave" then group=group+1 end
            for _,spawn in ipairs(cmd.spawns or {}) do add(spawn.enemy,1,group) end
        end
    elseif W.db and W.db.groups then
        for i,g in ipairs(W.db.groups) do
            for _,w in ipairs(g.waves or {}) do
                for _,spawn in ipairs(w.spawns or {}) do add(spawn.creep,spawn.max,i) end
            end
        end
    end
    if count>0 and seen>0 and R.waves>0 then
        R.budget={count=count,total=total,hp=horizon,seen=seen}
        R.pack.trace.event(R,nil,"budget",nil,string.format("units=%d hp=%d through=%d hpToGate=%d",count,total,goal,horizon))
    end
end
-- Estimated contributions per combat second outside the primary hit:
-- area damage, summons, special attacks and defensive credit. Revisit
-- these tuning coefficients from battle totals as more runs are available.
local kitCredit={
    bolin=10,illiana=8,zefira=9,myriath=8,osnir=10,ashbite=7,drakkan=9,
    faustus=9,gerald=6,rhodes=6,malik=7,connor=8,oni=12,ignus=13,princess=21,
}
-- The first two columns are the game's walk speed and our combat pace.
-- Credit only damage actually dealt. Never add XP for mere travel time.
local front={
    hero_gerald  ={55,75,1.55,.76},
    hero_rhodes  ={40,64,1.65,.82},
    hero_connor  ={70,84,1.35,.83},
    hero_malik   ={60,75,1.45,.84},
    hero_oni     ={70,88,1.25,.86},
    hero_ignus   ={70,85,1.25,.88},
    hero_princess={60,76,1.30,.86},
}
function M.rate(e)
    local f=front[e.template_name]
    return f and f[3] or 1
end
local function goal(R,e,v)
    if not R.budget or not e or not v then return end
    if v.target then return v.target end
    local stats=package.loaded["data.balance.balance"]
    local spec=stats and stats.heroes and stats.heroes[e.template_name]
    local a=spec and (spec.basic_ranged or spec.basic_attack or spec.basic_melee)
    -- Same benchmark for a rookie and a fully trained copy of this hero.
    -- Permanent abilities, level-ups and smarter play can outperform it.
    local lvl=4
    local dps=11
    if a and a.damage_min and a.damage_max then
        local lo,hi=tonumber(at(a.damage_min,lvl)),tonumber(at(a.damage_max,lvl))
        if lo and hi then dps=(lo+hi)*.5/max(.4,tonumber(at(a.cooldown,lvl)) or 1.5) end
    end
    -- A hero's sustainable share falls as more heroes compete for hits.
    -- Cap the estimate by plausible uptime, especially against large bosses.
    local name=(e.template_name or ""):gsub("^hero_","")
    local output=dps+(kitCredit[name] or 7)
    local pace=max(.68,min(1.16,(output/22)^.72))
    local share=.176*pace*math.sqrt(2/max(2,R.party or 2))
    local waves=math.ceil(R.waves*.80)
    local cap=waves*min(31,output)*48
    local f=front[e.template_name]
    local target=min(R.budget.hp*share,cap)*(f and f[4] or (name=="bolin" and .735 or .77))
    v.target=max(100,math.ceil(target*(R.fastRanks and .36 or 1)))
    R.pack.trace.event(R,e,"xp-goal",nil,"xp="..v.target.." rate="..M.rate(e).." heroes="..(R.party or 1))
    return v.target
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
local function limits(R,rank,e,v)
    local n=R.waves or 0
    local scale=n>0 and min(1.35,max(.25,n/15)) or 1
    if R.fastRanks then scale=scale*.36 end
    local gate=not R.fastRanks and n>0 and math.ceil(n*gates[rank]-1e-8) or 0
    local target=goal(R,e,v)
    return math.ceil(thresholds[rank]*(target and target/thresholds[5] or scale)-1e-8),gate
end
local function advance(R,e,v)
    while v.rank<M.maxRank do
        local cost,gate=limits(R,v.rank+1,e,v)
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
            if type(a)=="table" and not a.disabled then
                field(v,a,"cooldown",1-v.hasteSkill,1.5)
                field(v,a,"cooldown_min",1-v.hasteSkill,1.5)
                field(v,a,"cooldown_max",1-v.hasteSkill,1.5)
            end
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
                        if e.template_name=="hero_osnir" then
                            field(v,a,"cooldown_min",1-v.hasteSkill,1.5)
                            field(v,a,"cooldown_max",1-v.hasteSkill,1.5)
                        end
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
        v.target,v.defense,v.finish,v.training=prior.target,prior.defense,prior.finish,prior.training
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
    local f=front[e.template_name]
    -- Movement is an absolute speed, never an evolving multiplier. A tiny
    -- native write to a modified value used to rebase the bonus every frame.
    local m=e.motion
    if m and type(m.max_speed)=="number" and m.max_speed>0 then
        local stats=package.loaded["data.balance.balance"]
        local spec=stats and stats.heroes and stats.heroes[e.template_name]
        local native=f and f[1] or spec and tonumber(spec.speed)
        if not native then
            v.startSpeed=v.startSpeed or m.max_speed
            native=v.startSpeed
        end
        if native then
            local base=f and f[2] or (e.template_name=="hero_bolin" and 52 or native)
            local target=base*(1+v.move)
            local step=R.steps and R.steps[e]
            if step and step.accelerated then
                -- Keep a bounded, short sidestep. External slows still win.
                if m.max_speed>target*1.17 then m.max_speed=target end
            elseif m.max_speed>target or math.abs(m.max_speed-native)<.0001
                or v.walk and math.abs(m.max_speed-v.walk)<.0001 then
                m.max_speed=target
            end
            v.walk=target
        end
    end
    if v.last~=v.rank or v.level~=e.hero.level or (R.battle.tick_ts>=(v.refresh or 0)) then
        attacks(e,v)
        v.refresh=R.battle.tick_ts+.35
    end
    if R.pack.tempo then R.pack.tempo.hero(e,v,R.battle.tick_ts) end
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
    local remaining=R.remaining and R.remaining[target]
    if remaining then
        amount=min(remaining,amount)
        R.remaining[target]=remaining-amount
    end
    if amount<=0 then return end
    if target.enemy and R.meter then
        owner=R.pack.meter.credit(R,st,d,amount) or owner
    end
    if R.pack.fourth and not R.failed.fourthHit then
        local ok,err=pcall(R.pack.fourth.hit,R,st,d,amount,owner)
        if not ok then R.failed.fourthHit=tostring(err) R.log(err) end
    end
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
        -- Defensive credit remains secondary and cannot be farmed by idling.
        local holding=target.soldier and target.soldier.target_id==source.id
            and front[target.template_name]
        local credit=min(amount*(holding and .4 or .20),max(0,v.done*(holding and .5 or .25)-(v.defense or 0)))
        v.defense=(v.defense or 0)+credit
        award(R,target,v,credit)
        trace.event(R,target,"hurt",source,"loss="..amount)
    elseif target.enemy and hero(R,owner) then
        local v=roster(R,owner)
        local kill=(target.health.hp<=0 or target.health.dead) and (not remaining or remaining==amount)
        v.done=v.done+amount
        if kill then v.kills=v.kills+1 end
        local a,b=owner.pos,target.pos
        local dist=a and b and math.sqrt((a.x-b.x)^2+((a.y-b.y)/.7)^2) or 0
        if dist<62 then v.close=now else v.far=now end
        if v.lastTarget and v.lastTarget~=target.id and now-v.attack<.65 then v.group=now end
        v.lastTarget,v.attack,v.distance=target.id,now,dist
        if kill then v.kill=now end
        -- Scale last-hit XP by actual contribution to the killing blow.
        -- A one-HP cleanup is worth at most one extra point. Never inflate DPS.
        local bonus=kill and min(36,amount,math.ceil(target.health.hp_max*.055)) or 0
        v.finish=(v.finish or 0)+bonus
        local training=floor(v.done*(M.rate(owner)-1)+1e-7)
        local extra=training-(v.training or 0)
        v.training=training
        award(R,owner,v,amount+bonus+extra)
        if kill or now>=(v.nextLog or 0) then
            trace.event(R,owner,kill and "kill" or "hit",target,string.format("dealt=%d d=%d",amount,dist))
            v.nextLog=now+.65
        end
    end
end
-- Cap multiple final blows at the HP the engine could actually remove.
function M.snapshot(R,st)
    R.remaining=nil
    if st~=R.battle or st.paused then return end
    for _,d in ipairs(st.damage_queue or {}) do
        local e=st.entities[d.target_id]
        if e and e.health and type(e.health.hp)=="number" then
            R.remaining=R.remaining or {}
            R.remaining[e]=max(0,e.health.hp)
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
    R.remaining=nil
end
local function bind(R)
    local sim=package.loaded["klove.simulation"]
    local list=sim and sim.systems_on_update
    local i=R.healthIndex
    if list and i and list[i]==R.afterHealth and list[i-1]==R.healthSystem and
        (not R.beforeHealth or list[i-2]==R.beforeHealth) then
        R.observer=true
        return
    end
    R.observer=false
    R.healthIndex=nil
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
                        M.snapshot(R,store)
                    end})
                end
                R.healthSystem=system
                R.beforeHealth=list[i]~=system and list[i] or (list[i-1] and list[i-1].name=="genesis_healing" and list[i-1] or nil)
                R.healthIndex=list[i]==system and i+1 or i+2
                R.afterHealth=list[R.healthIndex]
                R.observer=true
                break
            end
        end
    end
end
function M.start(R,st,newBattle)
    if not newBattle and R.serviceStore==st then bind(R) return end
    R.serviceStore=st
    -- Restarts reuse the store table. Reset all encounter-local state even
    -- when the pointer is identical. Hook installation alone is idempotent.
    R.swings,R.remaining={},nil
    if R.pack.meter then R.pack.meter.start(R) end
    R.budget,R.party,R.retryBudget=nil,0,0
    schedule(R,st)
    budget(R,st,package.loaded.wave_db)
    R.roster,R.fallen={},{}
    R.counted=setmetatable({},{__mode="k"})
    bind(R)
    R.pack.trace.event(R,nil,"observer",nil,R.observer and "simulation" or "gui")
end
function M.tick(R,st)
    -- Some transitions rebuild the system list after the start signal.
    local old=R.afterHealth
    bind(R)
    if R.observer and R.afterHealth~=old then
        R.pack.trace.event(R,nil,"observer",nil,"rebound")
    end
    local wave=tonumber(st.wave_group_number) or 0
    local n=tonumber(st.wave_group_total) or 0
    if n>0 then R.waves=n end
    if not R.budget and st.tick_ts>=R.retryBudget then
        R.retryBudget=st.tick_ts+2
        budget(R,st,package.loaded.wave_db)
    end
    if R.budget and (R.party==0 or wave==0) then
        local nHeroes=0
        for _,u in pairs(st.entities) do if hero(R,u) then nHeroes=nHeroes+1 end end
        R.party=max(R.party,nHeroes)
    end
    if wave~=R.wave then
        R.wave=wave
        R.pack.trace.event(R,nil,"wave",nil,tostring(wave).."/"..R.waves.." fast="..tostring(R.fastRanks))
    end
    if not R.observer or R.failed.damage then M.damage(R,st) end
    for _,e in pairs(st.entities) do
        if R.meter then R.pack.meter.watch(R,st,e) end
        if R.pack.tempo and type(e.tower)=="table" and type(e.powers)=="table" then R.pack.tempo.tower(e,st.tick_ts) end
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
                R.pack.trace.event(R,e,"totals",nil,string.format("rank=%d xp=%d kills=%d dealt=%d taken=%d maxhp=%d healed=%d peak=%.1f deaths=%d finishXP=%d defenseXP=%d meleeXP=%d walk=%.1f castCut=%.2f",
                    v.rank,v.xp,v.kills,v.done,v.taken,e.health.hp_max,v.healed or 0,v.peak or 0,v.deaths or 0,v.finish or 0,v.defense or 0,v.training or 0,v.walk or 0,v.castCut or 0))
                v.report=st.tick_ts+15
            end
        end
    end
    if R.meter then R.pack.meter.refresh(R,st) end
end
function M.progress(R,e)
    local v=R.roster[e]
    if not v then return end
    if v.rank>=M.maxRank then return M.maxRank,0 end
    local base=v.rank==0 and 0 or limits(R,v.rank,e,v)
    local cost,gate=limits(R,v.rank+1,e,v)
    local frac=max(0,(v.xp-base)/max(1,cost-base))
    return v.rank,min(frac,.90),gate,cost
end
return M
