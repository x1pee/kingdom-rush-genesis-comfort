"""Check the packed artwork through the installation's own image decoder, without a window."""
from pathlib import Path
import ctypes
import sys
import base64

root=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(root/"heroes"))
from lua_runtime import run

game=Path(sys.argv[1]).resolve()
lib=ctypes.CDLL(str(game/"love.dll"))
encoded=base64.b64encode((root/"assets/crests.png").read_bytes()).decode("ascii")
src=(root/"crests.lua").read_text("utf8").replace("__EMBED_CRESTS__",encoded)
assert src in (root/"build/GenesisComfort.lua").read_text("utf8")
code="local dll=[["+game.as_posix()+"/love.dll]]\n"+r"""
love={}
love.filesystem=assert(package.loadlib(dll,"luaopen_love_filesystem"))()
love.image=assert(package.loadlib(dll,"luaopen_love_image"))()
local g={}
local count,quads,drawn,image=0,0,0
g.newImage=function(data)
    image=love.image.newImageData(data)
    count=count+1
    return {getDimensions=function()return image:getWidth(),image:getHeight()end,
        getWidth=function()return image:getWidth()end,
        setFilter=function(_,a,b) assert(a=="linear" and b=="linear")end}
end
g.newQuad=function(x,y,w,h,aw,ah)
    assert(x>=0 and x+w<=aw and y>=0 and y+h<=ah and w==144 and h==144)
    quads=quads+1
    return {x=x,y=y,w=w,h=h}
end
g.setColor=function()end
local seen={}
g.draw=function(tex,q,x,y,angle,sx,sy)
    assert(x==0 and y==0 and sx==sy and math.abs(q.w*sx-size)<.00001)
    assert(q.x==((index-1)%6)*144 and q.y==(math.floor((index-1)/6)+bank*3)*144)
    local _,_,_,a=image:getPixel(q.x,q.y)
    assert(a==0)
    local chroma,total,code=0,0,0
    for px=20,124,8 do
        for py=20,124,8 do
            if (px-72)^2+(py-72)^2<69^2 then
                local r,g,b,alpha=image:getPixel(q.x+px,q.y+py)
                assert(alpha==255)
                total=total+1
                chroma=chroma+math.max(r,g,b)-math.min(r,g,b)
                code=(code*67+r*65536+g*256+b)%2147483629
            end
        end
    end
    if bank==0 then assert(chroma/total>54) else assert(chroma/total<36) end
    if size==50 then assert(not seen[code]) seen[code]=true end
    drawn=drawn+1
end
local crests=(function()
"""+src+"\nend)()\n"+r"""
assert(crests.prepare(g) and crests.prepare(g))
assert(quads==34 and count==1)
local names={"archers","ranger","crossbows","sniper","catapult","culverine","wizard","forger",
    "alchemist","sunray_master","light_priestess","tree","knights","elven_barrack","wildcat","owl","miners"}
for i,k in ipairs(names) do
    index=i
    for b=0,1 do
        bank=b
        for _,w in ipairs({50,70}) do
            size=w
            crests.draw(g,k,w/2,w/2,w,b==1)
        end
    end
end
assert(drawn==68)
return "17 icons, 34 distinct frames, 68 draws at two sizes, native PNG decode once OK"
"""
print(run(game,code))
