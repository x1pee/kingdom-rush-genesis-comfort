-- Account for each captain separately. No writes to the game's slot format.
local M={}
local g=love.graphics
local min,max,floor=math.min,math.max,math.floor
local function slot()
    local i=tonumber(require("storage").active_slot_idx) or tonumber(main.params.slot)
    return i and i>=1 and i<=99 and i%1==0 and i or nil
end
M.slot=slot
local function file(i,seq) return "Captains-"..i.."-"..(seq%2)..".txt" end
local function level(h) return 1+floor(h.xp/5) end
local function free(h) return level(h)-1-h[1]-h[2]-h[3] end
local function decode(raw,i)
    if not raw or #raw>512 then return end
    local seq,k,body=raw:match("^C1 (%d+) ([0-5])\n(.*)end\n$")
    if not body or #seq>10 then return end
    local p={slot=i,seq=tonumber(seq),pick=tonumber(k)}
    for row in body:gmatch("([^\n]+)\n") do
        local x,a,b,c,d=row:match("^(%d+) ([0-3]) ([0-3]) ([0-3]) ([0-2])$")
        if not x or tonumber(x)>45 then return end
        local h={tonumber(a),tonumber(b),tonumber(c),xp=tonumber(x),path=tonumber(d)}
        if free(h)<0 or h.path>0 and level(h)<3 then return end
        p[#p+1]=h
    end
    if #p==5 then return p end
end
function M.load(i)
    local p={slot=i,seq=0,pick=0}
    for k=1,5 do p[k]={0,0,0,xp=0,path=0} end
    if i then
        for n=0,1 do
            local f=file(i,n)
            if love.filesystem.isFile(f) then
                local prev=decode(love.filesystem.read(f),i)
                if prev and prev.seq>p.seq then p=prev end
            end
        end
    end
    return p
end
function M.save(p)
    if not p.slot then return false end
    local seq=p.seq+1
    local data={"C1 "..seq.." "..p.pick}
    for _,h in ipairs(p) do data[#data+1]=table.concat({h.xp,h[1],h[2],h[3],h.path}," ") end
    local s=table.concat(data,"\n").."\nend\n"
    local f=file(p.slot,seq)
    if not decode(s,p.slot) or not love.filesystem.write(f,s) or love.filesystem.read(f)~=s then return false end
    p.seq=seq
    return true
end
function M.apply(R,k)
    local a=R.pet
    local h=R.career.profile[k]
    a.index=k a.level=level(h)
    a.echo,a.medic,a.focus=h[1],h[2],h[3]
    if h.path>0 then a.contract=h.path end
    if a.e then a.e.level=a.level end
end
function M.start(R,game)
    R.career={profile=M.load(slot()),paid=max(0,(game.store.wave_group_number or 0)-1)}
end
function M.reward(R,st)
    local c=R.career
    local a=R.pet
    if not c or st~=R.battle or c.finished then return end
    local win=type(st.game_outcome)=="table" and st.game_outcome.victory
    local paid=win and (st.wave_group_total or st.wave_group_number or 0)+2 or max(0,(st.wave_group_number or 0)-1)
    if win then c.finished=true end
    if paid<=c.paid then return end
    local gain=paid-c.paid
    c.paid=paid
    if not a or not a.index then return end
    local h=c.profile[a.index]
    if h.xp>=45 then return end
    local old=level(h)
    h.xp=min(45,h.xp+gain)
    M.apply(R,a.index)
    local ok=M.save(c.profile)
    if R.ui and (not ok or level(h)>old) then
        R.ui.notice=ok and a.card.name.."    Ур. "..level(h).."   +1 очко" or "Опыт не сохранён"
        R.ui.noticeEnd=R.time+4
    end
end
function M.tick(R,game)
    local c=R.career
    if c.profile.slot==nil and slot() then c.profile=M.load(slot()) end
    if not R.pet and c.profile.pick>0 and not game.store.game_outcome and R.time>=(c.retry or 0) then
        c.retry=R.time+.25
        if R.pack.company.hire(R,game,c.profile.pick) then
            R.pet.selected=false
            R.ui.introduced=true
        end
    end
    M.reward(R,game.store)
end

local brass={238,182,71}
local gold={255,220,133}
local cream={255,245,219}
local slate={64,61,79}
local wood={61,43,32}
local dark={37,28,21}
local green={161,246,132}
local moss={53,94,58}
local function action(v,k)
    local p,i=v.p,v.i
    local h=p[i]
    if k=="tab" then v.open=not v.open v.err=nil return end
    if k<0 then v.i=-k return end
    if k==0 then p.pick=p.pick==i and 0 or i
    elseif k==6 then h[1],h[2],h[3],h.path=0,0,0,0
    elseif k<=3 and h[k]<3 and free(h)>0 then h[k]=h[k]+1
    elseif (k==4 or k==5) and level(h)>=3 then h.path=k-3
    else return end
    if not M.save(p) then v.p=M.load(p.slot) v.err=true else v.err=nil end
end
local function draw(R,v)
    local s=R.pack.ui.skin
    local z,w,h=s.metrics()
    local x,y=(w-870)/2,(h-600)/2
    local mx,my=love.mouse.getPosition()
    mx,my=mx/z,my/z
    local panel,text,wrap=s.panel,s.text,s.wrap
    local f,b=v.font,v.body
    local p,i=v.p,v.i
    local a=p[i]
    local list=R.pack.company.roster
    local card=list[i]
    v.boxes={}
    local function box(id,l,t,bw,bh,color,on)
        local hot=s.inside(l,t,bw,bh,mx,my)
        v.boxes[#v.boxes+1]={l*z,t*z,bw*z,bh*z,id}
        panel(l,t,bw,bh,color,hot and cream or on and brass or {130,118,110})
    end
    g.scale(z,z)
    if not v.open then
        local l=w/2+363
        local t=h/2-239
        box("tab",l,t,181,70,wood,true)
        local picked=p.pick>0 and list[p.pick]
        R.pack.art.actor((picked or card).key,l+31,t+54,1.25,1,love.timer.getTime(),false,0)
        text(f,"Капитаны",l+110,t+11,23,gold,116)
        text(b,picked and picked.name.."   ·   "..level(p[p.pick]) or "Выбрать",l+110,t+38,17,picked and green or cream,114)
        return
    end
    g.setColor(12,9,13,170) g.rectangle("fill",0,0,w,h)
    panel(x,y,870,600,wood,{164,162,183})
    panel(x+7,y+6,856,56,slate,{167,161,182})
    text(f,"Капитаны",x+435,y+15,32,cream,484)
    box("tab",x+22,y+13,128,40,wood)
    text(f,"‹  Герои",x+86,y+20,21,cream,108)
    for k,c in ipairs(list) do
        local l=x+19+(k-1)*167
        box(-k,l,y+75,163,86,k==i and {95,65,41} or dark,k==i)
        R.pack.art.actor(c.key,l+36,y+139,1.52,1,love.timer.getTime(),false,0)
        text(f,c.name,l+107,y+89,23,k==i and gold or cream,89)
        text(b,"Ур. "..level(p[k]),l+107,y+116,17,cream,89)
        if p.pick==k then text(b,"В отряде",l+107,y+135,15,green,89) end
    end
    panel(x+19,y+175,282,350,dark)
    text(f,card.job,x+160,y+190,24,gold,252)
    R.pack.art.actor(card.key,x+160,y+343,3.55,1,love.timer.getTime(),false,0)
    text(b,level(a)==10 and "Уровень 10" or "Уровень "..level(a).."     Опыт "..(a.xp%5).." / 5",x+160,y+353,19,cream,250)
    for j=1,5 do
        s.shape(x+41+(j-1)*48,y+379,45,9,(a.xp%5>=j or level(a)==10) and {88,196,250} or slate,2)
    end
    wrap(b,card.passive,x+160,y+399,250,17,cream,3)
    text(f,"R   "..card.skill.."   ·   "..card.cd.." с",x+160,y+450,19,gold,251)
    wrap(b,card.desc,x+160,y+474,253,16,cream,3)
    text(f,"Навыки    ·    Очки "..free(a),x+324,y+181,25,gold,325,true)
    box(6,x+702,y+176,148,34,slate)
    text(b,"Сбросить",x+776,y+182,17,cream,132)
    local skills={{"Двойной приём","Повторяет каждое "..(7-min(3,a[1]+1)).."-е применение пассивки."},
        {"Перевязка","При R лечит до "..min(3,a[2]+1).." раненых рядом на 24 ОЗ."},
        {"Боевой ритм","Пассивка сокращает откат R на "..(.25*min(3,a[3]+1)).." с."}}
    for j,d in ipairs(skills) do
        local t=y+219+(j-1)*57
        local ok=free(a)>0 and a[j]<3
        box(j,x+316,t,535,54,ok and {81,59,38} or dark,ok)
        text(f,d[1].."    "..a[j].."/3",x+332,t+4,20,cream,365,true)
        text(b,(a[j]<3 and "Далее  " or "")..d[2],x+332,t+27,16,gold,455,true)
        text(f,ok and "+" or a[j]==3 and "III" or "",x+819,t+10,25,green,42)
    end
    text(f,level(a)<3 and "Специализация с 3-го уровня" or "Выбери одну специализацию",x+583,y+395,21,gold,512)
    for j,d in ipairs(R.pack.company.contracts[card.key]) do
        local l=x+316+(j-1)*270
        box(j+3,l,y+424,265,101,a.path==j and moss or dark,a.path==j)
        text(f,d[1],l+132,y+432,20,a.path==j and green or gold,241)
        wrap(b,d[3],l+132,y+458,241,15,cream,4)
    end
    box(0,x+19,y+537,282,48,p.pick==i and slate or moss,true)
    text(f,p.pick==i and "Убрать из отряда" or "Взять в отряд",x+160,y+546,24,cream,253)
    text(b,v.err and "Ошибка записи. Проверь свободное место." or "Дополнительное место в отряде. Выбор сохраняется.",x+585,y+539,17,v.err and {255,114,92} or green,516)
    text(b,"За волну +1 опыта, за победу ещё +2. Сброс бесплатный.",x+585,y+562,16,cream,514)
end

function M.install(R)
    local director=require("director")
    local room,v
    local function visible()
        local screen=director.active_item
        if not screen or screen~=package.loaded.screen_map or not screen.window then room=nil v=nil return end
        local current=room and room.parent==screen.window and room or screen.window:ci("hero_room_view")
        if not current or current.hidden then room=current v=nil return end
        if not v or room~=current or v.p.slot~=slot() then
            local p=M.load(slot())
            v={p=p,i=max(1,p.pick),boxes={},font=require("klove.font_db"):f("hud",40),body=g.newFont("_assets/kr6-desktop/fonts/DroidSansBold.ttf",30)}
            room=current
        end
        return v
    end
    local present=g.present
    function g.present(...)
        local view=visible()
        if view and not R.failed.room then
            g.push("all") g.origin() g.setScissor() g.setShader()
            local ok,err=pcall(draw,R,view)
            g.pop()
            if not ok then R.failed.room=err R.log(err) end
        end
        return present(...)
    end
    local down,up,keys,release=love.mousepressed,love.mousereleased,love.keypressed,love.keyreleased
    local captured={}
    function love.mousepressed(x,y,b,...)
        local view=visible()
        if view and not R.failed.room then
            if b==1 then
                for _,box in ipairs(view.boxes) do
                    if R.pack.ui.skin.inside(box[1],box[2],box[3],box[4],x,y) then
                        captured[b]=true action(view,box[5]) view.boxes={} return
                    end
                end
            end
            if view.open then
                if b==2 then view.open=false view.boxes={} end
                captured[b]=true return
            end
        end
        if down then return down(x,y,b,...) end
    end
    function love.mousereleased(x,y,b,...)
        if captured[b] then captured[b]=nil return end
        if up then return up(x,y,b,...) end
    end
    function love.keypressed(k,...)
        if v and v.open and not R.failed.room and visible() then
            captured[k]=true
            if k=="escape" then v.open=false v.boxes={}
            elseif k=="left" or k=="right" then v.i=(v.i-1+(k=="left" and -1 or 1))%5+1
            elseif k:match("^[1-5]$") then v.i=tonumber(k) end
            return
        end
        if keys then return keys(k,...) end
    end
    function love.keyreleased(k,...)
        if captured[k] then captured[k]=nil return end
        if release then return release(k,...) end
    end
    local update=R.game.update
    function R.game:update(...)
        local st=self.store
        local result=update(self,...)
        if st and st.game_outcome and not R.failed.reward then
            local ok,err=pcall(M.reward,R,st)
            if not ok then R.failed.reward=err R.log(err) end
        end
        return result
    end
end
return M
