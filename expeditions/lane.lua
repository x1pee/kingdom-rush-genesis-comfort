-- The ground mask alone includes build sites and grass. Restrict destinations
-- and connecting segments to the central road, using the level's path samples.
local M={}
local V=require("klua.vector")
local band=require("bit").band
local floor,sqrt=math.floor,math.sqrt
local index,source,map,interior,stage
local function flying(e)
    local f=e.vis and e.vis.flags
    return type(f)=="number" and type(F_FLYING)=="number" and band(f,F_FLYING)~=0
end
local function roads()
    local P=package.loaded.path_db
    if not P or not P.paths or not P.paths[1] or not P.paths[1][1] then return end
    if source==P.paths and map==P.paths[1][1] and stage==M.stage then return index end
    source,map,index,interior,stage=P.paths,P.paths[1][1],{},{},M.stage
    -- Bin ellipses by every 8px tile touched. Fully covered tiles need
    -- one lookup; the irregular edges retain exact distance checks.
    for pi,line in pairs(source) do
        if type(line)=="table" and type(line[1])=="table" then
            local inner={}
            for _,p in ipairs(line[1]) do
                -- Exclude the central spawn and the non-walkable air routes.
                if not (stage==8 and pi==6 and p.x<415)
                    and not (stage==9 and pi>=3 and pi<=8) then
                    local sample={x=p.x,y=p.y,pi=pi}
                    for y=floor((p.y-19.6)/8),floor((p.y+19.6)/8) do
                        local v=math.abs(8*y+4-p.y)
                        local dy=(v+4)/.70
                        local by=math.max(v-4,0)/.70
                        for x=floor((p.x-28)/8),floor((p.x+28)/8) do
                            local id=x+y*8192
                            if not inner[id] then
                                local u=math.abs(8*x+4-p.x)
                                local near=math.max(u-4,0)
                                if near*near+by*by<=784 then
                                    local list=index[id] or {}
                                    index[id]=list
                                    if (u+4)^2+dy*dy<=784 then
                                        inner[id],interior[id]=true,pi
                                        list[#list+1]={pi=pi,full=true}
                                    else
                                        list[#list+1]=sample
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return index
end
local function road(x,y)
    local active=package.loaded.path_db.active_paths
    local id=floor(x/8)+floor(y/8)*8192
    local pi=interior[id]
    if pi and (not active or active[pi]~=false) then return true end
    local list=index[id]
    if not list then return false end
    for _,p in ipairs(list) do
        if not active or active[p.pi]~=false then
            if p.full then return true end
            local dx,dy=p.x-x,(p.y-y)/.70
            if dx*dx+dy*dy<=784 then return true end
        end
    end
    return false
end
local function legal(G,mask,x,y)
    local c=G:cell_type(x,y)
    return c and band(c,mask)~=0 and band(c,TERRAIN_NOWALK or 256)==0 and road(x,y)
end
function M.active(e)
    local G=package.loaded.grid_db
    return not flying(e) and G and G.cell_type and roads()
end
function M.valid(e,p)
    if not M.active(e) then return true end
    return legal(package.loaded.grid_db,e.nav_grid.valid_terrains or TERRAIN_LAND,p.x,p.y)
end
local function clear(G,mask,a,b)
    local dx,dy=b.x-a.x,b.y-a.y
    -- Long legs produced by waypoint smoothing can clip a narrow outside
    -- corner between two coarse samples. Keep short grid searches cheap.
    local length=sqrt(dx*dx+dy*dy)
    local n=math.ceil(length/(length>12 and .85 or 3))
    for i=1,n do
        if not legal(G,mask,a.x+dx*i/n,a.y+dy*i/n) then return false end
    end
    return true
end
function M.clear(e,a,b)
    return not M.active(e) or clear(package.loaded.grid_db,e.nav_grid.valid_terrains or TERRAIN_LAND,a,b)
end
-- One search tree per origin. Alternatives reuse the frontier. Long searches
-- resume in slices. Only the current AI decision can issue a movement order.
local offsets={{8,0,1},{-8,0,-1},{0,8,4096},{0,-8,-4096},
    {8,8,4097},{8,-8,-4095},{-8,8,4095},{-8,-8,-4097}}
local function finish(G,mask,a,b,node)
    local rev={b}
    while node.parent do rev[#rev+1]=node node=node.parent end
    local out,last={},a
    local k=#rev
    while k>0 do
        -- Grow and bisect a visible prefix instead of rescanning every
        -- increasingly long segment along a straight section.
        local j,stride=k,1
        while j>1 do
            local probe=math.max(1,j-stride)
            if clear(G,mask,last,rev[probe]) then
                j=probe stride=stride*2
            elseif stride==1 then break
            else stride=floor(stride/2) end
        end
        last=rev[j]
        out[#out+1]=V.v(last.x,last.y)
        k=j-1
    end
    return out
end
local function bend(G,mask,a,b,search)
    local queue,seen=search.queue,search.visited
    if not queue then
        local first={x=a.x,y=a.y,id=0}
        queue,seen={first},{[0]=first}
        search.queue,search.visited,search.first=queue,seen,1
    else
        local best
        local dx,dy=b.x-a.x,b.y-a.y
        for y=math.ceil((dy-13)/8),floor((dy+13)/8) do
            for key=4096*y+math.ceil((dx-13)/8),4096*y+floor((dx+13)/8) do
                local q=seen[key]
                if q and q.order and q.order<search.first and (not best or q.order<best.order)
                    and clear(G,mask,q,b) then best=q end
            end
        end
        if best then return finish(G,mask,a,b,best) end
    end
    local first=search.first
    while first<=#queue and first<5200 do
        if search.clock and first%32==1 and search.clock()>=search.deadline then
            search.first,search.pending=first,true
            return
        end
        local p=queue[first]
        if math.abs(p.x-b.x)<=13 and math.abs(p.y-b.y)<=13 and clear(G,mask,p,b) then
            search.first=first
            return finish(G,mask,a,b,p)
        end
        first=first+1
        for _,d in ipairs(offsets) do
            local id=p.id+d[3]
            if seen[id]==nil then
                local x,y=p.x+d[1],p.y+d[2]
                if not legal(G,mask,x,y) then
                    seen[id]=false
                else
                    local q={x=x,y=y,id=id,parent=p,order=#queue+1}
                    if clear(G,mask,p,q) then
                        seen[id]=q queue[q.order]=q
                    end
                end
            end
        end
    end
    search.first=first
end
-- No movement here. Advance the frontier between tactical evaluations,
-- even when the original enemy has already gone. Never retain a target.
function M.grow(e,s,clock,deadline)
    if not s.pending or not s.queue or not M.active(e) then return end
    s.clock,s.deadline,s.pending=clock,deadline,false
    bend(package.loaded.grid_db,s.mask,s.origin,{x=1e7,y=1e7},s)
    s.resumed=true
end
function M.route(e,a,b,allowBend,search)
    local G=require("grid_db")
    local mask=e.nav_grid.valid_terrains or TERRAIN_LAND
    -- Airborne units with a native direct-flight flag only need a legal
    -- destination. Their AI has already filtered terrain in path().
    if search and e.nav_grid.ignore_waypoints and flying(e) then return {V.v(b.x,b.y)} end
    if not M.active(e) then return G:find_waypoints(a,e.nav_rally.center,b,mask) end
    if not legal(G,mask,b.x,b.y) or not legal(G,mask,a.x,a.y) then return end
    if clear(G,mask,a,b) then return {V.v(b.x,b.y)} end
    if not allowBend or e.nav_grid.ignore_waypoints then return end
    if search then
        local way=bend(G,mask,a,b,search)
        if way and search.resumed then
            local prev=a
            for _,p in ipairs(way) do
                if not clear(G,mask,prev,p) then search.invalid=true return end
                prev=p
            end
        end
        return way
    end
    local path=G:find_waypoints(a,e.nav_rally.center,b,mask)
    local last=a
    for _,q in ipairs(path or {}) do
        if not clear(G,mask,last,q) then return bend(G,mask,a,b,{}) end
        last=q
    end
    if last==a or not clear(G,mask,last,b) then return bend(G,mask,a,b,{}) end
    return path
end
-- A melee slot or a knockback can deposit a soldier inside NOWALK. Walk the
-- short distance to the nearest strip. Never teleport or cross a second gap.
function M.exit(e,threats)
    local a=e.pos
    if M.valid(e,a) then return end
    local G=package.loaded.grid_db
    local mask=e.nav_grid.valid_terrains or TERRAIN_LAND
    local start=G:cell_type(a.x,a.y)
    local best,cost
    local function danger(x,y)
        local total=0
        for _,f in ipairs(threats or {}) do
            local dx,dy=x-f.pos.x,(y-f.pos.y)/.7
            total=total+math.max(0,65-sqrt(dx*dx+dy*dy))*2.4
        end
        return total
    end
    for d=4,(M.stage==9 and 224 or 176),4 do
        for i=0,23 do
            local angle=i*math.pi/12
            local dx,dy=math.cos(angle),.7*math.sin(angle)
            local x,y=a.x+d*dx,a.y+d*dy
            if legal(G,mask,x,y) then
                local ok=true
                local entered,walkable=false,false
                for j=2,d,2 do
                    local px,py=a.x+j*dx,a.y+j*dy
                    local c=G:cell_type(px,py)
                    if entered and not road(px,py) then ok=false break end
                    if c and band(c,mask)~=0 and band(c,TERRAIN_NOWALK or 256)==0 then
                        walkable=true
                        entered=entered or road(px,py)
                    elseif walkable or c~=start then ok=false break end
                end
                if ok then
                    local score=d+danger(x,y)
                    if not cost or score<cost then best,cost=V.v(x,y),score end
                end
            end
        end
        if best and cost<=d+4 then break end
    end
    return best
end
-- Rally slots can displace an allied squad even after a valid click.
-- Only change detached, walking-capable soldiers, never tower entities or cinematics.
function M.squads(R,st)
    if st.tick_ts<(R.nextSquad or 0) then return end
    R.nextSquad=st.tick_ts+.22
    for _,e in pairs(st.entities) do
        local r=e.nav_rally
        if not e.enemy and not e.hero and not e.tower and (e.reinforcement or e.soldier or e.summon)
            and e.nav_grid and r and r.pos and r.center and e.pos and e.health and not e.health.dead
            and not e.in_cinematic and not e.health.ignore_damage and not e.pending_removal
            and e.motion and not (e.unit and e.unit.is_stunned)
            and not (e.soldier and e.soldier.target_id) and M.active(e) then
            local dest,path
            if not M.valid(e,e.pos) and e.motion.arrived~=false and not r.new then
                dest=M.exit(e)
                if dest then path={dest} end
            elseif M.valid(e,e.pos) and not M.valid(e,r.pos) then
                dest=M.exit({pos=r.pos,nav_grid=e.nav_grid,vis=e.vis})
                if dest then path=M.route(e,e.pos,dest,true) end
                if not path then dest=V.v(e.pos.x,e.pos.y) path={} end
            elseif r.new and M.valid(e,e.pos) then
                local prev=e.pos
                for _,p in ipairs(e.nav_grid.waypoints or {}) do
                    if not M.clear(e,prev,p) then prev=nil break end
                    prev=p
                end
                if not prev or not M.clear(e,prev,r.pos) then
                    dest=r.pos path=M.route(e,e.pos,dest,true)
                    if not path then dest=V.v(e.pos.x,e.pos.y) path={} end
                end
            end
            if path then
                r.pos,r.center,r.new=V.v(dest.x,dest.y),V.v(dest.x,dest.y),true
                e.nav_grid.waypoints=path
            end
        end
    end
end
-- Native blocking walks straight to a separate slot, bypassing rally paths.
-- Keep the block and its orientation. Move only the allied endpoint.
local function slot(e,f,p,...)
    if not (p and p.x and e and not e.enemy and e.soldier and e.nav_grid and e.pos
        and not e.in_cinematic and f and f.enemy and f.pos and M.active(e)
        and M.valid(e,e.pos)) or M.clear(e,e.pos,p) then return p,... end
    local a,b=e.pos,f.pos
    local function fit(q)
        if M.valid(e,q) and M.clear(e,a,q) then return q end
    end
    for i=1,8 do
        local t=i/8
        local q=fit(V.v(p.x+(b.x-p.x)*t,p.y+(b.y-p.y)*t))
        if q then return q,... end
    end
    -- A bend can keep the enemy's position itself out of reach.
    -- Stop on our side of it, without reissuing a move every frame.
    for i=1,7 do
        local t=i/8
        local q=fit(V.v(b.x+(a.x-b.x)*t,b.y+(a.y-b.y)*t))
        if q then return q,... end
    end
    return V.v(a.x,a.y),...
end
function M.bind(gui,st)
    M.stage=st and st.level_idx
    roads()
    local U=package.loaded.utils
    if U and U.melee_slot_position and U.melee_slot_position~=M.slotHook then
        local original=U.melee_slot_position
        M.slotHook=function(e,f,...)
            return slot(e,f,original(e,f,...))
        end
        U.melee_slot_position=M.slotHook
    end
    if gui._lane93 then return end
    gui._lane93=true
    for _,k in ipairs({"q_can_set_hero_rally","q_can_set_re_rally"}) do
        local check=gui[k]
        if check then
            gui[k]=function(ctx,...)
                if not check(ctx,...) then return false end
                local e=gui.selected_entity
                if not e or not e.nav_grid or not M.active(e) then return true end
                local x,y=gui:s2g(ctx)
                if ctx.rally_point_snap then x,y=ctx.rally_point_snap.wx,ctx.rally_point_snap.wy end
                local b=V.v(x,y)
                ctx.cached_waypoints=M.route(e,e.pos,b,true)
                return ctx.cached_waypoints~=nil
            end
        end
    end
end
return M
