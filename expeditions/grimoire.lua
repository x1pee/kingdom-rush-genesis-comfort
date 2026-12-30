local M={}
local g=love.graphics
local min,max=math.min,math.max
local ink,wood,slate={40,28,21},{64,43,29},{63,58,77}
local silver,gold,cream,jade={166,157,174},{255,210,97},{255,244,218},{153,246,145}
local function icon(R,k,x,y,size,clock)
    local pal=R.pack.art.palette[R.pack.spells.book[k].style]
    local pulse=math.sin(clock*2.7)*1.3
    g.push("all") g.translate(x,y) g.scale(size/56)
    g.setColor(pal[1]) g.circle("fill",0,0,23,24)
    g.setColor(pal[2][1],pal[2][2],pal[2][3],91) g.circle("fill",0,0,18+pulse,24)
    local function fill(c,...)
        g.setColor(c) g.polygon("fill",...)
        g.setLineWidth(1.7) g.setColor(ink) g.polygon("line",...)
    end
    local function line(c,width,...)
        g.setLineWidth(width+2.5) g.setColor(ink) g.line(...)
        g.setLineWidth(width) g.setColor(c) g.line(...)
    end
    if k==1 then
        line(pal[2],2,-19,-4,-12,1,-17,9)
        line(pal[2],2,10,-10,20,-7,16,-2)
        fill(gold,2,-20,13,-20,2,-4,12,-4,-11,21,-4,4,-14,4)
        g.setColor(pal[3]) g.polygon("fill",4,-17,8,-17,-5,0,-8,0)
    elseif k==2 then
        line(gold,3,-14,-16,14,-16) line(gold,3,-14,16,14,16)
        fill(pal[3],-11,-13,11,-13,9,-7,0,1,-9,-7)
        fill(pal[2],-11,13,11,13,9,7,0,-1,-9,7)
        g.setColor(gold) g.polygon("fill",-6,-9,6,-9,0,-3)
        g.circle("fill",0,4+pulse,2)
    elseif k==3 then
        for i=1,5 do
            g.rotate(math.pi*.4)
            fill(pal[2],0,1,-8,-10,-4,-19,0,-21-pulse,7,-14,6,-7)
            g.setColor(pal[3]) g.polygon("fill",0,-4,-3,-12,0,-16)
        end
        g.setColor(ink) g.circle("fill",0,0,7) g.setColor(gold) g.circle("fill",0,0,5)
    else
        line(cream,3,-16,15,14,-15) line(cream,3,16,15,-14,-15)
        fill(gold,0,-15,15,-10,13,4,8,13,0,19,-8,13,-13,4,-15,-10)
        fill(pal[1],0,-10,10,-7,8,5,0,14,-8,5,-10,-7)
        g.setColor(cream) g.polygon("fill",0,-8,4,0,0,8,-4,0)
    end
    g.pop()
end
function M.action(R,v,act)
    if type(act)=="number" then v.k=act v.error=nil v.info=nil return end
    local old=v.k and v.k>4
    local p,k=old and v.schools or v.deck,old and v.k-4 or v.k
    if not k or p.slot~=R.pack.career.slot() then return end
    local a=p[k]
    if act=="equip" and not old then p.pick=p.pick==k and 0 or k
    elseif act=="reset" then a.path=0 a.tier=0
    elseif act:sub(1,1)=="r" then
        local path,tier=tonumber(act:sub(2,2)),tonumber(act:sub(3,3))
        if a.xp<(tier==1 and 2 or 5) then v.info="Нужно применений   "..(tier==1 and 2 or 5) return end
        if tier==2 and (a.path~=path or a.tier==0) then v.info="Сначала выбери первую ступень" return end
        if a.path==path and a.tier>=tier then return end
        a.path=path a.tier=tier
    else return end
    v.info=nil v.error=not R.pack.spells.save(p)
    if v.error then
        if old then v.schools=R.pack.legacy.load(R) else v.deck=R.pack.spells.load(R) end
    end
end
function M.room(R,v)
    local sk=R.pack.ui.skin
    local panel,text,wrap=sk.panel,sk.text,sk.wrap
    local w,h=g.getDimensions()
    local z=min(w/1024,h/768)
    local mx,my=love.mouse.getPosition()
    mx,my=(mx-w/2)/z,(my-h/2)/z
    g.translate(w/2,h/2) g.scale(z,z)
    v.boxes={}
    local function box(id,x,y,a,b)
        v.boxes[#v.boxes+1]={w/2+x*z,h/2+y*z,a*z,b*z,id}
        return sk.inside(x,y,a,b,mx,my)
    end
    local f,b,clock=v.font,v.body,love.timer.getTime()
    local p=v.deck
    for i=1,4 do
        local x=78+(i-1)*61
        local hover=box(i,x,-174,54,54)
        panel(x,-174,54,54,ink,v.k==i and gold or hover and cream or silver)
        icon(R,i,x+27,-148,53,clock)
        g.setColor(ink) g.circle("fill",x+5,-126,9)
        text(b,p[i].tier+1,x+5,-133,13,cream,12)
        if p.pick==i then
            g.setColor(ink) g.circle("fill",x+48,-126,9)
            g.setColor(jade) g.setLineWidth(3) g.line(x+43,-126,x+47,-122,x+54,-131)
        end
    end
    local k=v.k
    local old=k and k>4
    local current=old and k-4 or v.focus or 1
    local show=box(4+current,-164,301,328,53)
    panel(-164,301,328,53,old and slate or wood,show and cream or gold)
    text(f,"Школы заклинаний",-1,306,20,gold,300)
    text(b,R.pack.legacy.book[current].name,-1,330,14,cream,305)
    if not k then return end
    if old then k=current p=v.schools end
    local a,card=p[k],(old and R.pack.legacy or R.pack.spells).book[k]
    box("shield",-349,-99,698,374)
    panel(-349,-99,698,374,wood,silver)
    panel(-341,-90,242,355,ink)
    text(f,card.name,-220,-81,23,gold,222)
    if old then
        local pal=R.pack.art.palette[card.style]
        for j=-1,1,2 do
            local x=-220+j*85
            local hot=box(5+(k-1+j)%12,x-21,-18,42,45)
            panel(x-21,-18,42,45,slate,hot and gold or silver)
            g.setColor(cream) g.setLineWidth(4)
            g.line(x-j*4,-5,x+j*5,4,x-j*4,13)
        end
        for j=-1,1,2 do
            local x=-220+j*22
            g.setColor(pal[1]) g.polygon("fill",-220,-23,x,-33,x+j*17,-28,x+j*17,23,x,19,-220,27)
            g.setColor(gold) g.setLineWidth(3) g.polygon("line",-220,-23,x,-33,x+j*17,-28,x+j*17,23,x,19,-220,27)
            for n=1,3 do g.setColor(cream) g.line(x-j*10,-17+n*8,x+j*7,-20+n*8) end
        end
        text(b,k.." / 12",-220,40,16,jade,215)
        wrap(b,"Эффект срабатывает вместе с заклинанием. Радиус 125. Без прицела центр у первого живого героя.",-220,68,216,15,cream,6)
    else
    icon(R,k,-220,2,106,clock)
    text(b,"Откат  "..card.cd.." с    ·    Радиус  "..card.r,-220,59,16,jade,217)
    wrap(b,card.body,-220,84,216,16,cream,5)
    end
    text(b,"Опыт   "..a.xp.." / 5",-220,168,16,cream,210)
    for j=1,5 do sk.shape(-318+(j-1)*40,191,37,8,j<=a.xp and {90,208,251} or slate,2) end
    local equip=box(old and "back" or "equip",-329,209,218,45)
    panel(-329,209,218,45,p.pick==k and slate or {46,100,64},equip and cream or gold)
    text(f,old and "К выбору" or p.pick==k and "Убрать из набора" or "Взять в бой",-220,218,22,cream,200)
    text(f,"Две школы",-81,-81,25,gold,200,true)
    local hover=box("reset",170,-86,117,34)
    panel(170,-86,117,34,slate,hover and gold or silver)
    text(b,"Сбросить",228,-79,16,cream,102)
    local close=box("back",300,-86,35,34)
    panel(300,-86,35,34,slate,close and gold or silver)
    text(b,"×",317,-82,22,cream,30)
    text(b,"Выбери один путь. Сменить его можно бесплатно.",122,-43,15,cream,417)
    for path=1,2 do
        local l=-89+(path-1)*216
        for tier=1,2 do
            local y=-16+(tier-1)*117
            local d=card[path][tier]
            local active=a.path==path and a.tier>=tier
            local need=tier==1 and 2 or 5
            local hot=box("r"..path..tier,l,y,209,109)
            local ok=a.xp>=need and (tier==1 or a.path==path)
            panel(l,y,209,109,active and {47,82,52} or ink,hot and cream or active and jade or ok and gold or silver)
            text(f,d[1],l+104,y+7,18,active and jade or gold,189)
            wrap(b,d[2],l+104,y+31,187,14,cream,4)
            text(b,active and "Изучено" or ok and "Изучить" or a.xp<need and ("Нужно опыта   "..need) or "Нужна I ступень",l+104,y+86,14,active and jade or ok and gold or silver,185)
        end
        g.setColor(a.path==path and jade or silver)
        g.polygon("fill",l+98,91,l+110,91,l+104,100)
    end
    text(b,v.error and "Не удалось записать выбор" or v.info or "За успешное применение +1 опыта",122,218,16,gold,410)
    text(b,old and "Выбор и базовые улучшения остались в списке" or "Дополнительное место    ·    ЛКМ или D в бою",122,241,15,cream,410)
end
local function rect(R,w,h)
    local gui=R.game.game_gui
    local extra=gui.window:ci("power_button_4")
    if extra and not extra.hidden then return w-91,h-103,69 end
    return 389,h-82,69
end
function M.key(R,game,k,rep)
    local s=R.magic
    if not s or not s.card then return end
    local gui=game.game_gui
    if k=="d" and not game.store.paused and not gui.gui_hud_hidden and not R.ui.open and not R.shop.open and
        (gui.mode=="IDLE" or gui.mode==GUI_MODE_RALLY_HERO or gui.mode==GUI_MODE_RALLY_RE or (gui.mode or ""):match("^POWER_")) then
        if not rep then
            if gui.mode~="IDLE" then gui.c_deselect() end
            if R.time>=s.ready then
                if R.field then R.field.mode=nil end
                if R.pet then R.pet.selected=false end
                s.aim=not s.aim
            end
        end
        return true
    elseif s.aim and not rep then
        s.aim=false
        if k=="escape" or k=="s" then return true end
    end
end
function M.press(R,game,x,y,b)
    local s=R.magic
    if not s or not s.card or R.ui.open then return end
    local sk=R.pack.ui.skin
    local z,w,h=sk.metrics()
    local l,t,size=rect(R,w,h)
    if sk.inside(l,t,size,size,x/z,y/z) then
        if b==1 then M.key(R,game,"d",false) else s.aim=false end
        return true
    end
    if not s.aim then return end
    if b~=1 then s.aim=false return true end
    local ctx=battle_point(game,x,y)
    if not ctx then s.aim=false return end
    local u,v=game.game_gui:s2g(ctx)
    if not R.pack.spells.cast(R,{x=u,y=v}) then
        R.ui.notice=s.id==4 and "Нужна наземная цель" or "Нет подходящей цели"
        R.ui.noticeEnd=R.time+1.4
    end
    return true
end
function M.hud(R,z,w,h,mx,my)
    local s=R.magic
    if not s or not s.card or R.ui.open then return end
    local sk=R.pack.ui.skin
    local x,y,size=rect(R,w,h)
    local f,b=R.ui.font,R.ui.body
    local card=s.card
    local a=s.data[s.id]
    local hover=sk.inside(x,y,size,size,mx,my)
    local wait=R.pack.fieldworks.seconds(s.ready-R.time)
    sk.panel(x,y,size,size,ink,s.aim and jade or hover and cream or gold)
    icon(R,s.id,x+34,y+33,65,R.time)
    if wait>0 then
        sk.shape(x+3,y+3,size-6,size-7,{16,14,24,164},7)
        sk.text(f,wait.."с",x+35,y+18,27,cream,55)
    end
    sk.panel(x+19,y+53,31,20,slate,silver)
    sk.text(b,"D",x+34,y+54,14,cream,22)
    if hover or s.aim then
        local l=max(6,min(w-343,x-115))
        if s.aim and not hover then
            sk.panel(l,y-42,337,35,ink,silver)
            sk.text(b,"ЛКМ   применить     ПКМ   отменить",l+168,y-35,16,cream,317)
        else
            local top=y-159-a.tier*52
            sk.panel(l,top,337,152+a.tier*52,ink,silver)
            sk.text(f,card.name.."   ·   "..card.cd.." с",l+168,top+9,21,gold,311)
            sk.wrap(b,card.body,l+168,top+38,307,16,cream,4)
            for i=1,a.tier do
                local d=card[a.path][i]
                sk.wrap(b,d[1].."   "..d[2],l+168,top+104+52*(i-1),305,15,jade,3)
            end
            sk.text(b,"Опыт  "..a.xp.."/5     ·     ЛКМ или D",l+168,y-37,16,gold,301)
        end
    end
end
M.rect=rect
return M
