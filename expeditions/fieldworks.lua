-- Three relocatable field emplacements with no change to native tower slots.
local M={}
local E=require("entity_db")
local P=require("path_db")
local band=require("bit").band
local min,max,floor=math.min,math.max,math.floor
local g=love.graphics
local function range(p,q) return (p.x-q.x)^2+((p.y-q.y)/.76)^2 end
local function active(v)
    local n=v.nav_path
    return v.enemy and n and n.pi and n.ni and v.pos and v.health and not v.health.dead and
        v.health.hp>0 and not v.health.ignore_damage and not v.pending_removal and
        not (v.vis and F_RANGED and band(v.vis.bans or 0,F_RANGED)~=0) and P:is_node_valid(n.pi,n.ni)
end
local function damage(R,a,e,v,kind)
    local d=E:create_entity("damage")
    d.target_id=e.id d.source_id=a.id
    d.damage_type=kind d.value=floor(v+.5)
    table.insert(R.battle.damage_queue,d)
end
function M.start(R,game)
    local st=game.store
    local level=st.level_idx
    if R.frontier and st.level_mode==GAME_MODE_CAMPAIGN and (level==3 or level==6) then level=17 end
    R.field=nil
    if st.level_mode~=GAME_MODE_CAMPAIGN or not level or level<1 or level>24 then return end
    local force=({9,14,16,19,24,28,30,31,34,36,39,41,44,47,50,53,56,60,55,59,61,64,67,70})[level]
    R.field={when=0,mode=nil,enabled=R.pack.roster and R.pack.roster.load(R) or {b=true,v=true,n=true},
        n={name="Родник",key="n",power=14+floor(force*.25),r=168,period=3,delay=16,ready=0,cycle=0,price=160},
        b={name="Дозорная башня",key="b",power=force,r=220,period=1.05,delay=12,ready=0,cycle=0},
        v={name="Огненный маяк",key="v",power=floor(force*1.65),r=197,period=1.85,delay=14,ready=0,cycle=0}}
end
local function valid(R,key,p,pad)
    if not R.field or not R.field[key] or not p or not p.x then return false end
    local old=R.field[key]
    if not R.field.enabled[key] or old.ready>R.time then return false end
    if pad and (R.battle.entities[pad.id]~=pad or not pad.tower or pad.tower.type~="holder" or pad.pending_removal or pad.tower.upgrade_to or pad.tower.blocked or (pad.tower.block_count or 0)>0 or pad.expeditionOwner) then return false end
    if not old.p and not old.paid and (old.price or 0)>(R.battle.player_gold or 0) then return false end
    for _,k in ipairs({"b","v","n"}) do
        local other=R.field[k]
        if k~=key and other.p and range(other.p,p)<52^2 then return false end
    end
    local near=false
    for _,e in pairs(R.battle.entities) do
        if e.tower and e.pos then
            local r=range(e.pos,p)
            if e~=pad and r<49^2 then return false end
            if r<280^2 then near=true end
        end
    end
    return near
end
local function release(t)
    local pad=t.pad
    if not pad then return end
    pad.expeditionOwner=nil
    if pad.ui then pad.ui.can_click,pad.ui.can_select=t.click,t.select end
    for _,v in ipairs(t.sprites) do v[1].hidden=v[2] end
    t.sprites=nil t.pad=nil
end
function M.place(R,key,p,pad)
    if R.battle.paused or R.battle.game_outcome or not valid(R,key,p,pad) then return false end
    local t=R.field[key]
    if not t.p and t.price and not t.paid then t.paid=true R.battle.player_gold=R.battle.player_gold-t.price end
    release(t)
    if pad then
        t.pad=pad pad.expeditionOwner=key
        if pad.ui then
            t.click,t.select=pad.ui.can_click,pad.ui.can_select
            pad.ui.can_click,pad.ui.can_select=false,false
        end
        t.sprites={}
        for _,v in ipairs(pad.render and pad.render.sprites or {}) do
            t.sprites[#t.sprites+1]={v,v.hidden} v.hidden=true
        end
    end
    t.p={x=p.x,y=p.y}
    t.ready=R.time+t.delay t.fire=R.time+1.35
    t.cycle=0 t.born=R.time t.targets=nil t.angle=0 t.shots=t.shots or 0
    R.field.mode=nil
    return true
end
local function operator(R)
    local source=R.pet and R.pet.e
    if source and source.health and not source.health.dead and source.health.hp>0 then return source end
    local anchor
    for _,e in pairs(R.battle.entities) do
        if e.hero and not e.enemy and e.health and not e.health.dead and e.health.hp>0 and not e.pending_removal then return e end
        if e.tower and not e.enemy and not e.pending_removal and (not anchor or e.id<anchor.id) then anchor=e end
    end
    -- Keep deployed weapons working while the party is awaiting respawn.
    return anchor
end
M.operator=operator
-- Explicit second use after the purchase. Preserve the charge on an empty field.
function M.seconds(left)
    -- Avoid showing a phantom extra second immediately after the cast.
    if left<=0 then return 0 end
    return max(1,math.ceil(left-1e-6))
end
function M.special(R,key,focus)
    local f=R.field
    local t=f and f[key]
    if not t or not t.master or R.battle.paused or R.battle.game_outcome then return false,"Сначала улучши башню" end
    if focus and key~="b" then return false,"Только для дозорной башни" end
    if t.cool and t.cool>R.time then return false,"Перезарядка   "..M.seconds(t.cool-R.time).." с" end
    local source=operator(R)
    if not source then return false,"Командир ещё не в бою" end
    local list={}
    for _,e in pairs(R.battle.entities) do
        if active(e) and (not focus or range(e.pos,t.p)<=t.r*t.r) then
            local n=e.nav_path
            list[#list+1]={v=e,left=P:nodes_to_goal(n.pi,n.spi or 1,n.ni)}
        end
    end
    if #list==0 then return false,focus and "Нет цели в радиусе" or "Нет цели" end
    table.sort(list,function(a,b)
        if key=="b" and a.v.health.hp~=b.v.health.hp then return a.v.health.hp>b.v.health.hp end
        if a.left~=b.left then return a.left<b.left end
        return a.v.id<b.v.id
    end)
    t.burst={} t.burst_time=R.time t.focus=focus
    if key=="b" then
        -- A single local target trades map-wide coverage for a concentrated shot.
        for i=1,(focus and 3 or min(3,#list)) do
            local v=list[focus and 1 or i].v
            local n=t.power*7+min(2100,v.health.hp_max*.14)
            damage(R,source,v,n,DAMAGE_TRUE)
            t.burst[i]={x=v.pos.x,y=v.pos.y}
        end
    else
        local seen={}
        for _,a in ipairs(list) do
            local p=a.v.pos
            if not seen[a.v] then
                t.burst[#t.burst+1]={x=p.x,y=p.y}
                for _,b in ipairs(list) do
                    local e=b.v
                    if not seen[e] and range(e.pos,p)<107^2 then
                        seen[e]=true
                        damage(R,source,e,t.power*4.5,DAMAGE_MAGICAL)
                    end
                end
                if #t.burst==3 then break end
            end
        end
    end
    t.cool=R.time+(key=="b" and 29 or 32)
    return true,focus and "Залп в упор" or key=="b" and "Осадная стрела" or "Огни застав"
end
function M.cost(key) return key=="b" and 340 or 380 end
function M.upgrade(R,key)
    local f=R.field
    local t=f and f[key]
    if not t or not t.p then return false,"Сначала поставь башню" end
    if t.master then return false,"Улучшение уже куплено" end
    local price=M.cost(key)
    local st=R.battle
    if st.paused or st.game_outcome or not st.player_gold or st.player_gold<price then
        return false,"Нужно монет  "..price
    end
    st.player_gold=st.player_gold-price
    t.master=true f.mode=nil
    return true,key=="b" and "Осадный клин" or "Огненный след"
end
function M.aim(R,key)
    local field=R.field
    if not field or not field[key] or not field.enabled[key] then return false end
    if field[key].ready>R.time then return true end
    if key=="n" and not field.n.p and not field.n.paid and (R.battle.player_gold or 0)<field.n.price then
        R.ui.notice="Нужно монет  "..field.n.price R.ui.noticeEnd=R.time+1.6
        field.mode=nil return true
    end
    if field.mode==key then field.mode=nil else field.mode=key end
    if R.pet then R.pet.selected=false end
    return true
end
local function spring(R,t)
    if not t.p or R.time<t.fire then return end
    t.fire=R.time+.25
    local wounded={}
    for _,e in pairs(R.battle.entities) do
        local h=e.health
        if not e.enemy and h and e.pos and h.hp>0 and h.hp<h.hp_max and not h.dead and
            not e.pending_removal and R.heroes.is_ally(e) and range(e.pos,t.p)<=t.r^2 then
            wounded[#wounded+1]=e
        end
    end
    if not wounded[1] then return end
    table.sort(wounded,function(a,b)
        local m=a.health.hp/a.health.hp_max-b.health.hp/b.health.hp_max
        return m<0 or (m==0 and a.id<b.id)
    end)
    t.cycle=t.cycle%3+1 t.shots=t.shots+1 t.fired=R.time t.targets={}
    t.fire=R.time+t.period
    for j=1,min(#wounded,t.cycle==3 and 4 or 1) do
        local e=wounded[j]
        e.health.hp=min(e.health.hp_max,e.health.hp+t.power)
        t.targets[j]={x=e.pos.x,y=e.pos.y}
    end
end
function M.tick(R,game,dt)
    local s=R.field
    if not s or dt<=0 or R.time<s.when then return end
    s.when=R.time+.085
    if game.game_gui.mode~="IDLE" then s.mode=nil end
    for _,k in ipairs({"b","v","n"}) do
        local t=s[k]
        if t.pad and (R.battle.entities[t.pad.id]~=t.pad or t.pad.tower.upgrade_to or t.pad.pending_removal) then
            release(t) t.p=nil t.ready=R.time
        end
    end
    spring(R,s.n)
    if not s.b.p and not s.v.p then return end
    local source=operator(R)
    if not source then return end
    for _,key in ipairs({"b","v"}) do
        local t=s[key]
        if t.trail and R.time>=t.trail.next then
            local ash=t.trail
            local count=0
            for _,e in pairs(R.battle.entities) do
                if e.enemy and e.pos and range(ash.p,e.pos)<96^2 and active(e) then
                    damage(R,source,e,t.power*.7,DAMAGE_MAGICAL)
                    count=count+1
                    if count>=7 then break end
                end
            end
            ash.n=ash.n-1 ash.next=R.time+.55
            if ash.n<=0 then t.trail=nil end
        end
        if t.p and t.fire<=R.time then
            local list={}
            for _,e in pairs(R.battle.entities) do
                if e.enemy and e.pos and range(t.p,e.pos)<=t.r*t.r and active(e) then
                    local n=e.nav_path
                    list[#list+1]={e=e,left=P:nodes_to_goal(n.pi,n.spi or 1,n.ni)}
                end
            end
            if #list>0 then
                table.sort(list,function(a,b)
                    if a.left==b.left then return a.e.id<b.e.id end
                    return a.left<b.left
                end)
                t.shots=t.shots+1 t.fired=R.time t.cycle=t.cycle%3+1 t.fire=R.time+t.period
                t.targets={}
                local first=list[1].e
                local power=t.power
                if key=="b" then
                    if t.master and t.cycle==3 then
                        local heavy=first
                        for _,o in ipairs(list) do
                            if o.e.health.hp>heavy.health.hp then heavy=o.e end
                        end
                        damage(R,source,heavy,power*4+min(470,heavy.health.hp_max*.022),DAMAGE_TRUE)
                        t.targets[#t.targets+1]={x=heavy.pos.x,y=heavy.pos.y}
                    end
                    local arrows=t.cycle==3 and 5 or 2
                    for i=1,min(arrows,#list) do
                        local e=list[i].e
                        damage(R,source,e,power*(i==1 and 1.65 or 1),t.cycle==3 and DAMAGE_TRUE or DAMAGE_PHYSICAL)
                        t.targets[#t.targets+1]={x=e.pos.x,y=e.pos.y}
                    end
                else
                    local best,count=first,0
                    for i=1,min(9,#list) do
                        local n=0
                        for _,o in ipairs(list) do if range(o.e.pos,list[i].e.pos)<79^2 then n=n+1 end end
                        if n>count then best,count=list[i].e,n end
                    end
                    local n=0
                    for _,o in ipairs(list) do
                        if range(o.e.pos,best.pos)<79^2 then
                            damage(R,source,o.e,power*(count==1 and 2 or 1),DAMAGE_MAGICAL)
                            n=n+1
                            if n==6 then break end
                        end
                    end
                    t.targets[1]={x=best.pos.x,y=best.pos.y}
                    if t.master then t.trail={p=t.targets[1],n=3,next=R.time+.5} end
                end
                local p=t.targets[1]
                t.angle=math.atan2(-(p.y-t.p.y)+9,p.x-t.p.x)
            end
        end
    end
end
local ink={48,29,25}
local metal={98,128,139}
local gold={233,164,62}
local glow={255,237,157}
local timber={144,76,45}
local stone={183,162,124}
local function line(c,w,...) g.setColor(c) g.setLineWidth(w) g.line(...) end
local function block(c,...)
    g.setColor(c) g.polygon("fill",...)
    g.setColor(ink) g.setLineWidth(1.3) g.polygon("line",...)
end
local function post(t,tm)
    local lift=t.born and min(1,(tm-t.born)*1.5) or 1
    local r=t.fired and max(0,1-(tm-t.fired)/.34) or 0
    g.setColor(35,21,17,94) g.ellipse("fill",0,1,23,8,24)
    g.translate(0,4*(1-lift)) g.scale(1,.78+.22*lift)
    block(stone,-19,0,-15,-9,15,-9,19,0,10,5,-11,5)
    block(metal,-14,-2,-10,-20,11,-20,14,-2,7,1,-7,1)
    block(timber,-5,1,-4,-12,4,-12,5,1)
    line(ink,2,-13,-6,-5,-5) line(ink,2,6,-5,13,-6)
    block(gold,-16,-20,-11,-24,11,-24,16,-20,15,-15,-15,-15)
    if t.master then
        block(glow,-4,-10,0,-15,4,-10,0,-5)
    end
    if t.key=="n" then
        local leaf={78,183,116}
        local v=math.sin(tm*3)*2-r*4
        block(leaf,-5,-22,-17,-32,-9,-31,0,-24,8,-31,17,-32,7,-22)
        block(gold,-13,-22,-8,-17,9,-17,13,-22)
        block({80,227,208},0,-45+v,7,-32+v,5,-27+v,0,-25+v,-6,-29+v,-6,-34+v)
        line(glow,2,-1,-38+v,-3,-33+v)
        line(leaf,2.4,-12,-11,-6,-11)
        line(leaf,2.4,-9,-14,-9,-8)
    elseif t.key=="b" then
        g.translate(0,-21) g.rotate(t.angle)
        g.translate(-r*4,0)
        line(ink,6,-12,0,18,0) line(timber,3,-11,0,18,0)
        line(ink,5,-3,-14,7,-9,10,0,7,9,-3,14)
        line(gold,2.4,-3,-14,7,-9,10,0,7,9,-3,14)
        line(ink,1,-3,-14,-9,0,-3,14)
        block(glow,12,-4,23,0,12,4)
        g.setColor(ink) g.circle("fill",-2,0,4)
        g.setColor(t.cycle==2 and glow or gold) g.circle("fill",-2,0,2.7)
    else
        local h=math.sin(tm*7)*2+r*6
        block({190,66,34},-10,-22,-9,-34,-4,-30,2,-44-h,10,-29,8,-21,0,-18)
        g.setColor(255,157,25) g.polygon("fill",-7,-24,1,-37-h,6,-27,4,-22,-4,-22)
        g.setColor(glow) g.ellipse("fill",0,-26,3.8,5+r*1.4)
        block(timber,-13,-25,-7,-19,7,-19,13,-25,10,-16,-10,-16)
        line(gold,2,-9,-19,9,-19)
    end
end
M.post=post
function M.draw(R,game)
    local s=R.field
    if not s then return end
    local gui=game.game_gui
    local zoom=game.camera.zoom*game.game_scale
    g.push("all") g.setLineJoin("bevel")
    for _,t in ipairs({s.b,s.v,s.n}) do
        if t.p then
            local x,y=gui:g2s(t.p)
            g.push() g.translate(x,y) g.scale(zoom) post(t,R.time) g.pop()
            if t.burst and R.time-t.burst_time<.56 then
                local fraction=(R.time-t.burst_time)/.56
                for i,target in ipairs(t.burst) do
                    local a,b=gui:g2s(target)
                    if t.key=="b" then
                        local delta=t.focus and (i-2)*zoom*10 or 0
                        line({255,241,172,226*(1-fraction)},zoom*2.6,x,y-25*zoom,(x+a)/2+delta,(y+b)/2-19*zoom-delta,a,b-12*zoom)
                    else
                        g.setColor(255,154,46,242*(1-fraction)) g.setLineWidth(zoom*2)
                        local radius=107*zoom*min(1,fraction*2+.04)
                        g.ellipse("line",a,b,radius,radius*.76)
                    end
                end
            end
            if t.trail then
                local tx,ty=gui:g2s(t.trail.p)
                g.setColor(238,117,43,20+6*t.trail.n)
                g.ellipse("fill",tx,ty,96*zoom,73*zoom)
                g.setColor(246,131,38,120) g.setLineWidth(zoom)
                g.ellipse("line",tx,ty,96*zoom,73*zoom)
            end
            local elapsed=t.fired and R.time-t.fired or 10
            if elapsed<.3 and t.targets then
                local f=elapsed/.3
                for _,p in ipairs(t.targets) do
                    local a,b=gui:g2s(p)
                    local c=t.key=="n" and {105,255,194,225*(1-f)} or t.key=="b" and {255,233,163,193*(1-f)} or {255,145,27,222*(1-f)}
                    line(c,zoom*2,x,y-22*zoom,a,b-12*zoom)
                    if t.key=="v" then
                        g.setColor(c) g.ellipse("line",a,b,zoom*f*79,zoom*f*60)
                    end
                end
            end
        end
    end
    if s.mode and not game.store.paused then
        local x,y=love.mouse.getPosition()
        local ctx=battle_point(game,x,y)
        local tx,ty
        if ctx then tx,ty=gui:s2g(ctx) end
        g.setColor(tx and valid(R,s.mode,{x=tx,y=ty}) and {159,238,85,155} or {249,79,49,185})
        local radius=s[s.mode].r*zoom
        g.setLineWidth(zoom*1.4) g.ellipse("line",x,y,radius,radius*.76,64)
        g.circle("fill",x,y,6*zoom)
    end
    g.pop()
end
return M