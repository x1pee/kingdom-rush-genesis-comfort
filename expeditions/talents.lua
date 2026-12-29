-- Battle-only specializations. No writes to templates or temporary changes
-- to armour, immunity, damage factors, attack schedules or control flags.
local M={}
local E,P
local band=require("bit").band
local min,max,floor=math.min,math.max,math.floor
local paths={
    {"keep","hero","guard",
        {"Живая крепость","Герой при угрозе 5 с возвращает 65% несмертельных потерь и втрое усиливает боевое лечение."},
        {"Под защитой стен","В стойке герой каждые 2 с лечит до трёх раненых союзников рядом. Первый импульс мгновенный."}},
    {"ram","hero","bolt",
        {"Разбег","Пройдя 90 шагов, герой таранит ближайшего наземного врага. Таран заряжается даже в бою."},
        {"Ударная волна","Таран бьёт ещё до трёх врагов вокруг цели. За каждого задетого врага герой лечится."}},
    {"line","unit","blade",
        {"Плечом к плечу","Получив удар рядом с другим бойцом, солдат контратакует наземного врага. Откат 4 с."},
        {"Связка щитов","Контратака ранит второго врага и на 4 с удваивает боевое лечение обоих бойцов."}},
    {"relay","unit","leaf",
        {"Эстафета","Когда у бойца остаётся меньше половины здоровья, он лечит другого раненого союзника рядом."},
        {"Вернуть долг","Боец получает половину переданного лечения. У обоих на 5 с боевое лечение растёт в 2,5 раза."}}
}
function M.install(R)
    E,P=require("entity_db"),require("path_db")
end
function M.start(R,game)
    local s={store=game.store,now=0,nextScan=0,picks={},units={},fx={}}
    R.talentState=s
    R.healing_factor=function(e)
        local state=s.units[e]
        if not state then return 1 end
        local n=(state.stance or 0)>s.now and 3 or 1
        if (state.aura or 0)>s.now then n=max(n,2) end
        if (state.relay or 0)>s.now then n=max(n,2.5) end
        return n
    end
end
local function isHero(e)
    return e.hero or type(e.expedition_role)=="string"
end
local function ally(R,e)
    if not e.pos or e.pending_removal or e.enemy then return false end
    if R.pack.heroes.is_ally(e) then return true end
    local h=e.health
    return type(e.expedition_role)=="string" and h and not h.dead and h.hp>0 and h.hp_max>0
end
function M.offers(R,game)
    local s=R.talentState
    if not s or not game.store then return {} end
    local valid={unit=true}
    for _,e in pairs(game.store.entities or {}) do
        if isHero(e) and not e.pending_removal and not e.enemy then valid.hero=true break end
    end
    -- Heroes may be waiting to enter at wave zero.
    local team=game.store.selected_team
    if type(team)=="table" and next(team) then valid.hero=true end
    local out={}
    local function add(p,stage,previous)
        local k,group=p[1],p[2]
        local card=p[stage+3]
        local id="talent_"..k.."_"..stage
        out[#out+1]={id=id,title=card[1],body=card[2],icon=p[3],take=function()
            if R.talentState~=s or s.picks[group]~=previous then return false end
            s.picks[group]={key=k,tier=stage}
            s.nextScan=0
            if R.log then R.log("talent "..id) end
            return true
        end}
    end
    for _,p in ipairs(paths) do
        local chosen=s.picks[p[2]]
        if valid[p[2]] then
            if not chosen then add(p,1)
            elseif chosen.key==p[1] and chosen.tier==1 then add(p,2,chosen) end
        end
    end
    return out
end
local function d2(a,b)
    local dx,dy=a.x-b.x,(a.y-b.y)/.7
    return dx*dx+dy*dy
end
local function nearest(list,pos,r,skip)
    local best,d=nil,r*r
    for _,e in ipairs(list) do
        if e~=skip then
            local q=d2(pos,e.pos)
            if q<d or (q==d and (not best or e.id<best.id)) then best,d=e,q end
        end
    end
    return best
end
local function wounded(list,e,r,skip)
    local best,frac=nil,1
    for _,u in ipairs(list) do
        if u~=e and not (skip and skip[u]) and u.health.hp<u.health.hp_max and d2(u.pos,e.pos)<=r*r then
            local x=u.health.hp/u.health.hp_max
            if x<frac or (x==frac and best and u.id<best.id) then best,frac=u,x end
        end
    end
    return best
end
local function fx(s,a,b,kind)
    if #s.fx>=48 then return end
    s.fx[#s.fx+1]={from={x=a.x,y=a.y+10},to={x=b.x,y=b.y+10},kind=kind,t=s.now}
end
local function heal(e,amount)
    local h=e.health
    local n=min(h.hp_max-h.hp,floor(amount+.5))
    if n>0 then h.hp=h.hp+n end
    return max(0,n)
end
local function strike(s,e,target,value)
    local hit=E:create_entity("damage")
    hit.source_id,hit.target_id,hit.value=e.id,target.id,floor(value+.5)
    hit.damage_type=DAMAGE_PHYSICAL
    table.insert(s.store.damage_queue,hit)
    fx(s,e.pos,target.pos,"hit")
end
-- Damage is sampled after the game resolves it. Lethal hits cannot resurrect.
local function keep(s,e,u,tier,loss)
    local h=e.health
    if s.now>=u.ready and (loss>=h.hp_max*.18 or h.hp<=h.hp_max*.42) then
        u.stance,u.ready,u.pulse=s.now+5,s.now+23,s.now
        fx(s,e.pos,e.pos,"shield")
    end
    if (u.stance or 0)<=s.now then return end
    if loss>0 then
        u.bank=(u.bank or 0)+loss*.65
        local amount=floor(u.bank)
        u.bank=u.bank-amount
        heal(e,amount)
    end
    if tier==2 and s.now>=u.pulse then
        u.pulse=s.now+2
        local seen={}
        for i=1,3 do
            local friend=wounded(s.allies,e,110,seen)
            if not friend then break end
            seen[friend]=true
            heal(friend,min(32,max(5,friend.health.hp_max*.085)))
            fx(s,e.pos,friend.pos,"heal")
        end
    end
end
local function ram(s,e,u,tier)
    local step=math.sqrt(d2(e.pos,u.pos))
    if step<=60 then u.dist=min(90,u.dist+step) end
    if u.dist<90 or s.now<u.ready then return end
    local t=nearest(s.foes,e.pos,92)
    if not t then return end
    u.dist,u.ready=0,s.now+4
    local power=min(48,15+floor(e.health.hp_max*.055))
    strike(s,e,t,power)
    if tier==2 then
        local n=1
        for _,v in ipairs(s.foes) do
            if v~=t and d2(v.pos,t.pos)<=65^2 then
                strike(s,e,v,power*.65)
                n=n+1
                if n==4 then break end
            end
        end
        heal(e,n*min(10,max(3,e.health.hp_max*.018)))
        fx(s,e.pos,e.pos,"heal")
    end
end
local function line(s,e,u,tier,loss)
    if loss<=0 or s.now<u.ready then return end
    local friend=nearest(s.soldiers,e.pos,65,e)
    if not friend then return end
    local t=nearest(s.foes,e.pos,64)
    if not t then return end
    u.ready=s.now+4
    local amount=min(25,5+e.health.hp_max*.075)
    strike(s,e,t,amount)
    if tier==2 then
        local other=nearest(s.foes,e.pos,64,t)
        if other then strike(s,e,other,amount) end
        u.aura=s.now+4
        s.units[friend].aura=u.aura
        fx(s,e.pos,friend.pos,"shield")
    end
end
local function relay(s,e,u,tier)
    if s.now<u.ready or e.health.hp*2>=e.health.hp_max then return end
    local friend=wounded(s.allies,e,100)
    if not friend then return end
    local n=heal(friend,min(32,max(6,e.health.hp_max*.15)))
    if n<=0 then return end
    fx(s,e.pos,friend.pos,"heal")
    u.ready=s.now+12
    if tier==2 then
        heal(e,n*.5)
        u.relay=s.now+5
        s.units[friend].relay=u.relay
    end
end
local skills={keep=keep,ram=ram,line=line,relay=relay}
local function groundEnemy(e)
    local path,vis,h=e.nav_path,e.vis,e.health
    return e.pos and h and not e.pending_removal and not h.dead and h.hp>0 and not h.ignore_damage
        and vis and vis.flags and band(vis.flags,F_FLYING)==0 and band(vis.bans or 0,F_AREA)==0
        and path and path.pi and path.ni and P:is_node_valid(path.pi,path.ni)
end
function M.tick(R,game,dt)
    local st,s=game.store,R.talentState
    if not s or st~=s.store or not next(s.picks) or st.paused or dt<=0 then return end
    s.now=s.now+dt
    if s.now<s.nextScan then return end
    s.nextScan=s.now+.09
    for i=#s.fx,1,-1 do
        if s.now-s.fx[i].t>=.48 then table.remove(s.fx,i) end
    end
    local units,allies,soldiers,foes={},{},{},{}
    for _,e in pairs(st.entities) do
        if ally(R,e) then
            local u=s.units[e] or {pos={x=e.pos.x,y=e.pos.y},ready=0,dist=0,hp=e.health.hp}
            units[e]=u
            allies[#allies+1]=e
            if not isHero(e) then soldiers[#soldiers+1]=e end
            u.loss=max(0,u.hp-e.health.hp)
        elseif e.enemy and groundEnemy(e) then foes[#foes+1]=e end
    end
    s.units,s.allies,s.soldiers,s.foes=units,allies,soldiers,foes
    for _,e in ipairs(allies) do
        local choice=s.picks[isHero(e) and "hero" or "unit"]
        local u=units[e]
        if choice and not (e.unit and e.unit.is_stunned) then
            skills[choice.key](s,e,u,choice.tier,u.loss)
        end
        u.pos.x,u.pos.y=e.pos.x,e.pos.y
    end
    for e,u in pairs(units) do u.hp=e.health.hp end
end
function M.draw(R,game)
    local s,gui=R.talentState,game.game_gui
    if not s or not gui or gui.gui_hud_hidden or not next(s.picks) then return end
    local g=love.graphics
    local z=(game.camera and game.camera.zoom or 1)*(game.game_scale or 1)
    g.push("all")
    for e,u in pairs(s.units) do
        if (u.stance or 0)>s.now and not e.pending_removal then
            local x,y=gui:g2s(e.pos)
            g.push() g.translate(x,y) g.scale(z,z)
            g.setColor(39,149,187,45) g.ellipse("fill",0,-13,22,25,24)
            g.setLineWidth(1.7) g.setColor(149,243,255,190) g.ellipse("line",0,-13,22,25,24)
            g.setColor(20,46,71,225) g.polygon("fill",-7,-32,7,-32,6,-24,0,-19,-6,-24)
            g.setColor(255,215,119) g.polygon("line",-7,-32,7,-32,6,-24,0,-19,-6,-24)
            g.pop()
        elseif u.dist>=90 then
            local x,y=gui:g2s(e.pos)
            g.setColor(249,202,79,230) g.setLineWidth(max(1,1.8*z))
            g.line(x-6*z,y+4*z,x,y+7*z,x+6*z,y+4*z)
        end
    end
    for _,f in ipairs(s.fx) do
        local t=min(1,(s.now-f.t)/.48)
        local x,y=gui:g2s(f.from)
        local u,v=gui:g2s(f.to)
        local r=(4+10*t)*z
        local alpha=225*(1-t)
        g.setLineWidth(max(1,z*1.6))
        if f.kind=="heal" then g.setColor(130,250,116,alpha)
        elseif f.kind=="shield" then g.setColor(153,233,255,alpha)
        else g.setColor(255,189,72,alpha) end
        if u~=x or v~=y then g.line(x,y,u,v) end
        g.circle("line",u,v,r,14)
    end
    g.pop()
end
return M
