-- Shared, selected-unit readout in the stock 390 x 59 infobar.
local M={}
local min,max=math.min,math.max
local function num(n,ru,places)
    local s=string.format("%."..(places or 1).."f",n)
    if ru then s=s:gsub("%.",",") end
    return s
end
local function pct(n,ru)
    local x=n*100
    return num(x,ru,math.abs(x-math.floor(x+.5))<.001 and 0 or 1).."%"
end
local function attack(e)
    local melee=e.soldier and e.soldier.target_id or e.enemy and e.enemy.blockers and e.enemy.blockers[1]
    local first=melee and e.melee or e.ranged
    local second=first==e.ranged and e.melee or e.ranged
    for i=1,2 do
        local lane=i==1 and first or second
        local chosen
        for _,a in ipairs(lane and lane.attacks or {}) do
            if not a.disabled and type(a.cooldown)=="number" and a.cooldown>0 then
                if a.basic_attack then chosen=a break end
                chosen=chosen or a
            end
        end
        if chosen then
            local shared=chosen.shared_cooldown and type(lane.cooldown)=="number" and lane.cooldown>0
            return chosen,shared and lane or chosen
        end
    end
end
function M.data(R,e)
    local a,clock=attack(e)
    local v=R.roster and R.roster[e]
    local field=v and v.fields and v.fields[clock]
    local cd=clock and clock.cooldown
    local original=field and field.cooldown and field.cooldown.base or cd
    local h=e.health
    local wall=e.template_name=="hero_malik"
    local bonus=v and (v.bonus or 0) or 0
    if wall then bonus=bonus-math.floor((h.hp_max-bonus)*.45+.5) end
    return {speed=cd and 1/cd,haste=cd and original/cd-1 or 0,range=a and a.max_range,
        armor=tonumber(h.armor) or 0,magic=tonumber(h.magic_armor) or 0,
        bonus=max(0,bonus),rank=v and v.rank,cd=cd,heal=R.pack.recovery.rate(e)}
end
-- Replace the bands, not the physical and magic shield icons. The lives of
-- selected enemies stay in the top row. The same view is reused for towers.
function M.bind(bar,gui)
    for _,kind in ipairs({1,2}) do
        local group=bar:ci("infobar_stats_type_"..kind)
        for _,child in ipairs(group and group.children or {}) do
            local id=child.id or ""
            if child.draw and (id:match("^armor_.*%d%d$") or id=="armor" or id=="respawn" or id=="respawn_icon") then
                local draw=child.draw
                function child:draw(...)
                    local e=gui.selected_entity
                    if not M.unit(gui,e) then return draw(self,...) end
                end
            end
        end
    end
end
function M.unit(gui,e)
    return e and (e.hero or e.enemy or e.soldier or e.reinforcement or e.summon)
        and e.health and e.health.hp_max and not e.health.dead and not gui.gui_hud_hidden
        and not e.tower and not e.pending_removal
end
function M.draw(R,bar,gui,g,font,e,ru)
    if not font or not M.unit(gui,e) then return end
    local d=M.data(R,e)
    R.pack.recovery.draw(g,font,e,ru)
    local function label(s,x,y,width,h,r,b,c)
        local k=min(h/font:getHeight(),width/max(1,font:getWidth(s)))
        local left,top=x+(width-k*font:getWidth(s))*.5,y+(h-k*font:getHeight())*.5
        g.setFont(font)
        g.setColor(12,10,19,255)
        g.print(s,left-1,top,0,k,k)
        g.print(s,left+1,top,0,k,k)
        g.print(s,left,top+1,0,k,k)
        g.print(s,left,top-1,0,k,k)
        g.setColor(r,b,c,255)
        g.print(s,left,top,0,k,k)
    end
    label(pct(d.armor,ru),275,8,43,17,255,225,164)
    label(pct(d.magic,ru),275,31,43,17,140,237,255)
    local speed=d.speed and num(d.speed,ru,2)..(ru and "/с" or "/s") or "—"
    label(speed,323,d.rank and 9 or 32,58,16,255,248,218)
    if d.rank then
        label("+"..pct(d.haste,ru),325,31,54,15,163,250,134)
        if d.bonus>0 then
            local wide=e.health.hp_max>=1000
            label("+"..d.bonus,wide and 131 or 118,38,18,13,255,225,129)
        end
    end
    if not gui.comfort_tooltip or not bar.screen_to_view or not love.mouse then return end
    local x,y=bar:screen_to_view(love.mouse.getPosition())
    if x<60 or x>384 or y<6 or y>58 then return end
    local lines={}
    if d.rank then
        local rank,fraction,wave,cost=R.pack.service.progress(R,e)
        local v=R.roster[e]
        lines[#lines+1]=(ru and "Ветеранство " or "Veterancy ")..rank.."/"..R.pack.service.maxRank
        if cost then
            lines[#lines+1]=(ru and "Опыт " or "XP ")..math.floor(v.xp).."/"..cost
                ..(wave>0 and ((ru and " · с волны " or " · wave ")..wave) or "")
        end
        lines[#lines+1]=(ru and "ОЗ " or "HP ")..(e.health.hp_max-d.bonus).." + "..d.bonus
            ..(ru and "   Урон ×" or "   Damage ×")..num(v.dmg or 1,ru,2)
        lines[#lines+1]=(ru and "Перезарядка умений до −" or "Skill cooldown up to −")..pct(v.hasteSkill or 0,ru)
        if R.pack.service.rate(e)>1 then
            lines[#lines+1]=(ru and "Опыт за урон ×" or "Damage XP ×")..num(R.pack.service.rate(e),ru,2)
        end
        if v.castCut and v.castCut>0 then
            lines[#lines+1]=(ru and "Время применения −" or "Cast time −")..pct(v.castCut,ru)
        end
        if rank>=6 then
            lines[#lines+1]=(ru and "Лечение приёма ×" or "Situational healing ×")..num(v.signature,ru,2)
                ..(v.move and v.move>0 and ((ru and "   Ход +" or "   Move +")..pct(v.move,ru)) or "")
        end
    end
    if d.cd then
        lines[#lines+1]=(ru and "Атака каждые " or "Attack every ")..num(d.cd,ru,2)..(ru and " с" or " s")
            ..(d.range and ((ru and " · Дальность " or " · Range ")..math.floor(d.range+.5)) or "")
    end
    lines[#lines+1]=(ru and "Физ. защита " or "Armor ")..pct(d.armor,ru)..(ru and "   Маг. защита " or "   Magic resist ")..pct(d.magic,ru)
    if d.heal then lines[#lines+1]=(ru and "Восстановление " or "Regeneration ")..num(d.heal,ru,2)..(ru and " ОЗ/с" or " HP/s") end
    gui.comfort_tooltip(bar,190,e.hero and -50 or -3,ru and "Характеристики" or "Statistics",table.concat(lines,"\n"))
end
return M
