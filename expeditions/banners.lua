-- One company companion per battle. An order buys a recruit, a doctrine or a veteran drill.
-- Each regiment owns its entity and moves with the normal reinforcement controls.
local M={}
local E=require("entity_db")
local vec=require("klua.vector").v
local bit=require("bit")
local min,max,floor=math.min,math.max,math.floor
local troops={
 {name="Копейщик",icon="blade",hp=148,armor=.2,cd=3.5,
  {"Держит строй","Бьёт связанного боем врага на 18. Радиус 84, откат 3,5 с."},
  {"Второй ряд","Заодно бьёт другого врага рядом с целью на 12."},
  {"Зазубрина","Ранит ещё на 22, если цель уже потеряла половину здоровья."},
  {"Смена караула","Каждый третий выпад лечит до трёх бойцов у цели на 18."}},
 {name="Арбалетчик",icon="arrow",hp=85,armor=.05,cd=3.8,
  {"Высокая дуга","Болт на 20 раз в 3,8 с. Дальность 175. Сначала бьёт летунов."},
  {"Рикошет","Болт отскакивает от цели ещё в двух врагов по 8."},
  {"Клин","По одиночной цели добавляет 20 магического урона."},
  {"Сигнал к залпу","Каждый третий выстрел зовёт залп по четырём целям на 12."}},
 {name="Полевой лекарь",icon="leaf",hp=102,armor=.08,cd=4.8,
  {"Перевязка","Лечит на 18 самого раненого в радиусе 120 раз в 4,8 с."},
  {"Пара носилок","Второй раненый союзник получает 12 здоровья."},
  {"Жгучая мазь","Лечение обжигает до двух врагов у раненого на 12."},
  {"Сбор трав","Каждая третья перевязка лечит весь отряд рядом ещё на 12."}},
 {name="Подрывник",icon="gear",hp=111,armor=.12,cd=5.5,
  {"Запал","Ставит мину под врагом. Через 1 с взрыв на 16 по трём. Бросок до 130."},
  {"Картечь","Увеличивает радиус с 43 до 68. Цепляет до пяти врагов."},
  {"Липкая смола","Мина следует за целью до взрыва, даже если цель бежит."},
  {"Двойное дно","Каждая третья мина взрывается повторно спустя секунду."}}
}
M.troops=troops
local function live(e)
 return e and e.pos and e.health and not e.pending_removal and not e.health.dead and e.health.hp>0
end
local function copy(p) return vec(p.x,p.y) end
local function d2(p,q) return (p.x-q.x)^2+((p.y-q.y)/.75)^2 end
local function nearby(list,p,r,skip,pref)
 local targets={}
 for _,e in ipairs(list) do
  if e~=skip and d2(p,e.pos)<=r*r then targets[#targets+1]=e end
 end
 table.sort(targets,function(a,b)
  if pref then
   local x,y=pref(a),pref(b)
   if x~=y then return x<y end
  end
  local x,y=d2(p,a.pos),d2(p,b.pos)
  return x<y or (x==y and a.id<b.id)
 end)
 return targets
end
local function hit(s,e,t,n,kind)
 if not live(e) or not live(t) or t.health.ignore_damage then return end
 local q=E:create_entity("damage")
 q.target_id=t.id q.source_id=e.id q.value=n q.damage_type=kind or DAMAGE_PHYSICAL
 table.insert(s.store.damage_queue,q)
end
local function heal(e,n)
 if live(e) then e.health.hp=min(e.health.hp_max,e.health.hp+n) end
end
local function drawLine(s,a,b,key)
 if #s.fx<18 then s.fx[#s.fx+1]={a=copy(a),b=copy(b),ts=s.now,key=key} end
end
local function recruit(s)
 local captain=s.R.pet
 local pos=captain and (live(captain.e) and captain.e.pos or captain.origin)
 if not pos then return false end
 local data=troops[s.kind]
 local e=E:create_entity("soldier_reinforcement_base")
 e.pos=copy(pos)
 e.nav_rally.pos=copy(pos) e.nav_rally.center=copy(pos)
 e.reinforcement.duration=86400 e.reinforcement.ts=s.now e.reinforcement.fade=false
 e.reinforcement.squad_id=e.id
 e.ui.can_select=true e.ui.can_click=true
 e.health.hp=data.hp e.health.hp_max=data.hp e.health.armor=data.armor
 e.melee.attacks[1].damage_min=2 e.melee.attacks[1].damage_max=4
 e.motion.max_speed=88 e.level=1
 e.expedition_unit=s.kind
 s.game.simulation:queue_insert_entity(e)
 s.unit=e s.ready=s.now+1 s.inserting=s.now+1 s.hits=0 s.respawn=nil
 return true
end
function M.offers(R,game)
 local s=R.banners
 if not s or not R.pet or s.store~=game.store or s.veteran then return {} end
 local out={}
 local function offer(i,n)
  local t=troops[i]
  local data=t[n]
  local id="escort_"..i.."_"..n
  out[#out+1]={id=id,icon=t.icon,title=n==1 and t.name or data[1],body=data[2],
   owner=n==1 and "Нанять бойца" or n==4 and "Ветеран" or t.name,
   take=function()
    if R.banners~=s or R.battle~=s.store or s.store.game_outcome or s.store.paused or not R.pet or s.veteran then return false end
    if n==1 and not s.kind then
     s.kind=i
     if not recruit(s) then s.kind=nil return false end
    elseif s.kind==i and not s.path and (n==2 or n==3) then s.path=n
    elseif s.kind==i and s.path and n==4 then s.veteran=true
    else return false end
    return true
   end}
 end
 if not s.kind then for i=1,#troops do offer(i,1) end
 elseif not s.path then offer(s.kind,2) offer(s.kind,3)
 else offer(s.kind,4) end
 return out
end
local function fraction(e) return e.health.hp/e.health.hp_max end
local function air(e) return bit.band(e.vis.flags,F_FLYING)~=0 and 0 or 1 end
local function bound(e) return e.enemy.blockers and next(e.enemy.blockers)~=nil end
local function explode(s,e)
 local m=s.mine
 if m.lock and live(m.lock) then m.pos=copy(m.lock.pos) end
 if s.now<m.due then return end
 local targets=nearby(s.foes,m.pos,m.radius)
 for i=1,min(#targets,m.limit) do
  hit(s,e,targets[i],16,DAMAGE_EXPLOSION)
  drawLine(s,m.pos,targets[i].pos,4)
 end
 if m.echo then m.echo=false m.due=s.now+1 m.lock=nil else s.mine=nil end
end
local function assist(s,e)
 if s.mine then explode(s,e) end
 if s.ready>s.now or (e.unit and e.unit.is_stunned) then return end
 local k,path=s.kind,s.path
 local target
 if k==1 then
  for _,u in ipairs(nearby(s.foes,e.pos,84)) do
   if bound(u) and air(u)==1 then target=u break end
  end
 elseif k==2 then target=nearby(s.foes,e.pos,175,nil,air)[1]
 elseif k==3 then
  target=nearby(s.friends,e.pos,120,nil,fraction)[1]
  if target and fraction(target)>=1 then target=nil end
 else
  for _,u in ipairs(nearby(s.foes,e.pos,130)) do if air(u)==1 then target=u break end end
 end
 if not target then return end
 s.hits=s.hits+1 e.expedition_strike=s.now
 local proc=s.veteran and s.hits%3==0
 s.ready=s.now+troops[k].cd
 drawLine(s,e.pos,target.pos,k)
 if k==1 then
  hit(s,e,target,18)
  if path==2 then
   local other=nearby(s.foes,target.pos,48,target)[1]
   if other then hit(s,e,other,12) end
  elseif path==3 and fraction(target)<=.5 then hit(s,e,target,22) end
  if proc then
   local friends=nearby(s.friends,target.pos,82,nil,fraction)
   for i=1,min(3,#friends) do heal(friends[i],18) end
  end
 elseif k==2 then
  hit(s,e,target,20)
  local group=nearby(s.foes,target.pos,65,target)
  if path==2 then
   for i=1,min(#group,2) do hit(s,e,group[i],8) drawLine(s,target.pos,group[i].pos,k) end
  elseif path==3 and #group==0 then hit(s,e,target,20,DAMAGE_MAGICAL) end
  if proc then
   local list=nearby(s.foes,target.pos,85)
   for i=1,min(4,#list) do hit(s,e,list[i],12) end
  end
 elseif k==3 then
  heal(target,18)
  if path==2 then
   local other=nearby(s.friends,e.pos,120,target,fraction)[1]
   if other then heal(other,12) drawLine(s,e.pos,other.pos,k) end
  elseif path==3 then
   local foes=nearby(s.foes,target.pos,65)
   for i=1,min(2,#foes) do hit(s,e,foes[i],12,DAMAGE_MAGICAL) end
  end
  if proc then for _,u in ipairs(nearby(s.friends,e.pos,120)) do heal(u,12) end end
 else
  s.mine={pos=copy(target.pos),radius=path==2 and 68 or 43,limit=path==2 and 5 or 3,
   lock=path==3 and target or nil,due=s.now+1,echo=proc}
 end
end
-- Specialists are variants of ordinary enemies already scheduled for a lane.
-- Never spawn extra scripted enemies, award extra gold, reset HP or change navigation.
local threats={
 {"Пращник","Уводи бойцов из круга",145,38,2,18},
 {"Громила","Отводи блокирующих перед ударом",56,47,3,22},
 {"Ловчий","Держи отряд вместе",153,34,1,29},
 {"Грозовик","Не собирай бойцов в кучу",118,58,4,14},
 {"Часовой","Заблокируй до выстрела",174,39,2,23},
 {"Отравитель","Уйди из облака после первого удара",125,45,3,11}
}
M.threats=threats
local period={4,3,3,2}
local mult={.70,.90,1,1.15}
local function schedule(s,w)
 local first=s.total<=6 and 2 or 3
 if w<first or w>s.total or (w-first)%period[s.tier]~=0 then return end
 -- Fewer special attacks on maps that barely passed the previous tier-four run.
 if s.tight and w>math.floor(s.total*.65) then return end
 return 1+(s.id*5+s.offset+floor((w-first)/period[s.tier]))%#threats
end
M.schedule=schedule
local function eligible(s,e)
 local flags=e.vis.flags
 return not (e.hero or e.boss or e.soldier or e.enemy.boss or e.expedition_role or
  (s.R.boss and s.R.boss.e==e) or bit.band(flags,bit.bor(F_BOSS,F_FLYING))~=0)
  and (e.health.hp_max or 0)>=25 and e.health.hp_max<=1500
  and (e.enemy.lives_cost or 1)<5 and (e.nav_path.ni or 999)<=48
end
local function dangerous(s,b)
 local e=b.e
 local def=threats[b.kind]
 local now=s.now
 if not live(e) or s.store.entities[e.id]~=e or not s.R.pack.arsenal.tools.valid(e) then s.elite=nil return end
 if (e.unit and e.unit.is_stunned) or (b.kind==5 and bound(e)) then
  b.pos=nil b.repeatAt=nil b.ready=now+1.5 return
 end
 if now<b.ready then return end
 if not b.pos then
  local near=nearby(s.friends,e.pos,def[3])
  local target=near[1]
  if b.kind==2 and not bound(e) then return end
  if b.kind==3 or b.kind==4 then
   target=nil
   for _,u in ipairs(near) do
    local isolated=#nearby(s.friends,u.pos,def[4],u)==0
    if (b.kind==3)==isolated then target=u break end
   end
  end
  if not target then return end
  b.pos=copy(target.pos) b.ready=now+1.6 b.started=now
  return
 end
 local list=nearby(s.friends,b.pos,def[4])
 if (b.kind~=3 or #list==1) and (b.kind~=4 or #list>1) and (b.kind~=2 or bound(e)) then
  for i=1,min(#list,def[5]) do
   local amount=floor(def[6]*mult[s.tier]+.5)
   hit(s,e,list[i],amount,b.kind>=4 and DAMAGE_MAGICAL or DAMAGE_PHYSICAL)
   drawLine(s,e.pos,list[i].pos,5)
  end
 end
 if b.kind==6 and not b.repeatAt then
  b.repeatAt=true b.ready=now+1 b.started=now
 else b.pos=nil b.repeatAt=nil b.ready=now+6.5 end
end
function M.start(R,game)
 local st=game.store
 R.banners=nil
 if st.level_mode~=GAME_MODE_CAMPAIGN or not st.level_idx or not R.pack.levels.profiles()[st.level_idx] then return end
 local id=st.level_idx
 R.banners={R=R,game=game,store=st,id=id,total=st.wave_group_total or 0,
  tight=not R.mission and not R.frontier and (id==11 or id==13 or id==21),
  offset=R.frontier and 3 or R.mission and 2 or 0,tier=max(1,min(4,st.level_difficulty or 2)),
  next=0,now=R.time,wave=0,fx={},marked=0}
end
function M.tick(R,game,dt)
 local s=R.banners
 if not s or s.store~=game.store or game.store.game_outcome or game.store.paused or dt<=0 or R.time<s.next then return end
 local now=R.time
 s.now=now s.next=now+.15
 for i=#s.fx,1,-1 do if now-s.fx[i].ts>.35 then table.remove(s.fx,i) end end
 local w=s.store.wave_group_number or 0
 if w>s.wave then
  s.wave=w s.total=s.store.wave_group_total or s.total
  s.offer=schedule(s,w)
  s.opened=now
 end
 if s.offer and now-s.opened>18 then s.offer=nil end
 if not (s.kind or s.offer or s.elite) then return end
 local tools=R.pack.arsenal.tools
 s.friends={} s.foes={}
 local leader
 for _,e in pairs(s.store.entities) do
  if e.enemy then
   if tools.valid(e) and tools.allowed(e,false) then
    s.foes[#s.foes+1]=e
    if s.offer and not s.elite and eligible(s,e) and (not leader or e.id<leader.id) then leader=e end
   end
  elseif live(e) and not e.health.ignore_damage and R.heroes.is_ally(e) then
   s.friends[#s.friends+1]=e
  end
 end
 if leader then
  local n=s.offer
  s.offer=nil s.marked=s.marked+1
  s.elite={kind=n,e=leader,ready=now+1}
  if R.ui and not R.ui.open and (R.ui.noticeEnd or 0)<=now then
   R.ui.notice=threats[n][1].."   ·   "..threats[n][2] R.ui.noticeEnd=now+3.4
  end
 end
 if s.elite then dangerous(s,s.elite) end
 if not s.kind then return end
 local e=s.unit
 if e and s.store.entities[e.id]~=e and now<s.inserting then return end
 if live(e) and s.store.entities[e.id]==e then assist(s,e)
 else
  s.unit=nil s.mine=nil
  if not s.respawn then s.respawn=w+1 end
  if w>=s.respawn and w<=s.total then recruit(s) end
 end
end

-- Original insignia above the existing battle sprites. The danger ring stays on the ground.
local colors={{252,190,88},{112,203,255},{113,245,143},{255,151,82},{253,93,76}}
local function badge(g,x,y,z,n,enemy)
 g.push("all") g.translate(x,y) g.scale(z,z)
 g.setColor(42,22,22,245)
 g.polygon("fill",-8,-6,8,-6,8,2,0,9,-8,2)
 g.setColor(unpack(colors[enemy and 5 or n])) g.setLineWidth(1.7)
 g.line(-7,-5,7,-5,7,2,0,8,-7,2,-7,-5)
 if n==1 then g.line(0,5,0,-3) g.line(-3,0,0,-3,3,0)
 elseif n==2 then g.line(-4,-2,4,3) g.line(-4,3,4,-2)
 elseif n==3 then g.line(0,-3,0,4) g.line(-3,0,3,0)
 elseif n==4 then g.line(-4,-2,0,4,4,-2)
 elseif n==5 then g.circle("line",0,0,3)
 else g.line(2,-4,-2,0,2,0,-2,4) end
 g.pop()
end
function M.draw(R,game)
 local s=R.banners
 if not s or game.game_gui.gui_hud_hidden then return end
 local g=love.graphics
 local z=game.game_scale*game.camera.zoom
 local function pin(e,k,enemy)
  if not live(e) then return end
  local x,y=game.game_gui:g2s(e.pos)
  badge(g,x,y-(enemy and 53 or 42)*z,z,k,enemy)
 end
 local function ring(p,r,bad)
  local x,y=game.game_gui:g2s(p)
  local c=colors[bad and 5 or 2]
  g.setColor(c[1],c[2],c[3],47) g.ellipse("fill",x,y,r*z,r*z*.75,32)
  g.setLineWidth(1.8*z) g.setColor(c[1],c[2],c[3],224) g.ellipse("line",x,y,r*z,r*z*.75,32)
 end
 g.push("all")
 pin(s.unit,s.kind,false)
 if s.mine then ring(s.mine.pos,s.mine.radius,false) end
 local b=s.elite
 if b then
  pin(b.e,b.kind,true)
  if b.pos then ring(b.pos,threats[b.kind][4],true) end
 end
 for _,f in ipairs(s.fx) do
  local x,y=game.game_gui:g2s(f.a)
  local u,v=game.game_gui:g2s(f.b)
  local c=colors[f.key]
  g.setColor(c[1],c[2],c[3],max(0,215*(1-(R.time-f.ts)/.35)))
  g.setLineWidth(2*z) g.line(x,y-16*z,u,v-12*z)
 end
 g.pop()
end
return M
