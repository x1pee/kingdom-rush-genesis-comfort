-- The ground mask alone includes build sites and grass. Restrict destinations
-- and connecting segments to the central road, using the level's path samples.
local M={}
local V=require("klua.vector")
local band=require("bit").band
local floor,sqrt=math.floor,math.sqrt
local index,source,map
local function flying(e)
    local f=e.vis and e.vis.flags
    return type(f)=="number" and type(F_FLYING)=="number" and band(f,F_FLYING)~=0
end
local function cell(x,y) return floor(x/32)+floor(y/32)*8192 end
local function roads()
    local P=package.loaded.path_db
    if not P or not P.paths or not P.paths[1] or not P.paths[1][1] then return end
    if source==P.paths and map==P.paths[1][1] then return index end
    source,map,index=P.paths,P.paths[1][1],{}
    for pi,line in pairs(source) do
        if type(line)=="table" and type(line[1])=="table" then
            for _,p in ipairs(line[1]) do
                local id=cell(p.x,p.y)
                local bucket=index[id] or {}
                index[id]=bucket
                bucket[#bucket+1]={x=p.x,y=p.y,pi=pi}
            end
        end
    end
    return index
end
local function road(x,y)
    local active=package.loaded.path_db.active_paths
    local k=cell(x,y)
    for i=-8192,8192,8192 do
        for j=k+i-1,k+i+1 do
            local bucket=index[j]
            if bucket then
                for _,p in ipairs(bucket) do
                    local dx,dy=p.x-x,(p.y-y)/.70
                    -- A phase can toggle routes in place without replacing P.paths.
                    -- The stage 8 central spawn line crosses the lawn before
                    -- it joins the roads. It isn't a rally lane for defenders.
                    if dx*dx+dy*dy<=28*28 and (not active or active[p.pi]~=false)
                        and not (M.stage==8 and p.pi==6 and p.x<415)
                        -- Jump entries and glider routes are not walkable lanes.
                        and not (M.stage==9 and p.pi>=3 and p.pi<=8) then return true end
                end
            end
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
-- Search the road itself when native A* offers a shortcut through grass.
local offsets={{8,0},{-8,0},{0,8},{0,-8},{8,8},{8,-8},{-8,8},{-8,-8}}
local function bend(G,mask,a,b)
    local queue,first,seen={a},1,{}
    local function key(p) return p.x+p.y*16384 end
    seen[key(a)]=true
    while first<=#queue and first<5200 do
        local p=queue[first]
        first=first+1
        if math.abs(p.x-b.x)<=13 and math.abs(p.y-b.y)<=13 and clear(G,mask,p,b) then
            local rev={b}
            while p and p~=a do rev[#rev+1]=p p=seen[key(p)] end
            local out,last={},a
            local k=#rev
            while k>0 do
                local j=k
                while j>1 and clear(G,mask,last,rev[j-1]) do j=j-1 end
                last=rev[j]
                out[#out+1]=V.v(last.x,last.y)
                k=j-1
            end
            return out
        end
        for _,d in ipairs(offsets) do
            local q={x=p.x+d[1],y=p.y+d[2]}
            local id=key(q)
            if not seen[id] and legal(G,mask,q.x,q.y) and clear(G,mask,p,q) then
                seen[id]=p queue[#queue+1]=q
            end
        end
    end
end
function M.route(e,a,b,allowBend)
    local G=require("grid_db")
    local mask=e.nav_grid.valid_terrains or TERRAIN_LAND
    if not M.active(e) then return G:find_waypoints(a,e.nav_rally.center,b,mask) end
    if not legal(G,mask,b.x,b.y) or not legal(G,mask,a.x,a.y) then return end
    if clear(G,mask,a,b) then return {V.v(b.x,b.y)} end
    if not allowBend or e.nav_grid.ignore_waypoints then return end
    local path=G:find_waypoints(a,e.nav_rally.center,b,mask)
    local last=a
    for _,q in ipairs(path or {}) do
        if not clear(G,mask,last,q) then return bend(G,mask,a,b) end
        last=q
    end
    if last==a or not clear(G,mask,last,b) then return bend(G,mask,a,b) end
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
