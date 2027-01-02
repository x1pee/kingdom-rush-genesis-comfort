-- Small original emblems drawn in the native upgrade button's local space.
local M={}
local tint={
    archers={173,51,17},ranger={32,111,63},crossbows={103,48,147},sniper={42,84,125},
    catapult={159,75,31},culverine={33,82,121},wizard={60,50,170},forger={151,43,32},
    alchemist={28,111,73},sunray_master={167,68,29},light_priestess={61,104,161},
    tree={49,115,31},knights={38,82,144},elven_barrack={29,115,86},wildcat={120,37,43},
    owl={68,58,139},miners={107,63,33}
}
local ink={32,17,28}
local ice={160,233,255}
local snow={255,253,216}
local gold={255,194,41}
local fire={255,83,21}
local leaf={130,229,57}
local mesh={}
function M.draw(g,kind,x,y,size,disabled)
    g.translate(x,y)
    g.scale(size/56,size/56)
    local f=disabled and .52 or 1
    local function color(c)
        g.setColor(c[1]*f,c[2]*f,c[3]*f,255)
    end
    local function dot(c,x1,y1,r)
        color(c) g.circle("fill",x1,y1,r,28)
    end
    local function stroke(c,width,...)
        color(ink) g.setLineWidth(width+2.6) g.line(...)
        color(c) g.setLineWidth(width) g.line(...)
    end
    local shapes=mesh[kind] or {}
    mesh[kind]=shapes
    local nextShape=0
    local function shape(c,...)
        color(c)
        nextShape=nextShape+1
        local parts=shapes[nextShape]
        if parts==nil and love and love.math and love.math.triangulate then
            local ok,list=pcall(love.math.triangulate,{...})
            parts=ok and list or false
            shapes[nextShape]=parts
        end
        if parts then
            for _,tri in ipairs(parts) do g.polygon("fill",unpack(tri)) end
        else
            g.polygon("fill",...)
        end
        color(ink) g.setLineWidth(1.45) g.polygon("line",...)
    end
    local function arrow(h)
        stroke(gold,3,-11+h,11+h,9+h,-9+h)
        shape(snow,4+h,-12+h,15+h,-15+h,12+h,-4+h)
        shape(ice,-14+h,7+h,-8+h,6+h,-6+h,9+h,-7+h,14+h,-15+h,15+h)
    end
    local function shield()
        shape(ice,-14,-9,0,-15,14,-9,11,6,0,16,-11,6)
        shape({54,118,184},-10,-7,0,-11,10,-7,8,4,0,11,-8,4)
        stroke(snow,2,-7,-5,-2,-7)
    end
    dot(ink,0,0,25)
    dot({97,93,123},0,0,23.6)
    dot({218,217,244},0,-1.7,22.4)
    dot(ink,0,0,21.3)
    local c=tint[kind] or ice
    dot({c[1]*.6,c[2]*.55,c[3]*.71},0,0,20)
    dot(c,0,-1.6,18.25)
    color({255,247,234}) g.setLineWidth(1.7)
    g.line(-16,-16,-10,-20,-6,-21)
    g.line(9,20,13,18)
    color({255,235,191}) g.setLineWidth(1)
    g.line(-15,-9,-11,-13,-7,-15)
    if kind=="archers" then
        shape(fire,-16,3,-14,-11,-7,-5,-4,-17,4,-7,9,2,5,12,-7,13)
        dot(gold,-6,3,7) dot(snow,-6,4,3.8) arrow(1)
    elseif kind=="ranger" then
        dot(ink,0,0,14) dot(gold,0,0,12) dot(ink,0,0,9) dot(fire,0,0,6)
        for _,d in ipairs({-1,1}) do
            stroke(snow,2.4,0,d*16,0,d*8) stroke(snow,2.4,d*16,0,d*8,0)
        end
        dot(snow,0,0,2.5)
    elseif kind=="crossbows" then
        shape(snow,-13,-6,-6,-13,6,-13,14,-5,12,4,6,7,5,13,-5,13,-6,7,-13,4)
        dot(ink,-6,-1,4) dot(ink,6,-1,4)
        stroke(ice,1,1,-14,-2,-7,2,-5,-1,5)
    elseif kind=="sniper" then
        shield() dot(ink,0,1,6) stroke(gold,6,-12,9,9,-4) dot(snow,10,-5,3)
    elseif kind=="catapult" then
        for _,p in ipairs({{-10,2},{6,9},{7,-7}}) do
            local a,b=p[1],p[2]
            stroke(gold,2,a+5,b-8,a,b)
            shape({219,174,113},a-6,b-1,a-2,b-6,a+5,b-4,a+6,b+2,a+1,b+6,a-5,b+4)
            dot(snow,a-1,b-2,2)
        end
    elseif kind=="culverine" then
        stroke(gold,3,-15,-7,-5,12,9,-8) dot(ink,9,-8,8) dot(ice,7,-10,3.3)
    elseif kind=="wizard" then
        shape(ice,1,-17,-12,3,1,2,-5,18,14,-5,3,-4,9,-17)
        stroke(snow,2,1,-7,-3,0,6,-1,2,5)
    elseif kind=="forger" then
        shield() stroke(gold,4,-6,13,6,-7)
        shape(snow,-5,-11,0,-17,16,-8,12,0)
    elseif kind=="alchemist" then
        shape(ice,-5,-13,5,-13,5,-5,14,9,10,14,-10,14,-14,9,-5,-5)
        shape(leaf,-6,1,6,1,11,10,-10,10)
        stroke(gold,3,-6,-13,6,-13) dot(snow,3,5,2) dot(gold,11,-8,3)
    elseif kind=="sunray_master" then
        for i=0,7 do
            local a=i*math.pi*.25
            stroke(gold,2,math.cos(a)*12,math.sin(a)*12,math.cos(a)*16,math.sin(a)*16)
        end
        dot(gold,0,0,12) dot(ink,2,-1,10) dot(snow,-8,7,3)
    elseif kind=="light_priestess" then
        for _,d in ipairs({1,-1}) do shape(snow,d*3,2,d*17,-7,d*13,3,d*4,7) end
        shape(gold,0,-17,4,-10,2,13,-2,13,-4,-10)
        stroke(gold,3,-8,7,8,7)
    elseif kind=="tree" then
        shape(leaf,-15,10,-13,-3,0,-10,14,-12,8,2,-5,11)
        stroke(snow,1,-14,10,8,-6)
        shape(gold,5,-5,13,7,10,14,1,14,-2,7)
        dot(snow,5,7,2.5)
    elseif kind=="knights" then
        shield() stroke(gold,3,-11,12,6,-5)
        shape(snow,-6,3,9,-13,15,-14,14,-8,0,8)
        stroke(gold,3,-10,0,2,12)
    elseif kind=="elven_barrack" then
        g.scale(.86,.86) arrow(-5) arrow(5)
    elseif kind=="wildcat" then
        for _,d in ipairs({-8,0,8}) do shape(snow,d-9,-11,d+1,-6,d+7,12,d+1,7) end
    elseif kind=="owl" then
        dot(gold,-2,0,14) dot(tint.owl,4,-5,12)
        stroke(snow,1.8,8,-9,8,1) stroke(snow,1.8,3,-4,13,-4)
    elseif kind=="miners" then
        stroke(gold,4,-11,13,7,-10)
        shape(ice,-8,-14,4,-12,13,-5,15,4,6,-3,-1,-9)
        shape(gold,1,8,6,3,14,6,14,12,7,15)
        dot(snow,8,8,2)
    end
end
return M
