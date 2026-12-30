-- Native spells keep their own equipment, targeting, levels and cooldowns.
local M={}
local min,max=math.min,math.max
local function card(id,name,style,a,b,c,d,e,f,g,h)
    return {id=id,name=name,style=style,{{a,b},{c,d}},{{e,f},{g,h}}}
end
M.book={
 card("reinforcements","Подкрепление","rock",
 "Перевязка","Через 2 с до трёх бойцов в круге лечатся на 18 ОЗ.","Сомкнуть строй","На 5-й секунде лечение повторяется у самого раненого.",
 "Засада","Через 2 с до трёх врагов получают по 16 урона.","Перехват","Удерживаемые цели получают ещё 18 чистого урона."),
 card("rain_of_fire","Огненный дождь","forge",
 "Угли","Через 3 и 5 с обжигают до пяти врагов на 14.","Горячий след","Третий залп на 7-й секунде следует за уцелевшей целью.",
 "Клеймо","Через 4 с сильнейший теряет ещё треть потерянных ОЗ, до 120.","Детонация","Если цель погибла, взрыв ранит до четырёх соседей на 38."),
 card("royal_edict","Королевский указ","rock",
 "Защита короны","Самый раненый в круге лечится на 45 ОЗ.","Свита","Через 2 с вокруг него до четырёх союзников лечатся на 24.",
 "Вызов","По сильнейшему врагу проходит 50 чистого урона.","Поединок","Через 3 с второй удар на 70, если цель ещё в круге."),
 card("teleportation_sigil","Печать телепортации","jay",
 "Разрыв","Через 2 с до четырёх врагов в точке каста теряют 22 ОЗ.","Второй разлом","На 5-й секунде разрыв повторяется у ближайшего врага.",
 "Проводник","Метка следует за раненым союзником и через 2 с лечит на 52.","Дорожная пыль","При лечении до трёх врагов рядом получают по 34 урона."),
 card("regeneration_circle","Дикий мудрец","fern",
 "Кора","Через 4 с до пяти бойцов возвращают потерянные ОЗ, до 50.","Годовые кольца","Через 7 с вторая проверка по исходной отметке.",
 "Шиповник","Через 2 с за каждого бойца до пяти шипов бьют по 19.","Семена","Через 5 с повторяет залп от самого раненого бойца."),
 card("musketeers","Элитные мушкетёры","forge",
 "Картечь","Через 1 с до пяти врагов получают по 20 физического урона.","Второй ряд","Через 3 с залп повторяется за ближайшей целью.",
 "Охотник","Через 2 с 75 чистого урона по самой крепкой цели.","Смена цели","При гибели жертвы выстрел переходит на следующую."),
 card("sheepmorph","Овцевание","fern",
 "Отбившийся","Через 2 с самый дальний в круге получает 64 урона.","Пастуший пёс","Если рядом с ним никого нет, ещё 65 чистого урона.",
 "Переполох","Через 1 с бьёт до шести целей на 15.","Стадо","При четырёх попаданиях через 2 с бьёт снова в том же месте."),
 card("soaring_shop","Гномья лавка","jay",
 "Аптечка","Через 1 с лечит до двух самых раненых на 40 ОЗ.","Запасной ящик","Через 5 с аптечка падает у союзника с наименьшей долей ОЗ.",
 "Порох","Через 3 с до трёх врагов получают по 32 физического урона.","Страховка","Если промахнулся, через 2 с срабатывает на ближайшей цели."),
 card("regson","Смертный приговор","jay",
 "Наследство","Если слабейшая цель пала за 3 с, до трёх бойцов лечатся на 36.","Расплата","Если выжила, получает 92 чистого урона.",
 "Лезвия","Через 1 с до трёх целей с малой долей ОЗ теряют по 28.","Добивание","Каждая из них ниже трети ОЗ получает ещё 34 чистого урона."),
 card("thunder_zapper","Грозовой разрядчик","gale",
 "Дуга","Разряд на 24 скачет между четырьмя соседями без повторов.","Заземление","Последняя цель замыкает круг ударом на 46 чистого урона.",
 "Конденсатор","Через 2 и 4 с разряд на 40 бьёт самого крепкого в круге.","Перегрузка","Повторное попадание в ту же цель бьёт ещё на 54."),
 card("wintersongs_wrath","Леденящий гнев","gale",
 "Ледоход","Через 2 с до четырёх врагов получают по 22 урона.","Трещина","Через 4 с удар повторяется у самой далёкой цели.",
 "Иней","Через 3 с до пяти врагов из исходной группы в круге теряют по 24.","Хрупкость","Каждый оставшийся в круге теряет ещё 22 чистого урона."),
 card("aspect_of_sol","Воплощённый светом","forge",
 "Рассвет","Через 1 с лечит до четырёх бойцов на 24 ОЗ.","Полдень","За каждого вылеченного луч бьёт врага на 26.",
 "Затмение","Через 2 с до трёх врагов теряют по 34 ОЗ.","Закат","За каждого задетого слабейший союзник получает 25 ОЗ.")
}
local index={}
for i,v in ipairs(M.book) do index[v.id]=i end
M.index=index
function M.load(R) return R.pack.spells.load(R,true) end

local function apply(R,c)
    local A=R.pack.spells.tools
    local p=c.pos
    local function enemies(q,r,weak) return A.nearby(R,q or p,r or 125,false,weak) end
    local function friends(q,r) return A.nearby(R,q or p,r or 125,true,true) end
    local function strong(q)
        local best
        for _,e in ipairs(enemies(q)) do
            if not best or e.health.hp>best.health.hp then best=e end
        end
        return best
    end
    local function later(t,f)
        local list=R.schools.pending
        list[#list+1]={at=R.time+t,run=f}
    end
    local function fire(e,n,q,kind) if e then A.hit(R,c,e,n,q or p,kind) end end
    local function volley(q,cap,n,kind)
        local list=enemies(q)
        for i=1,min(#list,cap) do fire(list[i],n,q,kind) end
        return min(#list,cap),list[1]
    end
    local function heal(q,cap,n)
        local list=friends(q)
        local count=0
        for i=1,min(#list,cap) do if A.heal(R,c,list[i],n) then count=count+1 end end
        return count
    end
    local function at(e) return e and A.living(R,e) and e.pos or p end
    local k,first,top=c.id,c.path==1,c.tier==2
    A.fx(R,c,p,nil,125)
    if k==1 then
        later(2,function()
            if first then heal(p,3,18) return end
            local list=enemies()
            for i=1,min(3,#list) do
                local e=list[i]
                fire(e,16)
                if top then
                    for _,u in ipairs(friends(e.pos,100)) do
                        if u.soldier and u.soldier.target_id==e.id then fire(e,18,p,DAMAGE_TRUE) break end
                    end
                end
            end
        end)
        if top and first then later(5,function() heal(at(friends()[1]),3,18) end) end
    elseif k==2 and first then
        local e=enemies()[1]
        local function burn() volley(p,5,14) end
        later(3,burn) later(5,burn)
        if top then later(7,function() volley(at(e),5,14) end) end
    elseif k==2 then
        local e=strong()
        if not e then return end
        local hp,q=e.health.hp,A.point(e.pos)
        later(4,function()
            if A.target(R,e) then fire(e,min(120,(hp-e.health.hp)/3))
            elseif top and (e.health.dead or e.health.hp<=0) then volley(q,4,38) end
        end)
    elseif k==3 and first then
        local e=friends()[1]
        heal(p,1,45)
        if top then later(2,function() heal(at(e),4,24) end) end
    elseif k==3 then
        local e=strong()
        fire(e,50,p,DAMAGE_TRUE)
        if top and e then later(3,function() if A.d2(p,at(e))<=125^2 then fire(e,70) end end) end
    elseif k==4 and first then
        later(2,function() volley(p,4,22) end)
        if top then later(5,function() volley(at(enemies(p,220)[1]),4,22) end) end
    elseif k==4 then
        local e=friends()[1]
        later(2,function()
            if e and A.heal(R,c,e,52) and top then volley(e.pos,3,34) end
        end)
    elseif k==5 and first then
        local mark={}
        for i,e in ipairs(friends()) do if i<=5 then mark[e]=e.health.hp end end
        local function rewind()
            for e,hp in pairs(mark) do A.heal(R,c,e,min(50,hp-e.health.hp)) end
        end
        later(4,rewind) if top then later(7,rewind) end
    elseif k==5 then
        local function thorns(q)
            local targets=enemies(q)
            if #targets==0 then return end
            for i=1,min(#friends(q),5) do fire(targets[1+(i-1)%#targets],19,q) end
        end
        later(2,function() thorns(p) end)
        if top then later(5,function() thorns(at(friends()[1])) end) end
    elseif k==6 and first then
        later(1,function() volley(p,5,20,DAMAGE_PHYSICAL) end)
        if top then later(3,function()
            local q=at(enemies()[1])
            volley({x=2*q.x-p.x,y=2*q.y-p.y},5,20,DAMAGE_PHYSICAL)
        end) end
    elseif k==6 then
        local e=strong()
        later(2,function()
            if top and e and (e.health.dead or e.health.hp<=0) then e=strong() end
            fire(e,75,p,DAMAGE_TRUE)
        end)
    elseif k==7 and first then
        later(2,function()
            local list=enemies()
            local e=list[#list]
            fire(e,64)
            if e and top and #enemies(e.pos,66)==1 then fire(e,65,p,DAMAGE_TRUE) end
        end)
    elseif k==7 then
        later(1,function()
            if volley(p,6,15)>=4 and top then later(2,function() volley(p,6,15) end) end
        end)
    elseif k==8 and first then
        later(1,function() heal(p,2,40) end)
        if top then later(5,function() heal(at(friends(p,280)[1]),2,40) end) end
    elseif k==8 then
        later(3,function()
            if volley(p,3,32,DAMAGE_PHYSICAL)==0 and top then
                later(2,function() volley(at(enemies(p,280)[1]),3,32,DAMAGE_PHYSICAL) end)
            end
        end)
    elseif k==9 and first then
        local e=enemies(p,125,true)[1]
        if e then later(3,function()
            if e.health.dead or e.health.hp<=0 then heal(p,3,36)
            elseif top then fire(e,92,p,DAMAGE_TRUE) end
        end) end
    elseif k==9 then
        later(1,function()
            local list=enemies(p,125,true)
            for i=1,min(#list,3) do
                local e=list[i]
                fire(e,28)
                if top and e.health.hp*3<e.health.hp_max then fire(e,34,p,DAMAGE_TRUE) end
            end
        end)
    elseif k==10 and first then
        local seen,q,last={},p
        for i=1,4 do
            local nextTarget
            for _,e in ipairs(enemies(q,i==1 and 125 or 85)) do if not seen[e] then nextTarget=e break end end
            if not nextTarget then break end
            fire(nextTarget,24,q)
            seen[nextTarget],last,q=true,nextTarget,nextTarget.pos
        end
        if top then fire(last,46,p,DAMAGE_TRUE) end
    elseif k==10 then
        local last
        local function arc()
            local e=strong()
            fire(e,40)
            if top and last==e then fire(e,54) end
            last=e
        end
        later(2,arc) later(4,arc)
    elseif k==11 and first then
        later(2,function() volley(p,4,22) end)
        if top then later(4,function()
            local list=enemies()
            volley(at(list[#list]),4,22)
        end) end
    elseif k==11 then
        local list=enemies()
        later(3,function()
            for i=1,min(#list,5) do
                local e=list[i]
                if A.target(R,e) and A.d2(e.pos,p)<=125^2 then
                    fire(e,24)
                    if top then fire(e,22,p,DAMAGE_TRUE) end
                end
            end
        end)
    elseif k==12 and first then
        later(1,function()
            local n=heal(p,4,24)
            if top then for i=1,n do fire(enemies()[1],26) end end
        end)
    elseif k==12 then
        later(2,function()
            local n=volley(p,3,34)
            if top then heal(p,1,25*n) end
        end)
    end
end
M.apply=apply
function M.start(R)
    R.schools={data=M.load(R),pending={},buttons={},casts=0,aim={}}
end
function M.aim(R,game,x,y)
    local gui=game.game_gui
    local i=tonumber((gui.mode or ""):match("^POWER_(%d+)"))
    if not i or game.store.paused then return end
    local ctx=battle_point(game,x,y)
    if not ctx then return end
    local u,v=gui:s2g(ctx)
    R.schools.aim[i]={x=u,y=v,ts=R.time}
end
local function origin(R,i)
    local p=R.schools.aim[i]
    R.schools.aim[i]=nil
    if p and R.time-p.ts<=1 then return p end
    local best
    for _,e in pairs(R.battle.entities) do
        if e.hero and e.pos and R.heroes.is_ally(e) and (not best or e.id<best.id) then best=e end
    end
    return best and best.pos
end
local function activate(R,i,k)
    local s=R.schools
    local a=s.data[k]
    local p=origin(R,i)
    s.casts=s.casts+1
    if a.xp<5 and s.data.slot and s.data.slot==R.pack.career.slot() then
        a.xp=a.xp+1
        if not R.pack.spells.save(s.data) then a.xp=a.xp-1 R.log("schools: save failed") end
    end
    if a.tier==0 or not p then return end
    local c={pos=R.pack.spells.tools.point(p),id=k,path=a.path,tier=a.tier,card=M.book[k],hits=0,healed=0}
    s.last=c
    apply(R,c)
end
function M.tick(R,game,dt)
    local s=R.schools
    if not s or game.store.paused then return end
    local gui=game.game_gui
    for i,name in ipairs(game.store.selected_powers or {}) do
        local k=index[name]
        if k then
            local prev=s.buttons[i]
            local b=prev and prev.button or gui.window:ci("power_button_"..i)
            if b and b.power_name==name then
                if not prev then prev={button=b} s.buttons[i]=prev end
                local used=prev.ready and b.mode=="cooldown"
                if b.mode=="unlocked" or b.mode=="default" then prev.ready=true
                elseif b.mode=="cooldown" or b.mode=="locked" then prev.ready=false end
                if used then activate(R,i,k) end
            else s.buttons[i]=nil end
        end
    end
    for i=#s.pending,1,-1 do
        local entry=s.pending[i]
        if entry.at<=R.time then table.remove(s.pending,i) entry.run() end
    end
end
return M
