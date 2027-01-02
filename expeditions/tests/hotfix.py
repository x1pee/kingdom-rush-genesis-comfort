"""Offline release checks. Pass the path to your own Windows installation."""
import argparse
from pathlib import Path
import sys

root = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(root / "heroes"))
from lua_runtime import run

args = argparse.ArgumentParser(description=__doc__)
args.add_argument("game", type=Path)
game = args.parse_args().game
build = (root / "build/GenesisComfort.lua").read_text("utf-8-sig")
for legacy in ("R.pack.ui", "R.pack.arsenal", "R.pack.heroes", "R.pack.company",
               "R.pack.spells", "R.pack.talents", "R.pack.legacy", "R.pack.workshop",
               "R.pack.career", "R.pack.banners", "R.pack.fieldworks", "R.pack.grimoire",
               "R.pack.roster", "draw_recovery", "В бою  +", "Капитан"):
    assert legacy not in build, legacy

setup = r"""
FPS, F_FRIEND, F_ENEMY, GAME_MODE_CAMPAIGN = 30, 1, 2, 1
local stats=balance()
package.loaded["strings.ru"]=russian()
package.loaded["strings.en"]=english()
local loc=locale()
package.loaded.i18n=loc
loc.load_locale("en")
loc.load_locale("ru")
local modes, moves, width, height, x, y = 0,0,3440,1440,0,0
local flags={borderless=true,fullscreen=false,vsync=1,display=1}
local exact,fail=false,false
local stage
local gui={update=function()end}
local game={game_gui=gui}
main={params={}}
love={graphics={getDimensions=function()return width,height end},
 filesystem={isFile=function(path)return exact and path=="ComfortExactSize.txt" end},
 window={
  getMode=function()return width,height,flags end,
  getDesktopDimensions=function()return 3440,1440 end,
  getPosition=function()return x,y,1 end,
  setPosition=function(a,b,display)assert(display==1) moves=moves+1 x,y=a,b end,
  setMode=function(w,h,f)
   assert(f.borderless and not f.fullscreen and f.vsync and h==1440)
   modes=modes+1
   if fail and w>3440 then return false end
   flags,width,height=f,w,h
   return true
  end}}
for _,k in ipairs({"features","storage_io_generic","utils","klua.vector","entity_db","wave_db"}) do
 package.loaded[k]={}
end
package.loaded["data.balance.balance"]=stats
package.loaded.game=game
package.loaded["hump.signal"]={register=function(k,fn) if k=="game-start" then stage=fn end end}
local function up(f,key)
 for i=1,100 do local k,v=debug.getupvalue(f,i) if k==key then return v end end
 error(key)
end
local mod=(function()
"""
checks = r"""
end)()
local R=mod.expedition
assert(R.version=="0.9.9" and not R.frontier and not R.mission)
local M=R.pack.recovery
mod:init()
mod:init()
assert(modes==1 and moves==1 and x==-1 and y==0 and width==3442 and height==1440)
local video=up(mod.init,"set_borderless_video")
video()
assert(modes==1 and moves==1)
local begin=up(stage,"start")
local function battle()
 game.store={tick_ts=0,entities={},level_idx=1,level_mode=1,level_difficulty=2}
 begin(game)
 assert(not next(R.failed))
 return game.store
end
local s=battle()
local function unit(id,hp)
 return {template_name=id,hero={},health={hp=10,hp_max=hp},regen={health=6}}
end
local function advance(n,fps)
 for i=1,n do
  s.tick_ts=s.tick_ts+1/fps
  gui:update()
  gui:update()
  assert(not next(R.failed),R.failed["recovery.tick"])
 end
end
local total=0
local low,high=100,0
for id,b in pairs(stats.heroes) do
 if id:match("^hero_") then
  total=total+1
  for _,lvl in ipairs({1,10}) do
   local e=unit(id,b.hp_max[lvl])
   e.hero.level=lvl
   s.entities={e}
   local r=assert(M.rate(e),id)
   low,high=math.min(low,r),math.max(high,r)
   if lvl==1 and id=="hero_bolin" then assert(r==.4) end
   if lvl==1 and id=="hero_zefira" then assert(r==.8) end
   assert(r>0 and (r*10)%1==0)
   for j=1,5 do
    e.regen.last_hit_ts=s.tick_ts+.01
    advance(30,30)
   end
   e.melee={target_id=12}
   for j=1,5 do
    e.regen.last_hit_ts=s.tick_ts+.001
    advance(200,200)
   end
   e.melee.target_id=nil
   e.motion={moving=true}
   for j=1,10 do
    e.regen.last_hit_ts=s.tick_ts+.001
    advance(60,60)
   end
   assert(e.health.hp==10+20*r and M.rate(e)==r and e.regen.health==0,id)
   local old=e.health.hp
   s.paused=true advance(90,30) s.paused=false
   assert(e.health.hp==old)
  end
 end
end
assert(total==15 and low==.4 and high==5.1)
s=battle()
local b=unit("hero_bolin",190)
local boss=unit("test_boss",10000)
boss.enemy={boss=true}
local summon={summon=true,health={hp=10,hp_max=100}}
local soldier={health={hp=20,hp_max=200},soldier={tower_id=5,target_id=2}}
local barracks={tower={type="knights",level=4}}
s.entities={b,boss,summon,soldier,barracks}
advance(10*30,30)
assert(b.health.hp==15 and M.rate(b)==.6,"sniper rest")
assert(boss.health.hp==65 and M.rate(boss)==5.5 and summon.health.hp==34)
assert(soldier.health.hp==98 and M.rate(soldier)==13)
b.health.hp=14
advance(1,30)
assert(M.rate(b)==.4 and b.health.hp==14)
advance(5*30,30) assert(M.rate(b)==.6)
b.regen.last_hit_ts=s.tick_ts
advance(1,30) assert(M.rate(b)==.4)
s=battle()
local ally={soldier={},health={hp=20,hp_max=100}}
local foe=unit("hero_gerald",1000)
foe.enemy={}
local hostile=unit("hero_gerald",100)
hostile.vis={flags=2}
local heal={aura={source_id=1},regen={health=10}}
local gone=unit("hero_gerald",100)
gone.pending_removal=true
local dead=unit("hero_gerald",100)
dead.health.dead=true
s.entities={b,ally,foe,hostile,heal,gone,dead}
b.health.hp=190
advance(180,30)
assert(M.rate(b)==.4 and b.health.hp==190 and ally.health.hp==28)
assert(foe.health.hp==16 and foe.regen.health==0 and hostile.health.hp==10)
assert(heal.regen.health==10 and dead.health.hp==10 and gone.health.hp==10)
b.health.hp=185
advance(74,30) assert(b.health.hp==185)
advance(1,30) assert(b.health.hp==186)
advance(30,30) b.health.dead=true advance(60,30)
b.health.dead=false advance(30,30) assert(b.health.hp==186)
s=battle()
s.entities={b}
advance(30,30) assert(b.health.hp==186)
advance(45,30) assert(b.health.hp==187)
advance(300,30) assert(b.health.hp==190)
assert(modes==1 and moves==1)
local calls={}
local font={getWidth=function()return 102 end,getHeight=function()return 40 end}
local g={setFont=function(f)assert(f==font)end,setColor=function()end,
 print=function(text,px,py,angle,k)
   if py<0 then assert(px>=198 and px+102*k<=386 and py>=-68 and py+k*40<=0)
   elseif px<175 then assert(px>=128 and px+102*k<=162 and py>=35.5 and py+k*40<=54.7)
   else assert(px>=273 and px+102*k<=383 and py>=6 and py+k*40<=51) end
   calls[#calls+1]=text
 end}
M.draw(g,font,b,true)
assert(#calls==5 and calls[5]=="+0,4")
M.draw(g,font,b,false)
assert(calls[10]=="+0.4")
M.draw(g,font,dead,true)
assert(#calls==10)
-- Exercise the drawing hook in the packaged script, including selection and hiding.
package.loaded["klove.font_db"]={f=function()return font end}
local draws=0
local bar={size={x=390,y=59},ci=function()end,_draw_children=function()draws=draws+1 end}
gui.window={ci=function(_,id)if id=="infobar_view" then return bar end end}
gui.locale_at_requirement="ru"
gui.selected_entity=b
love.graphics=setmetatable(g,{__index=function()return function()end end})
up(stage,"bind_hero_panel")(game)
bar:_draw_children()
assert(draws==1 and #calls==38 and calls[14]=="УРОН  0" and calls[18]=="DPS  0,0" and calls[23]=="+0,4" and gui.comfort_panel_hit)
gui.selected_entity=nil
bar:_draw_children()
assert(draws==2 and #calls==38)
gui.selected_entity=b
gui.gui_hud_hidden=true
bar:_draw_children()
assert(draws==3 and #calls==38)
gui.gui_hud_hidden=false
gui.selected_entity={id=311,tower={level=4},template_name="tower_archers_4"}
bar:_draw_children()
assert(not bar._readoutError and #calls==46 and calls[42]=="УРОН  0" and calls[46]=="DPS  0,0")
for _,role in ipairs({"enemy","soldier","summon","reinforcement"}) do
 local u={health={hp=19,hp_max=30,armor=.21,magic_armor=.37},melee={attacks={{cooldown=2}}}}
 u[role]={}
 gui.selected_entity=u
 s.entities={u} advance(1,30)
 local n=#calls
 bar:_draw_children()
 assert(not bar._readoutError and #calls==n+20,role)
 assert(calls[n+5]==(role=="enemy" and "+0,03" or "+0,4"),calls[n+5])
 assert(calls[n+10]=="21%" and calls[n+15]=="37%" and calls[n+20]=="0,50/с",role)
end
gui.selected_entity=nil
-- Validate actual label contents as recovery changes, including the longest
-- rate in both locales. A hit at the frame boundary must clear the rest bonus.
for _,fps in ipairs({30,60,144,200}) do
 s=battle()
 local h=unit("hero_rhodes",425)
 h.hero.level=10
 s.entities={h}
 advance(5*fps-1,fps)
 assert(M.rate(h)==5.1 and h.health.hp==35)
 advance(1,fps)
 assert(M.rate(h)==38.3)
 local text
 local metrics={getWidth=function(_,str)return #str*28 end,getHeight=function()return 40 end}
 local paint={setColor=function()end,setFont=function()end,
  print=function(str,x,y,angle,k)
   assert(x>=127 and x+metrics:getWidth(str)*k<=162 and y>=35.5 and y+k*40<=54.7)
   text=str
  end}
 M.draw(paint,metrics,h,true) assert(text=="+38,3")
 M.draw(paint,metrics,h,false) assert(text=="+38.3")
 advance(5*fps,fps)
 assert(h.health.hp==227)
 h.health.hp=h.health.hp-10
 h.regen.last_hit_ts=s.tick_ts+1/fps
 advance(1,fps)
 M.draw(paint,metrics,h,true) assert(text=="+5,1")
 advance(5*fps-1,fps) assert(M.rate(h)==5.1)
 advance(1,fps) assert(M.rate(h)==38.3)
end
s=battle()
exact=true video()
assert(width==3440 and x==0)
exact,fail=false,true video()
assert(width==3440 and x==0 and flags.borderless and flags.vsync)
return "OK - 15 heroes x 2 levels, combat/idle/movement, pause, fractional HP, cap, death, restart, allies, HUD and borderless startup"
"""
checks = checks.replace('local total=0', "do\n" + (root / "tests/cadence.lua").read_text("utf8") + "\nend\ndo\n" + (root / "tests/tactics.lua").read_text("utf8") + "\n" + (root / "tests/tempo.lua").read_text("utf8") + "\n" + (root / "tests/all_units.lua").read_text("utf8") + "\nend\ns=battle()\nlocal total=0")
print(run(game, setup + build + checks, [("balance", "kr6/data/balance/balance.lua"),("locale","all/i18n.lua"),("russian","_assets/kr6-desktop/strings/ru.lua"),("english","_assets/kr6-desktop/strings/en.lua"),("tower_menus","kr6/data/tower_menus_data.lua")]))

# Isolate the installed tower routines from the HUD test fixtures.
native_checks = ("FPS=30\nlocal tempo=(function()\n"+(root / "tempo.lua").read_text("utf8")
                 + "\nend)()\nlocal cadence=(function()\n" + (root / "cadence.lua").read_text("utf8")
                 + "\nend)()\n" + (root / "tests/native_timers.lua").read_text("utf8"))
print(run(game, native_checks, [("balance", "kr6/data/balance/balance.lua"), ("native", "kr6/scripts_game.lua")]))
