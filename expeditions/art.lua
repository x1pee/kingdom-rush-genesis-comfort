local A={}
local g=love.graphics
local ink={36,24,29}
local ivory={255,237,184}
local brass={232,158,62}
local steel={135,161,171}
local pale={231,244,237}
local dark={53,48,60}
local coal={25,25,34}
local deep={96,55,43}
local P={
    forge={{182,86,42},{255,177,49},{255,239,130}},
    fern={{47,112,89},{126,195,66},{231,254,144}},
    gale={{61,112,156},{100,221,238},{236,255,255}},
    rock={{164,44,45},{250,138,58},ivory},
    jay={{85,65,136},{187,129,224},{254,205,254}},
    foundry={{118,56,40},{255,102,24},ivory},
    winter={{48,71,128},{60,204,238},pale}
}
A.palette=P
local function poly(c,...)
    g.setColor(c) g.polygon("fill",...)
end
local function plate(c,...)
    poly(c,...)
    g.setColor(ink) g.setLineWidth(1.25) g.polygon("line",...)
end
local function dot(c,x,y,r)
    g.setColor(c) g.circle("fill",x,y,r,16)
end
local function bar(c,w,...)
    g.setColor(c) g.setLineWidth(w) g.line(...)
end
local function diamond(c,x,y,r)
    plate(c,x,y-r*1.35,x+r,y,x,y+r*1.35,x-r,y)
end
function A.actor(key,x,y,size,face,t,walk,strike)
    local p=P[key]
    local coat,trim,light=p[1],p[2],p[3]
    local mech=key=="forge" or key=="foundry"
    local tank=key=="rock"
    local antler=key=="gale" or key=="winter"
    local mask=key=="jay"
    local boss=key=="foundry" or key=="winter"
    local step=walk and math.sin(t*16) or 0
    local hit=math.sin(math.pi*(strike or 0))
    local bob=(walk and -math.abs(step)*1.6 or math.sin(t*3)*.52)-hit*1.3
    g.push("all") g.translate(x,y) g.scale(face*size,size)
    g.setLineJoin("bevel")
    for i=-1,1,2 do
        local k=i*step
        g.push() g.translate(4*i+k*2.7,-math.max(0,k)*3)
        plate(deep,-2.8,-7,2.4,-7,3.8,-3.6,4.2,-.6,-2.8,-.4)
        poly(mech and brass or steel,-2,-3,2,-3,3,-2,-2,-2)
        g.pop()
    end
    g.translate(hit*1.5,bob)
    if mech then
        for i=0,1 do
            local d=i*4
            plate(dark,-12+d,-14,-14+d,-27-i*4,-10+d,-28-i*4,-7+d,-14)
            bar(brass,1,-13+d,-25-i*4,-10+d,-26-i*4)
        end
    else
        local k=walk and 4 or 0
        plate(coat,-6,-18,-2,-9,-8,-3,-14-k,-5+step*2,-10,-14)
        poly(trim,-8,-6,-13-k,-6+step*2,-10,-9,-8,-13)
    end
    plate(coat,-8,-17,6,-18,8,-11,6,-5,-6,-5,-9,-10)
    poly(trim,-6,-15,2,-15,-4,-7,-7,-8)
    bar(ink,3,-6,-7.5,6,-7.5)
    bar(brass,1.3,-4,-7.5,4,-7.5)
    if mech or boss then
        plate(steel,-12,-17,-8,-20,-4,-16,-6,-10,-12,-11)
        dot(ink,1,-11,4.5) dot(trim,1,-11,3.3) dot(light,1,-11,1.7+.5*math.sin(5*t))
    else diamond(brass,1,-13,2.2) end
    g.push() g.translate(hit,-20) g.rotate(.05*step)
    if antler then
        for i=-1,1,2 do
            g.push() g.scale(i,1)
            plate(ivory,4,-4,9,-11,9,-17,12,-13,12,-10,17,-14,15,-9,7,-1)
            poly(trim,5,-4,11,-10,9,-5)
            g.pop()
        end
    elseif tank or mask or key=="fern" then
        plate(trim,0,-6,-3,-11,-10,-13,-15,-11,-9,-9,-8,-6)
        poly(light,-3,-10,-10,-12,-12,-11,-6,-10)
    end
    if mech or tank then
        plate(tank and steel or coat,-8,-5,-4,-9,5,-9,9,-4,9,3,6,6,-5,6,-8,3)
        poly(tank and pale or brass,-7,-4,-3,-8,3,-8,-4,-4)
        bar(ink,2.7,-8,-2,9,-2) bar(brass,1.2,-7,-2.5,8,-2.5)
        if tank then
            plate(deep,-5,3,6,2,6,7,1,11,-5,8)
            poly(brass,-4,4,0,5,0,9,-3,7)
        end
        dot(ink,-6,.2,1.2) dot(brass,-6,.2,.6)
    else
        plate(coat,-9,-1,-6,-7,0,-10,6,-8,10,-3,8,4,4,6,-6,5)
        poly(trim,-8,-1,-5,-6,0,-9,5,-7,-2,-6)
    end
    poly(coal,-4,-1,8,-1,7,3,1,4,-4,2)
    poly(light,-3,-.4,1,.6,1,2,-2,1.5)
    poly(light,4,.6,7,-.4,6,1.5,4,2)
    if not mech then diamond(trim,2,-4,1.7) end
    if mask then plate(trim,-6,2,7,3,4,7,-4,6) end
    if boss then
        plate(brass,-8,-7,-9,-14,-4,-10,0,-17,4,-10,9,-14,8,-7)
        diamond(trim,0,-10,2.2)
    end
    g.pop()
    g.push() g.translate(8,-11) g.rotate(.11*step+hit*.88)
    if mech then
        plate(dark,-1,-5,9,-5,11,-3,11,3,8,5,-1,4)
        plate(brass,7,-6,11,-6,12,5,7,5)
        bar(trim,1.6,11,-2,11,2) bar(steel,1.3,1,-3,6,-3)
    elseif antler or key=="fern" then
        bar(ink,3.4,0,8,4,-14) bar(brass,1.4,0,8,4,-14)
        if antler then diamond(trim,4,-15,4) diamond(light,4,-15,1.6)
        else
            dot(ink,4,-14,5.2) dot(ivory,4,-14,4)
            bar(coat,2.2,1,-14,7,-14) bar(coat,2.2,4,-17,4,-11)
        end
    else
        plate(pale,0,0,1,-13,5,-18,5,-3,3,0)
        poly(steel,2,-2,4,-14,4,-3)
        bar(ink,3,-2,-1,6,-1) bar(brass,1.4,-2,-1,6,-1)
    end
    dot(ink,1,1,3.3) dot(deep,1,1,2.3)
    g.pop()
    if tank then
        plate(brass,-14,-15,-7,-17,0,-15,0,-6,-7,-1,-14,-6)
        poly(coat,-12,-13,-7,-15,-2,-13,-2,-7,-7,-3,-12,-7)
        diamond(ivory,-7,-10,2.5)
    elseif mask then
        plate(pale,-10,-11,-7,-10,-11,-4,-20,-2)
        dot(ink,-8,-11,2.6)
    end
    g.pop()
end
return A
