-- Synthetic unit tests. Run via report.py, no game startup or player profile.
F_FRIEND,F_ENEMY,F_FLYING,DAMAGE_PHYSICAL=1024,2048,128,2
package.loaded.entity_db={create_entity=function(_,kind) assert(kind=="damage") return {} end}
local m=load_module()
local R={}
m.install(R)
local world, game, id
local function reset()
    R.healing_factor=nil
    world={tick_ts=0,entities={},damage_queue={}}
    game={store=world}
    m.start(R,game)
    id=0
end
local function add(kind, x, hp)
    id=id+1
    local e={id=id,template_name=kind,health={hp=hp or 500,hp_max=1000},unit={},
        pos={x=x or 0,y=0},soldier={},regen={},vis={flags=F_FRIEND}}
    if kind:find("^hero_") then e.hero={level=10} end
    if kind=="enemy" then e.soldier=nil e.enemy={} e.vis.flags=F_ENEMY end
    world.entities[id]=e
    return e
end
local function advance(seconds,dt)
    dt=dt or .25
    for i=1,math.floor(seconds/dt+.5) do
        if not world.paused then world.tick_ts=world.tick_ts+dt end
        m.tick(R,game,dt)
    end
end
local function battle(kind)
    reset()
    local h=add(kind)
    local enemy=add("enemy",30)
    enemy.health.hp_max=2000
    h.soldier.target_id=enemy.id
    return h, enemy
end
local function check(actual,expected)
    assert(actual==expected, tostring(actual).." expected "..tostring(expected))
end
local count=0
for name,rate in pairs(m.rates) do
    count=count+1
    local hero,enemy=battle(name)
    assert(m.is_ally(hero) and not m.is_ally(enemy))
    advance(10,1/60)
    assert(hero.health.hp>=500+math.floor(100*rate) and hero.health.hp<650, name)
    check(enemy.health.hp,500)
    local prev=hero.health.hp
    world.paused=true
    advance(10)
    check(hero.health.hp,prev)
    world.paused=false
    hero.health.hp=0
    advance(2)
    check(hero.health.hp,0)
    hero.health.dead=true
    hero.health.hp=1
    advance(1)
    check(hero.health.hp,1)
end
check(count,15)
local ally, enemy=battle("soldier")
local tower=add("tower")
tower.tower={}
tower.soldier.target_id=enemy.id
local bad=add("enemy")
bad.soldier={target_id=enemy.id}
local hostile=add("traitor")
hostile.vis.flags=F_ENEMY
hostile.soldier.target_id=enemy.id
local prop=add("prop")
prop.unit=nil
prop.soldier=nil
assert(not m.is_ally(tower) and not m.is_ally(bad) and not m.is_ally(hostile) and not m.is_ally(prop))
advance(10)
check(tower.health.hp,500)
check(bad.health.hp,500)
check(hostile.health.hp,500)
check(prop.health.hp,500)
check(ally.health.hp,582)
ally.soldier.target_id=nil
advance(4)
local prev=ally.health.hp
advance(10)
check(ally.health.hp,prev)
ally.health.hp=300
advance(2)
check(ally.health.hp,316)
ally.health.hp=999
advance(1)
check(ally.health.hp,1000)
reset()
local shooter=add("archer")
shooter.soldier.tower_id=2
shooter.ranged={attacks={{ts=0}}}
advance(5)
check(shooter.health.hp,500)
shooter.ranged.attacks[1].ts=world.tick_ts
advance(2)
check(shooter.health.hp,511)
local pet=add("summoned")
pet.soldier=nil
assert(m.is_ally(pet))
advance(.25)
pet.regen.last_hit_ts=world.tick_ts
advance(1)
check(pet.health.hp,508)
local tank,mob=battle("hero_gerald")
local recruit=add("recruit",50)
recruit.soldier.target_id=mob.id
recruit.reinforcement={}
advance(10)
check(tank.health.hp,550)
check(recruit.health.hp,635)
R.healing_factor=function() return 0 end
advance(2)
check(tank.health.hp,550)
R.healing_factor=function() return 99 end
advance(2)
check(recruit.health.hp,685)
local c=battle("hero_connor")
c.health.hp=390
advance(8)
assert(c.health.hp>400 and c.health.hp<480)
local rate,active,restored=m.recovery(c)
assert(rate==5.5 and active and restored==c.health.hp-390)
for _,name in ipairs({"hero_stage_extra","hero_mod_5","forge","fern","gale","rock","jay"}) do
    local h,foe=battle(name)
    if not h.hero then h.expedition_role=name h.reinforcement={} end
    foe.regen.health=10
    advance(4)
    local speed,healing,actual=m.recovery(h)
    assert(healing and speed>0 and actual>0 and h.health.hp==500+actual)
    assert(foe.regen.health==0 and not m.recovery(foe))
end
local my,mob=battle("hero_myriath")
local clone=add("soldier_myriath_clone",50)
clone.soldier.target_id=mob.id
advance(10)
check(my.health.hp,651)
check(clone.health.hp,677)
local h,mob=battle("hero_malik")
advance(10.5)
check(#world.damage_queue,2)
check(world.damage_queue[1].value,36)
check(world.damage_queue[1].damage_type,DAMAGE_PHYSICAL)
check(world.damage_queue[1].source_id,h.id)
check(world.damage_queue[1].target_id,mob.id)
mob.health.ignore_damage=true
advance(10)
check(#world.damage_queue,2)
local princess,mob=battle("hero_princess")
advance(1)
check(#world.damage_queue,0)
princess.health.hp=100
advance(1)
check(#world.damage_queue,1)
princess.health.hp=70
advance(1)
check(#world.damage_queue,1)
local b,mob=battle("hero_bolin")
b.soldier.target_id=nil
b.ranged={attacks={{ts=0}}}
mob.pos.x=110
local guard=add("guard",90)
guard.soldier.target_id=mob.id
advance(.25)
b.ranged.attacks[1].ts=.25
advance(3)
check(#world.damage_queue,1)
check(world.damage_queue[1].value,35)
mob.vis.flags=F_FLYING+F_ENEMY
advance(5)
b.ranged.attacks[1].ts=world.tick_ts
advance(1)
check(#world.damage_queue,1)
for _,group in ipairs({"knights","elven_barrack","miners"}) do
    local member,foe=battle("soldier_"..group)
    local owner=add("tower_"..group)
    owner.tower={type=group}
    member.soldier.tower_id=owner.id
    advance(3)
    local recovery=m.recovery(member)
    assert(math.abs(recovery-(group=="miners" and 7.2 or 10))<.001)
    member.soldier.target_id=nil
    advance(.25)
    assert(math.abs(m.recovery(member)-7.2)<.001)
end
local little,mob=battle("reinforcement")
little.reinforcement={}
little.health.hp_max=40
little.health.hp=20
advance(2)
check(little.health.hp,20)
advance(1)
check(little.health.hp,21)
little.health.hp=40
advance(60)
little.health.hp=1
advance(.25)
check(little.health.hp,1)
print("Synthetic combat checks OK: 15 heroes, allies, rest, pause, caps, ripostes, no revival")

for i,rate in ipairs({.76,1.04,.85,.92}) do
    local h,mob=battle("soldier_reinforcement_base")
    h.reinforcement={} h.expedition_unit=i
    advance(10)
    check(h.health.hp,500+math.floor(100*rate))
    h.pending_removal=true
    local hp=h.health.hp
    advance(10)
    check(h.health.hp,hp)
end
