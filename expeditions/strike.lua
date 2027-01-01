-- Resolve a released melee swing in the normal damage pass. Walking does not
-- grant immunity. A swing can miss, and is never paid twice by this observer.
local M={}
local band=require("bit").band
local min,max=math.min,math.max
local function live(e)
    local h=e and e.health
    return h and e.pos and h.hp>0 and not h.dead and not h.ignore_damage and not h.invulnerable
        and not e.pending_removal and not (e.render and e.render.hidden) and not e.in_cinematic
end
local function moving(e)
    return (e.nav_rally and e.nav_rally.new) or e.motion and e.motion.arrived==false
end
local function gap(a,b)
    return math.sqrt((a.x-b.x)^2+((a.y-b.y)/.7)^2)
end
local function allowed(f,e,a)
    local vis=e.vis or {}
    return live(e) and not e.enemy and not (e.dodge and e.dodge.active)
        and not (e.hero and e.hero.disabled)
        and band(vis.flags or 0,F_FLYING or 0)==0
        and band(vis.flags or 0,a.vis_bans or 0)==0
        and band(vis.bans or 0,a.vis_flags or 0)==0
        and not (f.unit and f.unit.is_stunned)
end
local function reach(f,a)
    return max(28,min(90,tonumber(a.max_range) or tonumber(f.melee.range) or 46))
end
local function hit(R,st,s)
    local f,e,a=s.foe,s.unit,s.attack
    if not live(f) or not allowed(f,e,a) or a.disabled or st.entities[e.id]~=e or st.entities[f.id]~=f then return end
    for _,id in ipairs(f.enemy.blockers or {}) do if id==e.id and not s.pass then return end end
    if not s.pass and not s.moved and not moving(e) then return end
    for _,d in ipairs(st.damage_queue) do
        if d.source_id==f.id and d.target_id==e.id then return end
    end
    if gap(f.pos,e.pos)>s.range then
        R.pack.trace.event(R,e,"swing-miss",f)
        return
    end
    local db=package.loaded.entity_db
    if not db or not db.create_entity then return end
    local d=db:create_entity("damage")
    d.source_id,d.target_id,d.damage_type=f.id,e.id,a.damage_type or DAMAGE_PHYSICAL
    local high=math.floor(a.damage_max)
    local low=min(high,math.floor(a.damage_min or high))
    d.value=math.ceil(math.random(low,high)*(tonumber(f.unit and f.unit.damage_factor) or 1))
    st.damage_queue[#st.damage_queue+1]=d
    R.pack.trace.event(R,e,"swing-contact",f,"range="..s.range)
end
local function ordinary(a)
    return not a.disabled and not a.instakill and not a.hit_times and not a.fn_damage
        and not a.fn_can and not a.mod and a.type~="area"
        and type(a.damage_max)=="number" and a.damage_max>0 and type(a.cooldown)=="number"
        and a.cooldown>0 and type(a.hit_time)=="number" and a.hit_time>0
        and (not a.damage_type or a.damage_type==DAMAGE_PHYSICAL or a.damage_type==DAMAGE_MAGICAL)
end
function M.before(R,st)
    if R.battle~=st or st.paused or not st.damage_queue then return end
    local now=st.tick_ts
    local watches=R.swings
    local runners={}
    for _,e in pairs(st.entities) do
        if (e.hero or e.soldier or e.reinforcement or e.summon) and e.id and live(e)
            and moving(e) and e.nav_rally and not e.enemy then runners[#runners+1]=e end
    end
    for f,s in pairs(watches) do
        if not live(f) or st.entities[f.id]~=f or not live(s.unit) or f.unit and f.unit.is_stunned then
            watches[f]=nil
        else
            s.moved=s.moved or moving(s.unit)
            if now+1e-6>=s.at then
                watches[f]=nil
                hit(R,st,s)
            end
        end
    end
    for _,f in pairs(st.entities) do
        if type(f.enemy)=="table" and f.melee and f.melee.attacks and live(f)
            and not watches[f] and not (f.unit and f.unit.is_stunned) then
            local blockers=f.enemy.blockers or {}
            local e=st.entities[blockers[1]]
            local first=f.melee.attacks[1]
            local a=first
            if e then
                for _,atk in ipairs(f.melee.attacks) do
                    if ordinary(atk) and (not a or (atk.ts or -1)>(a.ts or -1)) then a=atk end
                end
            end
            if a and ordinary(a) then
                local stamp=a.ts or -100
                local dist=reach(f,a)
                local pass=false
                if not e and #runners>0 and #blockers==0 and now-stamp>=a.cooldown
                    and not f.ranged and not f.boss and not f.enemy.boss and not f.enemy.hold_advance
                    and not (f.unit and f.unit.is_silent) and (not a.chance or a.chance>=1) and not a.shared_cooldown then
                    local best=dist
                    for _,u in ipairs(runners) do
                        local d=gap(f.pos,u.pos)
                        if d<=best and allowed(f,u,a) then best,e=d,u end
                    end
                    if e then pass=true stamp=now a.ts=now end
                end
                if e and stamp>=0 and stamp<=now and now<stamp+a.hit_time and allowed(f,e,a)
                    and (e.hero or e.soldier or e.summon or e.reinforcement) then
                    watches[f]={foe=f,unit=e,attack=a,at=stamp+a.hit_time,range=dist,pass=pass}
                end
            end
        end
    end
end
-- Estimate the last useful instant to disengage, with one planner tick of slack.
function M.danger(R,e,now)
    local best,left,outer
    for f,s in pairs(R.swings or {}) do
        if s.unit==e and live(f) and not (f.unit and f.unit.is_stunned) then
            local diff=s.range-gap(f.pos,e.pos)
            local t=s.at-now
            if diff>=-2 and t>0 and t<=(max(0,diff)+6)/max(1,e.motion.max_speed or 65)+.115
                and (not left or t<left) then best,left,outer=f,t,s.range end
        end
    end
    return best,outer,left
end
return M
