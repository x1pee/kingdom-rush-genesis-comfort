-- Repro for rank IX, an externally modified step and lost attack windups.
do
 local h,u=stage_pair("hero_bolin",640)
 h.motion.max_speed=60
 step(.1)
 local v=R.roster[h]
 v.rank=9
 for i=1,170 do
    -- Re-expose a changed motion value as slow/frenzy effects come and go.
    h.motion.max_speed=h.motion.max_speed+1e-6
    step(.12)
 end
 assert(h.motion.max_speed<=60,"speed compounded "..h.motion.max_speed)
 h.motion.max_speed=136559935 step(.1)
 assert(h.motion.max_speed==52,"repair runaway marksman")
 h.motion.max_speed=33 step(.1)
 assert(h.motion.max_speed==33,"do not erase slows")
 local tank,foe=stage_pair("hero_malik",483)
 tank.hero.level=4 tank.health.hp_max=290 tank.health.hp=290
 tank.motion.max_speed=60 tank.soldier.target_id=foe.id
 step(.12)
 local m=R.roster[tank]
 m.rank=9 step(.12)
 tank.health.hp=46
 step(.15)
 local low=M.rate(tank)
 assert(low>=6 and tank.motion.max_speed<100,"rank IX sustain")
 local timed={animation="stun",cast_time=1,cooldown=20,ts=s.tick_ts}
 tank.timed_attacks={list={timed}}
 tank.render={sprites={{name="stun",ts=s.tick_ts}}}
 tank.nav_rally.new=false tank.motion.arrived=true
 local threat=R.pack.strike.danger
 R.pack.strike.danger=function()return foe,55,.21 end
 for i=1,6 do step(.1) assert(not tank.nav_rally.new,"cancelled a live cast") end
 R.pack.strike.danger=threat
 assert(tank.render.sprites[1].ts<timed.ts and timed.cast_time<1,"cast animation did not advance")
 tank.render.sprites[1].name="idle"
 tank.motion.max_speed=751
 step(.65)
 assert(tank.motion.max_speed<100,"repair runaway tank")
 print("Runaway speed, injured tank and protected cast OK")
end
do
 local tempo=assert(R.pack.tempo)
 local function near(x,y) return math.abs(x-y)<1e-6 end
 for name in pairs(AI.profiles) do
    local h,u=stage_pair(name,680)
    local skill={ts=-30,cooldown=18,cast_time=.7,shoot_time=.6,throw_time=.75,animation="skill_2"}
    local basic=h.melee.attacks[1]
    h.timed_attacks={list={skill}}
    h.render={sprites={{name="idle",ts=0}}}
    h.motion.max_speed=stats.heroes[name].speed
    step(.1)
    local v=R.roster[h]
    local prev=.7
    local hp5,rate5
    for rank=1,10 do
        v.rank=rank
        step(.15)
        assert(skill.cast_time<prev and skill.cast_time>=.7*.55 and skill.ts==-30,name.." cast rank "..rank)
        assert(near(skill.throw_time/.75,skill.cast_time/.7) and near(skill.shoot_time/.6,skill.cast_time/.7))
        assert(basic.hit_time==.25 and h.render.sprites[1].ts==0,"basic or idle changed")
        prev=skill.cast_time
        if rank==5 then hp5=h.health.hp_max rate5=M.rate(h) end
    end
    for i=1,30 do step(.11) end
    assert(near(skill.cast_time,prev) and h.health.hp_max>=hp5*1.43 and h.health.hp_max<=hp5*1.57,name.." stack or HP")
    assert(M.rate(h)>rate5,name.." healing")
 end
 for _,fps in ipairs({30,200}) do
    local gun={template_name="hero_bolin",ranged={attacks={{basic_attack=true,animation="shoot",shoot_time=.5}}},
        timed_attacks={list={{animation="mortarskill",min_targets=1,shoot_time=.5,cooldown=12,ts=1},
            {animations={"mine_1","mine_2"},throw_time=.75,ts=1},{shoot_time=.9,animation="powershoot"}}},
        render={sprites={{name="mortarskill",ts=1},{name="shoot",ts=1}}}}
    local record={castCut=.36}
    for i=1,fps/2 do
        tempo.hero(gun,record,1+i/fps)
        tempo.hero(gun,record,1+i/fps)
    end
    local a,b,c=unpack(gun.timed_attacks.list)
    assert(a.min_targets==2 and near(a.shoot_time,.32) and near(b.throw_time,.48) and c.shoot_time==.9)
    assert(record.casting and near(gun.render.sprites[1].ts,1-.5*.36/.64),"animation missed or counted twice")
    assert(gun.ranged.attacks[1].shoot_time==.5 and gun.render.sprites[2].ts==1 and a.cooldown==12 and a.ts==1)
 end
 local count=0
 for kind,slots in pairs(tempo.towers) do
    for slot,power in pairs(slots) do
        local skill={ts=1,cast_time=.8,shoot_time=.7,animation="secondary",cooldown=13}
        local basic={shoot_time=.3,animation="attack"}
        local e={id=5,tower={type=kind,level=4},powers={},attacks={list={basic}},timed_attacks={list={}},
            render={sprites={{name="secondary",ts=1},{name="attack",ts=1}}}}
        e.powers["skill_"..power]={level=0}
        local list=slot>0 and e.attacks.list or e.timed_attacks.list
        list[math.abs(slot)]=skill
        for lv=0,3 do
            e.powers["skill_"..power].level=lv
            e.render.sprites[1].ts=1+lv
            for i=1,4 do tempo.tower(e,1+lv+i*.03) end
            local factor=({1,.90,.85,.80})[lv+1]
            assert(near(skill.cast_time,.8*factor) and near(skill.shoot_time,.7*factor),kind..slot)
            assert(near(e.render.sprites[1].ts,1+lv-.12*(1/factor-1)),kind.." sprite")
            assert(basic.shoot_time==.3 and e.render.sprites[2].ts==1 and skill.cooldown==13 and skill.ts==1)
            count=count+1
        end
    end
 end
 assert(count>=68)
 print("Hero cast steps / tower timing cases",150,count)
end
