-- HP per simulation second. Ordinary attacks and movement do not reset rest.
local M={rest_delay=5, rest_factor=5}
local band=require("bit").band
local floor,min,max=math.floor,math.min,math.max
local rates={
    hero_bolin=.5, hero_illiana=.6, hero_zefira=.8, hero_myriath=.9,
    hero_ashbite=.7, hero_faustus=.8, hero_drakkan=.9, hero_osnir=1.1,
    hero_princess=1.3, hero_oni=1.7, hero_connor=1.9, hero_ignus=2.2,
    hero_gerald=3.0, hero_rhodes=3.2, hero_malik=3.5,
}
local states
local function flagged(e,flag)
    local f=e.vis and e.vis.flags
    return type(f)=="number" and type(flag)=="number" and band(f,flag)~=0
end
local function hostile(e)
    return e.enemy or flagged(e,F_ENEMY)
end
local function live(e)
    local h=e and e.health
    return h and not e.pending_removal and not h.dead and type(h.hp)=="number" and h.hp>0
        and type(h.hp_max)=="number" and h.hp_max>0
end
function M.boss(e)
    return e.boss or type(e.enemy)=="table" and e.enemy.boss or
        (e.template_name or ""):find("boss",1,true)~=nil
end
local function rounded(x) return floor(x*10+.5)/10 end
local function base(e,units)
    if not live(e) or e.tower or e.tower_holder or e.barrack then return end
    local h=e.health
    if hostile(e) then
        -- At most 3.6% over 30 s at typical HP. Bosses get more HP, a lower fraction.
        if M.boss(e) then return max(.6,min(8,h.hp_max*.00055)),true end
        return max(.03,min(1.2,h.hp_max*.001)),true
    end
    if e.hero then
        local level=type(e.hero)=="table" and tonumber(e.hero.level) or 1
        local r=rates[e.template_name] or (e.ranged and .6 or 1.5)
        return rounded(r*(1+min(9,max(0,level-1))*.05))
    end
    if e.soldier or e.reinforcement or e.summon or (e.unit and flagged(e,F_FRIEND)) then
        local soldier=type(e.soldier)=="table" and e.soldier
        local source=units and soldier and units[soldier.tower_id]
        local t=source and source.tower
        local r=min(1.8,max(.35,h.hp_max*.008))
        if (h.armor or 0)>=.35 then r=r*1.12 end
        if t and (t.level or 0)>=3 then
            -- Existing barracks upgrades: brace while blocking, recover while disengaged.
            if t.type=="knights" and soldier.target_id and h.hp<h.hp_max*.5 then
                r=r*(t.level>=4 and 1.65 or 1.35)
            elseif t.type=="elven_barrack" and not soldier.target_id then
                r=r*(t.level>=4 and 1.45 or 1.25)
            end
        end
        return rounded(r)
    end
end
function M.rate(e)
    if not live(e) then return end
    local s=states and states[e]
    return s and s.rate or base(e)
end
function M.start(R)
    states=setmetatable({}, {__mode="k"})
    R.recovery=states
end
function M.tick(R,store,dt)
    if store.paused or dt<=0 or not store.entities then return end
    local units=store.entities
    for _,e in pairs(units) do
        if e.enemy and R.pressure and R.pressure>0 then R.pack.levels.spawn(R,e) end
        local rate,foe=base(e,units)
        local regen=type(e.regen)=="table" and e.regen
        if regen and type(regen.health)=="number" and regen.health~=0 then
            local owner=e.aura and e.ignore_base_regen and units[e.aura.source_id]
            if rate or (owner and owner.enemy) then regen.health=0 end
        end
        if not rate then
            states[e]=nil
        else
            local h=e.health
            local stamp=regen and regen.last_hit_ts
            local s=states[e]
            if not s then
                s={bank=0,quiet=0}
                states[e]=s
            end
            local loss=s.maxhp==h.hp_max and s.hp-h.hp or 0
            -- A hit observed at the end of a long frame cannot give rest credit
            -- for the time before impact. Some summons have no native hit clock.
            local now=store.tick_ts
            local stamped=type(stamp)=="number" and stamp>0 and stamp~=s.stamp
                and stamp<=now and stamp>=now-dt-1e-7
            local hit=loss>0 or stamped
            local quiet_dt=dt
            if hit then
                quiet_dt=stamped and min(dt,max(0,now-stamp)) or 0
                s.quiet,s.wound,s.burst=0,now-quiet_dt,max(0,loss)
            end
            s.rate=rate
            if h.hp>=h.hp_max or foe and h.ignore_damage then
                s.bank,s.quiet=0,0
            else
                -- Split a frame at the threshold so 30 and 200 FPS agree.
                local fast=0
                if not foe then
                    fast=max(0,quiet_dt-(M.rest_delay-s.quiet))
                    s.quiet=min(M.rest_delay,s.quiet+quiet_dt)
                end
                local active=dt
                if hit and s.hp and s.hp>=s.maxhp then
                    active=stamped and quiet_dt or min(dt,1/30)
                end
                local amount=s.bank+rate*(active+fast*(M.rest_factor-1))
                local gain=floor(amount+1e-8)
                if gain>0 then h.hp=min(h.hp_max,h.hp+gain) end
                s.bank=max(0,amount-gain)
                if h.hp>=h.hp_max then s.bank,s.quiet=0,0
                elseif not foe and s.quiet>=M.rest_delay-1e-8 then s.rate=rate*M.rest_factor end
            end
            s.hp,s.maxhp,s.stamp=h.hp,h.hp_max,stamp
        end
    end
end
-- Native infobar -> part A -> with_health. Green strip starts at (63,37.4).
-- Leave its left side to the game's current/max HP text. Never draw in world space.
local labels={}
function M.draw(g,font,e,ru)
    local rate=M.rate(e)
    if not rate or not font then return end
    local key=ru and rate or -rate
    local text=labels[key]
    if not text then
        local n=floor(rate*10+.5)
        text="+"..floor(n/10)..(ru and "," or ".")..(n%10)
        labels[key]=text
    end
    local w,h=font:getWidth(text),font:getHeight()
    local wide=e.health.hp_max>=1000
    local scale=min(14.5/h,(wide and 24 or 31)/max(1,w))
    local x,y=(wide and 169 or 160)-w*scale,44.5-h*scale*.5
    g.setFont(font)
    g.setColor(12,21,14,255)
    local r=1
    g.print(text,x-r,y,0,scale,scale)
    g.print(text,x+r,y,0,scale,scale)
    g.print(text,x,y-r,0,scale,scale)
    g.print(text,x,y+r,0,scale,scale)
    g.setColor(182,255,158,255)
    g.print(text,x,y,0,scale,scale)
end
return M
