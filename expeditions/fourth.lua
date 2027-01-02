-- Fourth branches live on the deployed tower. Native power indices, rank
-- progression, pricing and all player data are deliberately left alone.
local M={spec={}}
local min,max,floor=math.min,math.max,math.floor
local band=require("bit").band
local function branch(id,ru,en,cost,power,desc,english)
    local s={ru=ru,en=en,cost=cost,power=power,desc={},english={}}
    for i,n in ipairs(power) do
        s.desc[i]=desc:gsub("#",tostring(n))
        s.english[i]=english:gsub("#",tostring(n))
    end
    M.spec[id]=s
end
branch("archers","Огненные стрелы","Fire Arrows",{120,140,160},{3,6,9},
    "Стрелы поджигают цель на 2 с. Огонь наносит # чистого урона каждые 0,5 с. Попадания продлевают горение.",
    "Arrows burn the target for 2s, dealing # true damage every 0.5s. Further hits refresh the burn.")
branch("ranger","Охотничья метка","Hunter's Mark",{110,130,150},{16,32,48},
    "Стрела метит добычу на 6 с. Цели без метки получают ещё # физического урона.",
    "Arrows mark their prey for 6s. Unmarked foes take # extra physical damage.")
branch("crossbows","Раскол души","Soul Fracture",{140,160,180},{8,16,24},
    "Раз в секунду болт наносит до # чистого урона. Бонус растёт с ранами цели и достигает предела при 50% здоровья.",
    "Once per second, bolts deal up to # extra true damage as the victim loses health. Full force at half health or less.")
branch("sniper","Бронебойная пуля","Armor Piercer",{120,150,180},{22,44,66},
    "Раз в 3 с враг в броне получает ещё # чистого урона. При броне от 50% бонус удваивается.",
    "Once every 3s, hitting an armored foe deals # extra true damage. The bonus doubles against 50% armor or more.")
branch("catapult","Камнепад","Rockfall",{140,170,200},{14,28,42},
    "Раз в 5 с на место удара падают три камня по # физического урона. Все три могут попасть в одного врага.",
    "Every 5s, three rocks rain down near the impact for # physical damage each. A lone enemy can take all three.")
branch("culverine","Рикошет","Bank Shot",{100,125,150},{30,60,90},
    "Раз в 3 с ядро отскакивает за край взрыва и наносит # физического урона дальнему наземному врагу.",
    "Every 3s, a cannonball skips past the blast and deals # physical damage to a distant ground enemy.")
branch("wizard","Цепная молния","Chain Lightning",{140,170,200},{16,32,48},
    "Раз в 4 с молния перескакивает с цели ещё на трёх врагов. Каждый разряд наносит # магического урона.",
    "Every 4s, lightning jumps from the target to up to three more foes, dealing # magic damage per jump.")
branch("forger","Закалка","Tempered Steel",{100,125,150},{9,18,27},
    "Кузнец на 4 с закаляет оружие бойца, который сдерживает цель. Удары бойца наносят ещё # чистого урона раз в секунду.",
    "Tempers the weapon of the ally blocking the target for 4s. Their attacks deal # extra true damage once per second.")
branch("alchemist","Гремучая смесь","Volatile Brew",{125,150,175},{25,50,75},
    "Раз в 3 с алхимик помечает врага на 4 с. Следующий удар союзника взрывает смесь и наносит цели # магического урона.",
    "Every 3s, coats an enemy for 4s. The next allied hit detonates the brew for # magic damage to that target.")
branch("sunray_master","Затмение","Eclipse",{115,135,155},{6,12,18},
    "Раз в 1,5 с вспышка тени наносит ещё # чистого урона. Враги с сопротивлением магии получают вдвое больше.",
    "Every 1.5s, a shadow flash deals # extra true damage. Enemies with magic resistance take twice as much.")
branch("light_priestess","Воздаяние","Retribution",{130,155,180},{18,36,54},
    "Раз в 2 с жрица наносит ещё # магического урона врагу, ранившему союзника за последние 5 с.",
    "Every 2s, the priestess deals # extra magic damage to a foe that wounded an ally in the last 5s.")
branch("tree","Живица","Healing Sap",{110,135,160},{22,44,66},
    "Раз в 3 с живица восстанавливает # здоровья самому раненому союзнику рядом с местом удара.",
    "Every 3s, healing sap restores # health to the most wounded ally near the impact.")
branch("knights","Ответный удар","Riposte",{110,130,150},{6,12,18},
    "Получив урон вблизи, рыцарь отвечает ударом на # физического урона. Каждый рыцарь может ответить раз в 1,5 с.",
    "A knight wounded at close range strikes back for # physical damage. Each knight can riposte once every 1.5s.")
branch("elven_barrack","Парный выстрел","Twin Shot",{110,130,150},{18,36,54},
    "Раз в 2 с лучник с башни поддерживает атаку эльфа. Стрела наносит # физического урона соседнему врагу.",
    "Once every 2s, an elven hit calls a second archer to shoot a nearby foe for # physical damage.")
branch("wildcat","Одинокая добыча","Lone Prey",{100,125,150},{12,24,36},
    "Раз в 1,5 с охотницы наносят ещё # чистого урона, если рядом с жертвой нет других врагов.",
    "Once every 1.5s, the hunters deal # extra true damage if no other enemies are close to their prey.")
branch("owl","Ночной дозор","Night Watch",{130,155,180},{8,16,24},
    "Раз в 1,5 с всадница наносит ещё # чистого урона врагу вне ближнего боя. Летающие враги получают вдвое больше.",
    "Once every 1.5s, a rider deals # extra true damage to an unblocked foe. Flying targets take twice as much.")
branch("miners","Золотая кирка","Golden Pick",{100,120,140},{5,10,15},
    "Раз в секунду кирка наносит ещё # физического урона. Каждая сотня монет в запасе добавляет столько же, до трёх раз.",
    "Once per second, a pick deals # extra physical damage. Each 100 gold in reserve adds that much again, up to three times.")

local function weak() return setmetatable({},{__mode="k"}) end
function M.start(R,st)
    R.fourth={store=st,clock=weak(),marks=weak(),wounds=weak(),steel=weak(),
        brew=weak(),fires={},events={},fx={}}
end
local function active(st,e)
    local t=e and e.tower
    return type(t)=="table" and e._fourth and M.spec[t.type] and M.spec[t.type].power[e._fourth]
        and st.entities[e.id]==e and not e.pending_removal and not t.sell and not t.destroy
        and not t.blocked and not e.enemy and (tonumber(t.level) or 0)>=4
end
local function live(st,e)
    local h=e and e.health
    return h and e.pos and st.entities[e.id]==e and not (h.dead or e.pending_removal or e.in_cinematic)
        and h.hp and h.hp>0 and h.hp_max and h.hp_max>0 and not (e.render and e.render.hidden)
end
local function friend(st,e)
    return live(st,e) and not e.enemy and (e.soldier or e.hero or e.reinforcement or e.summon)
        and not (type(e.hero)=="table" and e.hero.disabled)
end
local function foe(st,e)
    return live(st,e) and e.enemy and not (e.health.ignore_damage or e.health.invulnerable)
end
local function flying(e) return band(e.vis and e.vis.flags or 0,F_FLYING or 0)~=0 end
local function blocked(e)
    local b=type(e.enemy)=="table" and e.enemy.blockers
    return b and next(b)~=nil
end
local function gap(a,b)
    return (a.x-b.x)^2+((a.y-b.y)/.7)^2
end
local function point(a) return {x=a.x,y=a.y} end
-- Native attacks can hit even without a path. Newly selected secondary
-- targets must also be on a valid lane, visible to this kind of attack.
local function eligible(st,e,ground)
    local n,v=e.nav_path,e.vis
    if not (n and n.pi and n.ni and v and foe(st,e)) or ground and flying(e)
        or band(v.bans or 0,ground and F_AREA or F_RANGED or 0)~=0 then return false end
    local path=package.loaded.path_db
    return not (path and path.is_node_valid) or path:is_node_valid(n.pi,n.ni)
end
-- Lazily build a single candidate list per simulation instant, and only
-- after a proc. Never run a full entity scan in the ordinary update loop.
local function other(s,p,range,skip,ground,outer)
    local st=s.store
    if s.scan~=st.tick_ts then
        s.scan,s.enemies=st.tick_ts,{}
        for _,e in pairs(st.entities) do
            if e.enemy and e.pos then s.enemies[#s.enemies+1]=e end
        end
    end
    local best,d2
    for _,e in ipairs(s.enemies) do
        local d=gap(e.pos,p)
        if d<=range^2 and not skip[e] and (not outer or d>outer^2)
            and (not best or (outer and d>d2 or not outer and d<d2) or d==d2 and e.id<best.id)
            and eligible(st,e,ground) then best,d2=e,d end
    end
    return best
end
local function ready(s,key,delay)
    local now=s.store.tick_ts
    if (s.clock[key] or 0)>now+1e-6 then return false end
    s.clock[key]=now+delay
    return true
end
local function flash(s,e,kind,from)
    if #s.fx>=80 then return end
    local o=e.unit and e.unit.hit_offset or {}
    s.fx[#s.fx+1]={at=s.store.tick_ts,kind=kind,from=from and point(from),
        pos={x=e.pos.x+(o.x or 0),y=e.pos.y+(o.y or 12)}}
end
-- Do not append to the damage queue while health or the meter walks it.
local secondary={wizard=true,elven_barrack=true,culverine=true}
local function later(s,t,e,n,dt,from,delay)
    local a=s.events
    a[#a+1]={t=t,e=e,n=n,dt=dt,from=from and point(from),at=s.store.tick_ts+(delay or 0)}
end
local function deal(s,t,e,n,dt,from)
    local st,db=s.store,package.loaded.entity_db
    if not (db and db.create_entity and st.damage_queue and active(st,t) and foe(st,e)) then return end
    local d=db:create_entity("damage")
    d.target_id,d.source_id,d.xp_dest_id=e.id,t.id,t.id
    d.damage_type,d.value,d._fourthBonus=dt,n,true
    st.damage_queue[#st.damage_queue+1]=d
    flash(s,e,t.tower.type,from)
end

local function actor(st,d)
    local src=st.entities[d.source_id]
    if not src or src.enemy or src.soldier or src.hero or src.tower then return src end
    local c=src.bullet or src.modifier or src.aura
    return type(c)=="table" and st.entities[c.source_id] or src
end
local function hurt(s,target,src)
    local st=s.store
    if not (friend(st,target) and foe(st,src)) then return end
    s.wounds[src]=st.tick_ts+5
    local soldier=target.soldier
    local t=type(soldier)=="table" and st.entities[soldier.tower_id]
    if active(st,t) and t.tower.type=="knights" and gap(target.pos,src.pos)<=60^2
        and not flying(src) and ready(s,target,1.5) then
        later(s,t,src,M.spec.knights.power[t._fourth],DAMAGE_PHYSICAL,target.pos)
    end
end
local function assist(s,target,src,t)
    local st=s.store
    local steel=src and s.steel[src]
    if steel and steel.untilTs>=st.tick_ts and active(st,steel.t) and friend(st,src)
        and st.tick_ts>=(steel.next or 0) then
        steel.next=st.tick_ts+1
        later(s,steel.t,target,steel.n,DAMAGE_TRUE,src.pos)
    end
    local brew=s.brew[target]
    if brew and (t and not t.enemy and (t.tower or t.hero) or friend(st,src)) then
        for tower,mix in pairs(brew) do
            if mix.untilTs<st.tick_ts or not active(st,tower) then brew[tower]=nil
            elseif t~=tower then
                later(s,tower,target,mix.n,DAMAGE_MAGICAL)
                brew[tower]=nil
            end
        end
        if not next(brew) then s.brew[target]=nil end
    end
end
local function sap(s,t,e,n)
    local st=s.store
    local best,f
    for _,u in pairs(st.entities) do
        if friend(st,u) and u.health.hp<u.health.hp_max and gap(u.pos,e.pos)<=130^2 then
            local q=u.health.hp/u.health.hp_max
            if not best or q<f or q==f and u.id<best.id then best,f=u,q end
        end
    end
    if best then
        best.health.hp=min(best.health.hp_max,best.health.hp+n)
        flash(s,best,"tree",e.pos)
    else s.clock[t]=st.tick_ts+.4 end
end
local function cast(s,t,e)
    local st=s.store
    local now,k=st.tick_ts,t.tower.type
    local n=M.spec[k].power[t._fourth]
    local h=e.health
    if k=="archers" then
        local fires=s.fires[t] or {}
        s.fires[t]=fires
        local f=fires[e] or {next=now+.5}
        f.untilTs,f.n=now+2,n
        fires[e]=f
    elseif k=="ranger" then
        local marks=s.marks[t] or weak()
        s.marks[t]=marks
        if (marks[e] or 0)<=now then
            marks[e]=now+6
            later(s,t,e,n,DAMAGE_PHYSICAL)
        end
    elseif k=="crossbows" and ready(s,t,1) then
        later(s,t,e,max(1,floor(n*min(1,2*(1-h.hp/h.hp_max))+.5)),DAMAGE_TRUE)
    elseif k=="sniper" and (h.armor or 0)>0 and ready(s,t,3) then
        later(s,t,e,h.armor>=.5 and n*2 or n,DAMAGE_TRUE)
    elseif k=="catapult" and ready(s,t,5) then
        -- Reacquire at each impact around a fixed point, never follow a
        -- fast enemy down the lane. Spread the first three rocks if possible.
        local group={p=point(e.pos),seen={}}
        for i=1,3 do
            later(s,t,nil,n,DAMAGE_PHYSICAL,nil,i*.35)
            s.events[#s.events].rocks=group
        end
    elseif k=="culverine" and ready(s,t,3) then
        local v=other(s,e.pos,145,{[e]=true},true,55)
        if v then later(s,t,v,n,DAMAGE_PHYSICAL,e.pos) else s.clock[t]=now+.25 end
    elseif k=="wizard" and ready(s,t,4) then
        local skip,last={[e]=true},e
        for i=1,3 do
            local v=other(s,last.pos,85,skip)
            if not v then
                if i==1 then s.clock[t]=now+.25 end
                break
            end
            later(s,t,v,n,DAMAGE_MAGICAL,last.pos,(i-1)*.09)
            skip[v],last=true,v
        end
    elseif k=="forger" and blocked(e) then
        local u=st.entities[e.enemy.blockers[1]]
        if friend(st,u) then
            local a=s.steel[u]
            if not a or a.untilTs<now or a.n<=n or not active(st,a.t) then
                s.steel[u]={t=t,n=n,untilTs=now+4,next=a and a.next}
                if not a or a.untilTs<now then flash(s,u,k,e.pos) end
            end
        end
    elseif k=="alchemist" and ready(s,t,3) then
        local brew=s.brew[e] or {}
        s.brew[e]=brew
        brew[t]={n=n,untilTs=now+4}
        flash(s,e,k)
    elseif k=="sunray_master" and ready(s,t,1.5) then
        later(s,t,e,(h.magic_armor or 0)>0 and 2*n or n,DAMAGE_TRUE)
    elseif k=="light_priestess" and (s.wounds[e] or -1)>=now and ready(s,t,2) then
        later(s,t,e,n,DAMAGE_MAGICAL)
    elseif k=="tree" and ready(s,t,3) then
        sap(s,t,e,n)
    elseif k=="elven_barrack" and ready(s,t,2) then
        local v=other(s,e.pos,100,{[e]=true})
        if v then later(s,t,v,n,DAMAGE_PHYSICAL,t.pos) else s.clock[t]=now+.25 end
    elseif k=="wildcat" and ready(s,t,1.5) then
        if not other(s,e.pos,55,{[e]=true}) then later(s,t,e,n,DAMAGE_TRUE)
        else s.clock[t]=now+.3 end
    elseif k=="owl" and not blocked(e) and ready(s,t,1.5) then
        later(s,t,e,flying(e) and 2*n or n,DAMAGE_TRUE)
    elseif k=="miners" and ready(s,t,1) then
        local stacks=min(3,max(0,floor((st.player_gold or 0)/100)))
        later(s,t,e,n*(1+stacks),DAMAGE_PHYSICAL)
    end
end
function M.hit(R,st,d,n,owner)
    local s=R.fourth
    if not s or s.store~=st or st.paused or st.game_over or d._fourthBonus or n<=0 then return end
    local e=st.entities[d.target_id]
    if not e then return end
    local src=actor(st,d)
    if not e.enemy then return hurt(s,e,src) end
    local t=owner or st.entities[d.xp_dest_id] or src
    if t and type(t.soldier)=="table" and not t.hero then t=st.entities[t.soldier.tower_id] or t end
    if not foe(st,e) then
        -- A lethal impact can still scatter rocks or start a chain.
        if not (e.pos and e.health and (e.health.dead or e.health.hp<=0) and active(st,t)) then return end
        local k=t.tower.type
        if k~="catapult" and k~="culverine" and k~="wizard" and k~="tree" and k~="elven_barrack" then return end
    else
        assist(s,e,src,t)
    end
    if active(st,t) then cast(s,t,e) end
end
function M.tick(R,st,dt)
    local s=R.fourth
    if not s or s.store~=st or st.paused or st.game_over then return end
    local now=st.tick_ts
    for i=#s.fx,1,-1 do
        if now-s.fx[i].at>=.4 then
            s.fx[i]=s.fx[#s.fx]
            s.fx[#s.fx]=nil
        end
    end
    for t,fires in pairs(s.fires) do
        if active(st,t) then
            for e,f in pairs(fires) do
                if foe(st,e) then
                    while f.next<=min(now,f.untilTs)+1e-6 do
                        deal(s,t,e,f.n,DAMAGE_TRUE)
                        f.next=f.next+.5
                    end
                else fires[e]=nil end
                if f.next>f.untilTs+1e-6 and now>=f.untilTs then fires[e]=nil end
            end
        end
        if not active(st,t) or not next(fires) then s.fires[t]=nil end
    end
    local left=0
    for i=1,#s.events do
        local a=s.events[i]
        if active(st,a.t) then
            if now+1e-6<a.at then
                left=left+1
                s.events[left]=a
            else
                if a.rocks then
                    local g=a.rocks
                    a.e=other(s,g.p,90,g.seen,true)
                    if not a.e then
                        g.seen={}
                        a.e=other(s,g.p,90,g.seen,true)
                    end
                    if a.e then g.seen[a.e]=true end
                end
                -- A jump can land several ticks after it was selected.
                -- A burrowing or otherwise hidden enemy may have left the lane.
                local k=a.t.tower.type
                if a.e and (not secondary[k] or eligible(st,a.e,k=="culverine")) then
                    deal(s,a.t,a.e,a.n,a.dt,a.from)
                end
            end
        end
    end
    for i=#s.events,left+1,-1 do s.events[i]=nil end
end

-- Transient world feedback. No extra sprite sheets, actors or simulation
-- callbacks. Positions are snapshots so flashes cannot retain removed units.
local ink={
    ranger={165,246,98},crossbows={213,128,255},sniper={255,202,105},
    catapult={218,173,124},culverine={255,152,74},wizard={125,221,255},
    forger={107,238,245},alchemist={179,250,86},sunray_master={197,129,247},
    light_priestess={255,240,129},tree={93,249,148},knights={151,204,255},
    elven_barrack={203,255,162},wildcat={252,119,76},owl={170,189,255},miners={255,212,61},
}
function M.draw(R,game)
    local s,gui=R.fourth,game.game_gui
    if not s or #s.fx==0 or s.store~=game.store or not gui or not gui.g2s
        or gui.gui_hud_hidden or s.store.game_over then return end
    local g=love.graphics
    local z=(game.game_scale or 1)*(game.camera and game.camera.zoom or 1)
    if z<=0 then return end
    for _,v in ipairs(s.fx) do
        local p=(s.store.tick_ts-v.at)/.4
        if p>=0 and p<1 then
            local x,y=gui:g2s(v.pos)
            local k,c,a=v.kind,ink[v.kind],245*(1-p*p)
            local r=(4+7*p)*z
            g.setLineWidth(1.7*z)
            if k=="archers" then
                y=y-9*z*p
                g.setColor(226,66,21,a)
                g.polygon("fill",x-5*z,y,x-5*z,y-8*z,x-2*z,y-6*z,x+z,y-15*z,x+6*z,y-3*z,x+3*z,y+3*z,x-2*z,y+3*z)
                g.setColor(255,215,56,a)
                g.polygon("fill",x-3*z,y+z,x+z,y-8*z,x+3*z,y+z,x,y+3*z)
            else
                g.setColor(c[1],c[2],c[3],a)
                if v.from and p<.58 then
                    local u,w=gui:g2s(v.from)
                    w=w-(k=="elven_barrack" and 36 or 12)*z
                    if k=="wizard" then
                        g.line(u,w,u*.64+x*.36,w*.64+y*.36-6*z,u*.4+x*.6,w*.4+y*.6+5*z,x,y)
                    elseif k=="culverine" then
                        g.line(u,w,(u+x)*.5,(w+y)*.5-16*z,x,y)
                    else g.line(u,w,x,y) end
                end
                if k=="tree" then
                    y=y-p*14*z
                    g.setLineWidth(3*z)
                    g.line(x-5*z,y,x+5*z,y)
                    g.line(x,y-5*z,x,y+5*z)
                elseif k=="wildcat" or k=="knights" then
                    for i=-1,1 do g.line(x-r+i*4*z,y+r,x+r+i*4*z,y-r) end
                elseif k=="catapult" then
                    g.line(x+3*z,y-25*z*(1-p),x,y)
                    g.ellipse("line",x,y,r*1.35,r*.55,12)
                elseif k=="ranger" or k=="sniper" then
                    g.circle("line",x,y,r,16)
                    g.line(x-r-3*z,y,x-r+3*z,y)
                    g.line(x+r-3*z,y,x+r+3*z,y)
                elseif k=="sunray_master" or k=="owl" then
                    g.circle("fill",x,y,r,16)
                    g.setColor(58,30,87,a)
                    g.circle("fill",x-r*.24,y-r*.22,r*.84,16)
                else
                    g.polygon("line",x,y-r,x+r*.65,y,x,y+r,x-r*.65,y)
                    g.setColor(255,253,218,a)
                    g.circle("fill",x,y,2*z,8)
                end
            end
        end
    end
end
return M
