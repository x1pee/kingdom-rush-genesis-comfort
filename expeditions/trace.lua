-- Two local, bounded journals. A filesystem error must never interrupt combat.
local M={}
local name,previous="Genesis-AI.log","Genesis-AI.previous.log"
local header="# Genesis-AI v1\n"
local limit=768*1024
local function flush(t)
    local fs=love.filesystem
    if #t.lines==0 then return end
    local bytes=table.concat(t.lines)
    if t.size+#bytes>limit then
        local old=assert(fs.read(name))
        if fs.isFile(previous) then assert(fs.read(previous,#header)==header) end
        assert(fs.write(previous,old))
        assert(fs.write(name,header..t.start))
        t.size=#header+#t.start
    end
    assert(fs.append(name,bytes))
    t.size=t.size+#bytes
    t.lines={}
end
local function safe(R,fn,...)
    local ok,err=pcall(fn,...)
    if not ok then
        R.trace=nil
        R.log("Genesis-AI journal unavailable "..tostring(err))
    end
end
function M.flush(R)
    if R.trace then safe(R,flush,R.trace) end
end
local function open(R,store)
    local fs=love.filesystem
    if not fs.append or not fs.write or not fs.read then return end
    local size
    if fs.isFile(name) then
        assert(fs.read(name,#header)==header)
        size=fs.getSize and fs.getSize(name) or #fs.read(name)
    else
        assert(fs.write(name,header))
        size=#header
    end
    local start=string.format("battle %s v%s level=%s mode=%s difficulty=%s\n",
        os.date("%Y-%m-%dT%H:%M:%S"),R.version,tostring(store.level_idx),tostring(store.level_mode),tostring(store.level_difficulty))
    R.trace={size=size,start=start,lines={start},next=2,lives=store.lives}
    flush(R.trace)
end
function M.start(R,store)
    M.flush(R)
    R.trace=nil
    safe(R,open,R,store)
end
function M.event(R,e,what,f,info)
    local t=R.trace
    if not t or #t.lines>=160 then return end
    local unit=e and (e.template_name or "unit").."#"..tostring(e.id) or "-"
    local target=f and (f.template_name or "unit").."#"..tostring(f.id) or "-"
    local h=e and e.health
    local pos=e and e.pos
    local x=pos and math.floor(pos.x) or 0
    local y=pos and math.floor(pos.y) or 0
    t.lines[#t.lines+1]=string.format("%.2f %s %s hp=%s xy=%d,%d target=%s %s\n",
        R.battle.tick_ts or 0,unit,what,h and tostring(h.hp) or "-",x,y,target,info or "")
end
function M.tick(R,st,finish)
    local t=R.trace
    if not t or t.done then return end
    if st.lives~=t.lives then
        M.event(R,nil,"lives",nil,tostring(t.lives).."->"..tostring(st.lives))
        t.lives=st.lives
    end
    if finish then
        t.done=true
        M.event(R,nil,"end",nil,"lives="..tostring(t.lives))
    end
    if finish or st.tick_ts>=t.next or #t.lines>=64 then
        t.next=st.tick_ts+2
        M.flush(R)
    end
end
return M
