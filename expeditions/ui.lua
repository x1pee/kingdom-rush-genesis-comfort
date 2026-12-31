local M={}
local g=love.graphics
local floor,min,max=math.floor,math.min,math.max
local ink={37,23,24}
local ochre={166,99,53}
local edge={247,186,82}
local gold={255,220,123}
local silver={211,227,233}
local ivory={255,245,210}
local stone={64,59,68}
local shale={41,40,49}
local jade={151,238,140}
local function metrics()
    local w,h=g.getDimensions()
    local z=min(w/1220,h/765)
    return z,w/z,h/z
end
local function shape(x,y,w,h,c,k)
    k=k or 7
    g.setColor(c)
    g.polygon("fill",x+k,y,x+w-k,y,x+w,y+k,x+w,y+h-k,x+w-k,y+h,x+k,y+h,x,y+h-k,x,y+k)
end
local function panel(x,y,w,h,c,rim)
    shape(x-1,y-1,w+2,h+4,ink,10)
    shape(x+1,y+1,w-2,h-2,rim or ochre,9)
    shape(x+2,y+2,w-4,h-6,ink,8)
    shape(x+4,y+4,w-8,h-10,c or shale,6)
    g.setColor(255,244,197,47) g.rectangle("fill",x+10,y+4,w-20,1.5)
end
local function text(f,s,x,y,h,c,w,left)
    s=tostring(s)
    local k=min(h/f:getHeight(),w/max(1,f:getWidth(s)))
    if not left then x=x-f:getWidth(s)*k*.5 end
    g.setFont(f)
    g.setColor(ink) g.print(s,x,y+1.6,0,k,k)
    g.setColor(c) g.print(s,x,y,0,k,k)
end
local function wrap(f,s,x,y,width,h,c,limit)
    local _,lines=f:getWrap(s,width*f:getHeight()/h)
    if #lines>limit then
        h=h*limit/#lines
        _,lines=f:getWrap(s,width*f:getHeight()/h)
    end
    for i,line in ipairs(lines) do text(f,line,x,y+(i-1)*h,h,c,width) end
end
local function inside(x,y,w,h,m,n) return m>=x and n>=y and m<x+w and n<y+h end
local function ready(R,game)
    local gui,st=game.game_gui,game.store
    return gui and st and st==R.battle and not st.paused and not gui.gui_hud_hidden and
        (gui.mode=="IDLE" or gui.mode==GUI_MODE_RALLY_HERO or gui.mode==GUI_MODE_RALLY_RE)
end
local function cards(R,game)
    local r={}
    for _,k in ipairs({"company","banners","arsenal","talents"}) do
        if R.pack[k] then
            for _,c in ipairs(R.pack[k].offers(R,game)) do r[#r+1]=c end
        end
    end
    R.ui.cards=r
    R.ui.page=min(R.ui.page,max(1,math.ceil(#r/4)))
end
local function open(R,game)
    local u=R.ui
    u.open=not u.open u.notice=nil
    if u.open then
        local gui=game.game_gui
        if gui.mode==GUI_MODE_RALLY_HERO or gui.mode==GUI_MODE_RALLY_RE then gui.c_deselect() end
        if R.pet then R.pet.selected=false end
        cards(R,game)
        if u.cards[1] and u.cards[1].owner then u.page=1 end
    end
end
local function choose(R,game,i)
    local u=R.ui
    if not R.pet then
        if R.pack.company.hire(R,game,i) then
            u.open=false
            u.page=1
            u.notice="C    Выбрать первый перк"
            u.noticeEnd=R.time+6
        end
    else
        local c=u.cards[(u.page-1)*4+i]
        if i<=4 and c and u.points>0 and c.take() then
            u.points=u.points-1 u.open=false u.notice=c.title u.noticeEnd=R.time+2.6
            u.taken[#u.taken+1]=c.title
        end
    end
end
function M.start(R,game)
    R.ui={open=false,page=1,points=1,taken={},awarded=0,noticeEnd=0}
    R.ui.font=require("klove.font_db"):f("hud",40) or game.game_gui.comfort_font
    R.ui.body=game.game_gui.comfort_font or R.ui.font
end
function M.tick(R,game)
    local u=R.ui
    local earned=floor((game.store.wave_group_number or 0)/2)
    if earned>u.awarded then
        u.points=u.points+earned-u.awarded u.awarded=earned
        u.notice="Новый приказ    +1" u.noticeEnd=R.time+3
    end
    if not ready(R,game) then
        u.open=false R.shop.open=false
    elseif not u.introduced and not R.pet and not u.open and game.game_gui.mode=="IDLE" then
        u.introduced=true
        u.notice="C    Выбрать капитана"
        u.noticeEnd=R.time+6
    end
end
local translate={["в"]="d",["В"]="d",["т"]="n",["Т"]="n",["п"]="g",["П"]="g",["и"]="b",["И"]="b",["м"]="v",["М"]="v",["с"]="c",["С"]="c",["е"]="t",["Е"]="t",["к"]="r",["К"]="r",["ы"]="s",["Ы"]="s"}
function M.key(R,game,k,rep)
    if type(k)~="string" then return end
    k=translate[k] or k
    local gui=game.game_gui
    if R.pack.grimoire.key(R,game,k,rep) then return true end
    if R.field and R.field[k] and (k=="b" or k=="v" or k=="n") and not R.field.enabled[k] then return end
    if k=="g" and gui.mode=="TOWER_MENU" and not game.store.paused and not gui.gui_hud_hidden then
        return R.pack.workshop.key(R,game,k,rep)
    end
    if not rep and not game.store.paused and not gui.gui_hud_hidden and
       gui.mode and gui.mode:match("^POWER_") and
       (k=="c" or k=="g" or (k=="t" and R.pet) or (R.field and (k=="b" or k=="v" or k=="n"))) then
        gui.c_deselect()
    end
    if not ready(R,game) then return end
    local u,a=R.ui,R.pet
    if R.pack.workshop.key(R,game,k,rep) then return true end
    local field=R.field
    if field and not u.open and (k=="b" or k=="v" or k=="n") then
        if not rep then
            if gui.mode~="IDLE" then gui.c_deselect() end
            if k=="n" then R.pack.fieldworks.aim(R,k)
            elseif k=="b" and (love.keyboard.isDown("lctrl") or love.keyboard.isDown("rctrl")) then
                local _,msg=R.pack.fieldworks.special(R,k,true)
                u.notice=msg u.noticeEnd=R.time+1.8
            elseif love.keyboard.isDown("lshift") or love.keyboard.isDown("rshift") then
                local action=field[k].master and R.pack.fieldworks.special or R.pack.fieldworks.upgrade
                local _,msg=action(R,k)
                u.notice=msg u.noticeEnd=R.time+1.8
            else
                R.pack.fieldworks.aim(R,k)
            end
        end
        return true
    end
    if field and field.mode then
        field.mode=nil
        if k=="escape" or k=="s" then return true end
    end
    if k=="c" or (u.open and k=="escape") then
        if not rep then open(R,game) end
        return true
    end
    if u.open then
        if love.keyboard.isDown("lalt","ralt") then return true end
        if not rep then
            if k:match("^[1-5]$") then choose(R,game,tonumber(k))
            elseif a and (k=="left" or k=="right" or k=="tab") then
                u.page=1+(u.page-1+(k=="left" and -1 or 1))%max(1,math.ceil(#u.cards/4))
            end
        end
        return true
    end
    if a then
        if k=="t" then
            if not rep and a.e then
                local gui=game.game_gui
                if gui.mode~= "IDLE" then gui.c_deselect() end
                a.selected=not a.selected
            end
            return true
        elseif k=="r" then
            if not rep and not R.pack.company.cast(R) and a.e and R.time>=a.ready then
                u.notice=a.card.key=="jay" and "Нет раненых врагов" or "Нет цели в радиусе"
                u.noticeEnd=R.time+1.5
            end
            return true
        elseif a.selected and k=="s" then
            if not rep then R.pack.company.stop(R) end
            return true
        elseif k=="escape" and a.selected then a.selected=false return true
        elseif k:match("^[0-9qwe]$") then a.selected=false end
    end
end
local function boxes(a,u,w,h,field)
    local boxes={}
    local function add(x,y,width,height,act) boxes[#boxes+1]={x,y,width,height,act} end
    local right=w-103
    add(right-135,4,135,42,"c")
    if not u.open then
        local left=a and right-344 or right-135
        if field then
            for _,k in ipairs({"v","b","n"}) do
                if field.enabled[k] then left=left-50 add(left+1,4,47,42,k) end
            end
        end
        add(left-49,4,47,42,"g")
    end
    if a then
        add(right-344,4,147,42,"t")
        add(right-194,4,56,42,"r")
    end
    if u.open then
        local count=a and 4 or 5
        local x=w/2-count*110
        local y=h/2-172
        for i=1,count do add(x+(i-1)*220+4,y,212,350,i) end
        if a then
            local n=math.ceil(#u.cards/4)
            for i=1,n do add(w/2-n*23+3+(i-1)*46,y+363,40,33,"p"..i) end
        end
    end
    return boxes
end
function M.press(R,game,x,y,b)
    if R.pack.roster.press(R,game,x,y,b) then return true end
    if not ready(R,game) then return end
    local z,w,h=metrics()
    local a,u=R.pet,R.ui
    if R.pack.workshop.press(R,game,x,y,b) then return true end
    for _,box in ipairs(boxes(a,u,w,h,R.field)) do
        local bx,by,bw,bh,act=unpack(box)
        if inside(bx,by,bw,bh,x/z,y/z) then
            if b==1 then
                if type(act)=="number" then choose(R,game,act)
                elseif act:sub(1,1)=="p" then u.page=tonumber(act:sub(2))
                elseif not u.open or act=="c" then M.key(R,game,act,false) end
            end
            return true
        end
    end
    if R.pack.grimoire.press(R,game,x,y,b) then return true end
    if u.open then u.open=false return true end
    if R.field and R.field.mode then
        if b==2 then R.field.mode=nil return true end
        local ctx=battle_point(game,x,y)
        if b==1 and ctx then
            local tx,ty=game.game_gui:s2g(ctx)
            if not R.pack.fieldworks.place(R,R.field.mode,{x=tx,y=ty}) then
                u.notice="Нужно свободное место" u.noticeEnd=R.time+1.25
            end
        elseif b==1 then R.field.mode=nil return false end
        return true
    end
    if R.pack.roster.inspect(R,game,x,y,b) then return true end
    if a and a.e then
        local gui=game.game_gui
        local ctx=battle_point(game,x,y)
        if not ctx then
            if b==1 then a.selected=false end
            return
        end
        if b==1 and a.selected then a.selected=false return true end
        if b==1 and gui.mode=="IDLE" then
            local sx,sy=gui:g2s(a.e.pos)
            local f=game.game_scale*game.camera.zoom
            if math.abs(x-sx)<17*f and y<=sy+7*f and y>=sy-35*f then a.selected=true return true end
        elseif b==2 and a.selected then
            local tx,ty=gui:s2g(ctx)
            local append=love.keyboard.isDown("lshift") or love.keyboard.isDown("rshift")
            if not R.pack.company.move(R,{x=tx,y=ty},append) then
                u.notice="Нужна точка на дороге" u.noticeEnd=R.time+1.4
            end
            return true
        end
    end
end
local marks={storm="gale",frost="gale",fire="forge",gear="forge",leaf="fern",guard="rock",blade="jay",skull="jay",arrow="fern",bolt="forge"}
local function symbol(key,col)
    local function stroke(w,...)
        g.setColor(ink) g.setLineWidth(w+4) g.line(...)
        g.setColor(col) g.setLineWidth(w) g.line(...)
    end
    if key=="guard" then
        g.setColor(col) g.polygon("fill",-22,-18,0,-24,22,-18,18,8,0,24,-18,8)
        g.setColor(shale) g.polygon("fill",0,-18,16,-14,12,6,0,17)
    elseif key=="fire" or key=="leaf" then
        g.setColor(col) g.polygon("fill",-18,8,-14,-8,8,-28,17,0,12,18,-6,25)
        stroke(3,-14,26,3,-8)
    elseif key=="arrow" or key=="blade" then
        stroke(7,-19,20,16,-17)
        if key=="arrow" then stroke(5,2,-18,19,-20,18,-3) else stroke(4,-17,0,1,16) end
    elseif key=="skull" then
        g.setColor(col) g.circle("fill",0,-5,20) g.rectangle("fill",-10,7,20,15)
        g.setColor(ink) g.circle("fill",-8,-3,5) g.circle("fill",8,-3,5)
    elseif key=="gear" or key=="frost" then
        for i=0,2 do g.rotate(math.pi/3) stroke(5,-23,0,23,0) end
        g.setColor(col) g.circle("fill",0,0,11) g.setColor(ink) g.circle("fill",0,0,6)
    else
        g.setColor(col) g.polygon("fill",2,-26,19,-26,3,-5,16,-5,-16,27,-5,5,-18,5)
    end
end
local function option(R,box,c,i,hover)
    local u=R.ui
    local f,b=u.font,u.body
    local art=R.pack.art
    local x,y,w,h=unpack(box)
    local key=c.key or marks[c.icon] or "rock"
    local palette=art.palette[key]
    local mid=x+w/2
    panel(x,y,w,h,hover and {71,62,65} or shale,hover and gold or ochre)
    shape(x+9,y+10,w-18,99,palette[1],5)
    g.setColor(31,23,36,95)
    g.circle("fill",mid,y+60,42)
    if c.key then art.actor(key,mid,y+98,2.25,1,R.time,false,0)
    else
        g.push("all") g.translate(mid,y+60) symbol(c.icon,palette[3]) g.pop()
    end
    shape(x+11,y+12,29,30,ink,5)
    text(f,i,x+25,y+15,22,gold,20)
    text(f,c.name or c.title,mid,y+117,26,ivory,w-22)
    if c.key then
        text(b,c.job.."   ·   "..c.hp.." ОЗ",mid,y+148,17,palette[3],w-18)
        wrap(b,c.passive,mid,y+174,w-23,18,silver,4)
        text(f,"R   "..c.skill,mid,y+243,21,gold,w-24)
        wrap(b,c.desc.."  "..c.cd.." с",mid,y+270,w-22,17,ivory,4)
    else
        wrap(b,c.body,mid,y+167,w-25,20,silver,6)
        local rank=tonumber(c.id:match("(%d+)$")) or 1
        local label=c.owner or (rank==1 and "Выбрать путь" or rank==2 and "Развить" or "Вершина пути")
        text(f,u.points>0 and label or "Нет приказов",mid,y+301,21,u.points>0 and gold or silver,w-30)
    end
end
local function draw_recovery(R,game,z,w,h)
    local pet = R.pet
    local unit = pet and pet.selected and pet.e or game.game_gui.selected_entity
    if not unit or not unit.pos then return end
    local rate, healing = R.heroes.recovery(unit)
    if not rate or rate <= 0 then return end
    local x,y = game.game_gui:g2s(unit.pos)
    x = max(66,min(w-66,x/z))
    y = y/z + 23
    if y > h-104 then y = y-110 end
    local value = string.format("+%.1f ОЗ/с", rate):gsub("%.", ",")
    local label = healing and value or ("В бою  "..value)
    local width = healing and 88 or 126
    g.setColor(26,19,28,205)
    g.rectangle("fill",x-width/2,y,width,22,5)
    text(R.ui.body,label,x,y+2,17,healing and jade or silver,width-7)
end

function M.draw(R,game)
    if R.pack.roster.build(R,game) then return end
    if not ready(R,game) then return end
    local u,a=R.ui,R.pet
    local z,w,h=metrics()
    local mx,my=love.mouse.getPosition()
    mx,my=mx/z,my/z
    local f,b=u.font,u.body
    g.scale(z,z)
    if R.shop.open then return R.pack.workshop.draw(R,game,z,w,h,mx,my) end
    R.pack.grimoire.hud(R,z,w,h,mx,my)
    if not u.open and not (R.field and R.field.mode) then draw_recovery(R,game,z,w,h) end
    local right=w-103
    local hint
    if u.open then
        g.setColor(14,12,21,170) g.rectangle("fill",0,0,w,h)
        local y=h/2-172
        local d=R.frontier and R.pack.roads.data(R.battle.level_idx)
        local title=a and ("Приказы отряду    ·    "..u.points) or ((d and d.title.."    ·    " or "").."Выбери капитана")
        text(f,title,w/2,y-63,39,gold,1040)
        if a then
            text(b,"Новый приказ каждые две волны. Ветки одного класса исключают друг друга.",w/2,y-26,18,ivory,1000)
            local known=table.concat(u.taken,"   /   ")
            text(b,known~="" and known or "Стрелки листают страницы",w/2,y+406,18,jade,1020)
        else
            text(b,"Один капитан на бой.   T   выбор       ПКМ   идти       Shift   маршрут       R   способность",w/2,y+371,21,ivory,1060)
        end
        text(b,"С    закрыть     ·     Бой продолжается",w/2,y+438,17,ivory,684)
    end
    for _,box in ipairs(boxes(a,u,w,h,R.field)) do
        local x,y,bw,bh,act=unpack(box)
        local hover=inside(x,y,bw,bh,mx,my)
        if type(act)=="number" then
            local c=a and u.cards[act+(u.page-1)*4] or not a and R.pack.company.roster[act]
            if c then option(R,box,c,act,hover) end
        elseif act:sub(1,1)=="p" then
            local page=tonumber(act:sub(2))
            panel(x,y,bw,bh,stone,(u.page==page or hover) and gold or ochre)
            text(f,page,x+bw/2,y+5,20,u.page==page and gold or silver,28)
        else
            local on=act=="t" and a.selected or act=="c" and (u.points>0 or not a)
            panel(x,y,bw,bh,on and {89,62,39} or shale,(on or hover) and gold or ochre)
            if act=="g" then
                text(f,"G",x+bw/2,y+9,21,gold,bw-9)
                if hover then
                    panel(x-35,50,268,42,shale,ochre)
                    text(b,"Мастерская   ·   5 улучшений",x+99,60,18,ivory,247)
                end
            elseif act=="b" or act=="v" or act=="n" then
                local t=R.field[act]
                local wait=t.ready-R.time
                local label=wait>0 and R.pack.fieldworks.seconds(wait).."с" or act:upper()
                if wait>0 then
                    text(f,label,x+bw/2,y+9,21,silver,bw-9)
                else
                    R.pack.roster.icon(R,act,x+19,y+34,.63,R.time)
                    text(b,label,x+bw-11,y+7,14,R.field.mode==act and jade or gold,13)
                end
                if t.master then
                    local f=t.cool and 1-max(0,t.cool-R.time)/(act=="b" and 29 or 32) or 1
                    g.setColor(f<1 and edge or jade)
                    g.rectangle("fill",x+9,y+bh-9,(bw-18)*f,2.5)
                end
                if hover then hint=t end
            elseif act=="c" then
                text(f,a and "C   Перки  "..u.points or "C   Капитан",x+bw/2,y+9,21,on and gold or ivory,bw-19)
            elseif act=="r" then
                local wait=a.e and a.ready or a.respawn
                text(f,wait>R.time and R.pack.fieldworks.seconds(wait-R.time).."с" or "R",x+bw/2,y+8,22,wait>R.time and silver or jade,bw-12)
                if hover then hint=a.card.skill.."    ·    "..a.card.cd.." с" end
            else
                R.pack.art.actor(a.card.key,x+24,y+36,.9,1,R.time,false,0)
                text(f,"T   "..a.card.name,x+90,y+4,20,ivory,86)
                shape(x+48,y+28,85,6,ink,2)
                if a.e then g.setColor(jade) g.rectangle("fill",x+49,y+29,83*a.e.health.hp/a.e.health.hp_max,4) end
                if hover then hint="Ур. "..(a.level or 1).."   "..a.card.job.."    ·    "..(a.e and floor(a.e.health.hp) or 0).." / "..a.card.hp end
            end
        end
    end
    if not u.open then
        if type(hint)=="table" and hint.key=="n" then
            panel(right-522,50,365,142,shale,ochre)
            text(f,hint.name,right-340,60,22,gold,330)
            wrap(b,"Раз в 3 с лечит самого раненого на "..hint.power.." ОЗ. Каждый третий раз лечит до четырёх бойцов.",right-340,88,330,17,ivory,3)
            text(b,hint.p and "Перенос раз в 16 с    ·    G улучшения" or "Постройка   160 монет",right-340,157,17,jade,334)
        elseif type(hint)=="table" then
            local t=hint
            panel(right-442,50,365,t.master and t.key=="b" and 232 or 193,shale,ochre)
            text(f,t.name,right-259,59,22,gold,330)
            local sentence=t.key=="b" and "Два болта, каждый третий залп пробивает броню и задевает до пяти целей." or "Бьёт по скоплению до шести целей. Если цель одна, урон удваивается."
            wrap(b,sentence,right-259,87,333,17,ivory,3)
            local first=t.key=="b" and math.floor(t.power*1.65+.5) or t.power
            text(b,string.format("Урон %d   ·   %.2f с   ·   Перенос %d с",first,t.period,t.delay),right-259,145,17,jade,334)
            local effect=t.key=="b" and "Третий залп бьёт и самую живучую цель." or "После удара земля обжигает врагов трижды."
            local prompt=t.master and "Активно" or ("Shift + "..t.key:upper().."    "..R.pack.fieldworks.cost(t.key).." монет")
            if t.master then
                local seconds=R.pack.fieldworks.seconds((t.cool or 0)-R.time)
                prompt="Shift + "..t.key:upper().."   "..(seconds>0 and (seconds.." с") or "Готово")
                effect=t.key=="b" and "Раз в 29 с бьёт три самые живучие цели сквозь броню." or "Раз в 32 с поджигает до трёх групп у выхода."
            end
            text(f,prompt,right-259,169,18,gold,332)
            wrap(b,effect,right-259,193,329,16,ivory,2)
            if t.master and t.key=="b" then
                wrap(b,"Ctrl + B    Те же три стрелы в одну сильную цель в радиусе. Общая перезарядка.",right-259,233,329,16,jade,2)
            end
        elseif hint then
            panel(right-343,50,341,113,shale,ochre)
            text(f,hint,right-172,60,21,gold,309)
            wrap(b,mx>right-197 and a.card.desc or a.card.passive,right-172,91,309,18,ivory,3)
        elseif R.field and R.field.mode and not (u.notice and R.time<u.noticeEnd) then
            panel(right-370,50,369,36,shale,ochre)
            text(b,"ЛКМ   поставить       ПКМ   отменить",right-186,58,18,ivory,340)
        elseif u.notice and R.time<u.noticeEnd then
            panel(right-256,51,255,36,shale,ochre)
            text(b,u.notice,right-129,58,18,gold,232)
        end
        local boss=R.boss
        if boss and boss.e then
            local bx=min(w/2,w-777)
            panel(bx-123,4,246,43,shale,ochre)
            text(f,boss.name,bx,7,19,gold,224)
            g.setColor(220,64,42,255) g.rectangle("fill",bx-106,32,212*boss.e.health.hp/boss.e.health.hp_max,5)
        end
    end
end
M.skin={metrics=metrics,panel=panel,text=text,wrap=wrap,inside=inside,shape=shape}
return M
