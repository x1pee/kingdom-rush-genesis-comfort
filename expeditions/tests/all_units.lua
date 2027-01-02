-- Unlocked balance data and disposable entities, no user save or game window.
do
 local panel=R.pack.panel
 local heroes,skills,towers,prices=0,0,0,0
 for name,spec in pairs(stats.heroes) do
    if spec.hp_max then
        local h,f=stage_pair(name,560)
        h.unit.damage_factor=1
        h.hero.skills={}
        h.timed_attacks={list={}}
        local basic=h.ranged and h.ranged.attacks[1] or h.melee.attacks[1]
        local data=spec.basic_ranged or spec.basic_attack or spec.basic_melee
        basic.cooldown=tonumber(data.cooldown) or basic.cooldown or 1.5
        local baseCD=basic.cooldown
        local range=basic.max_range
        for _,id in ipairs({"skill_a","skill_b","skill_c","ultimate"}) do
            local x=assert(spec[id],name..id)
            h.hero.skills[id]={level=3,disabled=false}
            local act={cooldown=tonumber(x.cooldown),max_range=tonumber(x.max_range),ultimate=id=="ultimate",ts=-30}
            h.timed_attacks.list[#h.timed_attacks.list+1]=act
            skills=skills+1
        end
        s.wave_group_total=15
        s.wave_group_number=1
        step(.11)
        local before=h.health.hp_max
        local v=R.roster[h]
        v.xp=10000
        local levels={1,1,2,2,2,3,3,3,4,4,4,5,7,9,10}
        local atFive
        h.motion.max_speed=spec.speed
        if name=="hero_osnir" then h.antler_slam={cooldown_min=4,cooldown_max=8} end
        for wave=1,15 do
            s.wave_group_number=wave
            step(.11)
            local read=panel.data(R,h)
            assert(read.rank==levels[wave],name.." early or late promotion")
            assert(read.bonus==h.health.hp_max-before and read.bonus>0,name.." reserve")
            assert(read.speed and math.abs(read.speed-1/basic.cooldown)<1e-6,name.." attack clock")
            assert(read.heal==M.rate(h) and read.haste>0 and read.speed>1/baseCD,name)
            if wave==12 then
                atFive={hp=read.bonus,cd=basic.cooldown,skill=v.hasteSkill}
            elseif wave==15 then
                assert(read.bonus>atFive.hp and v.hasteSkill>atFive.skill and v.signature>1.5,name)
                assert(basic.cooldown<atFive.cd and h.motion.max_speed<=v.walk*1.16+.001 and (not AI.profiles[name].reach or v.walk<=spec.speed),name.." capstone")
                assert(select(1,R.pack.service.progress(R,h))==10)
            end
            if range then assert(read.range>range and read.range==basic.max_range,name.." reach") end
        end
        for i,id in ipairs({"skill_a","skill_b","skill_c","ultimate"}) do
            local cd=tonumber(spec[id].cooldown)
            local act=h.timed_attacks.list[i]
            if cd and cd>=2 and cd<=45 and i~=4 then
                assert(math.abs(act.cooldown-math.max(1.5,cd*(1-v.hasteSkill)))<.00001,name..id)
            else assert(act.cooldown==cd,name.." special clock") end
        end
        if h.antler_slam then
            assert(math.abs(h.antler_slam.cooldown_min-4*(1-v.hasteSkill))<.001)
            assert(math.abs(h.antler_slam.cooldown_max-8*(1-v.hasteSkill))<.001)
        end
        local prior=basic.cooldown
        step(.4) step(.4)
        assert(basic.cooldown==prior and not R.tactic_error,"repeat update")
        assert(AI.profile(h) and v.dmg>1,name)
        heroes=heroes+1
    end
 end
 for _,n in ipairs({1,6,10,12,15,20}) do
    for difficulty=1,4 do
        local h=stage_pair("hero_bolin",650)
        s.level_difficulty=difficulty s.wave_group_total=n
        step(.11) R.roster[h].xp=100000
        for wave=1,n do
            s.wave_group_number=wave step(.11)
            assert((R.roster[h].rank>=5)==(wave>=math.ceil(n*.8)),n)
            assert((R.roster[h].rank==10)==(wave>=math.ceil(n*.97)),n)
        end
    end
 end
 local rich={tick_ts=0,entities={},player_gold=5000,wave_group_number=1,wave_group_total=15}
 game.store=rich begin(game) s=rich
 local h=actor("hero_bolin") s.entities={h} step(.11)
 R.roster[h].xp=1200 step(.11)
 assert(R.roster[h].rank==5,"rich start")
 for id,spec in pairs(stats.towers) do
    if spec.skill_a then
        towers=towers+1
        for _,slot in ipairs({"skill_a","skill_b","skill_c"}) do
            local skill=assert(spec[slot])
            for rank,cost in ipairs(skill.price) do
                local st={tick_ts=0,entities={}}
                for i=1,4 do
                    local t={id=i,tower={type=id,level=4},powers={}}
                    t.powers[slot]={level=rank-1,price=skill.price}
                    st.entities[i]=t
                end
                for i=1,4 do
                    st.tick_ts=st.tick_ts+1
                    R.pack.discount.tick({},st)
                    local power=st.entities[i].powers[slot]
                    assert(power.price[rank]==math.ceil(cost/2^math.min(2,i-1)),id..slot)
                    assert(skill.price[rank]==cost,"shared prices mutated")
                    power.level=rank
                end
                st.entities[1]=nil st.entities[2]=nil
                st.entities[4].powers[slot].level=rank-1
                R.pack.discount.tick({},st)
                assert(st.entities[4].powers[slot].price[rank]==math.ceil(cost/2),"sale restores price")
                prices=prices+1
            end
        end
    end
 end
 assert(heroes==15 and skills==60 and towers>=15 and prices>=130)
 print("Unlocked roster, skill slots, towers, prices",heroes,skills,towers,prices)
end
do
 local db=package.loaded.entity_db
 local prev=db.create_entity
 db.create_entity=function(_,t) assert(t=="damage") return {damage_result=0} end
 local strike=R.pack.strike
 local function swing(mode)
    local h,f=stage_pair("hero_zefira",490)
    f.enemy.blockers={1}
    h.soldier.target_id=2
    local a=f.melee.attacks[1]
    a.ts=1 a.damage_min=24 a.damage_max=24
    s.tick_ts=1 s.damage_queue={}
    strike.before(R,s)
    assert(R.swings[f])
    s.tick_ts=1.23
    if mode=="auto" then
        gui:update() assert(h.nav_rally.new and not R.tactic_error,"no timed dodge")
    else AI.manual(h,false,1) end
    f.enemy.blockers={} h.soldier.target_id=nil
    h.motion.arrived=false
    s.tick_ts=1.30 strike.before(R,s)
    if mode=="far" or mode=="auto" then h.pos.x=410 end
    if mode=="native" then s.damage_queue={{source_id=2,target_id=1,value=24}} end
    if mode=="stun" then f.unit.is_stunned=true end
    s.tick_ts=1.36 strike.before(R,s) strike.before(R,s)
    if mode=="near" or mode=="native" then
        assert(#s.damage_queue==1 and s.damage_queue[1].value==24,"lost or duplicated hit")
    else assert(#s.damage_queue==0,mode) end
 end
 for _,mode in ipairs({"far","near","native","stun","auto"}) do swing(mode) end
 local h,f=stage_pair("hero_zefira",490)
 h.motion.arrived=false
 local a=f.melee.attacks[1] a.damage_min=10 a.damage_max=10
 s.damage_queue={} s.tick_ts=1 strike.before(R,s)
 s.tick_ts=1.4 strike.before(R,s) assert(#s.damage_queue==1,"free pass")
 s.tick_ts=1.9 strike.before(R,s) assert(#s.damage_queue==1 and not R.swings[f],"double swing")
 db.create_entity=prev
 print("Moving targets, timing, duplicate, stun, automatic sidestep and cooldown OK")
end
