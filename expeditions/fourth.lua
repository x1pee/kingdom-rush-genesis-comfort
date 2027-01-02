-- Fourth branches live on the deployed tower. Native power indices, rank
-- progression, pricing and all player data are deliberately left alone.
local M={spec={}}
local min,max,floor=math.min,math.max,math.floor
local band=require("bit").band
local function branch(id,ru,en,cost,power,desc,english)
    local s={ru=ru,en=en,cost=cost,power=power,desc={},english={}}
    for i,n in ipairs(power) do
        local count=tostring(id=="catapult" and i+2 or i)
        s.desc[i]=desc:gsub("#",tostring(n)):gsub("@",count)
        s.english[i]=english:gsub("#",tostring(n)):gsub("@",count)
    end
    M.spec[id]=s
end
branch("archers","Огненные стрелы","Fire Arrows",{120,140,160},{3,6,9},
    "Огонь наносит # чистого урона раз в 0,5 с в течение 2 с. Стрелы продлевают горение. При гибели врага огонь скачет дальше. Переходов — @.",
    "Burns for # true damage every 0.5s for 2s. Arrows refresh the burn. On death, it can jump to another foe up to @ times.")
branch("ranger","На мушке","Call the Hunt",{110,130,150},{2,3,4},
    "Раз в 3 с метит врага на 5 с. Когда герой или солдат бьёт его, рейнджеры выпускают # стрелы по 18 физического урона.",
    "Every 3s, marks prey for 5s. A hero or soldier hitting it calls down # arrows for 18 physical damage each.")
branch("crossbows","Узы душ","Soul Tether",{140,160,180},{2,3,4},
    "Раз в 4 с связывает двух врагов на 3 с. Удар по одному обжигает другого на 20 чистого урона. Срабатываний за связь — #.",
    "Every 4s, links two enemies for 3s. The next # hits on either one burn the other for 20 true damage each.")
branch("sniper","Навылет","Through and Through",{120,150,180},{22,38,54},
    "Раз в 3 с пуля прошивает строй за целью и наносит # чистого урона каждому. Дополнительных целей — до @. Осколки брони расширяют зону пробития.",
    "Every 3s, the shot pierces up to @ foes behind its target for # true damage each. Armor scatters shrapnel in a wider cone.")
branch("catapult","Камнепад","Rockfall",{140,170,200},{14,24,34},
    "Раз в 5 с вызывает обвал в точке удара. Камни падают по очереди и наносят по # физического урона. Камней в обвале — @.",
    "Every 5s, @ more rocks hit the same spot in succession for # physical damage each. Hold the line under the rockfall!")
branch("culverine","Рикошет","Bank Shot",{100,125,150},{30,44,58},
    "Раз в 3 с ядро скачет за край взрыва между дальними наземными целями. Каждый удар наносит # физического урона. Отскоков — @.",
    "Every 3s, a ball skips up to @ times to distant ground enemies beyond the blast, dealing # physical damage to each.")
branch("wizard","Цепная молния","Chain Lightning",{140,170,200},{16,27,38},
    "Раз в 4 с молния бьёт ещё троих врагов на # магического урона. Если цепь полная, разряд возвращается в первую цель.",
    "Every 4s, lightning arcs to three more foes for # magic damage each. A full chain rebounds to the original target.")
branch("forger","Закалка","Tempered Steel",{100,125,150},{12,24,36},
    "На 4 с закаляет оружие бойца, сдерживающего цель. Раз в секунду искра от его удара бьёт соседнего врага на # чистого урона. Одиночка принимает искру сам.",
    "Tempers a blocker's weapon for 4s. Once a second, their hit sends a spark for # true damage to another foe, or back into a lone target.")
branch("alchemist","Гремучая смесь","Volatile Brew",{125,150,175},{25,40,55},
    "Раз в 3 с обливает врага смесью на 4 с. Удар союзника вызывает взрыв на # магического урона. Задевает и соседей (до @).",
    "Every 3s, primes a foe for 4s. An ally's hit detonates the brew for # magic damage to the target and up to @ neighbors.")
branch("sunray_master","Затмение","Eclipse",{115,135,155},{1,2,3},
    "Раз в 5 с наносит 36 чистого урона и на # с прерывает регенерацию. У обычных врагов блокирует и лечение. Целей — @.",
    "Every 5s, deals 36 true damage to up to @ foes and stops regeneration for #s. Also blocks healing on non-boss foes.")
branch("light_priestess","Воздаяние","Retribution",{130,155,180},{18,32,46},
    "Раз в 2 с жрица карает врага, ранившего союзника за последние 5 с. Наносит # магического урона и возвращает пострадавшему столько же ОЗ.",
    "Every 2s, punishes a foe who wounded an ally in the last 5s. Deals # magic damage and restores the same amount of HP to the victim.")
branch("tree","Живица","Healing Sap",{110,135,160},{22,40,58},
    "Раз в 3 с лечит самого раненого рядом с целью на # ОЗ. Живица перетекает к другим раненым, теряя половину силы. Переходов — @.",
    "Every 3s, restores # HP to the most wounded ally near the hit. Sap flows to up to @ more wounded allies, halving at each hop.")
branch("knights","Ответный удар","Riposte",{110,130,150},{8,14,20},
    "Раз в 1,5 с каждый рыцарь отвечает на удар вблизи, нанося # физического урона. Если он держит двоих, достаётся обоим.",
    "Each knight counters a close hit for # physical damage once every 1.5s. While holding two foes, the counter strikes both.")
branch("elven_barrack","Парный выстрел","Twin Shot",{110,130,150},{18,36,54},
    "Раз в 2 с лучник с башни поддерживает удар эльфа. Стрела наносит # физического урона соседнему врагу, в первую очередь летящему.",
    "Every 2s, an elven hit calls a supporting shot for # physical damage to another nearby foe. Fliers take priority.")
branch("wildcat","Одинокая добыча","Lone Prey",{100,125,150},{9,15,21},
    "Раз в 3 с охотницы трижды бьют одинокого врага на # чистого урона. Если к добыче подойдёт другой враг, серия оборвётся.",
    "Every 3s, pounce on a lone enemy with three swipes for # true damage each. The flurry ends if another foe joins it.")
branch("owl","Ночной дозор","Night Watch",{130,155,180},{12,22,32},
    "Раз в 3 с сова преследует свободную цель ещё 2 с, даже вне дальности. Два удара по # чистого урона. По летающим урон двойной. Блок прерывает погоню.",
    "Every 3s, pursues an unblocked foe for 2s even out of range. Two hits deal # true damage each, doubled against fliers. Blocking ends pursuit.")
branch("miners","Золотая жила","Pay Dirt",{70,90,115},{5,10,15},
    "Раз в 2 с помечает врага на 4 с. Если его убьют, шахтёры добудут # монет. До трёх наград за волну с одной шахты.",
    "Every 2s, marks a foe for 4s. If it dies, the miners dig up # gold. Up to three bounties per mine per wave.")

local function weak() return setmetatable({},{__mode="k"}) end
function M.start(R,st)
    R.fourth={store=st,clock=weak(),marks=weak(),wounds=weak(),steel=weak(),
        runtime=R,links=weak(),eclipse=weak(),mines=weak(),claims={},brew=weak(),fires={},events={},fx={}}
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
local function candidates(s)
    local st=s.store
    if s.scan~=st.tick_ts then
        s.scan,s.enemies=st.tick_ts,{}
        for _,e in pairs(st.entities) do
            if e.enemy and e.pos then s.enemies[#s.enemies+1]=e end
        end
    end
    return s.enemies
end
local function other(s,p,range,skip,ground,outer,air)
    local st,best,d2=s.store
    for _,e in ipairs(candidates(s)) do
        local d=gap(e.pos,p)
        if d<=range^2 and not skip[e] and (not air or flying(e)) and (not outer or d>outer^2)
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
local secondary={wizard=true,elven_barrack=true,culverine=true,sniper=true,crossbows=true,forger=true,alchemist=true,owl=true,ranger=true,wildcat=true}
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
    return true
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
    s.wounds[src]={untilTs=st.tick_ts+5,unit=target}
    local soldier=target.soldier
    local t=type(soldier)=="table" and st.entities[soldier.tower_id]
    if active(st,t) and t.tower.type=="knights" and gap(target.pos,src.pos)<=60^2
        and not flying(src) and ready(s,target,1.5) then
        local n=M.spec.knights.power[t._fourth]
        later(s,t,src,n,DAMAGE_PHYSICAL,target.pos)
        local second=s.runtime.pairs2 and s.runtime.pairs2[target]
        local primary=st.entities[soldier.target_id]
        if second and (src==second or src==primary) then
            local also=src==second and primary or second
            if also and also~=src and foe(st,also) and gap(target.pos,also.pos)<=64^2 then
                later(s,t,also,n,DAMAGE_PHYSICAL,target.pos)
            end
        end
    end
end
local function assist(s,target,src,t)
    local st=s.store
    local now=st.tick_ts
    local ally=friend(st,src) or friend(st,t)
    local steel=src and s.steel[src]
    if steel and steel.untilTs>=now and active(st,steel.t) and friend(st,src)
        and now>=(steel.next or 0) then
        steel.next=now+1
        local jump=other(s,target.pos,78,{[target]=true})
        later(s,steel.t,jump or target,steel.n,DAMAGE_TRUE,src.pos)
    end
    local allied=ally or t and not t.enemy and (t.tower or t.hero)
    if not allied then return end
    local mark=s.marks[target]
    if mark and ally and mark.untilTs>=now and active(st,mark.t) then
        s.marks[target]=nil
        for i=1,mark.n do
            later(s,mark.t,target,18,DAMAGE_PHYSICAL,mark.t.pos,(i-1)*.12)
        end
    end
    local links=s.links[target]
    if links then
        for tower,pair in pairs(links) do
            local mate=target==pair.a and pair.b or pair.a
            if pair.untilTs<=now or pair.left<=0 or not active(st,tower) or not eligible(st,mate) then
                links[tower]=nil
            else
                pair.left=pair.left-1
                later(s,tower,mate,20,DAMAGE_TRUE,target.pos)
            end
        end
    end
    local brew=s.brew[target]
    if brew then
        for tower,mix in pairs(brew) do
            if mix.untilTs<now or not active(st,tower) then brew[tower]=nil
            elseif t~=tower then
                later(s,tower,target,mix.n,DAMAGE_MAGICAL)
                local seen={[target]=true}
                for i=1,mix.rank do
                    local v=other(s,target.pos,80,seen)
                    if not v then break end
                    seen[v]=true
                    later(s,tower,v,mix.n,DAMAGE_MAGICAL,target.pos,.08)
                end
                brew[tower]=nil
            end
        end
        if not next(brew) then s.brew[target]=nil end
    end
end
local function restore(s,best,n,from)
    local h=best.health
    h.hp=min(h.hp_max,h.hp+n)
    flash(s,best,"tree",from)
end
local function sap(s,t,e,n)
    local st,seen,from=s.store,{},e.pos
    for i=0,t._fourth do
        local best,f
        for _,u in pairs(st.entities) do
            if not seen[u] and friend(st,u) and u.health.hp<u.health.hp_max and gap(u.pos,from)<=130^2 then
                local q=u.health.hp/u.health.hp_max
                if not best or q<f or q==f and u.id<best.id then best,f=u,q end
            end
        end
        if not best then
            if i==0 then s.clock[t]=st.tick_ts+.4 end
            break
        end
        restore(s,best,n,from)
        seen[best],from,n=true,best.pos,floor(n/2)
    end
end
-- Extend the line from muzzle through impact, in the same space as the
-- range ellipses. Armor widens the exit cone but never changes other stats.
local function pierce(s,t,e,n)
    local dx,dy=e.pos.x-t.pos.x,(e.pos.y-t.pos.y)/.7
    local dist=math.sqrt(dx*dx+dy*dy)
    if dist<.1 then return false end
    dx,dy=dx/dist,dy/dist
    local spread=(e.health.armor or 0)>0 and .45 or .055
    local hits={}
    for _,v in ipairs(candidates(s)) do
        if e~=v then
            local x,y=v.pos.x-e.pos.x,(v.pos.y-e.pos.y)/.7
            local forward=x*dx+y*dy
            if forward>0 and forward<155 and math.abs(x*dy-y*dx)<19+forward*spread and eligible(s.store,v) then
                hits[#hits+1]={v=v,d=forward}
            end
        end
    end
    table.sort(hits,function(a,b) if a.d==b.d then return a.v.id<b.v.id end return a.d<b.d end)
    for i=1,min(t._fourth,#hits) do
        later(s,t,hits[i].v,n,DAMAGE_TRUE,e.pos,hits[i].d/840)
    end
    return #hits>0
end
function M.eclipsed(R,st,e)
    local s=R.fourth
    local a=s and s.store==st and s.eclipse[e]
    return a and a.untilTs>st.tick_ts and active(st,a.t)
end
local function bounty(s,t,e,n)
    local wave=tonumber(s.store.wave_group_number) or 0
    local mine=s.mines[t]
    if not mine or mine.wave~=wave then
        mine={wave=wave,count=0}
        s.mines[t]=mine
    end
    if wave<1 or mine.count>=3 or s.claims[e] then return end
    s.claims[e]={t=t,mine=mine,n=n,untilTs=s.store.tick_ts+4}
    flash(s,e,"miners",t.pos)
end
local function ignite(s,t,e,n,jumps)
    local fires=s.fires[t] or {}
    s.fires[t]=fires
    local f=fires[e] or {next=s.store.tick_ts+.5}
    f.untilTs,f.n,f.left=s.store.tick_ts+2,n,max(f.left or 0,jumps)
    fires[e]=f
end
local function cast(s,t,e)
    local st=s.store
    local now,k=st.tick_ts,t.tower.type
    local rank=t._fourth
    local n=M.spec[k].power[rank]
    if k=="archers" then
        ignite(s,t,e,n,rank)
    elseif k=="ranger" then
        local m=s.marks[e]
        if (not m or m.untilTs<now or not active(st,m.t)) and ready(s,t,3) then
            s.marks[e]={t=t,n=n,untilTs=now+5}
            flash(s,e,k)
        end
    elseif k=="crossbows" and ready(s,t,4) then
        local v=other(s,e.pos,120,{[e]=true})
        if not v then s.clock[t]=now+.25 return end
        local pair={a=e,b=v,left=n,untilTs=now+3}
        for _,u in ipairs({e,v}) do
            s.links[u]=s.links[u] or {}
            s.links[u][t]=pair
        end
        flash(s,v,k,e.pos)
    elseif k=="sniper" and ready(s,t,3) then
        if not pierce(s,t,e,n) then s.clock[t]=now+.25 end
    elseif k=="catapult" and ready(s,t,5) then
        local group={p=point(e.pos),seen={}}
        for i=1,rank+2 do
            later(s,t,nil,n,DAMAGE_PHYSICAL,nil,i*.35)
            s.events[#s.events].rocks=group
        end
    elseif k=="culverine" and ready(s,t,3) then
        local seen,last={[e]=true},e
        for i=1,rank do
            local v=other(s,last.pos,145,seen,true,55)
            if not v then
                if i==1 then s.clock[t]=now+.25 end
                break
            end
            later(s,t,v,n,DAMAGE_PHYSICAL,last.pos,(i-1)*.14)
            seen[v],last=true,v
        end
    elseif k=="wizard" and ready(s,t,4) then
        local prev={[e]=true}
        local last=e
        for i=1,3 do
            local v=other(s,last.pos,85,prev)
            if not v then
                if i==1 then s.clock[t]=now+.25 end
                break
            end
            later(s,t,v,n,DAMAGE_MAGICAL,last.pos,(i-1)*.09)
            local a=s.events[#s.events]
            a.after=prev.chain
            prev.chain=a
            prev[v],last=true,v
            if i==3 then
                later(s,t,e,n,DAMAGE_MAGICAL,last.pos,.27)
                s.events[#s.events].after=a
            end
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
        brew[t]={n=n,rank=rank,untilTs=now+4}
        flash(s,e,k)
    elseif k=="sunray_master" and ready(s,t,5) then
        local v,seen=e,{}
        for i=1,rank do
            if not v then break end
            local old=s.eclipse[v]
            if not old or old.untilTs<now+n or not active(st,old.t) then
                s.eclipse[v]={t=t,untilTs=now+n}
            end
            later(s,t,v,36,DAMAGE_TRUE)
            seen[v]=true
            if i<rank then v=other(s,e.pos,86,seen) end
        end
    elseif k=="light_priestess" then
        local w=s.wounds[e]
        if w and w.untilTs>=now and ready(s,t,2) then
            later(s,t,e,n,DAMAGE_MAGICAL)
            if friend(st,w.unit) then restore(s,w.unit,n,e.pos) end
        end
    elseif k=="tree" and ready(s,t,3) then
        sap(s,t,e,n)
    elseif k=="elven_barrack" and ready(s,t,2) then
        local skip={[e]=true}
        local v=other(s,e.pos,100,skip,false,nil,true) or other(s,e.pos,100,skip)
        if v then later(s,t,v,n,DAMAGE_PHYSICAL,t.pos) else s.clock[t]=now+.25 end
    elseif k=="wildcat" and ready(s,t,3) then
        if not other(s,e.pos,55,{[e]=true}) then
            local hunt={cat=true}
            for i=0,2 do
                later(s,t,e,n,DAMAGE_TRUE,nil,i*.28)
                s.events[#s.events].hunt=hunt
            end
        else s.clock[t]=now+.3 end
    elseif k=="owl" and not blocked(e) and ready(s,t,3) then
        local hunt={owl=true}
        for i=1,2 do
            later(s,t,e,flying(e) and 2*n or n,DAMAGE_TRUE,t.pos,i)
            s.events[#s.events].hunt=hunt
        end
    elseif k=="miners" and not s.claims[e] and ready(s,t,2) then
        bounty(s,t,e,n)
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
        if k~="sniper" and k~="miners" and k~="catapult" and k~="culverine" and k~="wizard" and k~="tree" and k~="elven_barrack" then return end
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
    -- Both sides of a tether refer to each other. Retire the pair even
    -- when neither side takes another hit after the link expires.
    if now>=(s.prune or 0) then
        s.prune=now+.25
        for e,links in pairs(s.links) do
            for tower,pair in pairs(links) do
                if pair.left<=0 or pair.untilTs<=now or not active(st,tower)
                    or not foe(st,pair.a) or not foe(st,pair.b) then links[tower]=nil end
            end
            if not next(links) then s.links[e]=nil end
        end
    end
    for e,a in pairs(s.claims) do
        if not active(st,a.t) or now>a.untilTs or a.mine.wave~=st.wave_group_number or a.mine.count>=3 then
            s.claims[e]=nil
        elseif e.health.dead or e.health.hp<=0 then
            a.mine.count=a.mine.count+1
            st.player_gold=st.player_gold+a.n
            flash(s,e,"miners",a.t.pos)
            s.claims[e]=nil
        elseif e.pending_removal or st.entities[e.id]~=e then
            s.claims[e]=nil
        end
    end
    for t,fires in pairs(s.fires) do
        if active(st,t) then
            local spread
            for e,f in pairs(fires) do
                if foe(st,e) then
                    while f.next<=min(now,f.untilTs)+1e-6 do
                        deal(s,t,e,f.n,DAMAGE_TRUE)
                        f.next=f.next+.5
                    end
                else
                    if f.left>0 and now<=f.untilTs+.08 and (e.health.dead or e.health.hp<=0) then
                        local v=other(s,e.pos,75,fires)
                        if v then
                            spread=spread or {}
                            spread[v]={n=f.n,left=f.left-1}
                            flash(s,v,"archers",e.pos)
                        end
                    end
                    fires[e]=nil
                end
                if f.next>f.untilTs+1e-6 and now>=f.untilTs then fires[e]=nil end
            end
            if spread then
                for v,f in pairs(spread) do ignite(s,t,v,f.n,f.left) end
            end
        end
        if not active(st,t) or not next(fires) then s.fires[t]=nil end
    end
    local left=0
    for i=1,#s.events do
        local a=s.events[i]
        if active(st,a.t) then
            local hunt=a.hunt
            if hunt and not hunt.lost and (hunt.owl or now>=(hunt.check or 0)) then
                hunt.check=now+.075
                hunt.lost=not foe(st,a.e) or hunt.owl and blocked(a.e)
                    or hunt.cat and other(s,a.e.pos,55,{[a.e]=true})~=nil
            end
            if hunt and hunt.lost then
                -- A broken pursuit never reattaches to the same target.
            elseif now+1e-6<a.at then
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
                if a.e and (not a.after or a.after.hit) and (not secondary[k] or eligible(st,a.e,k=="culverine")) then
                    a.hit=deal(s,a.t,a.e,a.n,a.dt,a.from)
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
                if k=="miners" then
                    y=y-22*z*p
                    g.setColor(76,31,9,a)
                    g.circle("fill",x,y,6*z,12)
                    g.setColor(255,172,18,a)
                    g.circle("fill",x,y,4.7*z,12)
                    g.setColor(255,250,164,a)
                    g.line(x-z,y-2*z,x-z,y+2*z)
                elseif k=="tree" then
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
