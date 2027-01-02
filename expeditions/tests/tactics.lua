local AI=assert(R.pack.tactics,"missing tactical controller")
local V=package.loaded["klua.vector"]
V.v=function(x,y)return {x=x,y=y}end
local v=V.v
local grid={open=true}
function grid:find_waypoints(_,_,p) if self.open then return {v(p.x,p.y)} end end
package.loaded.grid_db=grid
game.comfort_orders,game.comfort_routes={},{}
local function actor(name)
 local data=stats.heroes[name]
 local a=unit(name,data.hp_max[1])
 a.id=1 a.health.hp=a.health.hp_max a.hero.level=1
 a.soldier={} a.unit={} a.hero.skills={}
 a.pos=v(460,360)
 a.nav_rally={center=v(460,360),pos=v(460,360)}
 a.nav_grid={waypoints={},valid_terrains=1}
 a.motion={arrived=true}
 a.melee={range=50,attacks={{basic_attack=true,ts=-10,cooldown=1.5,hit_time=.25}}}
 local shot=data.basic_ranged or data.basic_attack
 if shot then
  a.ranged={attacks={{basic_attack=true,ts=-10,cooldown=shot.cooldown,
     min_range=shot.min_range,max_range=shot.max_range,shoot_time=.2}}}
 end
 return a
end
local function enemy(x)
 return {id=2,enemy={},pos=v(x,360),health={hp=330,hp_max=400},unit={},
     melee={range=48,attacks={{basic_attack=true,cooldown=2,ts=-20,hit_time=.35}}}}
end
local function stage_pair(name,x)
 s=battle()
 local a,f=actor(name),enemy(x)
 s.entities={a,f}
 return a,f
end
local function arrive(a)
 local p=a.nav_rally.pos
 a.pos=v(p.x,p.y) a.nav_rally.new=false a.nav_grid.waypoints={} a.motion.arrived=true
end
local function step(dt)
 s.tick_ts=s.tick_ts+dt
 gui:update()
 assert(not next(R.failed),R.failed["tactics.tick"] or R.failed["recovery.tick"])
 assert(not R.tactic_error,R.tactic_error)
end
local function gap(a,b)
 local dx,dy=a.x-b.x,(a.y-b.y)/.7
 return math.sqrt(dx*dx+dy*dy)
end
local ranged,melee=0,0
for id,def in pairs(stats.heroes) do
 if id:match("^hero_") then
  local a,f=stage_pair(id,489)
  assert(AI.profiles[id],id)
  if a.ranged then
   ranged=ranged+1
   step(.12)
   local shot=a.ranged.attacks[1]
   local d=gap(a.nav_rally.pos,f.pos)
   assert(a.nav_rally.new and d>shot.min_range and d<=shot.max_range,id.." unsafe range "..d)
  else
   melee=melee+1
   a.soldier.target_id=2
   step(.1)
   a.melee.attacks[1].ts=s.tick_ts
   step(.11) assert(not a.nav_rally.new,id.." cancelled hit")
   step(.29)
   if id=="hero_malik" then
    assert(not a.nav_rally.new,"Malik walked away before impact")
   elseif id=="hero_connor" then
    assert(not a.nav_rally.new,"Connor broke his first contact")
    a.dodge={counter_attack_pending=true}
    step(1.3) a.melee.attacks[1].ts=s.tick_ts
    step(.12) step(.27)
    assert(not a.nav_rally.new,"Connor cancelled parry")
   else
   assert(a.nav_rally.new and gap(a.nav_rally.pos,f.pos)>50,id.." no dodge")
   arrive(a)
   step(1.35)
   assert(a.nav_rally.new and gap(a.nav_rally.pos,f.pos)<50,id.." no return")
   end
  end
  a,f=stage_pair(id,485)
  a.health.hp=math.ceil(a.health.hp_max*.14)
  step(.15)
  assert(a.nav_rally.new and gap(a.nav_rally.pos,f.pos)>85,id.." wounded")
  arrive(a)
  local p=a.nav_rally.pos
  step(.4)
  assert(not a.nav_rally.new or gap(a.nav_rally.pos,f.pos)>=gap(p,f.pos)-1,id.." early return")
 end
end
assert(ranged+melee==15 and ranged>0 and melee>0)
local a,f=stage_pair("hero_bolin",575)
step(.11)
a.ranged.attacks[1].ts=s.tick_ts
step(.11) assert(not a.nav_rally.new)
step(.22) assert(a.nav_rally.new and gap(a.nav_rally.pos,f.pos)>115,"shot then step")
a,f=stage_pair("hero_bolin",490)
game.comfort_routes[a]={}
step(.2) assert(not a.nav_rally.new)
game.comfort_routes[a]=nil game.comfort_orders[a]={target=f,holding=true}
step(.2) assert(not a.nav_rally.new)
game.comfort_orders[a]=nil
AI.manual(a,true)
step(.11) assert(a.nav_rally.new,"release to AI")
a.nav_rally.new=false
AI.manual(a,false,s.tick_ts)
a.unit.is_stunned=true
step(2) assert(not a.nav_rally.new)
a.unit.is_stunned=false
grid.open=false
step(2) assert(not a.nav_rally.new)
grid.open=true
step(2) assert(a.nav_rally.new)
local function hammer()
 local z,f=stage_pair("hero_zefira",555)
 z.hero.skills.skill_a={level=1}
 z.melee.attacks[2]={cooldown=12,ts=-20,hit_time=.4}
 return z,f
end
a,f=hammer()
step(.11) assert(a.nav_rally.new and gap(a.nav_rally.pos,f.pos)<35,"hammer approach")
arrive(a)
a.melee.attacks[2].ts=s.tick_ts
step(.16) assert(not a.nav_rally.new,"windup")
f.unit.is_stunned=true
step(.4) assert(a.nav_rally.new and gap(a.nav_rally.pos,f.pos)>70,"peel after hammer")
a,f=hammer()
f.boss=true
step(.11) assert(not a.nav_rally.new,"no boss dive")
a,f=hammer()
s.entities[3]=enemy(532)
step(.11) assert(not a.nav_rally.new or a.nav_rally.pos.x<=460,"no pack dive")
a,f=hammer()
a.melee.attacks[2].ts=0
step(.11) assert(not a.nav_rally.new,"hammer cooling")
print("Controller checks",ranged,"ranged",melee,"melee")

-- Skill use belongs to the native scheduler. Verify that a ready group cast
-- gets to complete before the next optional step, without touching its timer.
a,f=stage_pair("hero_illiana",560)
a.timed_attacks={list={{ts=-20,cooldown=10,cast_time=.55,min_targets=1,max_range=150}}}
step(.11)
a.ranged.attacks[1].ts=s.tick_ts
step(.32)
assert(not a.nav_rally.new and a.timed_attacks.list[1].ts==-20)
a.timed_attacks.list[1].ts=s.tick_ts
step(.11) assert(not a.nav_rally.new)
a,f=stage_pair("hero_bolin",498)
a.render={sprites={{name="skill_1",ts=.03}}}
step(.13) assert(not a.nav_rally.new)
a.render.sprites[1].name="idle"
step(.12) assert(a.nav_rally.new)
a,f=stage_pair("hero_malik",480)
a.health.hp=30
step(.11) assert(a.nav_rally.new)
arrive(a)
a.health.hp=180
step(.3)
assert(a.nav_rally.new and gap(a.nav_rally.pos,v(460,360))<3,"return to post")
a,f=stage_pair("hero_connor",485)
f.melee.attacks[1].damage_max=300
step(.12) assert(a.nav_rally.new and gap(a.nav_rally.pos,f.pos)>100,"lethal hit")
a,f=stage_pair("hero_bolin",480)
local other=actor("hero_illiana") other.id=3
s.entities[3]=other
game.comfort_orders[a]={target=f}
step(.18)
assert(not a.nav_rally.new and other.nav_rally.new,"independent orders")
-- Assignment must not change in the middle of an update after death.
a.health.dead=true
other.health.dead=true
a.nav_rally.new=false other.nav_rally.new=false
step(.2)
assert(not a.nav_rally.new and not other.nav_rally.new)

do
local passed=0
local function check(label,pass) assert(pass,label) passed=passed+1 end
-- Reposition after nearby contact ends without waiting for the screen to clear.
a,f=stage_pair("hero_gerald",489)
a.health.hp=30
step(.12) arrive(a)
f.pos.x=540
a.health.hp=a.health.hp_max
step(.31)
check("frontline gets back with a passerby",a.nav_rally.new)
a,f=stage_pair("hero_malik",489)
a.health.hp=30 step(.12) arrive(a)
f.pos.x=573
a.health.hp=a.health.hp_max
step(.31) step(.5)
check("post return while enemy 113 away",a.nav_rally.new and gap(a.nav_rally.pos,v(460,360))<3)
a,f=stage_pair("hero_bolin",490)
step(.12) arrive(a)
f.pos.x=654
step(.5) step(1)
check("rejoin firing range after enemy moves",a.nav_rally.new and gap(a.nav_rally.pos,f.pos)<200)
a,f=stage_pair("hero_bolin",490)
step(.12) arrive(a)
f.pos.x=470
step(.5) step(1)
check("avoid returning to unsafe post",not a.nav_rally.new or gap(a.nav_rally.pos,f.pos)>=70)
a,f=stage_pair("hero_malik",486)
step(.11)
a.melee.attacks[1].ts=s.tick_ts
a.unit.is_stunned=true
step(1)
a.unit.is_stunned=false
f.pos.x=532
step(.18)
check("intercept after expired strike",a.nav_rally.new)
a,f=hammer()
step(.11)
a.nav_rally.new=false a.motion.arrived=false a.pos.x=483
s.entities[3]=enemy(526) s.entities[3].id=3
step(.4)
check("abort unsafe hammer mid approach",a.nav_rally.new and a.nav_rally.pos.x<483)
a,f=hammer()
step(.11)
a.nav_rally.new=false a.motion.arrived=false a.pos.x=482 a.health.hp=20
step(.5)
check("evacuate injured hero mid approach",a.nav_rally.new and a.nav_rally.pos.x<482)
a,f=stage_pair("hero_gerald",488)
a.soldier.target_id=2
s.entities[3]=enemy(485)
s.entities[3].id=3
s.entities[3].melee.attacks[1].damage_max=300
step(.11)
check("second attacker can kill hero",a.nav_rally.new and a.nav_rally.pos.x<460)
a,f=stage_pair("hero_gerald",488)
a.soldier.target_id=2
f.melee.attacks[1].damage_max=300
step(.11) arrive(a) step(.4)
check("no immediate reengage lethal enemy",not a.nav_rally.new or gap(a.nav_rally.pos,f.pos)>90)
a,f=stage_pair("hero_malik",480)
step(.11)
a.health.hp=a.health.hp_max-100
a.regen.last_hit_ts=6
step(6)
check("hit at end of long tick not precounted as rest",M.rate(a)<5)
a,f=stage_pair("hero_malik",480)
a.health.hp=55 a.regen.last_hit_ts=.02
step(.1)
a.health.hp=54 a.regen.last_hit_ts=.2
step(.1) step(4.95)
check("five full seconds after hit",M.rate(a)==2.6)

-- If the escape cell closes during a hammer approach, abort in place.
a,f=hammer()
step(.11)
a.nav_rally.new=false a.motion.arrived=false a.pos.x=482
s.entities[3]=enemy(526) s.entities[3].id=3
grid.open=false
step(.45)
check("path sealed during dive",a.nav_rally.new and gap(a.nav_rally.pos,a.pos)<1 and #a.nav_grid.waypoints==0)
grid.open=true
-- A hero must not dive into a fatal single hit just because it is not a boss.
a,f=hammer()
f.melee.attacks[1].damage_max=300
step(.11)
check("lethal hammer destination",not a.nav_rally.new or a.nav_rally.pos.x<=460)
-- Cast release must not be inferred from a prior basic attack.
a,f=stage_pair("hero_bolin",575)
step(.11) a.ranged.attacks[1].ts=s.tick_ts
a.unit.is_stunned=true
step(1)
a.unit.is_stunned=false
a.render={sprites={{name="attack",ts=s.tick_ts}}}
f.pos.x=490
step(.11)
check("old strike cannot break new windup",not a.nav_rally.new)
-- Direct player orders during an AI move. Exercise actual key and order hooks.
do
 local oldWindow=gui.window
 local oldMode=gui.mode
 local oldKeys,oldPress,oldRelease=gui.keypressed,gui.mousepressed,gui.mousereleased
 local empty=function()return false end
 gui.keypressed,gui.mousepressed,gui.mousereleased=empty,empty,empty
 GUI_MODE_RALLY_HERO=11
 gui.mode=11 gui.c_select_hero_idx=empty gui.ism_data={[11]={{[4]=empty}}}
 gui.window={ci=empty}
 love.keyboard={isDown=empty}
 up(stage,"bind_battle")(game)
 local order=up(gui.mousepressed,"order_selected")
 local ground=up(order,"ground_order")
 for _,key in ipairs({"s","ы","Ы","и","И"}) do
  a,f=hammer()
  gui.selected_entity=a
  step(.11)
  s.entities[2]=nil
  AI.manual(a,false,s.tick_ts)
  check("cancel key "..key,gui:keypressed(key,false))
  arrive(a)
  s.entities[2]=f f.pos.x=a.pos.x+25
  a.hero.skills.skill_a.disabled=true
  step(.5)
  check("cancel preserves manual priority "..key,not a.nav_rally.new)
  local _,rejected=ground(game,{},empty)
  step(2.9)
  check("invalid click does not shorten manual window",not rejected and not a.nav_rally.new)
  step(.2)
  check("auto resumes without a key "..key,a.nav_rally.new and gap(a.nav_rally.pos,f.pos)>70)
  gui.c_set_rally=function()
   a.nav_rally.center=v(400,370) a.nav_rally.pos=v(400,370) a.nav_rally.new=true
   a.motion.arrived=false
  end
  local _,ok=ground(game,{},function()return true end)
  a.health.hp=20
  step(.2)
  check("manual destination protected",ok and a.nav_rally.pos.x==400)
  arrive(a)
  step(1.1)
  check("manual after arrival",not a.nav_rally.new)
  step(2.3)
  check("resume after accepted order",a.nav_rally.new and a.nav_rally.pos.x<400)
 end
 gui.selected_entity=nil gui.mode=oldMode gui.window=oldWindow
 gui.keypressed,gui.mousepressed,gui.mousereleased=oldKeys,oldPress,oldRelease
end
-- Enter a paused frame, then fast-forward the host clock without simulating a tick.
a,f=stage_pair("hero_bolin",490)
s.paused=true step(9)
check("no movement on pause",not a.nav_rally.new)
s.paused=false a.health.hp=50
step(.1)
check("pause time excluded",M.rate(a)==.4 and a.health.hp==50)
print("Additional movement, order and hit-clock checks",passed)
end

-- Gates, volley pressure, native spells, combat modifiers and journals.
do
local count=0
local function check(ok,msg) assert(ok,msg) count=count+1 end
local prev=package.loaded.path_db
a,f=stage_pair("hero_bolin",485)
AI.manual(a,false,s.tick_ts)
step(2.9)
check(not a.nav_rally.new,"move has priority")
AI.manual(a,false,s.tick_ts)
step(2)
check(not a.nav_rally.new,"renew manual window")
step(1.6)
check(a.nav_rally.new,"automatic without S")
a,f=stage_pair("hero_bolin",485)
game.comfort_orders[a]={target=f,holding=true,expires=AI.manual(a,false,s.tick_ts)}
step(3.3) check(not a.nav_rally.new and game.comfort_orders[a],"focus protected")
step(.3) check(a.nav_rally.new and not game.comfort_orders[a],"focus expires")
a,f=stage_pair("hero_gerald",482)
game.comfort_routes[a]={{}}
AI.manual(a,false,s.tick_ts)
a.health.hp=12 step(5)
check(not a.nav_rally.new,"finish queued route")
game.comfort_routes[a]=nil step(.2)
check(a.nav_rally.new,"resume after long route")
local P={paths={{ { } },{ { } }},average_node_dist=6}
for i=1,151 do
 P.paths[1][1][i]=v(60+i*6,360)
 P.paths[2][1][i]=v(980-i*6,110)
end
function P:get_end_node()return 151 end
function P:get_visible_end_node()return 143 end
function P:nodes_to_goal(pi,spi,ni)return 151-ni end
package.loaded.path_db=P
F_BLOCK=4 F_FLYING=16
local function lane(f,i,pi)
 pi=pi or 1
 f.nav_path={pi=pi,spi=1,ni=i}
 f.pos=P.paths[pi][1][i]
end
do
 local c=0
 for name,style in pairs(AI.profiles) do
    if not style.reach then
        local h,u=stage_pair(name,680)
        h.motion.max_speed=55
        step(.12)
        assert(h.nav_rally.new and gap(h.nav_rally.pos,u.pos)<=36,name.." no path fallback")
        c=c+1
    end
 end
 local h,u=stage_pair("hero_gerald",510)
 h.motion.max_speed=55
 lane(u,75)
 local far=enemy(899) far.id=3 lane(far,141)
 s.entities[3]=far
 step(.15)
 assert(R.jobs[h].f==u and not R.jobs[h].guard,"unreachable exit took priority")
 local held,foe=stage_pair("hero_gerald",486)
 lane(foe,71) held.soldier.target_id=foe.id foe.enemy.blockers={held.id}
 s.entities[3]=far step(.15)
 assert(not held.nav_rally.new,"abandoned live block")
 local m,r=stage_pair("hero_gerald",660)
 m.motion.max_speed=55 r.motion={max_speed=40}
 lane(r,28)
 step(.12)
 assert(m.nav_rally.new and m.nav_rally.pos.x>r.pos.x+52,"aim behind moving wave")
 m.nav_rally.new=false m.motion.arrived=false m.pos=v(370,360)
 lane(r,48) step(.17)
 assert(m.nav_rally.new and gap(m.pos,m.nav_rally.pos)<2,"ran past contact")
 local x,y=stage_pair("hero_gerald",560)
 x.unit.damage_factor=1 x.timed_attacks={list={{cooldown=10,ts=-60}}}
 s.wave_group_total=15 s.wave_group_number=12
 step(.12)
 local v=R.roster[x] v.xp=11000 step(.12)
 local before=x.timed_attacks.list[1].cooldown
 s.wave_group_number=15 step(.5)
 assert(c==7 and v.rank==10 and x.timed_attacks.list[1].cooldown<before)
 print("Melee advances, contact, frontline priority and rank X",c)
end
a,f=stage_pair("hero_zefira",860)
lane(f,128)
a.health.hp=12
step(.11)
check(R.jobs[a].guard and a.nav_rally.new and gap(a.nav_rally.pos,f.pos)<62,"last stand overrides low hp")
arrive(a) a.soldier.target_id=f.id f.enemy.blockers={a.id}
step(.5)
check(not a.nav_rally.new,"do not kite out of the last block")
local knight={id=3,soldier={tower_id=99,target_id=2},pos=f.pos,melee={},health={hp=150,hp_max=200}}
s.entities[3]=knight f.enemy.blockers={3}
step(.5)
check(R.jobs[a].cover==knight and not R.jobs[a].guard and a.nav_rally.new,"yield to knight")
arrive(a)
knight.health.dead=true
step(.5)
check(R.jobs[a].guard,"fallen blocker")
knight.health.dead=false knight.reinforcement={ts=0,duration=s.tick_ts+.33}
step(.12)
check(R.jobs[a].guard,"expiring reinforcement")
f.vis={flags=F_FLYING}
step(.5) check(not R.jobs[a].guard,"cannot block air")
f.vis={bans=F_BLOCK} step(.2) check(not R.jobs[a].guard,"cannot block immunity")
a,f=stage_pair("hero_gerald",860)
lane(f,132)
local z=actor("hero_zefira") z.id=3
s.entities[3]=z
step(.12)
check(R.jobs[a].guard and not R.jobs[z].guard,"one blocker")
local other=enemy(110) other.id=4 lane(other,130,2) s.entities[4]=other
step(.2)
check(R.jobs[a].guard and R.jobs[z].guard and R.jobs[a].f~=R.jobs[z].f,"two exits")
a,f=stage_pair("hero_illiana",850)
a.pos=v(90,360) a.nav_rally.center=a.pos lane(f,113)
step(.11)
check(a.nav_rally.new and gap(a.nav_rally.pos,f.pos)<165 and a.nav_rally.pos.x>400,"rotate across map")
a,f=stage_pair("hero_malik",850) lane(f,133)
game.comfort_routes[a]={{}}
step(.11) check(not a.nav_rally.new,"never hijack queued order")
game.comfort_routes[a]=nil
package.loaded.path_db=prev
local function archer(x,id)
 local u=enemy(x) u.id=id
 local b=stats.enemies.shadow_order.shadow_archer.ranged_attack
 u.ranged={attacks={{min_range=b.min_range,max_range=b.max_range,cooldown=b.cooldown,ts=-10}}}
 return u
end
for id,p in pairs(AI.profiles) do
 a=stage_pair(id,320)
 f=archer(317,2)
 s.entities[2]=f s.entities[3]=archer(325,3) s.entities[4]=archer(330,4)
 s.entities[5]={bullet={target_id=1,source_id=2}}
 step(.12)
 check(a.nav_rally.new and a.nav_rally.pos.x>460 and gap(a.nav_rally.pos,f.pos)>150,id.." crossfire")
end
-- A short step was not enough against the next volley from a group.
a,f=stage_pair("hero_zefira",260)
a.health.hp=63
for i=2,7 do
 local u=archer(260+i,i)
 u.ranged.attacks[1].max_range=210
 u.ranged.attacks[1].target_id=1
 s.entities[i]=u
end
step(.11)
check(a.nav_rally.new and gap(a.pos,a.nav_rally.pos)>=48,"six-archer volley escape")
a,f=stage_pair("hero_bolin",695)
s.entities[3]=enemy(713) s.entities[4]=enemy(701)
local bomb=stats.heroes.hero_bolin.skill_a
local mortar={min_range=bomb.min_range,max_range=bomb.max_range,min_targets=bomb.min_targets,cooldown=bomb.cooldown,ts=-20}
a.timed_attacks={list={mortar}}
step(.12)
check(not a.nav_rally.new and mortar.ts==-20,"mortar window")
mortar.ts=s.tick_ts
s.entities[2].pos.x=485
step(.2) check(not a.nav_rally.new,"mortar windup")
step(.7) check(a.nav_rally.new,"kite after mortar")

do
 local function relic(level,disabled,age)
    local h,u=stage_pair("hero_gerald",483)
    h.health.hp=12 h.soldier.target_id=2
    h.hero.skills.skill_c={level=level,disabled=level==0}
    u.enemy.blockers={h.id}
    h.timed_attacks={list={{disabled=true},{disabled=true},{disabled=disabled,ts=s.tick_ts-age,cooldown=50}}}
    step(.125)
    return h,u
 end
 local h=relic(0,false,65)
 assert(h.nav_rally.new,"untrained relic")
 h=relic(1,true,65)
 assert(h.nav_rally.new,"disabled relic")
 h=relic(1,false,49.875)
 assert(h.nav_rally.new,"native relic timer is strict")
 h=relic(1,false,50)
 assert(not h.nav_rally.new,"ready relic should hold")
 h.timed_attacks.list[3].ts=s.tick_ts
 step(.85)
 assert(h.nav_rally.new,"spent relic must retreat")
 local m,z=stage_pair("hero_gerald",646)
 m.health.hp=11
 m.hero.skills.skill_c={level=1}
 m.timed_attacks={list={{disabled=true},{disabled=true},{disabled=false,ts=-60,cooldown=50}}}
 step(.12)
 assert(m.nav_rally.new and m.nav_rally.pos.x>570,"ready relic: charge")
 package.loaded.path_db=P
 local h,u=stage_pair("hero_gerald",486)
 lane(u,71) h.soldier.target_id=2 u.enemy.blockers={h.id}
 local f3,f4=enemy(550),enemy(526)
 f3.id=3 f4.id=4 lane(f3,82) lane(f4,78)
 s.entities[3]=f3 step(.12)
 R.roster[h].close=s.tick_ts R.roster[h].lastTarget=u.id
 step(.12) assert(not h.nav_rally.new,"do not abandon a duel for one runner")
 s.entities[4]=f4 step(.12)
 assert(h.nav_rally.new and h.nav_rally.pos.x>=526,"intercept bypassing pack")
 h.nav_rally.new=false h.motion.arrived=false h.soldier.target_id=nil
 step(.12) assert(not h.nav_rally.new,"reacquired previous blocker")
 package.loaded.path_db=prev
end
local function apply(u,t,amount)
 s.damage_queue={{source_id=u.id,target_id=t.id,damage_applied=amount}}
 R.pack.service.damage(R,s)
 R.pack.service.damage(R,s)
end
do
 local walk={hero_gerald={75,155},hero_rhodes={64,165},hero_connor={84,135},hero_malik={75,145},
    hero_oni={88,125},hero_ignus={85,125},hero_princess={76,130}}
 for name in pairs(AI.profiles) do
    local h,u=stage_pair(name,490)
    h.motion.max_speed=stats.heroes[name].speed
    AI.manual(h,false,s.tick_ts)
    h.soldier.target_id=u.id
    step(.12)
    local x=walk[name]
    local V=R.roster[h]
    assert(V.xp==0 and math.abs(h.motion.max_speed-(x and x[1] or name=="hero_bolin" and 52 or stats.heroes[name].speed))<.001,name.." march")
    for i=1,100 do apply(h,u,1) end
    assert(V.xp==(x and x[2] or 100) and V.done==100 and V.kills==0,name.." XP rounding")
    apply(u,h,25)
    assert(V.defense==(x and 10 or 5),name.." defense")
    u.health.hp=0 apply(h,u,1)
    assert(V.kills==1 and V.finish==1 and V.done==101,name.." last hit")
    if x then
        h.motion.max_speed=17
        step(.15) assert(h.motion.max_speed==17,name.." slow")
        h.motion.max_speed=stats.heroes[name].speed
        step(.15) assert(math.abs(h.motion.max_speed-x[1])<.001,name.." slow expired")
    end
 end
end
for name in pairs(AI.profiles) do
 a,f=stage_pair(name,490)
 s.wave_group_total=15 s.wave_group_number=12
 a.hero.skills={skill_a={level=2},skill_b={level=2}}
 a.unit.damage_factor=1.5
 a.health.hp=math.floor(a.health.hp_max*.45)
 a.soldier.target_id=2
 local cap=({hero_bolin={90,55},hero_illiana={67,43},hero_zefira={74,40},hero_myriath={69,47},hero_osnir={52,45},hero_ashbite={65,42},hero_drakkan={55,49},hero_faustus={59,36},hero_gerald={82,31},hero_rhodes={70,34},hero_malik={80,45},hero_connor={54,51},hero_oni={52,56},hero_ignus={59,45},hero_princess={64,42}})[name]
 local weight=({hero_gerald=.09,hero_rhodes=.11,hero_connor=.08,hero_malik=.10,hero_oni=.07,hero_ignus=.08,hero_princess=.10})[name] or 0
 local base=M.rate(a)
 step(.1)
 if name=="hero_malik" then base=M.rate(a) end
 check(math.abs(a.unit.damage_factor-1.2*(1+.5*weight))<.00001,"rookie damage")
 apply(a,f,15) apply(f,a,8)
 local second=enemy(name=="hero_drakkan" and 546 or 608) second.id=3
 s.entities[3]=second
 if name=="hero_faustus" then second.health.hp=0 end
 apply(a,second,12)
 if name=="hero_osnir" then a.motion.arrived=false end
 if name=="hero_illiana" then R.roster[a].hit=nil end
 step(.15)
 check(M.rate(a)>base,name.." signature missing")
 check(R.roster[a].done==27 and R.roster[a].taken==8,"deduplicate")
 local hp=a.health.hp_max
 for i=1,12 do apply(a,f,330) end
 step(.18)
 check(R.roster[a].rank==5 and a.health.hp_max>hp and math.abs(a.unit.damage_factor-1.5*(1+cap[2]/100)*(1+weight))<.00001,"rank progression")
 local full=a.health.hp_max
 step(.25) check(a.health.hp_max==full,"no stacking")
 a.health.dead=true step(.11) a.health.dead=false step(.11)
 check(R.roster[a].rank==5,"rank retained on revival")
end
s=battle()
check(not next(R.roster),"battle reset")
local q={template_name="soldier_reinforcement_base",soldier={},reinforcement={},level=1,health={hp=15,hp_max=40,armor=0}}
local k={soldier={tower_id=3,target_id=4},health={hp=100,hp_max=180}}
local t={tower={level=4,type="knights"},powers={skill_a={level=0},skill_b={level=0}}}
s.entities={q,k,t}
step(.12)
local beforeQ,beforeK=M.rate(q),M.rate(k)
q.level=3 q.health.hp_max=46 q.health.armor=.4
t.powers.skill_a.level=1 t.powers.skill_b.level=2
step(.12)
check(M.rate(q)>beforeQ and M.rate(k)>beforeK,"barracks and Q scale")
for level=1,3 do
 local key="TOWER_KNIGHTS_4_SKILL_A_"..level.."_DESCRIPTION"
 local msg=loc.msgs.ru[key]
 check(msg:find(level*2 .." ОЗ/с") and msg:find(level*3 .." ОЗ/с") and not msg:find("%%"),"resilience tooltip")
 check(loc.msgs.en[key]:find(level*3 .." HP/s") and stats.towers.knights.skill_b.price[level]==180,"price and English")
 local u={template_name="soldier_knights_lvl4",soldier={},powers={skill_b={level=level}},
    timed_attacks={list={{disabled=false,hp_ptg=stats.towers.knights.skill_b.hp_ptg[level]}}},
    health={hp=120,hp_max=200}}
 s=battle() s.entities={u} step(.11)
 check(M.rate(u)==1.6+level*2 and u.timed_attacks.list[1].disabled and u.timed_attacks.list[1].hp_ptg==0,"replace burst")
 u.soldier.target_id=10 step(.11)
 check(M.rate(u)==1.6+level*3,"resilience block")
 u.soldier.target_id=nil step(5.1)
 check(M.rate(u)==8+level*2,"no quintuple perk")
end
a,f=stage_pair("hero_bolin",595)
local shot=a.ranged.attacks[1]
shot.animation="shoot" shot.bullet="test_shot" shot.ts=0
local sprite={ts=0,name="shoot"}
a.render={sprites={sprite}}
step(.11)
check(sprite.ts==0,"windup intact")
s.entities[3]={template_name="test_shot",bullet={target_id=2,source_id=1}}
step(.2)
check(math.abs(sprite.ts+.1)<.00001 and shot.ts==0,"three confirmed frames only")
step(.11) check(math.abs(sprite.ts+.1)<.00001,"no repeat")
a,f=stage_pair("hero_gerald",489)
local sword=a.melee.attacks[1]
sword.animation="attack" sword.ts=0
sprite={ts=0,name="attack"}
a.render={sprites={sprite}}
step(.12) apply(a,f,10) step(.22)
check(math.abs(sprite.ts+2/30)<.00001 and sword.ts==0,"confirmed melee tail")
sprite.ts=s.tick_ts sprite.name="skill_1"
sword.animation=sprite.name sword.ts=s.tick_ts
apply(a,f,10) step(.45)
check(sword.ts==sprite.ts,"native cast remains unchanged")
sprite.ts=s.tick_ts sprite.name="attack" sword.animation="attack" sword.hit_times={.15,.5}
sword.ts=s.tick_ts apply(a,f,10) step(.4)
check(sword.ts==sprite.ts,"multi-hit protected")
a,f=stage_pair("hero_gerald",489)
a.motion.max_speed=60 a.soldier.target_id=2
step(.11) a.melee.attacks[1].ts=s.tick_ts step(.11) step(.3)
check(math.abs(a.motion.max_speed-67.2)<.01,"accelerate retreat")
arrive(a) step(.19)
check(a.motion.max_speed==60,"restore on arrival")
step(1)
check(a.nav_rally.new and math.abs(a.motion.max_speed-69.6)<.01,"faster reversal")
AI.manual(a,false)
check(a.motion.max_speed==60,"manual cancels burst")
a,f=stage_pair("hero_bolin",505) a.motion.max_speed=60
step(.11)
a.motion.max_speed=33 step(.6)
check(a.motion.max_speed==33,"preserve external speed")
local oldTerrain=TERRAIN_NOWALK
TERRAIN_NOWALK=256
grid.cell_type=function(self,x,y) if x<=453 and x>=446 then return 257 end return 1 end
a,f=stage_pair("hero_gerald",489)
a.health.hp=12 step(.12)
check(not a.nav_rally.new or a.nav_rally.pos.x>453,"do not cut through forbidden grass")
grid.cell_type=nil TERRAIN_NOWALK=oldTerrain
local expected={
    hero_bolin=0.6,
    hero_illiana=1.3,
    hero_zefira=2.8,
    hero_myriath=3,
    hero_ashbite=2.2,
    hero_faustus=2.4,
    hero_drakkan=3.2,
    hero_osnir=4.4,
    hero_princess=5.3,
    hero_oni=3.8,
    hero_connor=3.2,
    hero_ignus=9.5,
    hero_gerald=14.7,
    hero_rhodes=17.3,
    hero_malik=11.4,
}
for name,rate in pairs(expected) do
 s=battle()
 a=actor(name) a.health.hp=10 s.entities={a}
 step(.1)
 local slow=M.rate(a)
 step(4.89) check(M.rate(a)==slow,"early rest "..name)
 step(.01) check(M.rate(a)==rate,"rest "..name)
 a.health.hp=a.health.hp-2
 step(.1) check(M.rate(a)==slow,"reset "..name)
end
-- Outliers in the original roster stay bound to the current battle.
do
 local tank,foe=stage_pair("hero_malik",480)
 tank.unit.damage_factor=1
 tank.health.dead_lifetime=30
 tank.health.hp=100
 step(.1)
 local v=R.roster[tank]
 assert(tank.health.hp==145 and tank.health.hp_max==290 and tank.health.dead_lifetime==14)
 assert(math.abs(tank.unit.damage_factor-.84)<.00001 and M.rate(tank)==2.6)
 v.rank=5 step(.1)
 assert(tank.health.hp_max==450 and tank.health.dead_lifetime==9)
 assert(math.abs(tank.unit.damage_factor-1.595)<.00001)
 tank.hero.level=10 tank.health.hp_max=470 tank.health.hp=470
 step(.1) step(.1)
 assert(tank.health.hp_max==1058 and tank.health.hp==1058,"native level reset")
 tank.health.dead=true tank.health.hp=0 step(.1)
 tank.health.dead=false tank.health.hp=470 tank.health.hp_max=470
 tank.health.dead_lifetime=30 tank.unit.damage_factor=1 step(.1) step(.1)
 assert(v.deaths==1 and (v.healed or 0)==0,"a reserve or revive is not regeneration")
 assert(tank.health.hp_max==1058 and tank.health.dead_lifetime==9 and math.abs(tank.unit.damage_factor-1.595)<.00001)
 tank.health.dead_lifetime=6 step(.1)
 assert(tank.health.dead_lifetime==6,"faster native revive")
 local fighter,enemy=stage_pair("hero_connor",491)
 fighter.hero.skills={skill_a={level=3}}
 fighter.health.hp=40
 step(.05)
 local slow=M.rate(fighter)
 apply(enemy,fighter,4) step(.05)
 assert(M.rate(fighter)==slow,"no free sustain on damage alone")
 apply(fighter,enemy,4) step(.05)
 assert(M.rate(fighter)>=13 and M.rate(fighter)<=14,"low-health counterattack")
 fighter.health.hp=170 step(.1)
 assert(M.rate(fighter)<2,"bonus tapers off")
 fighter.health.hp=35 step(1.85)
 assert(M.rate(fighter)==slow,"no stale effects")
 assert(R.roster[fighter].healed==2 and R.roster[fighter].peak==14,"healing totals")
 -- Verify the long shot bonus is lost while under fire and cannot proc at point blank.
 local gunner,foe=stage_pair("hero_bolin",630)
 gunner.health.hp=80 step(.1)
 apply(gunner,foe,12) step(.1)
 assert(M.rate(gunner)==.8,"safe shot")
 apply(foe,gunner,12) step(.1)
 assert(M.rate(gunner)==.4,"under fire")
 foe.pos.x=480 apply(gunner,foe,12) step(.1)
 assert(M.rate(gunner)==.4,"point blank")
end
do
 local wall,enemy=stage_pair("hero_malik",489)
 wall.health.hp=30 step(.12) assert(wall.nav_rally.new)
 arrive(wall) enemy.pos.x=573
 step(.31) assert(not wall.nav_rally.new,"disengage before returning")
 step(2.2)
 assert(wall.health.hp/wall.health.hp_max<.27 and not wall.nav_rally.new,"wall returned at critical HP")
 step(10) assert(wall.health.hp/wall.health.hp_max>.35 and wall.nav_rally.new,"wall stuck recovering")
end
-- A replacement entity for a fallen hero keeps the battle career once.
a,f=stage_pair("hero_gerald",489)
a.unit.damage_factor=1
step(.11)
apply(a,f,240) apply(a,f,260) step(.1)
check(R.roster[a].rank==1,"rank before replacement")
a.health.dead=true step(.1)
local revived=actor("hero_gerald")
revived.unit.damage_factor=1
s.entities[1]=revived
step(.12)
check(R.roster[revived].rank==1 and math.abs(revived.unit.damage_factor-.9734*1.0603)<.00001,"replacement entity lost veteran rank")
local clone=actor("hero_gerald")
clone.id=3 clone.is_clone=true clone.unit.damage_factor=1
s.entities[3]=clone step(.1)
check(not R.roster[clone] and clone.unit.damage_factor==1 and not clone.nav_rally.new,"clone should not borrow rank")
-- Wounded ranged hero en route must cancel instead of repeating the same order.
a,f=stage_pair("hero_bolin",750)
local oldP=package.loaded.path_db
package.loaded.path_db=P
a.pos=v(100,360) a.nav_rally.center=a.pos lane(f,110)
step(.11)
check(a.nav_rally.new,"start transfer")
local issued=a.nav_rally.pos
a.pos=v(440,360) a.nav_rally.new=false a.motion.arrived=false a.health.hp=15
step(.24)
check(a.nav_rally.new and gap(a.nav_rally.pos,issued)>24 and gap(a.nav_rally.pos,a.pos)<2,"unsafe transfer repeated")
package.loaded.path_db=oldP
a,f=stage_pair("hero_illiana",580)
f.ranged={attacks={{max_range=150,min_range=60}}}
local missile={id=3,bullet={source_id=f.id,target_id=a.id}}
s.entities[3]=missile
step(.12)
apply(missile,a,12)
check(R.roster[a].taken==12 and R.roster[a].attacker==f,"identify shooter through projectile")
local fs=love.filesystem
local data={}
love.filesystem={isFile=function(n)return data[n]~=nil end,write=function(n,b)data[n]=b return true end,
 append=function(n,b)data[n]=data[n]..b return true end,read=function(n,len)return data[n]:sub(1,len)end}
a,f=stage_pair("hero_bolin",490)
step(.11) apply(a,f,50) apply(f,a,15) step(2)
local journal="Genesis-AI.log"
local lines=data[journal]
check(lines:find("battle") and lines:find("hurt") and lines:find("hit") and lines:find("to="),"decision log")
R.trace.size=768*1024
s.lives=17 step(2.1)
check(data["Genesis-AI.previous.log"]==lines and data[journal]:find("lives"),"rotate journal")
s.game_over=true step(.1)
check(data[journal]:find("end"),"flush at end")
love.filesystem=fs
s=battle()
print("Defense, ranged pressure, veterancy, recovery and replay journal",count)
end

do
 local function entry(tier,cap,hp,isBoss)
  local st=battle()
  st.level_difficulty=tier
  local u={id=1,template_name="hostile",enemy={boss=isBoss},health={hp=hp,hp_max=cap}}
  st.entities={u} s=st step(.05)
  return u
 end
 -- Replay native troll pulses and cap only external healing.
 for id,values in pairs({troll_warrior={133,3,7.5},troll_champion={498,4,10},
    troll_pathfinder={133,3,6.9},troll_crusher={1600,10,26.4},troll_chieftain={1500,8,19.2},
    troll_warrior_landing={133,3,7.5},troll_champion_jumper_stage_09={498,4,10},troll_glider={80,0,.6}}) do
    for _,fps in ipairs({30,200}) do
        s=battle()
        local e={id=1,template_name="enemy_"..id,enemy={},health={hp=38,hp_max=values[1]}}
        s.entities={e}
        for i=1,10*fps do
            if i%(fps/2)==0 then e.health.hp=e.health.hp+values[2] end
            step(1/fps)
            assert(M.rate(e)==values[3],id.." wrong displayed rate")
        end
        assert(e.health.hp==38+math.floor(10*values[3]+.0001),id.." duplicate or missing HP "..e.health.hp)
        assert(R.recovery[e].spent==0,id.." trait consumed a spell charge")
        e.health.hp=e.health.hp_max step(.05)
        assert(M.rate(e)==values[3] and R.recovery[e].spent>0,id.." external heal suppressed trait")
    end
 end
 local u=entry(4,200,100,false)
 u.health.hp=200 step(.1)
 assert(u.health.hp<=150 and u.health.hp>100,"stacked heals need a shared recipient limit")
 assert(M.rate(u)==0,"passive heal overlaps a cast")
 local hp=u.health.hp
 step(2)
 assert(u.health.hp==hp,"passive suppression")
 step(1.1) assert(M.rate(u)>0,"suppression must end")
 local shield=entry(4,200,100,false)
 shield.health.ignore_damage=true shield.health.hp=200 step(.1)
 assert(shield.health.hp==200,"protected transition")
 shield.health.ignore_damage=false shield.health.hp_max=500 shield.health.hp=500 step(.1)
 assert(shield.health.hp==500,"scripted phase")
 local ally={soldier={},health={hp=100,hp_max=200}}
 s.entities[2]=ally step(.1)
 ally.health.hp=200 step(.1)
 assert(ally.health.hp==200,"friendly spell healing")
 local mixed=entry(4,200,120,false)
 s.damage_queue={{source_id=27,target_id=1,damage_applied=80}}
 mixed.health.hp=160 step(.1)
 assert(mixed.health.hp<=90,"same tick damage and healing")
 s.damage_queue={} step(.1)
 assert(mixed.health.hp<=90 and mixed.health.hp>=40,"damage applied once")
 local ordinary=entry(2,200,110,false)
 ordinary.health.hp=126 step(.15)
 assert(ordinary.health.hp==126,"small heals must survive")
 local clock=entry(2,200,140,false)
 for k=1,90 do
  s.damage_queue={{source_id=27,target_id=1,damage_applied=2}}
  clock.health.hp=math.max(1,clock.health.hp-2)
  if k%4==0 then clock.health.hp=math.min(200,clock.health.hp+140)end
  step(1)
 end
 assert(clock.health.hp<60 and M.rate(clock)==0,"repeat heals must wear out")
 print("Stacking, phase, simultaneous damage and ally safeguards OK")
end

-- A repeatable timing model, not an engine playthrough. Same hero and pursuer
-- with and without footwork. Only count impacts after a completed windup.
do
 local count=0
 for name,p in pairs(AI.guests) do
    local h,f=stage_pair(p.reach and "hero_illiana" or "hero_gerald",490)
    h.template_name=name h.unit.damage_factor=1 h.health.hp=20
    h.ui={can_click=false}
    step(.12) assert(not h.nav_rally.new,"scripted guest protected")
    h.ui.can_click=true step(.2)
    assert(h.nav_rally.new and gap(h.nav_rally.pos,f.pos)>80,"guest disengage")
    local rate=M.rate(h)
    assert(rate>0)
    for i=1,12 do
        s.damage_queue={{source_id=1,target_id=2,damage_applied=320}}
        R.pack.service.damage(R,s)
    end
    step(.15)
    assert(R.roster[h].rank==5 and M.rate(h)>rate and math.abs(h.unit.damage_factor-1.35)<.00001,"guest progression")
    count=count+1
 end
 assert(count==5)
 print("Scripted allied variants",count)
end
local function duel(id,enabled)
 local a,f=stage_pair(id,489)
 local data=stats.heroes[id]
 local info=data.basic_ranged or data.basic_attack or data.basic_melee
 local attack=a.ranged and a.ranged.attacks[1] or a.melee.attacks[1]
 local radius=attack.max_range or 44
 local inner=attack.min_range or 0
 local speed=data.speed
 local cd=tonumber(info.cooldown) or 1.5
 a.motion.max_speed=speed
 attack.cooldown=cd
 if a.ranged then f.pos.x=560 end
 local count,hits,swings,steps=0,0,0,0
 local nextOwn,nextFoe,release,counter=0,.22,nil,nil
 local function toward(origin,dest,len)
    local dist=gap(origin,dest)
    local factor=math.min(1,len/math.max(.01,dist))
    origin.x=origin.x+(dest.x-origin.x)*factor
    origin.y=origin.y+(dest.y-origin.y)*factor
 end
 for frame=1,400 do
    local stamp=frame*.05
    local dt=.05
    if a.nav_rally.new then
        a.motion.arrived=false
        a.nav_rally.new=false
        steps=steps+1
        release=nil
    end
    if not a.motion.arrived then
        toward(a.pos,a.nav_rally.pos,(a.motion.max_speed or speed)*dt)
        if gap(a.pos,a.nav_rally.pos)<.5 then arrive(a) end
    end
    local d=gap(a.pos,f.pos)
    if d>28 and not counter then toward(f.pos,a.pos,dt*14) end
    d=gap(a.pos,f.pos)
    if d<=42 and stamp>=nextFoe and not counter then
        counter=stamp+.55
        nextFoe=stamp+1.85
        swings=swings+1
    end
    if counter and stamp>=counter then
        if d<=43 then hits=hits+1 f.melee.attacks[1].ts=counter-.55 end
        counter=nil
    end
    if a.motion.arrived and d<=radius and d>=inner and stamp>=nextOwn and not release then
        attack.ts=stamp
        nextOwn=stamp+cd
        release=stamp+(attack.shoot_time or attack.hit_time)
    end
    if release and stamp>=release then
        if a.ranged or d<=radius+3 then count=count+1 end
        release=nil
    end
    if enabled then step(dt) else s.tick_ts=stamp end
    assert(not R.tactic_error,R.tactic_error)
 end
 return count,hits,steps
end
local blows,taken,baseBlows,baseHits=0,0,0,0
local measurements={}
for id in pairs(AI.profiles) do
 local n,h,k=duel(id,true)
 local base,hit=duel(id,false)
 if id=="hero_malik" then
    assert(n>=base and h<hit and k<=24,"free Malik duel lost damage or evasion")
 elseif id=="hero_connor" then
    assert(n>=base and h<=hit and k==0,"Connor must maintain DPS in a safe duel")
 else
    assert(n>0 and h<=hit and k>0 and k<=40,id.." movement model")
 end
 if AI.profiles[id].reach then assert(n>=base and h<hit,id.." standoff model") end
 blows,taken,baseBlows,baseHits=blows+n,taken+h,baseBlows+base,baseHits+hit
 measurements[#measurements+1]=id.." "..n.."/"..base.." hits received "..h.."/"..hit.." moves "..k
end
table.sort(measurements)
for _,line in ipairs(measurements) do print(line) end
assert(taken<baseHits and blows>baseBlows)
print("Model totals",blows,baseBlows,taken,baseHits)
do
 local meter=R.pack.meter
 local A=R.pack.service
 local hero,foe=stage_pair("hero_connor",500)
 local function tower(id,level,site)
    local u={id=id,template_name="tower_knights_"..level,tower={type="knights",level=level,holder_id=site},ui={can_select=true,can_click=true}}
    s.entities[id]=u
    return u
 end
 local t=tower(3,3,33)
 s.entities[4]={id=4,soldier={tower_id=3}}
 s.entities[5]={id=5,bullet={source_id=4}}
 s.entities[6]={id=6,modifier={source_id=5}}
 s.entities[7]={id=7,aura={source_id=hero.id}}
 s.entities[8]={id=8,reinforcement=true}
 step(.1)
 local function strike(id,amount,owner)
    s.damage_queue={{source_id=id,target_id=2,damage_applied=amount,xp_dest_id=owner}}
    A.damage(R,s) A.damage(R,s)
 end
 strike(3,10) strike(4,20) strike(5,30) strike(6,40)
 strike(7,12) strike(8,999) strike(5,7,3)
 assert(meter.read(R,t)==107 and meter.read(R,hero)==12 and R.roster[hero].done==12)
 s.entities[5]=nil
 strike(5,13)
 local total,dps=meter.read(R,t)
 assert(total==120 and dps==120,"projectile attribution")
 t.tower.upgrade_to="tower_knights_4"
 s.entities[3]=nil
 t=tower(9,4,33)
 step(.36)
 assert(meter.read(R,t)==120,"upgrade lost damage")
 s.damage_queue={{source_id=hero.id,target_id=2},{source_id=t.id,target_id=2}}
 foe.health.hp=50
 A.snapshot(R,s)
 for _,d in ipairs(s.damage_queue) do d.damage_applied=40 end
 foe.health.hp=0
 A.damage(R,s)
 assert(meter.read(R,t)==130 and meter.read(R,hero)==52 and R.roster[hero].kills==0,"overkill or duplicate kill")
 foe.health.hp=200
 s.tick_ts=11
 local more=tower(10,4,34)
 strike(10,96)
 for i=11,13 do tower(i,1,30+i) strike(i,15+i) end
 A.tick(R,s)
 total,dps=meter.read(R,t)
 assert(total==130 and math.abs(dps-130/1.36)<1e-5 and R.meter.top[1].unit==t and R.meter.top[2].unit==more and #R.meter.top==5,
     "Sort by damage, never by DPS")
 local win={size={x=1834,y=768},origin={x=5,y=8},screen_to_view=function(_,x,y)return x,y end}
 local picked
 local fake={window=win,mode=1993,c_select_tower=function(ctx,e) assert(ctx.entity==e) picked=e end,
             c_select_hero=function(ctx) assert(ctx.hero_id==hero.id) picked=ctx.entity end}
 local function mouse(f,...) f(...) end
 local function click(i) return meter.click(R,fake,1760,8+76+22*i+10,1,mouse) end
 assert(click(1) and picked==t)
 assert(click(2) and picked==more)
 assert(click(3) and picked==hero)
 local events=0
 local function pass()events=events+1 end
 fake.mousepressed,fake.mousereleased,fake.keypressed=pass,pass,pass
 local stub={game_gui=fake,store=s}
 local old=package.loaded["klove.input_state_machine"]
 package.loaded["klove.input_state_machine"]={last_input="keyboard"}
 win._damage_table=true
 up(stage,"bind_battle")(stub)
 fake:mousepressed(1760,116,1,false)
 fake:mousereleased(1760,116,1,false)
 assert(events==0 and picked==t and package.loaded["klove.input_state_machine"].last_input=="keyboard")
 fake:mousepressed(500,500,1,false)
 fake:mousereleased(500,500,1,false)
 assert(events==2,"ordinary clicks must pass through")
 package.loaded["klove.input_state_machine"]=old
 assert(click(0) and not click(1) and click(0))
 assert(not meter.click(R,fake,240,240,1,mouse))
 s.paused=true assert(not click(1)) s.paused=false
 local values={}
 local graphics={setFont=function()end,setColor=function()end,rectangle=function()end,
     print=function(str,x,y,_,sx,sy) assert(x==x and y==y and sx>0 and sy>0) values[str]=true end}
 local font={getWidth=function(_,s)return 19*#s end,getHeight=function()return 40 end}
 for _,width in ipairs({1024,1366,1834}) do
    win.size.x=width
    meter.draw(R,fake,graphics,font,true)
    meter.draw(R,fake,graphics,font,false)
 end
 local bar={size={x=390}}
 meter.tab(R,bar,graphics,font,t,true)
 meter.tab(R,bar,graphics,font,hero,true)
 assert(values["DPS  95,6"] and values["УРОН  130"] and values["УРОН  52"] and values["УРОН ЗА БОЙ"])
 local oldGraphics,oldFont=love.graphics,package.loaded["klove.font_db"]
 local frames=0
 fake.layer_gui={}
 win.draw_child=function()end
 win.draw=function(self)frames=frames+1 self:draw_child(fake.layer_gui) end
 win._damage_table=nil
 graphics.push=function()end graphics.pop=graphics.push graphics.origin=graphics.push
 graphics.setScissor=graphics.push graphics.setShader=graphics.push
 graphics.getDimensions=function()return 3440,1440 end
 love.graphics=graphics
 package.loaded["klove.font_db"]={f=function()return font end}
 fake.locale_at_requirement="ru"
 meter.bind(R,fake)
 values={} win:draw()
 assert(frames==1 and values["УРОН ЗА БОЙ"] and R.meter.painted==5,"board did not paint on the root")
 assert(fake:keypressed("tab",false) and R.meter.hidden)
 values={} win:draw()
 assert(not next(values) and not meter.click(R,fake,3280,200,1,mouse))
 assert(fake:keypressed("tab",true) and R.meter.hidden)
 assert(fake:keypressed("tab",false) and not R.meter.hidden)
 win:draw()
 assert(values["УРОН ЗА БОЙ"] and meter.click(R,fake,3280,200,1,mouse))
 love.graphics,package.loaded["klove.font_db"]=oldGraphics,oldFont
 local _,activeDps,seconds=meter.read(R,t)
 s.tick_ts=111
 strike(9,30)
 local _,after,elapsed=meter.read(R,t)
 assert(math.abs(seconds-1.36)<1e-5 and math.abs(elapsed-2.36)<1e-5 and math.abs(after-160/2.36)<1e-5,"idle time diluted DPS")
 t.tower.sell=true
 s.entities[t.id]=nil
 local rebuilt=tower(14,1,33)
 step(.3)
 assert(meter.read(R,rebuilt)==0 and R.meter.top[1].unit==more)
 s=battle()
 assert(#R.meter.top==0 and meter.read(R,t)==0)
 local freshHero=stage_pair("hero_bolin",510) step(.1)
 assert(#R.meter.top==1 and R.meter.top[1].total==0 and not R.meter.hidden,"missing zero row")
 local dalia=stage_pair("hero_princess",510)
 dalia.health.hp,dalia.health.hp_max,dalia.hero.level=230,230,5
 dalia.unit.damage_factor=1
 step(.1)
 local v=R.roster[dalia]
 v.rank=1 step(.1)
 assert(v.bonus==31 and dalia.health.hp_max==261 and v.dmg>.92 and v.haste>.05)
 local reserveX,regenX
 graphics.print=function(txt,x,y,_,sx)
   if txt=="+31" then
      assert(x>=117 and x+font:getWidth(txt)*sx<=137 and y>35 and y<52)
      reserveX=x
   elseif txt:find(",",1,true) and x<170 then regenX=x end
 end
 R.pack.panel.draw(R,bar,{selected_entity=dalia},graphics,font,dalia,true)
 assert(reserveX and regenX and regenX>reserveX+18,"HP bonus collides with regeneration")
 v.rank=5 step(.1)
 assert(v.bonus==147 and dalia.health.hp_max==377 and math.abs(v.dmg-1.562)<.0001 and math.abs(v.haste-.27)<.0001)
 print("Battle damage, attribution, active DPS, Tab, upgrades, overkill, top five, selection and reset OK")
end
