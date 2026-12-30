-- Each purchase belongs to one site. Branches from C remain independent.
local M={}
local min,max,floor=math.min,math.max,math.floor
local families={
    bow={"Стрелки","hunt","sky","fork","pick","rescue"},
    rune={"Магия","arc","drain","solo","spark","ward"},
    siege={"Артиллерия","shell","crush","scatter","pick","flare"},
    guard={"Казармы","aid","crush","rescue","ward","charge"},
    n={"Родник","aid","ward","drain","rescue","arc"},
    b={"Дозорная башня","pick","sky","solo","hunt","charge"},
    v={"Огненный маяк","flare","drain","shell","spark","scatter"}
}
local upgrades={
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
    local function add(k,group,p,e)
        local old=s.sites[k]
        local t=old and old.group==group and old or {id=k,group=group,owned={},due={}}
        t.p,t.e,t.sleep=p,e,e and disabled(e) or false
        if not keep[k] then list[#list+1]=t end
        keep[k]=t
    end
    for _,e in pairs(R.battle.entities) do
        if e.pos and e.tower and not e.pending_removal then
            local k=site(e)
            local group=R.pack.arsenal.classify(e)
            if group and not e.tower.sell and not e.tower.destroy then add(k,group,e.pos,e)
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
    local def=upgrades[families[t.group][i+1]]
    if st.player_gold<def[2] then return false end
    st.player_gold=st.player_gold-def[2]
    t.owned[i]=true t.due[i]=R.time+.35
    s.active=true R.arsenal.active=true
    return true
end
local function fire(R,t,key,src)
    local a=R.pack.arsenal.tools
    local s=R.arsenal
    local pos=t.p
    local radius=t.e and min(320,tonumber(t.e.attacks and t.e.attacks.range) or 170) or R.field[t.id].r
    local ground=key=="shell" or key=="flare" or key=="crush" or key=="scatter" or key=="charge"
    local g={e=src,key=ground and "forge" or "coil"}
    local from={x=pos.x,y=pos.y+36}
    local force=7+min(18,(R.battle.level_idx or 1))*.6
    local function shot(e,f,d,p) a.ray(s,g,p or from,e,force*f,d or DAMAGE_MAGICAL) end
    if key=="aid" then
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
    if key=="hunt" then shot(e,1.8,e.health.hp*3<e.health.hp_max and DAMAGE_TRUE or DAMAGE_PHYSICAL)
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
                for i=1,5 do
                    if t.owned[i] and t.due[i]<=R.time then
                        local key=families[t.group][i+1]
                        local fired=fire(R,t,key,src)
                        t.due[i]=R.time+(fired and upgrades[key][3] or .45)
                    end
                end
            end
        end
    end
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
    local fam=families[v.group]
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
    text(b,v.sleep and "Башня временно недоступна" or "ЛКМ по башне или стрелки    ·    1–5 купить",l+189,t+487,16,gold,345)
    text(b,"G   Закрыть    ·    Бой продолжается",l+189,t+507,15,cream,340)
end
return M
