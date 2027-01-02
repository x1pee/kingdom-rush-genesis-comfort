-- Run a single native update in a fresh VM with no targets or renderer.
-- Only powers and the cooldown read by the attack routine are under test.
local fake={}
local function no() return fake end
setmetatable(fake,{__call=no,__index=no})
fake.zmod=function() return 1 end
local deps=[[exoskeleton klua.log klua.table klua.macros hump.signal achievements
entity_db grid_db game_settings path_db sound_db script_utils utils klove.sso
level_utils upgrades klua.vector wave_db klove.font_db klove.image_db features i18n]]
for name in deps:gmatch("%S+") do package.loaded[name]=fake end
love={graphics={}}
package.loaded.scripts=setmetatable({},{__index=function(t,k) local x={} t[k]=x return x end})
IS_KR6=true
__CHAINED_SCRIPTS={}
local data=balance()
package.loaded["data.balance.balance"]=data
local scripts=native()
local stock=balance()
cadence.install()
local function list()
    local a={}
    for i=1,7 do
        a[i]={ts=0,attack_delay_on_spawn=0,bullet_t="test",bullet="test",cooldown=42,
            disabled=true,max_range=150,min_range=0,base_range=150,vis_flags=0,vis_bans=0,range=150}
    end
    return {cooldown=1000,list=a,range=150,attack_delay_on_spawn=0}
end
table.contains=function()return false end
REF_W,REF_H=1024,768
local n=0
for _,kind in ipairs({"ranger","catapult","archers","sniper","tree"}) do
    for rank=1,3 do
        local e={id=1,template_name="tower_"..kind.."_lvl4",tower={level=4,type=kind,blocked=false,attack_delay_on_spawn=0},
            powers={},attack_delay_on_spawn=0,attacks=list(),timed_attacks=list(),render={sprites=list().list},
            pos={x=200,y=250},ui={},shooters_sids={},shooters_conts={{}},bows_sids={},front_shooters_sids={},
            long_idle_pos={},tower_upgrade_persistent_data={},soldier_random_name_format="test",soldier_random_name_count=1,
            barrack={soldiers={},spawn_soldier_interval=1}}
        for _,k in ipairs({"skill_a","skill_b","skill_c","ultimate"}) do
            local spec=stock.towers[kind][k] or {}
            local cd=spec.cooldown
            e.powers[k]={level=0,changed=false,cooldown=type(cd)=="table" and {unpack(cd)} or cd,
                min_hp={1,1,1},bullets={"a","b","c"},range_factor={1,1,1}}
        end
        e.attacks.list[1].disabled=false
        local slot=kind=="sniper" and "skill_b" or "skill_a"
        local p=e.powers[slot]
        p.level,p.changed=rank,true
        if kind=="archers" then e.attacks.list[2].cooldown=15 end
        cadence.apply(e)
        local store={tick_ts=1,wave_group_number=1,entities={[1]=e},level_idx=1,level={},tick_length=1/30}
        local co=coroutine.create(scripts["tower_"..kind].update)
        debug.sethook(co,function() error("update did not yield") end,"",100000)
        local ok,err=coroutine.resume(co,e,store)
        debug.sethook(co)
        assert(ok,tostring(err))
        assert(not p.changed,kind.." did not consume rank")
        local attack=kind=="tree" and e.timed_attacks.list[1] or e.attacks.list[2]
        local expected=kind=="archers" and 16-rank or data.towers[kind][slot].cooldown[rank]
        assert(attack.cooldown==expected,kind.." timer "..tostring(attack.cooldown))
        n=n+1
    end
end
-- The installed archer script passes this slot's release time into its
-- target prediction before entering the shot loop.
do
    for rank=1,3 do
        local tower={id=1,template_name="tower_archers_lvl4",tower={level=4,type="archers",blocked=false},
            powers={skill_a={level=rank},skill_b={level=0},skill_c={level=0},ultimate={level=0}},
            ui={},attacks=list(),timed_attacks=list(),render={sprites=list().list},pos={x=2,y=3},
            shooters_sids={},shooters_conts={{}},bows_sids={},front_shooters_sids={},long_idle_pos={}}
        local a=tower.attacks.list[2]
        a.disabled,a.cooldown,a.ts,a.shoot_time=false,15,-55,.6
        cadence.apply(tower)
        tempo.tower(tower,1)
        fake.find_foremost_enemy=function(_,_,_,_,wind) coroutine.yield(wind) end
        local co=coroutine.create(scripts.tower_archers.update)
        debug.sethook(co,function() error("no archer yield") end,"",100000)
        local ok,delay=coroutine.resume(co,tower,{tick_ts=1,wave_group_number=1,entities={tower}})
        debug.sethook(co)
        fake.find_foremost_enemy=nil
        assert(ok,tostring(delay))
        assert(type(delay)=="number" and math.abs(delay-.6*(.95-.05*rank))<1e-6,tostring(delay))
    end
    print("Native archer skill prediction, 3 ranks OK")
end
-- Native shield branch up to the exact wait read by the gameplay script.
do
    local h={template_name="hero_malik",health={hp=46,hp_max=821},hero={skills={
        skill_a={level=1},skill_b={},skill_c={},ultimate={},talent_1={disabled=true},talent_2={disabled=true}}},
        health_bar={},unit={},soldier={target_id=2},motion={arrived=true},nav_rally={},
        timed_attacks=list(),melee={attacks={{damage_flags=0}}}}
    local a=h.timed_attacks.list[1]
    a.cast_time,a.animation,a.disabled=.8,"buff",false
    local st={entities={h,{health={hp=200}}},tick_ts=1,wave_group_number=1}
    fake.hero_level_up=function() st.tick_ts=1.1 return false end
    fake.y_hero_wait=function(store,owner,duration)
        assert(owner==h and store==st)
        coroutine.yield(duration)
    end
    local co=coroutine.create(scripts.hero_malik.update)
    tempo.hero(h,{castCut=.32},1)
    debug.sethook(co,function() error("shield cast did not yield") end,"",100000)
    local ok,delay=coroutine.resume(co,h,st)
    debug.sethook(co)
    assert(ok,tostring(delay))
    assert(type(delay)=="number" and math.abs(delay-.544)<.00001,"shield delay "..tostring(delay))
    fake.hero_level_up=nil fake.y_hero_wait=nil
    print("Malik native shield wait",delay)
end
-- Run Gerald's own death branch through the 40% restoration or ordinary death.
-- Set the clock after the engine has initialized the spawn attack timers.
do
    DAMAGE_EAT=1 simulation=fake
    local function death(disabled,age)
        local store={tick_ts=60,wave_group_number=1,entities={}}
        local e={id=1,hero={skills={talent_1={disabled=true},talent_2={disabled=true},skill_a={},skill_b={},skill_c={},ultimate={}}},
            health_bar={},timed_attacks=list(),ui={},render={sprites={{}}},soldier={}}
        local a=e.timed_attacks.list[3]
        a.cooldown=data.heroes.hero_gerald.skill_c.cooldown
        a.disabled=disabled
        a.hp_ptg=.4
        e.health=setmetatable({hp=0,hp_max=220,last_damage_types=0},{__index=function(t,k)
            if k=="dead" then a.ts=store.tick_ts-age return true end
        end})
        fake.animation_start=function() end
        fake.create_entity=function()return {render={sprites={{}}}} end
        fake.y_hero_animation_wait=function() coroutine.yield("revive") end
        fake.y_hero_death_and_respawn_kr5=function() coroutine.yield("ordinary") end
        local co=coroutine.create(scripts.hero_gerald.update)
        debug.sethook(co,function() error("Gerald did not reach death branch") end,"",100000)
        local ok,action=coroutine.resume(co,e,store)
        debug.sethook(co)
        assert(ok,tostring(action))
        if action=="revive" then
            assert(e.health.hp==88 and not e.health.ignore_damage and a.ts==store.tick_ts)
        end
        return action
    end
    assert(death(true,55)=="ordinary")
    assert(death(false,50)=="ordinary")
    assert(death(false,50.125)=="revive")
    print("Native Gerald death branch, 88/220 HP, clock and disabled skill OK")
end
return "Native tower rank updates "..n
