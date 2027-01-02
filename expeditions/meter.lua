-- Damage belongs to a deployed tower or hero, never to an individual summon.
local M={}
local floor,min,max=math.floor,math.min,math.max
local function active(e)
    local t=e and e.tower
    return e and not e.enemy and not e.pending_removal and not e.tower_holder
        and ((e.hero and not e.is_clone and type(e.hero)=="table" and not e.hero.is_clone)
          or type(t)=="table" and not t.sell and not t.destroy and (tonumber(t.level) or 1)>0)
end
function M.start(R)
    R.meter={rows={},byUnit=setmetatable({},{__mode="k"}),bySite={},owners={},top={},refresh=0}
end
local function ensure(m,e)
    if m.byUnit[e] then return m.byUnit[e] end
    local site=e.hero and ("hero:"..(e.template_name or e.id)) or e.tower and e.tower.holder_id
    if not site and e.tower and e.pos then site=e.pos.x..","..e.pos.y end
    local prev=site and m.bySite[site]
    local row=prev
    if row then
        local old=row.unit
        local tower=old.tower
        if e.hero then
            if not (old.pending_removal or old.health and old.health.dead or row.retired) then row=nil end
        elseif not tower or tower.sell or tower.destroy or
            not (tower.upgrade_to or (tonumber(e.tower.level) or 0)>(tonumber(tower.level) or 0)) then
            row=nil
        end
    end
    if not row then
        row={total=0,seconds=0,seq=#m.rows+1}
        m.rows[row.seq]=row
    end
    row.unit,row.retired,row.title=e,nil,nil
    if site then m.bySite[site]=row end
    m.byUnit[e]=row
    return row
end
-- Charge one attack cycle on the first hit. Subsequent impacts share
-- overlapping time, including area hits, DoTs and multiple soldiers.
local function cycle(e)
    local best
    for _,k in ipairs({"ranged","melee","attacks"}) do
        local lane=e[k]
        if type(lane)=="table" then
            local list=lane.attacks or lane.list or lane
            for _,a in ipairs(list) do
                local cd=not a.disabled and tonumber(a.shared_cooldown and lane.cooldown or a.cooldown)
                if cd and cd>0 and cd<=6 then
                    if a.basic_attack then return cd end
                    best=best and min(best,cd) or cd
                end
            end
        end
    end
    return best or 1
end
function M.read(R,e)
    local m=R.meter
    local row=m and m.byUnit[e]
    if not row then return 0,0 end
    return row.total,row.seconds>0 and row.total/row.seconds or 0,row.seconds
end
local function lookup(m,st,id,depth)
    if not id or depth>6 then return end
    local e=st.entities[id]
    local memo=m.owners[id]
    if not e then return memo and memo.row end
    if e.enemy then return end
    if m.byUnit[e] then return m.byUnit[e] end
    if active(e) then return ensure(m,e) end
    if memo and memo.unit==e then return memo.row end
    local c=e.bullet or e.modifier or e.aura or e.soldier or e.summon or e.reinforcement
    if type(c)~="table" then c=e end
    local primary=c.tower_id or c.xp_dest_id or e.tower_id or e.xp_dest_id
    local secondary=c.source_id or e.source_id
    local other=c.owner_id or c.hero_id or e.owner_id or e.spawner_id
    local row
    if primary and primary~=id then row=lookup(m,st,primary,depth+1) end
    if not row and secondary and secondary~=id then row=lookup(m,st,secondary,depth+1) end
    if not row and other and other~=id then row=lookup(m,st,other,depth+1) end
    if row then m.owners[id]={row=row,unit=e} end
    return row
end
function M.watch(R,st,e)
    local m=R.meter
    if not e.id or e.enemy then return end
    if active(e) then
        local row=ensure(m,e)
        if not m.owners[e.id] then m.owners[e.id]={row=row,unit=e} end
    elseif (e.soldier or e.bullet or e.modifier or e.aura or e.summon) and not m.owners[e.id] then
        lookup(m,st,e.id,0)
    end
end
function M.credit(R,st,d,n)
    local m=R.meter
    local row=lookup(m,st,d.xp_dest_id,0) or lookup(m,st,d.source_id,0)
    if not row or n<=0 then return end
    local now=st.tick_ts
    local src=st.entities[d.source_id]
    local span=cycle(src and src.soldier and src or row.unit)
    local dt=row.at and max(0,now-row.at) or span
    row.seconds=row.seconds+min(dt,span)
    row.at=now
    row.total=row.total+n
    return row.unit
end
function M.refresh(R,st)
    local m=R.meter
    if st.tick_ts<m.refresh then return end
    m.refresh=st.tick_ts+.25
    local list={}
    for _,row in ipairs(m.rows) do
        local e=row.unit
        local gone=st.entities[e.id]~=e or not active(e)
        if gone then row.retired=true
        elseif not (e.health and e.health.dead) and not (e.ui and (e.ui.can_select==false or e.ui.can_click==false)) then
            list[#list+1]=row
        end
    end
    table.sort(list,function(a,b)
        if a.total==b.total then return a.seq<b.seq end
        return a.total>b.total
    end)
    for i=#list,6,-1 do list[i]=nil end
    m.top=list
    for id,link in pairs(m.owners) do
        if st.entities[id]~=link.unit then
            link.expire=link.expire or st.tick_ts+3
            if st.tick_ts>=link.expire or st.entities[id] then m.owners[id]=nil end
        end
    end
end
-- Match the existing info bar's ink outline, warm metal and HUD lettering.
local function text(g,font,title,x,y,w,h,align,r,b,c)
    local width=max(1,font:getWidth(title))
    local scale=min(h/font:getHeight(),w/width)
    local l=x+(w-width*scale)*align
    local top=y+(h-font:getHeight()*scale)*.5
    g.setColor(17,11,19,255)
    g.print(title,l-1,top,0,scale,scale)
    g.print(title,l+1,top,0,scale,scale)
    g.print(title,l,top+1,0,scale,scale)
    g.setColor(r,b,c,255)
    g.print(title,l,top,0,scale,scale)
end
local function plate(g,x,y,w,h)
    g.setColor(15,10,19,240)
    g.rectangle("fill",x,y+1,w,h,7)
    g.setColor(126,84,48,255)
    g.rectangle("fill",x+1,y+1,w-2,h-2,6)
    g.setColor(42,32,37,249)
    g.rectangle("fill",x+2,y+2,w-4,h-4,5)
    g.setColor(247,184,80,240)
    g.rectangle("fill",x+8,y+1,w-16,1)
end
local function name(row,ru)
    if row.title then return row.title end
    local e=row.unit
    local id=e.info and e.info.i18n_key or e.template_name or ""
    if type(id)~="string" then id=e.template_name or "" end
    local key=id:upper().."_NAME"
    local title=_ and _(key)
    if not title or title==key then
        local alt=(e.template_name or ""):upper():gsub("_LVL?%d+$","").."_NAME"
        local label=_ and _(alt)
        if label and label~=alt then title=label
        else title=e.hero and (ru and "Герой" or "Hero") or (ru and "Башня" or "Tower") end
    end
    row.title=title
    return title
end
function M.tab(R,bar,g,font,e,ru)
    if not (font and R.meter and active(e)) then return end
    local total,rate=M.read(R,e)
    local w,h=186,22
    local x,y=bar.size.x-w-4,e.hero and -68 or -21
    plate(g,x,y,w,h)
    g.setFont(font)
    local num=string.format("%.1f",rate)
    if ru then num=num:gsub("%.",",") end
    text(g,font,(ru and "УРОН  " or "DMG  ")..floor(total),x+8,y+3,88,16,0,255,219,127)
    g.setColor(143,102,64,255)
    g.rectangle("fill",x+101,y+5,1,12)
    text(g,font,"DPS  "..num,x+105,y+3,w-113,16,1,250,247,228)
end
local function layout(m,w)
    local width,height
    if w._damagePixels then width,height=love.graphics.getDimensions()
    else width,height=w.size.x,w.size.y end
    local k=min(2.6,max(.7,height/768))
    return width-194*k,76*k,182*k,22*k
end
local function visible(R,gui)
    local m=R.meter
    local st=R.battle
    local mode=gui.mode
    return m and st and not st.paused and st.game_over~=true and not gui.gui_hud_hidden
        and mode and mode~=GUI_MODE_FINISHED and mode~=GUI_MODE_CINEMATIC_LOCK
        and mode~=GUI_MODE_TUTORIAL_LOCK and mode~=GUI_MODE_DISABLED and mode~=GUI_MODE_PAUSE
        and mode~=GUI_MODE_NOTIFICATION and mode~=GUI_MODE_SHOP_INGAME
end
-- Advance only the simulation. Keep input, rendering and menu time at 1x.
function M.clock(R,game)
    local sim=game.simulation or package.loaded["klove.simulation"]
    if not (sim and type(sim.update)=="function") or sim.update==R.clockHook then return end
    local update=sim.update
    local function step(self,dt,...)
        local m=R.meter
        if m and m.fast and self.store==R.battle and R.battle==game.store and dt>0
            and visible(R,game.game_gui) and not R.battle.game_outcome then
            update(self,dt,...)
            if self.store~=R.battle or R.battle~=game.store or not visible(R,game.game_gui)
                or R.battle.game_outcome then return end
        end
        return update(self,dt,...)
    end
    R.clockHook,sim.update=step,step
end
local function fastBox(x,y,h)
    return x-2.8*h,y,2.52*h,1.34*h
end
local function pick(R,gui,sx,sy)
    if R.failed.board or not visible(R,gui) then return end
    local m,w=R.meter,gui.window
    if not w or not w._damagePixels and not (w.screen_to_view and w.size) then return end
    local x,y,width,h=layout(m,w)
    local mx,my=sx,sy
    if not w._damagePixels then mx,my=w:screen_to_view(sx-(w.origin and w.origin.x or 0),sy-(w.origin and w.origin.y or 0)) end
    local bx,by,bw,bh=fastBox(x,y,h)
    if R.clockHook and mx>=bx and mx<bx+bw and my>=by and my<by+bh then return -1 end
    if m.hidden then return end
    local i=floor((my-y)/h)
    if mx>=x and mx<=x+width and i>=0 and i<=(m.fold and 0 or #m.top) then return i end
end
function M.click(R,gui,x,y,button,mouse)
    local i=pick(R,gui,x,y)
    if not i then return false end
    if button~=1 then return true end
    local m=R.meter
    if i==-1 then
        m.fast=not m.fast
        R.pack.trace.event(R,nil,"battle-speed",nil,m.fast and "2x" or "1x")
        return true
    end
    if i==0 then m.fold=not m.fold return true end
    local e=m.top[i].unit
    if not active(e) or R.battle.entities[e.id]~=e or e==gui.selected_entity or
        e.ui and (e.ui.can_click==false or e.ui.can_select==false) then return true end
    local ctx={entity=e,from_mouse=true,button="click1"}
    if e.hero and gui.c_select_hero then
        ctx.hero_id=e.id
        mouse(gui.c_select_hero,ctx)
    elseif e.tower and gui.c_select_tower then
        mouse(gui.c_select_tower,ctx,e)
    end
    return true
end
function M.draw(R,gui,g,font,ru)
    if not visible(R,gui) or not font then return end
    local m=R.meter
    local x,y,w,h=layout(m,gui.window)
    local hover=love.mouse and pick(R,gui,love.mouse.getPosition())
    g.setFont(font)
    if R.clockHook then
        local bx,by,bw,bh=fastBox(x,y,h)
        plate(g,bx,by,bw,bh)
        if m.fast or hover==-1 then
            g.setColor(m.fast and 149 or 108,m.fast and 79 or 67,29,255)
            g.rectangle("fill",bx+3,by+3,bw-6,bh-6,4)
        end
        text(g,font,m.fast and "x2" or "x1",bx+h*.58,by+h*.14,bw-h*.8,bh-h*.28,.5,255,m.fast and 233 or 218,m.fast and 104 or 158)
        g.setColor(255,201,87,255)
        for i=0,(m.fast and 1 or 0) do
            local l=bx+h*(.29+i*.23)
            g.polygon("fill",l,by+bh*.30,l+h*.22,by+bh*.5,l,by+bh*.70)
        end
    end
    if not m.hidden then
    plate(g,x,y,w,h*(m.fold and 1 or 1+#m.top))
    g.setColor(92,57,38,245)
    g.rectangle("fill",x+3,y+3,w-6,h-4,4)
    text(g,font,ru and "УРОН ЗА БОЙ" or "DAMAGE DEALT",x+w*.05,y+h*.09,w*.75,h*.81,0,255,215,111)
    text(g,font,m.fold and "+" or "−",x+w*.84,y+h*.04,w*.12,h*.86,.5,255,222,152)
    for i,row in ipairs(m.top) do
        if m.fold then break end
        local selected=gui.selected_entity==row.unit
        local top=y+i*h
        if selected or hover==i then
            g.setColor(132,86,39,200)
            g.rectangle("fill",x+3,top,w-6,h-2,3)
        end
        local bar=(w-14)*row.total/max(1,m.top[1].total)
        g.setColor(214,149,62,selected and 255 or 126)
        if bar>0 then g.rectangle("fill",x+7,top+h-3,bar,1.3) end
        text(g,font,tostring(i),x+w*.02,top,w*.09,h*.82,.5,255,202,99)
        text(g,font,name(row,ru),x+w*.13,top,w*.53,h*.8,0,255,248,225)
        text(g,font,tostring(floor(row.total)),x+w*.68,top,w*.275,h*.82,1,255,222,146)
    end
    end
    -- The root HUD paints after the game's contextual world cursor.
    if hover and love.mouse and (not love.mouse.isVisible or not love.mouse.isVisible()) then
        local sx,sy=love.mouse.getPosition()
        local win=gui.window
        local mx,my=sx,sy
        if not win._damagePixels then mx,my=win:screen_to_view(sx-(win.origin and win.origin.x or 0),sy-(win.origin and win.origin.y or 0)) end
        g.setColor(22,16,22,255)
        g.polygon("fill",mx-1,my-1,mx+12,my+9,mx+6,my+10,mx+3,my+15)
        g.setColor(255,244,197,255)
        g.polygon("fill",mx+1,my+2,mx+9,my+8,mx+5,my+9,mx+3,my+12)
    end
end
function M.bind(R,gui)
    local w=gui.window
    if not w then return end
    if not gui._damageKeys and gui.keypressed then
        local keypress=gui.keypressed
        gui._damageKeys=true
        function gui:keypressed(key,repeatKey,...)
            if key=="tab" and R.meter and R.battle and not R.battle.paused and not self.gui_hud_hidden then
                if repeatKey~=true then
                    local m=R.meter
                    if m.fold then m.fold,m.hidden=false,false else m.hidden=not m.hidden end
                    R.pack.trace.event(R,nil,"board-toggle",nil,m.hidden and "closed" or "open")
                end
                return true
            end
            return keypress(self,key,repeatKey,...)
        end
    end
    if w._damage_table then return end
    local draw,child=w.draw,w.draw_child
    if not draw and not child then return end
    local font=require("klove.font_db"):f("hud",40) or gui.comfort_font
    local g=love.graphics
    w._damage_table,w._damagePixels=true,true
    local serial=0
    local function paint()
        serial=serial+1
        if not visible(R,gui) or R.failed.board then return end
        g.push("all")
        g.origin()
        g.setShader()
        g.setScissor()
        if R.pack.fourth and not R.failed.effects then
            g.push("all")
            local done,why=pcall(R.pack.fourth.draw,R,R.game)
            g.pop()
            if not done then R.failed.effects=tostring(why) end
        end
        local ok,err=pcall(M.draw,R,gui,g,font,gui.locale_at_requirement=="ru")
        g.pop()
        if not ok then
            R.failed.board=tostring(err)
            R.pack.trace.event(R,nil,"meter-error",nil,tostring(err))
        elseif not R.meter.hidden and (not R.meter.painted or R.meter.painted==0 and #R.meter.top>0) then
            R.meter.painted=#R.meter.top
            local x,y=layout(R.meter,w)
            R.pack.trace.event(R,nil,"board-draw",nil,string.format("rows=%d at=%d,%d",#R.meter.top,x,y))
        end
    end
    -- Some renderers call the class draw method directly. The HUD child
    -- is shared by those and the standard window entry point.
    if child then
        function w:draw_child(view,...)
            child(self,view,...)
            if view==gui.layer_gui and view then paint() end
        end
    end
    if draw then
        function w:draw(...)
            local before=serial
            draw(self,...)
            if serial==before then paint() end
        end
    end
end
return M
