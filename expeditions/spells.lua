-- One auxiliary spell. Progress belongs to the current identity and slot.
local M={}
local min,max,floor=math.min,math.max,math.floor
local E=require("entity_db")
local vec=require("klua.vector").v
local g=love.graphics
M.book={
    {name="Грозовой узел",style="gale",r=103,cd=24,
     body="Молния бьёт до четырёх врагов цепью. Каждый разряд наносит 36 магического урона.",
     {{"Громоотвод","Ещё три разряда по 18 в круге с интервалом 1 с."},
      {"Батарея","Каждый повторный удар лечит раненого рядом на 18 ОЗ."}},
     {{"Зазубрина","Через секунду первая цель получает 60 чистого урона."},
      {"Наследник","Если жертва пала, заряд бьёт двух соседей по 60."}}},
    {name="Песочные часы",style="jay",r=111,cd=31,
     body="До шести врагов теряют 24 ОЗ. Через 3 с метка возвращает им ещё половину потерь, до 90 урона.",
     {{"Обратный ход","Через 3 с союзники возвращают потерянные с момента каста ОЗ."},
      {"Второй шанс","Ещё через 3 с повторяет лечение от той же отметки."}},
     {{"Осыпь","На месте каждой павшей цели осколки бьют до трёх врагов по 25."},
      {"Последний миг","Уцелевшие получают вторую метку на 3 с и ещё один удар на 24."}}},
    {name="Цветущий круг",style="fern",r=104,cd=29,
     body="Четыре импульса за 6 с. Каждый лечит до пяти союзников на 22 ОЗ и бьёт до трёх врагов на 12.",
     {{"Вьюнок","Круг следует за ближайшим к центру союзником."},
      {"Эстафета","Каждый импульс переносит круг к самому раненому бойцу в радиусе 175."}},
     {{"Терновник","За каждого вылеченного бойца в одного врага летит шип на 15."},
      {"Пышный цвет","Если лечить некого, круг выпускает три шипа."}}},
    {name="Клятва стражи",style="rock",r=97,cd=37,
     body="У наземной цели на 18 с появляются два стража. У каждого 150 ОЗ. Удар наносит 6–10 урона.",
     {{"Братство","Вдвоём стражи каждые 2 с лечат друг друга на 16 ОЗ."},
      {"Последний щит","При гибели напарника второй выздоравливает, откат сокращается на 8 с."}},
     {{"Копьемёт","Каждый страж раз в 2 с бросает копьё на 16 физического урона."},
      {"Навылет","Копьё пробивает цель и ранит ещё до двух врагов за ней."}}}
}
local function filename(slot,seq,native) return (native and "Schools-" or "Spellbook-")..slot.."-"..(seq%2)..".txt" end
local function read(raw,slot,native)
    if not raw or #raw>128 then return end
    local n,k,body=raw:match("^S1 (%d+) ([0-4]) (%d+)$")
    if not n or #n>10 or #body~=(native and 36 or 12) then return end
    local data={native=native,slot=slot,seq=tonumber(n),pick=tonumber(k)}
    for x,b,t in body:gmatch("(%d)(%d)(%d)") do
        x,b,t=tonumber(x),tonumber(b),tonumber(t)
        if x>5 or b>2 or t>2 or (b==0)~=(t==0) or (t==1 and x<2) or (t==2 and x<5) then return end
        data[#data+1]={xp=x,path=b,tier=t}
    end
    return data
end
function M.load(R,native)
    local idx=R.pack.career.slot()
    local data=read("S1 0 0 "..string.rep("000",native and 12 or 4),idx,native)
    if idx then
        for seq=0,1 do
            local file=filename(idx,seq,native)
            local p=love.filesystem.isFile(file) and read(love.filesystem.read(file),idx,native)
            if p and p.seq>data.seq then data=p end
        end
    end
    return data
end
function M.save(p)
    if not p.slot then return false end
    local n=p.seq+1
    local bytes="S1 "..n.." "..p.pick.." "
    for _,a in ipairs(p) do bytes=bytes..a.xp..a.path..a.tier end
    local file=filename(p.slot,n,p.native)
    if not read(bytes,p.slot,p.native) or not love.filesystem.write(file,bytes) or love.filesystem.read(file)~=bytes then return false end
    p.seq=n
    return true
end
function M.start(R)
    local p=M.load(R)
    R.magic={data=p,id=p.pick,card=M.book[p.pick],ready=0,aim=false,casts=0}
end
local function point(p) return vec(p.x,p.y) end
local function d2(p,q) return (p.x-q.x)^2+((p.y-q.y)/.78)^2 end
local function living(R,e)
    return e and e.pos and e.health and not e.health.dead and e.health.hp>0 and
        not e.pending_removal and R.battle.entities[e.id]==e
end
local function target(R,e)
    local a=R.pack.arsenal.tools
    return e and e.enemy and living(R,e) and a.valid(e) and a.allowed(e,false)
end
local function nearby(R,p,r,team,weak)
    local list={}
    for _,e in pairs(R.battle.entities) do
        if e.pos and e.health and d2(p,e.pos)<=r*r and
            ((team and living(R,e) and R.heroes.is_ally(e)) or (not team and target(R,e))) then
            list[#list+1]=e
        end
    end
    table.sort(list,function(a,b)
        if weak then
            local x,y=a.health.hp/a.health.hp_max,b.health.hp/b.health.hp_max
            if x~=y then return x<y end
        end
        local x,y=d2(p,a.pos),d2(p,b.pos)
        return x<y or x==y and a.id<b.id
    end)
    return list
end
local function fx(R,c,p,to,r)
    R.effects[#R.effects+1]={key=c.card.style,a=point(p),b=to and point(to),r=r,ts=R.time,ttl=.45}
end
local function hit(R,c,e,n,p,kind)
    if not target(R,e) or n<1 then return end
    local source=R.pack.fieldworks.operator(R)
    if not source then return end
    local d=E:create_entity("damage")
    d.target_id=e.id d.source_id=source.id d.damage_type=kind or DAMAGE_MAGICAL d.value=floor(n)
    table.insert(R.battle.damage_queue,d)
    fx(R,c,p,e.pos)
    c.hits=c.hits+1
end
local function heal(R,c,e,n)
    if not living(R,e) or n<=0 or not R.heroes.is_ally(e) then return false end
    local h=e.health
    local gain=min(n,h.hp_max-h.hp)
    if gain<=0 then return false end
    h.hp=h.hp+gain c.healed=c.healed+gain
    fx(R,c,e.pos,nil,18)
    return true
end
M.tools={nearby=nearby,hit=hit,fx=fx,heal=heal,point=point,target=target,d2=d2,living=living}
local function summon(R,c,anchor)
    c.guards={}
    for i=1,2 do
        local e=E:create_entity("soldier_reinforcement_base")
        e.pos=point(anchor.pos)
        e.nav_rally.pos=point(e.pos) e.nav_rally.center=point(e.pos)
        e.reinforcement.duration=18 e.reinforcement.ts=R.time e.reinforcement.fade=true
        -- The generic reinforcement prefab lacks the desktop squad panel binding.
        e.info.portrait="gui_bottom_info_image_soldiers_0002"
        e.info.i18n_key="SOLDIER_REINFORCEMENTS_M_2"
        e.render.sprites[1].prefix="reinforcements_lvl1_2"
        c.squad=c.squad or e.id
        e.reinforcement.squad_id=c.squad
        e.ui.can_select=true e.ui.can_click=true
        e.motion.max_speed=88 e.health.hp_max=150 e.health.hp=150 e.health.armor=.16
        e.melee.attacks[1].damage_min=6 e.melee.attacks[1].damage_max=10
        e.level=1
        e.expedition_role="oath"
        for _,spr in ipairs(e.render.sprites) do spr.hidden=true end
        if e.health_bar then e.health_bar.hidden=true end
        c.guards[i]=e
        R.game.simulation:queue_insert_entity(e)
    end
    c.next=R.time+(c.path==2 and .35 or 2) c.untilTime=R.time+18
end
local function garden(R,c)
    if c.path==1 then
        if living(R,c.anchor) then c.p=point(c.anchor.pos) end
        if c.tier==2 then
            local other=nearby(R,c.p,175,true,true)[1]
            if other and other.health.hp<other.health.hp_max then c.anchor=other c.p=point(other.pos) end
        end
    end
    local allies=nearby(R,c.p,c.card.r,true,true)
    local enemies=nearby(R,c.p,c.card.r,false)
    local n=0
    for i=1,min(#allies,5) do if heal(R,c,allies[i],22) then n=n+1 end end
    for i=1,min(#enemies,3) do hit(R,c,enemies[i],12,c.p) end
    if c.path==2 and enemies[1] then
        if n==0 and c.tier==2 then n=3 end
        for j=1,n do hit(R,c,enemies[1+(j-1)%#enemies],15,c.p,DAMAGE_PHYSICAL) end
    end
    fx(R,c,c.p,nil,c.card.r)
    c.count=c.count+1 c.next=R.time+2
end
local function mark(R,c,e)
    c.marked[#c.marked+1]={e=e,hp=e.health.hp,p=point(e.pos)}
    hit(R,c,e,24,c.p,DAMAGE_TRUE)
end
local function rewind(R,c)
    local old=c.marked c.marked={}
    for _,m in ipairs(old) do
        if target(R,m.e) then
            hit(R,c,m.e,min(90,(m.hp-m.e.health.hp)*.5),m.p,DAMAGE_TRUE)
            if c.path==2 and c.tier==2 and c.count==0 then mark(R,c,m.e) end
        elseif c.path==2 and (m.e.health.dead or m.e.health.hp<=0) then
            local victims=nearby(R,m.e.pos or m.p,70,false)
            for i=1,min(3,#victims) do hit(R,c,victims[i],25,m.p) end
            fx(R,c,m.p,nil,70)
        end
    end
    for _,m in ipairs(c.team) do heal(R,c,m.e,m.hp-m.e.health.hp) end
    c.count=c.count+1 c.next=R.time+3
end
function M.cast(R,p)
    local s=R.magic
    if not s or not s.card or R.battle.paused or R.battle.game_outcome or not p or R.time<s.ready then return false end
    local a=s.data[s.id]
    local c={id=s.id,card=s.card,path=a.path,tier=a.tier,p=point(p),start=R.time,hits=0,healed=0,count=0}
    local enemies=nearby(R,p,c.card.r,false)
    local allies=nearby(R,p,c.card.r,true)
    if not R.pack.fieldworks.operator(R) then return false end
    local first=enemies[1]
    if c.id==1 then
        if not first then return false end
        local prev,v,seen=p,first,{}
        for j=1,4 do
            hit(R,c,v,36,prev)
            prev=v.pos seen[v]=true v=nil
            for _,e in ipairs(nearby(R,prev,108,false)) do if not seen[e] then v=e break end end
            if not v then break end
        end
        c.anchor=first c.last=point(first.pos) c.next=R.time+1
        c.untilTime=R.time+(c.path==1 and 3.25 or 1.25)
    elseif c.id==2 then
        if not first and not (c.path==1 and allies[1]) then return false end
        c.marked={} c.team={}
        for i=1,min(6,#enemies) do mark(R,c,enemies[i]) end
        if c.path==1 then
            for _,e in ipairs(allies) do c.team[#c.team+1]={e=e,hp=e.health.hp} end
        end
        c.next=R.time+3 c.untilTime=R.time+(c.tier==2 and 6.25 or 3.25)
    elseif c.id==3 then
        if not first and not allies[1] then return false end
        c.anchor=allies[1] c.untilTime=R.time+6.25
        garden(R,c)
    else
        local anchor
        for _,e in ipairs(allies) do
            if e.nav_grid and not (e.vis and e.vis.flags and R.pack.arsenal.tools.flying(e)) then anchor=e break end
        end
        for _,e in ipairs(enemies) do
            if not R.pack.arsenal.tools.flying(e) and (not anchor or d2(e.pos,p)<d2(anchor.pos,p)) then anchor=e break end
        end
        if not anchor then return false end
        c.p=point(anchor.pos) summon(R,c,anchor)
    end
    fx(R,c,c.p,nil,c.card.r)
    s.aim=false s.ready=R.time+c.card.cd s.active=c s.casts=s.casts+1
    if a.xp<5 then
        a.xp=a.xp+1
        local saved=M.save(s.data)
        if not saved or a.xp==2 or a.xp==5 then
            R.ui.notice=saved and "Новая ступень в заклинаниях" or "Опыт не сохранён"
            R.ui.noticeEnd=R.time+3
        end
    end
    return true
end
local function guards(R,c)
    local n,alive=0,nil
    for _,e in ipairs(c.guards) do
        if living(R,e) then
            n=n+1 alive=e
            for _,spr in ipairs(e.render.sprites) do spr.hidden=true end
        end
    end
    if n==1 and c.path==1 and c.tier==2 and not c.lastStand and R.time<c.untilTime-.1 then
        local lost=c.guards[1]==alive and c.guards[2] or c.guards[1]
        if lost.health.dead or lost.health.hp<=0 then
            heal(R,c,alive,150)
            c.lastStand=true R.magic.ready=max(R.time,R.magic.ready-8)
        end
    end
    if R.time<c.next then return end
    c.next=R.time+2
    for _,e in ipairs(c.guards) do
        if living(R,e) and not (e.unit and e.unit.is_stunned) then
            if c.path==1 and n==2 then heal(R,c,e,16)
            elseif c.path==2 then
                local list=nearby(R,e.pos,155,false)
                local v=list[1]
                if v then
                    hit(R,c,v,16,e.pos,DAMAGE_PHYSICAL)
                    if c.tier==2 then
                        local dx,dy=v.pos.x-e.pos.x,v.pos.y-e.pos.y
                        -- A guard may spawn on its first target. Aim along the next
                        -- enemy in that case, so a point-blank spear can pierce.
                        if dx*dx+dy*dy<1 and list[2] then
                            dx,dy=list[2].pos.x-e.pos.x,list[2].pos.y-e.pos.y
                        end
                        local d=max(1,dx*dx+dy*dy)
                        local total=0
                        for i=2,#list do
                            local x,y=list[i].pos.x-e.pos.x,list[i].pos.y-e.pos.y
                            if x*dx+y*dy>=d-.001 and (x*dy-y*dx)^2<=18^2*d then
                                hit(R,c,list[i],16,v.pos,DAMAGE_PHYSICAL)
                                total=total+1 if total==2 then break end
                            end
                        end
                    end
                end
            end
        end
    end
end
function M.tick(R,game,dt)
    local s=R.magic
    if not s.data.slot and R.pack.career.slot() then M.start(R) s=R.magic end
    if game.game_gui.mode~="IDLE" or game.game_gui.gui_hud_hidden or R.battle.game_outcome then s.aim=false end
    local c=s.active
    if not c or dt<=0 or R.battle.game_outcome then return end
    if c.id==4 then guards(R,c)
    elseif R.time>=c.next then
        if c.id==1 then
            if c.path==1 and c.count<3 then
                local v=nearby(R,c.p,c.card.r,false)[1]
                if v then
                    hit(R,c,v,18,c.p)
                    if c.tier==2 then heal(R,c,nearby(R,c.p,c.card.r,true,true)[1],18) end
                end
                c.count=c.count+1 c.next=R.time+1
            elseif c.path==2 and c.count==0 then
                if target(R,c.anchor) then hit(R,c,c.anchor,60,c.last,DAMAGE_TRUE)
                elseif c.tier==2 and (c.anchor.health.dead or c.anchor.health.hp<=0) then
                    local ls=nearby(R,c.anchor.pos or c.last,135,false)
                    for i=1,min(#ls,2) do hit(R,c,ls[i],60,c.last,DAMAGE_TRUE) end
                end
                c.count=1
            end
        elseif c.id==2 and c.count<(c.tier==2 and 2 or 1) then rewind(R,c)
        elseif c.id==3 and c.count<4 then garden(R,c) end
    end
    if R.time>=c.untilTime then
        if c.guards then
            for _,e in ipairs(c.guards) do
                if living(R,e) then e.health.hp=0 end
            end
        end
        s.active=nil
    end
end
function M.draw(R,game)
    local s=R.magic
    if not s or not s.card then return end
    local gui=game.game_gui
    local z=game.game_scale*game.camera.zoom
    local color=R.pack.art.palette[s.card.style][2]
    local function ring(p,r,alpha)
        local x,y=gui:g2s(p)
        g.setColor(color[1],color[2],color[3],alpha*.12)
        g.ellipse("fill",x,y,r*z,r*z*.78,56)
        g.setColor(color[1],color[2],color[3],alpha)
        g.setLineWidth(z*1.6) g.ellipse("line",x,y,r*z,r*z*.78,56)
        for j=1,6 do
            local angle=j*math.pi/3+R.time*.72
            local u,v=x+math.cos(angle)*r*z,y+math.sin(angle)*r*z*.78
            g.polygon("fill",u-3*z,v,u,v-5*z,u+3*z,v,u,v+5*z)
        end
    end
    if s.aim then
        local ctx=battle_point(game,love.mouse.getPosition())
        if ctx then
            local x,y=gui:s2g(ctx)
            ring({x=x,y=y},s.card.r,220)
        end
    end
    local c=s.active
    if not c then return end
    if c.id==4 then
        for i,e in ipairs(c.guards) do
            if living(R,e) then
                local x,y=gui:g2s(e.pos)
                x=x+(i==1 and -6 or 6)*z
                local atk=e.melee.attacks[1].ts or -10
                R.pack.art.actor("rock",x,y,.85*z,i==1 and 1 or -1,R.time,not e.motion.arrived,max(0,min(1,(R.time-atk)/.43)))
                g.setColor(33,25,24,235) g.rectangle("fill",x-12*z,y-34*z,24*z,4*z)
                g.setColor(124,239,98,255) g.rectangle("fill",x-11*z,y-33*z,22*z*e.health.hp/e.health.hp_max,2*z)
            end
        end
    elseif c.id==2 then
        for _,m in ipairs(c.marked) do if living(R,m.e) then ring(m.e.pos,13,185) end end
        for _,m in ipairs(c.team) do if living(R,m.e) then ring(m.e.pos,15,155) end end
    elseif c.id==3 or c.path==1 then ring(c.p,c.card.r,151)
    elseif c.path==2 and living(R,c.anchor) then ring(c.anchor.pos,18,218) end
end
return M
