-- Build one threat map for the team. No player rally, path or cooldown writes here.
local M={}
local min,max,abs=math.min,math.max,math.abs
local band=require("bit").band
local function gap(a,b)
    return math.sqrt((a.x-b.x)^2+((a.y-b.y)/.7)^2)
end
local function fit(e)
    return e and e.pos and e.health and not e.health.dead and e.health.hp>0 and not e.pending_removal
        and not (e.unit and e.unit.is_stunned) and not (e.render and e.render.hidden)
end
local function flag(bits,key)
    return type(bits)=="number" and type(key)=="number" and band(bits,key)~=0
end
local function blockable(f)
    local v=f.vis or {}
    return not (flag(v.flags,F_FLYING) or flag(v.flags,F_CLIFF) or flag(v.bans,F_BLOCK)
        or f.enemy.can_be_blocked==false or f.enemy.max_blockers==0)
end
local function shooter(f)
    if not fit(f) then return end
    for _,a in ipairs(f.ranged and f.ranged.attacks or {}) do
        if not a.disabled and tonumber(a.max_range) and a.max_range>0 then return a end
    end
end
local function lane(P,f)
    local n=f.nav_path
    if not (P and n and n.pi and n.ni and n.ni>0 and P.paths and P.paths[n.pi]) then return end
    local path=P.paths[n.pi][n.spi or 1]
    if not path or not path[n.ni] then return end
    local left=P:nodes_to_goal(n.pi,n.spi or 1,n.ni)
    if not left or left<0 then return end
    local last=P:get_end_node(n.pi) or #path
    local finish=P:get_visible_end_node(n.pi) or last
    if left<=last-n.ni+1 then left=max(0,left-max(0,last-finish)) end
    local stride=tonumber(P.average_node_dist) or 6
    local speed=max(12,tonumber(f.motion and f.motion.max_speed) or 34)
    local dist=left*stride
    local ahead=math.ceil(min(60,dist*.55,speed*1.25)/stride)
    local target=path[min(#path,n.ni+ahead)] or f.pos
    return {f=f,point=target,dist=dist,eta=dist/speed,urgent=dist<max(125,min(210,speed*3.3)),
        ground=blockable(f),pi=n.pi}
end
local function holding(e,f)
    if e.soldier and e.soldier.target_id==f.id then return true end
    for _,id in pairs(f.enemy.blockers or {}) do
        if id==e.id or id==e then return true end
    end
    return false
end
local function cover(job,soldiers,taken,now)
    for _,e in ipairs(soldiers) do
        local r=e.reinforcement
        local expires=r and r.ts and r.duration and r.ts+r.duration<now+.55
        if not taken[e] and not expires and (holding(e,job.f) or
            (not e.soldier.target_id and not (e.motion and e.motion.arrived==false)
            and e.health.hp/e.health.hp_max>.22 and gap(e.pos,job.point)<30 and job.dist>38)) then
            taken[e]=true
            return e
        end
    end
end
local function better(a,b)
    if a.eta==b.eta then return a.f.id<b.f.id end
    return a.eta<b.eta
end
function M.assign(R,game,heroes,enemies,states,now)
    local jobs,lanes,soldiers,shots,arrows,free,used={},{},{},{},{},{},{}
    local old=R.jobs or {}
    local released={}
    if not R.seenMissiles then R.seenMissiles=setmetatable({},{__mode="k"}) end
    local P=package.loaded.path_db
    local profile=R.pack.tactics.profile
    for _,e in pairs(game.store.entities) do
        if e.bullet and e.bullet.target_id and e.bullet.source_id then
            local t=game.store.entities[e.bullet.target_id]
            local f=game.store.entities[e.bullet.source_id]
            if t and t.hero and f and f.enemy then arrows[t]=f end
            if f and f.hero and not R.seenMissiles[e] then
                R.seenMissiles[e]=true
                released[f]=e
            end
        elseif e.soldier and not e.enemy and not e.hero and e.melee and fit(e) then
            soldiers[#soldiers+1]=e
        end
    end
    for _,e in ipairs(heroes) do
        local s=states[e]
        local manual=(s and s.untilManual and now<s.untilManual) or (game.comfort_orders and game.comfort_orders[e]) or (game.comfort_routes and game.comfort_routes[e])
            or ((e.nav_rally.new or e.motion.arrived==false) and not (s and s.automatic))
        if not manual and fit(e) and not e.hero.disabled and not e.health.ignore_damage then free[e]=true end
    end
    for _,f in ipairs(enemies) do
        local a=shooter(f)
        if a then shots[#shots+1]={f=f,a=a} end
        local ok,job=pcall(lane,P,f)
        if ok and job then lanes[#lanes+1]=job end
    end
    table.sort(lanes,better)
    table.sort(heroes,function(a,b)return a.id<b.id end)
    for _,j in ipairs(lanes) do
        if j.urgent and j.ground then
            j.cover=cover(j,soldiers,used,now)
            if not j.cover then
                local best,cost=nil,math.huge
                for _,e in ipairs(heroes) do
                    local s=states[e]
                    if free[e] and e.melee and not flag(e.vis and e.vis.flags,F_FLYING)
                        and not (s and s.failed==j.f and now<s.retry) then
                        local p=profile(e)
                        local eta=gap(e.pos,j.point)/max(25,tonumber(e.motion.max_speed) or 70)
                        local score=eta+max(0,eta-j.eta)*5+(p.reach and 1.4 or 0)
                            -e.health.hp/e.health.hp_max-(e.health.armor or 0)
                        if holding(e,j.f) then score=score-10 end
                        if old[e] and old[e].guard and old[e].f==j.f then score=score-.75 end
                        if score<cost then best,cost=e,score end
                    end
                end
                if best then
                    jobs[best]={guard=true,f=j.f,point=j.point,dist=j.dist,urgent=true}
                    j.defender=best
                    free[best]=nil
                end
            end
        end
    end
    local load={}
    for _,e in ipairs(heroes) do
        if free[e] then
            local p=profile(e)
            local best,cost=nil,math.huge
            for _,j in ipairs(lanes) do
                local s=states[e]
                if (p.reach or j.ground) and not (s and s.failed==j.f and now<s.retry) then
                    local score=gap(e.pos,j.point)+min(320,j.eta*11)+(load[j.pi] or 0)*210
                    if j.urgent then score=score-(j.cover and 160 or 460) end
                    if j.defender and not p.reach then score=score+210 end
                    if old[e] and old[e].f==j.f then score=score-55 end
                    if score<cost then best,cost=j,score end
                end
            end
            if best then
                load[best.pi]=(load[best.pi] or 0)+1
                jobs[e]=best
            end
        end
    end
    R.jobs,R.shooters,R.incoming,R.released=jobs,shots,arrows,released
end
function M.exposed(e,R,now)
    local chosen,dist,outer,score,count=nil,0,0,-1,0
    local body=R.recovery[e]
    for _,q in ipairs(R.shooters or {}) do
        local a,f=q.a,q.f
        local d=gap(e.pos,f.pos)
        local marked=R.incoming[e]==f or a.target_id==e.id or body and body.attacker==f and body.wound and now-body.wound<1.6
        if d>=(tonumber(a.min_range) or 0) and d<=a.max_range+3 then
            local soon=(tonumber(a.ts) or -100)+(tonumber(a.cooldown) or 0)-now
            local value=(marked and 4 or 0)+(soon<.45 and 1 or 0)+d/a.max_range
            count=count+1
            if value>score then chosen,dist,outer,score=f,d,a.max_range,value end
        end
    end
    return chosen,dist,outer,count,score>=4
end
return M
