local M={}
local bit=require("bit")
local E=require("entity_db")
local vec=require('klua.vector').v
local floor,min,max=math.floor,math.min,math.max
local g=love.graphics
M.roster={
 {key="forge",name="Горн",job="Осадный автомат",hp=206,armor=.2,speed=75,lo=4,hi=7,r=168,delay=2.6,cd=23,
  passive="Снаряд на 20 урона. Каждый третий взрывается в толпе.",skill="Заградогонь",desc="Три залпа по 43 в одну точку. Задержи врага на месте."},
 {key="fern",name="Ива",job="Полевой лекарь",hp=150,armor=.05,speed=103,lo=3,hi=6,r=152,delay=2.2,cd=22,
  passive="Лечит раненого на 14. Если все здоровы, бьёт врага на 12.",skill="Корни жизни",desc="Лечит пятерых на 45. За каждого раненого бьёт врагов рядом сильнее."},
 {key="gale",name="Сивер",job="Грозовой шаман",hp=148,armor=.05,speed=92,lo=4,hi=5,r=156,delay=2.15,cd=19,
  passive="Молния на 13 отскакивает к соседу за 8 урона.",skill="Цепная гроза",desc="До 6 целей по 38. Одиночная цель получает ещё 72."},
 {key="rock",name="Кряж",job="Щитоносец",hp=306,armor=.32,speed=73,lo=7,hi=11,r=78,delay=2.9,cd=26,
  passive="В бою бьёт щитом по трём врагам на 10 урона.",skill="Держать строй",desc="На 6 с закрывает заслоном отряд. Возвращает половину потерь и бьёт в ответ."},
 {key="jay",name="Сойка",job="Охотница",hp=172,armor=.12,speed=137,lo=7,hi=12,r=118,delay=1.6,cd=21,
  passive="Нож на 9 урона. При здоровье ниже трети цели наносит 25.",skill="Чёрная метка",desc="До 3 раненых теряют 44 ОЗ. Гибель за 0,65 с вернёт 8 с."}
}
-- A captain's contract trades a command point for a change in play.
local contracts={
    forge={
        {"Живая наводка","gear","Залпы R следуют за выбранным врагом. Если он пал, обстрел продолжается на месте."},
        {"Мина под пеплом","fire","После третьего залпа R остаётся мина на 10 с. Первый враг подрывает её на 54 урона."}},
    fern={
        {"Терновая нить","leaf","При обычном лечении шипы бьют на 13 ближайшего к пациенту противника."},
        {"Лесной приют","guard","R оставляет на земле рощу. За 6 с она трижды лечит до пяти бойцов на 12."}},
    gale={
        {"Заземление","storm","Если молнии R некуда прыгнуть, она ищет ближайшего раненого союзника и лечит на 33."},
        {"Обратный ток","bolt","После третьего прыжка R возвращается к первой цели и наносит 36 чистого урона."}},
    rock={
        {"Круговая порука","guard","Первый ответный взмах за стойку лечит четверых раненых рядом на 22."},
        {"Громовой щит","storm","Каждый ответный взмах пускает разряд на 16 во врага за пределами щита."}},
    jay={
        {"Второй нож","blade","От раненой цели обычный нож рикошетит в соседа на 12 чистого урона."},
        {"Трофейная кровь","skull","При гибели отмеченной цели Сойка лечит на 42 самого раненого союзника рядом."}}
}
M.contracts=contracts
function M.offers(R,game)
    local a=R.pet
    if not a or a.contract or R.battle.wave_group_number<3 then return {} end
    local list={}
    for i,c in ipairs(contracts[a.card.key]) do
        local choice=i
        list[i]={id="contract_"..a.card.key.."_"..i,title=c[1],icon=c[2],body=c[3],
            owner=a.card.name,take=function()
                if R.pet~=a or a.contract then return false end
                a.contract=choice R.log("contract "..a.card.key.." "..choice) return true
            end}
    end
    return list
end
local function living(e)
    local h=e and e.health
    return h and h.hp>0 and not h.dead and not e.pending_removal
end
local aspect=.86
local function d2(p,q) return (p.x-q.x)^2+((p.y-q.y)/aspect)^2 end
local function point(p) return vec(p.x,p.y) end
local function targets(R,p,r,allies,wounded,weak)
    local ls={}
    for _,e in pairs(R.battle.entities) do
        if e.pos and living(e) and d2(p,e.pos)<=r*r and (not wounded or e.health.hp<e.health.hp_max) then
            local ok
            if allies then ok=R.heroes.is_ally(e)
            elseif e.enemy and not e.health.ignore_damage and e.nav_path then
                local n=e.nav_path
                ok=require("path_db"):is_node_valid(n.pi,n.ni)
            end
            if ok then ls[#ls+1]=e end
        end
    end
    table.sort(ls,function(a,b)
        if weak then
            local h1,h2=a.health.hp/a.health.hp_max,b.health.hp/b.health.hp_max
            if h1~=h2 then return h1<h2 end
        end
        local x,y=d2(p,a.pos),d2(p,b.pos)
        return x<y or x==y and a.id<b.id
    end)
    return ls
end
local function hit(R,src,v,n,kind)
    if not living(v) or v.health.ignore_damage then return end
    local q=E:create_entity("damage")
    q.target_id=v.id q.source_id=src.id q.value=n q.damage_type=kind or DAMAGE_MAGICAL
    table.insert(R.battle.damage_queue,q)
end
local function heal(v,n)
    if living(v) then v.health.hp=min(v.health.hp_max,v.health.hp+n) end
end
local function fx(R,key,a,b,r,duration)
    local s=R.effects
    s[#s+1]={key=key,a=point(a),b=b and point(b),r=r,ts=R.time,ttl=duration or .32}
end
local function burst(R,key,e,p,r,limit,n,kind,friendly)
    local list=targets(R,p,r,friendly)
    for i=1,min(#list,limit) do hit(R,e,list[i],n,kind) end
    fx(R,key,p,nil,r,.5)
end
local function aim(e)
    if R.failed["company.draw"] or R.failed["company.tick"] then return end
    for _,s in ipairs(e.render.sprites) do s.hidden=true end
    if e.health_bar then e.health_bar.hidden=true end
end
function M.restore(R)
    local function reveal(a)
        local e=a and a.e
        if e and e.render then
            for _,s in ipairs(e.render.sprites) do s.hidden=false end
            if e.health_bar then e.health_bar.hidden=false end
        end
    end
    reveal(R.boss) reveal(R.pet)
end
local function spawn(R,game)
    local a=R.pet
    local c=a.card
    local e=E:create_entity("soldier_reinforcement_base")
    e.pos=point(a.origin)
    e.nav_rally.pos=point(e.pos) e.nav_rally.center=point(e.pos)
    e.reinforcement.duration=86400 e.reinforcement.squad_id=e.id
    e.reinforcement.ts=R.time e.reinforcement.fade=false
    e.ui.can_select=false e.ui.can_click=false
    e.health.hp=c.hp e.health.hp_max=c.hp e.health.armor=c.armor
    e.motion.max_speed=c.speed e.level=a.level or 1
    e.expedition_role=c.key
    local melee=e.melee.attacks[1]
    melee.damage_min=c.lo melee.damage_max=c.hi
    a.e=e a.respawn=nil a.spawned=R.time a.next=R.time+.6 a.face=1 a.x=e.pos.x
    a.queue={} a.goal=nil a.guard=nil a.last=nil
    aim(e) game.simulation:queue_insert_entity(e)
    R.log("captain "..c.key.." id "..e.id)
end
function M.hire(R,game,k)
    if R.pet or not M.roster[k] then return false end
    local spot
    local design=R.frontier and R.battle.level_mode==GAME_MODE_CAMPAIGN and R.pack.roads.data(R.battle.level_idx)
    if design then spot=design.spawn[3] end
    for i=1,2 do
        local w=game.game_gui.window:ci("hero_portrait_"..i)
        local e=w and w.hero_entity
        if not spot and e and e.pos and e.nav_grid then spot=e.pos end
    end
    if not spot then
        for _,e in pairs(R.battle.entities) do
            if e.tower and e.tower.default_rally_pos then spot=e.tower.default_rally_pos break end
        end
    end
    if not spot then return false end
    R.pet={card=M.roster[k],origin=point(spot),ready=0,shots=0,selected=true}
    if R.pack and R.pack.career then R.pack.career.apply(R,k) end
    spawn(R,game)
    return true
end
local function rally(a,p)
    local e=a.e
    if not living(e) then return false end
    local path=require("grid_db"):find_waypoints(e.pos,e.nav_rally.center,p,e.nav_grid.valid_terrains)
    if path and #path>0 then
        e.nav_grid.waypoints=path e.nav_rally.center=point(p)
        e.nav_rally.pos=point(p) e.nav_rally.new=true
        a.goal=point(p)
        return true
    end
    return false
end
function M.move(R,p,append)
    local a=R.pet
    if not a or not a.e then return end
    if append and a.goal then
        if #a.queue<6 then
            local prev=a.queue[#a.queue] or a.goal
            local way=require("grid_db"):find_waypoints(prev,prev,p,a.e.nav_grid.valid_terrains)
            if way and #way>0 then a.queue[#a.queue+1]=point(p) return true end
        end
    else a.queue={} return rally(a,p) end
end
function M.stop(R)
    local a=R.pet
    if a and a.e then
        a.queue={} rally(a,point(a.e.pos)) a.goal=nil
    end
end
local function passive(R,a)
    local c,e=a.card,a.e
    local key=c.key
    if key=="fern" then
        local ally=targets(R,e.pos,c.r,true,true,true)[1]
        if ally then
            heal(ally,14) fx(R,key,e.pos,ally.pos)
            if a.contract==1 then
                local v=targets(R,ally.pos,86)[1]
                if v then hit(R,e,v,13) fx(R,key,ally.pos,v.pos) end
            end
            return true
        end
    end
    local ls=targets(R,e.pos,c.r,false,false,key=="jay")
    local v=ls[1]
    if not v then return false end
    a.face=v.pos.x>e.pos.x and 1 or -1
    a.shots=a.shots+1
    fx(R,key,e.pos,v.pos)
    if key=="forge" then
        if a.shots%3==0 then burst(R,key,e,v.pos,59,5,20,DAMAGE_EXPLOSION)
        else hit(R,e,v,20,DAMAGE_PHYSICAL) end
    elseif key=="fern" then hit(R,e,v,12)
    elseif key=="rock" then burst(R,key,e,e.pos,c.r,3,10,DAMAGE_PHYSICAL)
    elseif key=="jay" then
        hit(R,e,v,v.health.hp<v.health.hp_max/3 and 25 or 9,DAMAGE_PHYSICAL)
        if a.contract==1 and v.health.hp<v.health.hp_max then
            for _,near in ipairs(targets(R,v.pos,74)) do
                if near~=v then hit(R,e,near,12,DAMAGE_TRUE) fx(R,key,v.pos,near.pos) break end
            end
        end
    else
        hit(R,e,v,13)
        for i=2,#ls do
            if d2(ls[i].pos,v.pos)<95^2 then
                hit(R,e,ls[i],8) fx(R,key,v.pos,ls[i].pos) break
            end
        end
    end
    return true
end
function M.cast(R)
    local a=R.pet
    if not a or not living(a.e) or R.time<a.ready or (a.e.unit and a.e.unit.is_stunned) then return false end
    local c,e=a.card,a.e
    local key=c.key
    local ls=targets(R,e.pos,key=="fern" and 175 or c.r+35,false,key=="jay",key=="jay")
    local v=ls[1]
    if key=="rock" then
        a.guard=R.time+6 a.last={} a.counter=0 a.restored=false
        fx(R,key,e.pos,nil,108)
    elseif key=="fern" then
        local team=targets(R,e.pos,175,true,true,true)
        local n=min(5,#team)
        if n==0 and not v then return false end
        for i=1,n do heal(team[i],45) fx(R,key,e.pos,team[i].pos) end
        burst(R,key,e,e.pos,175,6,12+9*n,DAMAGE_MAGICAL)
        if a.contract==2 then a.grove={pos=point(e.pos),next=R.time+2,n=3} end
    elseif not v then return false
    elseif key=="forge" then
        a.barrage={pos=point(v.pos),ts=R.time+.48,n=3,target=v}
    elseif key=="gale" then
        local seen,prev,count={},e,0
        while v and count<6 do
            fx(R,key,prev.pos,v.pos,nil,.5)
            hit(R,e,v,38) seen[v]=true prev=v count=count+1 v=nil
            for _,x in ipairs(targets(R,prev.pos,121)) do if not seen[x] then v=x break end end
        end
        if count==1 then hit(R,e,prev,72) end
        if a.contract==1 and count<6 then
            local patient=targets(R,prev.pos,170,true,true,false)[1]
            if patient then heal(patient,33) fx(R,key,prev.pos,patient.pos) end
        elseif a.contract==2 and count>=4 then
            hit(R,e,ls[1],36,DAMAGE_TRUE) fx(R,key,prev.pos,ls[1].pos)
        end
    else
        a.mark={ts=R.time+.65,targets={}}
        for i=1,min(3,#ls) do
            hit(R,e,ls[i],44,DAMAGE_TRUE) fx(R,key,e.pos,ls[i].pos)
            a.mark.targets[i]=ls[i]
        end
    end
    a.strike=R.time e.expedition_strike=R.time a.ready=R.time+c.cd
    if (a.medic or 0)>0 then
        local patients=targets(R,e.pos,165,true,true,true)
        for i=1,min(#patients,a.medic) do heal(patients[i],24) fx(R,"fern",e.pos,patients[i].pos) end
    end
    R.log("cast "..key)
    return true
end
local function guard(R,a)
    local counter=false
    for _,v in ipairs(targets(R,a.e.pos,108,true)) do
        local prev=a.last[v]
        if prev and prev.hp>v.health.hp and R.time-prev.ts<.21 then
            heal(v,floor((prev.hp-v.health.hp)*.5))
            counter=true
        end
        a.last[v]={hp=v.health.hp,ts=R.time}
    end
    if counter and a.counter<=R.time then
        a.counter=R.time+.65
        burst(R,"rock",a.e,a.e.pos,108,4,12,DAMAGE_PHYSICAL)
        if a.contract==1 and not a.restored then
            a.restored=true
            local team=targets(R,a.e.pos,108,true,true,true)
            for i=1,min(#team,4) do heal(team[i],22) fx(R,"rock",a.e.pos,team[i].pos) end
        elseif a.contract==2 then
            for _,v in ipairs(targets(R,a.e.pos,205)) do
                if d2(v.pos,a.e.pos)>108^2 then
                    hit(R,a.e,v,16) fx(R,"gale",a.e.pos,v.pos) break
                end
            end
        end
    end
end
local function captain(R,game,a)
    if not a.e then
        if R.time>=a.respawn then spawn(R,game) end
        return
    end
    local e=a.e
    if not living(e) or R.time-a.spawned>.6 and R.battle.entities[e.id]~=e then
        a.e=nil a.respawn=R.time+24 a.selected=false a.barrage=nil a.mark=nil
        a.mine=nil a.grove=nil return
    end
    aim(e)
    if math.abs(e.pos.x-a.x)>.05 then a.face=e.pos.x>a.x and 1 or -1 end
    a.x=e.pos.x
    if a.goal and (d2(a.goal,e.pos)<9^2 or e.motion.arrived and not e.nav_rally.new and not e.soldier.target_id) then
        a.goal=nil
        while #a.queue>0 do if rally(a,table.remove(a.queue,1)) then break end end
    end
    if a.mark and R.time>=a.mark.ts then
        for _,v in ipairs(a.mark.targets) do
            if v.health.dead or v.health.hp<=0 then
                a.ready=a.ready-8
                if a.contract==2 then
                    local ally=targets(R,e.pos,175,true,true,true)[1]
                    if ally then heal(ally,42) fx(R,"jay",e.pos,ally.pos) end
                end
                break
            end
        end
        a.mark=nil
    end
    if a.grove and a.grove.next<=R.time then
        local tree=a.grove
        local team=targets(R,tree.pos,98,true,true,true)
        for i=1,min(#team,5) do heal(team[i],12) end
        fx(R,"fern",tree.pos,nil,98)
        tree.next=R.time+2 tree.n=tree.n-1
        if tree.n==0 then a.grove=nil end
    end
    if a.mine then
        if R.time>a.mine.expiry then a.mine=nil
        elseif targets(R,a.mine.pos,28)[1] then
            burst(R,"forge",e,a.mine.pos,74,6,54,DAMAGE_EXPLOSION) a.mine=nil
        end
    end
    if a.barrage and a.contract==1 and living(a.barrage.target) then a.barrage.pos=point(a.barrage.target.pos) end
    if a.barrage and a.barrage.ts<=R.time then
        local b=a.barrage
        burst(R,"forge",e,b.pos,75,7,43,DAMAGE_EXPLOSION)
        b.n=b.n-1 b.ts=R.time+.55
        if b.n==0 then
            if a.contract==2 then a.mine={pos=point(b.pos),expiry=R.time+10} end
            a.barrage=nil
        end
    end
    if a.guard and a.guard>=R.time then guard(R,a) end
    if a.next<=R.time then
        if not (e.unit and e.unit.is_stunned) and passive(R,a) then
            a.strike=R.time e.expedition_strike=R.time a.next=R.time+a.card.delay
            a.combo=(a.combo or 0)+1
            if (a.echo or 0)>0 and a.combo>=7-a.echo then
                a.combo=0 passive(R,a)
            end
            if (a.focus or 0)>0 and a.ready>R.time then a.ready=max(R.time,a.ready-a.focus*.25) end
        else a.next=R.time+.18 end
    end
end
local function commander(R)
    local st=R.battle
    if not R.frontier or st.level_mode~=GAME_MODE_CAMPAIGN or st.wave_group_number~=12 or (st.level_idx~=3 and st.level_idx~=6) then return end
    local b=R.boss
    local mint=st.level_idx==3
    if not b then
        local name=mint and "enemy_dark_slayer" or "enemy_troll_crusher"
        for _,e in pairs(st.entities) do
            if e.template_name==name and living(e) and e.nav_path and e.nav_path.pi==(mint and 2 or 3) and e.nav_path.ni<14 then
                b={key=mint and "foundry" or "winter",e=e,next=R.time+6,ts=R.time,
                    name=mint and "Литейщик" or "Стылый князь",face=-1,x=e.pos.x,phase=1}
                R.boss=b
                local health=e.health
                local hp=math.max(health.hp_max,math.floor((mint and 4050 or 4850)*(.8+.1*st.level_difficulty)))
                health.hp_max=hp health.hp=hp
                if mint then health.armor=min(.65,health.armor or 0) end
                if e.vis then
                    e.vis.bans=bit.bor(e.vis.bans or 0,F_INSTAKILL,F_POLYMORPH,F_EAT)
                    e.vis.flags=bit.bor(e.vis.flags or 0,F_BOSS)
                end
                if e.enemy then e.enemy.lives_cost=20 end
                R.log("boss "..b.key.." hp "..hp.." armor "..tostring(health.armor))
                break
            end
        end
        return
    end
    local e=b.e
    if not e then return end
    if not living(e) or st.entities[e.id]~=e then b.e=nil return end
    aim(e)
    if math.abs(e.pos.x-b.x)>.05 then b.face=e.pos.x>b.x and 1 or -1 end
    b.x=e.pos.x
    if b.phase==1 and e.health.hp<e.health.hp_max*.5 then
        b.phase=2 fx(R,b.key,e.pos,nil,118)
    end
    if b.wind and R.time>=b.wind then
        for i,p in ipairs(b.marks) do
            burst(R,b.key,e,p,mint and 72 or 53,8,mint and 53 or 34,DAMAGE_MAGICAL,true)
        end
        b.wind=nil b.marks=nil b.next=R.time+(b.phase==1 and 8 or 5.2)
    elseif not b.wind and R.time>b.next then
        local team=targets(R,e.pos,230,true)
        if #team>0 then
            b.wind=R.time+1.95 b.marks={point(team[1].pos)}
            if not mint or b.phase>1 then
                for _,ally in ipairs(team) do
                    if d2(b.marks[1],ally.pos)>(mint and 145 or 108)^2 then b.marks[2]=point(ally.pos) break end
                end
            end
            b.strike=R.time
        else b.next=R.time+.45 end
    end
end
function M.start(R,game)
    R.effects={} R.boss=nil R.scan=0
end
function M.tick(R,game,dt)
    if dt<=0 or R.time<R.scan then return end
    R.scan=R.time+.045
    for i=#R.effects,1,-1 do
        local s=R.effects[i]
        if R.time-s.ts>=s.ttl then table.remove(R.effects,i) end
    end
    if R.pet then captain(R,game,R.pet) end
    commander(R)
end
function M.draw(R,game)
    local gui=game.game_gui
    local function screen(p) return gui:g2s(p) end
    local z=game.game_scale*game.camera.zoom
    local art=R.pack.art
    local b=R.boss
    local function ring(p,r,color,alpha)
        local x,y=screen(p)
        g.setColor(color[1],color[2],color[3],alpha*.16)
        g.ellipse("fill",x,y,r*z,r*z*aspect,60)
        g.setColor(color[1],color[2],color[3],alpha) g.setLineWidth(z*1.25)
        g.ellipse("line",x,y,r*z,r*z*aspect,60)
    end
    if b and b.e and b.wind then
        for _,p in ipairs(b.marks) do
            local r=b.key=="foundry" and 72 or 53
            ring(p,r,{249,65,41},220)
            ring(p,r*max(0,(b.wind-R.time)/1.95),{255,185,69},230)
        end
    end
    local function draw(a,size,hostile)
        local e=a.e
        local x,y=screen(e.pos)
        local k=a.key or a.card.key
        if a.selected then
            ring(e.pos,a.card.r,{128,224,69},128)
            ring(e.pos,17,{195,255,128},230)
            if a.goal then
                ring(a.goal,8,{253,221,92},205)
                for _,p in ipairs(a.queue) do ring(p,6,{211,253,119},165) end
            end
        end
        if a.guard and R.time<a.guard then ring(e.pos,108,{255,191,70},190) end
        if a.barrage then ring(a.barrage.pos,75,{255,169,32},220) end
        if a.grove then ring(a.grove.pos,98,{136,243,92},190) end
        if a.mine then ring(a.mine.pos,28,{246,156,22},235) end
        local s=z*size
        g.setColor(30,26,22,93) g.ellipse("fill",x,y+1,s*13,s*4)
        local attack=max(a.strike or -5,e.melee and e.melee.attacks[1] and e.melee.attacks[1].ts or -5)
        art.actor(k,x,y,s,a.face,R.time,e.motion and not e.motion.arrived,min(1,max(0,(R.time-attack)/.43)))
        local w=hostile and 45 or 27
        g.setColor(25,18,20,225) g.rectangle("fill",x-w*s*.5,y-40*s,w*s,4*s)
        g.setColor(hostile and 236 or 122,hostile and 69 or 221,54,255)
        g.rectangle("fill",x-(w*.5-1)*s,y-39*s,(w-2)*s*min(1,e.health.hp/e.health.hp_max),s*2)
    end
    if b and b.e then draw(b,1.71,true) end
    if R.pet and R.pet.e then draw(R.pet,1.06,false) end
    for _,f in ipairs(R.effects) do
        local col=art.palette[f.key][2]
        local t=(R.time-f.ts)/f.ttl
        if f.r then ring(f.a,f.r*(.2+.8*t),col,220*(1-t))
        else
            local x,y=screen(f.a) local u,v=screen(f.b)
            y=y-17*z v=v-14*z
            local a1=math.min(1,t*3)
            g.setColor(col[1],col[2],col[3],230*(1-t)) g.setLineWidth(2*z)
            if f.key=="gale" then
                g.line(x,y,x*.6+u*.4,y*.6+v*.4+6*z,x*.52+u*.48,y*.52+v*.48-6*z,u,v)
            else
                g.line(x+(u-x)*max(0,a1-.28),y+(v-y)*max(0,a1-.28),x+(u-x)*a1,y+(v-y)*a1)
            end
        end
    end
end
return M
