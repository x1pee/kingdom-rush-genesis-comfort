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
   assert(a.nav_rally.new and gap(a.nav_rally.pos,f.pos)>50,id.." no dodge")
   arrive(a)
   step(1.35)
   assert(a.nav_rally.new and gap(a.nav_rally.pos,f.pos)<50,id.." no return")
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
step(2) assert(not a.nav_rally.new)
AI.manual(a,false)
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

-- A repeatable timing model, not an engine playthrough. Same hero and pursuer
-- with and without footwork. Only count impacts after a completed windup.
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
        toward(a.pos,a.nav_rally.pos,speed*dt)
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
 assert(n>0 and h<=hit and k>0 and k<=40,id.." movement model")
 if AI.profiles[id].reach then assert(n>=base and h<hit,id.." standoff model") end
 blows,taken,baseBlows,baseHits=blows+n,taken+h,baseBlows+base,baseHits+hit
 measurements[#measurements+1]=id.." "..n.."/"..base.." hits received "..h.."/"..hit.." moves "..k
end
table.sort(measurements)
for _,line in ipairs(measurements) do print(line) end
assert(taken<baseHits and blows>baseBlows)
print("Model totals",blows,baseBlows,taken,baseHits)
