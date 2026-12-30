-- Arsenal, KR Genesis 3.00.018. All instance data lives for one battle.
-- Keep the original attack, powers, buy/sell path and rally controls intact.
local M = {}
local E, P, band
local min, max, floor, sqrt = math.min, math.max, math.floor, math.sqrt
local classes = {
    bow = "archers ranger crossbows sniper owl archer_kr1 musketeer_kr1 ranger_kr1",
    rune = "wizard sunray_master light_priestess forger mage_kr1 sorcerer_kr1 arcane_wizard_kr1",
    siege = "catapult culverine alchemist engineer_kr1 tesla_kr1 bfg_kr1",
    guard = "knights wildcat miners elven_barrack tree barrack_kr1 paladin_kr1 barbarian_kr1"
}
local class = {}
for group, names in pairs(classes) do
    for name in names:gmatch("%S+") do class[name] = group end
end
-- Scripted buildings only participate once they have an actual weapon or squad.
local special = {
    stage_04_crane="siege",stage_07_barn="guard",stage_08_catapult="siege",stage_11_camp="guard",
    stage_13_sunray_tower="rune",stage_13_sunray_obelisk="rune",stage_14_armory="guard",
    stage_16_treant_attacker="rune",stage_16_treant_healer="rune",stage_16_treant_killer="siege",
    stage_16_treant_rooter="rune",stage_17_paladin_barracks="guard",barracks_stage_19="guard",
    update1_hunter_outpost="bow",stage_23_druid="guard"
}
local function normalize(name)
    if type(name) ~= "string" then return "" end
    return (name:gsub("^tower_build_", ""):gsub("^tower_", ""):gsub("_lvl%d+.*$", ""))
end
local function classify(e)
    local t, name = e.tower, e.template_name or ""
    if not t or not e.pos or e.pending_removal or t.type == "holder" or
       name:match("^tower_build_") or name:match("^tower_holder") then return end
    local k = normalize(name)
    if class[k] then return class[k], k end
    if special[k] then
        if e.barrack or e.attacks then return special[k], k end
    elseif class[t.type] then return class[t.type], t.type end
end

M.classify=classify
-- Every path has a signature weapon, one evolution and two exclusive caps.
local paths = {
    {"lance","bow","arrow",4.2,
        {"Башня-скорпион","Стрелки раз в 4,2 с бьют по самой живучей цели. Болт прошивает до трёх врагов на линии."},
        {"Гранёное остриё","Болт скорпиона проходит сквозь броню врагов, которых удерживают бойцы."},
        {"Раскол болта","У главной цели болт раскалывается. Два осколка поражают врагов вне линии выстрела."},
        {"Долгий взвод","После 3 с ожидания с полным зарядом скорпион бьёт вдвое сильнее по всей линии."}},
    {"swifts","bow","leaf",3.1,
        {"Ласточкино гнездо","Стрелки раз в 3,1 с мечут три клинка в разных слабых врагов. Лишние клинки пропадают."},
        {"Небесный дозор","Клинки гнезда сначала бьют летающих врагов и наносят им ещё один удар магией."},
        {"Одинокая добыча","Если у гнезда одна цель, два свободных клинка тоже летят в неё."},
        {"Кровавый клюв","Клинок, попавший во врага с запасом здоровья ниже трети, лечит раненого союзника рядом."}},
    {"coil","rune","storm",3.8,
        {"Грозовой орган","Маги бьют молнией по ближнему врагу. Разряд прыгает дважды на расстояние до 75 шагов."},
        {"Мост разрядов","Молния проходит до пяти целей. От врага в рукопашной разряд прыгает вдвое дальше."},
        {"Замкнутый круг","После трёх и более попаданий молния возвращается в первую цель и наносит чистый урон."},
        {"Путь к земле","В конце цепи молния лечит раненого союзника рядом. Чем длиннее цепь, тем сильнее лечение."}},
    {"eclipse","rune","skull",5,
        {"Призма затмения","Маги бьют лучом по самой живучей цели. Каждый из четырёх импульсов сильнее предыдущего."},
        {"Смена фокуса","Если цель погибла или ушла, призма переносит оставшиеся импульсы на нового врага."},
        {"Вспышка затмения","Четвёртый импульс взрывается и задевает до четырёх других врагов вокруг цели."},
        {"Ночная жатва","Луч лечит раненого союзника рядом с жертвой. Последний импульс пробивает магическую защиту."}},
    {"forge","siege","fire",5.5,
        {"Огненная мортира","Осадные башни целят в гущу боя. Через 0,9 с снаряд задевает до пяти наземных целей."},
        {"Расплавленная земля","В месте попадания остаются угли. Две огненные волны с интервалом в секунду бьют по земле."},
        {"Сердце печи","Враги в центре взрыва мортиры получают ещё один удар сквозь броню."},
        {"Огненный вал","Угли разлетаются на 95 шагов. Каждая волна достаёт до восьми врагов."}},
    {"snare","siege","gear",4.8,
        {"Шахта ловушек","Осадные башни ставят мину у ближнего врага. После взведения она до 4 с ждёт две цели на земле."},
        {"Чуткий взрыватель","Мина сработает и от одного врага, если он вступил в бой, носит броню или является боссом."},
        {"Двойное дно","Спустя секунду на том же месте взрывается вторая мина. Ей достаточно одной цели."},
        {"Кумулятивный заряд","Мина наносит чистый урон самой живучей цели вдобавок к взрыву. Броня усиливает этот удар."}},
    {"sanctum","guard","leaf",4.5,
        {"Походный лазарет","Гарнизоны раз в 4,5 с перевязывают самого израненного бойца в своём отряде."},
        {"Вторая перевязка","Ещё один раненый союзник рядом получает половину силы перевязки. Помогает и героям."},
        {"Цена крови","Перевязка обжигает до трёх врагов рядом с бойцом. Урон зависит от восстановленного здоровья."},
        {"Спасательный круг","Ниже четверти здоровья боец получает двойную перевязку. Следующий заряд готов вдвое быстрее."}},
    {"horn","guard","blade",3.6,
        {"Бастион рога","Раз в 3,6 с боец гарнизона бьёт щитом до трёх наземных врагов рядом."},
        {"Клинья строя","Два бойца того же отряда рядом с ударившим добавляют по удару по главной цели."},
        {"Месть дозора","При здоровье ниже половины удар щитом проходит сквозь броню и лечит бойца за каждую цель."},
        {"Сомкнуть ряды","Если главный враг занят рукопашной, ответный удар повторяется через секунду в той же точке."}}
}
local byKey = {}
for _, branch in ipairs(paths) do byKey[branch[1]] = branch end

local function available(st)
    local out, banned = {}, {}
    local level = st.level or {}
    for _,v in pairs(level.locked_towers or {}) do
        if type(v)=="string" and (v:match("^tower_build_") or v:match("_lvl1$")) then
            banned[normalize(v)] = true
        end
    end
    local deck = level.available_towers or st.selected_towers or {}
    for _,v in pairs(deck) do
        local k = normalize(v)
        if class[k] and not banned[k] then out[class[k]]=true end
    end
    for _,e in pairs(st.entities or {}) do
        local g=classify(e)
        if g then out[g]=true end
    end
    return out
end
function M.install(R)
    E, P, band = require("entity_db"), require("path_db"), require("bit").band
end
function M.start(R, game)
    R.arsenal = { choices={}, guns={}, fx={}, now=0, nextScan=0, active=false }
end
function M.offers(R, game)
    local s, st = R.arsenal, game.store
    if not s or not st then return {} end
    local allowed, result = available(st), {}
    local function add(branch, rank)
        local key, group = branch[1], branch[2]
        local card = branch[rank+4]
        local id = "arsenal_"..key.."_"..rank
        local prior = s.choices[group]
        result[#result+1] = {
            id=id, title=card[1], body=card[2], icon=branch[3],
            take=function()
                if R.arsenal~=s or s.choices[group]~=prior then return false end
                s.choices[group]={key=key, rank=rank}
                s.active, s.nextScan = true, 0
                if R.log then R.log("arsenal "..id) end
                return true
            end
        }
    end
    for _,p in ipairs(paths) do
        local v=s.choices[p[2]]
        if allowed[p[2]] then
            if not v then add(p,1)
            elseif v.key==p[1] then
                if v.rank==1 then add(p,2)
                elseif v.rank==2 then add(p,3) add(p,4) end
            end
        end
    end
    return result
end

local function distance(a,b)
    local x,y=a.x-b.x,(a.y-b.y)/.7
    return x*x+y*y
end
local function copyPos(p) return {x=p.x,y=p.y} end
local function alive(e)
    local h=e and e.health
    return e and e.pos and h and not (e.pending_removal or h.dead) and h.hp>0
end
local function flying(e) return band(e.vis.flags,F_FLYING)~=0 end
local function blocked(e) return type(e.enemy.blockers)=="table" and next(e.enemy.blockers)~=nil end
local function valid(e)
    local path, vis=e.nav_path,e.vis
    return alive(e) and path and path.pi and path.ni and vis and vis.flags and
        not e.health.ignore_damage and P:is_node_valid(path.pi,path.ni)
end
local function allowed(e,ground)
    if ground and flying(e) then return false end
    return band(e.vis.bans or 0,ground and F_AREA or F_RANGED)==0
end
local function stronger(a,b) return a.health.hp>b.health.hp end
local function weakest(a,b) return a.health.hp<b.health.hp end
local function byAir(a,b)
    if flying(a)~=flying(b) then return flying(a) end
    return weakest(a,b)
end
local function inMelee(a,b)
    if blocked(a)~=blocked(b) then return blocked(a) end
    return stronger(a,b)
end
-- Stable tie-breaking avoids changing who gets hit when the entity table grows.
local function selectOne(list,p,r,ground,priority,exclude)
    local best,d2
    for _,e in ipairs(list) do
        if not (exclude and exclude[e]) and allowed(e,ground) then
            local d=distance(p,e.pos)
            if d<=r*r and (not best or (priority and priority(e,best))
                or ((not priority or not priority(best,e)) and (d<d2 or (d==d2 and e.id<best.id)))) then
                best,d2=e,d
            end
        end
    end
    return best
end
local function nearby(list,p,r,ground,priority,skip)
    local result={}
    for _,e in ipairs(list) do
        if (not skip or not skip[e]) and allowed(e,ground) and distance(p,e.pos)<=r*r then
            result[#result+1]=e
        end
    end
    table.sort(result,function(a,b)
        if priority then
            if priority(a,b) then return true end
            if priority(b,a) then return false end
        end
        local x,y=distance(a.pos,p),distance(b.pos,p)
        if x==y then return a.id<b.id end
        return x<y
    end)
    return result
end
local function injured(list,p,r,skip)
    local best,frac=nil,1
    for _,e in ipairs(list or {}) do
        if e~=skip and e.health.hp<e.health.hp_max and (not p or distance(p,e.pos)<=r*r) then
            local f=e.health.hp/e.health.hp_max
            if f<frac or (f==frac and best and e.id<best.id) then best,frac=e,f end
        end
    end
    return best
end
local function fx(s,a,b,kind,key,length,radius)
    if #s.fx>=100 then return end
    s.fx[#s.fx+1]={a=copyPos(a),b=copyPos(b),kind=kind,key=key,ts=s.now,
        duration=length or .25,radius=radius}
end
local function heal(s,g,e,value)
    if not e then return 0 end
    local h=e.health
    local n=min(h.hp_max-h.hp,floor(value+.5))
    if n<=0 then return 0 end
    h.hp=h.hp+n
    fx(s,e.pos,e.pos,"heal","sanctum",.65)
    return n
end
local function damage(s,g,e,value,kind)
    local d=E:create_entity("damage")
    d.target_id=e.id
    d.source_id=g.e.id
    d.value=max(1,floor(value+.5))
    d.damage_type=kind
    table.insert(s.store.damage_queue,d)
end
local function ring(s,g,p,r,limit,value,kind,additional)
    local targets=nearby(s.enemies,p,r,true)
    fx(s,p,p,"ring",g.key,.42,r)
    for i=1,min(#targets,limit) do
        local t=targets[i]
        damage(s,g,t,value,kind)
        if additional then additional(t) end
    end
    return min(limit,#targets)
end
local function ray(s,g,p,e,base,kind)
    fx(s,p,e.pos,"ray",g.key)
    damage(s,g,e,base,kind)
end
local function muzzle(g)
    return {x=g.e.pos.x,y=g.e.pos.y+g.height}
end
local function at(s,g,p,delay,action)
    g.pending={center=copyPos(p),due=s.now+delay,action=action}
end
M.tools={valid=valid,allowed=allowed,nearby=nearby,injured=injured,heal=heal,ray=ray,ring=ring,distance=distance,
    flying=flying,blocked=blocked,weakest=weakest,stronger=stronger}
local weapons={}
function weapons.lance(s,g,rank)
    local origin=g.origin
    local target=selectOne(s.enemies,origin,g.range,false,stronger)
    if not target then return end
    local hit,rest={[target]=true},{}
    local dx,dy=target.pos.x-origin.x,(target.pos.y-origin.y)/.7
    local norm=max(.01,sqrt(dx*dx+dy*dy))
    dx,dy=dx/norm,dy/norm
    for _,e in ipairs(nearby(s.enemies,origin,g.range,false,nil,hit)) do
        local x,y=e.pos.x-origin.x,(e.pos.y-origin.y)/.7
        if dx*x+dy*y>0 and math.abs(dx*y-dy*x)<18 then
            rest[#rest+1]=e
            if #rest==2 then break end
        end
    end
    local force=g.power*1.65*(rank==4 and s.now-g.ready>=3 and 2 or 1)
    local function strike(t)
        hit[t]=true
        damage(s,g,t,force,(rank>=2 and blocked(t)) and DAMAGE_TRUE or DAMAGE_PHYSICAL)
        fx(s,t.pos,t.pos,"ring",g.key,.25,12)
    end
    strike(target)
    for _,e in ipairs(rest) do strike(e) end
    fx(s,muzzle(g),{x=origin.x+dx*g.range,y=origin.y+dy*.7*g.range},"bolt",g.key,.32)
    if rank==3 then
        local shards=nearby(s.enemies,target.pos,88,false,nil,hit)
        for i=1,min(2,#shards) do ray(s,g,target.pos,shards[i],g.power*.8,DAMAGE_PHYSICAL) end
    end
    return true
end
function weapons.swifts(s,g,rank)
    local ts=nearby(s.enemies,g.origin,g.range,false,rank>=2 and byAir or weakest)
    if #ts<1 then return end
    for i=1,min(3,#ts) do
        local e=ts[i]
        local shots=rank==3 and #ts==1 and 3 or 1
        local p=muzzle(g)
        for j=1,shots do
            p.x=g.e.pos.x+((shots==1 and i or j)-2)*11
            ray(s,g,p,e,g.power*.7,DAMAGE_PHYSICAL)
            if rank>=2 and flying(e) then damage(s,g,e,g.power*.42,DAMAGE_MAGICAL) end
        end
        if rank==4 and e.health.hp*3<e.health.hp_max then
            heal(s,g,injured(s.allies,e.pos,95),g.power*.75)
        end
    end
    return true
end
function weapons.coil(s,g,rank)
    local first=selectOne(s.enemies,g.origin,g.range,false)
    if not first then return end
    local seen,current,p={},first,muzzle(g)
    local count=0
    while current and count<(rank>=2 and 5 or 3) do
        ray(s,g,p,current,g.power*(count==0 and 1.15 or .72),DAMAGE_MAGICAL)
        count=count+1
        seen[current]=true
        p=current.pos
        current=selectOne(s.enemies,p,(rank>=2 and blocked(current)) and 150 or 75,false,nil,seen)
    end
    if rank==3 and count>=3 then ray(s,g,p,first,g.power,DAMAGE_TRUE)
    elseif rank==4 then heal(s,g,injured(s.allies,p,115),g.power*.38*count) end
    return true
end
local function pulse(s,g,rank)
    local t=g.target
    if not t or not s.live[t] or not allowed(t,false) or distance(g.origin,t.pos)>g.range*g.range then
        if g.step>0 and rank==1 then g.target=nil return end
        t=selectOne(s.enemies,g.origin,g.range,false,stronger)
        if not t then g.target=nil return end
    end
    g.target=t
    g.step=g.step+1
    local strength=g.power*g.step*.36
    ray(s,g,muzzle(g),t,strength,rank==4 and g.step==4 and DAMAGE_TRUE or DAMAGE_MAGICAL)
    if rank==4 then heal(s,g,injured(s.allies,t.pos,110),strength*.65) end
    if g.step<4 then
        at(s,g,t.pos,.6,pulse)
    else
        if rank==3 then
            local others=nearby(s.enemies,t.pos,68,false,nil,{[t]=true})
            fx(s,t.pos,t.pos,"ring",g.key,.42,68)
            for i=1,min(4,#others) do damage(s,g,others[i],g.power,DAMAGE_MAGICAL) end
        end
        g.target=nil
    end
    return true
end
function weapons.eclipse(s,g,rank)
    g.step=0
    return pulse(s,g,rank)
end
local function ember(s,g,rank,p)
    ring(s,g,p,rank==4 and 95 or 56,rank==4 and 8 or 5,g.power*.4,DAMAGE_MAGICAL)
    g.burns=g.burns-1
    if g.burns>0 then at(s,g,p,1,ember) end
end
local function erupt(s,g,rank,p)
    ring(s,g,p,56,5,g.power*1.4,DAMAGE_EXPLOSION,function(t)
        if rank==3 and distance(t.pos,p)<=28^2 then damage(s,g,t,g.power,DAMAGE_TRUE) end
    end)
    if rank>=2 then g.burns=2 at(s,g,p,1,ember) end
end
function weapons.forge(s,g,rank)
    local target=selectOne(s.enemies,g.origin,g.range,true,inMelee)
    if not target then return end
    local p=target.pos
    fx(s,muzzle(g),p,"shell",g.key,.9,56)
    at(s,g,p,.9,erupt)
    return true
end
local function secondMine(s,g,rank,p)
    ring(s,g,p,58,5,g.power,DAMAGE_EXPLOSION)
end
local function checkMine(s,g,rank,p)
    local ts=nearby(s.enemies,p,58,true,stronger)
    local t=ts[1]
    local trigger=#ts>=2 or (rank>=2 and t and (blocked(t) or (t.health.armor or 0)>0 or band(t.vis.flags,F_BOSS)~=0))
    if trigger then
        ring(s,g,p,58,5,g.power*1.65,DAMAGE_EXPLOSION)
        if rank==3 then
            at(s,g,p,1,secondMine)
            fx(s,p,p,"mine",g.key,1,58)
        elseif rank==4 then damage(s,g,t,g.power*(.75+min(1,t.health.armor or 0)*2),DAMAGE_TRUE) end
    elseif s.now<g.expire then
        at(s,g,p,.1,checkMine)
        return
    end
    g.trap=nil
end
function weapons.snare(s,g,rank)
    local t=selectOne(s.enemies,g.origin,g.range,true)
    if not t then return end
    g.trap=copyPos(t.pos)
    g.expire=s.now+4.35
    fx(s,muzzle(g),t.pos,"shell",g.key,.35,58)
    at(s,g,t.pos,.35,checkMine)
    return true
end
function weapons.sanctum(s,g,rank)
    local e=injured(g.squad)
    if not e then return end
    local critical=rank==4 and e.health.hp*4<e.health.hp_max
    local amount=g.power*2.7
    local given=heal(s,g,e,amount*(critical and 2 or 1))
    fx(s,muzzle(g),e.pos,"ray",g.key,.38)
    if rank>=2 then heal(s,g,injured(s.allies,e.pos,100,e),amount*.5) end
    if rank==3 then ring(s,g,e.pos,60,3,given*.8,DAMAGE_MAGICAL) end
    return true,critical and .5 or 1
end
local function echo(s,g,rank,p)
    ring(s,g,p,55,3,g.power*1.15,DAMAGE_PHYSICAL)
end
function weapons.horn(s,g,rank)
    local lead,target
    for _,e in ipairs(g.squad) do
        local t=selectOne(s.enemies,e.pos,55,true,inMelee)
        if t and (not target or inMelee(t,target)) then lead,target=e,t end
    end
    if not lead then return end
    local critical=rank==3 and lead.health.hp*2<lead.health.hp_max
    local n=ring(s,g,lead.pos,55,3,g.power*1.15,critical and DAMAGE_TRUE or DAMAGE_PHYSICAL)
    if critical then heal(s,g,lead,g.power*.65*n) end
    if rank>=2 then
        local count=0
        for _,ally in ipairs(g.squad) do
            if ally~=lead and distance(lead.pos,ally.pos)<80^2 then
                ray(s,g,ally.pos,target,g.power*.5,DAMAGE_PHYSICAL)
                count=count+1
                if count==2 then break end
            end
        end
    end
    if rank==4 and blocked(target) then at(s,g,lead.pos,1,echo) end
    return true
end

-- A scan is shared by all guns. Only a ready weapon looks for targets.
local power = {6,13,22,32}
local fallbackRange={bow=180,rune=165,siege=180,guard=150}
local function scan(s,st)
    local enemies,allies,owners,guns,live={},{},{},{},{}
    s.store,s.enemies,s.allies,s.live=st,enemies,allies,live
    for _,e in pairs(st.entities) do
        if e.tower then
            local group,name=classify(e)
            local pick=s.choices[group]
            if pick then
                local template=e.template_name or ""
                local lvl=min(4,max(1,tonumber(e.tower.level) or tonumber(template:match("_lvl(%d)")) or 1))
                if name:match("_kr1$") and not template:match("_lvl%d") then lvl=4 end
                local g=s.guns[e] or {e=e,ready=s.now+.5+(e.id%7)*.09}
                g.key,g.rank,g.squad,g.group=pick.key,pick.rank,{},group
                g.range=min(360,tonumber(e.attacks and e.attacks.range) or fallbackRange[group])
                g.power=power[lvl]
                if name=="tree" or name=="miners" or name=="culverine" then
                    g.power=g.power+lvl
                end
                g.height=(group=="guard" and 37 or group=="siege" and 43 or 54)+(lvl-1)*4
                g.origin=e.pos
                g.name=name
                guns[e]=g
                owners[e.id]=g
            end
        elseif e.enemy and valid(e) then
            enemies[#enemies+1]=e
            live[e]=true
        elseif not e.enemy and (e.soldier or e.hero or e.reinforcement) and alive(e) and (e.health.hp_max or 0)>0 then
            allies[#allies+1]=e
        end
    end
    s.guns=guns
    local linked={}
    local function attach(g,e)
        if e and not linked[e] and not e.hero and e.pos and not e.pending_removal
           and not (e.unit and e.unit.is_stunned) and (alive(e) or (not e.health and g.name=="owl")) then
            g.squad[#g.squad+1]=e
            linked[e]=true
        end
    end
    for e,g in pairs(guns) do
        if e.barrack and e.barrack.soldiers then
            for _,u in pairs(e.barrack.soldiers) do
                local ally=type(u)=="table" and u or st.entities[u]
                if ally and st.entities[ally.id]==ally then attach(g,ally) end
            end
        end
    end
    for _,e in ipairs(allies) do
        local g=owners[(e.soldier and e.soldier.tower_id) or e.tower_id]
        if g then attach(g,e) end
    end
    for e,g in pairs(guns) do
        local t=e.tower
        g.disabled=t.blocked or (t.block_count or 0)>0 or t.sell or t.destroy
            or (e.unit and e.unit.is_stunned) or (g.name=="owl" and #g.squad==0)
        if g.disabled then
            g.pending,g.trap,g.target=nil,nil,nil
        else
            if g.name=="owl" then g.origin,g.range=g.squad[1].pos,160 end
            if g.pending and s.now>=g.pending.due then
                local action=g.pending
                g.pending=nil
                action.action(s,g,g.rank,action.center)
            end
            if s.now>=g.ready and not g.pending then
                local ok,scale=weapons[g.key](s,g,g.rank)
                if ok then
                    g.fired=s.now
                    g.ready=s.now+byKey[g.key][4]*(scale or 1)
                    -- Summoned escorts of ranged towers defend their own local front.
                    if g.group~="guard" and g.name~="owl" then
                        for _,ally in ipairs(g.squad) do
                            local foe=selectOne(enemies,ally.pos,62,true)
                            if foe then
                                ray(s,g,ally.pos,foe,g.power*.6,DAMAGE_PHYSICAL)
                                break
                            end
                        end
                    end
                end
            end
        end
    end
end
function M.tick(R,game,dt)
    local s,st=R.arsenal,game.store
    if not (s and s.active and st and st.entities and st.damage_queue) or st.paused or dt<=0 then return end
    s.now=s.now+dt
    for i=#s.fx,1,-1 do
        local f=s.fx[i]
        if s.now>=f.ts+f.duration then table.remove(s.fx,i) end
    end
    if s.now>=s.nextScan then
        s.nextScan=s.now+.09
        scan(s,st)
    end
end

-- Original silhouettes in world units. The game renders colour in byte space.
local inks={
    lance={252,184,67}, swifts={139,244,185}, coil={88,226,255},
    eclipse={203,136,255}, forge={255,106,38}, snare={255,208,66},
    sanctum={116,247,103}, horn={250,117,91}
}
local edge,steel,gold,ivory,wood={45,31,34},{83,104,121},{234,166,68},{255,244,186},{140,77,39}
local function color(a,c,alpha) a.setColor(c[1],c[2],c[3],alpha or 255) end
local function poly(a,c,...)
    color(a,c) a.polygon("fill",...)
    a.setLineWidth(1.65) color(a,edge) a.polygon("line",...)
end
local function rod(a,c,w,...)
    a.setLineWidth(w+2.5) color(a,edge) a.line(...)
    a.setLineWidth(w) color(a,c) a.line(...)
end
local function gem(a,c,x,y,r)
    color(a,edge) a.circle("fill",x,y,r+1.4,12)
    color(a,c) a.circle("fill",x,y,r,12)
    color(a,ivory) a.circle("fill",x-r*.28,y-r*.35,r*.32,7)
end
local function drawGun(a,s,g)
    local c=g.disabled and steel or inks[g.key]
    local lit=not g.disabled and s.now>=g.ready
    local kick=max(0,1-(s.now-(g.fired or -10))/.25)
    local rank=g.rank
    color(a,edge,135) a.ellipse("fill",0,10,19,4,16)
    if rank>=2 then
        for sign=-1,1,2 do
            a.push() a.scale(sign,1)
            rod(a,gold,2,11,6,17,-8)
            poly(a,rank==4 and ivory or c,13,3,21,0,20,rank>=3 and 18 or 11,15,8,12,12)
            if rank>=3 then gem(a,rank==3 and c or ivory,17,-9,2.4) end
            a.pop()
        end
    end
    poly(a,wood,-15,3,0,-2,15,3,12,10,0,13,-12,10)
    poly(a,gold,-15,3,0,6,15,3,14,6,0,9,-14,6)
    a.translate(0,kick*2)
    if g.key=="lance" then
        rod(a,ivory,1,-21,-1,0,7,21,-1)
        rod(a,gold,4,-21,-1,-13,-7,0,-9,13,-7,21,-1)
        rod(a,steel,4,0,6,0,-16)
        poly(a,c,-5,-11,0,-22,5,-11,0,-13)
        gem(a,lit and ivory or c,0,0,4)
    elseif g.key=="swifts" then
        for h=-1,1,2 do
            a.push() a.scale(h,1)
            poly(a,c,1,-2,22,-16,16,-4,4,3)
            poly(a,ivory,3,1,17,-4,13,3,4,6)
            a.pop()
        end
        poly(a,steel,-6,-6,0,-13,6,-6,0,7)
        gem(a,lit and ivory or c,0,-6,3)
    elseif g.key=="coil" then
        for x=-1,1 do
            local y=x==0 and -16 or -9
            rod(a,steel,5,x*11,3,x*13,y)
            gem(a,lit and c or gold,x*13,y,4.2)
            if lit and x~=0 then
                color(a,c,186) a.setLineWidth(1.4) a.line(0,-16,x*7,-16,x*5,-11,x*13,-9)
            end
        end
    elseif g.key=="eclipse" then
        color(a,edge) a.setLineWidth(5.5) a.circle("line",0,-7,12,20)
        color(a,gold) a.setLineWidth(2.6) a.circle("line",0,-7,12,20)
        poly(a,c,0,-22,8,-7,0,7,-8,-7)
        poly(a,lit and ivory or steel,-4,-7,0,-13,4,-7,0,-2)
    elseif g.key=="forge" then
        poly(a,steel,-9,4,-13,-13,12,-13,9,4)
        color(a,edge) a.ellipse("fill",0,-13,15,6,16)
        color(a,gold) a.ellipse("fill",0,-13,13,4.5,16)
        color(a,lit and c or edge) a.ellipse("fill",0,-13,9,3,16)
        rod(a,gold,2,-10,-4,0,-2,10,-4)
        if lit then poly(a,c,-5,-14,-5,-21,-1,-18,2,-26,5,-16,1,-13) end
    elseif g.key=="snare" then
        for i=0,5 do
            a.push() a.translate(0,-6) a.rotate(i*math.pi/3)
            rod(a,steel,5,0,-7,0,-14) a.pop()
        end
        gem(a,gold,0,-6,10)
        gem(a,lit and c or edge,0,-6,6)
        rod(a,ivory,1,0,-6,5,-9)
    elseif g.key=="sanctum" then
        rod(a,gold,3,0,4,0,-19)
        poly(a,ivory,-15,-9,0,-19,15,-9,11,3,-11,3)
        color(a,c) a.rectangle("fill",-2,-13,4,14) a.rectangle("fill",-7,-8,14,4)
        gem(a,lit and ivory or c,0,-20,3)
    else
        for sign=-1,1,2 do
            a.push() a.scale(sign,1)
            poly(a,ivory,3,-6,13,-8,20,-18,18,-6,10,3,4,4)
            a.pop()
        end
        poly(a,c,-10,-12,0,-16,10,-12,9,0,0,8,-9,0)
        rod(a,gold,2,0,-12,0,3)
        gem(a,lit and ivory or steel,0,-5,4)
    end
    if g.disabled then rod(a,edge,2,-11,-13,11,7) end
end
local function drawFx(a,gui,z,s,f)
    local x,y=gui:g2s(f.a)
    local u,v=gui:g2s(f.b)
    local c=inks[f.key]
    local t=min(1,(s.now-f.ts)/f.duration)
    local alpha=255*(1-t*t)
    a.push() a.translate(u,v) a.scale(z,z)
    if f.kind=="ring" or f.kind=="mine" then
        local r=f.radius*(f.kind=="mine" and 1 or .35+.65*t)
        color(a,c,alpha*.15) a.ellipse("fill",0,0,r,r*.7,28)
        a.setLineWidth(1.8) color(a,c,alpha) a.ellipse("line",0,0,r,r*.7,28)
    elseif f.kind=="shell" then
        color(a,c,180) a.setLineWidth(1.5)
        a.ellipse("line",0,0,f.radius,.7*f.radius,24)
        gem(a,c,(x-u)/z*(1-t),(y-v)/z*(1-t)-math.sin(t*math.pi)*62,5)
    elseif f.kind=="heal" then
        a.translate(0,-20-18*t)
        color(a,c,alpha) a.rectangle("fill",-2,-6,4,12) a.rectangle("fill",-6,-2,12,4)
    else
        local dx,dy=(x-u)/z,(y-v)/z
        local dest=f.kind=="bolt" and 0 or -9
        local points
        if f.key=="coil" then
            points={dx,dy,dx*.66-6,dy*.66+7,dx*.43+7,dy*.43-8,0,dest}
        else points={dx,dy,0,dest} end
        color(a,c,alpha*.64) a.setLineWidth(f.kind=="bolt" and 6 or 4) a.line(points)
        color(a,ivory,alpha) a.setLineWidth(1.45) a.line(points)
        color(a,c,alpha) a.circle("fill",0,dest,5*(1-t),9)
    end
    a.pop()
end
function M.draw(R,game)
    local s,gui=R.arsenal,game.game_gui
    if not s or not s.active or not gui or gui.gui_hud_hidden or not game.store then return end
    local a=love.graphics
    local z=(game.camera and game.camera.zoom or 1)*(game.game_scale or 1)
    if z<=0 then return end
    a.push("all")
    for e,g in pairs(s.guns) do
        if not e.pending_removal then
            local x,y=gui:g2s(e.pos)
            a.push() a.translate(x,y-z*g.height) a.scale(z,z)
            drawGun(a,s,g)
            a.pop()
            if g.trap then
                x,y=gui:g2s(g.trap)
                a.push() a.translate(x,y) a.scale(z,z)
                gem(a,inks.snare,0,0,5)
                color(a,inks.snare,155) a.setLineWidth(1) a.ellipse("line",0,0,58,40.6,26)
                a.pop()
            end
        end
    end
    for _,f in ipairs(s.fx) do drawFx(a,gui,z,s,f) end
    a.pop()
end
return M
