-- Only the 50/70 px picture is replaced. The button, frame, price, rank
-- pips and confirmation are the game's original controls.
local M={}
local order={"archers","ranger","crossbows","sniper","catapult","culverine",
    "wizard","forger","alchemist","sunray_master","light_priestess","tree",
    "knights","elven_barrack","wildcat","owl","miners"}
local encoded="__EMBED_CRESTS__"
local sheet
local tiles={}
function M.prepare(g)
    if sheet then return true end
    if not (love and love.filesystem and love.filesystem.newFileData and g and g.newImage and g.newQuad) then return false end
    local png=love.filesystem.newFileData(encoded,"crests.png","base64")
    local texture=g.newImage(png)
    local w,h=texture:getDimensions()
    assert(w==h and w%6==0,"Bad ability atlas")
    local sz=w/6
    texture:setFilter("linear","linear")
    for i,k in ipairs(order) do
        local x,y=(i-1)%6*sz,math.floor((i-1)/6)*sz
        tiles[k]={g.newQuad(x,y,sz,sz,w,h),g.newQuad(x,y+h/2,sz,sz,w,h)}
    end
    sheet=texture
    return true
end
function M.draw(g,kind,x,y,size,disabled)
    local frames=tiles[kind]
    if not (sheet and frames and size>0) then return end
    local scale=size*6/sheet:getWidth()
    g.setColor(255,255,255,255)
    g.draw(sheet,frames[disabled and 2 or 1],x-size*.5,y-size*.5,0,scale,scale)
end
return M
