local R={pack={},failed={},version="0.9.9"}
-- Existing standalone shortcuts have separate identities. The main campaign
-- never mounts their road layouts, artwork, or alternate mission schedules.
local scene=love.filesystem.isFile("Expeditions.txt") and love.filesystem.read("Expeditions.txt") or ""
R.mission=scene=="siege"
R.pass=scene=="frontierpass"
R.frontier=scene=="frontier" or R.pass
function R.log(s) print("[Expedition] "..tostring(s)) end
local function call(name,fn,...)
    if R.failed[name] or not fn then return end
    local ok,res=pcall(fn,...)
    if ok then return res end
    R.failed[name]=tostring(res)
    R.log(name.." ERROR "..tostring(res))
end
-- @MODULES@
local function setup(game)
    R.game=game
    call("recovery.strings",R.pack.recovery.strings)
    call("cadence.install",R.pack.cadence.install)
    call("loadout.install",R.pack.loadout.install,R)
    call("levels.install",R.pack.levels.install,R)
    if R.frontier then call("roads.install",R.pack.roads.install,R) end
end
local function start(game)
    local gui,st=game.game_gui,game.store
    R.time,R.battle=st.tick_ts or 0,st
    for k in pairs(R.failed) do
        if not k:match("%.install$") then R.failed[k]=nil end
    end
    call("levels.start",R.pack.levels.start,R,game)
    if R.frontier then call("land.start",R.pack.land.start,R,game) end
    R.pack.trace.start(R,st)
    call("service.start",R.pack.service.start,R,st,true)
    R.pack.recovery.start(R)
    call("cadence.start",R.pack.cadence.install)
    R.pack.tactics.start(R)
    call("loadout.start",R.pack.loadout.start,R,game)
    call("crests.prepare",R.pack.crests.prepare,love.graphics)
    call("wheel.start",R.pack.wheel.start,R,game)
    call("fourth.start",R.pack.fourth.start,R,st)
    call("line.start",R.pack.line.start,R)
    R.shopCheck,R.nextSquad=0,0
    call("lane.bind",R.pack.lane.bind,gui,st)
    call("meter.clock",R.pack.meter.clock,R,game)
    call("meter.bind",R.pack.meter.bind,R,gui)
    if gui._expedition then return end
    gui._expedition=true
    local update=gui.update
    function gui:update(...)
        update(self,...)
        local s=game.store
        if not s or R.battle~=s or not s.tick_ts then return end
        local dt=s.tick_ts-R.time
        R.time=s.tick_ts
        if s.game_over==true then
            call("trace.tick",R.pack.trace.tick,R,s,true)
            return
        end
        call("discount.tick",R.pack.discount.tick,R,s)
        if s.paused or dt<=0 then return end
        call("line.tick",R.pack.line.tick,R,s)
        call("fourth.tick",R.pack.fourth.tick,R,s,dt)
        call("service.tick",R.pack.service.tick,R,s)
        call("lane.squads",R.pack.lane.squads,R,s)
        if R.frontier then call("land.tick",R.pack.land.tick,R,game,dt) end
        call("recovery.tick",R.pack.recovery.tick,R,s,dt)
        call("tactics.tick",R.pack.tactics.tick,R,game)
        call("trace.tick",R.pack.trace.tick,R,s)
    end
end
mod.expedition=R
