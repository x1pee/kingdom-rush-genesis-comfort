-- Each purchase belongs to one site. Branches from C remain independent.
local M={}
local min,max,floor=math.min,math.max,math.floor
local families={
    bow={"Стрелки","hunt","sky","fork","pick","rescue"},
    rune={"Магия","arc","drain","solo","spark","ward"},
    siege={"Артиллерия","shell","crush","scatter","bore","flare"},
    guard={"Казармы","aid","breakout","cover","triage","charge"},
    n={"Родник","dew","cascade","thorns","sanctuary","tide"},
    b={"Дозорная башня","skewer","falcon","pin","bounty","rear"},
    v={"Огненный маяк","kiln","wildfire","cinder","brand","comet"}
}
-- A signature replaces the opening order without removing the four later tools.
local signatures={
 ranger="fletch",ranger_kr1="fletch",owl="fletch",
 crossbows="duet",sniper="duet",musketeer_kr1="duet",
 sunray_master="lens",arcane_wizard_kr1="lens",
 forger="exchange",light_priestess="exchange",sorcerer_kr1="exchange",
 alchemist="bubbles",tesla_kr1="bubbles",culverine="salvo",bfg_kr1="salvo",
 miners="pickaxe",wildcat="pickaxe",barbarian_kr1="pickaxe",
 elven_barrack="oath",tree="oath",paladin_kr1="oath"
}
local upgrades={
    bore={"Буровой заряд",95,8,"Бьёт по земле. Чем выше броня цели, тем мощнее пробой."},
    breakout={"Прорыв",75,6,"В бою щитоносец бьёт до двух врагов у блокирующего бойца."},
    cover={"Парный дозор",95,7,"Залп из-за плеча раненого союзника, затем перевязка."},
    triage={"Последний рубеж",115,10,"Спасает одного бойца ниже половины ОЗ. Излишек лечения бьёт по врагу."},
    fletch={"Оперение",75,6,"Попадает в дальнего. Если в зоне есть летун, добивает его второй стрелой."},
    duet={"Перекрёсток",85,7,"Выстрел в ближнего и в самую здоровую другую цель. В одиночку пробивает броню."},
    lens={"Линза",85,7,"Выжигает самую защищённую магией цель, превращая её защиту в чистый урон."},
    exchange={"Обмен",80,7,"Выстрел от раненого союзника. Без раненых заряд делится между двумя врагами."},
    bubbles={"Реактив",90,8,"Три взрыва с убывающей силой. Каждый ищет новую соседнюю цель."},
    salvo={"Разнос",100,8,"Два взрыва у крайних целей. Если они рядом, вместо второго идёт пробой."},
    pickaxe={"Раскол",75,7,"Бьёт врага в блоке. Без блока достаёт ближайшего и лечит своего бойца."},
    oath={"Обет",75,7,"Лечит раненого. Если рядом есть враги, выпускает из него защитную волну."},
    skewer={"Стальной вертел",85,6,"Болт летит в дальнюю цель, пробивая до трёх врагов на пути."},
    falcon={"Соколиная охота",70,5,"Сбивает летуна. Второй болт уходит в наземную цель под ним."},
    pin={"В упор",95,6,"Бьёт сквозь броню занятого в бою врага и лечит союзника рядом."},
    bounty={"Кровавая зарубка",100,8,"Удар по цели ниже трети ОЗ. При гибели за 1 с взводит новый залп."},
    rear={"Тетива-близнец",110,7,"Стреляет в ближнего и дальнего. Если враг один, второй болт пробивает броню."},
    kiln={"Жар кузни",90,7,"Взрыв по плотной группе. За каждого задетого врага лечит бойца рядом."},
    wildfire={"Беглый огонь",115,8,"Пламя прыгает до четырёх раз. Каждый прыжок удлиняет следующий."},
    cinder={"Зола",75,5,"Обжигает врага. Через секунду пепел взрывается на том же месте."},
    brand={"Тавро",95,7,"Метка на сильнейшем. Через 2 с вспыхивает там, куда он дошёл."},
    comet={"Раскол солнца",120,10,"Три метеора бьют разные цели. Лишние летят в самую сильную."},
    dew={"Живая роса",70,6,"Лечит раненого. Остаток лечения переходит следующему бойцу."},
    cascade={"Каскад",90,8,"Лечение проходит цепью до четырёх бойцов, выходя за радиус башни."},
    thorns={"Терновая чаша",85,6,"От раненого бойца летят шипы в трёх врагов вокруг него."},
    sanctuary={"Последний рубеж",125,12,"Спасает бойца ниже трети ОЗ и ускоряет следующий импульс родника."},
    tide={"Прилив",105,9,"Волна лечит до пяти бойцов. За каждого раненого бьёт ещё одного врага."},
    hunt={"Следопыт",65,6,"Стрела в самого раненого. При ОЗ ниже трети пробивает броню."},
    sky={"Перехват",55,4,"Сбивает до двух воздушных целей магическим залпом."},
    fork={"Развилка",80,7,"Три стрелы бьют разных врагов. Нужны хотя бы две цели."},
    pick={"Бронебой",100,9,"Чистый урон по врагу с наибольшим запасом здоровья."},
    rescue={"Прикрытие",90,7,"Защищает раненого бойца выстрелом в ближайшего к нему врага."},
    arc={"Перемычка",90,7,"Молния бьёт первую цель и её соседа в радиусе 90."},
    drain={"Переливание",105,9,"Бьёт магией и лечит самого раненого союзника поблизости."},
    solo={"Поединок",75,6,"Если в радиусе ровно один противник, его пронзает луч."},
    spark={"Отражение",85,7,"Удар по двум сильнейшим врагам, включая летающих."},
    ward={"Оберег",110,10,"Лечит до трёх бойцов, у которых меньше половины ОЗ."},
    shell={"Картечь",100,8,"Взрыв вокруг ближайшей наземной цели. Задевает четверых."},
    crush={"Тиски",70,5,"Пробивает броню противника, связанного рукопашным боем."},
    scatter={"Осколки",90,7,"Осколки разлетаются от сильнейшего врага в трёх его соседей."},
    flare={"Огненный круг",115,9,"Поджигает группу из трёх и более наземных целей в одном месте."},
    aid={"Лазарет",65,6,"Лечит одного бойца с наименьшей долей здоровья."},
    charge={"Вылазка",110,8,"Бьёт до трёх врагов у ближайшего к противнику бойца."}
}
M.upgrades=upgrades
M.families=families
function M.options(t)
    local f=families[t.group]
    local first=signatures[t.family]
    if first then return {f[1],first,f[3],f[4],f[5],f[6]} end
    return f
end
function M.start(R)
    R.shop={sites={},list={},scan=0}
end
local function site(e)
    local h=e.tower.holder_id
    if h and h~=0 and h~=-1 then return "h"..tostring(h) end
    return "p"..floor(e.pos.x+.5).."/"..floor(e.pos.y+.5)
end
local function disabled(e)
    local t=e.tower
    return e.pending_removal or t.blocked or (t.block_count or 0)>0 or t.sell or t.destroy or t.upgrade_to or
        (e.unit and e.unit.is_stunned)
end
local function scan(R)
    local s=R.shop
    local list,keep,empty={},{},{}
    local function add(k,group,p,e,family)
        local old=s.sites[k]
        local t=old and old.group==group and old or {id=k,group=group,owned={},due={}}
        t.family=family
        t.p,t.e,t.sleep=p,e,e and disabled(e) or false
        if not keep[k] then list[#list+1]=t end
        keep[k]=t
    end
    for _,e in pairs(R.battle.entities) do
        if e.pos and e.tower and not e.pending_removal then
            local k=site(e)
            local group,family=R.pack.arsenal.classify(e)
            if group and not e.tower.sell and not e.tower.destroy then add(k,group,e.pos,e,family)
            elseif e.tower.type=="holder" or e.tower.sell or e.tower.destroy then empty[k]=true end
        end
    end
    if R.field then
        for _,k in ipairs({"b","v","n"}) do
            local t=R.field[k]
            if t.p then add(k,k,t.p) end
        end
    end
    for k,t in pairs(s.sites) do
        if not keep[k] and not empty[k] and t.e and not t.e.tower.sell and not t.e.tower.destroy then
            t.missing=t.missing or R.time
            if R.time-t.missing<2 then t.sleep=true keep[k]=t end
        end
    end
    table.sort(list,function(a,b)
        if a.p.x~=b.p.x then return a.p.x<b.p.x end
        if a.p.y~=b.p.y then return a.p.y<b.p.y end
        return a.id<b.id
    end)
    s.list,s.sites=list,keep
    local at
    for i,t in ipairs(list) do
        t.missing=nil t.order=i
        if t.id==s.id then at=i end
    end
    s.target=list[at or 1]
    s.id=s.target and s.target.id
    s.scan=R.time+.2
end
function M.buy(R,i)
    local st,s=R.battle,R.shop
    if st.paused or st.game_outcome or not s.open or not s.target then return false end
    local id=s.target.id
    scan(R)
    local t=s.target
    if not t or t.id~=id or t.sleep or t.owned[i] or i<1 or i>5 then return false end
    local def=upgrades[M.options(t)[i+1]]
    if st.player_gold<def[2] then return false end
    st.player_gold=st.player_gold-def[2]
    t.owned[i]=true t.due[i]=R.time+.35
    s.active=true R.arsenal.active=true
    return true
end
-- Field equipment uses its own actions, with delayed effects bound to the purchase.
local function fieldAction(R,t,key,src)
    local s,a=R.arsenal,R.pack.arsenal.tools
    local field=R.field[t.id]
    local p,r=t.p,field.r
    local g={e=src,key=({b="lance",v="forge",n="sanctum"})[t.id]}
    local from={x=p.x,y=p.y+29}
    local power=8+min(18,(R.battle.level_idx or 1))*.6
    local function strike(target,mult,kind,origin)
        a.ray(s,g,origin or from,target,power*mult,kind or DAMAGE_MAGICAL)
    end
    local function heal(e,n) return a.heal(s,g,e,n) end
    if t.id=="n" then
        local first=a.injured(s.allies,p,r)
        if not first then return false end
        if key=="dew" then
            local pool=floor(power*2.7)
            local extra=pool-heal(first,pool)
            if extra>0 then heal(a.injured(s.allies,p,r,first),extra) end
        elseif key=="cascade" then
            local prev=first
            local seen={}
            for i=1,4 do
                if not prev then break end
                heal(prev,power) seen[prev]=true
                local best,d=nil,113^2
                for _,ally in ipairs(s.allies) do
                    local delta=a.distance(prev.pos,ally.pos)
                    if delta<=d and not seen[ally] and ally.health.hp<ally.health.hp_max then best,d=ally,delta end
                end
                prev=best
            end
        elseif key=="thorns" then
            local foes=a.nearby(s.enemies,first.pos,89,false)
            if not foes[1] then return false end
            for i=1,min(3,#foes) do strike(foes[i],1.2,DAMAGE_PHYSICAL,first.pos) end
        elseif key=="sanctuary" then
            if first.health.hp*3>=first.health.hp_max then return false end
            heal(first,power*4)
            field.fire=min(field.fire or R.time,R.time+.15)
        elseif key=="tide" then
            local n=0
            for _,e in ipairs(s.allies) do
                if a.distance(p,e.pos)<=r*r and heal(e,power)>0 then
                    n=n+1 if n>=5 then break end
                end
            end
            local foes=a.nearby(s.enemies,p,r,false)
            for i=1,min(n,#foes) do strike(foes[i],1) end
        else return false end
        return true
    end
    local foes=a.nearby(s.enemies,p,r,key=="kiln" or key=="brand" or key=="cinder",key=="comet" and a.stronger or nil)
    local e=foes[1]
    if not e then return false end
    local far=foes[#foes]
    if key=="skewer" then
        strike(far,1.7,DAMAGE_PHYSICAL)
        local dx,dy=far.pos.x-p.x,far.pos.y-p.y
        local d=max(1,dx*dx+dy*dy)
        local count=0
        for i=1,#foes-1 do
            local x,y=foes[i].pos.x-p.x,foes[i].pos.y-p.y
            local f=(x*dx+y*dy)/d
            if f>=0 and f<=1 and (x*dy-y*dx)^2<=17^2*d then
                strike(foes[i],1.45,DAMAGE_PHYSICAL)
                count=count+1 if count==3 then break end
            end
        end
    elseif key=="falcon" then
        for _,v in ipairs(foes) do
            if a.flying(v) then
                strike(v,2.1,DAMAGE_TRUE)
                for _,u in ipairs(foes) do
                    if not a.flying(u) and a.distance(u.pos,v.pos)<84^2 then strike(u,1.7,DAMAGE_PHYSICAL,v.pos) break end
                end
                return true
            end
        end
        return false
    elseif key=="pin" then
        for _,v in ipairs(foes) do
            if a.blocked(v) then
                strike(v,2,DAMAGE_TRUE)
                heal(a.injured(s.allies,v.pos,74),power)
                return true
            end
        end
        return false
    elseif key=="bounty" then
        for _,v in ipairs(foes) do
            if v.health.hp*3<v.health.hp_max then
                strike(v,2.6,DAMAGE_PHYSICAL)
                t.bounty={e=v,untilTime=R.time+1}
                return true
            end
        end
        return false
    elseif key=="rear" then
        strike(e,1.65,DAMAGE_PHYSICAL)
        strike(far,1.65,e==far and DAMAGE_TRUE or DAMAGE_PHYSICAL)
    elseif key=="kiln" then
        local best,n=nil,1
        for _,v in ipairs(foes) do
            local hits=#a.nearby(foes,v.pos,57,true)
            if hits>n then best,n=v,hits end
            if n>=5 then break end
        end
        if not best then return false end
        local hits=a.ring(s,g,best.pos,57,5,power*1.35,DAMAGE_MAGICAL)
        heal(a.injured(s.allies,best.pos,112),hits*5)
    elseif key=="wildfire" then
        local prev,seen=from,{}
        for j=1,5 do
            strike(e,1,DAMAGE_MAGICAL,prev)
            seen[e]=true prev=e.pos
            e=a.nearby(s.enemies,prev,45+j*15,false,nil,seen)[1]
            if not e then break end
        end
    elseif key=="cinder" then
        strike(e,1.1)
        t.cinder={p={x=e.pos.x,y=e.pos.y},due=R.time+1,damage=power*1.55}
    elseif key=="brand" then
        for _,v in ipairs(foes) do if v.health.hp>e.health.hp then e=v end end
        strike(e,.7)
        t.brand={p={x=e.pos.x,y=e.pos.y},e=e,due=R.time+2,damage=power*2}
    elseif key=="comet" then
        for j=1,3 do strike(foes[j] or e,1.75,DAMAGE_MAGICAL,{x=(foes[j] or e).pos.x+24*j,y=(foes[j] or e).pos.y+148}) end
    else return false end
    return true
end
local function resolve(R,t,src)
    if t.bounty then
        local q=t.bounty
        if R.time>q.untilTime then t.bounty=nil
        elseif q.e.health.dead or q.e.health.hp<=0 then
            local b=R.field.b
            b.fire=R.time b.cycle=2
            t.bounty=nil
        end
    end
    for _,key in ipairs({"brand","cinder"}) do
        local d=t[key]
        if d and R.time>=d.due then
            local target=d.e and R.arsenal.live[d.e] and d.e.pos or d.p
            R.pack.arsenal.tools.ring(R.arsenal,{e=src,key="forge"},target,68,5,d.damage,DAMAGE_MAGICAL)
            t[key]=nil
        end
    end
end
local function fire(R,t,key,src)
    if not t.e then return fieldAction(R,t,key,src) end
    local a=R.pack.arsenal.tools
    local s=R.arsenal
    local pos=t.p
    local radius=min(320,tonumber(t.e.attacks and t.e.attacks.range) or 170)
    local ground=t.group=="siege" or t.group=="guard" or key=="shell" or key=="flare" or key=="crush" or key=="scatter" or key=="charge"
    local g={e=src,key=ground and "forge" or "coil"}
    local from={x=pos.x,y=pos.y+36}
    local force=7+min(18,(R.battle.level_idx or 1))*.6
    local function shot(e,f,d,p) a.ray(s,g,p or from,e,force*f,d or DAMAGE_MAGICAL) end
    if key=="oath" then
        local u=a.injured(s.allies,pos,radius)
        if not u then return false end
        a.heal(s,g,u,force*1.35)
        a.ring(s,g,u.pos,63,3,force*.85,DAMAGE_MAGICAL)
        return true
    elseif key=="triage" then
        local u=a.injured(s.allies,pos,radius)
        if not u or u.health.hp*2>=u.health.hp_max then return false end
        local excess=floor(force*3+.5)-a.heal(s,g,u,force*3)
        if excess>0 then a.ring(s,g,u.pos,65,1,excess,DAMAGE_TRUE) end
        return true
    elseif key=="aid" then
        return a.heal(s,g,a.injured(s.allies,pos,radius),force*1.6)>0
    elseif key=="ward" then
        local n=0
        for _,e in ipairs(s.allies) do
            if e.health.hp*2<e.health.hp_max and a.distance(pos,e.pos)<=radius^2 then
                a.heal(s,g,e,force*2) n=n+1
                if n==3 then break end
            end
        end
        return n>0
    end
    local ls=a.nearby(s.enemies,pos,radius,ground,(key=="pick" or key=="spark" or key=="scatter") and a.stronger or key=="hunt" and a.weakest)
    local e=ls[1]
    if not e then return false end
    if key=="bore" or key=="lens" then
        local stat=key=="bore" and "armor" or "magic_armor"
        for _,v in ipairs(ls) do if (v.health[stat] or 0)>(e.health[stat] or 0) then e=v end end
        shot(e,1.4+min(.9,max(0,e.health[stat] or 0))*2,DAMAGE_TRUE)
    elseif key=="pickaxe" or key=="breakout" then
        for _,v in ipairs(ls) do if a.blocked(v) then e=v break end end
        if key=="breakout" then
            if not a.blocked(e) then return false end
            a.ring(s,g,e.pos,55,2,force*1.45,DAMAGE_PHYSICAL)
        elseif a.blocked(e) then shot(e,2.1,DAMAGE_TRUE)
        else shot(e,1.1,DAMAGE_PHYSICAL) a.heal(s,g,a.injured(s.allies,pos,radius),force) end
    elseif key=="cover" or key=="exchange" then
        local u=a.injured(s.allies,pos,radius)
        if u then
            shot(e,1.55,key=="cover" and DAMAGE_PHYSICAL or DAMAGE_MAGICAL,u.pos)
            a.heal(s,g,u,force)
        elseif key=="cover" then return false
        else
            shot(e,1.2)
            if ls[2] then shot(ls[2],1.2) end
        end
    elseif key=="salvo" or key=="fletch" then
        local far=e
        for _,v in ipairs(ls) do if a.distance(v.pos,pos)>a.distance(far.pos,pos) then far=v end end
        if key=="salvo" then
            a.ring(s,g,e.pos,43,2,force,DAMAGE_EXPLOSION)
            if a.distance(e.pos,far.pos)>86^2 then a.ring(s,g,far.pos,43,2,force,DAMAGE_EXPLOSION)
            else shot(far,1.3,DAMAGE_TRUE) end
        else
            shot(far,1.7,DAMAGE_PHYSICAL)
            for _,v in ipairs(ls) do if a.flying(v) then shot(v,1.2,DAMAGE_PHYSICAL) break end end
        end
    elseif key=="duet" then
        if not ls[2] then shot(e,2,DAMAGE_TRUE)
        else
            local big=ls[2]
            for i=3,#ls do if a.stronger(ls[i],big) then big=ls[i] end end
            shot(e,1.4,DAMAGE_PHYSICAL) shot(big,1.4,DAMAGE_PHYSICAL)
        end
    elseif key=="bubbles" then
        local skip={}
        for i=1,3 do
            shot(e,2-i*.35,DAMAGE_EXPLOSION)
            skip[e]=true
            e=a.nearby(s.enemies,e.pos,66,true,nil,skip)[1]
            if not e then break end
        end
    elseif key=="hunt" then shot(e,1.8,e.health.hp*3<e.health.hp_max and DAMAGE_TRUE or DAMAGE_PHYSICAL)
    elseif key=="pick" then shot(e,2.4,DAMAGE_TRUE)
    elseif key=="solo" then
        if ls[2] then return false end
        shot(e,3.2)
    elseif key=="fork" or key=="spark" then
        if not ls[2] then return false end
        for j=1,min(#ls,key=="fork" and 3 or 2) do shot(ls[j],1.3,key=="fork" and DAMAGE_PHYSICAL or DAMAGE_MAGICAL) end
    elseif key=="sky" then
        local n=0
        for _,v in ipairs(ls) do
            if a.flying(v) then shot(v,1.6) n=n+1 if n>=2 then break end end
        end
        return n>0
    elseif key=="crush" then
        for _,v in ipairs(ls) do if a.blocked(v) then shot(v,1.9,DAMAGE_TRUE) return true end end
        return false
    elseif key=="drain" then
        local ally=a.injured(s.allies,pos,radius)
        if not ally then return false end
        shot(e,1.7) a.heal(s,g,ally,force*1.7)
    elseif key=="arc" or key=="scatter" then
        local others=a.nearby(s.enemies,e.pos,90,ground,nil,{[e]=true})
        if not others[1] then return false end
        if key=="arc" then shot(e,1.5) end
        for j=1,min(key=="arc" and 1 or 3,#others) do shot(others[j],1.3,DAMAGE_MAGICAL,e.pos) end
    elseif key=="rescue" or key=="charge" then
        local best,chosen,d=72^2
        for _,v in ipairs(s.allies) do
            if key=="charge" or v.health.hp<v.health.hp_max then
                for _,foe in ipairs(ls) do
                    local n=a.distance(v.pos,foe.pos)
                    if n<best then best,chosen,d=n,v,foe end
                end
            end
        end
        if not chosen then return false end
        if key=="rescue" then shot(d,2.3,DAMAGE_PHYSICAL)
        else a.ring(s,g,chosen.pos,72,3,force*1.7,DAMAGE_PHYSICAL) end
    elseif key=="shell" then a.ring(s,g,e.pos,61,4,force*1.4,DAMAGE_EXPLOSION)
    elseif key=="flare" then
        for _,v in ipairs(ls) do
            if #a.nearby(s.enemies,v.pos,63,true)>=3 then
                a.ring(s,g,v.pos,63,5,force*1.6,DAMAGE_MAGICAL) return true
            end
        end
        return false
    else return false end
    return true
end
function M.tick(R,game,dt)
    local s=R.shop
    if not (s.open or s.active) or R.time<s.scan or R.battle.game_outcome then return end
    scan(R)
    if not s.active or not R.arsenal.enemies then return end
    for _,t in ipairs(s.list) do
        if not t.sleep and next(t.owned) then
            local src=t.e or R.pack.fieldworks.operator(R)
            if src then
                if not t.e then resolve(R,t,src) end
                for i=1,5 do
                    if t.owned[i] and t.due[i]<=R.time then
                        local key=M.options(t)[i+1]
                        local fired=fire(R,t,key,src)
                        t.due[i]=R.time+(fired and upgrades[key][3] or .45)
                    end
                end
            end
        end
    end
end

function M.inspect(R,k)
    local s=R.shop
    s.id=k s.flashFor=nil scan(R)
    if s.id~=k then return false end
    s.open=true
    if R.pet then R.pet.selected=false end
    return true
end
local function change(s,delta)
    if #s.list==0 then return end
    s.target=s.list[1+(s.target.order-1+delta)%#s.list]
    s.id=s.target.id
end
local function selectNear(R,gui,x,y)
    local s=R.shop
    local z=R.pack.ui.skin.metrics()
    local best=58^2
    for _,v in ipairs(s.list) do
        local u,w=gui:g2s(v.p)
        local d=((u-x)/z)^2+((w-y)/z-14)^2
        if d<best then best=d s.id=v.id s.target=v end
    end
end
function M.key(R,game,k,rep)
    local s=R.shop
    if not s.open and k~="g" then return end
    if rep then return true end
    if k=="g" or k=="escape" then
        s.open=not s.open
        if s.open then
            R.ui.open=false
            if R.pet then R.pet.selected=false end
            if R.field then R.field.mode=nil end
            local gui=game.game_gui
            local e=gui.selected_entity
            local selected=e and e.tower and e.pos and site(e)
            if gui.mode~="IDLE" then gui.c_deselect() end
            if selected then s.id=selected end
            scan(R)
            if not selected then selectNear(R,gui,love.mouse.getPosition()) end
        end
    elseif k=="left" then change(s,-1)
    elseif k=="right" or k=="tab" then change(s,1)
    elseif k:match("^[1-5]$") then M.buy(R,tonumber(k))
    elseif k=="c" or k=="n" or k=="v" or k=="b" or k=="t" then s.open=false return end
    return true
end
local function layout(w,h) return w-400,(h-535)*.5 end
function M.press(R,game,x,y,b)
    local s=R.shop
    if not s.open then return end
    local skin=R.pack.ui.skin
    local z,w,h=skin.metrics()
    local l,t=layout(w,h)
    local u,v=x/z-l,y/z-t
    if b~=1 or skin.inside(326,8,41,40,u,v) then s.open=false
    elseif s.target and (s.target.group=="b" or s.target.group=="v") and skin.inside(0,535,378,53,u,v) then
        local k=s.target.group
        local device=R.field[k]
        local use=device.master
        local act=use and R.pack.fieldworks.special or R.pack.fieldworks.upgrade
        local ok,msg=act(R,k,use and k=="b" and u>=204)
        s.flash,s.untilTime,s.flashFor=msg,R.time+1.6,k
        if ok and use then s.open=false R.ui.notice=msg R.ui.noticeEnd=R.time+1.6 end
    elseif skin.inside(0,0,378,535,u,v) then
        if skin.inside(12,54,49,42,u,v) then change(s,-1)
        elseif skin.inside(317,54,49,42,u,v) then change(s,1)
        else
            for i=1,5 do
                if skin.inside(12,105+(i-1)*76,354,72,u,v) then M.buy(R,i) end
            end
        end
    else selectNear(R,game.game_gui,x,y) end
    return true
end
function M.draw(R,game,z,w,h,mx,my)
    local s=R.shop
    local sk=R.pack.ui.skin
    local panel,text,wrap=sk.panel,sk.text,sk.wrap
    local f,b=R.ui.font,R.ui.body
    local gold,cream,green={255,211,113},{255,245,219},{148,249,153}
    local slate,wood={63,59,75},{62,43,32}
    local l,t=layout(w,h)
    local v=s.target
    if v then
        local x,y=game.game_gui:g2s(v.p)
        local g=love.graphics
        g.setColor(green) g.setLineWidth(3)
        g.ellipse("line",x/z,y/z,41,22,44)
        g.polygon("fill",x/z-8,y/z-73,x/z+8,y/z-73,x/z,y/z-62)
    end
    panel(l,t,378,535,wood,{164,162,183})
    panel(l+6,t+5,366,46,slate)
    text(f,"Мастерская",l+22,t+13,24,cream,174,true)
    text(b,game.store.player_gold.." мон.",l+261,t+16,18,gold,112)
    text(f,"X",l+346,t+14,21,cream,32)
    if not v then
        wrap(b,"Сначала построй башню или поставь полевую установку.",l+189,t+196,297,21,cream,4)
        text(f,"G    Закрыть",l+189,t+303,22,gold,270)
        return
    end
    local fam=M.options(v)
    text(f,"<",l+36,t+61,24,gold,30)
    text(f, fam[1].."    "..v.order.."/"..#s.list,l+189,t+61,22,gold,256)
    text(f,">",l+342,t+61,24,gold,30)
    for i=1,5 do
        local d=upgrades[fam[i+1]]
        local y=t+105+(i-1)*76
        local hot=sk.inside(l+12,y,354,72,mx,my)
        local own=v.owned[i]
        panel(l+12,y,354,72,own and {41,66,47} or {39,30,26},hot and cream or own and green or nil)
        text(f,i.."   "..d[1],l+25,y+6,20,cream,192,true)
        local left=math.ceil((v.due[i] or 0)-R.time)
        text(b,own and (left>1 and left.." с" or "Куплено") or d[2].." мон.",l+305,y+9,16,
            own and green or game.store.player_gold>=d[2] and gold or {247,148,123},97)
        wrap(b,d[4].."   "..d[3].." с",l+189,y+30,326,16,cream,2)
    end
    if v.group=="b" or v.group=="v" then
        local device=R.field[v.group]
        local seconds=R.pack.fieldworks.seconds((device.cool or 0)-R.time)
        local split=device.master and v.group=="b"
        local bw=split and 202 or 378
        local label=device.master and (v.group=="b" and "Общий залп" or "Огни застав") or
            ("Открыть умение    "..R.pack.fieldworks.cost(v.group).." мон.")
        if seconds>0 then label=label.."    "..seconds.." с" end
        if s.flashFor==v.group and R.time<s.untilTime then label=s.flash end
        panel(l,t+536,bw,48,slate,gold)
        text(f,label,l+bw/2,t+547,19,gold,bw-20)
        if split then
            panel(l+204,t+536,174,48,slate,gold)
            text(f,"В одну цель",l+291,t+547,19,gold,150)
        end
    end
    text(b,v.sleep and "Башня временно недоступна" or "ЛКМ по башне или стрелки    ·    1–5 купить",l+189,t+487,16,gold,345)
    text(b,"G   Закрыть    ·    Бой продолжается",l+189,t+507,15,cream,340)
end
return M
