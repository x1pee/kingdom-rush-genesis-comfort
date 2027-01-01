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
    ("balance","kr6/data/balance/balance.lua"),
]
with zipfile.ZipFile(game / "main.kra") as z:
    levels = sorted(n for n in z.namelist() if n.startswith("kr6/data/levels/level") and n.endswith("_grid.lua"))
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
love={filesystem={load=function(n) return fs[n] end}}
function dump()return "" end
getdump=dump getfulldump=dump
package.loaded["klua.table"]=tablemod() or true
package.loaded["klua.macros"]=macros() or true
package.loaded["hump.vector-light"]=vlight()
package.loaded["klua.vector"]=vector()
package.loaded["grid_a_star"]=astar()
package.loaded["grid_db"]=grid()
local G=package.loaded.grid_db
local v=package.loaded["klua.vector"].v
"""
setup += "".join('fs["'+n+'"]='+k+'\n' for k,n in grids)
setup += "local AI=(function()\n"+(root/"tactics.lua").read_text("utf8")+"\nend)()\n"
setup += "local heal=(function()\n"+(root/"recovery.lua").read_text("utf8")+"\nend)()\n"
checks=r"""
local count,levels,valid=0,0,0
local data=balance()
local roster={}
for name in pairs(data.heroes) do
 if name:match("^hero_") then assert(AI.profiles[name],name) roster[#roster+1]=name end
end
table.sort(roster)
assert(#roster==15)
local groups,missing=0,0
for i=1,24 do
 local name=string.format("level%02d",i)
 G:load(name)
 local samples={}
 for yy=110,650,32 do
  for xx=100,950,36 do
   if G:cell_type(xx,yy)==1 then samples[#samples+1]=v(xx,yy) end
  end
 end
 assert(#samples>=8,name)
 for _,hero in ipairs(roster) do
  local found=0
  for j=1,8 do
    -- Fixed, distributed starts selected without consulting pathfinder results.
    local u=samples[1+math.floor((j-.5)*#samples/8)]
    local xx,yy=u.x,u.y
    local h={template_name=hero,hero={},id=1,nav_grid={valid_terrains=1,waypoints={}},
        pos=v(xx,yy),nav_rally={center=v(xx,yy),pos=v(xx,yy)},health={hp=28,hp_max=200},motion={arrived=true}}
    local f={id=2,pos=v(xx+(j%2==0 and 30 or -30),yy),enemy={},health={hp=50,hp_max=50}}
    local R={pack={recovery=heal},log=print}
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
assert(missing==0 and groups==360 and valid==2880)
assert(count==valid, "Emergency retreat regression on the fixed 24-map fixture")
local n,tiers=0,0
for name,family in pairs(data.enemies) do
 for id,obj in pairs(family.hp and {[name]=family} or family) do
  if type(obj)=="table" and obj.hp then
   n=n+1
   for tier=1,4 do
    local cap=type(obj.hp)=="table" and (obj.hp[tier] or obj.hp[2] or obj.hp[1]) or obj.hp
    local u={template_name=id,enemy={},health={hp=math.floor(cap*.5),hp_max=cap}}
    local r=heal.rate(u)
    assert(r>0 and r<=8 and (heal.boss(u) or r<=1.2))
    tiers=tiers+1
   end
  end
 end
end
assert(n==80 and tiers==320)
return string.format("%d campaign grids, %d legal retreats / %d candidate positions, %d enemy entries, %d tier checks",levels,count,valid,n,tiers)
"""
print(run(game,setup+checks,deps+grids))
