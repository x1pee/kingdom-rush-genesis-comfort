"""Exercise the actual game grid and A* on campaign maps without creating a game window."""
from pathlib import Path
import sys
import zipfile

root = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(root / "heroes"))
from lua_runtime import run

game = Path(sys.argv[1])
deps = [
    ("tablemod","lib/klua/table.lua"), ("macros","lib/klua/macros.lua"),
    ("vlight","lib/hump/vector-light.lua"), ("vector","lib/klua/vector.lua"),
    ("astar","all/grid_a_star.lua"), ("grid","all/grid_db.lua"),
    ("balance","kr6/data/balance/balance.lua"), ("paths","all/path_db.lua"),
]
with zipfile.ZipFile(game / "main.kra") as z:
    levels = sorted(n for n in z.namelist() if n.startswith("kr6/data/levels/level") and n.endswith(("_grid.lua","_paths.lua","_data.lua")))
assert len(levels) >= 24
grids = [("g"+str(i), n) for i,n in enumerate(levels)]
setup = r"""
local log=setmetatable({level=1,PARANOID_LEVEL=0,error=print},{__index=function() return function()end end})
package.loaded["klua.log"]=setmetatable({new=function()return log end},{__call=function()return log end})
package.loaded.constants={}
KR_PATH_GAME="kr6"
KR_PATH_ALL="all"
TERRAIN_CLIFF=8 TERRAIN_ICE=16 TERRAIN_FAERIE=32 TERRAIN_NONE=0 TERRAIN_LAND=1 TERRAIN_NOWALK=256
TERRAIN_WATER=2 TERRAIN_SHALLOW=4 TERRAIN_TYPES_MASK=255 TERRAIN_PROPS_MASK=0xff00
REF_H=768 REF_W=1024 FPS=30 IS_SEQUEL=true
local fs={}
love={filesystem={isFile=function(n)return fs[n]~=nil end,read=function(n)return fs[n] end,load=function(n) return fs[n] end}}
function dump()return "" end
getdump=dump getfulldump=dump
package.loaded["klua.table"]=tablemod() or true
package.loaded["klua.macros"]=macros() or true
package.loaded["hump.vector-light"]=vlight()
package.loaded["klua.vector"]=vector()
package.loaded["grid_a_star"]=astar()
package.loaded["grid_db"]=grid()
package.loaded.serpent={}
package.loaded.path_db=paths()
local P=package.loaded.path_db
local G=package.loaded.grid_db
local v=package.loaded["klua.vector"].v
"""
setup += "".join('fs["'+n+'"]='+k+'\n' for k,n in grids)
setup += "local AI=(function()\n"+(root/"tactics.lua").read_text("utf8")+"\nend)()\n"
setup += "local heal=(function()\n"+(root/"recovery.lua").read_text("utf8")+"\nend)()\n"
setup += "local director=(function()\n"+(root/"director.lua").read_text("utf8")+"\nend)()\n"
setup += "local lane=(function()\n"+(root/"lane.lua").read_text("utf8")+"\nend)()\n"
setup = setup.replace("local function relic_ready(", "M.test_redeploy=redeploy\nlocal function relic_ready(", 1)
checks=r"""
local function guardBench()
    G:load("level12")
    P:load("level12",{left=-170,right=1194,bottom=0,top=768})
    lane.bind({},{level_idx=12})
    local oldLane=AI.lane
    AI.lane=lane
    local oldRoute,oldFind=lane.route,G.find_waypoints
    local calls,scans,native,batch=0,0,0,nil
    G.find_waypoints=function(...) native=native+1 return oldFind(...) end
    lane.route=function(e,a,b,allow,search)
        calls=calls+1
        if search and not batch then batch=search end
        assert(search==batch,"one decision must reuse the search")
        return oldRoute(e,a,b,allow,search)
    end
    local function guard(x,y,bx,by,ax,ay,reachable)
        local pos=v(x,y)
        local h={id=1,hero={},template_name="hero_bolin",pos=pos,nav_grid={valid_terrains=1},
            nav_rally={center=pos,pos=pos},health={hp=285,hp_max=285},motion={arrived=true,max_speed=52}}
        local f={id=2,pos=v(bx,by),enemy={},health={hp=50,hp_max=50}}
        local j={f=f,point=v(ax,ay),guard=true}
        local s={R={pack={director=director},shooters={},steps={}},home=pos}
        calls,batch=0,nil
        local ok=AI.test_redeploy(h,s,AI.profiles.hero_bolin,j,{f},197.66)
        if reachable then
            assert(ok and h.nav_rally.new and calls==1,"reachable guard")
        else
            assert(not ok and s.reason=="no-route" and calls==22,"guard alternatives changed")
            if batch and batch.visited then scans=scans+1 end
        end
    end
    local start=os.clock()
    for i=1,3 do
        guard(506,72,690,4,691,4,false)
        guard(502,29,704,46,668,27,false)
        guard(474,176,668,27,684,12,false)
        guard(506,72,508,4,508,4,true)
    end
    G.find_waypoints,lane.route,AI.lane=oldFind,oldRoute,oldLane
    print("Blocked guards avg ms, native calls, shared searches", (os.clock()-start)*1000/9,native,scans)
    assert(native==0 and scans==9,"repeated searches for one guard decision")
end
guardBench()
local count,levels,valid=0,0,0
local data=balance()
local roster={}
for name in pairs(data.heroes) do
 if name:match("^hero_") then assert(AI.profiles[name],name) roster[#roster+1]=name end
end
table.sort(roster)
assert(#roster==15)
-- Match the reachable set of the earlier release on 2,160 campaign pairs.
-- Each origin compares a complete search and a progressively resumed one.
do
    local hits,moves,slices=0,0,0
    local probe={nav_grid={valid_terrains=1},nav_rally={}}
    for i=1,24 do
        local map=string.format("level%02d",i)
        G:load(map)
        P:load(map,{left=-170,right=1194,bottom=0,top=768})
        lane.bind({},{level_idx=i})
        local pts={}
        for _,sp in ipairs(P.paths) do
            for _,p in ipairs(sp[1]) do
                if p.x>0 and p.x<1024 and p.y>=0 and p.y<768 and lane.valid(probe,p) then pts[#pts+1]=p end
            end
        end
        for j=1,15 do
            local a=pts[1+math.floor((j-.5)*#pts/15)]
            probe.nav_rally.center=a
            probe.template_name=roster[j]
            local batch={}
            local n=0
            local function clock() n=n+1 return n end
            local sliced={origin=a,mask=1,clock=clock,deadline=2}
            for k=1,6 do
                local b=pts[1+math.floor((k-.47)*#pts/6)]
                local reference=lane.route(probe,a,b,true,batch)
                local route=lane.route(probe,a,b,true,sliced)
                local passes=0
                while not route and sliced.pending do
                    local first=sliced.first
                    lane.grow(probe,sliced,clock,n+17)
                    assert(sliced.first>first and sliced.first-first<=512)
                    passes=passes+1
                    assert(passes<18)
                    slices=slices+1
                    route=lane.route(probe,a,b,true,sliced)
                end
                assert((route~=nil)==(reference~=nil),"lost route on "..map)
                if route then
                    local prev=a
                    for _,p in ipairs(route) do assert(lane.clear(probe,prev,p)) prev=p end
                    assert(prev.x==b.x and prev.y==b.y)
                    hits=hits+1
                end
                moves=moves+1
            end
        end
    end
    print("Sliced search pairs, reachable, resumes",moves,hits,slices)
    assert(moves==2160 and hits>=1861 and slices>0)
end
local groups,missing=0,0
local gates,steps=0,0
for i=1,24 do
 local name=string.format("level%02d",i)
 G:load(name)
 P:load(name,{left=-170,right=1194,bottom=0,top=768})
 local samples={}
 for yy=110,650,32 do
  for xx=100,950,36 do
   if G:cell_type(xx,yy)==1 then samples[#samples+1]=v(xx,yy) end
  end
 end
 assert(#samples>=8,name)
 -- Choose the furthest reachable-interior portion near the visible end of each main path.
 local tested=false
 for pi,paths in ipairs(P.paths) do
    local last=P:get_visible_end_node(pi)
    for n=last-3,math.max(1,last-19),-1 do
        local pos=paths[1][n]
        if pos and G:cell_type(pos.x,pos.y)==1 and P:nodes_to_goal(pi,1,n)<30 then
            local start
            for _,u in ipairs(samples) do
                local d=(u.x-pos.x)^2+((u.y-pos.y)/.7)^2
                if d>100^2 and d<170^2 then start=u break end
            end
            if start then
                local h={template_name="hero_gerald",hero={},melee={},id=1,nav_grid={valid_terrains=1,waypoints={}},
                    pos=start,nav_rally={center=start,pos=start},health={hp=20,hp_max=200},motion={arrived=true}}
                local f={id=2,pos=pos,nav_path={pi=pi,spi=1,ni=n},enemy={},health={hp=40,hp_max=40}}
                local R={pack={recovery=heal,director=director,tactics=AI},log=print}
                local game={game_gui={},store={entities={h,f},tick_ts=1}}
                heal.start(R) AI.start(R) AI.tick(R,game)
                assert(not R.tactic_error,R.tactic_error)
                if R.jobs[h] and R.jobs[h].guard then
                    gates=gates+1
                    if h.nav_rally.new then
                        assert(#h.nav_grid.waypoints>0 and G:cell_type(h.nav_rally.pos.x,h.nav_rally.pos.y)==1)
                        steps=steps+1
                    end
                    tested=true break
                end
            end
        end
    end
    if tested then break end
 end
 for _,hero in ipairs(roster) do
  local found=0
  for j=1,8 do
    -- Fixed, distributed starts selected without consulting pathfinder results.
    local u=samples[1+math.floor((j-.5)*#samples/8)]
    local xx,yy=u.x,u.y
    local h={template_name=hero,hero={},id=1,nav_grid={valid_terrains=1,waypoints={}},
        pos=v(xx,yy),nav_rally={center=v(xx,yy),pos=v(xx,yy)},health={hp=28,hp_max=200},motion={arrived=true}}
    local f={id=2,pos=v(xx+(j%2==0 and 30 or -30),yy),enemy={},health={hp=50,hp_max=50}}
    local R={pack={recovery=heal,director=director,tactics=AI},log=print}
    local game={game_gui={},store={entities={h,f},tick_ts=1}}
    heal.start(R) AI.start(R)
    AI.tick(R,game)
    assert(not R.tactic_error,R.tactic_error)
    valid=valid+1
    if h.nav_rally.new then
     local q=h.nav_rally.pos
     assert(G:cell_type(q.x,q.y)==1 and #h.nav_grid.waypoints>0)
     local d=(q.x-f.pos.x)^2+((q.y-f.pos.y)/.7)^2
     assert(d>30^2 and (q.x-xx)^2+((q.y-yy)/.7)^2<=215^2+.01)
     found=found+1 count=count+1
    else
     assert(h.nav_rally.pos.x==xx and h.nav_rally.pos.y==yy and #h.nav_grid.waypoints==0)
    end
  end
  if found==0 then missing=missing+1 print("no route",hero,i) end
  groups=groups+1
 end
 levels=levels+1
end
assert(steps==24 and gates==24,"exit guard regression")
print("Exit intercept routes",steps,gates)
assert(missing==0 and groups==360 and valid==2880)
assert(count==valid, "Emergency retreat regression on the fixed 24-map fixture")
-- Validate legal retreat decisions starting ON a road, including every leg.
local checked,moved,stayed,offroad,contacts=0,0,0,0,0
for i=1,24 do
 local map=string.format("level%02d",i)
 G:load(map)
 P:load(map,{left=-170,right=1194,bottom=0,top=768})
 local samples={}
 local probe={nav_grid={valid_terrains=1}}
 lane.bind({},{level_idx=i})
 if i==9 then
    local h={template_name="hero_bolin",hero={},soldier={},nav_grid={valid_terrains=1},pos=v(239,495)}
    local home=P.paths[1][1][128]
    assert(lane.valid(h,home),"valid ground road rejected")
    for _,q in ipairs({v(195,494),v(229,491),v(239,495)}) do
        assert(not lane.valid(h,q) and not lane.route(h,home,q,true),"glider lane is not a ground lane")
    end
    local dest=lane.exit(h)
    assert(dest and lane.valid(h,dest),"stranded archer")
 end
 if i==8 then
    -- The horizontal line through the grass is a later wave route.
    local path=P.paths[6][1]
    local grass=path[67]
    local home=P.paths[1][1][55]
    assert(G:cell_type(grass.x,grass.y)==1 and lane.valid(probe,home))
    P:deactivate_path(6)
    assert(not lane.valid(probe,grass),"inactive line cuts through the island")
    assert(not lane.valid(probe,v(72,351)) and not lane.valid(probe,v(93,355)))
    assert(not lane.route(probe,home,grass,true))
    local trapped={nav_grid={valid_terrains=1},pos=grass}
    local rescue=lane.exit(trapped)
    assert(rescue and lane.valid(probe,rescue),"stranded in center")
    local U={melee_slot_position=function(a,b) return b.slot,17,true end}
    local old=package.loaded.utils
    package.loaded.utils=U
    local h={template_name="hero_connor",hero={},soldier={},id=1,nav_grid={valid_terrains=1},
        pos=v(-47,409),nav_rally={center=home,pos=home},health={hp=190,hp_max=230},motion={arrived=true}}
    local foe={id=2,pos=v(-50,432),slot=v(-34,393),enemy={},health={hp=100,hp_max=100}}
    local g={selected_entity=h,q_can_set_hero_rally=function()return true end,s2g=function(_,p)return p.x,p.y end}
    lane.bind(g,{level_idx=8})
    assert(not g.q_can_set_hero_rally(grass) and lane.valid(h,h.pos) and not lane.valid(h,foe.slot))
    local slot,n,heading=U.melee_slot_position(h,foe)
    assert(lane.valid(h,slot) and lane.clear(h,h.pos,slot) and n==17 and heading,"off-road melee slot")
    local fpos=foe.slot
    assert(U.melee_slot_position(foe,h)==h.slot and foe.slot==fpos)
    h.hero=nil
    assert(lane.valid(h,U.melee_slot_position(h,foe)),"soldier melee slot")
    package.loaded.utils=old
    local other=P.paths[7][1][130]
    assert(lane.valid(probe,other))
    P:deactivate_path(7)
    assert(not lane.valid(probe,other),"stale phase routes")
    P:activate_path(7)
    assert(lane.valid(probe,other),"reopened road still blocked")
    P:activate_path(6)
    assert(not lane.valid(probe,grass),"center is still grass")
    lane.bind({},{level_idx=9})
 end
 if i==7 then
    local h={template_name="hero_zefira",hero={},soldier={target_id=2},id=1,nav_grid={valid_terrains=1,waypoints={}},
        pos=v(251,590),nav_rally={center=v(238,554),pos=v(238,554)},health={hp=71,hp_max=241},motion={arrived=true}}
    local f={id=2,pos=v(210,590),enemy={},health={hp=300,hp_max=300}}
    assert(not lane.valid(h,h.pos) and not lane.valid(h,h.nav_rally.pos))
    local R={pack={lane=lane,recovery=heal,director=director,tactics=AI},log=print}
    local game={game_gui={},store={entities={h,f},tick_ts=541.04}}
    heal.start(R) AI.start(R) AI.tick(R,game)
    assert(not R.tactic_error and h.nav_rally.new and lane.valid(h,h.nav_rally.pos),"Zefira stuck in NOWALK")
    local target=h.nav_rally.pos
    assert((target.x-210)^2+((target.y-590)/.7)^2>41^2,"moving closer to attacker")
    local bad=v(497,76)
    local ok=v(193,551)
    assert(not lane.valid(h,bad) and lane.valid(h,ok))
    local ally={soldier={},health={hp=90},pos=ok,nav_grid={valid_terrains=1},motion={arrived=true},
        nav_rally={center=ok,pos=bad,new=true}}
    local g={selected_entity=ally,q_can_set_re_rally=function()return true end,
        q_can_set_hero_rally=function()return true end,s2g=function(_,p)return p.x,p.y end}
    lane.bind(g)
    assert(not g.q_can_set_re_rally(bad) and not g.q_can_set_hero_rally(bad))
    local point=v(193,557)
    assert(g.q_can_set_re_rally(point) and point.cached_waypoints)
    lane.squads({},{entities={ally},tick_ts=1})
    assert(lane.valid(ally,ally.nav_rally.pos),"off-road rally for soldier")
 end
 for _,sp in ipairs(P.paths) do
    for _,p in ipairs(sp[1]) do
        if p.x>70 and p.x<970 and p.y>=80 and p.y<700 and lane.valid(probe,p) then samples[#samples+1]=p end
    end
 end
 assert(#samples>=8,map)
 -- Spawn a moving front and a healthy melee hero on the same road. Follow
 -- the controller's actual waypoint list; require contact plus a full windup.
 local chosen
 for pi,paths in ipairs(P.paths) do
    local mid=paths[1]
    if mid and not chosen then
        for n=1,#mid-35 do
            local good=true
            for k=n,n+35 do
                local p=mid[k]
                if not p or not lane.valid(probe,p) or p.x<70 or p.x>970 or p.y<80 or p.y>700
                  or k>n and not lane.clear(probe,mid[k-1],p) then good=false break end
            end
            if good then
                local d=math.sqrt((mid[n].x-mid[n+35].x)^2+((mid[n].y-mid[n+35].y)/.7)^2)
                if d>=135 then chosen={pi,n,mid} break end
            end
        end
    end
 end
 assert(chosen,"missing engagement road "..map)
 local pi,n,mid=unpack(chosen)
 for _,hero in ipairs(roster) do
    if not AI.profiles[hero].reach then
        local speed=({hero_gerald=75,hero_rhodes=64,hero_connor=84,hero_malik=75,hero_oni=88,hero_ignus=85,hero_princess=76})[hero]
        for _,pace in ipairs({data.heroes[hero].speed,speed,speed*(hero=="hero_malik" and 1.02 or 1.05)}) do
        local first=mid[n+35]
        local hit={basic_attack=true,cooldown=1.5,ts=-10,hit_time=.25}
        local h={template_name=hero,hero={},id=1,nav_grid={valid_terrains=1,waypoints={}},
            pos=v(first.x,first.y),nav_rally={center=first,pos=first},soldier={},unit={},melee={range=44,attacks={hit}},
            health={hp=250,hp_max=250},motion={arrived=true,max_speed=pace}}
        local f={id=2,pos=mid[n],enemy={},health={hp=100,hp_max=100},motion={max_speed=30},
            nav_path={pi=pi,spi=1,ni=n}}
        local R={pack={lane=lane,recovery=heal,director=director,tactics=AI},log=print}
        local game={game_gui={},store={entities={h,f},tick_ts=1}}
        heal.start(R) AI.start(R)
        local release,landed,walked
        for tick=1,70 do
            local now=tick*.1
            if not release then
                local ni=n+math.min(35,math.floor(30*now/P.average_node_dist))
                f.pos,f.nav_path.ni=mid[ni],ni
            end
            game.store.tick_ts=now
            AI.tick(R,game)
            assert(not R.tactic_error,R.tactic_error)
            if h.nav_rally.new then
                h.nav_rally.new=false
                h.motion.arrived=false
                assert(not release,"cancelled first hit "..hero)
            end
            local way=h.nav_grid.waypoints
            local goal=way[1]
            if goal then
                local x,y=goal.x-h.pos.x,goal.y-h.pos.y
                local t=math.min(1,h.motion.max_speed*.1/math.max(.01,math.sqrt(x*x+(y/.7)^2)))
                local nextPos=v(h.pos.x+x*t,h.pos.y+y*t)
                assert(lane.clear(h,h.pos,nextPos) and lane.valid(h,nextPos),map.." crossed grass")
                h.pos=nextPos
                if t>=1 then table.remove(way,1) end
                walked=true
            end
            h.motion.arrived=#way==0
            local gap=math.sqrt((h.pos.x-f.pos.x)^2+((h.pos.y-f.pos.y)/.7)^2)
            if h.motion.arrived and gap<=44 then
                if not release then
                    hit.ts,h.soldier.target_id,release=now,2,now+.25
                elseif now>=release then landed=true break end
            end
        end
        assert(walked and landed,hero.." no contact "..map)
        contacts=contacts+1
        end
    end
 end
 local bad=false
 for x=100,920,20 do
    local q=v(x,350)
    if G:cell_type(q.x,q.y)==1 and not lane.valid(probe,q) then
        assert(not lane.route(probe,samples[1],q,true))
        bad=true break
    end
 end
 if bad then offroad=offroad+1 end
 for _,hero in ipairs(roster) do
    local ok=0
    for j=1,8 do
        local u=samples[1+math.floor((j-.5)*#samples/8)]
        local h={template_name=hero,hero={},id=1,nav_grid={valid_terrains=1,waypoints={}},
            pos=u,nav_rally={center=u,pos=u},health={hp=28,hp_max=200},motion={arrived=true}}
        local f={id=2,pos=v(u.x+(j%2==0 and 30 or -30),u.y),enemy={},health={hp=50,hp_max=50}}
        local R={pack={lane=lane,recovery=heal,director=director,tactics=AI},log=print}
        local game={game_gui={},store={entities={h,f},tick_ts=1}}
        heal.start(R) AI.start(R) AI.tick(R,game)
        assert(not R.tactic_error,R.tactic_error)
        checked=checked+1
        if h.nav_rally.new then
            local prev=u
            for _,p in ipairs(h.nav_grid.waypoints) do
                assert(lane.valid(h,p) and lane.clear(h,prev,p),map)
                prev=p
            end
            assert(lane.valid(h,h.nav_rally.pos) and lane.clear(h,prev,h.nav_rally.pos))
            ok=ok+1 moved=moved+1
        else
            stayed=stayed+1
            assert(#h.nav_grid.waypoints==0)
        end
    end
    assert(ok>=4,"no safe road dodges "..hero.." "..map.." "..ok)
 end
end
assert(contacts==504) print("Moving road contacts and completed attack windows",contacts)
assert(checked==2880 and offroad>=20 and moved>=2600)
print("Road-only checks, moved, held, grass rejected on maps",checked,moved,stayed,offroad)
local n,tiers=0,0
for name,family in pairs(data.enemies) do
 for id,obj in pairs(family.hp and {[name]=family} or family) do
  if type(obj)=="table" and obj.hp then
   n=n+1
   for tier=1,4 do
    local cap=type(obj.hp)=="table" and (obj.hp[tier] or obj.hp[2] or obj.hp[1]) or obj.hp
    local u={template_name=id,enemy={},health={hp=math.floor(cap*.5),hp_max=cap}}
    local r=heal.rate(u)
    local special=heal.trait(u)
    if special then
        local expected=({troll_crusher=26.4,troll_champion=10,troll_warrior=7.5,
            troll_pathfinder=6.9,troll_chieftain=19.2,troll_glider=.6,swamp_thing=13.4})[id]
        assert(r==special and r==expected,id)
    else assert(r>0 and r<=8,id) end
    u.template_name="enemy_"..id
    u.health.hp_max=cap*3
    assert(heal.rate(u)==r,"unexpected HP scaling "..id)
    if id=="troll_crusher" then assert(r==26.4) end
    if id=="frost_icecaller" then assert(r==1) end
    tiers=tiers+1
   end
  end
 end
end
assert(n==80 and tiers==320)
return string.format("%d campaign grids, %d legal retreats / %d candidate positions, %d enemy entries, %d tier checks",levels,count,valid,n,tiers)
"""
print(run(game,setup+checks,deps+grids))
