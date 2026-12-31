-- Frontier terrain. Bake the road network into a single native background frame.
local M={}
local g=love.graphics
local sqrt=math.sqrt
local key="GenesisComfort_Frontier_Land"
local session
local paint=[[
extern vec2 worldSize;
extern number radius;
extern number winter;
float hash(vec2 p) {
    vec3 q=fract(vec3(p.xyx)*vec3(.1031,.1030,.0973));
    q+=dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p) {
    vec2 i=floor(p), f=fract(p);
    f=f*f*(3.0-2.0*f);
    return mix(mix(hash(i),hash(i+vec2(1.,0.)),f.x),
               mix(hash(i+vec2(0.,1.)),hash(i+vec2(1.)),f.x),f.y);
}
vec4 effect(vec4 tint,Image mask,vec2 uv,vec2 screen) {
    float h=Texel(mask,uv).r;
    if(h<.005) return vec4(0.);
    vec2 p=uv*worldSize;
    float large=noise2(p*.034);
    float mid=noise2(p*.107);
    float fine=noise2(p*.38);
    float grain=hash(floor(p*1.25));
    float relief=(large-.5)*5.8+(mid-.5)*5.2+(fine-.5)*3.6;
    float d=h*48.-48.+radius+relief;
    float diff=Texel(mask,uv+vec2(.9,1.8)/worldSize).r-Texel(mask,uv-vec2(.9,1.8)/worldSize).r;
    float k=clamp(diff*12.,-1.,1.);
    vec3 track=mix(vec3(.990,.827,.433),vec3(.592,.802,.935),winter);
    vec3 verge=mix(vec3(.737,.470,.179),vec3(.310,.518,.802),winter);
    vec3 rim=mix(vec3(.374,.296,.107),vec3(.247,.369,.646),winter);
    vec3 lip=mix(vec3(.564,.723,.152),vec3(.951,.985,1.),winter);
    vec3 col=mix(verge,track,smoothstep(-1.,10.,d));
    col=mix(rim,col,smoothstep(-2.,1.2,d));
    col=mix(col,lip,smoothstep(1.8,3.8,-d));
    col+=.048*(large-.5)+.07*(mid-.5)+.065*(fine-.5)+.043*(grain-.5);
    col+=k*.158*(1.-smoothstep(.0,7.,abs(d)));
    col-=smoothstep(.67,.75,mid)*.042;
    col+=smoothstep(.66,.69,fine)*.022;
    float a=smoothstep(-8.,-3.,d);
    return vec4(col,a);
}
]]

local function color(c,a) g.setColor(c[1],c[2],c[3],a or 255) end
local function poly(c,...) color(c) g.polygon("fill",...) end
local function oval(c,x,y,w,h,a)
    color(c,a)
    g.ellipse("fill",x,y,w,h,12)
end
local function line(c,w,...)
    color(c)
    g.setLineWidth(w)
    g.line(...)
end
local rock={{65,51,32},{147,118,76},{218,187,132},{255,224,153}}
local ice={{46,76,137},{79,150,214},{158,226,250},{240,253,255}}
local function pebble(p,x,y,w,h)
    oval(p[1],x+1,y+h*.32,w*1.32,h*.82,85)
    poly(p[1],x-w,y,x-w*.4,y-h,x+w*.55,y-h*.8,x+w,y,x+w*.48,y+h*.62,x-w*.59,y+h*.65)
    poly(p[2],x-w*.77,y,x-w*.36,y-h*.76,x+w*.46,y-h*.57,x+w*.77,y,x+w*.4,y+h*.37,x-w*.42,y+h*.4)
    poly(p[3],x-w*.77,y,x-w*.36,y-h*.76,x+w*.46,y-h*.57,x+w*.15,y-h*.09)
    line(p[4],.65,x-w*.53,y-h*.4,x-w*.32,y-h*.71,x+w*.13,y-h*.63)
end
local shadow={38,32,55}
local function crystal(x,y,s,lean)
    local dx=s*lean
    oval(shadow,x+2,y,7*s,2.4*s,90)
    poly(ice[1],x-4*s,y,x-5*s+dx,y-12*s,x+dx,y-21*s,x+4*s+dx,y-12*s,x+4*s,y)
    poly(ice[3],x-3*s,y-s,x-4*s+dx,y-12*s,x+dx,y-19*s,x+3*s+dx,y-11*s,x+3*s,y-s)
    poly(ice[2],x,y-s,x+dx,y-10*s,x+3*s+dx,y-11*s,x+3*s,y-s)
    poly(ice[4],x-4*s+dx,y-12*s,x+dx,y-19*s,x+dx,y-10*s)
    line(ice[4],.85,x+dx,y-10*s,x,y-3*s)
end
local function reeds(x,y,s)
    local base={68,91,16}
    local leaf={164,193,35}
    for _,u in ipairs({-4,5,1}) do
        local h=(u==1 and 9 or 6)*s
        poly(base,x-1.6*s,y,x+u*s,y-h,x+1.6*s,y)
        line(leaf,.85,x,y-1,x+u*s*.76,y-h*.78)
    end
end
local wood={84,47,24}
local amber={234,157,53}
local cream={255,228,140}
local function freight(x,y,s)
    g.push() g.translate(x,y) g.scale(s,s)
    oval(shadow,2,1,16,5,98)
    poly(wood,-11,-16,3,-20,12,-16,12,-2,0,2,-11,-2)
    poly({172,94,32},-10,-14,-1,-11,-1,0,-10,-3)
    poly({125,65,21},1,-11,11,-14,11,-3,1,0)
    poly(amber,-9,-16,3,-19,10,-16,0,-13)
    line(amber,1.6,-9,-4,-2,-10)
    line(amber,1.3,2,-2,10,-13)
    line(cream,.9,-10,-15,0,-12,11,-15)
    for i=0,3 do
        oval(wood,10,1-i*1.7,5.3,2.3)
        oval(amber,10,.5-i*1.7,4.4,1.8)
    end
    oval(cream,10,-5.5,4,1.6)
    g.pop()
end

local function roadlines(d)
    local lines={}
    for i,path in ipairs(d.paths) do
        local pts={}
        for _,p in ipairs(path) do
            pts[#pts+1]=p.x
            pts[#pts+1]=-p.y
        end
        lines[i]=pts
    end
    return lines
end

local function trace(lines,width)
    g.setLineWidth(width)
    for _,pts in ipairs(lines) do g.line(pts) end
end

local function surface(d,winter,scale,cx,cy,canvas)
    local lines=roadlines(d)
    local mask=g.newCanvas(d.width*scale,d.height*scale)
    g.setCanvas(mask)
    g.clear(0,0,0,255)
    g.origin() g.scale(scale,scale) g.translate(cx,cy)
    g.setLineJoin("bevel")
    for r=48,1,-1 do
        local shade=math.floor((48-r+.5)*255/48+.5)
        g.setColor(shade,shade,shade,255)
        trace(lines,2*r)
    end
    g.setCanvas(canvas) g.origin()
    local ok,shader=pcall(g.newShader,paint)
    if ok then
        shader:send("worldSize",{d.width,d.height})
        shader:send("winter",winter and 1 or 0)
        shader:send("radius",d.roadWidth/2)
        g.setShader(shader)
        g.setColor(255,255,255,255)
        g.draw(mask,0,0)
        g.setShader()
    else
        print("[Expedition] Terrain shader fallback "..tostring(shader))
        g.scale(scale,scale) g.translate(cx,cy)
        local swatches=winter and {{179,209,249},{244,252,255},{88,129,186},{128,185,225},{152,203,240}}
            or {{141,174,33},{111,132,22},{116,85,32},{202,146,69},{250,208,109}}
        for i,width in ipairs({12,8,4,1,-7}) do
            color(swatches[i]) trace(lines,d.roadWidth+width)
        end
    end
    if mask.release then mask:release() end
end

local function details(d,winter)
    local seed=533
    local function rand()
        seed=(seed*48271)%2147483647
        return seed/2147483647
    end
    local function clear(x,y,minDist)
        for _,path in ipairs(d.paths) do
            for _,p in ipairs(path) do
                if (p.x-x)^2+(p.y+y)^2 < minDist^2 then return false end
            end
        end
        for _,p in ipairs(d.holders) do
            if (p.x-x)^2+(p.y+y)^2 < 38^2 then return false end
        end
        return true
    end
    local stone=winter and ice or rock
    local fleck=winter and {62,126,185} or {164,96,42}
    local shine=winter and {254,255,255} or {255,240,172}
    local rad=d.roadWidth/2
    for _,path in ipairs(d.paths) do
        for i=2,#path-1 do
            local a,b,p=path[i-1],path[i+1],path[i]
            local dx,dy=b.x-a.x,a.y-b.y
            local len=sqrt(dx*dx+dy*dy)
            if len>.01 then
                dx,dy=dx/len,dy/len
                for _,side in ipairs({-1,1}) do
                    local t=side*(rad-3-rand()^2*25)
                    local x,y=p.x+dy*t,-p.y-dx*t
                    if rand()<.59 then
                        local w,h=.5+rand()*2,.45+rand()*.83
                        oval(fleck,x,y,w,h,88)
                        oval(shine,x-.2,y+h,w*.8,.51,148)
                    end
                    local offset=side*(rad+1+rand()*8)
                    x,y=p.x+dy*offset,-p.y-dx*offset
                    if rand()<.54 and clear(x,y,rad-1.5) then
                        local size=rand()
                        if size<.48 then
                            pebble(stone,x,y,1.45+rand()*3.5,1+rand()*2.2)
                        elseif winter then
                            oval({116,156,214},x+1,y+1,4,2,130)
                            oval({251,255,255},x,y,4,1.8,210)
                        else
                            reeds(x,y,.48+rand()*.5)
                        end
                    end
                end
            end
        end
    end
    local occupied={}
    for _,path in ipairs(d.paths) do
        for i=12,#path-8,11 do
            local a,b,p=path[i-1],path[i+1],path[i]
            local dx,dy=b.x-a.x,a.y-b.y
            local len=sqrt(dx*dx+dy*dy)
            if len>.01 then
                local t=(rand()<.5 and -1 or 1)*(rad+20+rand()*8)/len
                local x,y=p.x+dy*t,-p.y-dx*t
                local safe=x>18 and x<1006 and y< -85 and y> -685 and clear(x,y,rad+14)
                for _,q in ipairs(occupied) do
                    if (q.x-x)^2+(q.y-y)^2<124^2 then safe=false end
                end
                if safe then
                    occupied[#occupied+1]={x=x,y=y}
                    if winter then
                        crystal(x-5,y,.63,-6) crystal(x,y,1.19,1) crystal(x+6,y,.71,5)
                        pebble(ice,x-4,y+1,4,3)
                    elseif #occupied%3==1 then freight(x,y,.94)
                    else
                        pebble(rock,x,y,8,6)
                        pebble(rock,x-7,y+1,5,3.7)
                        reeds(x+7,y,1.08)
                        for j=1,3 do oval(cream,x+3+rand()*7,y-rand()*5,1.3,1.2) end
                    end
                end
            end
        end
    end
end

-- A bullion cart and a split runestone are silhouettes, not selectable objects.
local function cart(x,y,flip)
    g.push() g.translate(x,y) g.scale(flip,1)
    oval(shadow,0,1,34,7,93)
    local timber={153,79,31}
    local rim={58,39,34}
    local spoke={194,121,54}
    line(rim,5,-12,-12,-35,-5)
    line(spoke,2,-12,-13,-35,-6)
    line(rim,5,-20,-12,-39,-9)
    line(spoke,2,-20,-13,-39,-10)
    poly(rim,-24,-27,8,-33,22,-26,20,-11,-13,-4,-22,-9)
    poly(timber,-21,-25,-14,-21,-13,-7,-20,-11)
    poly({107,51,24},-19,-26,8,-31,20,-26,-12,-21)
    for i=0,5 do
        local xx=-12+i*4.4
        local yy=-25-(i%3)*1.8
        for j=1,3 do
            oval(wood,xx,yy-j*2,4.2,2.1)
            oval(amber,xx,yy-j*2-.5,3.8,1.8)
        end
        oval(cream,xx,yy-6.7,3.3,1.45)
    end
    for j=0,2 do
        local y0=-20+j*4.3
        poly(timber,-12,y0,20,y0-5.8,19.5,y0-2,-12,y0+3.7)
        line(spoke,1,-12,y0,20,y0-5.8)
    end
    for _,xx in ipairs({-10,16}) do
        local yy=-20-(xx+12)*.18
        line(rim,3,xx,yy,xx,yy+12)
        oval(cream,xx,yy+1,1,1)
    end
    local x0,y0=4,-7
    oval(rim,x0,y0,11,11)
    oval(spoke,x0,y0,9,9)
    oval(rim,x0,y0,7,7)
    for j=0,2 do
        local dx,dy=7*math.cos(j*math.pi/3),7*math.sin(j*math.pi/3)
        line(spoke,1.6,x0+dx,y0+dy,x0-dx,y0-dy)
    end
    oval(wood,x0,y0,4,4)
    oval(amber,x0,y0,2.3,2.3)
    reeds(19,0,1)
    g.pop()
end

local function monolith(x,y,flip)
    g.push() g.translate(x,y) g.scale(flip,1)
    local navy={38,61,114}
    local blue={83,111,161}
    local glow={108,238,255}
    oval(ice[1],1,1,29,6,70)
    crystal(-12,-2,1.2,-6)
    poly(navy,-13,-4,-12,-34,-6,-45,6,-47,14,-38,11,-4,4,0)
    poly(blue,-11,-5,-10,-33,-5,-43,3,-43,3,-6,-2,-3)
    poly({58,88,142},5,-42,12,-36,9,-6,5,-6)
    line(navy,4,-3,-9,-3,-31,2,-26,-8,-17)
    line(glow,1.8,-3,-9,-3,-31,2,-26,-8,-17)
    line(glow,1.8,-8,-31,-3,-26)
    poly(ice[3],-14,-32,-12,-40,-6,-46,6,-48,14,-40,14,-35,7,-36,2,-34,-5,-36)
    poly(ice[4],-13,-35,-11,-41,-6,-46,6,-47,13,-40,6,-40,2,-37,-5,-39)
    crystal(13,0,1.24,4)
    crystal(19,1,.8,6)
    pebble(ice,-10,0,6,4)
    oval(ice[4],1,0,10,2.7)
    g.pop()
end

local function mark(d,winter)
    local seen={}
    for i,p in ipairs(d.exits) do
        local k=p.x.."/"..p.y
        if not seen[k] then
            seen[k]=true
            local ang=winter and (i==1 and 0 or math.pi) or math.pi*.5
            g.push() g.translate(p.x,-p.y) g.rotate(ang)
            for _,x in ipairs({-36,-24}) do
                line(winter and ice[1] or wood,5,x-6,-10,x+1,0,x-6,10)
                line(winter and ice[4] or cream,2.5,x-6,-10,x+1,0,x-6,10)
            end
            for _,side in ipairs({-1,1}) do
                for j=-2,2 do
                    local x,y=j*10,side*(d.roadWidth*.5+1)
                    poly(winter and ice[1] or rock[1],x-5,y-3,x+5,y-3,x+4,y+3,x-5,y+3)
                    poly(winter and ice[3] or rock[3],x-4,y-2,x+4,y-2,x+3,y+1,x-4,y+2)
                    line(winter and ice[4] or cream,1,x-3,y-2,x+3,y-2)
                end
            end
            g.pop()
        end
    end
end

local function bake(d,id)
    local winter=id==6
    local scale=2
    local ok,canvas=pcall(g.newCanvas,d.width*scale,d.height*scale)
    if not ok then scale=1 canvas=g.newCanvas(d.width,d.height) end
    local cx,cy=d.width/2-d.center.x,d.height/2+d.center.y
    local bg=g.newImage(winter and "assets/rift.png" or "assets/mint.png")
    local previous=g.getCanvas()
    g.push("all")
    local success,reason=pcall(function()
        g.setCanvas(canvas) g.origin() g.setScissor() g.setShader()
        g.setBlendMode("alpha")
        g.setColor(255,255,255,255)
        g.clear(0,0,0,255)
        if d.pass then g.setColor(255,230,182,255) end
        g.draw(bg,0,0,0,d.width*scale/bg:getWidth(),d.height*scale/bg:getHeight())
        surface(d,winter,scale,cx,cy,canvas)
        g.origin() g.scale(scale,scale) g.translate(cx,cy)
        details(d,winter)
        if winter then
            monolith(232,-392,1)
            monolith(1007,-390,-1)
            crystal(50,-344,1.55,-4)
            crystal(57,-342,1,5)
        elseif d.pass then
            cart(345,-242,-1)
            cart(667,-255,1)
            freight(611,-449,.85)
            freight(634,-449,1)
        else
            cart(347,-424,1)
            cart(764,-323,-1)
            freight(18,-397,1.24)
            freight(40,-395,1)
        end
        mark(d,winter)
    end)
    if previous then g.setCanvas(previous) else g.setCanvas() end
    g.pop()
    if not success then error(reason,0) end
    return canvas,1/scale
end

-- Use the same two frame names as the native ice cave. Only touch the
-- instantiated empty pad. Upgrading and selling remain in the tower system.
local function winterPads(s,store)
    if not s.winter then return end
    local textures=s.pads
    if not textures then
        textures={}
        for _,suffix in ipairs({"","_flag"}) do
            local name="terrains_holders_0007"..suffix
            local ss=s.db:s(name,true)
            if ss then textures["terrains_holders_0001"..suffix]={ss=ss,name=name} end
        end
        s.pads=textures
    end
    for _,e in pairs(store.entities or {}) do
        if e.template_name=="tower_holder_terrain_1_1" and e.render and e.render.sprites then
            for _,sp in ipairs(e.render.sprites) do
                local frame=textures[sp.name]
                if frame then sp.name,sp.ss=frame.name,frame.ss end
            end
        end
    end
end

local function replace(s,store)
    for _,e in pairs(store.entities or {}) do
        if e.template_name=="decal_background" then
            local sp=e.render and e.render.sprites and e.render.sprites[1]
            if sp then
                sp.name,sp.animated,sp.ss=key,false,s.db:s(key)
                s.done=true
                return
            end
        end
    end
end

function M.start(R,game)
    if session then
        session.db:remove_image(key)
        session=nil
    end
    local store=game.store
    if not R.frontier or not store or not R.pack.roads or store.level_mode~=GAME_MODE_CAMPAIGN then return end
    local d=R.pack.roads.data(store.level_idx)
    if not d then return end
    local db=require("klove.image_db")
    local image,scale=bake(d,store.level_idx)
    db:add_image(key,image,key,scale)
    session={db=db,store=store,winter=store.level_idx==6,cooldown=0}
    winterPads(session,store)
    replace(session,store)
end
function M.tick(R,game,dt)
    if not session or session.store~=game.store then return end
    if not session.done then replace(session,game.store) end
    if session.winter then
        session.cooldown=session.cooldown-dt
        if session.cooldown<=0 then
            winterPads(session,game.store)
            session.cooldown=.5
        end
    end
end
return M
