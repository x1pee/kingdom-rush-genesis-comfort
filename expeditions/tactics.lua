-- Team assignments and local footwork. Combat scripts own targeting, damage, stuns and skill costs.
local M={}
local min,max,abs,sqrt=math.min,math.max,math.abs,math.sqrt
local V=require("klua.vector")
local bit=require("bit")
local function point(p) return V.v(p.x,p.y) end
local function gap(p,q)
    local x,y=p.x-q.x,(p.y-q.y)/.7
    return sqrt(x*x+y*y)
end
-- Per-kit safe HP fraction, engagement band, step length and preferred spacing.
-- Disengage and re-entry thresholds differ to avoid oscillation when wounded.
local profiles={
    hero_bolin   ={style="gunner", low=.43, resume=.74, min=70, reach=200, step=42, band=.83},
    hero_illiana ={style="archer", low=.46, resume=.76, min=70, reach=165, step=24, band=.84},
    hero_zefira  ={style="hammer", low=.42, resume=.76, min=70, reach=150, step=23, band=.78},
    hero_myriath ={style="mirror", low=.43, resume=.72, min=70, reach=125, step=17, band=.85},
    hero_osnir   ={style="runner", low=.36, resume=.67, min=80, reach=200, step=46, band=.76},
    hero_ashbite ={style="flame",  low=.34, resume=.66, min=50, reach=220, step=40, band=.65},
    hero_faustus ={style="venom",  low=.38, resume=.68, min=50, reach=220, step=34, band=.78},
    hero_drakkan ={style="blink",  low=.37, resume=.69, min=50, reach=220, step=29, band=.64},
    hero_gerald  ={style="shield", low=.26, resume=.56, step=19},
    hero_rhodes  ={style="guard",  low=.24, resume=.55, step=16},
    hero_connor  ={style="risk",   low=.18, resume=.46, step=26},
    hero_malik   ={style="cleave", low=.21, resume=.42, step=17},
    hero_oni     ={style="duel",   low=.30, resume=.58, step=24},
    hero_ignus   ={style="burn",   low=.35, resume=.64, step=30},
    hero_princess={style="parry",  low=.37, resume=.67, step=25},
}
M.profiles=profiles
-- Additional, scripted allies use the same commands only when the game exposes a controllable rally.
M.guests={
    hero_stage_05_alleria={style="archer",low=.42,resume=.73,min=70,reach=150,step=25,band=.84},
    hero_stage_22_alleria={style="archer",low=.44,resume=.77,min=70,reach=200,step=35,band=.87},
    hero_stage_24_alleria={style="archer",low=.44,resume=.77,min=70,reach=200,step=35,band=.87},
    hero_stage_18_denas={style="shield",low=.27,resume=.56,step=22},
    hero_stage_15_lord_blackburn={style="cleave",low=.31,resume=.63,step=22},
}
function M.profile(e) return profiles[e.template_name] or M.guests[e.template_name] end
local states
-- Only undo a value this controller still owns. A slow or a native speed
-- change applied during the burst takes precedence.
local function clear_step(e,s)
    local m=e.motion
    if m and m.max_speed and s.accelerated and s.normal and abs(m.max_speed-s.accelerated)<.001 then m.max_speed=s.normal end
    s.normal,s.accelerated,s.untilStep=nil,nil,nil
end
function M.expire(R,st)
    for e,s in pairs(R.steps or {}) do
        if not s.untilStep or st.tick_ts>=s.untilStep or not e.motion or not e.nav_rally
            or e.health.dead or e.health.hp<=0 or (e.unit and e.unit.is_stunned)
            or e.motion.arrived and not e.nav_rally.new or st.entities[e.id]~=e then
            clear_step(e,s)
            R.steps[e]=nil
        end
    end
end
local function accelerate(e,s,p,now,len)
    local dx,dy=p.x-e.pos.x,(p.y-e.pos.y)/.7
    local reverse=s.dx and now-s.stepped<2 and dx*s.dx+dy*s.dy<0
    s.dx,s.dy,s.stepped=dx,dy,now
    clear_step(e,s)
    local speed=e.motion.max_speed
    if not speed or speed<=0 or len>98 or len<7 or now<(s.recoverStep or 0) then return end
    s.normal=speed
    local record=s.R.roster and s.R.roster[e]
    local ranged=M.profile(e) and M.profile(e).reach
    local boost=ranged and (reverse and 1.10 or 1.06) or (reverse and 1.16 or 1.12)
    s.accelerated=min(speed,record and record.walk or speed)*boost
    s.untilStep=now+min(.38,len/s.accelerated)
    s.recoverStep=now+.46
    e.motion.max_speed=s.accelerated
    s.R.steps[e]=s
end
function M.start(R)
    M.lane=R.pack.lane
    for e,s in pairs(R.steps or {}) do clear_step(e,s) end
    R.steps={}
    states=setmetatable({}, {__mode="k"})
    R.next_plan,R.tactic_error,R.jobs,R.incoming=0,nil,{},{}
end
M.manual_seconds=3.5
function M.manual(e,cancel,stamp)
    if not (e and e.hero and states) then return end
    local old=states[e]
    if old and old.normal then clear_step(e,old) old.R.steps[e]=nil end
    local untilTime=old and old.untilManual
    if not cancel then untilTime=(stamp or 0)+M.manual_seconds end
    states[e]={untilManual=untilTime}
    return untilTime
end
local function alive(e)
    local h=e and e.health
    return e and e.pos and h and not h.dead and (h.hp or 0)>0 and (h.hp_max or 0)>0
        and not e.pending_removal
end
local function stunned(e) return e.unit and e.unit.is_stunned end
local function ground(e)
    local f=e.vis and e.vis.flags
    return not (type(f)=="number" and type(F_FLYING)=="number" and bit.band(f,F_FLYING)~=0)
end
local function basic(list)
    local fallback
    for _,a in ipairs(list or {}) do
        if not a.disabled then
            if a.basic_attack then return a end
            fallback=fallback or a
        end
    end
    return fallback
end
local function ready(a,now)
    return a and not a.disabled and type(a.cooldown)=="number"
        and (type(a.ts)~="number" or a.ts+a.cooldown<=now)
end
local function observe(list,s,now,kind)
    for idx,a in ipairs(list or {}) do
        local ts=a.ts
        if type(ts)=="number" and ts<=now and not a.disabled then
            local prev=s.stamps[a]
            s.stamps[a]=ts
            if prev and ts>prev and now-ts<2 then
                local wind=tonumber(a.cast_time) or tonumber(a.throw_time) or tonumber(a.hit_time)
                    or tonumber(a.shoot_time) or (kind=="skill" and .36 or .3)
                local release=ts+wind+.035
                if s.R.trace and (kind=="skill" or idx>1) then
                    s.R.pack.trace.event(s.R,s.e,"ability-clock",nil,kind..idx.." cd="..tostring(a.cooldown))
                end
                s.busy=max(s.busy,release)
                if kind~="skill" and (a.basic_attack or a==list[1]) then
                    s.strike=release
                    s.next_hit=ts+(tonumber(a.cooldown) or 1.5)
                end
            end
        end
    end
end
-- Shorten only the tail of a single, identified basic attack. A projectile in
-- flight or applied melee damage is required. Never alter the attack timer.
local function recover_frames(e,s,R,now)
    local sp=e.render and e.render.sprites and e.render.sprites[1]
    if not sp or sp.loop or sp.loop_forced or type(sp.ts)~="number" or type(sp.name)~="string"
        or sp.ts==s.trimmed or sp.ts>now or now-sp.ts>1.45 or stunned(e) then return end
    if sp.name:find("skill",1,true) or sp.name:find("cast",1,true) or sp.name:find("special",1,true) then return end
    local record=R.roster and R.roster[e]
    local ranged=R.released and R.released[e]
    local shot=ranged and basic(e.ranged and e.ranged.attacks)
    local melee=record and record.close and record.close>=sp.ts and basic(e.melee and e.melee.attacks)
    local a=shot or melee
    if not a or a.disabled or a.hit_times or a.shoot_times or type(a.loops)=="number" and a.loops>1
        or type(a.animation)~="string" or not (sp.name==a.animation or sp.name:sub(1,#a.animation+1)==a.animation.."_")
        or not a.basic_attack and a~=(shot and e.ranged or e.melee).attacks[1] then return end
    local impact=tonumber(shot and a.shoot_time or a.hit_time)
    if not impact or now-sp.ts<impact+.025 or type(a.ts)~="number" or a.ts<sp.ts-.09 then return end
    if shot and (not a.bullet or ranged.template_name~=a.bullet) then return end
    local frames=shot and 3 or 2
    if record and record.rank>=8 then frames=frames+(record.rank==10 and 2 or 1) end
    sp.ts=sp.ts-frames/(FPS or 30)
    s.trimmed=sp.ts
    if R.trace then R.pack.trace.event(R,e,"short-recovery",nil,"frames="..frames) end
end

local function casting(e,now,s)
    local sp=e.render and e.render.sprites and e.render.sprites[1]
    if not sp then return false end
    local n=sp.name
    if type(n)~="string" or type(sp.ts)~="number" then return false end
    local age=now-sp.ts
    if age<0 then return false end
    if n:find("skill",1,true) or n:find("ult",1,true) or n:find("cast",1,true)
        or n:find("special",1,true) or n:find("teleport",1,true) then return age<1.6 end
    -- A new close threat must not cancel an arrow that has yet to leave the bow.
    if n:find("attack",1,true) or n:find("shoot",1,true) then
        local shot=basic(e.ranged and e.ranged.attacks)
        local hit=basic(e.melee and e.melee.attacks)
        local before=shot and shot.shoot_time or hit and hit.hit_time
        return age<min(.65,tonumber(before) or .27) and not (s.strike and s.strike<=now)
    end
    return false
end

-- Never initiate a move into a hit that can finish this hero. Keep this
-- separate from the current melee target: the dangerous attacker can be second.
local function lethal_at(e,pos,enemies)
    local closest,dist=nil,math.huge
    for _,other in ipairs(enemies) do
        local d=gap(pos,other.pos)
        if d<dist and d<90 and not stunned(other) and ground(other) then
            local a=basic(other.melee and other.melee.attacks)
            local range=other.melee and tonumber(other.melee.range) or 0
            if a and d<max(68,range) and e.health.hp<=(tonumber(a.damage_max) or 0)*1.12 then
                closest,dist=other,d
            end
        end
    end
    return closest,dist
end
local function threats(e,enemies,groundOnly)
    local nearest,d,count,pack=nil,math.huge,0,0
    for _,f in ipairs(enemies) do
        local r=gap(e.pos,f.pos)
        if (not groundOnly or ground(f)) and (r<d or r==d and nearest and (f.id or 0)<(nearest.id or 0)) then nearest,d=f,r end
        if r<78 then count=count+1 end
        if r<145 then pack=pack+1 end
    end
    return nearest,d,count,pack
end
local function risk(p,enemies,omit)
    local cost=0
    for _,f in ipairs(enemies) do
        if f~=omit then
            local d=gap(p,f.pos)
            if d<125 then cost=cost+max(0,115-d)*.35+max(0,72-d)*2.5 end
        end
    end
    return cost
end
local function traversable(grid,mask,p)
    if type(mask)~="number" or not grid.cell_type then return true end
    local cell=grid:cell_type(p.x,p.y)
    return cell and bit.band(cell,mask)~=0 and (not TERRAIN_NOWALK or bit.band(cell,TERRAIN_NOWALK)==0)
end
local function path(e,from,p,transfer,search)
    local grid=require("grid_db")
    local mask=e.nav_grid.valid_terrains or TERRAIN_LAND
    if not traversable(grid,mask,p) then return end
    local route
    if M.lane then route=M.lane.route(e,from,p,transfer,search)
    else route=grid:find_waypoints(from,e.nav_rally.center,p,mask) end
    if not route or #route==0 then return end
    local len,prev=0,from
    for _,node in ipairs(route) do
        if not (node.x and node.y) then return end
        local length=gap(prev,node)
        if ground(e) and length>4 then
            local sections=math.ceil(length/4)
            for i=1,sections-1 do
                local t=i/sections
                local sample=V.v(prev.x+(node.x-prev.x)*t,prev.y+(node.y-prev.y)*t)
                if not traversable(grid,mask,sample) then return end
            end
        end
        if not traversable(grid,mask,node) then return end
        len=len+length
        prev=node
    end
    -- Refuse detours round walls, even when the end cell is close in a straight line.
    if len>gap(from,p)*(transfer and 2.45 or 1.6)+18 then return end
    return route
end
local function move(e,s,p,now,prechecked)
    if gap(e.pos,p)<7 then return false end
    local way=prechecked or path(e,e.pos,p)
    if not way then return false end
    local rally=e.nav_rally
    local length,prev=0,e.pos
    for _,q in ipairs(way) do length=length+gap(prev,q) prev=q end
    accelerate(e,s,p,now,length)
    e.nav_grid.waypoints=way
    rally.center,rally.pos=point(p),point(p)
    rally.move_order,rally.new=0,true
    s.last=point(p)
    s.moved=true
    s.automatic=true
    s.wait=now+.2
    return true
end
local function cancel_approach(e,s,now)
    -- Only discard waypoints that this controller issued.
    if not s.automatic then return end
    clear_step(e,s)
    local rally=e.nav_rally
    rally.pos,rally.center=point(e.pos),point(e.pos)
    e.nav_grid.waypoints={}
    rally.move_order,rally.new=0,true
    s.last,s.automatic,s.wait=point(e.pos),nil,now+.25
end
-- Sample the backward arc. Penalize both the new position and the path across it.
local angles={0,.48,-.48,.94,-.94,1.36,-1.36}
local steps={1,.72,.48}
local escapeAngles={0,.32,-.32,.64,-.64,.96,-.96,1.25,-1.25,1.52,-1.52}
local escapeSteps={1,.72,.48,.34,.25}
local function back(e,s,f,enemies,now,dest,limit,emergency)
    local dx,dy=e.pos.x-f.pos.x,(e.pos.y-f.pos.y)/.7
    local d=sqrt(dx*dx+dy*dy)
    if d<.01 then dx,dy=-1,0 else dx,dy=dx/d,dy/d end
    -- A small shuffle inside melee reach cancels a blow but doesn't avoid one.
    local breakout=emergency and e.template_name=="hero_connor" and e.soldier and e.soldier.target_id and d<=62
        and max(70,(tonumber(f.melee and f.melee.range) or 46)+12) or 0
    local options={}
    local step=max(14,dest-d)
    local present=risk(e.pos,enemies,f)
    local function crossfire(pos)
        local danger=0
        for _,q in ipairs(s.R.shooters or {}) do
            local r=gap(pos,q.f.pos)
            if r>=(q.a.min_range or 0) and r<=q.a.max_range+3 then
                danger=danger+50+(q.a.max_range-r)*.22
            end
        end
        return danger
    end
    for _,scale in ipairs(emergency and escapeSteps or steps) do
        for _,theta in ipairs(emergency and escapeAngles or angles) do
            local c,b=math.cos(theta),math.sin(theta)
            local p=V.v(e.pos.x+(dx*c-dy*b)*step*scale,e.pos.y+.7*(dy*c+dx*b)*step*scale)
            local dist=gap(p,f.pos)
            local home=gap(p,s.home)
            local cost=risk(p,enemies,f)
            local mid=V.v((p.x+e.pos.x)*.5,(p.y+e.pos.y)*.5)
            if dist>=max(breakout,d+7) and dist<=limit and cost<=present+6 and risk(mid,enemies,f)<=present+10
                and home<=(emergency and 215 or 150) then
                local score=abs(dist-dest)+home*.08+cost*2+abs(theta)*6+crossfire(p)
                options[#options+1]={p=p,score=score}
            end
        end
    end
    table.sort(options,function(a,b)return a.score<b.score end)
    local grid,tries=require("grid_db"),0
    for _,candidate in ipairs(options) do
        -- Off-road cells must not consume the pathfinding budget.
        if traversable(grid,e.nav_grid.valid_terrains,candidate.p) and (not M.lane or M.lane.valid(e,candidate.p)) then
            if move(e,s,candidate.p,now) then return true end
            tries=tries+1
            if tries>=9 then break end
        end
    end
    -- At the edge of the assigned area, turn sideways instead of getting pinned.
    -- The midpoint must stay clear of contact and other enemies.
    if d>42 and gap(e.pos,s.home)>75 then
        for _,theta in ipairs({1.63,-1.63,1.82,-1.82,1.96,-1.96}) do
            local c,b=math.cos(theta),math.sin(theta)
            local length=min(96,max(68,d+9))
            local p=V.v(e.pos.x+(dx*c-dy*b)*length,e.pos.y+.7*(dy*c+dx*b)*length)
            local mid=V.v((p.x+e.pos.x)*.5,(p.y+e.pos.y)*.5)
            if gap(p,s.home)<=(emergency and 215 or 150)
                and gap(p,f.pos)>max(breakout,d+8) and gap(p,f.pos)<=limit and gap(mid,f.pos)>50
                and risk(p,enemies,f)<=present+4 and risk(mid,enemies,f)<=present+6
                and move(e,s,p,now) then return true end
        end
    end
    -- At an inside corner the nine longest options can all cut grass.
    -- Check smaller, chiefly lateral steps before giving up the retreat.
    if emergency then
        local budget=8
        for _,len in ipairs({52,36,24,16,10}) do
            for _,theta in ipairs({1.57,-1.57,.79,-.79,0,1.94,-1.94,2.24,-2.24}) do
                local c,b=math.cos(theta),math.sin(theta)
                local q=V.v(e.pos.x+(dx*c-dy*b)*len,e.pos.y+.7*(dy*c+dx*b)*len)
                if gap(q,f.pos)>max(breakout,d+7) and gap(q,f.pos)<=limit and gap(q,s.home)<=215
                    and risk(q,enemies,f)<=present+4 and traversable(grid,e.nav_grid.valid_terrains,q) and (not M.lane or M.lane.valid(e,q)) then
                    if move(e,s,q,now) then return true end
                    budget=budget-1
                    if budget==0 then s.wait=now+.3 return false end
                end
            end
        end
    end
    s.wait=now+.3
    return false
end
local function close_point(e,f,keep)
    local d=gap(e.pos,f.pos)
    if d<=keep then return point(e.pos) end
    return V.v(f.pos.x+(e.pos.x-f.pos.x)*keep/d,f.pos.y+(e.pos.y-f.pos.y)*keep/d)
end

-- Leave the actual hammer to the hero script. Abort the approach if the
-- attack stops being safe. A new stun or a completed attack starts the peel.
local function hammer(e,s,f,d,pack,enemies,now,R)
    local skill=e.hero.skills and e.hero.skills.skill_a
    local a=e.melee and e.melee.attacks and e.melee.attacks[2]
    if s.dive then
        local done=not a or a.ts~=s.hammer or stunned(f) or now>s.dive
            or f~=s.victim or pack>1 or e.health.hp<e.health.hp_max*.56
        if not done then return true end
        s.dive,s.victim,s.lock=nil,nil,now+3
        if d<100 then back(e,s,f,enemies,now,117,146) end
        return true
    end
    if not skill or skill.disabled or (skill.level or 0)<1 or not ready(a,now)
        or now<(s.lock or 0) or d>110 or pack>1 or not ground(f)
        or R.pack.recovery.boss(f) or f.health.ignore_damage or stunned(f)
        or e.health.hp<e.health.hp_max*.78 then return false end
    local p=close_point(e,f,24)
    if gap(p,s.home)>110 or risk(p,enemies,f)>0 or lethal_at(e,p,enemies) or gap(p,e.pos)<8 and d>50 then return false end
    local out=gap(p,e.pos)<8 or path(e,e.pos,p)
    local escape=d>=78 and e.pos or V.v(f.pos.x-108,f.pos.y)
    if not out or not path(e,p,escape) then return false end
    if out==true or move(e,s,p,now,out) then
        s.reason='hammer'
        s.dive,s.hammer,s.victim=now+gap(e.pos,p)/70+1.35,a.ts,f
        return true
    end
    return false
end

-- Buy the native caster a short window when the group it needs is in range.
-- No injected casts or cooldown edits. Yield once per ready period.
local function cast_window(e,s,now,pack,d,enemies)
    local list=e.timed_attacks and e.timed_attacks.list
    if not list then return end
    for _,a in ipairs(list) do
        local wind=tonumber(a.cast_time) or tonumber(a.shoot_time) or tonumber(a.hit_time)
        local outer=tonumber(a.max_range) or tonumber(a.range) or tonumber(a.detection_radius) or tonumber(a.detection_range)
        if ready(a,now) and (wind or outer) and s.reserved[a]~=(a.ts or false) then
            local count=0
            for _,other in ipairs(enemies) do
                local r=gap(e.pos,other.pos)
                if r>=(tonumber(a.min_range) or 0) and r<=(outer or 125) then count=count+1 end
            end
            if count>=(tonumber(a.min_targets) or 1) then
                s.reserved[a]=a.ts or false
                s.reason="cast-window"
                s.busy=now+min(.75,(wind or .24)+.06)
                return true
            end
        end
    end
end

local function ranged(e,s,p,f,d,pack,enemies,now,R)
    local shot=basic(e.ranged and e.ranged.attacks)
    local inner=shot and shot.min_range or p.min
    local reach=shot and shot.max_range or p.reach
    local band=reach*p.band
    if p.style=="hammer" and hammer(e,s,f,d,pack,enemies,now,R) then return end
    if p.style=="mirror" and pack>1 then band=reach*.91 end
    if p.style=="flame" and pack>2 then band=reach*.60 end
    if p.style=="venom" and (f.health.hp/f.health.hp_max)<.35 then band=reach*.7 end
    if p.style=="blink" and pack>1 then
        local pulse=e.hero.skills and e.hero.skills.skill_b
        band=pulse and not pulse.disabled and (pulse.level or 0)>0 and pack>=3 and 84 or reach*.8
    end
    if p.style=="gunner" and f.ranged then band=reach*.91 end
    if p.style=="archer" and pack>1 then band=reach*.9 end
    if p.style=="runner" and pack>1 then band=reach*.88 end
    band=max(inner+12,min(reach-6,band))
    local released=s.strike and s.strike<=now and now-s.strike<.6
    -- Close the gap only back toward the player's post. Never pursue a runner off lane.
    if d>reach and gap(s.home,e.pos)>22 and gap(s.home,f.pos)<reach
        and gap(s.home,f.pos)>inner+22 and risk(s.home,enemies,nil)<9 then
        move(e,s,s.home,now)
    elseif d<inner+12 or (p.style=="runner" and d<inner+23) then
        back(e,s,f,enemies,now,band,reach-4)
        s.strike=nil
    elseif p.style=="gunner" and d<=reach and ready(shot,now) then
        s.reason="rifle-ready"
    elseif cast_window(e,s,now,pack,d,enemies) then
        return
    elseif released and d<band-9 then
        local interval=max(.18,(s.next_hit or now+.5)-now-.12)
        local travel=min(p.step,(e.motion.max_speed or 65)*interval)
        if travel>=8 then
            s.reason="kite"
            back(e,s,f,enemies,now,min(band,d+travel),reach-4)
        end
        s.strike=nil
    end
end

local function melee(e,s,p,f,d,near,enemies,now)
    if not ground(f) then return end
    local style=p.style
    if s.return_at then
        if now<s.return_at then return end
        s.return_at=nil
        if d>38 and gap(s.home,f.pos)<105 and near<3 then
            local q=close_point(e,f,style=="guard" and 39 or 26)
            if risk(q,enemies,f)<60 and not lethal_at(e,q,enemies) and move(e,s,q,now) then return end
        end
        if d>58 then s.regroup=true end
        return
    end
    if s.regroup and gap(e.pos,s.home)>18 and gap(e.pos,f.pos)>46 then
        -- Back to the assigned road, never chase an enemy past it.
        if near<2 and risk(s.home,enemies,f)<70 and not lethal_at(e,s.home,enemies) then
            if move(e,s,s.home,now) then s.regroup=nil end
        end
        return
    end
    if d<46 then s.regroup=nil end
    -- Intercept a lone straggler just outside native block radius, but keep
    -- defenders near their post. Only consent to one small approach per cooldown.
    local fence=(style=="guard" or style=="shield") and 64 or 88
    if d>(style=="risk" and 37 or 52) and d<fence and gap(s.home,f.pos)<fence and not s.strike
        and now>=(s.intercept or 0) and e.health.hp>e.health.hp_max*p.resume
        and not f.boss and not f.enemy.boss and not f.health.ignore_damage
        and not (e.soldier and e.soldier.target_id) then
        local q=close_point(e,f,28)
        if risk(q,enemies,f)<20 and not lethal_at(e,q,enemies) and move(e,s,q,now) then
            s.intercept=now+2.5
            return
        end
    end
    if not s.strike or now<s.strike then return end
    s.strike=nil
    local attack=basic(f.melee and f.melee.attacks)
    if not attack or stunned(f) or d>58 then return end
    -- Only give up a block to evade a plausible counterattack. A stunned
    -- target or an enemy still on cooldown is a window for another free hit.
    local nextEnemy=(tonumber(attack.ts) or -100)+(tonumber(attack.cooldown) or 0)
    local nextSelf=s.next_hit or now+1
    if nextEnemy>nextSelf then return end
    if near>=2 and cast_window(e,s,now,near,d,enemies) then return end
    local hp=e.health.hp/e.health.hp_max
    local allies=f.enemy and f.enemy.blockers
    local solo=type(allies)=="table" and #allies==1 and allies[1]==e.id
    if (style=="shield" and solo and hp>.5) or (style=="guard" and near>=2) then return end
    if e.template_name=="hero_malik" and e.soldier and e.soldier.target_id then
        -- A timestamp is not an impact. Keep the hammer in contact until
        -- there is real damage and an actual counterattack to evade.
        s.reason="hold-hammer"
        return
    end
    if (style=="cleave" or style=="burn") and near>=2 and hp>.55 then return end
    if style=="duel" and f.health.hp/f.health.hp_max<.25 then return end
    if style=="parry" and e.dodge and (e.dodge.active or e.dodge.counter_attack_pending) then return end
    -- Connor needs contact for his counter and combat recovery. Break away
    -- from a real threat, never on a prediction from his own swing clock.
    if style=="risk" then s.reason="hold-contact" return end
    local span=max(54,(tonumber(f.melee.range) or 40)+8,d+p.step)
    if span>90 then return end
    local speed=max(25,tonumber(e.motion.max_speed) or 60)
    local budget=(nextSelf-now-.06)*speed
    local contact=style=="guard" and 39 or 26
    if budget<span-d+span-contact then span=min(span,(budget+d+contact)/2) end
    if span<max(50,(tonumber(f.melee.range) or 40)+2) then return end
    if back(e,s,f,enemies,now,span,94) then
        s.reason="bait"
        s.return_at=max(now+.2,nextSelf-(gap(s.last,f.pos)-contact)/speed-.06)
    end
end
-- Only commit to legal destinations. Block along the path, not behind a runner.
local function redeploy(e,s,p,j,enemies,now)
    local f=j.f
    local aim=not p.reach and s.R.pack.director.intercept(e,j) or j.point
    local keep=not j.guard and p.reach and p.reach*p.band or 0
    local dx,dy=e.pos.x-aim.x,(e.pos.y-aim.y)/.7
    local length=max(.01,sqrt(dx*dx+dy*dy))
    dx,dy=dx/length,dy/length
    local candidates={}
    if keep>0 then
        for _,theta in ipairs({0,.52,-.52,1.05,-1.05,1.57,-1.57,2.1,-2.1,3.14}) do
            local c,b=math.cos(theta),math.sin(theta)
            local pos=V.v(aim.x+keep*(dx*c-dy*b),aim.y+.7*keep*(dy*c+dx*b))
            local riskHere=risk(pos,enemies,nil)
            local archers=0
            for _,shot in ipairs(s.R.shooters) do
                local d=gap(pos,shot.f.pos)
                if d>= (shot.a.min_range or 0) and d<=shot.a.max_range then archers=archers+1 end
            end
            if riskHere<34 and not lethal_at(e,pos,enemies) then
                candidates[#candidates+1]={pos=pos,cost=gap(pos,e.pos)+riskHere*3+archers*95}
            end
        end
        table.sort(candidates,function(a,b)return a.cost<b.cost end)
    else
        local close=close_point(e,f,21)
        for _,pos in ipairs({aim,close,f.pos,V.v(aim.x+14,aim.y),V.v(aim.x-14,aim.y),
            V.v(aim.x,aim.y+10),V.v(aim.x,aim.y-10)}) do
            if j.guard or s.fearless or not lethal_at(e,pos,enemies) then candidates[#candidates+1]={pos=pos} end
        end
    end
    local R=s.R
    local search=s.tree
    local mask=e.nav_grid.valid_terrains or TERRAIN_LAND
    if not search or search.invalid or search.origin.x~=e.pos.x or search.origin.y~=e.pos.y
        or mask~=search.mask or now>search.expires then
        search={origin=point(e.pos),mask=mask,expires=now+.65}
    else search.resumed=true end
    search.pending=false
    if R.routeClock and M.lane and M.lane.grow then
        search.clock=R.routeClock
        local start=search.clock()
        search.deadline=start+math.min(.0016,math.max(0,R.routeBudget))
        search.started=start
    end
    s.tree=nil
    local function done()
        if search.clock then
            R.routeBudget=R.routeBudget-(search.clock()-search.started)
        end
        return true
    end
    for _,q in ipairs(candidates) do
        if gap(e.pos,q.pos)<8 then return done() end
        local route=path(e,e.pos,q.pos,true,search)
        if route and move(e,s,q.pos,now,route) then
            s.home,s.transfer,s.failed=point(q.pos),f,nil
            s.trackAt=now+.65
            s.return_at,s.regroup,s.dive=nil,nil,nil
            return done()
        end
    end
    -- Approach the last bend from the road side when the final node is off-screen.
    if j.guard then
        for _,len in ipairs({32,58,86}) do
            for _,theta in ipairs({0,.6,-.6,1.3,-1.3}) do
                local c,b=math.cos(theta),math.sin(theta)
                local q=V.v(f.pos.x+len*(dx*c-dy*b),f.pos.y+.7*len*(dy*c+dx*b))
                if gap(q,f.pos)<gap(e.pos,f.pos)-7 then
                    local route=path(e,e.pos,q,true,search)
                    if route and move(e,s,q,now,route) then
                        s.home,s.transfer,s.failed=point(q),f,nil
                        return done()
                    end
                end
            end
        end
    end
    done()
    if search.pending or search.invalid then
        if not search.invalid then s.tree=search end
        s.guardAt,s.reason=now+.08,"route-pending"
        return false
    end
    s.failed,s.retry,s.reason=f,now+.65,"no-route"
    return false
end

-- Gerald's death handler tests slot 3 with a strict elapsed > cooldown.
-- It owns the revival, knockback, healing and clock. Never synthesize a proc.
local function relic_ready(e,now)
    if e.template_name~="hero_gerald" then return false end
    local skill=e.hero.skills and e.hero.skills.skill_c
    local a=e.timed_attacks and e.timed_attacks.list and e.timed_attacks.list[3]
    if not skill or skill.disabled or not a or a.disabled then return false end
    local level=tonumber(skill.level)
    if level and level<=0 or not level and a.disabled~=false then return false end
    return type(a.ts)=="number" and type(a.cooldown)=="number" and a.cooldown>0 and now-a.ts>a.cooldown
end
local function plan(e,p,game,R,enemies,now)
    local rally=e.nav_rally
    local shot=basic(e.ranged and e.ranged.attacks)
    if p.reach and shot and shot.max_range and shot.max_range>0 and p.reach~=shot.max_range then
        p=setmetatable({reach=shot.max_range},{__index=p})
    end
    local s=states[e]
    if not s then s={} states[e]=s end
    s.R,s.e=R,e
    s.reason,s.foe="idle",nil
    if s.untilManual and now<s.untilManual then s.reason="manual" return end
    s.untilManual=nil
    local function reset()
        s.home=point(rally.center)
        s.last=point(rally.center)
        s.busy=0
        s.automatic,s.victim,s.lock,s.intercept,s.next_hit=nil,nil,nil,nil,nil
        s.transfer,s.trackAt,s.cutUntil=nil,nil,nil
        s.stamps,s.reserved,s.regroup={},{},nil
        s.wait=now
        s.manual,s.dive,s.return_at,s.strike,s.healing,s.breakAt=nil,nil,nil,nil,nil,nil
    end
    if (game.comfort_orders and game.comfort_orders[e]) or
        (game.comfort_routes and game.comfort_routes[e]) then
        s.manual,s.home,s.reason=true,nil,'manual'
        return
    end
    if not s.home or gap(s.last,rally.center)>2 then reset() end
    observe(e.ranged and e.ranged.attacks,s,now,"shot")
    observe(e.melee and e.melee.attacks,s,now,"hit")
    observe(e.timed_attacks and e.timed_attacks.list,s,now,"skill")
    recover_frames(e,s,R,now)
    if s.strike and now-s.strike>.65 then s.strike=nil end
    if stunned(e) or e.health.ignore_damage or e.hero.disabled then s.reason="disabled" return end
    local hpRatio=e.health.hp/e.health.hp_max
    local pressed=p.reach and hpRatio<.53 and e.soldier and e.soldier.target_id
    local job=R.jobs[e]
    local berserker=p.style=="risk"
    local parry=berserker and e.dodge and (e.dodge.active or e.dodge.counter_attack_pending)
    local fearless=relic_ready(e,now)
    s.fearless=fearless
    if fearless then
        s.healing,s.return_at,s.regroup,s.breakAt=nil,nil,nil,nil
    end
    local record=R.roster and R.roster[e]
    if record and record.casting then
        s.reason="cast-locked"
        return
    end
    local winding=now<s.busy or casting(e,now,s)
    if winding then s.reason="windup" return end
    if M.lane and not M.lane.valid(e,e.pos) and not e.in_cinematic and not rally.new
        and (e.motion.arrived~=false or pressed) and now>=(s.checkEdge or 0) then
        s.checkEdge=now+.35
        local dest=M.lane.exit(e,enemies)
        if dest and move(e,s,dest,now,{dest}) then
            s.home,s.reason=point(dest),"road-return"
            return
        end
    end
    if R.pack.strike and not fearless and not (job and job.guard) and not parry and not rally.new and e.motion.arrived~=false
        and not e.in_cinematic then
        local threat,radius,remaining=R.pack.strike.danger(R,e,now)
        local canEscape=threat and ((radius+5-gap(e.pos,threat.pos))<=max(0,remaining-.04)*(e.motion.max_speed or 65)*1.12)
        local hammerReady=e.template_name=="hero_malik" and e.soldier and e.soldier.target_id and
            (not record or not record.close or now-record.close>1 or record.lastTarget~=e.soldier.target_id)
        if threat and (p.reach or canEscape and not hammerReady or lethal_at(e,e.pos,enemies)) and not (s.dodgeUntil and now<s.dodgeUntil)
            and (not berserker or hpRatio<=p.low or lethal_at(e,e.pos,enemies))
            and (p.reach or hpRatio<p.resume or not (p.style=="shield" or p.style=="guard")) then
            local dest=math.max(radius+12,p.reach and p.min+12 or 0)
            if back(e,s,threat,enemies,now,dest,math.max(dest+42,120),true) then
                s.reason,s.foe,s.dodgeUntil="sidestep",threat,now+remaining+.12
                s.dive,s.strike=nil,nil
                if not p.reach then s.return_at=s.dodgeUntil end
                return
            end
        end
    end
    local archer,dist,outer,pressure,focused=R.pack.director.exposed(e,R,now)
    local crossfire=p.reach and (pressure>=3 or pressure>=2 and focused and hpRatio<.65)
    local walking=rally.new or (e.motion.arrived==false and not (e.soldier and e.soldier.target_id))
    if walking and not s.automatic then s.reason="player-move" return end
    if not walking then s.automatic,s.transfer=nil,nil end
    local j=R.jobs[e]
    if j and j.guard and (not (e.soldier and e.soldier.target_id)
        or e.soldier.target_id==j.f.id or gap(e.pos,j.f.pos)<90
        or j.eta and j.eta>gap(e.pos,j.point)/max(25,e.motion.max_speed or 60)) then
        s.reason,s.foe="last-line",j.f
        s.healing,s.return_at,s.dive,s.strike=nil,nil,nil,nil
        local engaged=e.soldier and e.soldier.target_id==j.f.id
        if engaged or gap(e.pos,j.f.pos)<30 or gap(e.pos,j.point)<16 then
            if walking and gap(s.last,j.f.pos)>44 then cancel_approach(e,s,now) end
            return
        end
        if walking and s.transfer==j.f and gap(s.last,j.point)<42 then return end
        if now>=(s.guardAt or 0) then
            s.guardAt=now+.34
            redeploy(e,s,p,j,enemies,now)
        end
        return
    end
    local f,d,near,pack=threats(e,enemies,not p.reach)
    local blocked=e.soldier and game.store.entities[e.soldier.target_id]
    if not p.reach and alive(blocked) and gap(e.pos,blocked.pos)>95 then blocked=nil end
    if not p.reach and alive(blocked) and blocked.enemy and ground(blocked) then
        f,d=blocked,gap(e.pos,blocked.pos)
    end
    s.foe=f
    s.reason=f and "engage" or "idle"
    local shooters,marked=pressure,focused
    local hp=e.health.hp/e.health.hp_max
    local body=R.recovery[e]
    local burst=body and body.wound and now-body.wound<1.2 and body.burst/e.health.hp_max or 0
    local lethal,reach=lethal_at(e,e.pos,enemies)
    if lethal then f,d=lethal,reach end
    -- Re-evaluate only our own approach. Do not interrupt a manual route,
    -- another retreat in progress, or a skill whose windup is still active.
    local abort=s.dive and (not f or f~=s.victim or pack>1 or stunned(f)
        or now>=s.dive or hp<.56 or lethal or lethal_at(e,s.last,enemies))
    local critical=pressed or crossfire or lethal or hp<=p.low or (burst>.11 and hp<min(.65,p.low+burst)) or (near>=3 and hp<p.low+.14)
    -- Rejoin only after real recovery. The old 2.4 s timeout could send
    -- a tank back into the same group at a few percent HP.
    local rallyWall=e.template_name=="hero_malik" and (f or j) and not lethal
        and not lethal_at(e,s.home,enemies) and not marked and shooters<2
        and s.breakAt and now-s.breakAt>=2.4 and burst==0 and hp>=.35
    if rallyWall or fearless then critical=false end
    if berserker and alive(blocked) and not lethal then
        if parry then s.reason="counter" return end
        -- Hold through light pressure. Leave on a burst, a real health
        -- emergency or a lethal next blow. Do not recoil on every block.
        if hp>p.low and burst<.16 and near<4 then
            critical=false
            s.healing,s.return_at,s.regroup=nil,nil,nil
        end
    end
    if walking then
        s.reason="moving"
        if not critical and s.cutUntil and now<s.cutUntil and alive(s.transfer)
            and gap(e.pos,s.transfer.pos)>36 then return end
        -- Check for contact before following a stale intercept to the rim.
        -- End only the automated rally so the native soldier can block.
        if not p.reach and s.transfer and not critical and f and d<=36 and
            R.pack.director.blockable(f) and not alive(blocked) then
            s.home,s.transfer,s.reason=point(e.pos),nil,"contact"
            cancel_approach(e,s,now)
            return
        end
        if not p.reach and s.transfer and j and not critical and now>=(s.trackAt or 0) and
            not alive(blocked) and not s.return_at then
            s.trackAt=now+.65
            local intercept=R.pack.director.intercept(e,j)
            local fresher=j.f==s.transfer and gap(intercept,s.last)>65
            local nearer=j.f~=s.transfer and gap(e.pos,j.f.pos)+85<gap(e.pos,s.transfer.pos)
            if (fresher or nearer) and gap(e.pos,intercept)>24 then
                s.reason,s.foe="reposition",j.f
                if redeploy(e,s,p,j,enemies,now) then return end
            end
        end
        if s.transfer and (not alive(s.transfer) or j and j.urgent and j.f~=s.transfer and (p.reach or j.guard)
            or f and d<(p.reach and p.min+8 or 40) and f~=s.transfer
            or archer and (marked or shooters>1) and gap(s.last,archer.pos)<dist) then
            s.transfer=nil
            cancel_approach(e,s,now)
            return
        end
        local approaching=f and gap(s.last,f.pos)<d
        if not abort and not (critical and approaching) then return end
        if s.transfer and critical and approaching then
            s.transfer,s.dive,s.healing=nil,nil,true
            s.home=point(e.pos)
            s.reason="abort-advance"
            cancel_approach(e,s,now)
            return
        end
        if not f or d>=100 then
            s.dive,s.victim,s.lock=nil,nil,now+3
            if not lethal_at(e,s.home,enemies) and risk(s.home,enemies,nil)<16 and move(e,s,s.home,now) then return end
            cancel_approach(e,s,now)
            return
        end
    elseif now<s.wait and not abort and (not critical or s.healing) then return end
    if critical then
        if not s.healing or burst>0 then s.breakAt=now end
        s.healing=true
        s.dive,s.return_at,s.strike=nil,nil,nil
    elseif s.healing and (hp>=p.resume or rallyWall) and (p.reach or not lethal_at(e,s.home,enemies)) then
        s.healing,s.regroup=nil,true
    elseif hp>=p.resume then
        s.breakAt=nil
    end
    -- Homing projectiles already in flight still hit. Break the next volley.
    if archer and not fearless and not s.dive and (marked or shooters>1 or s.healing or burst>0 or s.strike and s.strike<=now) then
        local released=s.strike and now>=s.strike
        local dangerous=marked or shooters>1 or s.healing or burst>0
        if not p.reach and not s.healing and not blocked and shooters==1 and hp>p.resume then
            local q=close_point(e,archer,24)
            if risk(q,enemies,archer)<30 and not lethal_at(e,q,enemies) and move(e,s,q,now) then
                s.reason,s.foe="rush-shooter",archer
                return
            end
        elseif (p.reach or s.healing or not blocked) and (dangerous or released) and now>=(s.peel or 0) then
            local want=outer+(shooters>=3 and 58 or shooters==2 and 36 or 13)
            if not dangerous then
                local budget=(s.next_hit-now-.1)*(e.motion.max_speed or 65)
                want=min(want,dist+max(0,budget),p.reach-3)
            end
            if want>=dist+7 and back(e,s,archer,enemies,now,want,want+8,true) then
                s.reason,s.foe,s.strike,s.peel="evade-volley",archer,nil,now+.45
                s.evaded=now+(shooters>=3 and 2.2 or min(1.25,max(.55,(s.next_hit or now+1)-now)))
                if shooters>=3 then s.home=point(s.last) end
                return
            end
        end
    end
    if s.healing then
        s.reason="recover"
        local safe=p.reach and max(118,p.reach*.86) or 113
        if f and d<safe then
            if not back(e,s,f,enemies,now,safe+18,260,true) then
                if walking then cancel_approach(e,s,now) end
                s.reason="escape-blocked"
                s.home=point(e.pos)
            end
        elseif f and not p.reach and d<150 and gap(e.pos,s.home)>60 then
            -- Hold the recovery position until the higher re-entry threshold.
            s.wait=now+.16
        end
        return
    end
    if not p.reach and alive(blocked) and blocked.enemy and not walking and not winding and
        (fearless or hp>p.resume) and now>=(s.cutAt or 0) and record and record.close and
        record.lastTarget==blocked.id and now-record.close<1.1 then
        local pass=R.pack.director.cutoff(R,e,blocked)
        if pass and redeploy(e,s,p,pass,enemies,now) then
            s.cutAt,s.cutUntil,s.reason,s.foe=now+3.5,now+1.1,"cut-off",pass.f
            return
        end
    end
    if fearless and alive(blocked) and blocked.enemy then
        s.reason,s.foe="relic-hold",blocked
        return
    end
    if abort and f and d<100 then
        s.dive,s.victim,s.lock=nil,nil,now+3
        if not back(e,s,f,enemies,now,117,146) then cancel_approach(e,s,now) end
        return
    end
    if not f then s.home=point(e.pos) s.dive,s.return_at=nil,nil return end

    if p.style=="gunner" and d>(p.reach or 200) and d<=360 and cast_window(e,s,now,pack,d,enemies) then return end
    if s.evaded and now<s.evaded and not (j and j.urgent) and d>(p.reach or 52) then return end
    if s.return_at and now>=s.return_at and d>90 then s.return_at=nil end
    local press=not p.reach and j and gap(e.pos,j.f.pos)>38
        and not (s.regroup and gap(e.pos,s.home)>18 and gap(s.home,j.f.pos)<d and d<240)
    if j and not s.dive and not s.return_at and not alive(blocked) and
        (press or p.reach and (d>p.reach or j.urgent and gap(e.pos,j.f.pos)>p.reach and not j.cover)) then
        s.reason,s.foe=j.cover and "support" or not p.reach and "advance" or "rotate",j.f
        if fearless then s.reason="relic-charge" end
        if redeploy(e,s,p,j,enemies,now) then return end
    end
    if fearless and d<=38 then s.reason="relic-hold" return end
    if d>max(240,p.reach or 0) then
        s.dive,s.return_at=nil,nil
        if gap(e.pos,s.home)>22 and risk(s.home,enemies,nil)==0 and not lethal_at(e,s.home,enemies) then
            if move(e,s,s.home,now) then s.regroup=nil end
        end
        return
    end
    if p.reach then ranged(e,s,p,f,d,pack,enemies,now,R)
    else melee(e,s,p,f,d,near,enemies,now) end
end

function M.tick(R,game)
    local store=game.store
    M.expire(R,store)
    local now=store.tick_ts
    local gui=game.game_gui
    if store.paused or gui.gui_hud_hidden or not store.entities then return end
    if gui.mode and (gui.mode==GUI_MODE_FINISHED or gui.mode==GUI_MODE_CINEMATIC_LOCK
        or gui.mode==GUI_MODE_TUTORIAL_LOCK or gui.mode==GUI_MODE_DISABLED) then return end
    local clock=love and love.timer and love.timer.getTime
    R.routeBudget,R.routeClock=.002,clock
    if now<R.next_plan then
        if clock and M.lane and M.lane.grow then
            local deadline=clock()+R.routeBudget
            for e,s in pairs(states) do
                local tree=s.tree
                if tree and (now>tree.expires or store.entities[e.id]~=e or not alive(e)
                    or tree.origin.x~=e.pos.x or tree.origin.y~=e.pos.y) then s.tree=nil
                elseif tree and tree.pending then
                    M.lane.grow(e,tree,clock,math.min(deadline,clock()+.001))
                    if clock()>=deadline then break end
                end
            end
        end
        return
    end
    R.next_plan=now+.085
    local enemies,heroes={},{}
    for _,e in pairs(store.entities) do
        if alive(e) then
            if type(e.enemy)=="table" and not e.health.ignore_damage and not (e.render and e.render.hidden) then
                enemies[#enemies+1]=e
            elseif type(e.hero)=="table" and M.profile(e) and not e.hero.is_clone and not e.is_clone
                and not (M.guests[e.template_name] and (e.in_cinematic or not e.ui or not e.ui.can_click))
                and e.nav_grid and e.nav_rally
                and e.nav_rally.center and e.motion then
                heroes[#heroes+1]=e
            end
        elseif e.hero then states[e]=nil end
    end
    -- Focus is a timed preference. A movement order or explicit Shift route
    -- already in progress can still finish after its input window expires.
    for e,order in pairs(game.comfort_orders or {}) do
        if order.expires and now>=order.expires then game.comfort_orders[e]=nil end
    end
    R.pack.director.assign(R,game,heroes,enemies,states,now)
    for _,e in ipairs(heroes) do
        local ok,err=pcall(plan,e,M.profile(e),game,R,enemies,now)
        if not ok then
            if R.trace then R.pack.trace.event(R,e,"plan-error") end
            if not states[e].warned then R.log("footwork "..e.template_name.." "..tostring(err)) end
            states[e].warned=true
            R.tactic_error=err
            states[e].wait=now+1
        elseif R.trace then
            local s=states[e]
            if s.moved or now>=(s.report or 0) or (s.lastReason~=s.reason and now>=(s.changed or 0)) then
                local last=s.last or e.pos
                local rate=R.pack.recovery.rate(e) or 0
                local f=s.foe
                R.pack.trace.event(R,e,s.reason,f,string.format("d=%d to=%d,%d regen=%.1f cd=%.2f block=%s",
                    f and math.floor(gap(e.pos,f.pos)) or 0,last.x,last.y,rate,max(0,(s.next_hit or 0)-now),tostring(e.soldier and e.soldier.target_id or "-")))
                if s.moved and s.accelerated then
                    R.pack.trace.event(R,e,"step",nil,string.format("speed=%d->%d",s.normal,s.accelerated))
                end
                s.moved,s.report,s.changed,s.lastReason=nil,now+5,now+.65,s.reason
            end
        end
    end
end
return M
