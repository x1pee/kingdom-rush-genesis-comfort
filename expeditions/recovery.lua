-- HP per simulation second. Ordinary attacks and movement do not reset rest.
local M={rest_delay=5, rest_factor=5}
local band=require("bit").band
local floor,min,max=math.floor,math.min,math.max
-- % of actual maximum per second at levels 1 and 10, then the rest multiplier.
local rates={
    hero_bolin={0.23,0.21,1.5},
    hero_illiana={0.33,0.29,2.5},
    hero_zefira={0.53,0.5,3.5},
    hero_myriath={0.49,0.54,3.8},
    hero_ashbite={0.31,0.27,3.2},
    hero_faustus={0.34,0.3,3},
    hero_drakkan={0.39,0.38,3.6},
    hero_osnir={0.42,0.37,4},
    hero_princess={0.61,0.64,4.4},
    hero_oni={0.46,0.4,4.8},
    hero_connor={0.48,0.5,3.2},
    hero_ignus={0.83,0.87,5.6},
    hero_gerald={0.94,0.97,7},
    hero_rhodes={1.15,1.2,7.5},
    hero_malik={0.11,0.1,2.2},
}
local rest={}
for id,v in pairs(rates) do rest[id]=v[3] end
local guests={
    hero_stage_05_alleria={base=.6,rest=2.6},
    hero_stage_22_alleria={base=.8,rest=2.9},
    hero_stage_24_alleria={base=.8,rest=3.1},
    hero_stage_18_denas={base=3.8,rest=6.9},
    hero_stage_15_lord_blackburn={base=3.1,rest=6.1},
}
for id,v in pairs(guests) do rest[id]=v.rest end
local states
local function flagged(e,flag)
    local f=e.vis and e.vis.flags
    return type(f)=="number" and type(flag)=="number" and band(f,flag)~=0
end
local function hostile(e)
    return e.enemy or flagged(e,F_ENEMY)
end
local function live(e)
    local h=e and e.health
    return h and not e.pending_removal and not h.dead and type(h.hp)=="number" and h.hp>0
        and type(h.hp_max)=="number" and h.hp_max>0
end
function M.boss(e)
    return e.boss or type(e.enemy)=="table" and e.enemy.boss or
        (e.template_name or ""):find("boss",1,true)~=nil
end
local function rounded(x) return floor(x*10+.50000001)/10 end
local current
-- One response per original kit. A bonus requires an actual event, never a timer guess.
local function skill(o,id)
    local a=o and o[id]
    if type(a)~="table" or a.disabled then return 0 end
    return min(3,max(0,tonumber(a.level) or 0))
end
local function active(ts,now,duration)
    return ts and ts<=now and now-ts<duration
end
local function personal(e,v,now)
    local name=e.template_name
    local h=e.health
    local close=active(v.close,now,1.8)
    local far=active(v.far,now,2.1)
    local group=active(v.group,now,2.4)
    local hurt=active(v.hit,now,2)
    local block=e.soldier and e.soldier.target_id
    local hp=h.hp/h.hp_max
    local skills=e.hero.skills
    local a,b=skill(skills,"skill_a"),skill(skills,"skill_b")
    -- Separate reserve HP from healing progression.
    local factor=1+(v.sustain or 0)
    local extra=0
    if guests[name] then
        if name=="hero_stage_18_denas" then
            if block then extra=1.5 end
        elseif name=="hero_stage_15_lord_blackburn" then
            if close and (group or hp<.6) then extra=1.35 end
        elseif far and not hurt then extra=group and 1 or .5 end
    elseif name=="hero_zefira" then
        if close then extra=h.hp_max*(.006+.0018*a) end
        if hurt and skill(skills,"skill_b")>0 then extra=extra+.2*b end
    elseif name=="hero_bolin" then
        if far and v.distance>=140 then
            if group then extra=.65+.22*a elseif not hurt then extra=.35+.14*b end
        end
    elseif name=="hero_illiana" then
        if far and not hurt then extra=(group and .85 or .45)+.18*a end
    elseif name=="hero_osnir" then
        if far and e.motion and e.motion.arrived==false then extra=.8+.24*b end
    elseif name=="hero_myriath" then
        if close and far then extra=1.6+.24*b elseif close then extra=.55+.15*a end
    elseif name=="hero_ashbite" then
        if group then extra=.85+.2*a end
    elseif name=="hero_faustus" then
        if active(v.kill,now,3) then extra=1.2+.22*b end
    elseif name=="hero_drakkan" then
        if far and v.distance<=100 then extra=1+.22*b end
    elseif name=="hero_gerald" then
        if block then extra=.5+.3*a+(hurt and .3*b or 0) end
    elseif name=="hero_rhodes" then
        if block and hp<.7 then extra=h.hp_max*(.009+.003*b) end
    elseif name=="hero_malik" then
        if group and close then extra=h.hp_max*(.001+.00025*b) end
    elseif name=="hero_oni" then
        if close and hp<.55 then extra=.55+.19*b end
    elseif name=="hero_connor" then
        -- A two-way exchange, not a permanent low-HP or damage-taken buff.
        if close and hurt then
            local pressure=min(1,max(0,(.8-hp)/.6))
            extra=h.hp_max*(.004+(.04+.007*a)*pressure*pressure)
        end
    elseif name=="hero_princess" then
        if hurt and close then extra=.85+.28*a elseif active(v.volley,now,2) then extra=.55+.2*b end
    elseif name=="hero_ignus" then
        if group or active(v.kill,now,1.5) then extra=1+.28*b end
    end
    -- Do not multiply temporary combat sustain by the separate rest bonus.
    return factor,extra
end
-- The UI's A slot corresponds to the soldier's B power in Genesis 3.00.018.
function M.strings()
    local i18n=package.loaded.i18n
    local msgs=i18n and i18n.msgs
    if not msgs then return end
    for level=1,3 do
        local key="TOWER_KNIGHTS_4_SKILL_A_"..level.."_DESCRIPTION"
        if msgs.ru then
            msgs.ru[key]=string.format("Рыцари постоянно восстанавливают дополнительно %d ОЗ/с. Пока рыцарь сдерживает врага, бонус составляет %d ОЗ/с.",level*2,level*3)
        end
        if msgs.en then
            msgs.en[key]=string.format("Knights recover an extra %d HP/s. While blocking, this bonus rises to %d HP/s.",level*2,level*3)
        end
    end
end
local function base(e,units,roster)
    if not live(e) or e.tower or e.tower_holder or e.barrack then return end
    local h=e.health
    if hostile(e) then
        -- At most 3.6% over 30 s at typical HP. Bosses get more HP, a lower fraction.
        if M.boss(e) then return max(.6,min(8,h.hp_max*.00055)),true end
        local mitigation=max(0,min(.95,max(tonumber(h.armor) or 0,tonumber(h.magic_armor) or 0)))
        local weight=1-.4*mitigation
        if (e.template_name or ""):find("shaman",1,true) then weight=weight*.55 end
        return max(.03,min(1.2,h.hp_max*.001*weight)),true
    end
    if e.hero then
        local level=type(e.hero)=="table" and tonumber(e.hero.level) or 1
        local profile=rates[e.template_name]
        local levelIndex=min(9,max(0,level-1))
        if profile then
            local pct=profile[1]+(profile[2]-profile[1])*levelIndex/9
            local v=roster and roster[e]
            local hp=h.hp_max
            if v and v.rank>0 then
                local stock=max(1,hp-(v.bonus or 0))
                hp=stock+(e.template_name=="hero_malik" and floor(stock*.45+.5) or 0)
            end
            return max(.1,rounded(hp*pct/100))
        end
        local guest=guests[e.template_name]
        local r=guest and guest.base or (e.ranged and .6 or 1.5)
        return rounded(r*(1+levelIndex*.05))
    end
    if e.soldier or e.reinforcement or e.summon or (e.unit and flagged(e,F_FRIEND)) then
        local soldier=type(e.soldier)=="table" and e.soldier
        local source=units and soldier and units[soldier.tower_id]
        local t=source and source.tower
        local r=min(1.8,max(.35,h.hp_max*.008))
        if (h.armor or 0)>=.35 then r=r*1.12 end
        if t and t.type=="tree" then
            r=min(3.2,1.35+h.hp_max*.0016)
        elseif t and t.type=="miners" and soldier.target_id then
            r=r+.12*min(4,t.level or 1)
        elseif t and t.type=="wildcat" and not soldier.target_id then
            r=r+.08*min(4,t.level or 1)
        end
        local powers=source and source.powers
        if e.reinforcement then
            local name=e.template_name or ""
            if name:find("soldier_reinforcement",1,true) then
                local tier=max(1,min(6,tonumber(e.level) or tonumber(soldier and soldier.level) or 1))
                r=r+.2+.09*(tier-1)
                if h.hp_max>40 and not name:find("special",1,true) then r=r+.18 end
                if (h.armor or 0)>=.35 then r=r+.2 end
                if name:find("special",1,true) then r=r+.35 end
            elseif name:find("soldier_knight_patrol",1,true) then
                r=r+.2+(h.hp_max>100 and .2 or 0)
            end
        end
        local extra=0
        if (t and t.type=="knights") or e.template_name=="soldier_knights_lvl4" then
            local level=skill(e.powers and e.powers.skill_b and e.powers or powers,"skill_b")
            if level>0 then
                local heal=e.timed_attacks and e.timed_attacks.list and e.timed_attacks.list[1]
                if heal and type(heal.hp_ptg)=="number" then
                    heal.disabled,heal.hp_ptg=true,0
                end
                extra=level*(soldier.target_id and 3 or 2)
            end
        elseif t and t.type=="elven_barrack" and not soldier.target_id then
            r=r+.12*skill(powers,"skill_b")
        end
        if t and (t.level or 0)>=3 then
            -- Existing barracks upgrades: brace while blocking, recover while disengaged.
            if t.type=="knights" and soldier.target_id and h.hp<h.hp_max*.5 then
                r=r*(t.level>=4 and 1.65 or 1.35)
            elseif t.type=="elven_barrack" and not soldier.target_id then
                r=r*(t.level>=4 and 1.45 or 1.25)
            end
        end
        return rounded(r),false,extra
    end
end
function M.rate(e)
    if not live(e) then return end
    local s=states and states[e]
    return s and s.rate or base(e)
end
function M.start(R)
    states=setmetatable({}, {__mode="k"})
    R.recovery=states
    current=R
    M.strings()
end
-- Shared by passive and native healing on one vulnerable enemy. A shaman
-- cannot give the recipient another budget. No timers depend on wall time.
function M.limits(e,tier)
    local hp=e.health.hp_max
    tier=max(1,min(4,tonumber(tier) or 2))
    local boss=M.boss(e)
    local lifetime=boss and (.14+.02*tier) or (.30+.05*tier)
    local burst=boss and (.06+.01*tier) or (.16+.02*tier)
    return floor(hp*lifetime+.00001),floor(hp*burst+.00001)
end
local function account(R,store,e,s,now,dt,rate)
    local h=e.health
    local maximum=h.hp_max
    local removed=s.incoming or 0
    s.incoming=nil
    if not s.maxhp or s.maxhp~=maximum then
        local total,burst=M.limits(e,store.level_difficulty)
        local spent=s.spent or 0
        s.allowance=max(0,total-spent)
        s.burstLimit=burst
        s.pool=min(burst,s.pool or burst)
    end
    -- Do not interfere with scripted transitions or rescale a changed health pool.
    if h.ignore_damage or h.invulnerable then return 0 end
    s.pool=min(s.burstLimit,s.pool+dt*s.burstLimit/8)
    if s.maxhp==maximum then
        local expected=max(1,s.hp-removed)
        local recovered=max(0,h.hp-expected)
        if recovered>0 then
            local allowed=min(recovered,floor(s.pool),s.allowance)
            h.hp=expected+allowed
            s.allowance=s.allowance-allowed
            s.pool=s.pool-allowed
            s.spent=(s.spent or 0)+allowed
            s.suppressed=now+3
            s.bank=0
            if R.trace and now>=(s.nextLog or 0) then
                R.pack.trace.event(R,e,"enemy-heal",nil,string.format("requested=%d allowed=%d left=%d",recovered,allowed,s.allowance))
                s.nextLog=now+2
            end
        end
    end
    if s.allowance<1 or now<(s.suppressed or 0) or s.pool<1 then return 0 end
    return rate
end
-- Limit healing that ran earlier in this same simulation tick before
-- the engine tests for a lethal hit. Never apply damage or kill a unit here.
function M.before_damage(R,store)
    if store~=R.battle or store.paused or not R.recovery then return end
    for _,hit in ipairs(store.damage_queue or {}) do
        local e=store.entities[hit.target_id]
        local s=e and e.enemy and R.recovery[e]
        if s and live(e) and s.hp and e.health.hp_max==s.maxhp and
            e.health.hp>s.hp-(s.incoming or 0) and not e.health.ignore_damage and not e.health.invulnerable then
            account(R,store,e,s,store.tick_ts,0,s.rate)
            s.hp=e.health.hp
        end
    end
end
function M.tick(R,store,dt)
    if store.paused or dt<=0 or not store.entities then return end
    local units=store.entities
    for _,e in pairs(units) do
        if e.enemy and R.pressure and R.pressure>0 then R.pack.levels.spawn(R,e) end
        local rate,foe,perk=base(e,units,R.roster)
        local regen=type(e.regen)=="table" and e.regen
        if regen and type(regen.health)=="number" and regen.health~=0 then
            local owner=e.aura and e.ignore_base_regen and units[e.aura.source_id]
            if rate or (owner and owner.enemy) then regen.health=0 end
        end
        if not rate then
            states[e]=nil
        else
            local h=e.health
            local stamp=regen and regen.last_hit_ts
            local s=states[e]
            if not s then
                s={bank=0,quiet=0}
                states[e]=s
            end
            if foe then rate=account(R,store,e,s,store.tick_ts,dt,rate) end
            local loss=s.maxhp==h.hp_max and s.hp-h.hp or 0
            -- A hit observed at the end of a long frame cannot give rest credit
            -- for the time before impact. Some summons have no native hit clock.
            local now=store.tick_ts
            local detail=R.roster and R.roster[e]
            local extra=perk or 0
            if detail then
                local factor,bonus=personal(e,detail,now)
                rate,extra=rounded(rate*factor),rounded(bonus)
                s.attacker=detail.attacker
            end
            local stamped=type(stamp)=="number" and stamp>0 and stamp~=s.stamp
                and stamp<=now and stamp>=now-dt-1e-7
            local hit=loss>0 or stamped
            local quiet_dt=dt
            if hit then
                quiet_dt=stamped and min(dt,max(0,now-stamp)) or 0
                s.quiet,s.wound,s.burst=0,now-quiet_dt,max(0,loss)
            end
            s.rate=foe and rate or rounded(rate+extra)
            if h.hp>=h.hp_max or foe and h.ignore_damage then
                s.bank,s.quiet=0,0
            else
                -- Split a frame at the threshold so 30 and 200 FPS agree.
                local fast=0
                if not foe then
                    fast=max(0,quiet_dt-(M.rest_delay-s.quiet))
                    s.quiet=min(M.rest_delay,s.quiet+quiet_dt)
                end
                local active=dt
                if hit and s.hp and s.hp>=s.maxhp then
                    active=stamped and quiet_dt or min(dt,1/30)
                end
                local multiplier=e.hero and (rest[e.template_name] or 3) or M.rest_factor
                local rested=rounded(rate*multiplier)
                local amount=s.bank+(rate+extra)*active+(rested-rate)*fast
                local gain=floor(amount+1e-8)
                if foe then
                    gain=min(gain,s.allowance,floor(s.pool),max(0,h.hp_max-h.hp))
                    s.allowance=s.allowance-gain
                    s.pool=s.pool-gain
                    s.spent=(s.spent or 0)+gain
                    if s.allowance<1 then s.rate=0 end
                end
                if detail then
                    detail.healed=(detail.healed or 0)+min(gain,h.hp_max-h.hp)
                    detail.peak=max(detail.peak or 0,s.rate)
                end
                if gain>0 then h.hp=min(h.hp_max,h.hp+gain) end
                s.bank=max(0,amount-floor(amount+1e-8))
                if h.hp>=h.hp_max then s.bank,s.quiet=0,0
                elseif not foe and s.quiet>=M.rest_delay-1e-8 then s.rate=rounded(rested+extra) end
            end
            s.hp,s.maxhp,s.stamp=h.hp,h.hp_max,stamp
        end
    end
end
-- Native infobar -> part A -> with_health. Green strip starts at (63,37.4).
-- Leave its left side to the game's current/max HP text. Never draw in world space.
local labels={}
function M.draw(g,font,e,ru)
    local rate=M.rate(e)
    if not rate or not font then return end
    local key=(ru and 1 or -1)*(floor(rate*100+.5)+1)
    local text=labels[key]
    if not text then
        local n=floor(rate*10+.5)
        text="+"..floor(n/10)..(ru and "," or ".")..(n%10)
        if rate>0 and rate<1 and math.abs(rate-rounded(rate))>.0001 then
            text=string.format("+%.2f",rate)
            if ru then text=text:gsub("%.",",") end
        end
        labels[key]=text
    end
    local w,h=font:getWidth(text),font:getHeight()
    local wide=e.health.hp_max>=1000
    local scale=min(14.5/h,(wide and 24 or 31)/max(1,w))
    local x,y=(wide and 169 or 160)-w*scale,44.5-h*scale*.5
    if current and current.roster and current.roster[e] and g.rectangle then
        local rank,fraction=current.pack.service.progress(current,e)
        if rank then
            for i=1,5 do
                local left=64+(i-1)*21
                g.setColor(25,18,14,230)
                g.rectangle("fill",left,53.8,19.5,2.4)
                local filled=i<=rank and 1 or i==rank+1 and fraction or 0
                if filled>0 then
                    g.setColor(255,199,74,255)
                    g.rectangle("fill",left+.5,54.1,18.5*filled,1.8)
                end
            end
        end
    end
    g.setFont(font)
    g.setColor(12,21,14,255)
    local r=1
    g.print(text,x-r,y,0,scale,scale)
    g.print(text,x+r,y,0,scale,scale)
    g.print(text,x,y-r,0,scale,scale)
    g.print(text,x,y+r,0,scale,scale)
    g.setColor(182,255,158,255)
    g.print(text,x,y,0,scale,scale)
end
return M
