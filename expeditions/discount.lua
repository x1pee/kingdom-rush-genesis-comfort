-- Prices are read by both the native tower menu and purchase handler.
-- Store separate arrays per power. A purchase never rewrites another tower's spend.
local M={}
local originals=setmetatable({},{__mode="k"})
function M.tick(R,st)
    if st.tick_ts<(R.shopCheck or 0) then return end
    R.shopCheck=st.tick_ts+.1
    local owned,offers={},{}
    for _,e in pairs(st.entities or {}) do
        if R.pack and R.pack.cadence and e.powers and (e.tower or e.soldier) then
            R.pack.cadence.apply(e)
        end
        local t=e.tower
        if type(t)=="table" and e.powers and not e.pending_removal and not t.sell and not t.destroy
            and (tonumber(t.level) or 0)>=4 then
            local kind=t.type or e.template_name
            if kind then
                if R.pack and R.pack.wheel then R.pack.wheel.attach(R,e) end
                local group=owned[kind] or {}
                owned[kind]=group
                for name,p in pairs(e.powers) do
                    if type(p)=="table" and type(p.price)=="table" and #p.price>0 and type(p.level)=="number" then
                        local counts=group[name] or {}
                        group[name]=counts
                        for i=1,p.level do counts[i]=(counts[i] or 0)+1 end
                        offers[#offers+1]={power=p,counts=counts}
                    end
                end
            end
        end
    end
    for _,offer in ipairs(offers) do
        local p=offer.power
        local saved=originals[p]
        if not saved or p.price~=saved.view then
            saved={base=p.price,view={}}
            for i,c in pairs(p.price) do saved.view[i]=c end
            p.price=saved.view
            originals[p]=saved
        end
        for i=p.level+1,#saved.base do
            local cost=saved.base[i]
            if type(cost)=="number" and cost>0 then
                p.price[i]=math.ceil(cost/2^math.min(2,offer.counts[i] or 0))
            end
        end
    end
end
return M
