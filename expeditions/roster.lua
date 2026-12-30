-- Field cards share the tower room's grid, leaving the five native choices intact.
local M={}
local g=love.graphics
local keys={"b","v","n"}
local info={
    b={"Дозорная башня","Два болта за залп. Каждый третий залп пробивает броню и поражает до пяти целей.",{37,94,123}},
    v={"Огненный маяк","Ищет скопления врагов. Удар по одиночной цели наносит двойной урон.",{136,60,28}},
    n={"Родник","Каждые 3 с лечит самого раненого. Каждый третий импульс лечит до четырёх бойцов.",{31,100,81}}
}
local gold,ivory,mint={255,201,83},{255,245,213},{149,252,159}
local wood,dark,steel={60,42,29},{42,31,21},{145,142,163}
local function filename(slot) return "FieldDeck-"..slot..".txt" end
local function encode(deck)
    return (deck.b and "1" or "0")..(deck.v and "1" or "0")..(deck.n and "1" or "0")
end
function M.load(R)
    local idx=R.pack.career.slot()
    local name=idx and filename(idx)
    local s=name and love.filesystem.isFile(name) and love.filesystem.read(name)
    if not s or not s:match("^[01][01][01]$") then s="111" end
    return {b=s:sub(1,1)=="1",v=s:sub(2,2)=="1",n=s:sub(3)=="1"}
end
local function toggle(R,v)
    local idx=R.pack.career.slot()
    local k=v.k
    if not idx or v.slot~=idx or not k then return end
    local name=filename(idx)
    v.deck[k]=not v.deck[k]
    local data=encode(v.deck)
    v.error=not love.filesystem.write(name,data) or love.filesystem.read(name)~=data
    if v.error then v.deck=M.load(R) end
end
local function icon(R,k,x,y,size,clock)
    g.push("all") g.translate(x,y) g.scale(size)
    R.pack.fieldworks.post({key=k,angle=-.41,cycle=2},clock)
    g.pop()
end
M.icon=icon
local function draw(R,v)
    local sk=R.pack.ui.skin
    local panel,text,wrap=sk.panel,sk.text,sk.wrap
    local w,h=g.getDimensions()
    local z=math.min(w/1024,h/768)
    local mx,my=love.mouse.getPosition()
    mx,my=(mx-w/2)/z,(my-h/2)/z
    g.translate(w/2,h/2) g.scale(z,z)
    v.boxes={}
    local function box(id,x,y,a,b)
        v.boxes[#v.boxes+1]={w/2+x*z,h/2+y*z,a*z,b*z,id}
        return sk.inside(x,y,a,b,mx,my)
    end
    local tick=love.timer.getTime()
    local f,b=v.font,v.body
    for i,k in ipairs(keys) do
        local x=-95+(i-1)*61.5
        local hover=box(k,x,-135,52,52)
        panel(x,-135,52,52,info[k][3],v.k==k and gold or hover and ivory or steel)
        icon(R,k,x+26,-90,.88,tick)
        if v.deck[k] then
            g.setColor(25,41,23,255) g.circle("fill",x+46,-89,9)
            g.setColor(mint) g.setLineWidth(3) g.line(x+41,-89,x+45,-85,x+51,-94)
        end
    end
    text(b,"Полевые башни",121,-127,18,gold,159,true)
    text(b,"Выбор на весь поход",121,-107,14,ivory,172,true)
    if not v.k then return end
    local k=v.k
    local a=info[k]
    local fam=R.pack.workshop.families[k]
    box("shield",-349,-70,698,345)
    panel(-349,-70,698,345,wood,steel)
    panel(-340,-61,242,325,dark)
    text(f,a[1],-219,-49,24,gold,220)
    icon(R,k,-219,86,2.4,tick)
    wrap(b,a[2],-219,109,214,16,ivory,4)
    text(b,(k=="n" and "160 монет" or "Бесплатно").."    ·    "..k:upper(),-219,184,17,gold,207)
    local hover=box("equip",-329,209,220,43)
    panel(-329,209,220,43,v.deck[k] and {72,69,85} or {54,104,61},hover and ivory or gold)
    text(f,v.deck[k] and "Убрать из набора" or "Взять в бой",-219,218,21,ivory,202)
    text(f,"Улучшения в бою",-80,-53,25,gold,318,true)
    local back=box("back",301,-60,35,34)
    panel(301,-60,35,34,{73,67,84},back and gold or steel)
    text(b,"×",318,-56,23,ivory,29)
    for i=1,5 do
        local y=-16+(i-1)*50
        local d=R.pack.workshop.upgrades[fam[i+1]]
        text(f,d[1],-79,y,18,gold,248,true)
        text(b,d[2].." мон.   ·   "..d[3].." с",199,y,15,ivory,130,true)
        local _,lines=b:getWrap(d[4],403*b:getHeight()/14)
        for j,line in ipairs(lines) do text(b,line,-79,y+19+(j-1)*14,14,ivory,404,true) end
    end
    text(b,v.error and "Не удалось сохранить выбор" or "Дополнительные места   ·   По одной башне каждого вида",122,238,15,v.error and {255,135,125} or mint,401)
end
function M.install(R)
    local director=require("director")
    local room,v,locked,power
    local function visible()
        local screen=director.active_item
        if R.failed.towerRoom or not screen or screen~=package.loaded.screen_map or not screen.window then room=nil v=nil return end
        if not room or room.parent~=screen.window then room=screen.window:ci("tower_room_view") end
        if not power or power.parent~=screen.window then power=screen.window:ci("power_room_view") end
        local magic=power and not power.hidden
        if not magic and (not room or room.hidden) then v=nil return end
        if not v or v.magic~=magic or v.slot~=R.pack.career.slot() then
            v={slot=R.pack.career.slot(),magic=magic,deck=magic and R.pack.spells.load(R) or M.load(R),boxes={},font=require("klove.font_db"):f("hud",40),
                body=g.newFont("_assets/kr6-desktop/fonts/DroidSansBold.ttf",30)}
        end
        if magic then
            if not v.schools then v.schools=R.pack.legacy.load(R) end
            v.focus=R.pack.legacy.index[power.unit_shown] or v.focus or 1
        end
        return v
    end
    local present,down,up,key,keyUp=g.present,love.mousepressed,love.mousereleased,love.keypressed,love.keyreleased
    local captured={}
    function g.present(...)
        local function render()
            local current=visible()
            if current then
                g.push("all") locked=true g.origin() g.setScissor() g.setShader()
                if current.magic then R.pack.grimoire.room(R,current) else draw(R,current) end
            end
        end
        if director.active_item==package.loaded.screen_map and director.active_item then
            local ok,err=pcall(render)
            if locked then g.pop() locked=false end
            if not ok then R.failed.towerRoom=err R.log("towerRoom ERROR "..err) end
        elseif v then v=nil room=nil end
        return present(...)
    end
    function love.mousepressed(x,y,b,...)
        local state=visible()
        if state then
            for i=#state.boxes,1,-1 do
                local box=state.boxes[i]
                if R.pack.ui.skin.inside(box[1],box[2],box[3],box[4],x,y) then
                    local act=box[5]
                    if b==2 or act=="back" then state.k=nil
                    elseif b==1 and state.magic then R.pack.grimoire.action(R,state,act)
                    elseif b==1 and act=="equip" then toggle(R,state)
                    elseif b==1 and info[act] then state.k=act end
                    captured[b]=true return
                end
            end
            state.k=nil state.boxes={}
        end
        if down then return down(x,y,b,...) end
    end
    function love.mousereleased(x,y,b,...)
        if captured[b] then captured[b]=nil return end
        if up then return up(x,y,b,...) end
    end
    function love.keypressed(k,sc,rep,...)
        if visible() then
            local a=sc or k
            if v.magic then
                if v.k and (k=="escape" or k=="left" or k=="right" or k=="return") then
                    if not rep then
                        if k=="escape" then v.k=nil
                        elseif k=="return" then R.pack.grimoire.action(R,v,"equip")
                        elseif v.k>4 then R.pack.grimoire.action(R,v,5+(v.k-5+(k=="left" and -1 or 1))%12)
                        else R.pack.grimoire.action(R,v,1+(v.k-1+(k=="left" and -1 or 1))%4) end
                    end
                    captured[k]=true return
                end
            elseif info[a] or v.k and (k=="escape" or k=="return" or k=="left" or k=="right") then
                if not rep then
                    if info[a] then v.k=a
                    elseif k=="escape" then v.k=nil
                    elseif k=="return" then toggle(R,v)
                    else v.k=keys[1+(({b=0,v=1,n=2})[v.k]+(k=="left" and -1 or 1))%3] end
                end
                captured[k]=true return
            end
        end
        if key then return key(k,sc,rep,...) end
    end
    function love.keyreleased(k,...)
        if captured[k] then captured[k]=nil return end
        if keyUp then return keyUp(k,...) end
    end
end

local function holder(R,game)
    local gui=game.game_gui
    local e=gui.selected_entity
    if R.field and gui.mode=="TOWER_MENU" and not game.store.paused and not gui.gui_hud_hidden and
       e and e.pos and e.tower and e.tower.type=="holder" and not e.expeditionOwner and not e.tower.upgrade_to and
       not e.tower.blocked and (e.tower.block_count or 0)==0 then return e end
end
local function rows(R,game,pad)
    local z,w,h=R.pack.ui.skin.metrics()
    local x,y=game.game_gui:g2s(pad.pos)
    x,y=x/z,y/z
    local list={}
    for _,k in ipairs(keys) do if R.field.enabled[k] then list[#list+1]=R.field[k] end end
    local a=x>w/2 and x-426 or x+177
    local top=math.max(58,math.min(h-91-62*#list,y-31*#list-42))
    return list,a,top,z
end
function M.build(R,game)
    local pad=holder(R,game)
    if not pad then return end
    local list,x,y,z=rows(R,game,pad)
    if #list==0 then return true end
    local sk=R.pack.ui.skin
    local mx,my=love.mouse.getPosition()
    g.scale(z,z)
    sk.panel(x,y,250,42+#list*62,wood,steel)
    sk.text(R.ui.font,"Полевые башни",x+125,y+7,20,gold,224)
    for i,t in ipairs(list) do
        local top=y+32+(i-1)*62
        local hot=sk.inside(x+7,top,236,58,mx/z,my/z)
        local wait=R.pack.fieldworks.seconds(t.ready-R.time)
        local cost=(not t.paid and t.price or 0)
        local label=wait>0 and ("Перенос через "..wait.." с") or t.p and "Перенести" or cost==0 and "Построить бесплатно" or ("Построить   "..cost.." мон.")
        sk.panel(x+7,top,236,58,dark,hot and gold or steel)
        icon(R,t.key,x+39,top+47,.94,R.time)
        sk.text(R.ui.font,t.name,x+66,top+6,18,ivory,162,true)
        sk.text(R.ui.body,label,x+66,top+31,15,wait>0 and steel or cost>game.store.player_gold and {255,135,118} or mint,162,true)
    end
    return true
end
function M.press(R,game,x,y,b)
    local pad=holder(R,game)
    if not pad or b~=1 then return end
    local list,l,top,z=rows(R,game,pad)
    if #list==0 or not R.pack.ui.skin.inside(l,top,250,42+#list*62,x/z,y/z) then return end
    for i,t in ipairs(list) do
        if R.pack.ui.skin.inside(l+7,top+32+(i-1)*62,236,58,x/z,y/z) then
            if R.pack.fieldworks.place(R,t.key,pad.pos,pad) then
                game.game_gui.c_deselect()
                R.ui.notice="ЛКМ по башне   ·   Улучшения" R.ui.noticeEnd=R.time+3
            end
            break
        end
    end
    return true
end
function M.inspect(R,game,x,y,b)
    if not R.field or game.game_gui.mode~="IDLE" or b~=1 or R.ui.open or R.field.mode then return end
    local z=game.game_scale*game.camera.zoom
    for _,k in ipairs(keys) do
        local t=R.field[k]
        if t.p then
            local u,v=game.game_gui:g2s(t.p)
            if math.abs(x-u)<24*z and y>=v-42*z and y<=v+7*z then
                return R.pack.workshop.inspect(R,k)
            end
        end
    end
end
return M
