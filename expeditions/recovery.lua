-- Fixed HP per second, independent of maximum health, proximity and attack timers.
local M = {}
local band = require("bit").band
local floor, min, max = math.floor, math.min, math.max
local rates = {
    hero_bolin=.5, hero_illiana=.6, hero_zefira=.8, hero_myriath=.9,
    hero_ashbite=.7, hero_faustus=.8, hero_drakkan=.9, hero_osnir=1.1,
    hero_princess=1.3, hero_oni=1.7, hero_connor=1.9, hero_ignus=2.2,
    hero_gerald=3.0, hero_rhodes=3.2, hero_malik=3.5,
}
local function flagged(e, flag)
    local f = e.vis and e.vis.flags
    return type(f)=="number" and type(flag)=="number" and band(f,flag)~=0
end
local function live(e)
    local h=e and e.health
    return h and not e.pending_removal and not h.dead and type(h.hp)=="number" and h.hp>0
        and type(h.hp_max)=="number" and h.hp_max>0
end
function M.rate(e)
    if not live(e) or e.enemy or e.tower or e.tower_holder or e.barrack or flagged(e,F_ENEMY) then return end
    if e.hero then return rates[e.template_name] or (e.ranged and .6 or 1.5) end
    if e.soldier or e.reinforcement or (e.unit and flagged(e,F_FRIEND)) then
        if e.ranged then return .5 end
        return (e.health.armor or 0)>=.35 and 1.4 or .9
    end
end

function M.start(R)
    R.credit=setmetatable({}, {__mode="k"})
end
function M.tick(R,store,dt)
    if store.paused or dt<=0 or not store.entities then return end
    local credit=R.credit
    for _,e in pairs(store.entities) do
        if e.enemy and R.pressure and R.pressure>0 then R.pack.levels.spawn(R,e) end
        local rate=M.rate(e)
        -- Suppress the native hero rest burst and hostile passive regeneration.
        -- Never zero healing spells, talents, or shared level-stat tables.
        if type(e.regen)=="table" and type(e.regen.health)=="number" and e.regen.health~=0 then
            local owner=e.aura and e.ignore_base_regen and store.entities[e.aura.source_id]
            if (rate and e.hero) or e.enemy or (owner and owner.enemy) then
                e.regen.health=0
            end
        end
        local h=e.health
        if rate and h.hp<h.hp_max then
            local amount=(credit[e] or 0)+rate*dt
            local gain=floor(amount+1e-8)
            if gain>0 then h.hp=min(h.hp_max,h.hp+gain) end
            credit[e]=h.hp<h.hp_max and max(0,amount-gain) or nil
        else
            credit[e]=nil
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
