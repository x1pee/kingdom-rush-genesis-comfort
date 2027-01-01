-- Local footwork only. Combat scripts own targeting, damage, stuns and skill costs.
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
    hero_connor  ={style="risk",   low=.23, resume=.53, step=26},
    hero_malik   ={style="cleave", low=.33, resume=.65, step=28},
    hero_oni     ={style="duel",   low=.30, resume=.58, step=24},
    hero_ignus   ={style="burn",   low=.35, resume=.64, step=30},
    hero_princess={style="parry",  low=.37, resume=.67, step=25},
}
M.profiles=profiles
local states
function M.start(R)
    states=setmetatable({}, {__mode="k"})
    R.next_plan,R.tactic_error=0,nil
end
function M.manual(e,hold)
    if e and e.hero and states then states[e]={hold=hold,manual=true} end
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
    for _,a in ipairs(list or {}) do
        local ts=a.ts
        if type(ts)=="number" and ts<=now and not a.disabled then
            local prev=s.stamps[a]
            s.stamps[a]=ts
            if prev and ts>prev and now-ts<2 then
                local wind=tonumber(a.hit_time) or tonumber(a.shoot_time) or (kind=="skill" and .65 or .3)
                local release=ts+wind+.035
                s.busy=max(s.busy,release)
                if kind~="skill" and (a.basic_attack or a==list[1]) then
                    s.strike=release
                    s.next_hit=ts+(tonumber(a.cooldown) or 1.5)
                end
            end
        end
    end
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
local function path(e,from,p)
    local grid=require("grid_db")
    local mask=e.nav_grid.valid_terrains
    if not traversable(grid,mask,p) then return end
    local route=grid:find_waypoints(from,e.nav_rally.center,p,mask)
    if not route or #route==0 then return end
    local len,prev=0,from
    for _,node in ipairs(route) do
        if not (node.x and node.y) then return end
        len=len+gap(prev,node)
        prev=node
    end
    -- Refuse detours round walls, even when the end cell is close in a straight line.
    if len>gap(from,p)*1.6+18 then return end
    return route
end
local function move(e,s,p,now,prechecked)
    if gap(e.pos,p)<7 then return false end
    local way=prechecked or path(e,e.pos,p)
    if not way then return false end
    local rally=e.nav_rally
    e.nav_grid.waypoints=way
    rally.center,rally.pos=point(p),point(p)
    rally.move_order,rally.new=0,true
    s.last=point(p)
    s.automatic=true
    s.wait=now+.2
    return true
end
local function cancel_approach(e,s,now)
    -- Only discard waypoints that this controller issued.
    if not s.automatic then return end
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
    local options={}
    local step=max(14,dest-d)
    local present=risk(e.pos,enemies,f)
    for _,scale in ipairs(emergency and escapeSteps or steps) do
        for _,theta in ipairs(emergency and escapeAngles or angles) do
            local c,b=math.cos(theta),math.sin(theta)
            local p=V.v(e.pos.x+(dx*c-dy*b)*step*scale,e.pos.y+.7*(dy*c+dx*b)*step*scale)
            local dist=gap(p,f.pos)
            local home=gap(p,s.home)
            local cost=risk(p,enemies,f)
            local mid=V.v((p.x+e.pos.x)*.5,(p.y+e.pos.y)*.5)
            if dist>=d+7 and dist<=limit and cost<=present+6 and risk(mid,enemies,f)<=present+10
                and home<=(emergency and 215 or 150) then
                local score=abs(dist-dest)+home*.08+cost*2+abs(theta)*6
                options[#options+1]={p=p,score=score}
            end
        end
    end
    table.sort(options,function(a,b)return a.score<b.score end)
    local grid,tries=require("grid_db"),0
    for _,candidate in ipairs(options) do
        -- Off-road cells must not consume the pathfinding budget.
        if traversable(grid,e.nav_grid.valid_terrains,candidate.p) then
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
                and gap(p,f.pos)>d+8 and gap(p,f.pos)<=limit and gap(mid,f.pos)>50
                and risk(p,enemies,f)<=present+4 and risk(mid,enemies,f)<=present+6
                and move(e,s,p,now) then return true end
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
        s.dive,s.hammer,s.victim=now+gap(e.pos,p)/70+1.35,a.ts,f
        return true
    end
    return false
end

-- Buy the native caster a short window when the group it needs is in range.
-- No injected casts or cooldown edits. Yield once per ready period.
local function cast_window(e,s,now,pack,d)
    local list=e.timed_attacks and e.timed_attacks.list
    if not list then return end
    for _,a in ipairs(list) do
        if ready(a,now) and (tonumber(a.min_targets) or 1)<=pack and d>=(tonumber(a.min_range) or 0)
           and d<=(tonumber(a.max_range) or tonumber(a.range) or tonumber(a.detection_radius) or 125)
           and type(a.cast_time)=="number" and a.cast_time>0 and s.reserved[a]~=(a.ts or false) then
            s.reserved[a]=a.ts or false
            s.busy=now+min(.75,a.cast_time+.06)
            return true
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
    elseif cast_window(e,s,now,pack,d) then
        return
    elseif released and d<band-9 then
        local interval=max(.18,(s.next_hit or now+.5)-now-.12)
        local travel=min(p.step,(e.motion.max_speed or 65)*interval)
        back(e,s,f,enemies,now,min(band,d+travel),reach-4)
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
            local q=close_point(e,f,26)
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
    if d>52 and d<fence and gap(s.home,f.pos)<fence and not s.strike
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
    if near>=2 and cast_window(e,s,now,near,d) then return end
    local hp=e.health.hp/e.health.hp_max
    local allies=f.enemy and f.enemy.blockers
    local solo=type(allies)=="table" and #allies==1 and allies[1]==e.id
    if (style=="shield" and solo and hp>.5) or (style=="guard" and near>=2) then return end
    if (style=="cleave" or style=="burn") and near>=2 and hp>.55 then return end
    if style=="duel" and f.health.hp/f.health.hp_max<.25 then return end
    if style=="parry" and e.dodge and (e.dodge.active or e.dodge.counter_attack_pending) then return end
    if style=="risk" and hp<.40 and hp>.30 and nextEnemy>now+.25 then return end
    local span=max(54,(tonumber(f.melee.range) or 40)+8,d+p.step)
    if span>90 then return end
    if back(e,s,f,enemies,now,span,94) then
        local speed=max(25,tonumber(e.motion.max_speed) or 60)
        s.return_at=max(now+.26,nextSelf-(span-26)/speed)
    end
end
local function plan(e,p,game,R,enemies,now)
    local rally=e.nav_rally
    local s=states[e]
    if not s then s={} states[e]=s end
    if s.hold then return end
    local function reset()
        s.home=point(rally.center)
        s.last=point(rally.center)
        s.busy=0
        s.automatic,s.victim,s.lock,s.intercept,s.next_hit=nil,nil,nil,nil,nil
        s.stamps,s.reserved,s.regroup={},{},nil
        s.wait=now+(s.manual and .8 or 0)
        s.manual,s.dive,s.return_at,s.strike,s.healing=nil,nil,nil,nil,nil
    end
    if (game.comfort_orders and game.comfort_orders[e]) or
        (game.comfort_routes and game.comfort_routes[e]) then
        s.manual,s.home=true,nil
        return
    end
    if not s.home or gap(s.last,rally.center)>2 then reset() end
    observe(e.ranged and e.ranged.attacks,s,now,"shot")
    observe(e.melee and e.melee.attacks,s,now,"hit")
    observe(e.timed_attacks and e.timed_attacks.list,s,now,"skill")
    if s.strike and now-s.strike>.65 then s.strike=nil end
    if stunned(e) or e.health.ignore_damage or e.hero.disabled or
        now<s.busy or casting(e,now,s) then return end
    local walking=rally.new or (e.motion.arrived==false and not (e.soldier and e.soldier.target_id))
    if walking and not s.automatic then return end
    if not walking then s.automatic=nil end
    local f,d,near,pack=threats(e,enemies,not p.reach)
    local blocked=e.soldier and game.store.entities[e.soldier.target_id]
    if not p.reach and alive(blocked) and blocked.enemy and ground(blocked) then
        f,d=blocked,gap(e.pos,blocked.pos)
    end
    local hp=e.health.hp/e.health.hp_max
    local body=R.recovery[e]
    local burst=body and body.wound and now-body.wound<1.2 and body.burst/e.health.hp_max or 0
    local lethal,reach=lethal_at(e,e.pos,enemies)
    if lethal then f,d=lethal,reach end
    -- Re-evaluate only our own approach. Do not interrupt a manual route,
    -- another retreat in progress, or a skill whose windup is still active.
    local abort=s.dive and (not f or f~=s.victim or pack>1 or stunned(f)
        or now>=s.dive or hp<.56 or lethal or lethal_at(e,s.last,enemies))
    local critical=lethal or hp<=p.low or (burst>.11 and hp<min(.65,p.low+burst)) or (near>=3 and hp<p.low+.14)
    if walking then
        local approaching=f and gap(s.last,f.pos)<d
        if not abort and not (critical and approaching) then return end
        if not f or d>=100 then
            s.dive,s.victim,s.lock=nil,nil,now+3
            if not lethal_at(e,s.home,enemies) and risk(s.home,enemies,nil)<16 and move(e,s,s.home,now) then return end
            cancel_approach(e,s,now)
            return
        end
    elseif now<s.wait and not abort and (not critical or s.healing) then return end
    if critical then
        s.healing=true
        s.dive,s.return_at,s.strike=nil,nil,nil
    elseif s.healing and hp>=p.resume and (p.reach or not lethal_at(e,s.home,enemies)) then
        s.healing,s.regroup=nil,true
    end
    if s.healing then
        local safe=p.reach and max(118,p.reach*.86) or 113
        if f and d<safe then
            if not back(e,s,f,enemies,now,safe+18,260,true) and walking then
                cancel_approach(e,s,now)
            end
        elseif f and not p.reach and d<150 and gap(e.pos,s.home)>60 then
            -- Hold the recovery position until the higher re-entry threshold.
            s.wait=now+.16
        end
        return
    end
    if abort and f and d<100 then
        s.dive,s.victim,s.lock=nil,nil,now+3
        if not back(e,s,f,enemies,now,117,146) then cancel_approach(e,s,now) end
        return
    end
    if not f or d>max(240,p.reach or 0) then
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
    local now=store.tick_ts
    local gui=game.game_gui
    if store.paused or now<R.next_plan or gui.gui_hud_hidden or not store.entities then return end
    if gui.mode and (gui.mode==GUI_MODE_FINISHED or gui.mode==GUI_MODE_CINEMATIC_LOCK
        or gui.mode==GUI_MODE_TUTORIAL_LOCK or gui.mode==GUI_MODE_DISABLED) then return end
    R.next_plan=now+.085
    local enemies,heroes={},{}
    for _,e in pairs(store.entities) do
        if alive(e) then
            if type(e.enemy)=="table" and not e.health.ignore_damage and not (e.render and e.render.hidden) then
                enemies[#enemies+1]=e
            elseif e.hero and profiles[e.template_name] and e.nav_grid and e.nav_rally
                and e.nav_rally.center and e.motion then
                heroes[#heroes+1]=e
            end
        elseif e.hero then states[e]=nil end
    end
    for _,e in ipairs(heroes) do
        local ok,err=pcall(plan,e,profiles[e.template_name],game,R,enemies,now)
        if not ok then
            if not states[e].warned then R.log("footwork "..e.template_name.." "..tostring(err)) end
            states[e].warned=true
            R.tactic_error=err
            states[e].wait=now+1
        end
    end
end
return M
