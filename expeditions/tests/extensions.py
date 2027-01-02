"""Exercise native simulation, spell templates and purchases without a game window."""
from pathlib import Path
import sys
root=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(root/"heroes"))
from lua_runtime import run
game=Path(sys.argv[1])
def module(key):
    return "local "+key+"=(function()\n"+(root/(key+".lua")).read_text("utf8")+"\nend)()\n"

print(run(game,"FPS=30\n"+module("fourth")+module("recovery")+"local stock=balance()\n"+(root/"tests/fourth.lua").read_text("utf8"),
    [("balance","kr6/data/balance/balance.lua")]))
print(run(game,module("meter")+r"""
local noop
noop=setmetatable({},{__index=function()return noop end,__call=function()return noop end})
noop.clamp=function(a,b,c)return math.max(a,math.min(b,c))end
require=function()return noop end
local sim=native_sim()
local game={simulation=sim,game_gui={mode=3}}
local R={game=game,meter={},failed={},pack={trace={event=function()end}}}
local gui=game.game_gui
gui.window={_damagePixels=true}
love={graphics={getDimensions=function()return 3440,1440 end}}
for _,fps in ipairs({30,60,160,200}) do
 for speed=1,2 do
    local st={tick_length=1/30,tick_ts=0,tick=0,entities={},paused=false,ts=0,to=0,pending_removals={},pending_inserts={}}
    sim.store=st sim.systems_on_update={}
    R.battle,game.store=st,st
    meter.start(R) meter.clock(R,game) meter.clock(R,game)
    assert(not R.meter.fast)
    if speed==2 then
        R.meter.hidden=true
        assert(meter.click(R,gui,3025,164,1) and R.meter.fast)
    end
    for i=1,3*fps do sim:update(1/fps) end
    assert(math.abs(st.tick-90*speed)<=1,"wrong simulation speed")
    local t=st.tick
    st.paused=true
    for i=1,fps do sim:update(1/fps) end
    assert(st.tick==t and not meter.click(R,gui,3025,164,1))
    st.paused=false
    if speed==2 then assert(meter.click(R,gui,3025,164,1) and not R.meter.fast) end
    for i=1,fps do sim:update(1/fps) end
    assert(math.abs(st.tick-t-30)<=1)
 end
end
return "Native clock 30/60/160/200 FPS, normal, fast, pause, hidden board, restart OK"
""",[("native_sim","lib/klove/simulation.lua")]))

print(run(game,module("loadout")+r"""
local fake
fake=setmetatable({},{__index=function(_,k)return fake end,__call=function(_,x,y) return {x=x,y=y} end})
require=function(k) return fake end
IS_KR6=true IS_MOBILE=false IS_TRILOGY=false REF_W=1024 REF_H=768

v=fake ctx=setmetatable({is_mobile=false,OVT=function(x)return x end,safe_frame=setmetatable({},{__index=function()return 0 end}),sw=1024,sh=768,scale=1,bs=setmetatable({},{__index=function()return {x=100,y=100,pos={x=10,y=10},size={x=100,y=100}} end})},{__index=function(_,k) return 1 end})
setmetatable(_G,{__index=function(t,k)return fake end})

GAME_MODE_CAMPAIGN=1
local function find(node,id)
 if node.id==id then return node end
 for _,c in ipairs(node.children or {})do local hit=find(c,id) if hit then return hit end end
end
local settings={number_of_powers=3}
local db={get_table=function(self,name) return ({group_selected_towers_desktop=desktop,game_gui=gui})[name]() end}
package.loaded.game_settings,package.loaded["klove.kui_db"]=settings,db
local st={level_mode=1,selected_powers={"a","b","c","d"}}
loadout.install({game={store=st}})
local room=db:get_table("group_selected_towers_desktop")
local a,b=find(room,"button_selected_power_03"),find(room,"button_selected_power_04")
assert(settings.number_of_powers==4 and a.pos.x+90<b.pos.x and a.pos.y==b.pos.y)
local bar=db:get_table("game_gui")
local q=find(bar,"power_button_4")
assert(q and q.power_id==4 and q.pos.x>find(bar,"power_button_3").pos.x)
st.level_mode=2
assert(not find(db:get_table("game_gui"),"power_button_4"))
st.level_mode=1 st.selected_powers[4]=nil
assert(not find(db:get_table("game_gui"),"power_button_4"))
return "Native loadout and campaign button templates OK"
""",[("desktop","kr6/data/kui_templates/group_selected_towers_desktop.lua"),("gui","kr6/data/kui_templates/game_gui.lua")]))

print(run(game,"FPS=30\n"+"".join(module(k) for k in ("fourth","wheel","loadout","discount","crests"))+r"""
local fake
local function new()
 local t={}
 return setmetatable(t,{__call=function(f,...) return new() end,__index=function(t,k) if k=="x" or k=="y" then return 50 elseif k=="_comfortIcon" then return nil elseif k=="new" then return function()return new()end end return new() end})
end
fake=new()
local oldrequire=require
local game={}
local gui={}
local defs={game=game,["klove.kui"]=fake,bit=oldrequire("bit")}
require=function(k) if not defs[k] then defs[k]=new() end return defs[k] end
love={graphics=fake}
IS_KR6=true IS_KR5=false IS_SEQUEL=true FPS=30
GUI_MODE_POWER_1="POWER_1" GUI_MODE_POWER_2="POWER_2" GUI_MODE_POWER_3="POWER_3"
setmetatable(_G,{__index=function(t,k) if k:match("^[A-Z]") then return new() end end})
OVT=function(x)return x end TEXTURE_SIZE_ALIAS={full=1} KE_CONST=fake GUI_MODE_IDLE="IDLE" GUI_MODE_POINTER="POINTER" GUI_MODE_RALLY_RE="RALLY_RE" REF_W=1024 REF_H=768

local g=native()
_G.game=game
g.game=game game.game_gui=g
IS_TRILOGY=false IS_MOBILE=false IS_KR3=false GAME_MODE_CAMPAIGN=1
local st={level_mode=1,tick_ts=1,selected_powers={"reinforcements","rain_of_fire","knight_patrol","royal_edict"},entities={},player_gold=999999}
game.store=st
local R={pack={fourth=fourth,crests=crests,wheel=wheel,loadout=loadout,discount=discount,trace={event=function()end}},
    battle=st,game=game,failed={},log=print}
local cast
game.simulation={insert_entity=function(self,e)cast=e.power_id end}
local function button(i)
    return {power_id=i,power_name=st.selected_powers[i],set_image=function()end,ci=function()return {}end,
        select=function()end,deselect=function()end,fire=function(self) self.mode="cooldown" end,
        set_mode=function(self,x)self.mode=x end,is_disabled=PowerButton.is_disabled,
        toggle_selection=PowerButton.toggle_selection,set_power=PowerButton.set_power,mode="ready",selected_gui_mode="POWER_"..i}
end
g.power_button_3,g.power_button_4=button(3),button(4)
g.window={ci=function(self,k)return g[k]end}
g.c_deselect=function() if g.mode=="POWER_3" then g.c_deselect_power({},3) end end
g.set_mode=function(self,k)self.mode=k end
g.get_pos_from_ctx=function()return 22,44,55 end
g.show_feedback=function()end
defs.entity_db.create_entity=function(self,key)
    assert(key=="user_power_3")
    return {template_name=key,pos={},user_power={},user_selection={can_select_point_fn=function()return true end},power_cooldown_fn=function()return 21 end}
end
defs.entity_db.get_template=function(self,key)assert(key=="user_power_3") return {} end
_=function(k)return k end
loadout.start(R,game)
local fourthButton=g.power_button_4
assert(fourthButton.power_name=="royal_edict")
PowerButton.on_click(fourthButton,1)
assert(g.mode=="POWER_3" and g.window:ci("power_button_3")==fourthButton)
g.c_deselect()
assert(g.window:ci("power_button_3")==g.power_button_3 and not cast)
PowerButton.on_click(fourthButton,1)
local target={power_id=3,x=1,y=5}
assert(g.q_can_fire_power(target,3))
g.c_fire_power(target,3)
assert(cast=="royal_edict" and fourthButton.mode=="cooldown" and g.power_button_3.mode=="ready")
PowerButton.on_click(g.power_button_3,1)
g.c_fire_power(target,3)
assert(cast=="knight_patrol" and g.power_button_3.mode=="cooldown")
print("Native select/cancel/aim/fire of third and fourth spell OK")
local view=menus()
defs["klua.vector"].v=function(x,y)return {x=x,y=y}end
v=defs["klua.vector"].v
r=function()return {}end
local locations=hud()
package.loaded["data.game_gui_data"],package.loaded["data.tower_menus_data"]=locations,view
local ru,en={},{}
package.loaded.i18n={msgs={ru=ru,en=en}}
g.tower_menu_tooltip=fake
defs.upgrades.get_upgrade=function()return nil end
TowerMenuButton._comfortWheel=false TowerMenu._comfortShow=false
wheel.start(R,game)
for k in pairs(defs) do
    if k:match("game_gui_data") then for n,v in pairs(locations) do defs[k][n]=v end end
end
g.game_gui_data=locations
local images=0
local function verifyControl(config,e,kind)
    local btn=new()
    TowerMenuButton.initialize(btn,config,e)
    assert(btn.button._comfortIcon==true)
    local image=btn.button
    local saved,drawn=crests.draw,0
    btn._disabled,btn.click_disabled,image.disabled,image.hidden=false,false,false,false
    crests.draw=function(_,k,x,y,size,disabled)
        assert(k==kind and x==25 and y==25 and size==50)
        assert((not not disabled)==(st.player_gold==0))
        drawn=drawn+1
    end
    local gold=st.player_gold
    image:draw()
    st.player_gold=0 image:draw()
    st.player_gold=gold
    image.hidden=true image:draw()
    assert(drawn==2 and not R.failed.crest,kind.." icon state")
    crests.draw=saved
    images=images+1
end
local n,buys=0,0
for kind,spec in pairs(fourth.spec)do
    local config,used=nil,{}
    for i,item in ipairs(view[kind][4]) do
        assert(locations.tower_menu_button_places[item.place] and not used[item.place],kind.." overlaps")
        used[item.place]=true
        if item._crest then config=item end
    end
    assert(config and config.place==13 and config.action_arg=="skill_d",kind)
    for count=0,2 do
        n=n+1
        local e={id=n,tower={type=kind,spent=0,level=4},powers={}}
        st.entities[e.id]=e
        wheel.attach(R,e)
        if count==0 then verifyControl(config,e,kind) end
        local btn={ufx=fake,disable=function()end,button=fake,parent={entity=e},entity=e,item=config,
            power_buttons={fake,fake,fake},deselect=function()end}
        local p=e.powers.skill_d
        for rank=1,3 do
            local before=st.player_gold
            st.player_gold=0
            TowerMenuButton.confirm(btn)
            assert(p.level==rank-1)
            st.player_gold=before
            TowerMenuButton.confirm(btn)
            local tt=config.tt_list[rank]
            assert(ru[tt.tt_desc]==spec.desc[rank] and en[tt.tt_desc]==spec.english[rank])
            assert(e._fourth==rank and before-st.player_gold==math.ceil(spec.cost[rank]/2^count),kind.." rank "..rank)
            buys=buys+1
        end
        local before=st.player_gold
        TowerMenuButton.confirm(btn)
        assert(st.player_gold==before)
    end
end
assert(n==51 and buys==153 and images==17)
return "17 native button constructors, 17 wheels, 153 native purchases with both discount steps, locked and max ranks OK"
""",[("native","sequels/game_gui.lua"),("menus","kr6/data/tower_menus_data.lua"),("hud","kr6-desktop/data/game_gui_data.lua")]))

print(run(game,module("line")+r"""
FPS=30 F_FLYING=16 F_BLOCK=2 F_CLIFF=32
local fake={}
local function no()return fake end
setmetatable(fake,{__call=no,__index=no})
fake.zmod=function()return 1 end
for name in ([[exoskeleton klua.log klua.table klua.macros hump.signal achievements entity_db grid_db game_settings path_db sound_db script_utils utils klove.sso level_utils upgrades klua.vector wave_db klove.font_db klove.image_db features i18n]]):gmatch("%S+") do package.loaded[name]=fake end
love={graphics={}}
package.loaded.scripts=setmetatable({},{__index=function(t,k) local x={} t[k]=x return x end})
IS_KR6=true
__CHAINED_SCRIPTS={}
local data=balance()
package.loaded["data.balance.balance"]=data
local scripts=native()

package.loaded.constants={}
local U=utility()
package.loaded.utils=U
table.keyforobject=function(t,v) for k,x in pairs(t) do if x==v then return k end end end
local e={id=3,pos={x=1,y=1},soldier={tower_id=5},powers={skill_a={level=0},skill_b={level=0},skill_c={level=0},ultimate={level=1}},timed_attacks={list={{disabled=true},{disabled=true},{disabled=true}}},melee={attacks={{},{}}},health={hp_max=100,hp=4},nav_rally={}}
package.loaded.scripts.soldier_barrack.insert=function()return true end

local st={entities={},tick_ts=1}
local R={battle=st}
e.entity_id=e.id
e.template_name="soldier_knights_lvl4"
e.pos={x=200,y=180}
e.health.hp=10
e.soldier.target_id=40
st.entities[e.id]=e
st.entities[5]={tower={type="knights",level=4}}
local function enemy(id,x,flags,bans)
    local f={id=id,enemy={blockers={}},health={hp=50,hp_max=100},pos={x=x,y=180},vis={flags=flags,bans=bans}}
    st.entities[id]=f
    return f
end
local main=enemy(40,190)
main.enemy.blockers={3}
local second=enemy(41,210)
local third=enemy(42,220)
local flying=enemy(43,201,F_FLYING,0)
local immune=enemy(44,202,0,F_BLOCK)
assert(scripts.soldier_knights.insert(e,st))
local legacy=e.timed_attacks.list[2]
assert(not legacy.disabled)
line.start(R)
line.tick(R,st)
assert(legacy.disabled and legacy.hp_trigger<0)
assert(U.get_blocker(st,main)==e and U.get_blocker(st,second)==e)
assert(#third.enemy.blockers==0 and #flying.enemy.blockers==0 and #immune.enemy.blockers==0)
U.cleanup_blockers(st,second)
assert(U.get_blocker(st,second)==e)
U.unblock_all(st,second)
assert(e.soldier.target_id==main.id and #second.enemy.blockers==0)
for i=1,5 do
    st.tick_ts=st.tick_ts+.1
    line.tick(R,st)
    assert(U.get_blocker(st,second)==e)
    if i==1 then e.health.dead=true
    elseif i==2 then e.nav_rally.new=true
    elseif i==3 then second.pos.x=270
    elseif i==4 then e.soldier.target_id=nil
    else st.entities[5].tower.sell=true end
    line.tick(R,st)
    assert(not next(second.enemy.blockers))
    e.health.dead,e.nav_rally.new,second.pos.x,e.soldier.target_id,st.entities[5].tower.sell=false,false,210,main.id,false
end
e.powers.ultimate.level=0
st.tick_ts=st.tick_ts+.1
line.tick(R,st)
assert(not next(second.enemy.blockers))
return "Knight native unlock, two distinct melee blockers, exclusions, death, rally, sell, release OK"
""",[("native","kr6/scripts_game.lua"),("balance","kr6/data/balance/balance.lua"),("utility","all/utils.lua")]))
