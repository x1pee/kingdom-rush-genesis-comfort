"""Run native simulation dispatch and health accounting with stubbed rendering and mitigation."""
from pathlib import Path
import sys
root = Path(__file__).resolve().parents[1]
sys.path.insert(0,str(root/"heroes"))
from lua_runtime import run
game = Path(sys.argv[1])
p=root/"service.lua"
def test():
 print(run(game,r'''local function service()
'''+p.read_text("utf8")+r'''
end
local function log()end
local logger=setmetatable({level=1,PARANOID_LEVEL=0,error=print},{__index=function()return function()end end})
logger.new=function() return logger end logger.hp=logger logger.xp=logger
package.loaded["klua.log"]=logger
for name in ("klua.macros hump.signal klua.table klua.dump klove.animation_db achievements difficulty klove.image_db klove.shader_db entity_db path_db klove.font_db features grid_db game_settings sound_db upgrades modes wave_db utils script_utils level_utils klua.vector storage exoskeleton klove.sso constants"):gmatch("%S+") do package.loaded[name]={}end
love={graphics={}}
DAMAGE_PHYSICAL=1 DAMAGE_MAGICAL=2 DAMAGE_TRUE=4 DAMAGE_SPIKED_ARMOR=8
local systems=sys()

DAMAGE_INSTAKILL=16 DAMAGE_EAT=32 DAMAGE_ARMOR=64 DAMAGE_MAGICAL_ARMOR=128 DR_DAMAGE=1 DR_KILL=2
local signal=package.loaded['hump.signal']
signal.emit=function(k,a,b)log(k,a.id,b.source_id,b.damage_applied)end
for _,n in ipairs({'script_utils','utils'})do package.loaded[n].predict_damage=function(...)return 25 end end
package.loaded.game_settings.gold_enemy_factor_per_mode={}
function package.loaded.entity_db.filter_iter()return function()end end
local e={id=1,hero={},unit={},health={hp=150,hp_max=170}}
local f={id=2,enemy={},health={hp=110,hp_max=110,immune_to=0,last_damage_types=0,spiked_armor=0},regen={}}
local d={source_id=1,target_id=2,value=80,damage_type=1,damage_result=0,track_damage=false}
local st={entities={e,f},tick_ts=1,damage_queue={d}}
local h=systems.health

local sim=simulator()
sim:init(st,{health=systems.health},{"health"},1/30)
st.entities={e,f} st.tick_ts=1 st.paused=false st.damage_queue={d}
e.template_name="hero_gerald" e.unit.damage_factor=1 e.hero.level=1
local R={pack={trace={event=function()end},tactics={profiles={hero_gerald=true}}},battle=st,failed={},log=print}
package.loaded['klove.simulation']=sim
local M=service()
M.start(R,st)
M.tick(R,st)
assert(R.observer and #sim.systems_on_update==2)
M.start(R,st)
assert(#sim.systems_on_update==2,"observer duplicated")
for _,system in ipairs(sim.systems_on_update)do system:on_update(1/30,1,st)end
M.tick(R,st)
assert(R.roster[e].xp==25 and f.health.hp==85 and e.unit.damage_factor==.8)
return "Native health update, observer idempotence and applied damage credit OK"''',[("sys","all/systems.lua"),("simulator","lib/klove/simulation.lua")]))
test()
