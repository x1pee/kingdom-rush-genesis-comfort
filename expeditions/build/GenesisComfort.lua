-- Genesis Comfort 1.1.3 | Windows / Kingdom Rush Genesis 3.00.018
local mod = {}
local script_name = "GenesisComfort"

local function preserve_mod_setting()
    local features = require("features")
    local storage = require(features.storage_io or "storage_io_generic")
    local write = storage.write_file
    if type(write) ~= "function" then return end

    function storage:write_file(filename, data, ...)
        if filename == "settings.lua" and type(data) == "table" then
            data.custom_script = script_name
            data.fullscreen, data.borderless = false, true
            data.vsync, data.fps = true, 200
        end
        return write(self, filename, data, ...)
    end
end

local bindings = setmetatable({}, { __mode = "k" })

-- Change one field only for this synchronous game callback, even on error.
local function call_with_field(object, field, value, callback, ...)
    local previous = object[field]
    object[field] = value
    local ok, result = pcall(callback, ...)
    object[field] = previous
    if not ok then error(result, 0) end
    return result
end

local function as_mouse(callback, ...)
    -- Both native selectors pan only for keyboard/gamepad input. Keep the
    -- real input device and the pointer visibility unchanged after selection.
    local ism = require("klove.input_state_machine")
    return call_with_field(ism, "last_input", I_MOUSE, callback, ...)
end

local function takes_click(view)
    return view.on_click or not view.propagate_on_click
end

local function battle_point(game, x, y)
    local gui = game.game_gui
    local window, field = gui.window, gui.touch_view
    if not window or not field then return end

    -- Follow KWindow's hit test and TouchView's own coordinate conversion.
    -- A right click over a button must never activate it or order through it.
    x, y = x - window.origin.x, y - window.origin.y
    local wx, wy = window:screen_to_view(x, y)
    if window:hit_topmost(wx, wy, takes_click) ~= field then return end
    local ux, uy = field:screen_to_view(x, y)
    local sx, sy = gui:u2s({ x = ux, y = uy })
    return { x = sx, y = sy, from_mouse = true, button = "click1" }
end

local function can_select_units(gui)
    local focused = gui.window and gui.window.focused
    if focused and focused.capture_all_keys then return false end
    -- The game's mode table excludes pause, tutorials, cinematics and dialogs.
    local rows = gui.ism_data[gui.mode]
    if type(rows) ~= "table" then return false end
    for _, row in ipairs(rows) do
        if row[4] == gui.c_select_hero_idx then return true end
    end
    return false
end

local function can_move(unit)
    return unit and unit.nav_rally and unit.nav_grid and not (unit.health and unit.health.dead)
end

local function ground_order(game, ctx, check)
    local gui = game.game_gui
    local unit = gui.selected_entity
    -- The query supplies pathfinding results to c_set_rally and displays
    -- invalid-target feedback itself. Keep the selection on either outcome.
    if check(ctx) then
        game.comfort_orders[unit], game.comfort_routes[unit] = nil, nil
        local deselect = gui.c_deselect
        local function keep_selection(...)
            if gui.selected_entity ~= unit or select("#", ...) > 0 then
                return deselect(...)
            end
        end
        call_with_field(gui, "c_deselect", keep_selection, gui.c_set_rally, ctx)
        mod.expedition.pack.tactics.manual(unit, false, game.store.tick_ts)
        return true, true
    end
    return true, false
end

-- The game orders normal and guest portraits together. A guest may have
-- portrait ID 101 while its number in the current team is just 3.
local function hero_portrait(gui, index)
    local order = gui.ism_heroes_order
    local id = order and order[index] or index
    return gui.window:ci("hero_portrait_" .. id)
end

local function hero_key_reserved(gui, index)
    if index <= 2 or (gui.ism_heroes_order and gui.ism_heroes_order[index]) then return true end
    local portrait = hero_portrait(gui, index)
    return portrait and portrait.hero_entity ~= nil
end

local power_keys = "1234567890-="
local function extra_power(gui, key, repeated)
    if #key ~= 1 or not love.keyboard.isDown("lalt", "ralt") then return false end
    local index = power_keys:find(key, 1, true)
    if not index or index <= 3 then return false end
    local button = gui.window:ci("power_button_" .. index)
    if not button or button.hidden or not button.on_click then return false end
    if not repeated then as_mouse(button.on_click, button, 1) end
    return true
end

local function summon_groups(game)
    local store = game.store
    local squad_keys = game.comfort_squad_keys
    local current, groups, used = {}, {}, {}
    local selected = game.game_gui.selected_entity
    for id, e in pairs(store.entities) do
        if e.reinforcement and can_move(e) and e.ui and e.ui.can_select and e.ui.can_click then
            local squad = e.reinforcement.squad_id or ("unit:" .. id)
            local group = current[squad]
            if not group then
                group = { id = squad, unit = e, count = 0, selected = false }
                groups[#groups + 1], current[squad] = group, group
            end
            group.count = group.count + 1
            group.selected = group.selected or selected == e
            if e.id < group.unit.id then group.unit = e end
        end
    end
    if #groups > 0 then
        for i = 3, 9 do
            if hero_key_reserved(game.game_gui, i) then used[tostring(i)] = true end
        end
    end
    for id, key in pairs(squad_keys) do
        if current[id] and not used[key] then
            current[id].key, used[key] = key, true
        else
            squad_keys[id] = nil
        end
    end
    -- Recycle only vacant keys. Surviving squads keep their number.
    table.sort(groups, function(a, b) return a.unit.id < b.unit.id end)
    local result = {}
    for _, group in ipairs(groups) do
        if not group.key then
            for i = 3, 9 do
                local key = tostring(i)
                if not used[key] then
                    group.key, squad_keys[group.id], used[key] = key, key, true
                    break
                end
            end
        end
        if group.key then result[#result + 1] = group end
    end
    table.sort(result, function(a, b) return a.key < b.key end)
    return result
end

local function select_summons(game, key)
    for _, group in ipairs(summon_groups(game)) do
        if group.key == key then
            if group.selected then
                game.game_gui.c_deselect()
            else
                as_mouse(game.game_gui.c_select_re, {}, group.unit)
            end
            return true
        end
    end
end

local bit = require("bit")
local U = require("utils")
local V = require("klua.vector")

local function enemy_alive(e)
    return e and e.enemy and e.pos and e.health and not e.health.dead and not e.pending_removal
end

local function basic_shot(hero)
    if hero.ranged then
        for _, shot in ipairs(hero.ranged.attacks) do
            if shot.basic_attack and not shot.disabled and shot.max_range then return shot end
        end
    end
end

local function range_of(hero)
    local shot = basic_shot(hero)
    return shot and shot.max_range or hero.melee and hero.melee.range
end

-- Preserve the engine's terrain, flight, immunity, targeting and prediction
-- checks. Only the hero with a focus order prefers the chosen enemy.
local function bind_targeting(game)
    local function prefer_target(name)
        local find = U[name]
        U[name] = function(entities, origin, rmin, rmax, ...)
            if game.store and entities == game.store.entities then
                for unit, order in pairs(game.comfort_orders) do
                    local target = order.target
                    if target and enemy_alive(target) and (rawequal(origin, unit.pos)
                        or rawequal(origin, unit.nav_rally.center)) and
                        (rmax == range_of(unit) or (unit.melee and rmax == unit.melee.range)) then
                        local match, list, prediction = find(order.only, origin, rmin, rmax, ...)
                        if match then return match, list, prediction end
                    end
                end
            end
            return find(entities, origin, rmin, rmax, ...)
        end
    end
    game.comfort_orders = {}
    prefer_target("find_foremost_enemy")
    prefer_target("find_nearest_enemy")
end

local function contact(game, unit, order)
    local candidates = order.only or game.store.entities
    local shot = basic_shot(unit)
    if shot then
        local enemy = U.find_foremost_enemy(candidates, unit.pos, shot.min_range or 0, shot.max_range,
            shot.node_prediction, shot.vis_flags, shot.vis_bans, shot.filter_fn, F_FLYING)
        if enemy then return enemy end
    end
    if unit.melee then
        return U.find_nearest_enemy(candidates, unit.pos, 0, unit.melee.range, F_BLOCK,
            bit.bor(F_CLIFF, F_FLYING))
    end
end

local function hold_position(unit)
    local pos = unit.pos
    local rally = unit.nav_rally
    rally.pos = V.v(pos.x, pos.y)
    rally.center = V.v(pos.x, pos.y)
    rally.move_order = 0
    unit.nav_grid.waypoints = {}
    rally.new = true
end

-- A route belongs to the unit, not the current selection. Save only world
-- points and ask the game's pathfinder again when each leg actually starts.
local function add_waypoint(game, unit, ctx)
    local gui = game.game_gui
    local route = game.comfort_routes[unit]
    local rally = unit.nav_rally
    if not route and (game.comfort_orders[unit] or not unit.motion or
        (unit.motion.arrived and not rally.new)) then
        return ground_order(game, ctx, gui.q_can_set_hero_rally)
    end
    if route and #route >= 12 then return true end
    if not gui.q_can_set_hero_rally(ctx) then return true end
    local x, y = gui:s2g(ctx)
    local point = V.v(x, y)
    local last = route and route[#route] or rally.pos
    local dx, dy = last.x - x, last.y - y
    if dx*dx + dy*dy < 4 then return true end
    local path = mod.expedition.pack.lane.route(unit,last,point,true)
    if not path or #path == 0 then return true end
    if not route then
        route = { goal = V.v(rally.pos.x, rally.pos.y) }
        game.comfort_routes[unit] = route
    end
    route[#route + 1] = point
    mod.expedition.pack.tactics.manual(unit, false, game.store.tick_ts)
    return true
end

local function advance_routes(game, store)
    for unit, route in pairs(game.comfort_routes) do
        local rally = unit.nav_rally
        if store.entities[unit.id] ~= unit or not can_move(unit) or not unit.motion
            or unit.pending_removal or not rally.pos or rally.pos.x ~= route.goal.x
            or rally.pos.y ~= route.goal.y then
            game.comfort_routes[unit] = nil
        elseif not rally.new and unit.motion.arrived and #(unit.nav_grid.waypoints or {}) == 0 then
            local dx, dy = route.goal.x - unit.pos.x, route.goal.y - unit.pos.y
            if dx*dx + dy*dy < 36 and #route == 0 then
                game.comfort_routes[unit] = nil
            elseif dx*dx + dy*dy < 36 then
                local point = table.remove(route, 1)
                local path = mod.expedition.pack.lane.route(unit,unit.pos,point,true)
                if path and #path > 0 then
                    unit.nav_grid.waypoints = path
                    rally.center, rally.pos = V.v(point.x, point.y), V.v(point.x, point.y)
                    rally.move_order, rally.new = 0, true
                    route.goal = point
                end
                if not path or #path == 0 then game.comfort_routes[unit] = nil end
            end
        end
    end
end

-- Cancel the order without changing the existing manual window.
local function stop_unit(game, unit)
    game.comfort_orders[unit], game.comfort_routes[unit] = nil, nil
    if not unit.hero or unit.nav_rally.new or (unit.motion and unit.motion.arrived == false) then
        hold_position(unit)
    end
    if unit.hero then mod.expedition.pack.tactics.manual(unit, true) end
end

local function stop_selected(game)
    local gui = game.game_gui
    local unit = gui.selected_entity
    if not can_move(unit) then return end
    if unit.hero and gui.mode == GUI_MODE_RALLY_HERO then
        stop_unit(game, unit)
    elseif unit.reinforcement and gui.mode == GUI_MODE_RALLY_RE then
        local group = unit.reinforcement.squad_id
        for _, other in pairs(game.store.entities) do
            if (other == unit or (group and other.reinforcement and other.reinforcement.squad_id == group))
                and can_move(other) then stop_unit(game, other) end
        end
    else
        return
    end
    return true
end

local function attack_order(game, ctx)
    local gui = game.game_gui
    local unit = gui.selected_entity
    local x, y = gui:s2g(ctx)
    local enemy = gui:entity_at_pos(x, y, 0, enemy_alive)
    if not enemy then return ground_order(game, ctx, gui.q_can_set_hero_rally) end
    local order = { next_check = 0, target = enemy, only = { [enemy.id] = enemy } }
    if contact(game, unit, order) then
        if not unit.motion or not unit.motion.arrived or unit.nav_rally.new then hold_position(unit) end
        order.holding = true
    else
        ctx.x, ctx.y = gui:g2s(enemy.pos)
        local _, accepted = ground_order(game, ctx, gui.q_can_set_hero_rally)
        if not accepted then return true end
    end
    game.comfort_routes[unit] = nil
    order.expires = mod.expedition.pack.tactics.manual(unit, false, game.store.tick_ts)
    game.comfort_orders[unit] = order
    return true
end

local function update_orders(game)
    local store = game.store
    if not store or store.paused then return end
    advance_routes(game, store)
    for unit, order in pairs(game.comfort_orders) do
        local target = order.target
        if not can_move(unit) or store.entities[unit.id] ~= unit or
            (target and (not enemy_alive(target) or store.entities[target.id] ~= target)) then
            game.comfort_orders[unit] = nil
        elseif order.expires and store.tick_ts >= order.expires then
            game.comfort_orders[unit] = nil
        elseif store.tick_ts >= order.next_check then
            order.next_check = store.tick_ts + 0.06
            if not order.holding and contact(game, unit, order) then
                hold_position(unit)
                order.holding = true
            end
            if order.stationary then
                if not contact(game, unit, order) then game.comfort_orders[unit] = nil end
            elseif not order.retry or store.tick_ts > order.retry then
                local radius = range_of(unit)
                if radius and not U.is_inside_ellipse(target.pos, unit.pos, radius + 4)
                    and (order.holding or not U.is_inside_ellipse(target.pos, unit.nav_rally.center, 36)) then
                    local grid = require("grid_db")
                    local waypoints = mod.expedition.pack.lane.route(unit,unit.pos,target.pos,true)
                    if waypoints and #waypoints > 0 then
                        unit.nav_grid.waypoints = waypoints
                        unit.nav_rally.center = V.v(target.pos.x, target.pos.y)
                        unit.nav_rally.pos = V.v(target.pos.x, target.pos.y)
                        unit.nav_rally.new = true
                        order.holding = false
                    end
                    order.retry = store.tick_ts + 0.55
                end
            end
        end
    end
end

-- Cache a unit annulus per minimum/maximum ratio, independent of zoom.
local rings = {}
local function range_ring(ratio)
    if rings[ratio] then return rings[ratio] end
    local points = {}
    for i = 0, 100 do
        local angle = math.pi * 2 * i / 100
        local c, s = math.cos(angle), math.sin(angle)
        points[#points+1] = {c, s, 0, 0, 255, 255, 255, 255}
        points[#points+1] = {c*ratio, s*ratio, 0, 0, 255, 255, 255, 255}
    end
    local mesh = love.graphics.newMesh(points, "strip", "static")
    rings[ratio] = mesh
    return mesh
end

local function draw_range(game)
    local gui = game.game_gui
    local unit = gui.selected_entity
    if gui.mode ~= GUI_MODE_RALLY_HERO or gui.gui_hud_hidden or game.store.paused
        or not can_move(unit) or not unit.hero then return end
    local radius = range_of(unit)
    if not radius or radius <= 0 then return end
    local x, y = gui:g2s(unit.pos)
    local shot = basic_shot(unit)
    local inner = shot and shot.min_range or 0
    local edge = gui:g2s({x = unit.pos.x + radius, y = unit.pos.y})
    local rx = math.abs(edge - x)
    -- Gameplay queries use an ellipse, including the minimum firing distance.
    local ry = rx * 0.7
    local g = love.graphics
    g.push("all")
    g.origin()
    g.setShader()
    g.setColor(80, 234, 117, 23)
    if inner > 0 and inner < radius then
        local ix, iy = rx * inner / radius, ry * inner / radius
        g.draw(range_ring(inner/radius), x, y, 0, rx, ry)
        g.setColor(80, 46, 11, 150)
        g.setLineWidth(4)
        g.ellipse("line", x, y, ix, iy, 80)
        g.setColor(255, 217, 105, 235)
        g.setLineWidth(2)
        g.ellipse("line", x, y, ix, iy, 80)
    else
        g.ellipse("fill", x, y, rx, ry, 112)
    end
    g.setLineWidth(4)
    g.setColor(17, 74, 34, 112)
    g.ellipse("line", x, y, rx, ry, 112)
    g.setLineWidth(2)
    g.setColor(143, 255, 139, 218)
    g.ellipse("line", x, y, rx, ry, 112)
    local route = game.comfort_routes[unit]
    if route then
        local px, py = x, y
        for i = 0, #route do
            local tx, ty = gui:g2s(i == 0 and route.goal or route[i])
            local dx, dy = tx - px, ty - py
            local n = math.min(100, math.floor(math.sqrt(dx*dx + dy*dy) / 17))
            for j = 1, n - 1 do
                local cx, cy = px + dx*j/n, py + dy*j/n
                g.setColor(26, 44, 38, 168)
                g.circle("fill", cx, cy, 3.2, 8)
                g.setColor(203, 255, 155, 238)
                g.circle("fill", cx, cy, 1.8, 8)
            end
            px, py = tx, ty
        end
        -- Draw the current leg last, even if the route doubles back on itself.
        for i = #route, 0, -1 do
            local tx, ty = gui:g2s(i == 0 and route.goal or route[i])
            local size = i == 0 and 11 or 9
            g.setColor(38, 40, 30, 238)
            g.polygon("fill", tx,ty-size, tx+size-1,ty, tx,ty+size, tx-size+1,ty)
            size = size - 3
            if i == 0 then g.setColor(255, 189, 48) else g.setColor(161, 248, 127) end
            g.polygon("fill", tx,ty-size, tx+size-1,ty, tx,ty+size, tx-size+1,ty)
        end
    end
    local order = game.comfort_orders[unit]
    local target = order and order.target
    if enemy_alive(target) then
        local tx, ty = gui:g2s(target.pos)
        local r = math.max(12, game.game_scale * game.camera.zoom * 13)
        g.setLineWidth(4)
        g.setColor(66, 26, 17, 185)
        g.ellipse("line", tx, ty, r, r * 0.52, 48)
        g.setLineWidth(2)
        g.setColor(255, 105, 61, 255)
        g.ellipse("line", tx, ty, r, r * 0.52, 48)
    end
    g.pop()
end

local function bind_orders(game)
    game.comfort_orders, game.comfort_squad_keys, game.comfort_routes = {}, {}, {}
    local gui = game.game_gui
    if not gui.comfort_update then
        gui.comfort_update = gui.update
        function gui:update(...)
            self:comfort_update(...)
            update_orders(game)
            if self.comfort_refresh_slots then self.comfort_refresh_slots() end
        end
    end
    local window = gui.window
    if window.comfort_range then return end
    window.comfort_range = true
    local draw_child = window.draw_child
    function window:draw_child(child, ...)
        if child == gui.layer_gui then draw_range(game) end
        return draw_child(self, child, ...)
    end
end

local function order_selected(game, x, y)
    local gui = game.game_gui
    local unit = gui.selected_entity
    if not can_move(unit) then return false end
    local hero = gui.mode == GUI_MODE_RALLY_HERO and unit.hero
    local squad = gui.mode == GUI_MODE_RALLY_RE and unit.reinforcement
    if not hero and not squad then return false end
    local ctx = battle_point(game, x, y)
    if not ctx then return false end
    if squad then return ground_order(game, ctx, gui.q_can_set_re_rally) end
    if love.keyboard.isDown("lshift", "rshift") then return add_waypoint(game, unit, ctx) end
    return attack_order(game, ctx)
end

local function bind_battle(game)
    local gui = game.game_gui
    if not gui then return end
    local state = bindings[gui]
    if state then
        state.panel_press, state.summon_key = {}, nil
        state.swallow_release = false
        return
    end

    state = { swallow_release = false, panel_press = {} }
    bindings[gui] = state
    local keypress, press, release = gui.keypressed, gui.mousepressed, gui.mousereleased

    local function active()
        return game.store and not game.store.paused and not gui.gui_hud_hidden
    end

    function gui:keypressed(key, is_repeat, ...)
        if type(key) == "string" and active() and can_select_units(self)
            and extra_power(self, key, is_repeat) then return true end
        if keypress(self, key, is_repeat, ...) then return true end
        if type(key) ~= "string" or not active() or not can_select_units(self) then return end
        if key == "s" or key == "ы" or key == "Ы" or key == "и" or key == "И" then
            if is_repeat then return self.mode == GUI_MODE_RALLY_HERO or self.mode == GUI_MODE_RALLY_RE end
            return stop_selected(game)
        end
        if not key:match("^[0-9]$") then return end

        local idx = key == "0" and 10 or tonumber(key)
        if hero_key_reserved(self, idx) then
            if is_repeat then return true end
            local portrait = hero_portrait(self, idx)
            local entity = portrait and portrait.hero_entity
            if entity and self.selected_entity == entity then
                self.c_deselect()
                return true
            end
            if entity and not (self.ism_heroes_order and self.ism_heroes_order[idx])
                and not portrait.hidden and portrait.on_click then
                as_mouse(portrait.on_click, portrait, 1)
                return true
            end
            local ctx = { from_keys = true, key = key }
            if self.q_is_hero_selected_idx(ctx, idx) then
                self.c_deselect()
            elseif self.q_is_hero_active_idx(ctx, idx) then
                as_mouse(self.c_select_hero_idx, ctx, idx)
            end
            return true
        end
        if is_repeat then return state.summon_key == key end
        state.summon_key = nil
        if select_summons(game, key) then
            state.summon_key = key
            return true
        end
    end

    function gui:mousepressed(x, y, button, is_touch, ...)
        local r=mod.expedition
        if not is_touch and (button==1 or button==2) and active() and not r.failed.board
            and self.window and self.window._damage_table then
            local ok,handled=pcall(r.pack.meter.click,r,self,x,y,button,as_mouse)
            if ok and handled then state.panel_press[button]=true return end
            if not ok then r.pack.trace.event(r,nil,"meter-click-error",nil,tostring(handled)) end
        end
        if not is_touch and (button == 1 or button == 2) and self.comfort_panel_hit
            and self:comfort_panel_hit(x, y) then
            state.panel_press[button] = true
            return
        end
        if button == 2 and not is_touch and active() and order_selected(game, x, y) then
            state.swallow_release = true
            return
        end
        return press(self, x, y, button, is_touch, ...)
    end

    function gui:mousereleased(x, y, button, is_touch, ...)
        if not is_touch and state.panel_press[button] then
            state.panel_press[button] = nil
            return
        end
        if button == 2 and not is_touch and state.swallow_release then
            state.swallow_release = false
            return
        end
        local unit = self.selected_entity
        if button == 1 and not is_touch and active() and can_move(unit) and
            ((self.mode == GUI_MODE_RALLY_HERO and unit.hero) or
            (self.mode == GUI_MODE_RALLY_RE and unit.reinforcement)) then
            -- Let KWindow and TouchView reject HUD clicks, pans and drags first.
            -- Only intercept the ensuing map click for this exact selection.
            local ism = require("klove.input_state_machine")
            local click = ism.proc_click
            local function on_map(input, mode, btn, sx, sy)
                if (mode == GUI_MODE_RALLY_HERO or mode == GUI_MODE_RALLY_RE) and btn == 1
                    and gui.selected_entity == unit then
                    -- A map click ends selection even when another unit is underneath.
                    gui.c_deselect()
                    return true
                end
                return click(input, mode, btn, sx, sy)
            end
            return call_with_field(ism, "proc_click", on_map, release, self, x, y, button, is_touch, ...)
        end
        return release(self, x, y, button, is_touch, ...)
    end
end

-- Resolve the same localized references that the hero room reads.
local balance = require("data.balance.balance")
local entities = require("entity_db")
local function number_text(value, ru)
    local text = string.format("%.2f", value):gsub("0+$", ""):gsub("%.$", "")
    if ru then text = text:gsub("%.", ",") end
    return text
end

local function localized(key, ru)
    if not key then return end
    local text = _(key)
    if not text or text == key then return end
    local resolved = text:gsub("{b%.([^{}]+)}(%%?)", function(path, percent)
        local value = balance
        for part in path:gmatch("[^%.%[%]]+") do
            if type(value) ~= "table" then return end
            value = value[tonumber(part) or part]
        end
        if type(value) == "string" then return value .. percent end
        if type(value) ~= "number" then return end
        if percent == "%" then value = value * 100 end
        return number_text(value, ru) .. percent
    end)
    if not resolved:find("{", 1, true) then return resolved end
end

local function damage_text(source, ru)
    if not source or type(source.damage_min) ~= "number" then return end
    local lo, hi = source.damage_min, source.damage_max or source.damage_min
    local amount = number_text(lo, ru)
    if hi ~= lo then amount = amount .. "–" .. number_text(hi, ru) end
    local kind = source.damage_type
    if kind == DAMAGE_MAGICAL then return amount .. (ru and " магического урона" or " magic damage") end
    if kind == DAMAGE_PHYSICAL then return amount .. (ru and " физического урона" or " physical damage") end
    if kind == DAMAGE_TRUE then return amount .. (ru and " чистого урона" or " true damage") end
    return amount .. (ru and " урона" or " damage")
end

local function cooldown_text(cd, ru)
    if not cd or cd == "" then return end
    local value = type(cd) == "number" and number_text(cd, ru) or cd
    return (ru and "Перезарядка  " or "Cooldown  ") .. value .. (ru and " с" or " s")
end

local function remaining_text(left, ru)
    if not left or left <= 0 then return end
    local time = left < 1 and math.ceil(left * 10) / 10 or math.ceil(left)
    return (ru and "Осталось  " or "Ready in  ") .. number_text(time, ru) .. (ru and " с" or " s")
end

local function tooltip_renderer(gui)
    local g = love.graphics
    local ok, font = pcall(g.newFont, "_assets/kr6-desktop/fonts/DroidSansBold.ttf", 28)
    if not ok then font = g.getFont() end
    gui.comfort_font = font
    local last, rows, header
    local function draw(view, x, y, title, body, stat, status)
        if not title or not body or body == "" then return end
        local width, padding = 308, 13
        local sx, sy = view:view_to_screen(x, y)
        local scale = gui.gui_scale
        local top = sy / scale - 7
        local left = math.max(6, math.min(sx / scale - width / 2, gui.sw - width - 6))
        local line = 16
        local usable = width - 2 * padding
        local function wrapped(text, size)
            local _, lines = font:getWrap(text, usable * font:getHeight() / size)
            return lines
        end
        if last ~= body then
            last, rows = body, wrapped(body, 13)
        end
        if not header or header.text ~= title then
            header = { text = title, lines = wrapped(title, 15) }
        end
        local has_footer = stat or status
        local height = padding * 2 + #header.lines * 18 + 5 + #rows * line + (has_footer and 29 or 0)
        local ox, oy = math.floor(left * scale + 0.5), math.max(4, math.floor((top - height) * scale))
        g.push("all")
        g.origin()
        g.translate(ox, oy)
        g.scale(scale, scale)
        g.setShader()
        g.setFont(font)
        g.setColor(17, 15, 25)
        g.rectangle("fill", -2, -2, width + 4, height + 5, 7)
        g.setColor(114, 100, 113)
        g.rectangle("fill", 0, 0, width, height, 6)
        g.setColor(226, 190, 126)
        g.rectangle("fill", 0, 0, width, height-2, 6)
        g.setColor(36, 33, 48)
        g.rectangle("fill", 1.5, 1.5, width - 3, height - 4.5, 5)
        local function print_line(text, px, py, size, max_width)
            local factor = size / font:getHeight()
            if max_width then factor = math.min(factor, max_width / math.max(1, font:getWidth(text))) end
            g.print(text, px, py, 0, factor, factor)
        end
        local cy = padding - 1
        g.setColor(255, 215, 125)
        for _, row in ipairs(header.lines) do
            print_line(row, padding, cy, 15)
            cy = cy + 18
        end
        cy = cy + 5
        g.setColor(247, 241, 225)
        for _, row in ipairs(rows) do
            print_line(row, padding, cy, 13)
            cy = cy + line
        end
        if has_footer then
            g.setColor(86, 77, 95)
            g.rectangle("fill", padding, cy + 5, usable, 1)
            local right_width = status and math.min(126, font:getWidth(status) * 12 / font:getHeight()) or 0
            if stat then
                g.setColor(147, 222, 255)
                print_line(stat, padding, cy + 14, 12, usable - right_width - 6)
            end
            if status then
                g.setColor(255, 208, 126)
                print_line(status, width - padding - right_width, cy + 14, 12, right_width)
            end
        end
        g.pop()
    end
    return draw
end

local function bind_hud(game)
    local gui = game.game_gui
    local window = gui and gui.window
    if not window or window._genesis_hud then return end
    window._genesis_hud = true
    gui.comfort_tooltip = tooltip_renderer(gui)
    local ru = gui.locale_at_requirement == "ru"

    local g, clock = love.graphics, love.timer.getTime
    local font = require("klove.font_db"):f("hud", 40)
    local ism = require("klove.input_state_machine")
    local function visible()
        local mode = gui.mode
        return mode and game.game_gui == gui and game.store and not game.store.paused
            and not gui.gui_hud_hidden and mode ~= GUI_MODE_PAUSE and mode ~= GUI_MODE_FINISHED
            and mode ~= GUI_MODE_CINEMATIC_LOCK and mode ~= GUI_MODE_TUTORIAL_LOCK
            and mode ~= GUI_MODE_NOTIFICATION and mode ~= GUI_MODE_SHOP_INGAME
            and mode ~= GUI_MODE_DISABLED
    end

    -- KView has already applied parent transforms, scale and anchor here.
    -- Drawing inside each widget also keeps native hit tests and z-order.
    local function decorate(view, paint)
        if not view then return end
        local children = view._draw_children
        function view:_draw_children(...)
            children(self, ...)
            if not visible() then return end
            local _, _, _, alpha = g.getColor()
            if alpha <= 0 then return end
            g.push("all")
            g.setShader()
            g.setFont(font)
            paint(self, alpha)
            g.pop()
        end
    end

    local function text(s, cx, cy, height, max_width)
        local width = font:getWidth(s)
        local scale = math.min(height / font:getHeight(), max_width / width)
        g.print(s, cx - width * scale / 2, cy - font:getHeight() * scale / 2, 0, scale, scale)
    end

    local function keycap(key, x, y, selected, alpha)
        local width = math.min(76, math.max(25, 8 + #key * 11))
        g.setColor(26, 19, 28, alpha)
        g.rectangle("fill", x - width / 2, y - 12, width, 24, 5)
        if selected then
            g.setColor(255, 207, 72, alpha)
            g.rectangle("fill", x - width / 2 + 2, y - 10, width - 4, 20, 3)
            g.polygon("fill", x - 6, y + 9, x + 6, y + 9, x, y + 16)
            g.setColor(40, 24, 21, alpha)
        else
            g.setColor(255, 247, 217, alpha)
        end
        text(key, x, y, 20, width - 6)
    end

    -- Sample drawn frames, not simulation ticks or the configured FPS cap.
    local start, previous, fps, frames
    local function draw_fps(alpha)
        local now = clock()
        if not previous or now - previous > 0.5 then
            start, frames, fps = now, 0, nil
        else
            frames = frames + 1
            if now - start >= 0.5 then
                fps = math.floor(frames / (now - start) + 0.5) .. " FPS"
                start, frames = now, 0
            end
        end
        previous = now
        if not fps then return end
        g.setColor(26, 19, 28, alpha * 0.85)
        g.rectangle("fill", 17, -48, 90, 23, 5)
        g.setColor(244, 236, 215, alpha)
        text(fps, 62, -36.5, 19, 80)
    end

    local function label_hero(portrait, index)
        if not portrait then return end
        portrait.comfort_number = index
        if portrait.comfort_labeled then return end
        portrait.comfort_labeled = true
        decorate(portrait, function(view, alpha)
            local number = view.comfort_number
            if not number or not view.hero_entity then return end
            if number == 1 then draw_fps(alpha) end
            keycap(tostring(number % 10), 13, 9, gui.selected_entity == view.hero_entity, alpha)
        end)
    end

    local groups, next_update = {}, 0
    local function draw_groups(alpha)
        local now = clock()
        if now >= next_update then
            groups, next_update = summon_groups(game), now + 0.1
        end
        for i, group in ipairs(groups) do
            local x = 12 + (i - 1) * 62
            g.setColor(26, 19, 28, alpha * 0.9)
            g.rectangle("fill", x, -42, 44, 24, 4)
            keycap(group.key, x, -30, group.selected, alpha)
            g.setColor(255, 247, 217, alpha)
            text("x" .. group.count, x + 28, -30, 17, 26)
        end
    end

    -- The input state machine maps physical keys to the original action keys.
    local function power_key(index)
        local default = ism.default_key_mappings["key_pow_" .. index]
        if not default then return end
        for key, action in pairs(ism.key_mappings) do
            if action == default then return key:upper() end
        end
        if not ism.key_mappings[default] then return default:upper() end
    end

    local function label_power(button, i)
        if not button or button.comfort_labeled then return end
        button.comfort_labeled = true
        local label = button and button:ci("input_text")
        local mapping, key
        decorate(button, function(view, alpha)
            if i == 1 then draw_groups(alpha) end
            if i > 3 then
                key = "Alt+" .. power_keys:sub(i, i)
            elseif mapping ~= ism.key_mappings then
                mapping, key = ism.key_mappings, power_key(i)
            end
            if key and label and not label.hidden then
                keycap(key, label.pos.x + label.size.x / 2, label.pos.y + label.size.y / 2,
                    gui.mode == view.selected_gui_mode, alpha)
            end
            if i > 3 and (not label or label.hidden) then
                keycap(key, view.size.x / 2, view.size.y - 8, gui.mode == view.selected_gui_mode, alpha)
            end
            local remaining = 0
            if view.mode == "cooldown" and view.cooldown_time and view.tm and view.tm.start_ts then
                remaining = view.cooldown_time - (game.store.ts - view.tm.start_ts)
            end
            local mx, my = view:screen_to_view(love.mouse.getPosition())
            if mx >= 0 and mx < view.size.x and my >= 0 and my < view.size.y then
                local power = balance.powers[view.power_name]
                local name = localized(view.i18n_title, ru)
                local text = localized("POWER_" .. (view.power_name or ""):upper() .. "_L1_DESC", ru)
                    or localized(view.i18n_desc, ru)
                local cd = power and (power.cooldown or (power.soldier and power.soldier.cooldown))
                if view.mode == "cooldown" then cd = view.cooldown_time end
                if view.power_name == "reinforcements" and power and power.soldier and text then
                    local damage = damage_text(power.soldier.melee_attack, ru)
                    if damage then text = text .. " " .. damage .. (ru and " за удар." or " per hit.") end
                end
                gui.comfort_tooltip(view, view.size.x / 2, -76, name, text, cooldown_text(cd, ru),
                    remaining_text(remaining, ru))
            end
            if remaining <= 0 then return end
            local seconds = tostring(math.ceil(remaining))
            local x, y = view.anchor.x, view.anchor.y - 5
            g.setColor(18, 12, 21, alpha)
            text(seconds, x - 2, y, 40, 64)
            text(seconds, x + 2, y, 40, 64)
            text(seconds, x, y - 2, 40, 64)
            text(seconds, x, y + 2, 40, 64)
            g.setColor(255, 253, 237, alpha)
            text(seconds, x, y, 40, 64)
        end)
    end

    -- Some rosters and spell bars are populated after game-start.
    local next_scan = 0
    local function refresh_slots()
        for i = 1, 10 do label_hero(hero_portrait(gui, i), i) end
        for i = 1, #power_keys do label_power(window:ci("power_button_" .. i), i) end
        next_scan = clock() + 0.4
    end
    refresh_slots()
    function gui.comfort_refresh_slots()
        if clock() >= next_scan then refresh_slots() end
    end
end

-- Assets stay in the game's archive. Keep one compressed sheet across stages.
local hero_art
local function bind_hero_panel(game)
    local gui = game.game_gui
    local bar = gui and gui.window and gui.window:ci("infobar_view")
    if not bar or not bar._draw_children or bar._comfort_skills then return end
    local g = love.graphics
    local function load_art()
        local path = "_assets/kr6-desktop/images/fullhd_bc3/"
        local frames = assert(love.filesystem.load(path .. "room_tower.lua"))()
        local sheet = g.newImage(path .. "room_tower-1.dds")
        local w, h = sheet:getDimensions()
        local art = { sheet = sheet }
        local rims = {
            room_tower_image_equipped_slot_frame_ = "steel",
            room_tower_image_equipped_slot_frame_disabled_ = "disabled",
            room_tower_image_equipped_slot_frame_ult_ = "gold",
            room_tower_image_frame_special_skill_ = "talent",
            room_tower_image_frame_special_skill_ulti_ = "glow",
        }
        for key, frame in pairs(frames) do
            if (rims[key] or key:match("^hero_%w+_skill_icon_%d%d$")) and frame.a_name == "room_tower-1.dds" then
                local q = frame.f_quad
                art[rims[key] or key] = { quad = g.newQuad(q[1], q[2], q[3], q[4], w, h), w = q[3], h = q[4] }
            end
        end
        return art
    end
    if not hero_art then
        local ok, art = pcall(load_art)
        hero_art = ok and art or {}
    end
    local font = require("klove.font_db"):f("hud", 40) or gui.comfort_font
    local russian = gui.locale_at_requirement == "ru"
    local names = { "skill_a", "skill_b", "skill_c", "ultimate", "talent_1", "talent_2" }
    -- In Genesis the spell slot and the index in timed_attacks need not coincide.
    -- A negative index belongs to melee.attacks. Zero uses the skill's own state.
    local attack_slots = {
        hero_zefira   = { -2, 0, 0, 1 },
        hero_bolin    = {  1, 2, 0, 3 },
        hero_illiana  = {  1, 2, 0, 3 },
        hero_princess = { -3, 1, 2,-4 },
        hero_osnir    = {  0,-2, 0, 0 },
    }
    local osnir_sources = { [1] = "walk_attack", [3] = "stampede", [4] = "ulti" }
    local slots, owner, span = {}, nil, 0
    local function add(kind, group, skill, attack, key, time_key)
        if #slots > 0 and slots[#slots].group ~= group then span = span + 10 end
        local pitch = group == 2 and 46 or 40
        slots[#slots + 1] = {
            kind = kind, group = group, skill = skill, attack = attack, key = key,
            time_key = time_key, x = span + pitch / 2, width = pitch - 3,
            image = kind > 0 and hero_art[owner.template_name .. "_skill_icon_0" .. kind],
        }
        span = span + pitch
    end
    local function build(e)
        owner, slots, span = e, {}, 0
        local melee = e.melee and e.melee.attacks
        local ranged = e.ranged and e.ranged.attacks
        -- Alternate attack animations share a single recovery time.
        if melee and melee[1] and e.template_name ~= "hero_ashbite" then
            add(-1, 1, nil, melee[1], "melee")
        end
        if ranged and ranged[1] then add(-2, 1, nil, ranged[1], "ranged") end
        local timed = e.timed_attacks and e.timed_attacks.list
        local indices = attack_slots[e.template_name]
        for i, key in ipairs(names) do
            local skill = e.hero.skills and e.hero.skills[key]
            if skill then
                local source, time_key
                local idx = i <= 4 and (indices and indices[i] or i) or 0
                if idx < 0 then source = melee and melee[-idx]
                elseif idx > 0 then source = timed and timed[idx] end
                if e.template_name == "hero_osnir" then
                    local field = osnir_sources[i]
                    if field then source, time_key = e[field], field .. "_ts" end
                    if i == 2 then time_key = "antler_last_ts" end
                end
                add(i, i > 4 and 3 or 2, skill, source or skill, key, time_key)
            end
        end
    end
    local function timing(s, now)
        local a, skill = s.attack, s.skill
        -- Talent upgrades flip disabled only. Their level remains zero even when learned.
        if skill and (skill.disabled or a.disabled or (s.kind <= 3 and (skill.level or 0) <= 0)
            or (s.kind == 4 and skill.active == false)) then return nil end
        local cd, stamp = a.cooldown, a.ts
        if s.time_key then stamp = owner[s.time_key] or stamp end
        if s.kind < 0 then
            local lane = owner[s.key]
            if a.shared_cooldown and lane.cooldown then cd = lane.cooldown end
            if a.shared_cooldown then
                for _, other in ipairs(lane.attacks) do
                    if other.shared_cooldown and other.basic_attack and other.ts then
                        stamp = math.max(stamp or other.ts, other.ts)
                    end
                end
            end
        end
        if type(cd) ~= "number" or cd <= 0 or type(stamp) ~= "number" then return 0 end
        return math.max(0, stamp + cd - now), cd
    end
    local function skill_key(s)
        local key = s.kind == 4 and "ULT" or s.key:upper()
        if s.kind <= 3 then key = key .. "_" .. math.max(1, math.min(3, s.skill.level or 0)) end
        return owner.template_name:upper() .. "_" .. key
    end

    local function basic_description(s)
        local attack = s.attack
        local damage = attack
        if attack.bullet then
            local ok, template = pcall(entities.get_template, entities, attack.bullet)
            if ok and template and template.bullet then damage = template.bullet end
        end
        local amount = damage_text(damage, russian)
        if not amount then
            local hero = balance.heroes[owner.template_name] or {}
            local base = hero["basic_" .. s.key] or hero.basic_attack
            if base and base.damage_min then
                local level = owner.hero.level or 1
                local function current(n)
                    if type(n) == "table" then return n[level] or n[#n] end
                    return n
                end
                amount = damage_text({damage_min = current(base.damage_min), damage_max = current(base.damage_max),
                    damage_type = damage.damage_type}, russian)
            end
        end
        local text = amount and (amount .. (russian and " за атаку." or " per hit.")) or
            (russian and "Базовая атака героя." or "The hero's basic attack.")
        if s.kind == -2 and attack.max_range then
            local min = attack.min_range or 0
            local reach = (min > 0 and number_text(min, russian) .. "–" or "") .. number_text(attack.max_range, russian)
            text = text .. (russian and " Дальность " or " Range ") .. reach .. "."
            if min > 0 then
                text = text .. (russian and " Стреляет между жёлтой и зелёной границами."
                    or " Fires between the yellow and green rings.")
            end
        elseif s.kind == -1 and owner.melee and owner.melee.range then
            text = text .. (russian and " Радиус ближнего боя " or " Melee reach ")
                .. number_text(owner.melee.range, russian) .. "."
        end
        return text
    end

    -- The stock portrait, bars, name and stat widgets are drawn over this plate.
    -- Keep all geometry in infobar coordinates so the game handles UI scaling.
    local top, bottom, row = -48, 65, -22
    local function plate(x, y, w, h, cut)
        g.polygon("fill", x+cut,y, x+w-cut,y, x+w,y+cut, x+w,y+h-cut,
            x+w-cut,y+h, x+cut,y+h, x,y+h-cut, x,y+cut)
    end
    local function rivet(x, y)
        g.setColor(19, 17, 26)
        g.circle("fill", x, y+0.6, 3.2, 10)
        g.setColor(166, 115, 61)
        g.circle("fill", x, y, 2.4, 10)
        g.setColor(255, 226, 145)
        g.circle("fill", x-0.4, y-0.8, 1.5, 10)
    end
    local function shell(w)
        local l, t, h = -5, top, bottom-top
        w = w+10
        g.setColor(17, 11, 24, 132)
        plate(l-1, t+3, w+2, h+1, 13)
        g.setColor(18, 14, 24)
        plate(l, t, w, h, 12)
        g.setColor(76, 67, 87)
        plate(l+2, t+2, w-4, h-4, 11)
        g.setColor(207, 204, 223)
        plate(l+2, t+2, w-4, h-10, 10)
        g.setColor(127, 123, 151)
        plate(l+3, t+4, w-6, h-10, 9)
        g.setColor(27, 21, 33)
        plate(l+6, t+6, w-12, h-13, 7)
        g.setColor(50, 48, 65)
        plate(l+7, t+8, w-14, h-16, 6)
        g.setColor(56, 53, 71)
        g.rectangle("fill", l+7, 3, w-14, 26)
        g.setColor(67, 63, 80)
        g.rectangle("fill", l+7, 3, w-14, 3)
        g.setColor(24, 21, 33)
        g.rectangle("fill", l+12, bottom-10, w-24, 2)
        g.setColor(37, 34, 48)
        plate(l+7, t+8, w-14, -t-3, 5)
        -- Inset brass fillet between the skill sockets and the portrait.
        g.setColor(25, 19, 26)
        g.rectangle("fill", l+6, 0, w-12, 4)
        g.setColor(153, 94, 40)
        g.rectangle("fill", l+6, 1, w-12, 2)
        g.setColor(248, 192, 97)
        g.rectangle("fill", l+7, 1, w-14, 1)
        for i = 0, 1 do
            g.push()
            g.translate(i == 0 and l or l+w, t)
            if i == 1 then g.scale(-1, 1) end
            g.setColor(34, 24, 24)
            g.polygon("fill", 0,12, 12,0, 33,0, 25,8, 14,8, 8,14)
            g.polygon("fill", 0,12, 8,14, 8,28, 0,23)
            g.setColor(159, 87, 30)
            g.polygon("fill", 1,13, 13,1, 30,1, 24,7, 13,7, 7,13)
            g.polygon("fill", 1,13, 7,13, 7,26, 1,22)
            g.setColor(248, 176, 55)
            g.polygon("fill", 1,13, 13,1, 30,1, 24,5, 12,5, 5,12)
            g.polygon("fill", 1,13, 5,12, 5,24, 1,22)
            g.setColor(255, 235, 143)
            g.polygon("fill", 2,12.5, 13,1, 13,3, 2,15)
            g.polygon("fill", 13,1, 29,1, 26,3, 13,3)
            rivet(8, 9)
            if i == 1 then rivet(9, h-12) end
            g.pop()
        end
    end

    local function show_skill(view, s, x, now)
        local left, cd = timing(s, now)
        local title, body, status, stat
        if s.kind < 0 then
            title = s.kind == -1 and (russian and "Ближний бой" or "Melee") or
                (russian and "Дальняя атака" or "Ranged attack")
            body = basic_description(s)
        else
            local key = skill_key(s)
            title = localized(key .. "_TITLE", russian)
            body = localized(key .. "_DESCRIPTION", russian)
            local hero = balance.heroes[owner.template_name] or {}
            local data = hero[s.key]
            if owner.template_name == "hero_osnir" then
                data = hero[osnir_sources[s.kind] or ""] or data
                if s.kind == 2 and hero.antler_slam then
                    local slam = hero.antler_slam
                    cd = slam.cooldown_min .. "–" .. slam.cooldown_max
                end
            end
            cd = cd or s.attack.cooldown or (data and data.cooldown)
            if not left then
                status = s.kind >= 4 and (russian and "Не активировано" or "Inactive")
                    or (russian and "Не изучено" or "Not learned")
            end
            if not cd and s.kind ~= 4 then stat = russian and "Пассивный эффект" or "Passive effect" end
        end
        stat = stat or cooldown_text(cd or s.attack.cooldown, russian)
        status = status or remaining_text(left, russian)
        gui.comfort_tooltip(view, x, top-1, title, body, stat, status)
    end

    local function label(str, x, y, height, limit)
        local w, h = font:getWidth(str), font:getHeight()
        local scale = math.min(height / h, limit / math.max(1, w))
        x, y = x - w * scale / 2, y - h * scale / 2
        g.setColor(12, 9, 20, 255)
        g.print(str, x + 0.7, y + 1, 0, scale, scale)
        g.setColor(255, 248, 213, 255)
        g.print(str, x, y, 0, scale, scale)
    end
    local function hex(x, y, r)
        local h, w = r * 0.866, r * 0.5
        g.polygon("fill", x-r,y, x-w,y-h, x+w,y-h, x+r,y, x+w,y+h, x-w,y+h)
    end
    local function weapon(x, y, ranged)
        g.push()
        g.translate(x, y)
        g.rotate(math.pi/4)
        g.setColor(17, 18, 31)
        if ranged then
            g.polygon("fill", 0,-13, 6,-2, 0,-3, -6,-2)
            g.rectangle("fill", -2,-5,4,16)
            g.polygon("fill", 0,3, 5,7, 5,12, 0,10, -5,12, -5,7)
            g.setColor(195, 72, 39)
            g.polygon("fill", -4,7, 0,4, 4,7, 4,11, 0,9, -4,11)
            g.setColor(254, 162, 51)
            g.polygon("fill", -4,7, 0,4, 0,9, -4,11)
            g.setColor(255, 225, 133)
            g.rectangle("fill", -1,-6,2,16)
            g.setColor(249, 253, 255)
            g.polygon("fill", 0,-12, 4.6,-3.6, 0,-5, -4.6,-3.6)
            g.setColor(98, 188, 226)
            g.polygon("fill", 0,-12, 4.6,-3.6, 0,-5)
        else
            g.polygon("fill", 0,-14, 4,-9, 4,5, -4,5, -4,-9)
            g.rectangle("fill", -7,2,14,4.5,1.3)
            g.rectangle("fill", -2,6,4,6)
            g.circle("fill", 0,10.7,2.7,10)
            g.setColor(241, 252, 255)
            g.polygon("fill", 0,-12.5, 3,-8, 3,4, -3,4, -3,-8)
            g.setColor(132, 197, 232)
            g.polygon("fill", 0,-12.5, 3,-8, 3,4, 0,4)
            g.setColor(56, 111, 160)
            g.rectangle("fill", 0,-6,1.2,9)
            g.setColor(181, 85, 32)
            g.rectangle("fill", -1.3,5,2.6,6)
            g.setColor(246, 165, 37)
            g.polygon("fill", -6,3, 0,4, 6,3, 6,5, 0,6.6, -6,5)
            g.circle("fill", 0,10.7,1.9,10)
            g.setColor(255, 243, 145)
            g.rectangle("fill", -5.8,3.4,11.6,1.2)
            g.circle("fill", -0.5,10.1,0.9,8)
            g.setColor(188, 35, 38)
            g.circle("fill", 0,4.7,1.5,10)
        end
        g.pop()
    end
    local function sprite(pic, cx, cy, width)
        local f = width / pic.w
        g.draw(hero_art.sheet, pic.quad, cx, cy, 0, f, f, pic.w/2, pic.h/2)
    end
    local function draw_slot(s, x, y, now, hot)
        local left, cd = timing(s, now)
        local ult, basic = s.kind == 4, s.kind < 0
        local width = s.width + (hot and 2 or 0)
        local r = width / 2
        local rim = hero_art[hot and "glow" or ult and "gold" or not left and "disabled" or
            s.group == 3 and "talent" or "steel"]
        g.setColor(13, 12, 21)
        hex(x, y+0.9, r+1.4)
        g.setColor(40, 54, 72)
        hex(x, y, r-0.8)
        if basic then
            g.setColor(64, 82, 103)
            g.polygon("fill", x-r+2,y, x-r/2+1,y-r*0.78, x+r/2-1,y-r*0.78, x+r-2,y)
            g.push()
            g.translate(x, y)
            g.scale(1.13, 1.13)
            weapon(0, 0, s.kind == -2)
            g.pop()
        elseif s.image then
            if left or hot then g.setColor(255, 255, 255) else g.setColor(180, 174, 183) end
            sprite(s.image, x, y, width-2.6)
        else
            label(s.kind <= 3 and string.char(64+s.kind) or ult and "U" or "T"..(s.kind-4),
                x, y, 14, width-6)
        end
        if left and left > 0 then
            g.setColor(10, 12, 25, 187)
            hex(x, y, r-1)
            local f = math.min(1, left / cd)
            g.setColor(255, 199, 70)
            g.setLineWidth(1.6)
            g.arc("line", "open", x, y, r*0.68, -math.pi/2, (2*f-0.5)*math.pi, 32)
            local text = left < 1 and string.format("%.1f", math.ceil(left*10)/10) or tostring(math.ceil(left))
            label(text, x, y-0.3, 16, width-10)
        end
        if rim then
            g.setColor(255, 255, 255)
            sprite(rim, x, y, width+0.7)
        end
        if not left then
            local lx, ly = x+r*0.52, y+r*0.51
            g.setColor(22, 16, 26)
            g.circle("fill", lx, ly, 5.9, 14)
            g.setColor(255, 227, 163)
            g.setLineWidth(1.5)
            g.circle("line", lx, ly-1.6, 2.2, 12)
            g.rectangle("fill", lx-3.5, ly-1, 7, 5, 1)
            g.setColor(91, 56, 32)
            g.rectangle("fill", lx-0.65, ly, 1.3, 2.5)
        elseif s.kind > 0 and s.kind <= 3 then
            for i = 1, 3 do
                local px = x+(i-2)*6
                g.setColor(24, 16, 23)
                g.circle("fill", px, y+16.8, 3.2, 10)
                if i <= (s.skill.level or 0) then
                    g.setColor(255, 192, 46)
                    g.circle("fill", px, y+16.8, 2.2, 10)
                    g.setColor(255, 244, 140)
                    g.circle("fill", px-0.6, y+16, 1.1, 8)
                else
                    g.setColor(91, 82, 99)
                    g.circle("fill", px, y+16.8, 1.8, 10)
                end
            end
        end
    end

    local function draw_panel(self, entity)
        mod.expedition.pack.meter.tab(mod.expedition,self,g,font,entity,russian)
        mod.expedition.pack.panel.draw(mod.expedition, self, gui, g, font, entity, russian)
        if entity ~= owner then build(entity) end
        if #slots == 0 then return end
        local x = (self.size.x - span) / 2
        local mx, my = self:screen_to_view(love.mouse.getPosition())
        local now, hover = game.store.tick_ts
        g.setFont(font)
        g.setLineStyle("smooth")
        for i, s in ipairs(slots) do
            local cx = x + s.x
            if i > 1 and s.group ~= slots[i-1].group then
                local line = (cx + x + slots[i-1].x) / 2
                g.setColor(18, 16, 27)
                g.rectangle("fill", line-1.5, row-14, 2, 28)
                g.setColor(94, 86, 108)
                g.rectangle("fill", line+0.5, row-13, 1, 26)
                rivet(line, row)
            end
            local hot = math.abs(mx - cx) <= s.width/2 and math.abs(my-row) <= s.width*0.44
            if hot then hover = s end
            draw_slot(s, cx, row, now, hot)
        end
        if hover then show_skill(self, hover, x + hover.x, now) end
    end

    local function active_hero()
        local e = gui.selected_entity
        if e and e.hero and not gui.gui_hud_hidden and game.store and not game.store.paused
            and not (e.health and e.health.dead) then return e end
    end
    function gui:comfort_panel_hit(x, y)
        if bar.hidden or not active_hero() then return false end
        local mx, my = bar:screen_to_view(x, y)
        return mx >= -5 and mx <= bar.size.x+5 and my >= top and my <= bottom
    end
    -- The in-world rally reticle would cover the hovered skill's timer.
    -- Substitute a small pointer only while the mouse is inside this panel.
    local pointer = gui.window:ci("mouse_pointer")
    if pointer and pointer._draw_children and not pointer._comfort_cursor then
        local draw_pointer = pointer._draw_children
        pointer._comfort_cursor = true
        function pointer:_draw_children(...)
            if not gui.comfort_panel_hit or not gui:comfort_panel_hit(love.mouse.getPosition()) then
                return draw_pointer(self, ...)
            end
            g.push("all")
            g.setShader()
            g.setColor(26, 19, 28)
            g.polygon("fill", -1,-1, 13,9, 8,10, 11,16, 7,18, 4,12, 0,15)
            g.setColor(255, 247, 215)
            g.polygon("fill", 0.6,1.8, 10,8.5, 6,9, 9.3,15.4, 7.6,16.3, 4.5,10, 1.3,12)
            g.setColor(227, 151, 53)
            g.polygon("fill", 1.4,3.8, 7.6,8.1, 4.6,8.6, 2.1,10.2)
            g.pop()
        end
    end
    local draw_children = bar._draw_children
    local background = bar:ci("background")
    local panel=mod.expedition.pack.panel
    panel.bind(bar,gui)
    bar._comfort_skills = true
    function bar:_draw_children(...)
        local e = active_hero()
        if not e then
            draw_children(self,...)
            local target=gui.selected_entity
            if panel.unit(gui,target) or target and target.tower and not gui.gui_hud_hidden then
                g.push("all")
                g.setShader()
                local ok,err
                if target.tower then
                    ok,err=pcall(mod.expedition.pack.meter.tab,mod.expedition,self,g,font,target,russian)
                else
                    ok,err=pcall(panel.draw,mod.expedition,self,gui,g,font,target,russian)
                end
                g.pop()
                if not ok and not self._readoutError then
                    self._readoutError=tostring(err)
                    print("[GenesisComfort] Statistics: "..tostring(err))
                end
            end
            return
        end
        g.push("all")
        g.setShader()
        shell(self.size.x)
        g.pop()
        if background then
            call_with_field(background, "hidden", true, draw_children, self, ...)
        else
            draw_children(self, ...)
        end
        g.push("all")
        g.setShader()
        local success, err = pcall(draw_panel, self, e)
        g.pop()
        if not success then
            gui.comfort_panel_hit = nil
            self._draw_children = draw_children
            print("[GenesisComfort] Hero panel: " .. tostring(err))
        end
    end
end

-- Only the painted scenery needs to cover an ultrawide viewport. Controls,
-- type and the logo stay in the game's original coordinate system.
local function fit_scenery()
    local g = love.graphics
    local window = KWindow
    if not window or not window.draw then return end
    local draw = window.draw
    local function fit(view, factor)
        if not view or view._comfort_fitted then return end
        local paint = view.draw
        view._comfort_fitted = true
        function view:draw(...)
            g.push()
            g.scale(factor, factor)
            paint(self, ...)
            g.pop()
        end
    end
    function window:draw(...)
        local loading = package.loaded.screen_loading
        local slots = package.loaded.screen_slots
        if not self._comfort_wide and self.size and self.size.y > 0 then
            local aspect = self.size.x / self.size.y
            if aspect > 16/9 + 0.005 then
                if type(loading) == "table" and self == loading.window then
                    local scene = self:ci("group_loading_desktop")
                    if scene then
                        fit(scene, aspect / (16/9) * 1.006)
                        self._comfort_wide = true
                    end
                elseif type(slots) == "table" and self == slots.window then
                    local scene = self:ci("bg_exo_animations")
                    if scene then
                        fit(scene, aspect / (16/9) * 1.015)
                        for _, id in ipairs({"image_black_gradient_left", "image_black_gradient_right"}) do
                            local edge = self:ci(id)
                            if edge then edge.hidden = true end
                        end
                        self._comfort_wide = true
                    end
                end
            end
        end
        return draw(self, ...)
    end
end

local function set_borderless_video()
    local window = love.window
    local width, height, flags = window.getMode()
    local display = flags.display or main.params.display or 1
    local desktop_width, desktop_height = window.getDesktopDimensions(display)
    if desktop_width and desktop_height and desktop_width > 0 and desktop_height > 0 then
        width, height = desktop_width, desktop_height
    end

    -- Avoid an exact monitor-sized OpenGL surface without revealing desktop
    -- pixels. Only extend horizontally, once at startup. No focus/Alt-Tab resize.
    local left = 0
    if desktop_width and desktop_height and desktop_width >= 800 and desktop_height >= 600
        and not love.filesystem.isFile("ComfortExactSize.txt") then
        width, left = width + 2, -1
    end

    local options = {
        display = display,
        fullscreen = false,
        borderless = true,
        resizable = false,
        centered = false,
        vsync = true,
        msaa = flags.msaa,
        highdpi = flags.highdpi,
    }
    local present_w, present_h = window.getMode()
    local synced = flags.vsync == true or flags.vsync == 1
    if flags.fullscreen or not flags.borderless or not synced
        or present_w ~= width or present_h ~= height then
        local set_mode = window.updateMode or window.setMode
        if not set_mode(width, height, options) then
            if left == 0 or not set_mode(desktop_width, desktop_height, options) then return end
            left = 0
        end
    end
    local px, py, screen = window.getPosition()
    if px ~= left or py ~= 0 or screen ~= display then window.setPosition(left, 0, display) end

    local render_width, render_height = love.graphics.getDimensions()
    main.params.width, main.params.height = render_width, render_height
    main.params.fullscreen, main.params.borderless = false, true
    main.params.vsync = true
    if type(MAX_SCREEN_ASPECT) == "number" and render_height > 0 then
        MAX_SCREEN_ASPECT = math.max(MAX_SCREEN_ASPECT, render_width / render_height + 0.000001)
    end
    local director = main.handler
    if director and director.reset_screen_params then
        director:reset_screen_params()
    end
end

local R={pack={},failed={},version="0.9.8"}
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
R.pack.levels=(function()
-- Companion wave director. No files are patched. Input is the game's parsed wave database.
-- Profile: intensity per wave (0 = original clocks, 1..3 = 6, 12, 18% tighter),
-- then escorts {wave, path, local unit, requested count, starting row fraction}.
-- Only units seen on that route, and only on rows already using that route.
local M = {}
local profiles = {
 [1] = {"00123", {
   {3,1,"bandit",2,.5},{4,1,"bandit",3,.1},{5,1,"blackguard",1,.3},{5,1,"bandit",2,.7}},
   "Первые две волны знакомят с управлением. С третьей бандиты расходуют блоки перед выходом брони."},
 [2] = {"01213223", {
   {2,4,"bandit",3,.1},{3,2,"shadow_archer",2,.4},{4,4,"blackguard",2,.1},
   {5,2,"shadow_archer",2,.3},{5,3,"bandit",4,.5},{6,2,"bandit",4,.1},
   {7,1,"blackguard",2,.1},{8,2,"shadow_blades",4,.5},{8,1,"blackguard",2,.2}},
   "Лучи обстрела расходятся на два фланга. В седьмой волне бронированный заслон прикрывает рывок клинков."},
 [3] = {"0122313213", {
   {2,2,"shadow_blades",3,.5},{3,1,"blackguard",2,.2},{4,2,"crow",5,.5},
   {5,4,"bandit",5,.1},{6,2,"shadow_blades",3,.4},{7,1,"bandit",5,.2},
   {7,2,"crow",5,.6},{8,3,"blackguard",2,.2},{9,4,"shadow_archer",3,.6},
   {10,1,"blackguard",2,.5},{10,2,"shadow_blades",4,.5},{10,1,"crow",5,.65}},
   "За налётами ворон идут наземные группы. В седьмой волне оставьте бойцов у дороги, в финале прикройте оба направления от воздуха."},
 [4] = {"011221032132", {
   {2,2,"bandit",4,.25},{3,2,"shadow_archer",3,.4},{4,1,"blackguard",2,.1},
   {5,1,"shadow_blades",3,.4},{5,2,"shadow_archer",3,.55},{6,1,"bandit",4,.4},
   {8,3,"goblin",6,.4},{8,1,"crow",4,.15},{9,2,"blackguard",2,.1},
   {10,3,"orc_warrior",3,.4},{11,1,"shadow_blades",5,.5},{11,2,"crow",5,.6},
   {12,3,"orc_shaman",1,.3},{12,2,"shadow_archer",3,.55}},
   "До открытия третьего пути лучники давят на правый фланг. После паузы орки наступают под прикрытием налёта."},
 [5] = {"011232132131223", {
   {2,1,"bandit",4,.3},{3,3,"crow",3,.5},{4,2,"blackguard",2,.1},
   {5,1,"wulf",6,.5},{5,4,"shadow_blades",3,.2},{6,3,"wulf",5,.5},
   {7,1,"orc_shaman",1,.3},{8,1,"crow",5,.5},{8,4,"worg",3,.4},
   {9,1,"shadow_blades",5,.6},{10,5,"worg",2,.55},{11,5,"goblin",6,.15},
   {12,3,"orc_wildling",3,.3},{13,2,"shadow_archer",3,.3},{14,5,"goblin",5,.55},
   {15,1,"orc_warrior",4,.2},{15,5,"worg",4,.6}},
   "Стаи догоняют заслон. С восьмой волны короткие налёты отвлекают от волков, в конце опаснее пятый путь."},
 [6] = {"011223121323213", {
   {2,3,"blackguard",2,.1},{3,2,"wulf",5,.55},{4,3,"headhunter",1,.4},
   {5,3,"blackguard",3,.15},{6,2,"wulf",6,.55},{6,1,"orc_shaman",1,.45},
   {7,3,"shadow_archer",4,.4},{8,2,"crow",4,.4},{9,1,"shadow_blades",6,.6},
   {10,1,"orc_shaman",2,.25},{11,3,"orc_warrior",4,.1},{12,2,"crow",6,.55},
   {12,3,"headhunter",2,.3},{13,1,"orc_warrior",4,.2},{14,2,"wulf",6,.6},
   {15,3,"orc_shaman",2,.2},{15,1,"shadow_archer",5,.5},{15,2,"crow",6,.6}},
   "Шаманы поддерживают тяжёлую колонну, а стая идёт следом за воздушной группой. В конце понадобятся резервы у всех трёх дорог."},
 [7] = {"012132231231213", {
   {2,4,"goblin",5,.25},{3,1,"worg",3,.5},{4,1,"goblin",5,.3},
   {5,3,"shadow_archer",3,.45},{6,4,"wulf",6,.5},{7,2,"orc_warrior",3,.1},
   {8,1,"crow",5,.45},{9,4,"rider_goblin",2,.15},{10,1,"worg",4,.6},
   {11,2,"orc_shaman",1,.4},{11,1,"rider_goblin",3,.4},{12,3,"headhunter",2,.3},
   {13,2,"blackguard",3,.2},{14,1,"crow",4,.45},{15,2,"orc_warrior",4,.2},
   {15,4,"rider_goblin",4,.45},{15,1,"worg",5,.6}},
   "Всадники и волки выходят вслед за ограми. Три коротких атаки перед финалом вынуждают выбирать момент для перезарядки."},
 [8] = {"011102231232310", {
   {2,2,"goblin",5,.3},{3,1,"orc_warrior",3,.2},{4,2,"shadow_archer",3,.3},
   {6,3,"orc_warrior",3,.25},{7,4,"rider_goblin",3,.45},{8,4,"orc_shaman",1,.3},
   {8,3,"shadow_blades",4,.6},{9,3,"crow",4,.45},{10,4,"rider_goblin",3,.3},
   {11,3,"shadow_archer",3,.4},{11,4,"goblin",5,.55},{12,4,"crow",5,.55},
   {13,3,"orc_warrior",4,.15},{13,4,"orc_shaman",1,.35},{14,4,"wulf",6,.45}},
   "После смены входов на пятой волне гоните всадников от шаманов. Главный штурм перенесён на предпоследнюю пару волн, финал оставлен боссу."},
 [9] = {"023232321231213", {
   {2,1,"troll_warrior",4,.4},{2,1,"troll_champion",2,.12},{3,1,"troll_champion",3,.1},{3,2,"troll_warrior",5,.32},{4,2,"troll_warrior",4,.5},
   {5,6,"troll_warrior",7,.25},{5,4,"troll_warrior",8,.35},{6,7,"troll_glider",3,.35},{7,2,"troll_warrior",4,.25},
   {7,8,"troll_glider",3,.5},{8,4,"troll_warrior",5,.4},{9,2,"troll_champion",1,.3},
   {10,7,"troll_glider",4,.55},{11,1,"troll_warrior",4,.35},{12,2,"troll_champion",2,.1},
   {12,2,"troll_crusher",1,.3},{13,2,"troll_warrior",4,.6},{14,8,"troll_glider",4,.35},{15,2,"troll_champion",2,.1},{15,2,"troll_crusher",1,.1},
   {15,7,"troll_glider",4,.5},{15,4,"troll_warrior",5,.4}},
   "Воздушная угроза чередуется с плотными колоннами на земле. В тринадцатой волне воины перехватывают свободных защитников."},
 [10] = {"012213231321231", {
   {2,4,"troll_warrior",4,.4},{2,5,"troll_champion",2,.1},{3,1,"troll_champion",2,.1},{4,1,"troll_glider",4,.55},
   {5,5,"troll_pathfinder",2,.45},{6,5,"troll_champion",2,.1},{7,4,"troll_warrior",5,.5},
   {8,3,"troll_warrior",4,.35},{9,4,"troll_glider",3,.45},{10,1,"troll_pathfinder",3,.5},{10,1,"troll_champion",2,.25},
   {11,6,"troll_warrior",4,.3},{11,1,"troll_glider",3,.6},{12,2,"frost_baiter",3,.5},
   {13,5,"troll_champion",2,.2},{13,5,"frost_icecaller",1,.45},{14,1,"troll_glider",5,.5},{14,5,"troll_pathfinder",3,.4},
   {15,3,"troll_warrior",4,.4}},
   "Группы следопытов пользуются паузами после налёта. Начиная с десятой волны держите часть контроля для второй половины колонны."},
 [11] = {"011212131322023", {
   {2,2,"spiderling",6,.4},{3,4,"giant_spider",3,.15},{4,7,"giant_spider",2,.35},
   {5,8,"spiderling",5,.5},{6,6,"leaper_spider",3,.45},{7,2,"giant_spider",3,.25},
   {8,3,"spiderling",8,.35},{8,2,"giant_spider",3,.15},{9,7,"leaper_spider",2,.5},
   {10,6,"leaper_spider",3,.45},{11,4,"spiderling",6,.2},{12,8,"leaper_spider",3,.55},
   {14,5,"giant_spider",3,.25},{15,1,"spiderling",6,.3},{15,7,"leaper_spider",3,.6}},
   "Рой заполняет проход перед прыгунами. Тринадцатая волна сохраняет сценарную паузу, после которой снова нужен урон по площади."},
 [12] = {"011202231321232", {
   {2,7,"troll_warrior",4,.45},{3,2,"frost_baiter",2,.45},{4,1,"troll_champion",3,.1},{4,7,"troll_warrior",6,.3},{4,2,"troll_chieftain",1,.1},
   {6,2,"troll_pathfinder",3,.35},{7,11,"troll_glider",4,.45},{7,9,"troll_warrior",4,.2},
   {8,2,"frost_baiter",3,.5},{9,8,"troll_warrior",4,.45},{10,1,"troll_champion",2,.1},
   {10,10,"troll_glider",3,.55},{10,2,"troll_chieftain",1,.25},{11,8,"troll_warrior",5,.45},{12,2,"troll_pathfinder",3,.45},
   {13,1,"troll_champion",2,.15},{14,11,"troll_glider",5,.45},{14,2,"frost_baiter",3,.4},
   {15,8,"troll_warrior",5,.4},{15,2,"troll_pathfinder",3,.5},{15,1,"troll_champion",3,.2},{15,8,"troll_crusher",1,.3}},
   "Волны с вождями получают прикрытие. Воздух подключается с разных сторон, поэтому одно дальнее укрепление не решит задачу."},
 [13] = {"011221321323210", {
   {1,4,"troll_champion",2,.3},{2,3,"troll_warrior",4,.35},{3,2,"troll_warrior",4,.4},{4,4,"troll_champion",2,.1},
   {5,1,"troll_pathfinder",3,.5},{6,3,"frost_baiter",3,.35},{7,1,"troll_champion",2,.15},
   {7,3,"troll_pathfinder",3,.5},{8,4,"troll_warrior",5,.45},{9,1,"frost_baiter",3,.4},
   {10,2,"troll_champion",2,.2},{11,3,"troll_warrior",5,.3},{11,1,"troll_chieftain",1,.35},{11,1,"troll_champion",2,.12},{12,4,"frost_baiter",3,.55},
   {12,2,"troll_champion",2,.1},{13,1,"troll_pathfinder",3,.45},{13,2,"troll_champion",3,.2},{13,4,"troll_crusher",1,.45},{13,4,"troll_chieftain",1,.25},{14,4,"troll_warrior",6,.4},
   {14,2,"frost_baiter",3,.55}},
   "Смена флангов перед бурей. С двенадцатой волны за чемпионами вступают приманки. Специальные полёты и последняя волна идут по сценарию."},
 [14] = {"012123231231323", {
   {2,3,"brigand",3,.3},{3,1,"brigand",3,.35},{4,3,"shadow_archer",3,.5},
   {5,4,"brigand",3,.2},{6,4,"dark_sapper",1,.45},{7,2,"gargoyle",2,.5},
   {8,3,"shadow_archer",3,.15},{8,2,"gargoyle",2,.55},{9,2,"brigand",3,.25},
   {10,1,"shadow_archer",3,.4},{11,3,"gargoyle",3,.55},{12,1,"tainted_wolf",4,.6},
   {13,4,"dark_sapper",1,.25},{13,2,"tainted_wolf",4,.4},{14,1,"gargoyle",3,.45},
   {15,2,"shadow_archer",3,.4},{15,4,"tainted_wolf",4,.6}},
   "Начиная с третьей волны воздушные группы получают наземное сопровождение. На восьмой волне стрелки задерживают защитников перед волчьей стаей."},
 [15] = {"012230132012310", {
   {2,4,"brigand",4,.5},{3,4,"brigand",3,.2},{4,2,"shadow_archer",3,.4},
   {5,1,"tainted_wolf",4,.5},{5,4,"brigand",3,.2},{7,3,"dark_sapper",1,.35},
   {8,1,"brigand",4,.2},{8,1,"shadow_archer",2,.6},{9,3,"gargoyle",3,.5},
   {11,2,"gargoyle",3,.4},{12,4,"tainted_wolf",4,.55},{13,1,"dark_sapper",1,.3},
   {13,2,"shadow_archer",4,.45},{14,4,"tainted_wolf",2,.45}},
   "Две атаки по краям разделяют силы перед некромантом. На шестой, десятой и пятнадцатой волнах темп диктует сама крепость."},
 [16] = {"012201320012323", {
   {2,5,"tainted_wolf",3,.5},{3,2,"brigand",3,.2},{4,4,"shadow_archer",3,.4},
   {6,3,"tainted_wolf",3,.5},{7,1,"brigand",4,.15},{7,2,"tainted_wolf",3,.55},
   {8,2,"brigand",3,.2},{11,4,"dark_sapper",1,.3},{12,6,"brigand",3,.25},
   {13,1,"shadow_archer",3,.4},{13,5,"tainted_wolf",3,.55},{14,2,"brigand",3,.2},
   {15,4,"shadow_archer",3,.35},{15,3,"tainted_wolf",3,.6}},
   "Всадникам помогают мелкие отвлекающие отряды. Передышка на девятой и десятой волнах сохраняет время на перестройку."},
 [17] = {"011232132321323", {
   {2,3,"shadow_archer",3,.35},{3,1,"brigand",3,.3},{4,4,"tainted_wolf",4,.5},
   {5,1,"dark_knight",1,.1},{5,3,"tainted_wolf",3,.55},{6,4,"gargoyle",3,.45},
   {7,3,"shadow_archer",3,.35},{8,1,"dark_sapper",1,.3},{8,3,"tainted_wolf",4,.5},
   {9,5,"gargoyle",3,.45},{10,2,"gargoyle",3,.45},{10,3,"brigand",4,.25},
   {11,1,"dark_knight",1,.1},{12,4,"tainted_wolf",3,.5},{13,5,"dark_sapper",1,.3},
   {13,6,"dark_knight",1,.1},{14,3,"shadow_archer",3,.4},{15,4,"tainted_wolf",4,.55},
   {15,5,"gargoyle",4,.45},{15,1,"dark_knight",1,.15}},
   "Медленные рыцари стягивают огонь к центру. С флангов тем временем заходят волки и горгульи. Одну способность стоит приберечь до конца."},
 [18] = {"011221232012310", {
   {2,1,"brigand",3,.3},{3,2,"shadow_archer",3,.45},{4,1,"gargoyle",3,.5},
   {5,8,"dark_knight",1,.1},{6,9,"brigand",3,.35},{7,4,"gargoyle",3,.45},
   {8,4,"dark_knight",1,.1},{8,8,"shadow_archer",3,.45},{9,5,"brigand",4,.4},
   {11,12,"demon_hound",3,.5},{12,12,"demon_spawn",4,.2},{13,1,"gargoyle",3,.45},
   {13,12,"demon_hound",3,.55},{14,10,"demon_spawn",4,.3},{14,9,"demon_hound",3,.55}},
   "У первой армии усилены фланги, у демонов быстрый второй эшелон. Переход на десятой волне и развязка сохраняют исходный ритм."},
 [19] = {"012132231321323", {
   {2,4,"shadow_blades",4,.45},{3,2,"blackguard",3,.2},{4,1,"shadow_archer",3,.5},
   {5,1,"crow",5,.5},{5,4,"shadow_blades",4,.6},{6,2,"headhunter",2,.4},
   {7,4,"blackguard",3,.2},{8,1,"crow",5,.5},{8,5,"shadow_blades",4,.6},
   {9,2,"trickster",2,.35},{10,1,"shadow_archer",3,.5},{10,4,"headhunter",2,.35},
   {11,3,"bandit",6,.25},{12,5,"shadow_blades",4,.5},{13,4,"trickster",2,.4},
   {14,1,"crow",4,.4},{15,2,"blackguard",4,.1},{15,4,"shadow_blades",5,.5},
   {15,5,"headhunter",2,.4}},
   "Пока медведи удерживают бойцов, клинки прорываются по краю. В конце лёгкие налёты сменяются плотным наземным штурмом."},
 [20] = {"012213231323123", {
   {2,1,"shadow_blades",4,.55},{3,2,"bandit",5,.3},{4,6,"shadow_blades",4,.5},
   {5,3,"trickster",2,.35},{6,5,"shadow_blades",4,.5},{6,2,"blackguard",3,.1},
   {7,7,"shadow_blades",4,.5},{8,2,"crow",5,.4},{8,4,"trickster",2,.35},
   {9,1,"shadow_archer",3,.45},{10,2,"shadow_blades",4,.55},{10,7,"blackguard",3,.1},
   {11,5,"headhunter",2,.4},{12,6,"shadow_blades",4,.6},{12,1,"crow",4,.45},
   {13,2,"trickster",2,.4},{14,7,"shadow_blades",4,.5},{15,5,"shadow_archer",4,.4},
   {15,6,"headhunter",2,.35},{15,2,"crow",5,.55}},
   "Ложная атака оборачивается ударом в нескольких местах. Тяжёлые цели задерживают бой, а у дальних путей появляются стрелки и вороны."},
 [21] = {"011222131322310", {
   {2,1,"shadow_blades",5,.45},{3,1,"bandit",6,.35},{4,12,"shadow_archer",4,.4},
   {5,2,"shadow_blades",5,.5},{6,5,"shadow_blades",4,.45},{7,5,"headhunter",2,.35},
   {8,1,"crow",5,.45},{8,2,"blackguard",3,.15},{9,4,"blackguard",3,.25},
   {10,1,"shadow_archer",4,.35},{10,5,"shadow_blades",4,.55},{11,2,"crow",5,.5},
   {12,3,"trickster",2,.4},{13,2,"blackguard",3,.2},{14,1,"crow",5,.5},
   {14,4,"trickster",2,.35},{14,5,"shadow_blades",5,.6}},
   "В первые минуты клинки и стрелки пользуются боковыми тропами. На восьмой и четырнадцатой волнах отвлекающий налёт прикрывает наземный удар."},
 [22] = {"011212302132323", {
   {2,2,"twilight_shredder",5,.4},{3,1,"twilight_harasser",3,.45},{4,3,"twilight_harasser",3,.4},
   {5,2,"twilight_shredder",5,.25},{6,3,"twilight_dasher",3,.55},{7,1,"twilight_dasher",3,.5},
   {7,2,"twilight_darkwing",3,.45},{9,3,"twilight_harasser",3,.35},{10,5,"twilight_shredder",6,.3},
   {11,2,"twilight_darkwing",4,.45},{11,1,"twilight_dasher",3,.55},{12,3,"twilight_shredder",6,.3},
   {13,1,"twilight_harasser",3,.35},{13,4,"twilight_darkwing",3,.45},{14,2,"twilight_dasher",4,.55},
   {15,5,"twilight_shredder",6,.25},{15,3,"twilight_darkwing",4,.45},{15,1,"twilight_dasher",4,.55}},
   "После знакомства с рывками враг сочетает их с полётами. Восьмая волна уже плотная, следующий пик наступит на одиннадцатой."},
 [23] = {"012132231323123", {
   {2,2,"twilight_harasser",3,.45},{3,1,"twilight_shredder",5,.25},{4,2,"twilight_harasser",3,.4},
   {5,1,"twilight_darkwing",3,.4},{5,3,"twilight_shredder",5,.25},{6,6,"twilight_harasser",3,.45},
   {7,1,"twilight_dasher",3,.5},{8,2,"twilight_shredder",5,.3},{8,1,"twilight_darkwing",3,.5},
   {9,3,"twilight_harasser",3,.4},{10,4,"twilight_dasher",3,.5},{10,5,"twilight_shredder",5,.25},
   {11,7,"twilight_harasser",3,.4},{12,1,"twilight_darkwing",3,.45},{12,6,"twilight_dasher",3,.55},
   {13,3,"twilight_shredder",5,.25},{14,1,"twilight_dasher",4,.5},{15,4,"twilight_shredder",5,.25},
   {15,7,"twilight_dasher",3,.55},{15,1,"twilight_darkwing",4,.45}},
   "Основные группы занимают дороги, затем летуны отвлекают дальние башни. В конце следите за рывками рядом с элитой."},
 [24] = {"011232132312320", {
   {2,2,"twilight_shredder",5,.3},{3,2,"twilight_harasser",3,.4},{4,1,"twilight_dasher",3,.55},
   {5,3,"twilight_darkwing",3,.45},{5,7,"twilight_harasser",3,.4},{6,1,"twilight_shredder",5,.3},
   {7,7,"twilight_darkwing",3,.45},{8,2,"twilight_harasser",3,.4},{8,3,"twilight_dasher",3,.55},
   {9,6,"twilight_darkwing",3,.45},{10,3,"twilight_shredder",5,.25},{10,1,"twilight_dasher",3,.55},
   {11,7,"twilight_harasser",3,.4},{12,1,"twilight_darkwing",3,.45},{13,2,"twilight_dasher",3,.55},
   {13,3,"twilight_dasher",3,.4},{14,7,"twilight_darkwing",3,.45},{14,1,"twilight_shredder",5,.3}},
   "Налёты с берега меняют сторону. На фоне приливов лёгкие отряды сковывают оборону, но последнее событие не получает лишних подкреплений."}
}

local missions = {
 [2]={title="Расколотый щит",body="Разделите оборону. Две колонны меняются ролями, а в конце клинки идут вслед за стрелками."},
 [3]={title="Чёрный урожай",body="Вороны идут тремя налётами. Между ними прорывается броня, поэтому держите в резерве бойцов."},
 [6]={title="Погоня за стаей",body="Волки догоняют передовой отряд под прикрытием шаманов. Оставьте огонь для отстающих охотников."},
 [9]={title="Слепая зона",body="Следите за обоими воздушными подходами. После ложного налёта ударят чемпионы и тяжёлая пехота."},
 [14]={title="Комендантский час",body="Сапёры отвлекают от волков, горгульи заходят парами. В финале четыре дороги оживут по очереди."},
 [20]={title="Подставной обоз",body="Ложный обоз ведёт в засаду. Пока медведи отвлекают башни, клинки и охотники меняют фланг."},
 [23]={title="Ночная смена",body="Ударные группы передают эстафету от дороги к дороге. За быстрыми разведчиками появится гвардия."}
}
function M.missions() return missions end
function M.profiles() return profiles end

-- Hand-timed formations for alternate missions: {start seconds, path, unit, count, spacing}.
-- All routes have already carried that unit in this mission's source, by the specified wave.
local raids = {
 [2] = {
  [4]={{0,4,"blackguard",4,2},{2,3,"bandit",9,.68},{8,4,"shadow_archer",4,1.3},
       {16,3,"bandit",9,.7},{19,4,"blackguard",3,2},{24,4,"shadow_archer",3,1.6}},
  [5]={{0,2,"bandit",8,.64},{4,3,"shadow_archer",4,1.2},{7,3,"bandit",8,.6},
       {12,2,"shadow_archer",4,1.2},{16,2,"bandit",7,.6},{20,3,"bandit",7,.6}},
  [7]={{0,1,"blackguard",4,2},{4,4,"shadow_blades",6,.7},{8,1,"shadow_blades",6,.7},
       {14,4,"shadow_archer",3,1.6},{18,4,"shadow_blades",6,.75}},
  [8]={{0,1,"blackguard",6,1.5},{2,2,"shadow_archer",4,1.4},{8,2,"shadow_blades",8,.64},
       {15,1,"shadow_blades",7,.7},{19,1,"blackguard",5,1.6},{22,2,"shadow_archer",4,1.5},
       {28,2,"shadow_blades",6,.7}}
 },
 [3] = {
  [3]={{0,2,"crow",6,.58},{3,1,"bandit",7,.8},{11,2,"crow",6,.6},{14,1,"blackguard",3,2},
       {22,2,"crow",6,.65},{25,1,"bandit",5,.8}},
  [6]={{0,1,"blackguard",5,1.6},{3,2,"crow",6,.6},{10,3,"shadow_blades",6,.75},
       {15,1,"shadow_archer",5,1.25},{20,2,"crow",6,.7},{26,2,"shadow_blades",6,.8}},
  [7]={{0,1,"crow",8,.5},{3,2,"crow",8,.5},{8,1,"blackguard",5,1.8},{13,2,"shadow_blades",6,.8},
       {19,1,"crow",8,.5},{22,2,"crow",8,.5},{28,1,"bandit",9,.6}},
  [10]={{0,1,"blackguard",6,1.6},{3,2,"crow",8,.5},{10,2,"shadow_archer",5,1.3},
        {12,1,"crow",8,.55},{19,1,"shadow_archer",5,1.4},{22,2,"shadow_blades",8,.7},
        {26,1,"blackguard",5,1.5},{32,1,"crow",6,.55},{33,2,"crow",6,.55}}
 },
 [6] = {
  [5]={{0,3,"blackguard",5,1.4},{5,2,"wulf",10,.48},{10,3,"shadow_archer",6,1.2},
       {16,2,"worg",4,1.2},{20,2,"wulf",12,.48},{24,3,"headhunter",3,2}},
  [9]={{0,1,"orc_shaman",2,3},{1,1,"bandit",14,.52},{4,2,"wulf",12,.45},
       {11,2,"crow",12,.52},{15,1,"orc_shaman",2,3},{16,1,"bandit",14,.52},
       {21,2,"worg",5,.9},{24,2,"wulf",12,.46},{29,1,"crowcaller",2,2}},
  [12]={{0,3,"orc_warrior",6,1.5},{3,1,"shadow_blades",12,.5},{6,2,"wulf",14,.4},
        {11,3,"orc_shaman",2,2.5},{14,2,"worg",6,.9},{16,1,"bandit",14,.48},
        {21,3,"shadow_archer",7,1.1},{23,2,"wulf",12,.48},{26,1,"shadow_blades",9,.56}},
  [15]={{0,1,"orc_shaman",3,3},{1,1,"orc_warrior",7,1.5},{5,2,"wulf",12,.4},
        {9,3,"orc_wildling",5,1.25},{13,3,"headhunter",3,2},{17,2,"worg",8,1},
        {21,1,"shadow_blades",12,.55},{23,3,"crow",10,.55},{29,2,"wulf",9,.55},
        {33,1,"headhunter",2,2},{34,3,"headhunter",3,2}}
 },
 [9] = {
  [7]={{0,7,"troll_glider",3,1},{5,1,"troll_champion",3,2},{8,8,"troll_glider",5,1},
       {13,2,"troll_champion",3,2},{17,2,"troll_warrior",6,.85},{22,7,"troll_glider",5,1}},
  [10]={{0,7,"troll_glider",4,.95},{4,4,"troll_warrior",9,.75},{9,8,"troll_glider",6,.85},
        {14,5,"troll_warrior",10,.8},{19,7,"troll_glider",5,.85},{22,4,"troll_warrior",6,.85}},
  [13]={{0,7,"troll_glider",4,.85},{4,2,"troll_crusher",1,1},{6,2,"troll_warrior",6,.9},
        {13,2,"troll_champion",4,1.8},{19,7,"troll_glider",4,.9}},
  [15]={{0,8,"troll_glider",4,.9},{4,1,"troll_crusher",1,1},{5,4,"troll_warrior",9,.75},
        {9,1,"frost_icecaller",1,1},{12,6,"troll_warrior",10,.75},{17,7,"troll_glider",7,.8},
        {20,2,"troll_champion",4,1.8},{24,3,"troll_warrior",10,.7},{28,2,"frost_icecaller",1,1},
        {31,8,"troll_glider",6,.9},{32,2,"troll_crusher",1,1},{34,1,"troll_warrior",9,.75}}
 },
 [14] = {
  [4]={{0,1,"gargoyle",2,1.5},{2,3,"brigand",5,1.3},{7,1,"brigand",5,1.3},
       {11,3,"shadow_archer",5,1.2},{16,1,"gargoyle",2,1.5}},
  [9]={{0,2,"dark_sapper",1,1},{2,1,"brigand",6,1.2},{6,2,"tainted_wolf",6,.75},
       {11,1,"shadow_archer",5,1.5},{14,2,"gargoyle",2,1.5},{18,1,"gargoyle",2,1.5},
       {22,2,"tainted_wolf",5,.8}},
  [13]={{0,4,"dark_sapper",1,1},{2,2,"tainted_wolf",6,.8},{6,3,"gargoyle",2,1.4},
        {9,4,"gargoyle",2,1.4},{12,3,"shadow_archer",4,1.25},{16,2,"tainted_wolf",6,.8},
        {20,3,"gargoyle",2,1.4},{22,4,"gargoyle",2,1.4},{24,3,"dark_sapper",1,1}},
  [15]={{0,1,"brigand",7,1.2},{4,2,"dark_sapper",2,3},{8,3,"tainted_wolf",7,.75},
        {13,4,"gargoyle",2,1.4},{16,1,"gargoyle",2,1.4},{19,2,"shadow_archer",5,1.3},
        {23,3,"dark_sapper",1,1},{26,4,"tainted_wolf",7,.75},{31,1,"tainted_wolf",6,.8}}
 },
 [20] = {
  [4]={{0,6,"grizzly",2,3},{2,1,"bandit",8,.75},{6,4,"trickster",4,1.2},
       {11,6,"shadow_blades",7,.75},{16,1,"crow",7,.65},{21,4,"blackguard",4,1.5}},
  [8]={{0,4,"blackguard",7,1.2},{4,1,"crow",11,.5},{8,5,"shadow_blades",9,.62},
       {13,2,"crow",9,.52},{17,4,"hammercrow",1,1},{19,1,"bandit",9,.63},
       {23,5,"headhunter",2,2},{26,2,"shadow_blades",8,.7},{28,1,"crow",8,.5}},
  [12]={{0,6,"grizzly",2,3},{3,7,"shadow_blades",6,.7},{6,2,"crow_alchemist",1,1},
        {8,4,"red_shadow",1,1},{12,1,"crow",7,.6},{15,5,"headhunter",2,2},
        {19,6,"trickster",4,1.3},{23,7,"grizzly",2,3},{26,2,"hammercrow",1,1},
        {30,4,"shadow_archer",5,1.3}},
  [15]={{0,1,"grizzly",2,3},{3,2,"trickster",4,1.3},{6,5,"grizzly",2,3},
        {9,6,"shadow_blades",7,.75},{13,7,"headhunter",2,2},{17,1,"hammercrow",1,1},
        {19,2,"red_shadow",1,1},{22,5,"shadow_blades",7,.75},{26,6,"crow_alchemist",2,2.5},
        {29,7,"shadow_blades",7,.75},{34,1,"red_shadow",1,1},{36,2,"grizzly",2,3},
        {40,6,"headhunter",3,2}}
 },
 [23] = {
  [5]={{0,1,"twilight_dasher",5,1},{4,3,"twilight_shredder",7,.72},{8,4,"twilight_scourger",1,1},
       {11,6,"twilight_avenger",1,1},{14,7,"twilight_harasser",4,1.6},{19,1,"twilight_darkwing",4,1.3},
       {24,4,"twilight_shredder",6,.8},{28,6,"twilight_harasser",3,1.5}},
  [8]={{0,1,"twilight_darkwing",5,1.3},{4,2,"assassin_mantis",1,1},{8,4,"twilight_harasser",4,1.4},
       {12,6,"twilight_avenger",1,1},{16,7,"twilight_scourger",1,1},{19,8,"twilight_harasser",4,1.4},
       {23,1,"twilight_dasher",5,1},{27,2,"twilight_shredder",6,.8}},
  [12]={{0,4,"twilight_dasher",4,.9},{3,6,"twilight_dasher",4,.9},{6,7,"twilight_dasher",4,.9},
        {10,1,"assassin_mantis",1,1},{13,2,"twilight_avenger",1,1},{17,4,"twilight_harasser",4,1.4},
        {21,6,"twilight_elite",3,2},{25,7,"twilight_harasser",4,1.5},{28,1,"twilight_darkwing",4,1.25}},
  [15]={{0,1,"twilight_dasher",5,1},{4,4,"twilight_elite",3,1.9},{8,5,"twilight_harasser",4,1.6},
        {12,6,"assassin_mantis",2,3},{16,7,"twilight_dasher",4,1},{20,1,"twilight_scourger",1,1},
        {23,4,"twilight_avenger",2,2.5},{27,5,"twilight_elite",3,1.9},{31,6,"twilight_scourger",1,1},
        {34,7,"twilight_elite",3,1.9},{37,1,"twilight_darkwing",4,1.2}}
 }
}

local function copy(t)
 local out={}
 for k,v in pairs(t) do out[k]=v end
 return out
end

local function timeline(packets, known, active)
 local events, keys = {}, {}
 for _,p in ipairs(packets) do
  local pi, enemy = p[2], "enemy_"..p[3]
  assert(active[pi] and known[pi][enemy], "unsupported route "..pi.."/"..enemy)
  for n=0,p[4]-1 do
   local frame=math.floor((p[1]+n*p[5])*FPS+.5)
   if not events[frame] then events[frame]={}; keys[#keys+1]=frame end
   local list=events[frame]
   list[#list+1]={enemy=enemy,pi=pi,spi="*"}
  end
 end
 table.sort(keys)
 local rows, prev = {}, 0
 for _,frame in ipairs(keys) do
  rows[#rows+1]={name="spawn",wait_time=(frame-prev)/FPS,spawns=events[frame]}
  prev=frame
 end
 return rows
end

-- Shift small packets within an existing run, preserving every scripted event time.
-- Alternate pincer and relief instead of speeding up every individual spawn.
local function cadence(rows,index,wave)
 if wave<3 or index==13 or index==12 or index==21 or index==10 then return end
 local length=3+(index+wave)%3
 local i=1
 while i<=#rows do
  local last=i+length-1
  local ok=last<=#rows
  if ok then
   for j=i,last do
    local c=rows[j]
    if c.name~="spawn" or not c.wait_time or c.wait_time<=.2 or c.wait_time>5 then ok=false break end
   end
  end
  if ok then
   local saved=0
   local bunch=(index+wave)%2==0
   local rest=bunch and last or i
   for j=i,last do
    if j~=rest then
     local shift=math.min(.42,rows[j].wait_time*.24)
     rows[j].wait_time=rows[j].wait_time-shift
     saved=saved+shift
    end
   end
   rows[rest].wait_time=rows[rest].wait_time+saved
   i=last+1
  else i=i+1 end
 end
end
M.cadence=cadence
local function transform(input,idx,alternate)
 local profile=profiles[idx]
 local turns=alternate and raids[idx]
 local out,known={},{}
 local w,added,replaced=0,0,0
 local i=1
 while i<=#input do
  local cmd=input[i]
  out[#out+1]=cmd
  i=i+1
  if cmd.name=="manual_wave" then
   -- All later commands belong to scripted sequences. Their stored indices are immutable.
   assert(replaced==0,"manual wave in alternate map")
   while i<=#input do out[#out+1]=input[i]; i=i+1 end
  elseif cmd.name=="wave" then
   w=w+1
   local scale=1-0.06*assert(tonumber(profile[1]:sub(w,w)),"unexpected wave count")
   local routes,rows={},{}
   local packet=turns and turns[w]
   while i<=#input and input[i].name~="wave" and input[i].name~="manual_wave" do
    local c=input[i]
    if c.name=="spawn" then
     local seen={}
     c=copy(c)
     c.spawns=copy(c.spawns)
     c.wait_time=c.wait_time*scale
     for _,s in ipairs(c.spawns) do
      local pi=s.pi
      known[pi]=known[pi] or {}
      known[pi][s.enemy]=true
      routes[pi]=routes[pi] or {}
      if not seen[pi] then
       local lane=routes[pi]
       lane[#lane+1]=c
       seen[pi]=true
      end
     end
    elseif packet then
     error("scripted row in replacement wave "..w)
    end
    rows[#rows+1]=c
    i=i+1
   end
   if packet then
    rows=timeline(packet,known,routes)
    replaced=replaced+1
   else
    for _,p in ipairs(profile[2]) do
     if p[1]==w then
      local pi,enemy=p[2],"enemy_"..p[3]
      local lane=routes[pi]
      assert(lane and known[pi][enemy],"wave "..w.." unsupported escort "..pi.."/"..enemy)
      local start=1+math.floor((#lane-1)*p[5])
      local count=math.min(p[4],#lane-start+1)
      for j=0,count-1 do
       local row=lane[start+math.floor(j*(#lane-start+1)/count)]
       local list=row.spawns
       list[#list+1]={enemy=enemy,pi=pi,spi="*"}
       added=added+1
      end
     end
    end
   end
   cadence(rows,idx,w)
   for _,row in ipairs(rows) do out[#out+1]=row end
  end
 end
 assert(w==#profile[1],"campaign size changed")
 return out,added,replaced
end

function M.install(R)
 local W=require("wave_db")
 if W._remaster_director then return end
 local original=W.load
 W.load=function(self,name,mode,...)
  local format=original(self,name,mode,...)
  local idx=tonumber(name:match("^level(%d+)$"))
  if format=="tsv" and mode==GAME_MODE_CAMPAIGN and profiles[idx] and not (R.frontier and (idx==3 or idx==6)) then
   local ok,cmds,n,replaced=pcall(transform,self.db_cmds,idx,R.mission)
   if ok then
    self.db_cmds=cmds
    R.log(("waves %s +%d escorts, %d custom waves"):format(name,n,replaced))
   else
    R.log("waves fallback "..name.." "..tostring(cmds))
   end
  end
  return format
 end
 W._remaster_director=true
end
local high={[1]=true,[2]=true,[3]=true,[9]=true,[10]=true,[15]=true}
local tight={[5]=true,[6]=true,[7]=true,[8]=true,[11]=true,[12]=true,[13]=true,[19]=true,[21]=true,[23]=true,[24]=true}
local pressure={{0,1,2,3},{1,3,5,7},{2,5,8,11},{3,6,10,14}}
-- Only the 22 clean finishes in the first tier-four batch get a tougher light screen.
local vanguard={[1]=true,[2]=true,[3]=true,[4]=true,[5]=true,[6]=true,[9]=true,
 [14]=true,[15]=true,[17]=true,[18]=true,[19]=true,[20]=true,[22]=true}
function M.percent(mode,id,d)
 if mode=="base" or not profiles[id] then return 0 end
 local alt=mode=="mission" and missions[id] or mode=="frontier" and (id==3 or id==6)
 local base=pressure[alt and 4 or tight[id] and 1 or high[id] and 3 or 2][d] or 0
 if not alt and id==13 then return base+(d==1 and 2 or 0) end
 if not alt and tight[id] then return base+(({2,2,2,0})[d] or 0) end
 return base+(({2,2,3,3})[d] or 0)
end
function M.reserve(hp,pct,screen)
 if hp<10 or hp>1500 then return 0 end
 if screen and hp<=250 then pct=pct+16 end
 return math.floor(hp*pct/100+.5)
end
function M.screen(mode,id,d)
 if d~=4 or mode=="base" then return false end
 if mode=="mission" and missions[id] then return id~=23 end
 if mode=="frontier" and (id==3 or id==6) then return true end
 return vanguard[id] or false
end
function M.start(R,game)
 local s=game.store
 local mode=R.frontier and "frontier" or R.mission and "mission" or "campaign"
 R.pressure=s.level_mode==GAME_MODE_CAMPAIGN and M.percent(mode,s.level_idx,s.level_difficulty) or 0
 R.screen=s.level_mode==GAME_MODE_CAMPAIGN and M.screen(mode,s.level_idx,s.level_difficulty)
 R.reinforced=0
end
function M.spawn(R,e)
 if e._expReserve or R.pressure==0 or not e.nav_path or e.hero or e.soldier or e.boss or e.enemy.boss then return end
 local h=e.health
 if not h or h.dead or not h.hp_max or not h.hp or h.hp<=0 then return end
 e._expReserve=true
 local bonus=M.reserve(h.hp_max,R.pressure,R.screen)
 if bonus>0 then
  h.hp=h.hp+math.floor(bonus*h.hp/h.hp_max)
  h.hp_max=h.hp_max+bonus
  R.reinforced=R.reinforced+1
 end
end
return M

end)()

R.pack.roads=(function()
-- Frontier. Coordinates are in game units, +Y north. No filesystem writes.
local M={}
local function v(x,y) return {x=x,y=y} end
local function length(x,y) return math.sqrt(x*x+y*y) end
local function point(a,b,t) return v(a.x+(b.x-a.x)*t,a.y+(b.y-a.y)*t) end
local function points(source)
 local result={}
 for i=1,#source,2 do result[#result+1]=v(source[i],source[i+1]) end
 return result
end

-- Round the polyline with local quadratic arcs; resample at uniform arc length.
local function smooth(list)
 local raw=points(list)
 local track={raw[1]}
 for j=2,#raw-1 do
  local a,b,c=raw[j-1],raw[j],raw[j+1]
  local from=point(b,a,.39)
  local to=point(b,c,.39)
  for k=0,20 do
   local t=k/20
   track[#track+1]=point(point(from,b,t),point(b,to,t),t)
  end
 end
 track[#track+1]=raw[#raw]
 local nodes={track[1]}
 local step=7.5
 local remaining=step
 for j=2,#track do
  local a,b=track[j-1],track[j]
  local d=length(b.x-a.x,b.y-a.y)
  while d>=remaining do
   a=point(a,b,remaining/d)
   nodes[#nodes+1]=a
   d=d-remaining
   remaining=step
  end
  remaining=remaining-d
 end
 return nodes
end

local designs={
 [3]={
  title="Монетный двор",roadWidth=60,
  -- West, north and east gates. The three columns all enter the south vault.
  entries=points({12,566, 510,675, 1012,553}),
  angles={math.pi,math.pi/2,0},
  exits=points({512,116,512,116,512,116}),
  spawn=points({512,178, 512,225, 414,212, 609,212}),
  routes={
   {-270,566, 15,566, 265,566, 284,421, 76,391, 59,220, 296,201, 512,210, 512,98, 512,-140},
   {510,932, 510,640, 666,581, 644,455, 396,389, 389,299, 512,210, 512,98, 512,-140},
   {1294,553, 973,553, 798,552, 752,415, 964,382, 974,245, 746,199, 512,210, 512,98, 512,-140}
  },
  holders=points({105,493, 228,337, 128,285, 277,132, 320,316, 361,523, 456,595,
                  502,495, 553,350, 434,134, 595,133, 677,297, 692,421, 849,313, 914,473, 805,133})
 },
 [6]={
  title="Синий разлом",roadWidth=56,
  entries=points({6,530, 1008,286, 735,682}),
  angles={math.pi,0,math.pi/2},
  exits=points({941,528,79,210,79,210}),
  spawn=points({849,528, 153,210, 520,367, 458,350}),
  routes={
   {-270,530, 195,530, 213,647, 435,631, 427,375, 619,350, 629,532, 882,528, 1294,528},
   {1294,286, 864,286, 787,151, 538,145, 535,352, 310,372, 299,210, -270,210},
   {735,932, 735,658, 890,607, 882,403, 679,397, 577,275, 339,286, 297,210, -270,210}
  },
  holders=points({120,448, 181,280, 277,545, 337,450, 338,159, 503,547, 535,442,
                  453,212, 616,217, 707,310, 701,464, 707,607, 823,326, 921,205})
 }
}
-- The pass reuses the loaded terrain set for stage 3. Two exits force a choice
-- between sharing the high junction and defending the two long return loops.
local pass={
 title="Янтарный перевал",roadWidth=57,pass=true,
 entries=points({12,600, 512,674, 1012,600}),
 angles={math.pi,math.pi/2,0},
 exits=points({776,90,248,90,248,90}),
 spawn=points({234,173,786,163,512,414,466,417}),
 routes={
  {-270,600, 142,600, 165,420, 510,415, 827,409, 950,291, 911,205, 776,205, 776,-145},
  {512,935, 512,616, 353,591, 349,465, 506,417, 541,273, 473,209, 250,210, 248,-145},
  {1294,600, 838,600, 822,410, 505,417, 178,421, 76,277, 106,207, 248,210, 248,-145}
 },
 holders=points({84,505, 246,526, 311,354, 427,515, 590,562, 682,352, 744,506, 946,506,
                 195,323, 170,139, 334,138, 426,295, 602,205, 701,135, 846,310, 889,134})
}
for _,d in ipairs({designs[3],designs[6],pass}) do
 d.width,d.height,d.center=1408,864,v(512,384)
 d.paths={}
 for i,coords in ipairs(d.routes) do d.paths[i]=smooth(coords) end
end
function M.data(id) return designs[id] end

local function make_paths(d)
 local db={paths={},active={},connections={},curves={}}
 for pi,road in ipairs(d.paths) do
  local paths={{},{},{}}
  db.paths[pi],db.active[pi]=paths,true
  for i,node in ipairs(road) do
   local a,b=road[math.max(1,i-1)],road[math.min(#road,i+1)]
   local dx,dy=b.x-a.x,b.y-a.y
   local factor=18/length(dx,dy)
   paths[1][i]=v(node.x,node.y)
   paths[2][i]=v(node.x-dy*factor,node.y+dx*factor)
   paths[3][i]=v(node.x+dy*factor,node.y-dx*factor)
  end
 end
 return db
end

-- Cell centers are 16 world units apart. Walkable shoulder covers both lateral tracks.
local function make_grid(d)
 local ox,oy=-192,-48
 local grid={}
 for x=1,88 do
  local col={}
  for y=1,54 do col[y]=bit.bor(TERRAIN_LAND,TERRAIN_NOWALK) end
  grid[x]=col
 end
 for _,path in ipairs(d.paths) do
  for _,node in ipairs(path) do
   local cx=math.max(1,math.min(88,math.floor((node.x-ox)/16)+1))
   local cy=math.max(1,math.min(54,math.floor((node.y-oy)/16)+1))
   for x=math.max(1,cx-3),math.min(88,cx+3) do
    for y=math.max(1,cy-3),math.min(54,cy+3) do
     local dx,dy=math.max(ox+8,math.min(ox+1400,node.x))-(ox+16*x-8),
                 math.max(oy+8,math.min(oy+856,node.y))-(oy+16*y-8)
     if dx*dx+dy*dy<=38*38 then grid[x][y]=TERRAIN_LAND end
    end
   end
  end
 end
 return {grid=grid,ox=ox,oy=oy}
end

local function closest(d,spot)
 local best,dist
 for _,path in ipairs(d.paths) do
  for _,node in ipairs(path) do
   local r=length(node.x-spot.x,node.y-spot.y)
   if not dist or r<dist then dist=r;best=node end
  end
 end
 return v(best.x,best.y)
end

-- Direction IDs are right, up, left and down, as in the game's controller menu.
local function navigation(holders)
 local nav={}
 for i,a in ipairs(holders) do
  local best={}
  nav[i]={}
  for j,b in ipairs(holders) do
   if i~=j then
    local x,y=b.x-a.x,b.y-a.y
    local scores={x,y,-x,-y}
    for k,delta in ipairs(scores) do
     if delta>0 and delta>=.52*length(x,y) then
      local score=(x*x+y*y)/delta
      if not best[k] or best[k]>score then best[k]=score;nav[i][k]=j end
     end
    end
   end
  end
 end
 return nav
end

local function build_data(id,level)
 local d=designs[id]
 local list={}
 for _,e in ipairs(level.entities_list) do
  if e.template=="decal_background" or e.template=="controller_show_buy_available" or e.template=="background_sounds_kr5" then
   list[#list+1]=e
  end
 end
 level.entities_list=list
 level.nav_mesh=navigation(d.holders)
 level.invalid_path_ranges={}
 level.custom_spawn_pos={}
 level.custom_start_pos={zoom=1,pos=v(512,384)}
 for i,p in ipairs(d.spawn) do level.custom_spawn_pos[i]={pos=v(p.x,p.y)} end
 level.max_upgrade_level=6
 level.locked_towers={}
 local faction=id==3 and "T3" or "T2"
 -- T1 and T3 both register crowcaller and shadow archer animations.
 -- Replace the faction group instead of mixing animation namespaces.
 for k,group in ipairs(level.required_textures) do
  if group=="go_enemies_T1" then level.required_textures[k]="go_enemies_"..faction end
 end
 for k,group in ipairs(level.required_sounds) do
  if group=="enemies_T1" then level.required_sounds[k]="enemies_"..faction end
 end
 level.required_sounds[#level.required_sounds+1]=id==3 and "terrain_3_common" or "terrain_2_common"
 for i,p in ipairs(d.holders) do
  list[#list+1]={template=id==6 and "tower_holder_terrain_2_2" or "tower_holder_terrain_1_1",pos=v(p.x,p.y),
   ["tower.holder_id"]=i,["ui.nav_mesh_id"]=i,["tower.terrain_style"]=id==6 and 7 or 1,
   ["tower.default_rally_pos"]=closest(d,p),["editor.game_mode"]=0}
 end
 local seen={}
 for i,pos in ipairs(d.entries) do
  list[#list+1]={template="editor_wave_flag",pos=v(pos.x,pos.y),
    ["editor.path_id"]=i,["editor.len"]=130,["editor.r"]=d.angles[i]}
  local exit=d.exits[i]
  local key=exit.x.."/"..exit.y
  if not seen[key] then
   seen[key]=true
   list[#list+1]={template="decal_defend_point5",pos=v(exit.x,exit.y),
    ["editor.alpha"]=10,["editor.flip"]=0,["editor.exit_id"]=1,
    ["editor.orientation"]=id==3 and 3 or (i==1 and 2 or 4)}
   for _,sign in ipairs({-1,1}) do
    list[#list+1]={template="decal_defense_flag5",["editor.tag"]=0,["editor.flip"]=0,
     pos=v(exit.x+(id==3 and sign*61 or 0),exit.y+(id==3 and 0 or sign*61))}
   end
  end
 end
 return level
end

-- Each formation is {second, road, enemy, count, spawn interval}.
-- The side columns take longer to reach the vault. Center reinforcements leave later.
local K,B,A,W,S,H,G,D="dark_knight","brigand","shadow_archer","tainted_wolf","dark_sapper","dark_disciple","gargoyle","dark_slayer"
local T,C,F,P,L,I,U="troll_warrior","troll_champion","troll_glider","troll_pathfinder","frost_baiter","frost_icecaller","troll_crusher"
local waves={
 [3]={
  {{0,1,B,5,1.3},{5,3,B,5,1.3},{10,2,K,1},{16,2,B,4,1.45}},
  {{0,3,K,2,3.8},{3,1,B,6,1.2},{8,3,A,4,2},{16,2,B,6,1.2}},
  {{0,1,K,2,3},{0,3,K,2,3},{7,1,B,4,1.5},{7,3,B,4,1.5},{13,2,W,7,.85}},
  {{0,2,A,5,1.5},{5,3,W,6,.95},{9,1,G,4,1.6},{14,3,B,6,1},{19,2,K,2,3}},
  {{0,1,S,1},{2,1,B,6,1.1},{4,3,G,6,1.6},{11,2,A,6,1.5},{18,1,W,7,.9},{22,3,K,2,3}},
  {{0,1,K,3,2.8},{2,3,K,3,2.8},{5,1,A,4,1.4},{7,3,A,4,1.4},{12,2,K,2,3},{15,2,H,1},{20,2,W,6,.8}},
  {{0,3,G,6,1.3},{5,1,W,8,.95},{8,2,S,1},{11,2,B,7,1},{16,1,G,6,1.25},{21,3,A,5,1.5},{26,2,K,2,2}},
  {{0,1,D,1},{2,1,H,1},{5,3,K,3,2.8},{9,3,S,1},{12,1,B,8,.9},{18,2,A,5,1.7},{23,2,W,7,.8}},
  {{0,1,W,8,.85},{1,3,W,8,.85},{8,2,G,6,1.4},{13,1,K,3,3},{15,3,K,3,3},{22,2,H,2,4},{26,2,B,7,1}},
  {{0,3,D,1},{3,1,S,2,5},{6,3,H,1},{8,1,B,8,1.1},{14,2,K,3,3},{18,3,A,6,1.5},{23,1,G,6,1.25},{27,2,W,6,.9}},
  {{0,1,K,4,2.5},{0,3,K,4,2.5},{6,1,H,1},{6,3,H,1},{9,2,A,7,1.4},{14,1,G,6,1},{16,3,G,6,1},{23,2,W,9,.85},{29,2,S,1}},
  {{0,1,K,4,2.4},{0,3,K,4,2.4},{4,1,A,5,1.6},{4,3,A,5,1.6},{9,2,K,3,2.5},
   {19,2,D,1},{22,2,H,2,4},{25,1,W,8,.85},{27,3,W,8,.85},{31,2,A,5,1.6},{36,1,K,2,2.6},{36,3,K,2,2.6}}
 },
 [6]={
  {{0,1,T,7,1.3},{6,2,T,7,1.3},{14,3,T,6,1.3}},
  {{0,2,C,2,3.4},{4,2,T,7,1.2},{9,1,T,7,1.2},{15,3,F,5,1.4}},
  {{0,1,P,3,2},{4,2,T,9,1},{9,3,F,7,1.3},{14,1,C,2,3},{18,1,T,6,1.1}},
  {{0,3,C,3,3.5},{2,3,"troll_chieftain",1},{3,1,T,8,1.2},{9,2,L,4,2},{14,3,T,7,1.1},{18,1,F,6,1.5}},
  {{0,1,I,1},{2,1,T,10,1},{5,2,P,4,1.9},{8,3,"troll_chieftain",1},{11,3,C,3,2.7},{15,2,T,8,1.1},{22,3,F,7,1.3}},
  {{0,2,U,1},{3,3,T,9,1},{6,1,F,7,1.2},{11,2,L,4,2},{16,1,C,3,3},{21,3,P,4,2}},
  {{0,1,T,9,1},{0,2,T,9,1},{5,3,I,1},{8,3,C,3,3},{12,1,"troll_chieftain",1},{13,2,F,7,1.1},{17,1,F,7,1.1},{22,3,T,9,1}},
  {{0,1,U,1},{1,2,C,3,3},{5,1,I,1},{8,3,L,5,1.8},{14,2,T,10,1},{19,1,P,4,1.8},{23,3,F,8,1.2}},
  {{0,3,F,8,1.2},{1,1,"troll_chieftain",1},{3,1,C,4,2.5},{5,2,C,4,2.5},{12,3,P,5,1.65},{16,1,T,10,.9},{18,2,T,10,.9},{24,3,I,1}},
  {{0,1,I,1},{1,3,U,1},{4,1,T,10,1},{7,2,F,8,1.2},{13,3,L,5,1.7},{18,2,I,1},{21,2,C,4,2.5},{25,1,F,8,1.2}},
  {{0,1,U,1},{0,2,U,1},{7,3,"frost_brute",1},{5,1,T,9,.95},{5,2,T,9,.95},{11,3,F,10,1.2},{17,3,I,1},{19,1,P,4,1.8},{21,2,L,5,1.65},{26,3,C,4,2.7}},
  {{0,3,C,4,2.6},{3,1,T,10,.9},{3,2,T,10,.9},{7,3,I,1},{8,1,"troll_chieftain",1},{11,1,F,8,1.2},{13,2,F,8,1.2},{18,3,U,1},
   {21,2,I,1},{23,1,C,4,2.7},{26,2,P,5,1.8},{31,3,T,10,.8},{35,1,L,5,1.7}}
 }
}

local passWaves={
 {{0,1,B,7,1.3},{4,3,B,7,1.2},{10,2,K,2,3.8}},
 {{0,3,K,2,4},{3,2,W,6,1},{11,1,A,4,1.6},{17,1,B,6,1}},
 {{0,1,G,6,1.3},{6,2,K,3,2.4},{9,3,W,8,1},{18,2,B,5,1.3}},
 {{0,1,K,3,2.6},{2,3,K,3,2.6},{9,1,A,4,1.4},{9,3,A,4,1.4},{19,2,S,1}},
 {{0,2,H,1},{1,2,B,9,.95},{4,3,G,7,1.4},{9,1,S,1},{14,1,W,7,.95},{20,3,K,2,2}},
 {{0,1,D,1},{4,2,A,6,1.5},{9,2,K,4,2.6},{17,3,W,9,.94},{21,1,B,7,.9}},
 {{0,3,S,2,5},{2,1,B,10,1},{6,2,G,7,1.4},{11,3,H,1},{12,3,K,4,2},{19,1,A,6,1.7}},
 {{0,1,H,2,5},{0,1,K,4,2},{5,2,W,9,.8},{5,3,W,9,.8},{17,3,D,1},{23,2,A,5,1.3}},
 {{0,3,G,8,1.2},{0,1,G,8,1.2},{8,2,S,2,4},{13,1,K,4,2},{19,3,A,6,1.2},{23,2,B,8,.95}},
 {{0,1,D,1},{1,3,D,1},{5,1,H,1},{7,3,H,1},{10,2,K,4,2},{18,1,W,7,.85},{19,3,W,7,.85}},
 {{0,2,S,2,4},{2,3,A,7,1.35},{4,1,G,9,1.15},{9,1,K,4,2},{15,3,K,4,2},{19,2,H,1},{22,2,W,10,.88}},
 {{0,1,K,5,2.4},{2,3,K,4,2.7},{6,2,A,6,1.5},{10,1,S,2,5},{13,3,G,7,1.3},{19,2,D,1},{23,1,W,8,.85},{27,3,B,9,1}}
}
local mint,mintWaves=designs[3],waves[3]
function M.select_pass(enabled)
 designs[3]=enabled and pass or mint
 waves[3]=enabled and passWaves or mintWaves
end
local function make_source(id)
 local lines={
  "\tcolumn_names\t\t\t\tinc\t1:*\t2:*\t3:*",
  "\tdescription\tFrontier",
  "\tlives\t20", "\tgold\t"..(designs[id].pass and 1820 or id==3 and 1700 or 1050),
  "\tgems\t150", "\tenemy_prefix\tenemy_", "\tdefault_increment\t1", "\tdefault_interval\t20"
 }
 for w,groups in ipairs(waves[id]) do
  lines[#lines+1]="\twave\t\t"..w.."\t\t"..(w==1 and -1 or w==12 and 25 or 18)
  local events={}
  for k,g in ipairs(groups) do
   for n=0,g[4]-1 do
    events[#events+1]={t=math.floor(100*(g[1]+n*(g[5] or 1))+.5),pi=g[2],unit=g[3],seq=k}
   end
  end
  table.sort(events,function(a,b) return a.t<b.t or a.t==b.t and a.seq<b.seq end)
  local prev=0
  for _,e in ipairs(events) do
   lines[#lines+1]="\t\t\t\t\t"..tostring((e.t-prev)/100)..string.rep("\t",e.pi)..e.unit
   prev=e.t
  end
 end
 return table.concat(lines,"\n").."\n"
end

function M.install(R)
 if not R.frontier then return end
 M.select_pass(R.pass)
 local LU=require("level_utils")
 if LU._frontier then return end
 local W=require("wave_db")
 local old_data,old_load,old_waves=LU.load_data,love.filesystem.load,W.load
 local active
 LU.load_data=function(store,...)
  local base=old_data(store,...)
  local id=tonumber(store.level_name:match("^level(%d+)$"))
  active=store.level_mode==GAME_MODE_CAMPAIGN and designs[id] and id or nil
  if active then
   R.log("frontier geometry "..store.level_name)
   return build_data(active,base)
  end
  return base
 end
 love.filesystem.load=function(filename,...)
  if active and type(filename)=="string" then
   local target=KR_PATH_GAME.."/data/levels/"..string.format("level%02d_",active)
   local d=designs[active]
   if filename==target.."grid.lua" then return function() return make_grid(d) end end
   if filename==target.."paths.lua" then return function() return make_paths(d) end end
  end
  return old_load(filename,...)
 end
 W.load=function(self,name,mode,source,...)
  local id=tonumber(name:match("^level(%d+)$"))
  if designs[id] and mode==GAME_MODE_CAMPAIGN then
   R.log("frontier 12 waves "..name)
   return old_waves(self,name,mode,make_source(id),...)
  end
  return old_waves(self,name,mode,source,...)
 end
 LU._frontier=true
end
return M

end)()

R.pack.land=(function()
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

end)()

R.pack.trace=(function()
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

end)()

R.pack.line=(function()
-- The primary opponent remains owned by the native knight controller.
-- The extra opponent uses the normal enemy blocker list, so it can also
-- attack the knight. Never lend a blocker to flying or unblockable units.
local M={}
local band=require("bit").band
local function release(e,f)
    local list=f.enemy and f.enemy.blockers
    if list then
        for i=#list,1,-1 do
            if list[i]==e.id then table.remove(list,i) end
        end
    end
end
local function alive(e)
    return e and e.pos and e.health and not e.pending_removal and not e.health.dead and e.health.hp>0
end
local function free(e)
    return alive(e) and not (e.unit and e.unit.is_stunned)
        and not e.in_cinematic and not (e.render and e.render.hidden)
end
local function blockable(f)
    local en=f.enemy
    local v=f.vis or {}
    return en and en.blockers and en.can_be_blocked~=false and en.max_blockers~=0
        and not f.health.ignore_damage and not f.health.invulnerable
        and band(v.flags or 0,F_FLYING or 0)==0 and band(v.flags or 0,F_CLIFF or 0)==0
        and band(v.bans or 0,F_BLOCK or 0)==0 and free(f)
end
local function gap(e,f)
    return (e.pos.x-f.pos.x)^2+((e.pos.y-f.pos.y)/.7)^2
end
local function knight(e,units)
    local t=e.soldier and units[e.soldier.tower_id]
    if not (t and t.tower and t.tower.type=="knights" and t.tower.level==4)
        and e.template_name~="soldier_knights_lvl4" then return end
    local u=e.powers and e.powers.ultimate
    local a=e.timed_attacks and e.timed_attacks.list and e.timed_attacks.list[2]
    -- Only a learned ultimate enables the second engagement.
    if not (u and (u.level or 0)>0) then return end
    if a then a.disabled,a.hp_trigger=true,-1 end
    local main=units[e.soldier.target_id]
    if not free(e) or not main or not main.enemy or not alive(main)
        or e.nav_rally and e.nav_rally.new or e.motion and e.motion.arrived==false
        or t and (t.pending_removal or t.tower.sell or t.tower.destroy)
        or gap(e,main)>64^2 then return end
    return main
end
function M.start(R)
    R.pairs2,R.nextPair={},0
    local U=package.loaded.utils
    if U and U.unblock_all and U.unblock_all~=M.clear then
        local native=U.unblock_all
        M.clear=function(st,f,...)
            if R.battle==st and f and f._secondKnight then
                local k=f._secondKnight
                release(k,f)
                f._secondKnight,R.pairs2[k]=nil,nil
            end
            return native(st,f,...)
        end
        U.unblock_all=M.clear
    end
end
function M.tick(R,st)
    local units=st.entities
    for e,f in pairs(R.pairs2) do
        if units[e.id]~=e or units[f.id]~=f or not knight(e,units) or not blockable(f)
            or e.soldier.target_id==f.id or gap(e,f)>48^2 or f.enemy.blockers[1]~=e.id then
            if e.soldier.target_id~=f.id then release(e,f) end
            R.pairs2[e],f._secondKnight=nil,nil
        end
    end
    if st.tick_ts<R.nextPair then return end
    R.nextPair=st.tick_ts+.08
    local knights,foes
    for _,e in pairs(units) do
        if e.soldier and not e.enemy and not R.pairs2[e] and knight(e,units) then
            knights=knights or {}
            knights[#knights+1]=e
        end
    end
    if not knights then return end
    foes={}
    for _,f in pairs(units) do
        if f.enemy and f.enemy.blockers and not next(f.enemy.blockers) and blockable(f) then
            foes[#foes+1]=f
        end
    end
    for _,e in ipairs(knights) do
        local best,dist=nil,35^2
        for _,f in ipairs(foes) do
            if f.id~=e.soldier.target_id and not next(f.enemy.blockers) then
                local d=gap(e,f)
                if d<dist and (not e.nav_grid or not R.pack.lane or R.pack.lane.clear(e,e.pos,f.pos)) then
                    best,dist=f,d
                end
            end
        end
        if best then
            best.enemy.blockers[1]=e.id
            R.pairs2[e],best._secondKnight=best,e
        end
    end
end
return M

end)()

R.pack.fourth=(function()
-- Fourth branches live on the deployed tower. Native power indices, rank
-- progression, pricing and all player data are deliberately left alone.
local M={spec={}}
local min,max,floor=math.min,math.max,math.floor
local band=require("bit").band
local function branch(id,ru,en,cost,power,desc,english)
    local s={ru=ru,en=en,cost=cost,power=power,desc={},english={}}
    for i,n in ipairs(power) do
        s.desc[i]=desc:gsub("#",tostring(n))
        s.english[i]=english:gsub("#",tostring(n))
    end
    M.spec[id]=s
end
branch("archers","Огненные стрелы","Fire Arrows",{120,140,160},{3,6,9},
    "Стрелы поджигают цель на 2 с. Огонь наносит # чистого урона каждые 0,5 с. Попадания продлевают горение.",
    "Arrows burn the target for 2s, dealing # true damage every 0.5s. Further hits refresh the burn.")
branch("ranger","Охотничья метка","Hunter's Mark",{110,130,150},{16,32,48},
    "Стрела метит добычу на 6 с. Цели без метки получают ещё # физического урона.",
    "Arrows mark their prey for 6s. Unmarked foes take # extra physical damage.")
branch("crossbows","Раскол души","Soul Fracture",{140,160,180},{8,16,24},
    "Раз в секунду болт наносит до # чистого урона. Бонус растёт с ранами цели и достигает предела при 50% здоровья.",
    "Once per second, bolts deal up to # extra true damage as the victim loses health. Full force at half health or less.")
branch("sniper","Бронебойная пуля","Armor Piercer",{120,150,180},{22,44,66},
    "Раз в 3 с враг в броне получает ещё # чистого урона. При броне от 50% бонус удваивается.",
    "Once every 3s, hitting an armored foe deals # extra true damage. The bonus doubles against 50% armor or more.")
branch("catapult","Камнепад","Rockfall",{140,170,200},{14,28,42},
    "Раз в 5 с на место удара падают три камня по # физического урона. Все три могут попасть в одного врага.",
    "Every 5s, three rocks rain down near the impact for # physical damage each. A lone enemy can take all three.")
branch("culverine","Рикошет","Bank Shot",{100,125,150},{30,60,90},
    "Раз в 3 с ядро отскакивает за край взрыва и наносит # физического урона дальнему наземному врагу.",
    "Every 3s, a cannonball skips past the blast and deals # physical damage to a distant ground enemy.")
branch("wizard","Цепная молния","Chain Lightning",{140,170,200},{16,32,48},
    "Раз в 4 с молния перескакивает с цели ещё на трёх врагов. Каждый разряд наносит # магического урона.",
    "Every 4s, lightning jumps from the target to up to three more foes, dealing # magic damage per jump.")
branch("forger","Закалка","Tempered Steel",{100,125,150},{9,18,27},
    "Кузнец на 4 с закаляет оружие бойца, который сдерживает цель. Удары бойца наносят ещё # чистого урона раз в секунду.",
    "Tempers the weapon of the ally blocking the target for 4s. Their attacks deal # extra true damage once per second.")
branch("alchemist","Гремучая смесь","Volatile Brew",{125,150,175},{25,50,75},
    "Раз в 3 с алхимик помечает врага на 4 с. Следующий удар союзника взрывает смесь и наносит цели # магического урона.",
    "Every 3s, coats an enemy for 4s. The next allied hit detonates the brew for # magic damage to that target.")
branch("sunray_master","Затмение","Eclipse",{115,135,155},{6,12,18},
    "Раз в 1,5 с вспышка тени наносит ещё # чистого урона. Враги с сопротивлением магии получают вдвое больше.",
    "Every 1.5s, a shadow flash deals # extra true damage. Enemies with magic resistance take twice as much.")
branch("light_priestess","Воздаяние","Retribution",{130,155,180},{18,36,54},
    "Раз в 2 с жрица наносит ещё # магического урона врагу, ранившему союзника за последние 5 с.",
    "Every 2s, the priestess deals # extra magic damage to a foe that wounded an ally in the last 5s.")
branch("tree","Живица","Healing Sap",{110,135,160},{22,44,66},
    "Раз в 3 с живица восстанавливает # здоровья самому раненому союзнику рядом с местом удара.",
    "Every 3s, healing sap restores # health to the most wounded ally near the impact.")
branch("knights","Ответный удар","Riposte",{110,130,150},{6,12,18},
    "Получив урон вблизи, рыцарь отвечает ударом на # физического урона. Каждый рыцарь может ответить раз в 1,5 с.",
    "A knight wounded at close range strikes back for # physical damage. Each knight can riposte once every 1.5s.")
branch("elven_barrack","Парный выстрел","Twin Shot",{110,130,150},{18,36,54},
    "Раз в 2 с лучник с башни поддерживает атаку эльфа. Стрела наносит # физического урона соседнему врагу.",
    "Once every 2s, an elven hit calls a second archer to shoot a nearby foe for # physical damage.")
branch("wildcat","Одинокая добыча","Lone Prey",{100,125,150},{12,24,36},
    "Раз в 1,5 с охотницы наносят ещё # чистого урона, если рядом с жертвой нет других врагов.",
    "Once every 1.5s, the hunters deal # extra true damage if no other enemies are close to their prey.")
branch("owl","Ночной дозор","Night Watch",{130,155,180},{8,16,24},
    "Раз в 1,5 с всадница наносит ещё # чистого урона врагу вне ближнего боя. Летающие враги получают вдвое больше.",
    "Once every 1.5s, a rider deals # extra true damage to an unblocked foe. Flying targets take twice as much.")
branch("miners","Золотая кирка","Golden Pick",{100,120,140},{5,10,15},
    "Раз в секунду кирка наносит ещё # физического урона. Каждая сотня монет в запасе добавляет столько же, до трёх раз.",
    "Once per second, a pick deals # extra physical damage. Each 100 gold in reserve adds that much again, up to three times.")

local function weak() return setmetatable({},{__mode="k"}) end
function M.start(R,st)
    R.fourth={store=st,clock=weak(),marks=weak(),wounds=weak(),steel=weak(),
        brew=weak(),fires={},events={},fx={}}
end
local function active(st,e)
    local t=e and e.tower
    return type(t)=="table" and e._fourth and M.spec[t.type] and M.spec[t.type].power[e._fourth]
        and st.entities[e.id]==e and not e.pending_removal and not t.sell and not t.destroy
        and not t.blocked and not e.enemy and (tonumber(t.level) or 0)>=4
end
local function live(st,e)
    local h=e and e.health
    return h and e.pos and st.entities[e.id]==e and not (h.dead or e.pending_removal or e.in_cinematic)
        and h.hp and h.hp>0 and h.hp_max and h.hp_max>0 and not (e.render and e.render.hidden)
end
local function friend(st,e)
    return live(st,e) and not e.enemy and (e.soldier or e.hero or e.reinforcement or e.summon)
        and not (type(e.hero)=="table" and e.hero.disabled)
end
local function foe(st,e)
    return live(st,e) and e.enemy and not (e.health.ignore_damage or e.health.invulnerable)
end
local function flying(e) return band(e.vis and e.vis.flags or 0,F_FLYING or 0)~=0 end
local function blocked(e)
    local b=type(e.enemy)=="table" and e.enemy.blockers
    return b and next(b)~=nil
end
local function gap(a,b)
    return (a.x-b.x)^2+((a.y-b.y)/.7)^2
end
local function point(a) return {x=a.x,y=a.y} end
-- Native attacks can hit even without a path. Newly selected secondary
-- targets must also be on a valid lane, visible to this kind of attack.
local function eligible(st,e,ground)
    local n,v=e.nav_path,e.vis
    if not (n and n.pi and n.ni and v and foe(st,e)) or ground and flying(e)
        or band(v.bans or 0,ground and F_AREA or F_RANGED or 0)~=0 then return false end
    local path=package.loaded.path_db
    return not (path and path.is_node_valid) or path:is_node_valid(n.pi,n.ni)
end
-- Lazily build a single candidate list per simulation instant, and only
-- after a proc. Never run a full entity scan in the ordinary update loop.
local function other(s,p,range,skip,ground,outer)
    local st=s.store
    if s.scan~=st.tick_ts then
        s.scan,s.enemies=st.tick_ts,{}
        for _,e in pairs(st.entities) do
            if e.enemy and e.pos then s.enemies[#s.enemies+1]=e end
        end
    end
    local best,d2
    for _,e in ipairs(s.enemies) do
        local d=gap(e.pos,p)
        if d<=range^2 and not skip[e] and (not outer or d>outer^2)
            and (not best or (outer and d>d2 or not outer and d<d2) or d==d2 and e.id<best.id)
            and eligible(st,e,ground) then best,d2=e,d end
    end
    return best
end
local function ready(s,key,delay)
    local now=s.store.tick_ts
    if (s.clock[key] or 0)>now+1e-6 then return false end
    s.clock[key]=now+delay
    return true
end
local function flash(s,e,kind,from)
    if #s.fx>=80 then return end
    local o=e.unit and e.unit.hit_offset or {}
    s.fx[#s.fx+1]={at=s.store.tick_ts,kind=kind,from=from and point(from),
        pos={x=e.pos.x+(o.x or 0),y=e.pos.y+(o.y or 12)}}
end
-- Do not append to the damage queue while health or the meter walks it.
local secondary={wizard=true,elven_barrack=true,culverine=true}
local function later(s,t,e,n,dt,from,delay)
    local a=s.events
    a[#a+1]={t=t,e=e,n=n,dt=dt,from=from and point(from),at=s.store.tick_ts+(delay or 0)}
end
local function deal(s,t,e,n,dt,from)
    local st,db=s.store,package.loaded.entity_db
    if not (db and db.create_entity and st.damage_queue and active(st,t) and foe(st,e)) then return end
    local d=db:create_entity("damage")
    d.target_id,d.source_id,d.xp_dest_id=e.id,t.id,t.id
    d.damage_type,d.value,d._fourthBonus=dt,n,true
    st.damage_queue[#st.damage_queue+1]=d
    flash(s,e,t.tower.type,from)
end

local function actor(st,d)
    local src=st.entities[d.source_id]
    if not src or src.enemy or src.soldier or src.hero or src.tower then return src end
    local c=src.bullet or src.modifier or src.aura
    return type(c)=="table" and st.entities[c.source_id] or src
end
local function hurt(s,target,src)
    local st=s.store
    if not (friend(st,target) and foe(st,src)) then return end
    s.wounds[src]=st.tick_ts+5
    local soldier=target.soldier
    local t=type(soldier)=="table" and st.entities[soldier.tower_id]
    if active(st,t) and t.tower.type=="knights" and gap(target.pos,src.pos)<=60^2
        and not flying(src) and ready(s,target,1.5) then
        later(s,t,src,M.spec.knights.power[t._fourth],DAMAGE_PHYSICAL,target.pos)
    end
end
local function assist(s,target,src,t)
    local st=s.store
    local steel=src and s.steel[src]
    if steel and steel.untilTs>=st.tick_ts and active(st,steel.t) and friend(st,src)
        and st.tick_ts>=(steel.next or 0) then
        steel.next=st.tick_ts+1
        later(s,steel.t,target,steel.n,DAMAGE_TRUE,src.pos)
    end
    local brew=s.brew[target]
    if brew and (t and not t.enemy and (t.tower or t.hero) or friend(st,src)) then
        for tower,mix in pairs(brew) do
            if mix.untilTs<st.tick_ts or not active(st,tower) then brew[tower]=nil
            elseif t~=tower then
                later(s,tower,target,mix.n,DAMAGE_MAGICAL)
                brew[tower]=nil
            end
        end
        if not next(brew) then s.brew[target]=nil end
    end
end
local function sap(s,t,e,n)
    local st=s.store
    local best,f
    for _,u in pairs(st.entities) do
        if friend(st,u) and u.health.hp<u.health.hp_max and gap(u.pos,e.pos)<=130^2 then
            local q=u.health.hp/u.health.hp_max
            if not best or q<f or q==f and u.id<best.id then best,f=u,q end
        end
    end
    if best then
        best.health.hp=min(best.health.hp_max,best.health.hp+n)
        flash(s,best,"tree",e.pos)
    else s.clock[t]=st.tick_ts+.4 end
end
local function cast(s,t,e)
    local st=s.store
    local now,k=st.tick_ts,t.tower.type
    local n=M.spec[k].power[t._fourth]
    local h=e.health
    if k=="archers" then
        local fires=s.fires[t] or {}
        s.fires[t]=fires
        local f=fires[e] or {next=now+.5}
        f.untilTs,f.n=now+2,n
        fires[e]=f
    elseif k=="ranger" then
        local marks=s.marks[t] or weak()
        s.marks[t]=marks
        if (marks[e] or 0)<=now then
            marks[e]=now+6
            later(s,t,e,n,DAMAGE_PHYSICAL)
        end
    elseif k=="crossbows" and ready(s,t,1) then
        later(s,t,e,max(1,floor(n*min(1,2*(1-h.hp/h.hp_max))+.5)),DAMAGE_TRUE)
    elseif k=="sniper" and (h.armor or 0)>0 and ready(s,t,3) then
        later(s,t,e,h.armor>=.5 and n*2 or n,DAMAGE_TRUE)
    elseif k=="catapult" and ready(s,t,5) then
        -- Reacquire at each impact around a fixed point, never follow a
        -- fast enemy down the lane. Spread the first three rocks if possible.
        local group={p=point(e.pos),seen={}}
        for i=1,3 do
            later(s,t,nil,n,DAMAGE_PHYSICAL,nil,i*.35)
            s.events[#s.events].rocks=group
        end
    elseif k=="culverine" and ready(s,t,3) then
        local v=other(s,e.pos,145,{[e]=true},true,55)
        if v then later(s,t,v,n,DAMAGE_PHYSICAL,e.pos) else s.clock[t]=now+.25 end
    elseif k=="wizard" and ready(s,t,4) then
        local skip,last={[e]=true},e
        for i=1,3 do
            local v=other(s,last.pos,85,skip)
            if not v then
                if i==1 then s.clock[t]=now+.25 end
                break
            end
            later(s,t,v,n,DAMAGE_MAGICAL,last.pos,(i-1)*.09)
            skip[v],last=true,v
        end
    elseif k=="forger" and blocked(e) then
        local u=st.entities[e.enemy.blockers[1]]
        if friend(st,u) then
            local a=s.steel[u]
            if not a or a.untilTs<now or a.n<=n or not active(st,a.t) then
                s.steel[u]={t=t,n=n,untilTs=now+4,next=a and a.next}
                if not a or a.untilTs<now then flash(s,u,k,e.pos) end
            end
        end
    elseif k=="alchemist" and ready(s,t,3) then
        local brew=s.brew[e] or {}
        s.brew[e]=brew
        brew[t]={n=n,untilTs=now+4}
        flash(s,e,k)
    elseif k=="sunray_master" and ready(s,t,1.5) then
        later(s,t,e,(h.magic_armor or 0)>0 and 2*n or n,DAMAGE_TRUE)
    elseif k=="light_priestess" and (s.wounds[e] or -1)>=now and ready(s,t,2) then
        later(s,t,e,n,DAMAGE_MAGICAL)
    elseif k=="tree" and ready(s,t,3) then
        sap(s,t,e,n)
    elseif k=="elven_barrack" and ready(s,t,2) then
        local v=other(s,e.pos,100,{[e]=true})
        if v then later(s,t,v,n,DAMAGE_PHYSICAL,t.pos) else s.clock[t]=now+.25 end
    elseif k=="wildcat" and ready(s,t,1.5) then
        if not other(s,e.pos,55,{[e]=true}) then later(s,t,e,n,DAMAGE_TRUE)
        else s.clock[t]=now+.3 end
    elseif k=="owl" and not blocked(e) and ready(s,t,1.5) then
        later(s,t,e,flying(e) and 2*n or n,DAMAGE_TRUE)
    elseif k=="miners" and ready(s,t,1) then
        local stacks=min(3,max(0,floor((st.player_gold or 0)/100)))
        later(s,t,e,n*(1+stacks),DAMAGE_PHYSICAL)
    end
end
function M.hit(R,st,d,n,owner)
    local s=R.fourth
    if not s or s.store~=st or st.paused or st.game_over or d._fourthBonus or n<=0 then return end
    local e=st.entities[d.target_id]
    if not e then return end
    local src=actor(st,d)
    if not e.enemy then return hurt(s,e,src) end
    local t=owner or st.entities[d.xp_dest_id] or src
    if t and type(t.soldier)=="table" and not t.hero then t=st.entities[t.soldier.tower_id] or t end
    if not foe(st,e) then
        -- A lethal impact can still scatter rocks or start a chain.
        if not (e.pos and e.health and (e.health.dead or e.health.hp<=0) and active(st,t)) then return end
        local k=t.tower.type
        if k~="catapult" and k~="culverine" and k~="wizard" and k~="tree" and k~="elven_barrack" then return end
    else
        assist(s,e,src,t)
    end
    if active(st,t) then cast(s,t,e) end
end
function M.tick(R,st,dt)
    local s=R.fourth
    if not s or s.store~=st or st.paused or st.game_over then return end
    local now=st.tick_ts
    for i=#s.fx,1,-1 do
        if now-s.fx[i].at>=.4 then
            s.fx[i]=s.fx[#s.fx]
            s.fx[#s.fx]=nil
        end
    end
    for t,fires in pairs(s.fires) do
        if active(st,t) then
            for e,f in pairs(fires) do
                if foe(st,e) then
                    while f.next<=min(now,f.untilTs)+1e-6 do
                        deal(s,t,e,f.n,DAMAGE_TRUE)
                        f.next=f.next+.5
                    end
                else fires[e]=nil end
                if f.next>f.untilTs+1e-6 and now>=f.untilTs then fires[e]=nil end
            end
        end
        if not active(st,t) or not next(fires) then s.fires[t]=nil end
    end
    local left=0
    for i=1,#s.events do
        local a=s.events[i]
        if active(st,a.t) then
            if now+1e-6<a.at then
                left=left+1
                s.events[left]=a
            else
                if a.rocks then
                    local g=a.rocks
                    a.e=other(s,g.p,90,g.seen,true)
                    if not a.e then
                        g.seen={}
                        a.e=other(s,g.p,90,g.seen,true)
                    end
                    if a.e then g.seen[a.e]=true end
                end
                -- A jump can land several ticks after it was selected.
                -- A burrowing or otherwise hidden enemy may have left the lane.
                local k=a.t.tower.type
                if a.e and (not secondary[k] or eligible(st,a.e,k=="culverine")) then
                    deal(s,a.t,a.e,a.n,a.dt,a.from)
                end
            end
        end
    end
    for i=#s.events,left+1,-1 do s.events[i]=nil end
end

-- Transient world feedback. No extra sprite sheets, actors or simulation
-- callbacks. Positions are snapshots so flashes cannot retain removed units.
local ink={
    ranger={165,246,98},crossbows={213,128,255},sniper={255,202,105},
    catapult={218,173,124},culverine={255,152,74},wizard={125,221,255},
    forger={107,238,245},alchemist={179,250,86},sunray_master={197,129,247},
    light_priestess={255,240,129},tree={93,249,148},knights={151,204,255},
    elven_barrack={203,255,162},wildcat={252,119,76},owl={170,189,255},miners={255,212,61},
}
function M.draw(R,game)
    local s,gui=R.fourth,game.game_gui
    if not s or #s.fx==0 or s.store~=game.store or not gui or not gui.g2s
        or gui.gui_hud_hidden or s.store.game_over then return end
    local g=love.graphics
    local z=(game.game_scale or 1)*(game.camera and game.camera.zoom or 1)
    if z<=0 then return end
    for _,v in ipairs(s.fx) do
        local p=(s.store.tick_ts-v.at)/.4
        if p>=0 and p<1 then
            local x,y=gui:g2s(v.pos)
            local k,c,a=v.kind,ink[v.kind],245*(1-p*p)
            local r=(4+7*p)*z
            g.setLineWidth(1.7*z)
            if k=="archers" then
                y=y-9*z*p
                g.setColor(226,66,21,a)
                g.polygon("fill",x-5*z,y,x-5*z,y-8*z,x-2*z,y-6*z,x+z,y-15*z,x+6*z,y-3*z,x+3*z,y+3*z,x-2*z,y+3*z)
                g.setColor(255,215,56,a)
                g.polygon("fill",x-3*z,y+z,x+z,y-8*z,x+3*z,y+z,x,y+3*z)
            else
                g.setColor(c[1],c[2],c[3],a)
                if v.from and p<.58 then
                    local u,w=gui:g2s(v.from)
                    w=w-(k=="elven_barrack" and 36 or 12)*z
                    if k=="wizard" then
                        g.line(u,w,u*.64+x*.36,w*.64+y*.36-6*z,u*.4+x*.6,w*.4+y*.6+5*z,x,y)
                    elseif k=="culverine" then
                        g.line(u,w,(u+x)*.5,(w+y)*.5-16*z,x,y)
                    else g.line(u,w,x,y) end
                end
                if k=="tree" then
                    y=y-p*14*z
                    g.setLineWidth(3*z)
                    g.line(x-5*z,y,x+5*z,y)
                    g.line(x,y-5*z,x,y+5*z)
                elseif k=="wildcat" or k=="knights" then
                    for i=-1,1 do g.line(x-r+i*4*z,y+r,x+r+i*4*z,y-r) end
                elseif k=="catapult" then
                    g.line(x+3*z,y-25*z*(1-p),x,y)
                    g.ellipse("line",x,y,r*1.35,r*.55,12)
                elseif k=="ranger" or k=="sniper" then
                    g.circle("line",x,y,r,16)
                    g.line(x-r-3*z,y,x-r+3*z,y)
                    g.line(x+r-3*z,y,x+r+3*z,y)
                elseif k=="sunray_master" or k=="owl" then
                    g.circle("fill",x,y,r,16)
                    g.setColor(58,30,87,a)
                    g.circle("fill",x-r*.24,y-r*.22,r*.84,16)
                else
                    g.polygon("line",x,y-r,x+r*.65,y,x,y+r,x-r*.65,y)
                    g.setColor(255,253,218,a)
                    g.circle("fill",x,y,2*z,8)
                end
            end
        end
    end
end
return M

end)()

R.pack.crests=(function()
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

end)()

R.pack.wheel=(function()
-- Use the game's own buy confirmation, rank lights, tooltip, gold and sale ledger.
local M={}
local function prices(R)
    R.shopCheck=0
    R.pack.discount.tick(R,R.battle)
end
function M.attach(R,e)
    local t=e.tower
    local spec=t and t.level==4 and R.pack.fourth.spec[t.type]
    if not spec or not e.powers then return end
    local p=e.powers.skill_d
    if not p then
        p={level=0,max_level=3,price={unpack(spec.cost)},changed=false,_comfort=true}
        e.powers.skill_d=p
    end
    if p._comfort then
        e._fourth=p.level>0 and p.level or nil
        p.changed=false
    end
end
local function decorate(R,btn)
    local item=btn.item
    if not item or not item._crest then return end
    local icon=btn.button
    if not icon or not icon.draw or icon._comfortIcon then return end
    local draw=icon.draw
    icon._comfortIcon=true
    function icon:draw(...)
        draw(self,...)
        if self.hidden or not self.size then return end
        local g=love.graphics
        g.push("all")
        g.setShader()
        local ok,err=pcall(R.pack.crests.draw,g,item._crest,self.size.x*.5,self.size.y*.5,
            math.min(self.size.x,self.size.y),btn.click_disabled or btn._disabled)
        g.pop()
        if not ok and not R.failed.crest then R.failed.crest=tostring(err) R.log(err) end
    end
end
local function labels(R,kind,config)
    local s=R.pack.fourth.spec[kind]
    local key="GENESIS_"..kind:upper().."_D_"
    local loc=package.loaded.i18n
    local msgs=loc and loc.msgs
    local tips={}
    for i=1,3 do
        local name,desc=key..i.."_NAME",key..i.."_DESCRIPTION"
        if msgs then
            for lang,m in pairs(msgs) do
                if type(m)=="table" then
                    m[name]=(lang=="ru" and s.ru or s.en).." "..({"I","II","III"})[i]
                    m[desc]=(lang=="ru" and s.desc or s.english)[i]
                    m[key.."NOTE"]=""
                end
            end
        end
        tips[i]={tt_title=name,tt_desc=desc}
    end
    config.tt_list=tips
    config.tt_phrase=key.."NOTE"
end
function M.menu(R,menus,layout)
    if not menus then return end
    local places=layout and layout.tower_menu_button_places
    for kind in pairs(R.pack.fourth.spec) do
        local list=menus[kind] and menus[kind][4]
        if list and list[1] and list[1].action=="upgrade_power" then
            local prior,mode,sell
            for _,item in ipairs(list) do
                if item.action_arg=="skill_d" then prior=item end
                if item.action=="tw_change_mode" then mode=item end
                if item.action=="tw_sell" then sell=item end
            end
            if prior then
                if prior._crest then labels(R,kind,prior) end
            elseif not mode or places then
                if mode then
                    -- Split the bottom pair on wheels that already use the left notch.
                    local base=places[9]
                    for i,x in ipairs({-33,33}) do
                        local id=19+i
                        if not places[id] then
                            places[id]=require("klua.vector").v(x,base.y+5)
                            local hit=layout.tower_menu_buttons_hit_rect_factors
                            if hit then hit[id]=hit[i==1 and 13 or 9] end
                        end
                    end
                    mode.place=20
                    if sell then sell.place=21 end
                end
                local d={place=13,action="upgrade_power",action_arg="skill_d",_crest=kind,
                    image=list[1].image,check=list[1].check,halo=list[1].halo,sounds=list[1].sounds}
                labels(R,kind,d)
                list[#list+1]=d
            end
        end
    end
end
function M.start(R,game)
    local g=game.game_gui
    local menus=package.loaded["data.tower_menus_data"] or g.tower_menus
    local layout=package.loaded["data.game_gui_data"] or g.game_gui_data
    local btn=rawget(_G,"TowerMenuButton")
    if not (btn and btn.initialize and menus) then return end
    local menu=rawget(_G,"TowerMenu")
    if menu and menu.show and not menu._comfortShow then
        local native=menu.show
        menu._comfortShow=true
        function menu:show(e,...)
            if type(e)=="table" and e.tower then M.attach(R,e) end
            if R.battle then prices(R) end
            return native(self,e,...)
        end
    end
    if not btn._comfortWheel then
        local init,confirm=btn.initialize,btn.confirm
        btn._comfortWheel=true
        function btn:initialize(...)
            init(self,...)
            decorate(R,self)
        end
        function btn:confirm(...)
            if not (self.item and self.item._crest) then return confirm(self,...) end
            local e=self.entity
            if not e or R.battle.entities[e.id]~=e or e.tower.sell or e.pending_removal then return end
            prices(R)
            local p=e.powers.skill_d
            if not p or not p._comfort or p.level>=3 or R.battle.player_gold<p.price[p.level+1] then return end
            local old=p.level
            local result=confirm(self,...)
            if p.level~=old then
                M.attach(R,e)
                prices(R)
                R.pack.trace.event(R,e,"fourth-upgrade",nil,e.tower.type.." rank="..p.level)
            end
            return result
        end
    end
    M.menu(R,menus,layout)
    if g.tower_menus and g.tower_menus~=menus then M.menu(R,g.tower_menus,layout) end
    prices(R)
end
return M

end)()

R.pack.loadout=(function()
-- Keep four entries in the native power room. The fourth action uses
-- the engine's existing point-selection state only while it is armed.
local M={}
local function copy(t,seen)
    if type(t)~="table" then return t end
    seen=seen or {}
    if seen[t] then return seen[t] end
    local out={}
    seen[t]=out
    for k,v in pairs(t) do out[k]=copy(v,seen) end
    return setmetatable(out,getmetatable(t))
end
local function normal(st)
    return st and st.level_mode==(GAME_MODE_CAMPAIGN or 1)
        and not (st.level and st.level.no_powers)
end
local function expand(node,room,st)
    if not (node and node.children) then return end
    local list=node.children
    if room and node.id=="group_power_selected" or not room and node.id=="powers_view" then
        local prefix=room and "button_selected_power_0" or "power_button_"
        local a,b,c
        for _,view in ipairs(list) do
            if view.id==prefix.."4" then return true end
            if view.id==prefix.."1" then a=view
            elseif view.id==prefix.."2" then b=view
            elseif view.id==prefix.."3" then c=view end
        end
        if not (a and b and c and c.pos) then return end
        local d=copy(c)
        d.id=prefix.."4"
        if room then
            if math.abs(a.pos.y-c.pos.y)>30 then
                -- Desktop: two aligned rows inside the equipped-spell frame.
                c.pos.x,d.pos.x=a.pos.x,b.pos.x
            else
                local mid=b.pos.x
                for i,v in ipairs({a,b,c,d}) do
                    v.pos.x=mid+(i-2.5)*94
                    v.scale=v.scale or {x=1,y=1}
                    v.scale.x,v.scale.y=v.scale.x*.86,v.scale.y*.86
                end
            end
        else
            if not normal(st) or not (st.selected_powers and st.selected_powers[4]) then return end
            d.power_id=4
            d.pos.x=c.pos.x+(c.pos.x-b.pos.x)
        end
        list[#list+1]=d
        return true
    end
    for _,v in ipairs(list) do if expand(v,room,st) then return true end end
end
M.expand=expand
function M.install(R)
    local k=package.loaded["klove.kui_db"]
    local cfg=package.loaded.game_settings
    if not (k and k.get_table and cfg) or k.get_table==M.read then return end
    local get=k.get_table
    M.read=function(self,name,...)
        local def=get(self,name,...)
        if type(name)=="string" and type(def)=="table" then
            if name=="group_selected_towers_desktop" or name=="group_selected_towers" or name=="room_tower" or name=="screen_map" then
                if expand(def,true) and cfg.number_of_powers==3 then cfg.number_of_powers=4 end
            elseif name=="game_gui" then
                expand(def,false,R.game.store)
            end
        end
        return def
    end
    k.get_table=M.read
end
function M.start(R,game)
    local st,g=game.store,game.game_gui
    g._releaseFourth=nil
    local w=g.window
    if not (normal(st) and st.selected_powers and st.selected_powers[4] and w and w.ci) then return end
    local b,c=w:ci("power_button_4"),w:ci("power_button_3")
    if not b or not c or w._comfortFour then return end
    w._comfortFour=true
    local ci=w.ci
    local choosing,armed=false,false
    local function active()
        return armed and (choosing or g.mode==GUI_MODE_POWER_3)
    end
    function w:ci(name,...)
        if name=="power_button_3" and active() then return b end
        return ci(self,name,...)
    end
    if b.set_power and not b.power_name then b:set_power(4) end
    b.selected_gui_mode=GUI_MODE_POWER_3
    -- User powers are name-driven. Only three native targeting states
    -- exist. Keep button 4's own icon, XP, cooldown and selection payload.
    local previous=c.toggle_selection
    function c:toggle_selection(...)
        if active() then g.c_deselect() end
        armed=false
        return previous(self,...)
    end
    function b:toggle_selection()
        if self.hidden or self:is_disabled() or self.mode=="cooldown" then return end
        if active() then
            g.c_deselect()
            armed=false
            return
        end
        g.c_deselect()
        choosing,armed=true,true
        local ok,err=pcall(g.c_select_power,{power_id=3,from_mouse=true},3)
        choosing=false
        if not ok or g.mode~=GUI_MODE_POWER_3 then armed=false end
        if not ok then R.pack.trace.event(R,nil,"fourth-power-error",nil,tostring(err)) end
    end
    local mode=g.set_mode
    if not g._fourthMode then
        g._fourthMode=true
        function g:set_mode(which,...)
            if self._releaseFourth and which~=GUI_MODE_POWER_3 then self._releaseFourth() end
            return mode(self,which,...)
        end
    end
    g._releaseFourth=function() if not choosing then armed=false end end
    local label=b:ci("input_text")
    if label then label.hidden=true end
    if b.mode=="locked" and b.can_be_unlocked~=false and not c.hidden
        and not (st.level and st.level.locked_powers and st.level.locked_powers[4]) then
        b:set_mode("unlocked")
    end
    R.pack.trace.event(R,nil,"fourth-power",nil,tostring(b.power_name))
end
return M

end)()

R.pack.meter=(function()
-- Damage belongs to a deployed tower or hero, never to an individual summon.
local M={}
local floor,min,max=math.floor,math.min,math.max
local function active(e)
    local t=e and e.tower
    return e and not e.enemy and not e.pending_removal and not e.tower_holder
        and ((e.hero and not e.is_clone and type(e.hero)=="table" and not e.hero.is_clone)
          or type(t)=="table" and not t.sell and not t.destroy and (tonumber(t.level) or 1)>0)
end
function M.start(R)
    R.meter={rows={},byUnit=setmetatable({},{__mode="k"}),bySite={},owners={},top={},refresh=0}
end
local function ensure(m,e)
    if m.byUnit[e] then return m.byUnit[e] end
    local site=e.hero and ("hero:"..(e.template_name or e.id)) or e.tower and e.tower.holder_id
    if not site and e.tower and e.pos then site=e.pos.x..","..e.pos.y end
    local prev=site and m.bySite[site]
    local row=prev
    if row then
        local old=row.unit
        local tower=old.tower
        if e.hero then
            if not (old.pending_removal or old.health and old.health.dead or row.retired) then row=nil end
        elseif not tower or tower.sell or tower.destroy or
            not (tower.upgrade_to or (tonumber(e.tower.level) or 0)>(tonumber(tower.level) or 0)) then
            row=nil
        end
    end
    if not row then
        row={total=0,seconds=0,seq=#m.rows+1}
        m.rows[row.seq]=row
    end
    row.unit,row.retired,row.title=e,nil,nil
    if site then m.bySite[site]=row end
    m.byUnit[e]=row
    return row
end
-- Charge one attack cycle on the first hit. Subsequent impacts share
-- overlapping time, including area hits, DoTs and multiple soldiers.
local function cycle(e)
    local best
    for _,k in ipairs({"ranged","melee","attacks"}) do
        local lane=e[k]
        if type(lane)=="table" then
            local list=lane.attacks or lane.list or lane
            for _,a in ipairs(list) do
                local cd=not a.disabled and tonumber(a.shared_cooldown and lane.cooldown or a.cooldown)
                if cd and cd>0 and cd<=6 then
                    if a.basic_attack then return cd end
                    best=best and min(best,cd) or cd
                end
            end
        end
    end
    return best or 1
end
function M.read(R,e)
    local m=R.meter
    local row=m and m.byUnit[e]
    if not row then return 0,0 end
    return row.total,row.seconds>0 and row.total/row.seconds or 0,row.seconds
end
local function lookup(m,st,id,depth)
    if not id or depth>6 then return end
    local e=st.entities[id]
    local memo=m.owners[id]
    if not e then return memo and memo.row end
    if e.enemy then return end
    if m.byUnit[e] then return m.byUnit[e] end
    if active(e) then return ensure(m,e) end
    if memo and memo.unit==e then return memo.row end
    local c=e.bullet or e.modifier or e.aura or e.soldier or e.summon or e.reinforcement
    if type(c)~="table" then c=e end
    local primary=c.tower_id or c.xp_dest_id or e.tower_id or e.xp_dest_id
    local secondary=c.source_id or e.source_id
    local other=c.owner_id or c.hero_id or e.owner_id or e.spawner_id
    local row
    if primary and primary~=id then row=lookup(m,st,primary,depth+1) end
    if not row and secondary and secondary~=id then row=lookup(m,st,secondary,depth+1) end
    if not row and other and other~=id then row=lookup(m,st,other,depth+1) end
    if row then m.owners[id]={row=row,unit=e} end
    return row
end
function M.watch(R,st,e)
    local m=R.meter
    if not e.id or e.enemy then return end
    if active(e) then
        local row=ensure(m,e)
        if not m.owners[e.id] then m.owners[e.id]={row=row,unit=e} end
    elseif (e.soldier or e.bullet or e.modifier or e.aura or e.summon) and not m.owners[e.id] then
        lookup(m,st,e.id,0)
    end
end
function M.credit(R,st,d,n)
    local m=R.meter
    local row=lookup(m,st,d.xp_dest_id,0) or lookup(m,st,d.source_id,0)
    if not row or n<=0 then return end
    local now=st.tick_ts
    local src=st.entities[d.source_id]
    local span=cycle(src and src.soldier and src or row.unit)
    local dt=row.at and max(0,now-row.at) or span
    row.seconds=row.seconds+min(dt,span)
    row.at=now
    row.total=row.total+n
    return row.unit
end
function M.refresh(R,st)
    local m=R.meter
    if st.tick_ts<m.refresh then return end
    m.refresh=st.tick_ts+.25
    local list={}
    for _,row in ipairs(m.rows) do
        local e=row.unit
        local gone=st.entities[e.id]~=e or not active(e)
        if gone then row.retired=true
        elseif not (e.health and e.health.dead) and not (e.ui and (e.ui.can_select==false or e.ui.can_click==false)) then
            list[#list+1]=row
        end
    end
    table.sort(list,function(a,b)
        if a.total==b.total then return a.seq<b.seq end
        return a.total>b.total
    end)
    for i=#list,6,-1 do list[i]=nil end
    m.top=list
    for id,link in pairs(m.owners) do
        if st.entities[id]~=link.unit then
            link.expire=link.expire or st.tick_ts+3
            if st.tick_ts>=link.expire or st.entities[id] then m.owners[id]=nil end
        end
    end
end
-- Match the existing info bar's ink outline, warm metal and HUD lettering.
local function text(g,font,title,x,y,w,h,align,r,b,c)
    local width=max(1,font:getWidth(title))
    local scale=min(h/font:getHeight(),w/width)
    local l=x+(w-width*scale)*align
    local top=y+(h-font:getHeight()*scale)*.5
    g.setColor(17,11,19,255)
    g.print(title,l-1,top,0,scale,scale)
    g.print(title,l+1,top,0,scale,scale)
    g.print(title,l,top+1,0,scale,scale)
    g.setColor(r,b,c,255)
    g.print(title,l,top,0,scale,scale)
end
local function plate(g,x,y,w,h)
    g.setColor(15,10,19,240)
    g.rectangle("fill",x,y+1,w,h,7)
    g.setColor(126,84,48,255)
    g.rectangle("fill",x+1,y+1,w-2,h-2,6)
    g.setColor(42,32,37,249)
    g.rectangle("fill",x+2,y+2,w-4,h-4,5)
    g.setColor(247,184,80,240)
    g.rectangle("fill",x+8,y+1,w-16,1)
end
local function name(row,ru)
    if row.title then return row.title end
    local e=row.unit
    local id=e.info and e.info.i18n_key or e.template_name or ""
    if type(id)~="string" then id=e.template_name or "" end
    local key=id:upper().."_NAME"
    local title=_ and _(key)
    if not title or title==key then
        local alt=(e.template_name or ""):upper():gsub("_LVL?%d+$","").."_NAME"
        local label=_ and _(alt)
        if label and label~=alt then title=label
        else title=e.hero and (ru and "Герой" or "Hero") or (ru and "Башня" or "Tower") end
    end
    row.title=title
    return title
end
function M.tab(R,bar,g,font,e,ru)
    if not (font and R.meter and active(e)) then return end
    local total,rate=M.read(R,e)
    local w,h=186,22
    local x,y=bar.size.x-w-4,e.hero and -68 or -21
    plate(g,x,y,w,h)
    g.setFont(font)
    local num=string.format("%.1f",rate)
    if ru then num=num:gsub("%.",",") end
    text(g,font,(ru and "УРОН  " or "DMG  ")..floor(total),x+8,y+3,88,16,0,255,219,127)
    g.setColor(143,102,64,255)
    g.rectangle("fill",x+101,y+5,1,12)
    text(g,font,"DPS  "..num,x+105,y+3,w-113,16,1,250,247,228)
end
local function layout(m,w)
    local width,height
    if w._damagePixels then width,height=love.graphics.getDimensions()
    else width,height=w.size.x,w.size.y end
    local k=min(2.6,max(.7,height/768))
    return width-194*k,76*k,182*k,22*k
end
local function visible(R,gui)
    local m=R.meter
    local st=R.battle
    local mode=gui.mode
    return m and st and not st.paused and st.game_over~=true and not gui.gui_hud_hidden
        and mode and mode~=GUI_MODE_FINISHED and mode~=GUI_MODE_CINEMATIC_LOCK
        and mode~=GUI_MODE_TUTORIAL_LOCK and mode~=GUI_MODE_DISABLED and mode~=GUI_MODE_PAUSE
        and mode~=GUI_MODE_NOTIFICATION and mode~=GUI_MODE_SHOP_INGAME
end
-- Advance only the simulation. Keep input, rendering and menu time at 1x.
function M.clock(R,game)
    local sim=game.simulation or package.loaded["klove.simulation"]
    if not (sim and type(sim.update)=="function") or sim.update==R.clockHook then return end
    local update=sim.update
    local function step(self,dt,...)
        local m=R.meter
        if m and m.fast and self.store==R.battle and R.battle==game.store and dt>0
            and visible(R,game.game_gui) and not R.battle.game_outcome then
            update(self,dt,...)
            if self.store~=R.battle or R.battle~=game.store or not visible(R,game.game_gui)
                or R.battle.game_outcome then return end
        end
        return update(self,dt,...)
    end
    R.clockHook,sim.update=step,step
end
local function fastBox(x,y,h)
    return x-2.8*h,y,2.52*h,1.34*h
end
local function pick(R,gui,sx,sy)
    if R.failed.board or not visible(R,gui) then return end
    local m,w=R.meter,gui.window
    if not w or not w._damagePixels and not (w.screen_to_view and w.size) then return end
    local x,y,width,h=layout(m,w)
    local mx,my=sx,sy
    if not w._damagePixels then mx,my=w:screen_to_view(sx-(w.origin and w.origin.x or 0),sy-(w.origin and w.origin.y or 0)) end
    local bx,by,bw,bh=fastBox(x,y,h)
    if R.clockHook and mx>=bx and mx<bx+bw and my>=by and my<by+bh then return -1 end
    if m.hidden then return end
    local i=floor((my-y)/h)
    if mx>=x and mx<=x+width and i>=0 and i<=(m.fold and 0 or #m.top) then return i end
end
function M.click(R,gui,x,y,button,mouse)
    local i=pick(R,gui,x,y)
    if not i then return false end
    if button~=1 then return true end
    local m=R.meter
    if i==-1 then
        m.fast=not m.fast
        R.pack.trace.event(R,nil,"battle-speed",nil,m.fast and "2x" or "1x")
        return true
    end
    if i==0 then m.fold=not m.fold return true end
    local e=m.top[i].unit
    if not active(e) or R.battle.entities[e.id]~=e or e==gui.selected_entity or
        e.ui and (e.ui.can_click==false or e.ui.can_select==false) then return true end
    local ctx={entity=e,from_mouse=true,button="click1"}
    if e.hero and gui.c_select_hero then
        ctx.hero_id=e.id
        mouse(gui.c_select_hero,ctx)
    elseif e.tower and gui.c_select_tower then
        mouse(gui.c_select_tower,ctx,e)
    end
    return true
end
function M.draw(R,gui,g,font,ru)
    if not visible(R,gui) or not font then return end
    local m=R.meter
    local x,y,w,h=layout(m,gui.window)
    local hover=love.mouse and pick(R,gui,love.mouse.getPosition())
    g.setFont(font)
    if R.clockHook then
        local bx,by,bw,bh=fastBox(x,y,h)
        plate(g,bx,by,bw,bh)
        if m.fast or hover==-1 then
            g.setColor(m.fast and 149 or 108,m.fast and 79 or 67,29,255)
            g.rectangle("fill",bx+3,by+3,bw-6,bh-6,4)
        end
        text(g,font,m.fast and "x2" or "x1",bx+h*.58,by+h*.14,bw-h*.8,bh-h*.28,.5,255,m.fast and 233 or 218,m.fast and 104 or 158)
        g.setColor(255,201,87,255)
        for i=0,(m.fast and 1 or 0) do
            local l=bx+h*(.29+i*.23)
            g.polygon("fill",l,by+bh*.30,l+h*.22,by+bh*.5,l,by+bh*.70)
        end
    end
    if not m.hidden then
    plate(g,x,y,w,h*(m.fold and 1 or 1+#m.top))
    g.setColor(92,57,38,245)
    g.rectangle("fill",x+3,y+3,w-6,h-4,4)
    text(g,font,ru and "УРОН ЗА БОЙ" or "DAMAGE DEALT",x+w*.05,y+h*.09,w*.75,h*.81,0,255,215,111)
    text(g,font,m.fold and "+" or "−",x+w*.84,y+h*.04,w*.12,h*.86,.5,255,222,152)
    for i,row in ipairs(m.top) do
        if m.fold then break end
        local selected=gui.selected_entity==row.unit
        local top=y+i*h
        if selected or hover==i then
            g.setColor(132,86,39,200)
            g.rectangle("fill",x+3,top,w-6,h-2,3)
        end
        local bar=(w-14)*row.total/max(1,m.top[1].total)
        g.setColor(214,149,62,selected and 255 or 126)
        if bar>0 then g.rectangle("fill",x+7,top+h-3,bar,1.3) end
        text(g,font,tostring(i),x+w*.02,top,w*.09,h*.82,.5,255,202,99)
        text(g,font,name(row,ru),x+w*.13,top,w*.53,h*.8,0,255,248,225)
        text(g,font,tostring(floor(row.total)),x+w*.68,top,w*.275,h*.82,1,255,222,146)
    end
    end
    -- The root HUD paints after the game's contextual world cursor.
    if hover and love.mouse and (not love.mouse.isVisible or not love.mouse.isVisible()) then
        local sx,sy=love.mouse.getPosition()
        local win=gui.window
        local mx,my=sx,sy
        if not win._damagePixels then mx,my=win:screen_to_view(sx-(win.origin and win.origin.x or 0),sy-(win.origin and win.origin.y or 0)) end
        g.setColor(22,16,22,255)
        g.polygon("fill",mx-1,my-1,mx+12,my+9,mx+6,my+10,mx+3,my+15)
        g.setColor(255,244,197,255)
        g.polygon("fill",mx+1,my+2,mx+9,my+8,mx+5,my+9,mx+3,my+12)
    end
end
function M.bind(R,gui)
    local w=gui.window
    if not w then return end
    if not gui._damageKeys and gui.keypressed then
        local keypress=gui.keypressed
        gui._damageKeys=true
        function gui:keypressed(key,repeatKey,...)
            if key=="tab" and R.meter and R.battle and not R.battle.paused and not self.gui_hud_hidden then
                if repeatKey~=true then
                    local m=R.meter
                    if m.fold then m.fold,m.hidden=false,false else m.hidden=not m.hidden end
                    R.pack.trace.event(R,nil,"board-toggle",nil,m.hidden and "closed" or "open")
                end
                return true
            end
            return keypress(self,key,repeatKey,...)
        end
    end
    if w._damage_table then return end
    local draw,child=w.draw,w.draw_child
    if not draw and not child then return end
    local font=require("klove.font_db"):f("hud",40) or gui.comfort_font
    local g=love.graphics
    w._damage_table,w._damagePixels=true,true
    local serial=0
    local function paint()
        serial=serial+1
        if not visible(R,gui) or R.failed.board then return end
        g.push("all")
        g.origin()
        g.setShader()
        g.setScissor()
        if R.pack.fourth and not R.failed.effects then
            g.push("all")
            local done,why=pcall(R.pack.fourth.draw,R,R.game)
            g.pop()
            if not done then R.failed.effects=tostring(why) end
        end
        local ok,err=pcall(M.draw,R,gui,g,font,gui.locale_at_requirement=="ru")
        g.pop()
        if not ok then
            R.failed.board=tostring(err)
            R.pack.trace.event(R,nil,"meter-error",nil,tostring(err))
        elseif not R.meter.hidden and (not R.meter.painted or R.meter.painted==0 and #R.meter.top>0) then
            R.meter.painted=#R.meter.top
            local x,y=layout(R.meter,w)
            R.pack.trace.event(R,nil,"board-draw",nil,string.format("rows=%d at=%d,%d",#R.meter.top,x,y))
        end
    end
    -- Some renderers call the class draw method directly. The HUD child
    -- is shared by those and the standard window entry point.
    if child then
        function w:draw_child(view,...)
            child(self,view,...)
            if view==gui.layer_gui and view then paint() end
        end
    end
    if draw then
        function w:draw(...)
            local before=serial
            draw(self,...)
            if serial==before then paint() end
        end
    end
end
return M

end)()

R.pack.service=(function()
-- Battle-local experience, with a separate unlock schedule for finite waves.
local M={}
local min,max,floor=math.min,math.max,math.floor
-- V is the regular goal. The second lap rewards exceptional participation.
local thresholds={500,1100,1775,2500,3300,4090,4850,5620,6610,7880}
M.maxRank=#thresholds
local gates={.06,.20,.40,.60,.80,.83,.86,.90,.93,.97}
-- Final bonuses in percent: reserve HP, damage (relative to stock), attacks/s,
-- recovery rate, attack reach, skill recharge reduction, aimed skill reach.
local kits={
    bolin   ={90,55,48,30,27,17,14,"late"},
    illiana ={67,43,52,36,19,23,14,"swift"},
    zefira  ={74,40,34,65,16,29,12,"caster"},
    myriath ={69,47,37,48,20,25,14,"late"},
    osnir   ={52,45,47,44,17,19,11,"swift"},
    ashbite ={65,42,29,51,13,22,10,"guard"},
    drakkan ={55,49,32,39,13,15,12,"late"},
    faustus ={59,36,29,50,16,27,17,"caster"},
    gerald  ={82,31,24,64,0,24,0,"guard"},
    rhodes  ={70,34,21,34,0,21,10,"guard"},
    malik   ={80,45,31,24,0,20,0,"guard"},
    connor  ={54,51,33,38,0,20,0,"swift"},
    oni     ={52,56,22,36,0,18,0,"late"},
    ignus   ={59,45,30,42,0,16,11,"swift"},
    princess={64,42,27,45,0,24,10,"caster"},
}
local fallback={56,35,25,35,12,16,8,"guard"}
local pace={
    swift={.24,.39,.61,.79,1}, guard={.34,.49,.65,.82,1},
    caster={.21,.36,.63,.79,1},late={.14,.28,.44,.69,1},
}
-- Final growth relative to rank V. Separate reserve, regeneration and
-- casting curves keep a marksman distinct from a front-line tank.
local mastery={
    bolin   ={.45,.64,.36}, illiana={.46,.65,.27}, zefira={.48,.76,.30},
    myriath ={.47,.72,.28}, osnir={.46,.68,.26}, ashbite={.49,.78,.26},
    drakkan ={.47,.71,.25}, faustus={.46,.77,.30},
    gerald  ={.51,.94,.28}, rhodes={.54,.96,.29}, malik={.55,1.08,.32},
    connor  ={.49,.78,.28}, oni={.48,.80,.30}, ignus={.49,.84,.27},
    princess={.50,.90,.30},
}
local reserveSteps={.16,.33,.52,.74,1}
local meleePower={gerald=.09,rhodes=.11,connor=.08,malik=.10,oni=.07,ignus=.08,princess=.10}
local function values(e,v)
    local name=(e.template_name or ""):gsub("^hero_","")
    local k=kits[name] or fallback
    local curve=mastery[name] or {.47,.72,.25}
    local rank=min(5,v.rank)
    v.castCut=(curve[3]+.08)*v.rank/10
    local growth=pace[k[8]][rank] or 0
    local reserve=(k[8]=="guard" and pace.guard or k[8]=="swift" and pace.swift or pace.caster)[rank] or 0
    local speed=(k[8]=="swift" and pace.swift or k[8]=="caster" and pace.caster or pace.late)[rank] or 0
    local casting=({.12,.28,.56,.72,1})[rank] or 0
    local reach=({.24,.34,.50,.83,1})[rank] or 0
    v.hpPct=(name=="malik" and .45 or 0)+k[1]*reserve/100
    v.dmg=.80+(.20+k[2]/100)*growth
    if meleePower[name] then v.dmg=v.dmg*(1+meleePower[name]*(.5+.5*growth)) end
    v.haste=k[3]*speed/100
    v.sustain=(k[4]/100+(name=="malik" and .22 or 0))*growth
    v.reach=k[5]*reach/100
    v.hasteSkill=(name=="bolin" and 7 or k[6])*casting/100
    v.castRange=k[7]*casting/100
    v.move,v.signature=0,1
    local extra=v.rank-5
    if extra>0 then
        -- VI: reuse and signature sustain. VII: pursuit and reach.
        -- VIII: basic tempo. IX: endurance. X: capstone for the entire kit.
        local top=extra==5
        v.hasteSkill=min(.44,v.hasteSkill+.06+(top and .07 or 0))
        if name=="bolin" then v.hasteSkill=.07+.01*extra end
        v.signature=1.30+(extra>=4 and .20 or 0)+(top and .30 or 0)
        -- No veterancy speed on ranged units. Melee stays inside a 5% band.
        v.move=meleePower[name] and (name=="malik" and .02 or .05)*extra/5 or 0
        v.reach=v.reach+(extra>=2 and k[5]>0 and .08 or 0)
        v.castRange=v.castRange+(extra>=2 and .09 or 0)
        v.haste=v.haste+(extra>=3 and .16 or 0)+(top and .16 or 0)
        if name=="bolin" then v.haste=v.haste+.025*extra end
        v.sustain=v.sustain+curve[2]*reserveSteps[extra]
        v.hpPct=(1+v.hpPct)*(1+curve[1]*reserveSteps[extra])-1
        v.dmg=v.dmg*(1+.055*extra+(top and .27 or 0))
    end
end
-- Read the schedule the game actually loaded, including alternate modes.
-- Ignore one-off scripted summons when budgeting. They still award damage.
local aliases={bandit_tut="bandit",troll_glider_stage_13_suicide="troll_glider"}
local function at(x,i)
    return type(x)=="table" and (x[i] or x[2] or x[1]) or x
end
local function budget(R,st,W)
    local stats=package.loaded["data.balance.balance"]
    if not W or not stats or not stats.enemies then return end
    local hp={}
    for k,f in pairs(stats.enemies) do
        if type(f)=="table" then
            for name,b in pairs(f.hp and {[k]=f} or f) do
                if type(b)=="table" and b.hp then
                    hp[name]=tonumber(at(b.hp,st.level_difficulty or 2))
                end
            end
        end
    end
    local total,count,horizon,seen=0,0,0,0
    local goal=math.ceil(R.waves*.8)
    local function add(name,n,wave)
        if type(name)~="string" or name:find("%s") then return end
        local key=name:gsub("^enemy_",""):gsub("_jumper_stage_%d+$","")
        local health=hp[aliases[key] or key]
        n=tonumber(n) or 1
        if not health or health<=0 or n<=0 then return end
        count,total=count+n,total+health*n
        if wave<=goal then horizon,seen=horizon+health*n,seen+n end
    end
    if W.format~="lua" and W.db_cmds and #W.db_cmds>0 then
        local group=0
        for _,cmd in ipairs(W.db_cmds) do
            if cmd.name=="wave" then group=group+1 end
            for _,spawn in ipairs(cmd.spawns or {}) do add(spawn.enemy,1,group) end
        end
    elseif W.db and W.db.groups then
        for i,g in ipairs(W.db.groups) do
            for _,w in ipairs(g.waves or {}) do
                for _,spawn in ipairs(w.spawns or {}) do add(spawn.creep,spawn.max,i) end
            end
        end
    end
    if count>0 and seen>0 and R.waves>0 then
        R.budget={count=count,total=total,hp=horizon,seen=seen}
        R.pack.trace.event(R,nil,"budget",nil,string.format("units=%d hp=%d through=%d hpToGate=%d",count,total,goal,horizon))
    end
end
-- Estimated contributions per combat second outside the primary hit:
-- area damage, summons, special attacks and defensive credit. Revisit
-- these tuning coefficients from battle totals as more runs are available.
local kitCredit={
    bolin=10,illiana=8,zefira=9,myriath=8,osnir=10,ashbite=7,drakkan=9,
    faustus=9,gerald=6,rhodes=6,malik=7,connor=8,oni=12,ignus=13,princess=21,
}
-- The first two columns are the game's walk speed and our combat pace.
-- Credit only damage actually dealt. Never add XP for mere travel time.
local front={
    hero_gerald  ={55,75,1.55,.76},
    hero_rhodes  ={40,64,1.65,.82},
    hero_connor  ={70,84,1.35,.83},
    hero_malik   ={60,75,1.45,.84},
    hero_oni     ={70,88,1.25,.86},
    hero_ignus   ={70,85,1.25,.88},
    hero_princess={60,76,1.30,.86},
}
function M.rate(e)
    local f=front[e.template_name]
    return f and f[3] or 1
end
local function goal(R,e,v)
    if not R.budget or not e or not v then return end
    if v.target then return v.target end
    local stats=package.loaded["data.balance.balance"]
    local spec=stats and stats.heroes and stats.heroes[e.template_name]
    local a=spec and (spec.basic_ranged or spec.basic_attack or spec.basic_melee)
    -- Same benchmark for a rookie and a fully trained copy of this hero.
    -- Permanent abilities, level-ups and smarter play can outperform it.
    local lvl=4
    local dps=11
    if a and a.damage_min and a.damage_max then
        local lo,hi=tonumber(at(a.damage_min,lvl)),tonumber(at(a.damage_max,lvl))
        if lo and hi then dps=(lo+hi)*.5/max(.4,tonumber(at(a.cooldown,lvl)) or 1.5) end
    end
    -- A hero's sustainable share falls as more heroes compete for hits.
    -- Cap the estimate by plausible uptime, especially against large bosses.
    local name=(e.template_name or ""):gsub("^hero_","")
    local output=dps+(kitCredit[name] or 7)
    local pace=max(.68,min(1.16,(output/22)^.72))
    local share=.176*pace*math.sqrt(2/max(2,R.party or 2))
    local waves=math.ceil(R.waves*.80)
    local cap=waves*min(31,output)*48
    local f=front[e.template_name]
    local target=min(R.budget.hp*share,cap)*(f and f[4] or (name=="bolin" and .735 or .77))
    v.target=max(100,math.ceil(target*(R.fastRanks and .36 or 1)))
    R.pack.trace.event(R,e,"xp-goal",nil,"xp="..v.target.." rate="..M.rate(e).." heroes="..(R.party or 1))
    return v.target
end
local function schedule(R,st)
    local W=package.loaded.wave_db
    local start=tonumber(st.player_gold) or 0
    if W and W.initial_gold then
        local ok,g=pcall(W.initial_gold,W)
        if ok and tonumber(g) then start=max(start,tonumber(g)) end
    end
    R.fastRanks=start>=5000
    R.waves=tonumber(st.wave_group_total) or 0
    if R.waves<=0 and W and W.groups_count then
        local ok,n=pcall(W.groups_count,W)
        if ok then R.waves=tonumber(n) or 0 end
    end
    R.wave=tonumber(st.wave_group_number) or 0
end
local function limits(R,rank,e,v)
    local n=R.waves or 0
    local scale=n>0 and min(1.35,max(.25,n/15)) or 1
    if R.fastRanks then scale=scale*.36 end
    local gate=not R.fastRanks and n>0 and math.ceil(n*gates[rank]-1e-8) or 0
    local target=goal(R,e,v)
    return math.ceil(thresholds[rank]*(target and target/thresholds[5] or scale)-1e-8),gate
end
local function advance(R,e,v)
    while v.rank<M.maxRank do
        local cost,gate=limits(R,v.rank+1,e,v)
        if v.xp<cost or (R.wave or 0)<gate then break end
        v.rank=v.rank+1
        R.pack.trace.event(R,e,"rank",nil,string.format("%d xp=%d kills=%d wave=%d",v.rank,v.xp,v.kills,R.wave))
    end
end
-- Per-instance fields only. An external buff or a level-up can replace a base.
local function field(v,o,key,mul,lower)
    if type(o[key])~="number" or o[key]<=0 then return end
    local r=v.fields[o]
    if not r then r={} v.fields[o]=r end
    local a=r[key]
    if not a then a={base=o[key]} r[key]=a end
    if a.out and o[key]~=a.out then a.base=o[key] end
    a.out=max(min(lower or 0,a.base),a.base*mul)
    o[key]=a.out
end
local function attacks(e,v)
    if v.rank==0 then return end
    v.fields=v.fields or setmetatable({},{__mode="k"})
    if e.template_name=="hero_osnir" then
        if type(e.walk_attack)=="table" then
            field(v,e.walk_attack,"cooldown",1/(1+v.haste),.25)
            field(v,e.walk_attack,"max_range",1+v.reach)
        end
        for _,id in ipairs({"antler_slam","stampede"}) do
            local a=e[id]
            if type(a)=="table" and not a.disabled then
                field(v,a,"cooldown",1-v.hasteSkill,1.5)
                field(v,a,"cooldown_min",1-v.hasteSkill,1.5)
                field(v,a,"cooldown_max",1-v.hasteSkill,1.5)
            end
        end
    end
    for _,key in ipairs({"ranged","melee","timed_attacks"}) do
        local lane=e[key]
        local list=lane and (lane.attacks or lane.list)
        if list then
            local marked=false
            for _,a in ipairs(list) do if a.basic_attack then marked=true break end end
            local shared=false
            for i,a in ipairs(list) do
                local entry=v.fields[a]
                local saved=entry and entry.cooldown
                local cd=saved and a.cooldown==saved.out and saved.base or a.cooldown
                local basic=key~="timed_attacks" and (a.basic_attack or not marked and i==1)
                if not a.disabled and not a.ultimate and not a.is_ultimate and not a.revive and not a.teleport then
                    if basic then
                        if a.shared_cooldown then shared=true end
                        local wind=tonumber(a.shoot_time) or tonumber(a.hit_time) or 0
                        field(v,a,"cooldown",1/(1+v.haste),wind+.08)
                        if key=="ranged" then field(v,a,"max_range",1+v.reach) end
                    elseif type(cd)=="number" and cd>=2 and cd<=45
                        and not a.shared_cooldown and not a.instakill then
                        field(v,a,"cooldown",1-v.hasteSkill,1.5)
                        if e.template_name=="hero_osnir" then
                            field(v,a,"cooldown_min",1-v.hasteSkill,1.5)
                            field(v,a,"cooldown_max",1-v.hasteSkill,1.5)
                        end
                        if key~="melee" and type(a.max_range)=="number" and a.max_range>=70 and a.max_range<=450 then
                            field(v,a,"max_range",1+v.castRange)
                        end
                    end
                end
            end
            if shared then field(v,lane,"cooldown",1/(1+v.haste),.25) end
        end
    end
end
local function hero(R,e)
    return e and not e.enemy and type(e.hero)=="table" and not e.hero.is_clone and not e.is_clone and (R.pack.tactics.profiles[e.template_name] or R.pack.tactics.guests and R.pack.tactics.guests[e.template_name])
end
local function roster(R,e)
    local v=R.roster[e]
    if v then return v end
    v={rank=0,xp=0,done=0,taken=0,kills=0,applied=1,bonus=0,report=0}
    -- A respawn can replace the table. Carry counters only, never the old
    -- entity's modifiers, HP, animation state or recent attack timestamps.
    local prior=R.fallen[e.template_name]
    if prior and prior.dead and not e.health.dead then
        v.target,v.defense,v.finish,v.training=prior.target,prior.defense,prior.finish,prior.training
        v.rank,v.xp,v.done,v.taken,v.kills=prior.rank,prior.xp,prior.done,prior.taken,prior.kills
        v.healed,v.peak,v.deaths=prior.healed,prior.peak,prior.deaths
        R.fallen[e.template_name]=nil
    end
    R.roster[e]=v
    return v
end
local function attributes(R,e,v)
    if not e.unit or not e.health or e.health.dead or e.health.hp<=0 then return end
    local h=e.health
    local wall=e.template_name=="hero_malik"
    if v.last~=v.rank or not v.dmg then values(e,v) end
    local factor=v.dmg
    local f=front[e.template_name]
    -- Movement is an absolute speed, never an evolving multiplier. A tiny
    -- native write to a modified value used to rebase the bonus every frame.
    local m=e.motion
    if m and type(m.max_speed)=="number" and m.max_speed>0 then
        local stats=package.loaded["data.balance.balance"]
        local spec=stats and stats.heroes and stats.heroes[e.template_name]
        local native=f and f[1] or spec and tonumber(spec.speed)
        if not native then
            v.startSpeed=v.startSpeed or m.max_speed
            native=v.startSpeed
        end
        if native then
            local base=f and f[2] or (e.template_name=="hero_bolin" and 52 or native)
            local target=base*(1+v.move)
            local step=R.steps and R.steps[e]
            if step and step.accelerated then
                -- Keep a bounded, short sidestep. External slows still win.
                if m.max_speed>target*1.17 then m.max_speed=target end
            elseif m.max_speed>target or math.abs(m.max_speed-native)<.0001
                or v.walk and math.abs(m.max_speed-v.walk)<.0001 then
                m.max_speed=target
            end
            v.walk=target
        end
    end
    if v.last~=v.rank or v.level~=e.hero.level or (R.battle.tick_ts>=(v.refresh or 0)) then
        attacks(e,v)
        v.refresh=R.battle.tick_ts+.35
    end
    if R.pack.tempo then R.pack.tempo.hero(e,v,R.battle.tick_ts) end
    if wall then
        local seconds=14-v.rank
        h.dead_lifetime=min(tonumber(h.dead_lifetime) or seconds,seconds)
    end
    if factor~=v.applied and type(e.unit.damage_factor)=="number" then
        e.unit.damage_factor=e.unit.damage_factor/v.applied*factor
        v.applied=factor
    end
    -- Rank health is a flat reserve. Keep permanent level-ups and temporary buffs.
    if v.level~=e.hero.level or v.rank~=v.last then
        local stats=package.loaded["data.balance.balance"]
        local spec=type(stats)=="table" and stats.heroes and stats.heroes[e.template_name]
        local hp=spec and spec.hp_max[e.hero.level or 1]
        if hp and h.hp_max==hp then v.bonus=0 end
        local natural=hp or max(1,h.hp_max-v.bonus)
        local bonus=floor(natural*v.hpPct+.50000001)
        local gain=bonus-v.bonus
        local previous=h.hp_max
        h.hp_max=max(1,previous+gain)
        if wall and v.bonus==0 and previous>0 then
            -- Preserve the health fraction of an already wounded spawn.
            h.hp=max(1,min(h.hp_max,floor(h.hp*h.hp_max/previous+.5)))
        else
            h.hp=min(h.hp_max,h.hp+max(0,gain))
        end
        v.bonus,v.level,v.last=bonus,e.hero.level,v.rank
    end
end
local function award(R,e,v,credit)
    v.xp=v.xp+credit
    advance(R,e,v)
end
local function resolve(R,st,d)
    local units=st.entities
    local target=units[d.target_id]
    if not (target and target.health) then return end
    local source=units[d.source_id]
    local owner=units[d.xp_dest_id]
    if not hero(R,owner) then owner=source end
    if not hero(R,owner) and source then
        local credit=source.bullet or source.aura or source.modifier
        if credit then owner=units[credit.xp_dest_id or credit.source_id] end
    end
    local amount=min(tonumber(d.damage_applied) or 0,target.health.hp_max)
    local remaining=R.remaining and R.remaining[target]
    if remaining then
        amount=min(remaining,amount)
        R.remaining[target]=remaining-amount
    end
    if amount<=0 then return end
    if target.enemy and R.meter then
        owner=R.pack.meter.credit(R,st,d,amount) or owner
    end
    if R.pack.fourth and not R.failed.fourthHit then
        local ok,err=pcall(R.pack.fourth.hit,R,st,d,amount,owner)
        if not ok then R.failed.fourthHit=tostring(err) R.log(err) end
    end
    local now=st.tick_ts
    local trace=R.pack.trace
    local body=target.enemy and R.recovery and R.recovery[target]
    if body and not target.health.ignore_damage and not target.health.invulnerable then
        body.incoming=(body.incoming or 0)+amount
    end
    if source and source.bullet and not source.enemy then
        source=units[source.bullet.source_id] or source
    end
    if hero(R,target) and source and source.enemy then
        local v=roster(R,target)
        v.taken=v.taken+amount
        v.attacker,v.hit=source,now
        if source.ranged then v.volley=now end
        -- Defensive credit remains secondary and cannot be farmed by idling.
        local holding=target.soldier and target.soldier.target_id==source.id
            and front[target.template_name]
        local credit=min(amount*(holding and .4 or .20),max(0,v.done*(holding and .5 or .25)-(v.defense or 0)))
        v.defense=(v.defense or 0)+credit
        award(R,target,v,credit)
        trace.event(R,target,"hurt",source,"loss="..amount)
    elseif target.enemy and hero(R,owner) then
        local v=roster(R,owner)
        local kill=(target.health.hp<=0 or target.health.dead) and (not remaining or remaining==amount)
        v.done=v.done+amount
        if kill then v.kills=v.kills+1 end
        local a,b=owner.pos,target.pos
        local dist=a and b and math.sqrt((a.x-b.x)^2+((a.y-b.y)/.7)^2) or 0
        if dist<62 then v.close=now else v.far=now end
        if v.lastTarget and v.lastTarget~=target.id and now-v.attack<.65 then v.group=now end
        v.lastTarget,v.attack,v.distance=target.id,now,dist
        if kill then v.kill=now end
        -- Scale last-hit XP by actual contribution to the killing blow.
        -- A one-HP cleanup is worth at most one extra point. Never inflate DPS.
        local bonus=kill and min(36,amount,math.ceil(target.health.hp_max*.055)) or 0
        v.finish=(v.finish or 0)+bonus
        local training=floor(v.done*(M.rate(owner)-1)+1e-7)
        local extra=training-(v.training or 0)
        v.training=training
        award(R,owner,v,amount+bonus+extra)
        if kill or now>=(v.nextLog or 0) then
            trace.event(R,owner,kill and "kill" or "hit",target,string.format("dealt=%d d=%d",amount,dist))
            v.nextLog=now+.65
        end
    end
end
-- Cap multiple final blows at the HP the engine could actually remove.
function M.snapshot(R,st)
    R.remaining=nil
    if st~=R.battle or st.paused then return end
    for _,d in ipairs(st.damage_queue or {}) do
        local e=st.entities[d.target_id]
        if e and e.health and type(e.health.hp)=="number" then
            R.remaining=R.remaining or {}
            R.remaining[e]=max(0,e.health.hp)
        end
    end
end
function M.damage(R,st)
    if R.battle~=st or st.paused then return end
    for _,d in ipairs(st.damage_queue or {}) do
        if not R.counted[d] and (tonumber(d.damage_applied) or 0)>0 then
            R.counted[d]=true
            resolve(R,st,d)
        end
    end
    R.remaining=nil
end
local function bind(R)
    local sim=package.loaded["klove.simulation"]
    local list=sim and sim.systems_on_update
    local i=R.healthIndex
    if list and i and list[i]==R.afterHealth and list[i-1]==R.healthSystem and
        (not R.beforeHealth or list[i-2]==R.beforeHealth) then
        R.observer=true
        return
    end
    R.observer=false
    R.healthIndex=nil
    if list then
        for i,system in ipairs(list) do
            if system.name=="health" then
                if not (list[i+1] and list[i+1].name=="genesis_service") then
                    table.insert(list,i+1,{name="genesis_service",on_update=function(_,dt,ts,store)
                        local ok,err=pcall(M.damage,R,store)
                        if not ok and not R.failed.damage then R.failed.damage=tostring(err) R.log(err) end
                    end})
                end
                if R.pack.recovery and R.pack.recovery.before_damage and
                    not (list[i-1] and list[i-1].name=="genesis_healing") then
                    table.insert(list,i,{name="genesis_healing",on_update=function(_,dt,ts,store)
                        if R.pack.strike and not R.failed.strike then
                            local ok,err=pcall(R.pack.strike.before,R,store)
                            if not ok then R.failed.strike=tostring(err) R.log(err) end
                        end
                        if R.failed.preheal then return end
                        local ok,err=pcall(R.pack.recovery.before_damage,R,store)
                        if not ok then R.failed.preheal=tostring(err) R.log(err) end
                        M.snapshot(R,store)
                    end})
                end
                R.healthSystem=system
                R.beforeHealth=list[i]~=system and list[i] or (list[i-1] and list[i-1].name=="genesis_healing" and list[i-1] or nil)
                R.healthIndex=list[i]==system and i+1 or i+2
                R.afterHealth=list[R.healthIndex]
                R.observer=true
                break
            end
        end
    end
end
function M.start(R,st,newBattle)
    if not newBattle and R.serviceStore==st then bind(R) return end
    R.serviceStore=st
    -- Restarts reuse the store table. Reset all encounter-local state even
    -- when the pointer is identical. Hook installation alone is idempotent.
    R.swings,R.remaining={},nil
    if R.pack.meter then R.pack.meter.start(R) end
    R.budget,R.party,R.retryBudget=nil,0,0
    schedule(R,st)
    budget(R,st,package.loaded.wave_db)
    R.roster,R.fallen={},{}
    R.counted=setmetatable({},{__mode="k"})
    bind(R)
    R.pack.trace.event(R,nil,"observer",nil,R.observer and "simulation" or "gui")
end
function M.tick(R,st)
    -- Some transitions rebuild the system list after the start signal.
    local old=R.afterHealth
    bind(R)
    if R.observer and R.afterHealth~=old then
        R.pack.trace.event(R,nil,"observer",nil,"rebound")
    end
    local wave=tonumber(st.wave_group_number) or 0
    local n=tonumber(st.wave_group_total) or 0
    if n>0 then R.waves=n end
    if not R.budget and st.tick_ts>=R.retryBudget then
        R.retryBudget=st.tick_ts+2
        budget(R,st,package.loaded.wave_db)
    end
    if R.budget and (R.party==0 or wave==0) then
        local nHeroes=0
        for _,u in pairs(st.entities) do if hero(R,u) then nHeroes=nHeroes+1 end end
        R.party=max(R.party,nHeroes)
    end
    if wave~=R.wave then
        R.wave=wave
        R.pack.trace.event(R,nil,"wave",nil,tostring(wave).."/"..R.waves.." fast="..tostring(R.fastRanks))
    end
    if not R.observer or R.failed.damage then M.damage(R,st) end
    for _,e in pairs(st.entities) do
        if R.meter then R.pack.meter.watch(R,st,e) end
        if R.pack.tempo and type(e.tower)=="table" and type(e.powers)=="table" then R.pack.tempo.tower(e,st.tick_ts) end
        if hero(R,e) and e.health and e.id then
            local v=roster(R,e)
            if v.dead and not e.health.dead then
                v.close,v.far,v.group,v.kill,v.hit,v.volley=nil,nil,nil,nil,nil,nil
                v.lastTarget,v.attack,v.distance,v.attacker=nil,nil,nil,nil
                if R.fallen[e.template_name]==v then R.fallen[e.template_name]=nil end
                if e.unit and e.unit.damage_factor==1 then v.applied=1 end
                v.last=nil
                local stats=package.loaded["data.balance.balance"]
                local spec=type(stats)=="table" and stats.heroes and stats.heroes[e.template_name]
                if spec and e.health.hp_max==spec.hp_max[e.hero.level or 1] then v.bonus=0 end
            end
            if e.health.dead and not v.dead then R.fallen[e.template_name]=v end
            if not R.failed.damage and not e.health.dead then advance(R,e,v) attributes(R,e,v) end
            if e.health.dead and not v.dead then
                v.deaths=(v.deaths or 0)+1
                R.pack.trace.event(R,e,"death",v.attacker,"revive="..tostring(e.health.dead_lifetime))
            end
            v.dead=e.health.dead
            if st.tick_ts>=v.report then
                R.pack.trace.event(R,e,"totals",nil,string.format("rank=%d xp=%d kills=%d dealt=%d taken=%d maxhp=%d healed=%d peak=%.1f deaths=%d finishXP=%d defenseXP=%d meleeXP=%d walk=%.1f castCut=%.2f",
                    v.rank,v.xp,v.kills,v.done,v.taken,e.health.hp_max,v.healed or 0,v.peak or 0,v.deaths or 0,v.finish or 0,v.defense or 0,v.training or 0,v.walk or 0,v.castCut or 0))
                v.report=st.tick_ts+15
            end
        end
    end
    if R.meter then R.pack.meter.refresh(R,st) end
end
function M.progress(R,e)
    local v=R.roster[e]
    if not v then return end
    if v.rank>=M.maxRank then return M.maxRank,0 end
    local base=v.rank==0 and 0 or limits(R,v.rank,e,v)
    local cost,gate=limits(R,v.rank+1,e,v)
    local frac=max(0,(v.xp-base)/max(1,cost-base))
    return v.rank,min(frac,.90),gate,cost
end
return M

end)()

R.pack.tempo=(function()
-- Per-entity cast timing. Values are seconds removed from the original
-- windup, never from a previous frame. Do not edit the cooldown or its stamp.
local M={}
local min,max=math.min,math.max
local records=setmetatable({},{__mode="k"})
local sprites=setmetatable({},{__mode="k"})
-- Positive indices belong to attacks.list, negative to timed_attacks.list.
-- Only verified secondary attack slots. Some skills are passive, supplied by
-- independent soldiers or replace a projectile with no separate preparation.
M.towers={
    archers={[2]="a",[-2]="c"},ranger={[2]="a",[3]="b",[4]="c"},
    catapult={[2]="a",[-1]="c"},wizard={[2]="a",[3]="b",[4]="c"},
    forger={[-1]="a",[-2]="b",[-3]="c"},light_priestess={[-1]="a",[-2]="b",[-3]="c"},
    crossbows={[-1]="a",[-3]="c"},culverine={[-1]="a",[-2]="c"},
    alchemist={[-1]="a"},tree={[-1]="a",[-2]="b",[-3]="c"},sniper={[2]="b"}
}
local reductions={.10,.15,.20}
local times={"hit_time","cast_time","shoot_time","throw_time","decal_cast_time","casing_spawn_time","sound_time"}
local function tune(a,cut)
    if cut<=0 and not records[a] then return end
    local saved=records[a]
    if not saved then saved={} records[a]=saved end
    if saved.cut==cut and not a.changed then return end
    saved.cut=cut
    for _,key in ipairs(times) do
        local x=a[key]
        if type(x)=="number" and x>0 and x<=4 then
            local r=saved[key]
            if not r or math.abs(x-r.out)>1e-6 then r={base=x} saved[key]=r end
            r.out=max(min(r.base,1/30),r.base*(1-cut))
            a[key]=r.out
        end
    end
    -- Copy event arrays before editing. A second tower may share its template.
    for _,key in ipairs({"shoot_times","hit_times"}) do
        local xs=a[key]
        if type(xs)=="table" and #xs>0 then
            local r=saved[key]
            if not r or xs~=r.out then r={base=xs} saved[key]=r end
            local seq={}
            for i,t in ipairs(r.base) do seq[i]=type(t)=="number" and t*(1-cut) or t end
            r.out=seq a[key]=seq
        end
    end
end
local function matches(n,tag)
    return type(tag)=="string" and #tag>0 and tag~="idle" and tag~="run" and tag~="attack" and tag~="shoot"
        and (n==tag or n:sub(1,#tag+1)==tag.."_")
end
local function animation(sp,a)
    local n=sp.name
    if type(n)~="string" or type(sp.ts)~="number" or sp.loop or sp.loop_forced then return false end
    if matches(n,a.animation) or matches(n,a.animation_name) or matches(n,a.animation_in)
        or matches(n,a.animation_start) or matches(n,a.animation_out) then return true end
    if type(a.animations)=="table" then
        for _,name in pairs(a.animations) do if matches(n,name) then return true end end
    end
    return false
end
local function advance(sp,cut,now)
    local state=sprites[sp]
    if not state or state.name~=sp.name or math.abs(sp.ts-state.ts)>.00001 or now<state.last then
        state={name=sp.name,ts=sp.ts,last=sp.ts,cut=cut}
        sprites[sp]=state
    end
    if now<=state.last or now-sp.ts>4 then return end
    local dt=now-state.last
    state.last=now
    -- Use simulation time only. Once per sprite even if two slots share art.
    sp.ts=sp.ts-dt*state.cut/(1-state.cut)
    state.ts=sp.ts
end
local function apply(e,a,cut,now,hero)
    if type(a)~="table" or a.disabled or a.basic_attack or a.revive or a.teleport
        or a.ultimate or a.is_ultimate or a.animation=="ultimate" or a.animation=="ulti"
        or a.animation=="ult" or a.animation=="fated_survivor" then return end
    tune(a,cut)
    local list=e.render and e.render.sprites
    if not list or not (a.animation or a.animations or a.animation_name or a.animation_in
        or a.animation_start or a.animation_out) then return end
    for _,sp in pairs(list) do
        if type(sp)=="table" and animation(sp,a) and now>=sp.ts and now-sp.ts<4 then
            if cut>0 then advance(sp,cut,now) end
            if hero and now-sp.ts<2.2 then hero.casting=true end
        end
    end
end
function M.tower(e,now)
    local kind=e.tower.type or (e.template_name or ""):match("^tower_(.+)_lvl4$")
    local slots=M.towers[kind]
    if not slots then return end
    for i,slot in pairs(slots) do
        local power=e.powers["skill_"..slot]
        local level=power and power.level
        if type(level)=="number" and level>0 then
            local lane
            if i>0 then lane=e.attacks else lane=e.timed_attacks end
            local a=lane and lane.list and lane.list[math.abs(i)]
            apply(e,a,reductions[min(3,level)] or 0,now)
        end
    end
end
function M.hero(e,v,now)
    v.casting=false
    local cut=v.castCut or 0
    local timed=e.timed_attacks and e.timed_attacks.list
    if timed then
        for i=1,3 do
            local a=timed[i]
            if e.template_name=="hero_bolin" and i==1 and a and a.min_targets==1 and a.animation=="mortarskill" then
                -- Native code checks mortar before rifle. Save it for groups.
                a.min_targets=2
            end
            if not (e.template_name=="hero_gerald" and i==3 or e.template_name=="hero_bolin" and i==3) then
                apply(e,a,cut,now,v)
            end
        end
    end
    if e.melee and e.melee.attacks then
        for i=2,#e.melee.attacks do apply(e,e.melee.attacks[i],cut,now,v) end
    end
    if e.ranged and e.ranged.attacks then
        for i=2,#e.ranged.attacks do apply(e,e.ranged.attacks[i],cut,now,v) end
    end
    if e.template_name=="hero_osnir" then
        apply(e,e.antler_slam,cut,now,v)
        apply(e,e.stampede,cut,now,v)
    end
end
return M

end)()

R.pack.director=(function()
-- Build one threat map for the team. No player rally, path or cooldown writes here.
local M={}
local min,max,abs=math.min,math.max,math.abs
local band=require("bit").band
local function gap(a,b)
    return math.sqrt((a.x-b.x)^2+((a.y-b.y)/.7)^2)
end
local function fit(e)
    return e and e.pos and e.health and not e.health.dead and e.health.hp>0 and not e.pending_removal
        and not (e.unit and e.unit.is_stunned) and not (e.render and e.render.hidden)
end
local function flag(bits,key)
    return type(bits)=="number" and type(key)=="number" and band(bits,key)~=0
end
local function blockable(f)
    local v=f.vis or {}
    return not (flag(v.flags,F_FLYING) or flag(v.flags,F_CLIFF) or flag(v.bans,F_BLOCK)
        or f.enemy.can_be_blocked==false or f.enemy.max_blockers==0)
end
M.blockable=blockable
local function shooter(f)
    if not fit(f) then return end
    for _,a in ipairs(f.ranged and f.ranged.attacks or {}) do
        if not a.disabled and tonumber(a.max_range) and a.max_range>0 then return a end
    end
end
local function lane(P,f)
    local n=f.nav_path
    if not (P and n and n.pi and n.ni and n.ni>0 and P.paths and P.paths[n.pi]) then return end
    local path=P.paths[n.pi][n.spi or 1]
    if not path or not path[n.ni] then return end
    local left=P:nodes_to_goal(n.pi,n.spi or 1,n.ni)
    if not left or left<0 then return end
    local last=P:get_end_node(n.pi) or #path
    local finish=P:get_visible_end_node(n.pi) or last
    if left<=last-n.ni+1 then left=max(0,left-max(0,last-finish)) end
    local stride=tonumber(P.average_node_dist) or 6
    local speed=max(12,tonumber(f.motion and f.motion.max_speed) or 34)
    local dist=left*stride
    local ahead=math.ceil(min(60,dist*.55,speed*1.25)/stride)
    local target=path[min(#path,n.ni+ahead)] or f.pos
    return {f=f,point=target,dist=dist,eta=dist/speed,path=path,node=n.ni,finish=finish,stride=stride,speed=speed,
        urgent=dist<max(125,min(210,speed*3.3)),
        ground=blockable(f),pi=n.pi}
end
local function holding(e,f)
    if e.soldier and e.soldier.target_id==f.id then return true end
    for _,id in pairs(f.enemy.blockers or {}) do
        if id==e.id or id==e then return true end
    end
    return false
end
local function cover(job,soldiers,taken,now)
    for _,e in ipairs(soldiers) do
        local r=e.reinforcement
        local expires=r and r.ts and r.duration and r.ts+r.duration<now+.55
        if not taken[e] and not expires and (holding(e,job.f) or
            (not e.soldier.target_id and not (e.motion and e.motion.arrived==false)
            and e.health.hp/e.health.hp_max>.22 and gap(e.pos,job.point)<30 and job.dist>38)) then
            taken[e]=true
            return e
        end
    end
end
-- Estimate a meeting point on the actual path. Aim farther ahead on long
-- approaches, then converge. A stopped enemy needs a contact, not a lead.
function M.intercept(e,j)
    local f=j.f
    if not j.path or not f.motion or f.unit and f.unit.is_stunned or
        f.enemy.blockers and next(f.enemy.blockers) then return f.pos end
    local speed=max(25,tonumber(e.motion.max_speed) or 60)
    local pos=f.pos
    local t=min(6,gap(e.pos,pos)/speed)
    for i=1,3 do
        local n=min(j.finish,j.node+math.ceil(t*j.speed/j.stride))
        pos=j.path[max(n,j.node)] or f.pos
        t=.5*(t+min(6,gap(e.pos,pos)/speed))
    end
    return pos
end
local function better(a,b)
    if a.eta==b.eta then return a.f.id<b.f.id end
    return a.eta<b.eta
end
function M.assign(R,game,heroes,enemies,states,now)
    local jobs,lanes,soldiers,shots,arrows,free,used={},{},{},{},{},{},{}
    local old=R.jobs or {}
    local fieldTarget=false
    local released={}
    if not R.seenMissiles then R.seenMissiles=setmetatable({},{__mode="k"}) end
    local P=package.loaded.path_db
    local profile=R.pack.tactics.profile
    for _,e in pairs(game.store.entities) do
        if e.bullet and e.bullet.target_id and e.bullet.source_id then
            local t=game.store.entities[e.bullet.target_id]
            local f=game.store.entities[e.bullet.source_id]
            if t and t.hero and f and f.enemy then arrows[t]=f end
            if f and f.hero and not R.seenMissiles[e] then
                R.seenMissiles[e]=true
                released[f]=e
            end
        elseif e.soldier and not e.enemy and not e.hero and e.melee and fit(e) then
            soldiers[#soldiers+1]=e
        end
    end
    for _,e in ipairs(heroes) do
        local s=states[e]
        local manual=(s and s.untilManual and now<s.untilManual) or (game.comfort_orders and game.comfort_orders[e]) or (game.comfort_routes and game.comfort_routes[e])
            or ((e.nav_rally.new or e.motion.arrived==false) and not (s and s.automatic))
        if not manual and fit(e) and not e.hero.disabled and not e.health.ignore_damage then free[e]=true end
    end
    for _,f in ipairs(enemies) do
        local a=shooter(f)
        if a then shots[#shots+1]={f=f,a=a} end
        local ok,job=pcall(lane,P,f)
        if not (ok and job) and blockable(f) then
            -- Summons and stopped combatants can have no current path node.
            job={f=f,point=f.pos,dist=math.huge,eta=math.huge,ground=true,pi=0}
        end
        if type(job)=="table" then
            if job.ground and not job.urgent then fieldTarget=true end
            lanes[#lanes+1]=job
        end
    end
    table.sort(lanes,better)
    table.sort(heroes,function(a,b)return a.id<b.id end)
    for _,j in ipairs(lanes) do
        if j.urgent and j.ground then
            j.cover=cover(j,soldiers,used,now)
            if not j.cover then
                local best,cost=nil,math.huge
                for _,e in ipairs(heroes) do
                    local s=states[e]
                    if free[e] and e.melee and not flag(e.vis and e.vis.flags,F_FLYING)
                        and not (s and s.failed==j.f and now<s.retry) then
                        local p=profile(e)
                        local eta=gap(e.pos,j.point)/max(25,tonumber(e.motion.max_speed) or 70)
                        local score=eta+max(0,eta-j.eta)*5+(p.reach and 1.4 or 0)
                            -e.health.hp/e.health.hp_max-(e.health.armor or 0)
                        if holding(e,j.f) then score=score-10 end
                        if old[e] and old[e].guard and old[e].f==j.f then score=score-.75 end
                        -- Don't abandon a fight for a leak we cannot reach.
                        local plausible=eta<=j.eta+.85 or gap(e.pos,j.f.pos)<70 or holding(e,j.f)
                        if (plausible or not fieldTarget) and score<cost then best,cost=e,score end
                    end
                end
                if best then
                    jobs[best]=setmetatable({guard=true},{__index=j})
                    j.defender=best
                    free[best]=nil
                end
            end
        end
    end
    local load={}
    for _,e in ipairs(heroes) do
        if free[e] then
            local p=profile(e)
            local best,cost=nil,math.huge
            for _,j in ipairs(lanes) do
                local s=states[e]
                if (p.reach and j.path or not p.reach and j.ground) and not (s and s.failed==j.f and now<s.retry) then
                    local score=gap(e.pos,j.point)+min(320,j.eta*11)+(load[j.pi] or 0)*210
                    if j.urgent then score=score-(j.cover and 160 or 460) end
                    if j.defender and not p.reach then score=score+210 end
                    if not p.reach then
                        local d=gap(e.pos,j.f.pos)
                        local imminent=j.urgent and gap(e.pos,j.point)/max(25,tonumber(e.motion.max_speed) or 60)<=j.eta+.85
                        if j.urgent and not imminent and fieldTarget then score=score+2400 end
                        if holding(e,j.f) and d<90 then score=score-1600
                        elseif d<55 then score=score-580
                        elseif d<150 then score=score-185 end
                        if j.f.enemy.blockers and next(j.f.enemy.blockers) and not holding(e,j.f) then score=score+80 end
                        if s and s.transfer==j.f then score=score-100 end
                    end
                    if old[e] and old[e].f==j.f then score=score-55 end
                    if score<cost then best,cost=j,score end
                end
            end
            if best then
                load[best.pi]=(load[best.pi] or 0)+1
                jobs[e]=best
            end
        end
    end
    R.jobs,R.shooters,R.incoming,R.released=jobs,shots,arrows,released
    R.lanes=lanes
end
-- After an actual strike, move the line down the same road only if several
-- ground enemies slipped past. Do not trade a near kill for a lone decoy.
function M.cutoff(R,e,foe)
    local n=foe.nav_path
    if not n or not n.ni or foe.health.hp<=foe.health.hp_max*.22 or foe.boss or foe.enemy.boss then return end
    local first
    for _,j in ipairs(R.lanes or {}) do
        if j.ground and j.path and j.pi==n.pi and j.node>=n.ni+5 and not j.defender and not j.cover
            and not (j.f.enemy.blockers and next(j.f.enemy.blockers)) and fit(j.f) then
            local d=gap(e.pos,j.f.pos)
            if d>40 and d<135 and gap(e.pos,M.intercept(e,j))<210 then
                if first then return first end
                first=j
            end
        end
    end
end
function M.exposed(e,R,now)
    local chosen,dist,outer,score,count=nil,0,0,-1,0
    local body=R.recovery[e]
    for _,q in ipairs(R.shooters or {}) do
        local a,f=q.a,q.f
        local d=gap(e.pos,f.pos)
        local marked=R.incoming[e]==f or a.target_id==e.id or body and body.attacker==f and body.wound and now-body.wound<1.6
        if d>=(tonumber(a.min_range) or 0) and d<=a.max_range+3 then
            local soon=(tonumber(a.ts) or -100)+(tonumber(a.cooldown) or 0)-now
            local value=(marked and 4 or 0)+(soon<.45 and 1 or 0)+d/a.max_range
            count=count+1
            if value>score then chosen,dist,outer,score=f,d,a.max_range,value end
        end
    end
    return chosen,dist,outer,count,score>=4
end
return M

end)()

R.pack.recovery=(function()
-- HP per simulation second. Ordinary attacks and movement do not reset rest.
local M={rest_delay=5, rest_factor=5}
local band=require("bit").band
local floor,min,max=math.floor,math.min,math.max
-- % of actual maximum per second at levels 1 and 10, then the rest multiplier.
local rates={
    hero_bolin={0.23,0.21,1.5},
    hero_illiana={0.33,0.29,2.5},
    hero_zefira={0.53,0.5,3.5},
    hero_myriath={0.49,0.54,3.8},
    hero_ashbite={0.31,0.27,3.2},
    hero_faustus={0.34,0.3,3},
    hero_drakkan={0.39,0.38,3.6},
    hero_osnir={0.42,0.37,4},
    hero_princess={0.61,0.64,4.4},
    hero_oni={0.46,0.4,4.8},
    hero_connor={0.48,0.5,3.2},
    hero_ignus={0.83,0.87,5.6},
    hero_gerald={0.94,0.97,7},
    hero_rhodes={1.15,1.2,7.5},
    hero_malik={0.90,0.84,4.4},
}
local rest={}
for id,v in pairs(rates) do rest[id]=v[3] end
local guests={
    hero_stage_05_alleria={base=.6,rest=2.6},
    hero_stage_22_alleria={base=.8,rest=2.9},
    hero_stage_24_alleria={base=.8,rest=3.1},
    hero_stage_18_denas={base=3.8,rest=6.9},
    hero_stage_15_lord_blackburn={base=3.1,rest=6.1},
}
for id,v in pairs(guests) do rest[id]=v.rest end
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
        e.template_name=="enemy_stage_18_veznan" or e.template_name=="enemy_stage_18_veznan_illusion" or
        (e.template_name or ""):find("boss",1,true)~=nil
end
local function rounded(x) return floor(x*10+.50000001)/10 end
local current
-- One response per original kit. A bonus requires an actual event, never a timer guess.
local function skill(o,id)
    local a=o and o[id]
    if type(a)~="table" or a.disabled then return 0 end
    return min(3,max(0,tonumber(a.level) or 0))
end
local function active(ts,now,duration)
    return ts and ts<=now and now-ts<duration
end
local function personal(e,v,now)
    local name=e.template_name
    local h=e.health
    local close=active(v.close,now,1.8)
    local far=active(v.far,now,2.1)
    local group=active(v.group,now,2.4)
    local hurt=active(v.hit,now,2)
    local block=e.soldier and e.soldier.target_id
    local hp=h.hp/h.hp_max
    local skills=e.hero.skills
    local a,b=skill(skills,"skill_a"),skill(skills,"skill_b")
    -- Only a portion of rank HP improves passive recovery. A wounded front
    -- liner still heals under fire, independently of the five-second rest.
    local factor=1+(v.sustain or 0)
    if not guests[name] then
        local front=current and current.pack.service and current.pack.service.rate(e)>1
        factor=factor*(1+(v.rank or 0)*(front and .018 or .009))
    end
    local extra=0
    if guests[name] then
        if name=="hero_stage_18_denas" then
            if block then extra=1.5 end
        elseif name=="hero_stage_15_lord_blackburn" then
            if close and (group or hp<.6) then extra=1.35 end
        elseif far and not hurt then extra=group and 1 or .5 end
    elseif name=="hero_zefira" then
        if close then extra=h.hp_max*(.006+.0018*a) end
        if hurt and skill(skills,"skill_b")>0 then extra=extra+.2*b end
    elseif name=="hero_bolin" then
        if far and v.distance>=140 then
            if group then extra=.65+.22*a elseif not hurt then extra=.35+.14*b end
        end
    elseif name=="hero_illiana" then
        if far and not hurt then extra=(group and .85 or .45)+.18*a end
    elseif name=="hero_osnir" then
        if far and e.motion and e.motion.arrived==false then extra=.8+.24*b end
    elseif name=="hero_myriath" then
        if close and far then extra=1.6+.24*b elseif close then extra=.55+.15*a end
    elseif name=="hero_ashbite" then
        if group then extra=.85+.2*a end
    elseif name=="hero_faustus" then
        if active(v.kill,now,3) then extra=1.2+.22*b end
    elseif name=="hero_drakkan" then
        if far and v.distance<=100 then extra=1+.22*b end
    elseif name=="hero_gerald" then
        if block then extra=.5+.3*a+(hurt and .3*b or 0) end
    elseif name=="hero_rhodes" then
        if block and hp<.7 then extra=h.hp_max*(.009+.003*b) end
    elseif name=="hero_malik" then
        if block and hp<.6 then extra=h.hp_max*(.0016+.00025*a) end
        if group and close then extra=extra+h.hp_max*(.0014+.00025*b) end
    elseif name=="hero_oni" then
        if close and hp<.55 then extra=.55+.19*b end
    elseif name=="hero_connor" then
        -- A two-way exchange, not a permanent low-HP or damage-taken buff.
        if close and hurt then
            local pressure=min(1,max(0,(.8-hp)/.6))
            extra=h.hp_max*(.004+(.04+.007*a)*pressure*pressure)
        end
    elseif name=="hero_princess" then
        if hurt and close then extra=.85+.28*a elseif active(v.volley,now,2) then extra=.55+.2*b end
    elseif name=="hero_ignus" then
        if group or active(v.kill,now,1.5) then extra=1+.28*b end
    end
    -- Do not multiply temporary combat sustain by the separate rest bonus.
    if name=="hero_connor" then extra=min(extra,h.hp_max*.065/(v.signature or 1)) end
    return factor,extra*(v.signature or 1)
end
-- The UI's A slot corresponds to the soldier's B power in Genesis 3.00.018.
function M.strings()
    local i18n=package.loaded.i18n
    local msgs=i18n and i18n.msgs
    if not msgs then return end
    if msgs.ru then msgs.ru.TOWER_KNIGHTS_4_ULT_DESCRIPTION="Каждый рыцарь в ближнем бою может одновременно сдерживать двух врагов. Удары рыцаря по-прежнему направлены в основную цель." end
    if msgs.en then msgs.en.TOWER_KNIGHTS_4_ULT_DESCRIPTION="Each knight can hold two enemies at once in melee. The knight keeps attacking the primary target." end
    for level=1,3 do
        local key="TOWER_KNIGHTS_4_SKILL_A_"..level.."_DESCRIPTION"
        if msgs.ru then
            msgs.ru[key]=string.format("Рыцари постоянно восстанавливают дополнительно %d ОЗ/с. Пока рыцарь сдерживает врага, бонус составляет %d ОЗ/с.",level*2,level*3)
        end
        if msgs.en then
            msgs.en[key]=string.format("Knights recover an extra %d HP/s. While blocking, this bonus rises to %d HP/s.",level*2,level*3)
        end
    end
end
-- Special regeneration belongs to the unit, independently of healing spells.
-- Values in stock data are HP per pulse, not HP per second.
local traits={
    troll_warrior={3,.5,1.25}, troll_champion={4,.5,1.25},
    troll_pathfinder={3,.5,1.15}, troll_crusher={10,.5,1.32},
    troll_chieftain={8,.5,1.20}, swamp_thing={4,1/3,1.12},
    troll_glider={0,.5,1,.6},
}
-- HP/s by role. Keep armored walls, casters and healers distinct even
-- at the same HP. These rates are stable across the four difficulty tiers.
local fixed={
    goblin=.09, wulf=.12, worg=.38, rider_goblin=.28, orc_warrior=.55,
    orc_wildling=.85, orc_shaman=.16, ogre=2.6, boss=4,
    bandit=.12, crow=.06, crowcaller=.45, blackguard=.32, headhunter=1.35,
    shadow_blades=.18, shadow_archer=.22, demon_flareon=.5, demon_spawn=.72,
    frost_baiter=.14, frost_icecaller=1, frost_brute=.65, troll_boss=8,
    spiderling=.05, leaper_spider=.24, giant_spider=.52, spider_matriarch=1.6,
    son_of_sarelgaz=1.15, boss_spider=4.5,
    demon_imp=.34, demon_hound=.9, demon_lord=1.65, magma_elemental=.8,
    dark_slayer=.35, dark_knight=.48, dark_disciple=.55, tainted_wolf=.7,
    gargoyle=.14, exalted_crow=.08, exalted_crowcaller=.7, darkling=.2,
    exalted_shadow_blades=.4, dark_construct=.5, necromancer=.42,
    exalted_shadow_archer=.35, swamp_husk=.9, dark_sapper=.6, rotten_tree=2.2,
    death_rider=1.3, brigand=.68, skeleton_goat=.1, skeleton_big=.4, skeleton=.12,
    grizzly=3.5, boss_bandit=1, hammercrow=1.75, boss_bandit_spawn=.85,
    crow_alchemist=.45, red_shadow=2.35, trickster=.6,
    twilight_scourger=1, assassin_mantis=2.1, twilight_elite_fury=2.6,
    twilight_avenger=2, twilight_harasser=.82, twilight_scourger_banshee=.1,
    twilight_darkwing=.48, twilight_shredder=.24, twilight_dasher=.65,
    boss_mantis=6, twilight_tideshifter=.85, twilight_elite=1.6,
    jt_boss=6.5, lord_blackburn_boss=3.5,
    bandit_tut=.12, nivus_broom_flying=.1, stage_18_veznan=4, stage_18_veznan_illusion=.6,
}
local aliases={
    boss_stage_08="boss", boss_stage_10="jt_boss", boss_stage_11="boss_spider",
    boss_stage_13="troll_boss", boss_stage_15="lord_blackburn_boss", boss_stage_24="boss_mantis",
    stage_11_spider="giant_spider", frost_baiter_decoy="frost_baiter",
    troll_warrior_stage_13_suicide_glider="troll_warrior",
    ["specials.stage_01.tutorial_bandit"]="bandit_tut",
    ["specials.stage_06.nivus.brooms.enemy"]="nivus_broom_flying",
    ["specials.stage_18.veznan.boss"]="stage_18_veznan_illusion",
    ["specials.stage_18.veznan.boss.real"]="stage_18_veznan",
}
local function kind(e)
    local n=(e.template_name or ""):gsub("^enemy_",""):gsub("_jumper_stage_%d+$","")
        :gsub("_jumper$",""):gsub("_landing$",""):gsub("_dropped$",""):gsub("_watchtower$","")
        :gsub("_stage_13_suicide$","")
    return aliases[n] or n
end
function M.trait(e)
    local id=kind(e)
    local p=traits[id]
    if not p then return end
    local stats=package.loaded["data.balance.balance"]
    local families=stats and stats.enemies
    local family=families and families[id=="swamp_thing" and "dark_army" or "deep_trolls"]
    local stock=family and family[id] and family[id].regeneration
    local amount=stock and stock.health or p[1]
    local interval=stock and stock.cooldown or p[2]
    return p[4] or rounded(amount/interval*p[3]),amount,interval
end
local profiles={}
local function hostileRate(e)
    local name=e.template_name or ""
    local p=profiles[name]
    if not p then
        local rate,pulse,period=M.trait(e)
        local id=kind(e)
        local stats=package.loaded["data.balance.balance"]
        local spec
        if stats then
            for _,group in pairs(stats.enemies or {}) do
                if type(group)=="table" and group[id] then spec=group[id] break end
            end
        end
        p={rate=rate,pulse=pulse,period=period,fixed=fixed[id],speed=tonumber(spec and spec.speed),
            ranged=spec and spec.ranged_attack~=nil,healer=id:find("shaman",1,true) or spec and spec.heal~=nil}
        profiles[name]=p
    end
    if p.rate then return p.rate,true,nil,p end
    if p.fixed then return p.fixed,true end
    -- Compatibility fallback for units from unrecognized mods.
    local h=e.health
    local armor=max(0,min(.95,max(tonumber(h.armor) or 0,tonumber(h.magic_armor) or 0)))
    if M.boss(e) then return max(.6,min(8,h.hp_max*.00055*(1-.25*armor))),true end
    local speed=p.speed or tonumber(e.motion and e.motion.max_speed) or 40
    local weight=(1-.4*armor)*max(.78,min(1.13,1+(40-speed)/190))
    if p.ranged then weight=weight*.83 end
    if p.healer then weight=weight*.55 end
    return max(.03,min(1.2,h.hp_max*.001*weight)),true
end
local treeRecovery={2,2.15,2.35,2.6}
local function base(e,units,roster)
    if not live(e) or e.tower or e.tower_holder or e.barrack then return end
    local h=e.health
    if hostile(e) then return hostileRate(e) end
    if e.hero then
        local level=type(e.hero)=="table" and tonumber(e.hero.level) or 1
        local profile=rates[e.template_name]
        local levelIndex=min(9,max(0,level-1))
        if profile then
            local pct=profile[1]+(profile[2]-profile[1])*levelIndex/9
            local v=roster and roster[e]
            local hp=h.hp_max
            if v and v.rank>0 then
                local stock=max(1,hp-(v.bonus or 0))
                hp=stock+(e.template_name=="hero_malik" and floor(stock*.45+.5) or 0)
            end
            return max(.1,rounded(hp*pct/100))
        end
        local guest=guests[e.template_name]
        local r=guest and guest.base or (e.ranged and .6 or 1.5)
        return rounded(r*(1+levelIndex*.05))
    end
    if e.soldier or e.reinforcement or e.summon or (e.unit and flagged(e,F_FRIEND)) then
        local soldier=type(e.soldier)=="table" and e.soldier
        local source=units and soldier and units[soldier.tower_id]
        local t=source and source.tower
        local r=min(1.8,max(.35,h.hp_max*.008))
        if (h.armor or 0)>=.35 then r=r*1.12 end
        local id=e.template_name or ""
        if (e.ranged and not (soldier and soldier.target_id)) or (t and t.type=="wildcat") then
            r=r*.83
        elseif id:find("paladin",1,true) or id:find("templar",1,true) or id:find("bear",1,true) then
            r=min(3.8,h.hp_max*.0105)
        elseif id:find("clone",1,true) or id:find("husk",1,true) then
            r=r*.70
        elseif h.hp_max>250 then
            r=min(3,h.hp_max*.0055+.55)
        end
        if t and t.type=="tree" then
            r=treeRecovery[t.level or 1] or 2.6
        elseif t and t.type=="miners" and soldier.target_id then
            r=r+.12*min(4,t.level or 1)
        elseif t and t.type=="wildcat" and not soldier.target_id then
            r=r+.08*min(4,t.level or 1)
        end
        local powers=source and source.powers
        if e.reinforcement then
            local name=e.template_name or ""
            if name:find("soldier_reinforcement",1,true) then
                local tier=max(1,min(6,tonumber(e.level) or tonumber(soldier and soldier.level) or 1))
                r=r+.2+.09*(tier-1)
                if h.hp_max>40 and not name:find("special",1,true) then r=r+.18 end
                if (h.armor or 0)>=.35 then r=r+.2 end
                if name:find("special",1,true) then r=r+.35 end
            elseif name:find("soldier_knight_patrol",1,true) then
                r=r+.2+(h.hp_max>100 and .2 or 0)
            end
        end
        local extra=0
        if (t and t.type=="knights") or e.template_name=="soldier_knights_lvl4" then
            local level=skill(e.powers and e.powers.skill_b and e.powers or powers,"skill_b")
            if level>0 then
                local heal=e.timed_attacks and e.timed_attacks.list and e.timed_attacks.list[1]
                if heal and type(heal.hp_ptg)=="number" then
                    heal.disabled,heal.hp_ptg=true,0
                end
                extra=level*(soldier.target_id and 3 or 2)
            end
        elseif t and t.type=="elven_barrack" and not soldier.target_id then
            r=r+.12*skill(powers,"skill_b")
        end
        if t and (t.level or 0)>=3 then
            -- Existing barracks upgrades: brace while blocking, recover while disengaged.
            if t.type=="knights" and soldier.target_id and h.hp<h.hp_max*.5 then
                r=r*(t.level>=4 and 1.65 or 1.35)
            elseif t.type=="elven_barrack" and not soldier.target_id then
                r=r*(t.level>=4 and 1.45 or 1.25)
            end
        end
        return rounded(r),false,extra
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
    current=R
    M.strings()
end
-- Shared by passive and native healing on one vulnerable enemy. A shaman
-- cannot give the recipient another budget. No timers depend on wall time.
function M.limits(e,tier)
    local hp=e.health.hp_max
    tier=max(1,min(4,tonumber(tier) or 2))
    local boss=M.boss(e)
    local lifetime=boss and (.14+.02*tier) or (.30+.05*tier)
    local burst=boss and (.06+.01*tier) or (.16+.02*tier)
    local trait=M.trait(e)
    -- Separate finite stamina against a permanent block. A fifth of
    -- real damage replenishes it. External healing never refills it.
    local reserve=trait and math.ceil(max(.9*hp,18*trait)) or 0
    return floor(hp*lifetime+.00001),floor(hp*burst+.00001),reserve
end
local function account(R,store,e,s,now,dt,rate)
    local h=e.health
    local maximum=h.hp_max
    local removed=s.incoming or 0
    s.incoming=nil
    if not s.maxhp or s.maxhp~=maximum then
        local total,burst,reserve=M.limits(e,store.level_difficulty)
        local spent=s.spent or 0
        s.allowance=max(0,total-spent)
        s.burstLimit=burst
        s.reserveMax=reserve
        s.reserve=min(reserve,s.reserve or reserve)
        s.pool=min(burst,s.pool or burst)
    end
    -- Do not interfere with scripted transitions or rescale a changed health pool.
    if h.ignore_damage or h.invulnerable then return 0 end
    if s.trait then s.reserve=min(s.reserveMax,s.reserve+.2*removed) end
    s.pool=min(s.burstLimit,s.pool+dt*s.burstLimit/8)
    if s.maxhp==maximum then
        local expected=max(1,s.hp-removed)
        local recovered=max(0,h.hp-expected)
        -- The stock troll script may also inject 3/4 HP every half
        -- second. Replace that pulse with our continuous equivalent.
        if s.trait and recovered>0 and recovered<=s.trait.pulse and now>=(s.nativeAfter or 0) then
            h.hp=expected
            s.nativeAfter=now+s.trait.period*.7
            recovered=0
        end
        if recovered>0 then
            local allowed=min(recovered,floor(s.pool),s.allowance)
            h.hp=expected+allowed
            s.allowance=s.allowance-allowed
            s.pool=s.pool-allowed
            s.spent=(s.spent or 0)+allowed
            if not s.trait then
                s.suppressed=now+3
                s.bank=0
            end
            if R.trace and now>=(s.nextLog or 0) then
                R.pack.trace.event(R,e,"enemy-heal",nil,string.format("requested=%d allowed=%d left=%d",recovered,allowed,s.allowance))
                s.nextLog=now+2
            end
        end
    end
    if s.trait then return s.reserve>=1 and s.trait.rate or 0 end
    if s.allowance<1 or now<(s.suppressed or 0) or s.pool<1 then return 0 end
    return rate
end
-- Limit healing that ran earlier in this same simulation tick before
-- the engine tests for a lethal hit. Never apply damage or kill a unit here.
function M.before_damage(R,store)
    if store~=R.battle or store.paused or not R.recovery then return end
    for _,hit in ipairs(store.damage_queue or {}) do
        local e=store.entities[hit.target_id]
        local s=e and e.enemy and R.recovery[e]
        if s and live(e) and s.hp and e.health.hp_max==s.maxhp and
            e.health.hp>s.hp-(s.incoming or 0) and not e.health.ignore_damage and not e.health.invulnerable then
            account(R,store,e,s,store.tick_ts,0,s.rate)
            s.hp=e.health.hp
        end
    end
end
function M.tick(R,store,dt)
    if store.paused or dt<=0 or not store.entities then return end
    local units=store.entities
    for _,e in pairs(units) do
        if e.enemy and R.pressure and R.pressure>0 then R.pack.levels.spawn(R,e) end
        local rate,foe,perk,trait=base(e,units,R.roster)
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
                s={bank=0,quiet=0,trait=trait,spent=0}
                states[e]=s
            end
            if foe then rate=account(R,store,e,s,store.tick_ts,dt,rate) end
            local loss=s.maxhp==h.hp_max and s.hp-h.hp or 0
            -- A hit observed at the end of a long frame cannot give rest credit
            -- for the time before impact. Some summons have no native hit clock.
            local now=store.tick_ts
            local detail=R.roster and R.roster[e]
            local extra=perk or 0
            if detail then
                local factor,bonus=personal(e,detail,now)
                rate,extra=rounded(rate*factor),rounded(bonus)
                s.attacker=detail.attacker
            end
            local stamped=type(stamp)=="number" and stamp>0 and stamp~=s.stamp
                and stamp<=now and stamp>=now-dt-1e-7
            local hit=loss>0 or stamped
            local quiet_dt=dt
            if hit then
                quiet_dt=stamped and min(dt,max(0,now-stamp)) or 0
                s.quiet,s.wound,s.burst=0,now-quiet_dt,max(0,loss)
            end
            s.rate=foe and rate or rounded(rate+extra)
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
                local multiplier=e.hero and (rest[e.template_name] or 3) or M.rest_factor
                local rested=rounded(rate*multiplier)
                local amount=s.bank+(rate+extra)*active+(rested-rate)*fast
                local gain=floor(amount+1e-8)
                if foe and trait then
                    gain=min(gain,floor(s.reserve),max(0,h.hp_max-h.hp))
                    s.reserve=s.reserve-gain
                    s.selfHealed=(s.selfHealed or 0)+gain
                    if s.reserve<1 then s.rate=0 end
                elseif foe then
                    gain=min(gain,s.allowance,floor(s.pool),max(0,h.hp_max-h.hp))
                    s.allowance=s.allowance-gain
                    s.pool=s.pool-gain
                    s.spent=(s.spent or 0)+gain
                    if s.allowance<1 then s.rate=0 end
                end
                if detail then
                    detail.healed=(detail.healed or 0)+min(gain,h.hp_max-h.hp)
                    detail.peak=max(detail.peak or 0,s.rate)
                end
                if gain>0 then h.hp=min(h.hp_max,h.hp+gain) end
                s.bank=max(0,amount-floor(amount+1e-8))
                if h.hp>=h.hp_max then s.bank,s.quiet=0,0
                elseif not foe and s.quiet>=M.rest_delay-1e-8 then s.rate=rounded(rested+extra) end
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
    local key=(ru and 1 or -1)*(floor(rate*100+.5)+1)
    local text=labels[key]
    if not text then
        local n=floor(rate*10+.5)
        text="+"..floor(n/10)..(ru and "," or ".")..(n%10)
        if rate>0 and rate<1 and math.abs(rate-rounded(rate))>.0001 then
            text=string.format("+%.2f",rate)
            if ru then text=text:gsub("%.",",") end
        end
        labels[key]=text
    end
    if rate==0 then
        local s=states and states[e]
        local limited=s and (s.trait and s.reserve and s.reserve<1 or not s.trait and s.allowance and s.allowance<1)
        if limited then text=ru and "лим." or "cap" else text=ru and "пауза" or "wait" end
    end
    local w,h=font:getWidth(text),font:getHeight()
    local wide=e.health.hp_max>=1000
    local career=current and current.roster and current.roster[e]
    local bonus=career and (career.bonus or 0)>0
    local width=bonus and (wide and 18 or 22) or (wide and 24 or 31)
    local scale=min(14.5/h,width/max(1,w))
    local x,y=(wide and 169 or 160)-w*scale,44.5-h*scale*.5
    if current and current.roster and current.roster[e] and g.rectangle then
        local rank,fraction=current.pack.service.progress(current,e)
        if rank then
            for i=1,10 do
                local left=64+(i-1)*10.5
                g.setColor(25,18,14,230)
                g.rectangle("fill",left,53.8,9.5,2.4)
                local filled=i<=rank and 1 or i==rank+1 and fraction or 0
                if filled>0 then
                    if i>5 then g.setColor(110,228,255,255) else g.setColor(255,199,74,255) end
                    g.rectangle("fill",left+.5,54.1,8.5*filled,1.8)
                end
            end
        end
    end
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

end)()

R.pack.lane=(function()
-- The ground mask alone includes build sites and grass. Restrict destinations
-- and connecting segments to the central road, using the level's path samples.
local M={}
local V=require("klua.vector")
local band=require("bit").band
local floor,sqrt=math.floor,math.sqrt
local index,source,map,interior,stage
local function flying(e)
    local f=e.vis and e.vis.flags
    return type(f)=="number" and type(F_FLYING)=="number" and band(f,F_FLYING)~=0
end
local function roads()
    local P=package.loaded.path_db
    if not P or not P.paths or not P.paths[1] or not P.paths[1][1] then return end
    if source==P.paths and map==P.paths[1][1] and stage==M.stage then return index end
    source,map,index,interior,stage=P.paths,P.paths[1][1],{},{},M.stage
    -- Bin ellipses by every 8px tile touched. Fully covered tiles need
    -- one lookup; the irregular edges retain exact distance checks.
    for pi,line in pairs(source) do
        if type(line)=="table" and type(line[1])=="table" then
            local inner={}
            for _,p in ipairs(line[1]) do
                -- Exclude the central spawn and the non-walkable air routes.
                if not (stage==8 and pi==6 and p.x<415)
                    and not (stage==9 and pi>=3 and pi<=8) then
                    local sample={x=p.x,y=p.y,pi=pi}
                    for y=floor((p.y-19.6)/8),floor((p.y+19.6)/8) do
                        local v=math.abs(8*y+4-p.y)
                        local dy=(v+4)/.70
                        local by=math.max(v-4,0)/.70
                        for x=floor((p.x-28)/8),floor((p.x+28)/8) do
                            local id=x+y*8192
                            if not inner[id] then
                                local u=math.abs(8*x+4-p.x)
                                local near=math.max(u-4,0)
                                if near*near+by*by<=784 then
                                    local list=index[id] or {}
                                    index[id]=list
                                    if (u+4)^2+dy*dy<=784 then
                                        inner[id],interior[id]=true,pi
                                        list[#list+1]={pi=pi,full=true}
                                    else
                                        list[#list+1]=sample
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return index
end
local function road(x,y)
    local active=package.loaded.path_db.active_paths
    local id=floor(x/8)+floor(y/8)*8192
    local pi=interior[id]
    if pi and (not active or active[pi]~=false) then return true end
    local list=index[id]
    if not list then return false end
    for _,p in ipairs(list) do
        if not active or active[p.pi]~=false then
            if p.full then return true end
            local dx,dy=p.x-x,(p.y-y)/.70
            if dx*dx+dy*dy<=784 then return true end
        end
    end
    return false
end
local function legal(G,mask,x,y)
    local c=G:cell_type(x,y)
    return c and band(c,mask)~=0 and band(c,TERRAIN_NOWALK or 256)==0 and road(x,y)
end
function M.active(e)
    local G=package.loaded.grid_db
    return not flying(e) and G and G.cell_type and roads()
end
function M.valid(e,p)
    if not M.active(e) then return true end
    return legal(package.loaded.grid_db,e.nav_grid.valid_terrains or TERRAIN_LAND,p.x,p.y)
end
local function clear(G,mask,a,b)
    local dx,dy=b.x-a.x,b.y-a.y
    -- Long legs produced by waypoint smoothing can clip a narrow outside
    -- corner between two coarse samples. Keep short grid searches cheap.
    local length=sqrt(dx*dx+dy*dy)
    local n=math.ceil(length/(length>12 and .85 or 3))
    for i=1,n do
        if not legal(G,mask,a.x+dx*i/n,a.y+dy*i/n) then return false end
    end
    return true
end
function M.clear(e,a,b)
    return not M.active(e) or clear(package.loaded.grid_db,e.nav_grid.valid_terrains or TERRAIN_LAND,a,b)
end
-- One search tree per origin. Alternatives reuse the frontier. Long searches
-- resume in slices. Only the current AI decision can issue a movement order.
local offsets={{8,0,1},{-8,0,-1},{0,8,4096},{0,-8,-4096},
    {8,8,4097},{8,-8,-4095},{-8,8,4095},{-8,-8,-4097}}
local function finish(G,mask,a,b,node)
    local rev={b}
    while node.parent do rev[#rev+1]=node node=node.parent end
    local out,last={},a
    local k=#rev
    while k>0 do
        -- Grow and bisect a visible prefix instead of rescanning every
        -- increasingly long segment along a straight section.
        local j,stride=k,1
        while j>1 do
            local probe=math.max(1,j-stride)
            if clear(G,mask,last,rev[probe]) then
                j=probe stride=stride*2
            elseif stride==1 then break
            else stride=floor(stride/2) end
        end
        last=rev[j]
        out[#out+1]=V.v(last.x,last.y)
        k=j-1
    end
    return out
end
local function bend(G,mask,a,b,search)
    local queue,seen=search.queue,search.visited
    if not queue then
        local first={x=a.x,y=a.y,id=0}
        queue,seen={first},{[0]=first}
        search.queue,search.visited,search.first=queue,seen,1
    else
        local best
        local dx,dy=b.x-a.x,b.y-a.y
        for y=math.ceil((dy-13)/8),floor((dy+13)/8) do
            for key=4096*y+math.ceil((dx-13)/8),4096*y+floor((dx+13)/8) do
                local q=seen[key]
                if q and q.order and q.order<search.first and (not best or q.order<best.order)
                    and clear(G,mask,q,b) then best=q end
            end
        end
        if best then return finish(G,mask,a,b,best) end
    end
    local first=search.first
    while first<=#queue and first<5200 do
        if search.clock and first%32==1 and search.clock()>=search.deadline then
            search.first,search.pending=first,true
            return
        end
        local p=queue[first]
        if math.abs(p.x-b.x)<=13 and math.abs(p.y-b.y)<=13 and clear(G,mask,p,b) then
            search.first=first
            return finish(G,mask,a,b,p)
        end
        first=first+1
        for _,d in ipairs(offsets) do
            local id=p.id+d[3]
            if seen[id]==nil then
                local x,y=p.x+d[1],p.y+d[2]
                if not legal(G,mask,x,y) then
                    seen[id]=false
                else
                    local q={x=x,y=y,id=id,parent=p,order=#queue+1}
                    if clear(G,mask,p,q) then
                        seen[id]=q queue[q.order]=q
                    end
                end
            end
        end
    end
    search.first=first
end
-- No movement here. Advance the frontier between tactical evaluations,
-- even when the original enemy has already gone. Never retain a target.
function M.grow(e,s,clock,deadline)
    if not s.pending or not s.queue or not M.active(e) then return end
    s.clock,s.deadline,s.pending=clock,deadline,false
    bend(package.loaded.grid_db,s.mask,s.origin,{x=1e7,y=1e7},s)
    s.resumed=true
end
function M.route(e,a,b,allowBend,search)
    local G=require("grid_db")
    local mask=e.nav_grid.valid_terrains or TERRAIN_LAND
    -- Airborne units with a native direct-flight flag only need a legal
    -- destination. Their AI has already filtered terrain in path().
    if search and e.nav_grid.ignore_waypoints and flying(e) then return {V.v(b.x,b.y)} end
    if not M.active(e) then return G:find_waypoints(a,e.nav_rally.center,b,mask) end
    if not legal(G,mask,b.x,b.y) or not legal(G,mask,a.x,a.y) then return end
    if clear(G,mask,a,b) then return {V.v(b.x,b.y)} end
    if not allowBend or e.nav_grid.ignore_waypoints then return end
    if search then
        local way=bend(G,mask,a,b,search)
        if way and search.resumed then
            local prev=a
            for _,p in ipairs(way) do
                if not clear(G,mask,prev,p) then search.invalid=true return end
                prev=p
            end
        end
        return way
    end
    local path=G:find_waypoints(a,e.nav_rally.center,b,mask)
    local last=a
    for _,q in ipairs(path or {}) do
        if not clear(G,mask,last,q) then return bend(G,mask,a,b,{}) end
        last=q
    end
    if last==a or not clear(G,mask,last,b) then return bend(G,mask,a,b,{}) end
    return path
end
-- A melee slot or a knockback can deposit a soldier inside NOWALK. Walk the
-- short distance to the nearest strip. Never teleport or cross a second gap.
function M.exit(e,threats)
    local a=e.pos
    if M.valid(e,a) then return end
    local G=package.loaded.grid_db
    local mask=e.nav_grid.valid_terrains or TERRAIN_LAND
    local start=G:cell_type(a.x,a.y)
    local best,cost
    local function danger(x,y)
        local total=0
        for _,f in ipairs(threats or {}) do
            local dx,dy=x-f.pos.x,(y-f.pos.y)/.7
            total=total+math.max(0,65-sqrt(dx*dx+dy*dy))*2.4
        end
        return total
    end
    for d=4,(M.stage==9 and 224 or 176),4 do
        for i=0,23 do
            local angle=i*math.pi/12
            local dx,dy=math.cos(angle),.7*math.sin(angle)
            local x,y=a.x+d*dx,a.y+d*dy
            if legal(G,mask,x,y) then
                local ok=true
                local entered,walkable=false,false
                for j=2,d,2 do
                    local px,py=a.x+j*dx,a.y+j*dy
                    local c=G:cell_type(px,py)
                    if entered and not road(px,py) then ok=false break end
                    if c and band(c,mask)~=0 and band(c,TERRAIN_NOWALK or 256)==0 then
                        walkable=true
                        entered=entered or road(px,py)
                    elseif walkable or c~=start then ok=false break end
                end
                if ok then
                    local score=d+danger(x,y)
                    if not cost or score<cost then best,cost=V.v(x,y),score end
                end
            end
        end
        if best and cost<=d+4 then break end
    end
    return best
end
-- Rally slots can displace an allied squad even after a valid click.
-- Only change detached, walking-capable soldiers, never tower entities or cinematics.
function M.squads(R,st)
    if st.tick_ts<(R.nextSquad or 0) then return end
    R.nextSquad=st.tick_ts+.22
    for _,e in pairs(st.entities) do
        local r=e.nav_rally
        if not e.enemy and not e.hero and not e.tower and (e.reinforcement or e.soldier or e.summon)
            and e.nav_grid and r and r.pos and r.center and e.pos and e.health and not e.health.dead
            and not e.in_cinematic and not e.health.ignore_damage and not e.pending_removal
            and e.motion and not (e.unit and e.unit.is_stunned)
            and not (e.soldier and e.soldier.target_id) and M.active(e) then
            local dest,path
            if not M.valid(e,e.pos) and e.motion.arrived~=false and not r.new then
                dest=M.exit(e)
                if dest then path={dest} end
            elseif M.valid(e,e.pos) and not M.valid(e,r.pos) then
                dest=M.exit({pos=r.pos,nav_grid=e.nav_grid,vis=e.vis})
                if dest then path=M.route(e,e.pos,dest,true) end
                if not path then dest=V.v(e.pos.x,e.pos.y) path={} end
            elseif r.new and M.valid(e,e.pos) then
                local prev=e.pos
                for _,p in ipairs(e.nav_grid.waypoints or {}) do
                    if not M.clear(e,prev,p) then prev=nil break end
                    prev=p
                end
                if not prev or not M.clear(e,prev,r.pos) then
                    dest=r.pos path=M.route(e,e.pos,dest,true)
                    if not path then dest=V.v(e.pos.x,e.pos.y) path={} end
                end
            end
            if path then
                r.pos,r.center,r.new=V.v(dest.x,dest.y),V.v(dest.x,dest.y),true
                e.nav_grid.waypoints=path
            end
        end
    end
end
-- Native blocking walks straight to a separate slot, bypassing rally paths.
-- Keep the block and its orientation. Move only the allied endpoint.
local function slot(e,f,p,...)
    if not (p and p.x and e and not e.enemy and e.soldier and e.nav_grid and e.pos
        and not e.in_cinematic and f and f.enemy and f.pos and M.active(e)
        and M.valid(e,e.pos)) or M.clear(e,e.pos,p) then return p,... end
    local a,b=e.pos,f.pos
    local function fit(q)
        if M.valid(e,q) and M.clear(e,a,q) then return q end
    end
    for i=1,8 do
        local t=i/8
        local q=fit(V.v(p.x+(b.x-p.x)*t,p.y+(b.y-p.y)*t))
        if q then return q,... end
    end
    -- A bend can keep the enemy's position itself out of reach.
    -- Stop on our side of it, without reissuing a move every frame.
    for i=1,7 do
        local t=i/8
        local q=fit(V.v(b.x+(a.x-b.x)*t,b.y+(a.y-b.y)*t))
        if q then return q,... end
    end
    return V.v(a.x,a.y),...
end
function M.bind(gui,st)
    M.stage=st and st.level_idx
    roads()
    local U=package.loaded.utils
    if U and U.melee_slot_position and U.melee_slot_position~=M.slotHook then
        local original=U.melee_slot_position
        M.slotHook=function(e,f,...)
            return slot(e,f,original(e,f,...))
        end
        U.melee_slot_position=M.slotHook
    end
    if gui._lane93 then return end
    gui._lane93=true
    for _,k in ipairs({"q_can_set_hero_rally","q_can_set_re_rally"}) do
        local check=gui[k]
        if check then
            gui[k]=function(ctx,...)
                if not check(ctx,...) then return false end
                local e=gui.selected_entity
                if not e or not e.nav_grid or not M.active(e) then return true end
                local x,y=gui:s2g(ctx)
                if ctx.rally_point_snap then x,y=ctx.rally_point_snap.wx,ctx.rally_point_snap.wy end
                local b=V.v(x,y)
                ctx.cached_waypoints=M.route(e,e.pos,b,true)
                return ctx.cached_waypoints~=nil
            end
        end
    end
end
return M

end)()

R.pack.strike=(function()
-- Resolve a released melee swing in the normal damage pass. Walking does not
-- grant immunity. A swing can miss, and is never paid twice by this observer.
local M={}
local band=require("bit").band
local min,max=math.min,math.max
local function live(e)
    local h=e and e.health
    return h and e.pos and h.hp>0 and not h.dead and not h.ignore_damage and not h.invulnerable
        and not e.pending_removal and not (e.render and e.render.hidden) and not e.in_cinematic
end
local function moving(e)
    return (e.nav_rally and e.nav_rally.new) or e.motion and e.motion.arrived==false
end
local function gap(a,b)
    return math.sqrt((a.x-b.x)^2+((a.y-b.y)/.7)^2)
end
local function allowed(f,e,a)
    local vis=e.vis or {}
    return live(e) and not e.enemy and not (e.dodge and e.dodge.active)
        and not (e.hero and e.hero.disabled)
        and band(vis.flags or 0,F_FLYING or 0)==0
        and band(vis.flags or 0,a.vis_bans or 0)==0
        and band(vis.bans or 0,a.vis_flags or 0)==0
        and not (f.unit and f.unit.is_stunned)
end
local function reach(f,a)
    return max(28,min(90,tonumber(a.max_range) or tonumber(f.melee.range) or 46))
end
local function hit(R,st,s)
    local f,e,a=s.foe,s.unit,s.attack
    if not live(f) or not allowed(f,e,a) or a.disabled or st.entities[e.id]~=e or st.entities[f.id]~=f then return end
    for _,id in ipairs(f.enemy.blockers or {}) do if id==e.id and not s.pass then return end end
    if not s.pass and not s.moved and not moving(e) then return end
    for _,d in ipairs(st.damage_queue) do
        if d.source_id==f.id and d.target_id==e.id then return end
    end
    if gap(f.pos,e.pos)>s.range then
        R.pack.trace.event(R,e,"swing-miss",f)
        return
    end
    local db=package.loaded.entity_db
    if not db or not db.create_entity then return end
    local d=db:create_entity("damage")
    d.source_id,d.target_id,d.damage_type=f.id,e.id,a.damage_type or DAMAGE_PHYSICAL
    local high=math.floor(a.damage_max)
    local low=min(high,math.floor(a.damage_min or high))
    d.value=math.ceil(math.random(low,high)*(tonumber(f.unit and f.unit.damage_factor) or 1))
    st.damage_queue[#st.damage_queue+1]=d
    R.pack.trace.event(R,e,"swing-contact",f,"range="..s.range)
end
local function ordinary(a)
    return not a.disabled and not a.instakill and not a.hit_times and not a.fn_damage
        and not a.fn_can and not a.mod and a.type~="area"
        and type(a.damage_max)=="number" and a.damage_max>0 and type(a.cooldown)=="number"
        and a.cooldown>0 and type(a.hit_time)=="number" and a.hit_time>0
        and (not a.damage_type or a.damage_type==DAMAGE_PHYSICAL or a.damage_type==DAMAGE_MAGICAL)
end
function M.before(R,st)
    if R.battle~=st or st.paused or not st.damage_queue then return end
    local now=st.tick_ts
    local watches=R.swings
    local runners={}
    for _,e in pairs(st.entities) do
        if (e.hero or e.soldier or e.reinforcement or e.summon) and e.id and live(e)
            and moving(e) and e.nav_rally and not e.enemy then runners[#runners+1]=e end
    end
    for f,s in pairs(watches) do
        if not live(f) or st.entities[f.id]~=f or not live(s.unit) or f.unit and f.unit.is_stunned then
            watches[f]=nil
        else
            s.moved=s.moved or moving(s.unit)
            if now+1e-6>=s.at then
                watches[f]=nil
                hit(R,st,s)
            end
        end
    end
    for _,f in pairs(st.entities) do
        if type(f.enemy)=="table" and f.melee and f.melee.attacks and live(f)
            and not watches[f] and not (f.unit and f.unit.is_stunned) then
            local blockers=f.enemy.blockers or {}
            local e=st.entities[blockers[1]]
            local first=f.melee.attacks[1]
            local a=first
            if e then
                for _,atk in ipairs(f.melee.attacks) do
                    if ordinary(atk) and (not a or (atk.ts or -1)>(a.ts or -1)) then a=atk end
                end
            end
            if a and ordinary(a) then
                local stamp=a.ts or -100
                local dist=reach(f,a)
                local pass=false
                if not e and #runners>0 and #blockers==0 and now-stamp>=a.cooldown
                    and not f.ranged and not f.boss and not f.enemy.boss and not f.enemy.hold_advance
                    and not (f.unit and f.unit.is_silent) and (not a.chance or a.chance>=1) and not a.shared_cooldown then
                    local best=dist
                    for _,u in ipairs(runners) do
                        local d=gap(f.pos,u.pos)
                        if d<=best and allowed(f,u,a) then best,e=d,u end
                    end
                    if e then pass=true stamp=now a.ts=now end
                end
                if e and stamp>=0 and stamp<=now and now<stamp+a.hit_time and allowed(f,e,a)
                    and (e.hero or e.soldier or e.summon or e.reinforcement) then
                    watches[f]={foe=f,unit=e,attack=a,at=stamp+a.hit_time,range=dist,pass=pass}
                end
            end
        end
    end
end
-- Estimate the last useful instant to disengage, with one planner tick of slack.
function M.danger(R,e,now)
    local best,left,outer
    for f,s in pairs(R.swings or {}) do
        if s.unit==e and live(f) and not (f.unit and f.unit.is_stunned) then
            local diff=s.range-gap(f.pos,e.pos)
            local t=s.at-now
            if diff>=-2 and t>0 and t<=(max(0,diff)+6)/max(1,e.motion.max_speed or 65)+.115
                and (not left or t<left) then best,left,outer=f,t,s.range end
        end
    end
    return best,outer,left
end
return M

end)()

R.pack.panel=(function()
-- Shared, selected-unit readout in the stock 390 x 59 infobar.
local M={}
local min,max=math.min,math.max
local function num(n,ru,places)
    local s=string.format("%."..(places or 1).."f",n)
    if ru then s=s:gsub("%.",",") end
    return s
end
local function pct(n,ru)
    local x=n*100
    return num(x,ru,math.abs(x-math.floor(x+.5))<.001 and 0 or 1).."%"
end
local function attack(e)
    local melee=e.soldier and e.soldier.target_id or e.enemy and e.enemy.blockers and e.enemy.blockers[1]
    local first=melee and e.melee or e.ranged
    local second=first==e.ranged and e.melee or e.ranged
    for i=1,2 do
        local lane=i==1 and first or second
        local chosen
        for _,a in ipairs(lane and lane.attacks or {}) do
            if not a.disabled and type(a.cooldown)=="number" and a.cooldown>0 then
                if a.basic_attack then chosen=a break end
                chosen=chosen or a
            end
        end
        if chosen then
            local shared=chosen.shared_cooldown and type(lane.cooldown)=="number" and lane.cooldown>0
            return chosen,shared and lane or chosen
        end
    end
end
function M.data(R,e)
    local a,clock=attack(e)
    local v=R.roster and R.roster[e]
    local field=v and v.fields and v.fields[clock]
    local cd=clock and clock.cooldown
    local original=field and field.cooldown and field.cooldown.base or cd
    local h=e.health
    local wall=e.template_name=="hero_malik"
    local bonus=v and (v.bonus or 0) or 0
    if wall then bonus=bonus-math.floor((h.hp_max-bonus)*.45+.5) end
    return {speed=cd and 1/cd,haste=cd and original/cd-1 or 0,range=a and a.max_range,
        armor=tonumber(h.armor) or 0,magic=tonumber(h.magic_armor) or 0,
        bonus=max(0,bonus),rank=v and v.rank,cd=cd,heal=R.pack.recovery.rate(e)}
end
-- Replace the bands, not the physical and magic shield icons. The lives of
-- selected enemies stay in the top row. The same view is reused for towers.
function M.bind(bar,gui)
    for _,kind in ipairs({1,2}) do
        local group=bar:ci("infobar_stats_type_"..kind)
        for _,child in ipairs(group and group.children or {}) do
            local id=child.id or ""
            if child.draw and (id:match("^armor_.*%d%d$") or id=="armor" or id=="respawn" or id=="respawn_icon") then
                local draw=child.draw
                function child:draw(...)
                    local e=gui.selected_entity
                    if not M.unit(gui,e) then return draw(self,...) end
                end
            end
        end
    end
end
function M.unit(gui,e)
    return e and (e.hero or e.enemy or e.soldier or e.reinforcement or e.summon)
        and e.health and e.health.hp_max and not e.health.dead and not gui.gui_hud_hidden
        and not e.tower and not e.pending_removal
end
function M.draw(R,bar,gui,g,font,e,ru)
    if not font or not M.unit(gui,e) then return end
    local d=M.data(R,e)
    R.pack.recovery.draw(g,font,e,ru)
    local function label(s,x,y,width,h,r,b,c)
        local k=min(h/font:getHeight(),width/max(1,font:getWidth(s)))
        local left,top=x+(width-k*font:getWidth(s))*.5,y+(h-k*font:getHeight())*.5
        g.setFont(font)
        g.setColor(12,10,19,255)
        g.print(s,left-1,top,0,k,k)
        g.print(s,left+1,top,0,k,k)
        g.print(s,left,top+1,0,k,k)
        g.print(s,left,top-1,0,k,k)
        g.setColor(r,b,c,255)
        g.print(s,left,top,0,k,k)
    end
    label(pct(d.armor,ru),275,8,43,17,255,225,164)
    label(pct(d.magic,ru),275,31,43,17,140,237,255)
    local speed=d.speed and num(d.speed,ru,2)..(ru and "/с" or "/s") or "—"
    label(speed,323,d.rank and 9 or 32,58,16,255,248,218)
    if d.rank then
        label("+"..pct(d.haste,ru),325,31,54,15,163,250,134)
        if d.bonus>0 then
            local wide=e.health.hp_max>=1000
            label("+"..d.bonus,wide and 131 or 118,38,18,13,255,225,129)
        end
    end
    if not gui.comfort_tooltip or not bar.screen_to_view or not love.mouse then return end
    local x,y=bar:screen_to_view(love.mouse.getPosition())
    if x<60 or x>384 or y<6 or y>58 then return end
    local lines={}
    if d.rank then
        local rank,fraction,wave,cost=R.pack.service.progress(R,e)
        local v=R.roster[e]
        lines[#lines+1]=(ru and "Ветеранство " or "Veterancy ")..rank.."/"..R.pack.service.maxRank
        if cost then
            lines[#lines+1]=(ru and "Опыт " or "XP ")..math.floor(v.xp).."/"..cost
                ..(wave>0 and ((ru and " · с волны " or " · wave ")..wave) or "")
        end
        lines[#lines+1]=(ru and "ОЗ " or "HP ")..(e.health.hp_max-d.bonus).." + "..d.bonus
            ..(ru and "   Урон ×" or "   Damage ×")..num(v.dmg or 1,ru,2)
        lines[#lines+1]=(ru and "Перезарядка умений до −" or "Skill cooldown up to −")..pct(v.hasteSkill or 0,ru)
        if R.pack.service.rate(e)>1 then
            lines[#lines+1]=(ru and "Опыт за урон ×" or "Damage XP ×")..num(R.pack.service.rate(e),ru,2)
        end
        if v.castCut and v.castCut>0 then
            lines[#lines+1]=(ru and "Время применения −" or "Cast time −")..pct(v.castCut,ru)
        end
        if rank>=6 then
            lines[#lines+1]=(ru and "Лечение приёма ×" or "Situational healing ×")..num(v.signature,ru,2)
                ..(v.move and v.move>0 and ((ru and "   Ход +" or "   Move +")..pct(v.move,ru)) or "")
        end
    end
    if d.cd then
        lines[#lines+1]=(ru and "Атака каждые " or "Attack every ")..num(d.cd,ru,2)..(ru and " с" or " s")
            ..(d.range and ((ru and " · Дальность " or " · Range ")..math.floor(d.range+.5)) or "")
    end
    lines[#lines+1]=(ru and "Физ. защита " or "Armor ")..pct(d.armor,ru)..(ru and "   Маг. защита " or "   Magic resist ")..pct(d.magic,ru)
    if d.heal then lines[#lines+1]=(ru and "Восстановление " or "Regeneration ")..num(d.heal,ru,2)..(ru and " ОЗ/с" or " HP/s") end
    gui.comfort_tooltip(bar,190,e.hero and -50 or -3,ru and "Характеристики" or "Statistics",table.concat(lines,"\n"))
end
return M

end)()

R.pack.cadence=(function()
-- Match the simulation's internal skill IDs. Some positions in the
-- radial menu have a different ID (for example the archer stun).
local M={}
local slots={archers={a="C",c="A"},culverine={a="C",c="A"},knights={a="B",b="A"}}
local names={light_priestess="PRIESTESS",sunray_master="SUNRAY"}
-- Preserve the first purchase and trim later recovery only where the
-- damage, area or control improvement leaves room for more casts.
local curves={
    archers={a={15,14,13}},
    ranger={a={15,14,13},b={25,23,21}},
    catapult={a={15,14,13}},
    wizard={a={20,18,16},c={25,23,21}},
    forger={a={18,17,16},b={20,19,18}},
    culverine={a={16,15,14}},
    light_priestess={a={12,11,10}},
    alchemist={a={15,14,13}},
    tree={a={20,19,18},c={14,13,12}},
    miners={a={20,19,18}},
    wildcat={a={15,14,13},b={12,11,10}},
    sniper={b={12,11,10}},
}
local function adjust(powers,kind)
    for slot,curve in pairs(curves[kind]) do
        local p=powers["skill_"..slot]
        local cd=p and p.cooldown
        if type(cd)=="table" and cd[1]==curve[1] then
            -- Do not overwrite another mod's custom cooldown table.
            if (cd[2]==cd[1] and cd[3]==cd[1]) then
                cd[2],cd[3]=curve[2],curve[3]
            end
        end
    end
end
local seen=setmetatable({},{__mode="k"})
function M.apply(e)
    local kind=type(e.tower)=="table" and e.tower.type
    if not kind then kind=(e.template_name or ""):match("^[%a]+_(.+)_lvl4$") end
    if not curves[kind] or not e.powers then return end
    if seen[e]~=e.powers then
        adjust(e.powers,kind)
        seen[e]=e.powers
    end
    -- Archers have scalar timers. The second attack belongs to the stun.
    -- Never change the timestamp, the first attack or the other tower.
    if kind=="archers" then
        local power=e.powers.skill_a
        local level=power and power.level
        local shot=e.attacks and e.attacks.list and e.attacks.list[2]
        local cd=shot and shot.cooldown
        if level and (cd==15 or cd==14 or cd==13) then
            local interval=curves.archers.a[level] or 15
            shot.cooldown=interval
            if type(power.cooldown)=="number" then power.cooldown=interval end
        end
    end
end
local function number(n,ru)
    local v=tostring(n)
    if ru then v=v:gsub("%.",",") end
    return v
end
local function value(x,i)
    if type(x)=="table" then return x[i] end
    return x
end
local function seconds(n,ru)
    return number(n,ru)..(ru and " с." or "s.")
end
local function timing(k,slot,p,i,ru,b)
    if k=="knights" and slot=="b" then return end -- continuous recovery
    if k=="elven_barrack" and slot=="a" then
        return (ru and "Шанс " or "Chance ")..math.floor(p.chance[i]*100+.5).."%."
    end
    if k=="sunray_master" and slot=="a" then
        return (ru and "Возрождение " or "Respawn ")..seconds(value(p.soldier.dead_lifetime,i),ru)
    end
    if k=="miners" and slot=="c" then
        return (ru and "Добыча раз в " or "Income every ")..seconds(value(b.gold_generation.tick_cooldown,4),ru)
    end
    local cd=value(p.cooldown,i)
    if type(cd)~="number" then return end
    if k=="archers" and slot=="a" and cd==15 then cd=curves.archers.a[i] end
    -- These descriptions already interpolate the actual cooldown or respawn.
    if k=="catapult" and slot=="c" or k=="tree" and slot=="b" or k=="alchemist" and slot=="b" then return end
    return (ru and "Перезарядка " or "Cooldown ")..seconds(cd,ru)
end
local original=setmetatable({},{__mode="k"})
local function describe(msgs,key,hint)
    local text=msgs and msgs[key]
    if type(text)~="string" or not hint then return end
    local base=original[msgs] or {}
    original[msgs]=base
    if not base[key] or text~=base[key].output then base[key]={input=text} end
    local entry=base[key]
    entry.output=hint.." "..entry.input
    msgs[key]=entry.output
end
function M.install()
    local stats=package.loaded["data.balance.balance"]
    local lang=package.loaded.i18n
    local msgs=lang and lang.msgs
    if not stats or not stats.towers then return end
    -- The stock English rank III trap reads rank II's timer.
    local trap="TOWER_CATAPULT_4_SKILL_C_3_DESCRIPTION"
    if msgs and msgs.en and type(msgs.en[trap])=="string" then
        msgs.en[trap]=msgs.en[trap]:gsub("skill_c%.cooldown%[2%]","skill_c.cooldown[3]")
    end
    if msgs and stats.specials then
        local stage=stats.specials.stage_23
        local bear=stage and stage.druid and stage.druid.bear
        if bear and bear.respawn_time then
            for i=1,2 do
                local key="TOWER_STAGE_23_DRUID_SKILL_B_"..i.."_DESCRIPTION"
                describe(msgs.ru,key,"Возрождение "..seconds(bear.respawn_time,true))
                describe(msgs.en,key,"Respawn "..seconds(bear.respawn_time,false))
            end
        end
    end
    for kind,b in pairs(stats.towers) do
        if curves[kind] then
            adjust(b,kind)
            -- Entity templates can hold copies made before mod initialization.
            local db=package.loaded.entity_db
            if db and db.get_template then
                local ok,tower=pcall(db.get_template,db,"tower_"..kind.."_lvl4")
                if ok and tower and tower.powers then adjust(tower.powers,kind) end
                if kind=="wildcat" or kind=="tree" then
                    local valid,unit=pcall(db.get_template,db,"soldier_"..kind.."_lvl4")
                    if valid and unit and unit.powers then adjust(unit.powers,kind) end
                end
            end
        end
        if type(b)=="table" and b.skill_a and msgs then
            local name=names[kind] or kind:upper()
            for _,slot in ipairs({"a","b","c"}) do
                local p=b["skill_"..slot]
                local ui=slots[kind] and slots[kind][slot] or slot:upper()
                for i=1,p and type(p.price)=="table" and #p.price or 0 do
                    local key="TOWER_"..name.."_4_SKILL_"..ui.."_"..i.."_DESCRIPTION"
                    describe(msgs.ru,key,timing(kind,slot,p,i,true,b))
                    describe(msgs.en,key,timing(kind,slot,p,i,false,b))
                end
            end
        end
    end
end
return M

end)()

R.pack.discount=(function()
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

end)()

R.pack.tactics=(function()
-- Team assignments and local footwork. Combat scripts own targeting, damage, stuns and skill costs.
local M={}
local min,max,abs,sqrt=math.min,math.max,math.abs,math.sqrt
local V=require("klua.vector")
local bit=require("bit")
local function point(p) return V.v(p.x,p.y) end
local function gap(p,q)
    local x,y=p.x-q.x,(p.y-q.y)/.7
    return sqrt(x*x+y*y)
end
-- Per-kit safe HP fraction, engagement band, step length and preferred spacing.
-- Disengage and re-entry thresholds differ to avoid oscillation when wounded.
local profiles={
    hero_bolin   ={style="gunner", low=.43, resume=.74, min=70, reach=200, step=42, band=.83},
    hero_illiana ={style="archer", low=.46, resume=.76, min=70, reach=165, step=24, band=.84},
    hero_zefira  ={style="hammer", low=.42, resume=.76, min=70, reach=150, step=23, band=.78},
    hero_myriath ={style="mirror", low=.43, resume=.72, min=70, reach=125, step=17, band=.85},
    hero_osnir   ={style="runner", low=.36, resume=.67, min=80, reach=200, step=46, band=.76},
    hero_ashbite ={style="flame",  low=.34, resume=.66, min=50, reach=220, step=40, band=.65},
    hero_faustus ={style="venom",  low=.38, resume=.68, min=50, reach=220, step=34, band=.78},
    hero_drakkan ={style="blink",  low=.37, resume=.69, min=50, reach=220, step=29, band=.64},
    hero_gerald  ={style="shield", low=.26, resume=.56, step=19},
    hero_rhodes  ={style="guard",  low=.24, resume=.55, step=16},
    hero_connor  ={style="risk",   low=.18, resume=.46, step=26},
    hero_malik   ={style="cleave", low=.21, resume=.42, step=17},
    hero_oni     ={style="duel",   low=.30, resume=.58, step=24},
    hero_ignus   ={style="burn",   low=.35, resume=.64, step=30},
    hero_princess={style="parry",  low=.37, resume=.67, step=25},
}
M.profiles=profiles
-- Additional, scripted allies use the same commands only when the game exposes a controllable rally.
M.guests={
    hero_stage_05_alleria={style="archer",low=.42,resume=.73,min=70,reach=150,step=25,band=.84},
    hero_stage_22_alleria={style="archer",low=.44,resume=.77,min=70,reach=200,step=35,band=.87},
    hero_stage_24_alleria={style="archer",low=.44,resume=.77,min=70,reach=200,step=35,band=.87},
    hero_stage_18_denas={style="shield",low=.27,resume=.56,step=22},
    hero_stage_15_lord_blackburn={style="cleave",low=.31,resume=.63,step=22},
}
function M.profile(e) return profiles[e.template_name] or M.guests[e.template_name] end
local states
-- Only undo a value this controller still owns. A slow or a native speed
-- change applied during the burst takes precedence.
local function clear_step(e,s)
    local m=e.motion
    if m and m.max_speed and s.accelerated and s.normal and abs(m.max_speed-s.accelerated)<.001 then m.max_speed=s.normal end
    s.normal,s.accelerated,s.untilStep=nil,nil,nil
end
function M.expire(R,st)
    for e,s in pairs(R.steps or {}) do
        if not s.untilStep or st.tick_ts>=s.untilStep or not e.motion or not e.nav_rally
            or e.health.dead or e.health.hp<=0 or (e.unit and e.unit.is_stunned)
            or e.motion.arrived and not e.nav_rally.new or st.entities[e.id]~=e then
            clear_step(e,s)
            R.steps[e]=nil
        end
    end
end
local function accelerate(e,s,p,now,len)
    local dx,dy=p.x-e.pos.x,(p.y-e.pos.y)/.7
    local reverse=s.dx and now-s.stepped<2 and dx*s.dx+dy*s.dy<0
    s.dx,s.dy,s.stepped=dx,dy,now
    clear_step(e,s)
    local speed=e.motion.max_speed
    if not speed or speed<=0 or len>98 or len<7 or now<(s.recoverStep or 0) then return end
    s.normal=speed
    local record=s.R.roster and s.R.roster[e]
    local ranged=M.profile(e) and M.profile(e).reach
    local boost=ranged and (reverse and 1.10 or 1.06) or (reverse and 1.16 or 1.12)
    s.accelerated=min(speed,record and record.walk or speed)*boost
    s.untilStep=now+min(.38,len/s.accelerated)
    s.recoverStep=now+.46
    e.motion.max_speed=s.accelerated
    s.R.steps[e]=s
end
function M.start(R)
    M.lane=R.pack.lane
    for e,s in pairs(R.steps or {}) do clear_step(e,s) end
    R.steps={}
    states=setmetatable({}, {__mode="k"})
    R.next_plan,R.tactic_error,R.jobs,R.incoming=0,nil,{},{}
end
M.manual_seconds=3.5
function M.manual(e,cancel,stamp)
    if not (e and e.hero and states) then return end
    local old=states[e]
    if old and old.normal then clear_step(e,old) old.R.steps[e]=nil end
    local untilTime=old and old.untilManual
    if not cancel then untilTime=(stamp or 0)+M.manual_seconds end
    states[e]={untilManual=untilTime}
    return untilTime
end
local function alive(e)
    local h=e and e.health
    return e and e.pos and h and not h.dead and (h.hp or 0)>0 and (h.hp_max or 0)>0
        and not e.pending_removal
end
local function stunned(e) return e.unit and e.unit.is_stunned end
local function ground(e)
    local f=e.vis and e.vis.flags
    return not (type(f)=="number" and type(F_FLYING)=="number" and bit.band(f,F_FLYING)~=0)
end
local function basic(list)
    local fallback
    for _,a in ipairs(list or {}) do
        if not a.disabled then
            if a.basic_attack then return a end
            fallback=fallback or a
        end
    end
    return fallback
end
local function ready(a,now)
    return a and not a.disabled and type(a.cooldown)=="number"
        and (type(a.ts)~="number" or a.ts+a.cooldown<=now)
end
local function observe(list,s,now,kind)
    for idx,a in ipairs(list or {}) do
        local ts=a.ts
        if type(ts)=="number" and ts<=now and not a.disabled then
            local prev=s.stamps[a]
            s.stamps[a]=ts
            if prev and ts>prev and now-ts<2 then
                local wind=tonumber(a.cast_time) or tonumber(a.throw_time) or tonumber(a.hit_time)
                    or tonumber(a.shoot_time) or (kind=="skill" and .36 or .3)
                local release=ts+wind+.035
                if s.R.trace and (kind=="skill" or idx>1) then
                    s.R.pack.trace.event(s.R,s.e,"ability-clock",nil,kind..idx.." cd="..tostring(a.cooldown))
                end
                s.busy=max(s.busy,release)
                if kind~="skill" and (a.basic_attack or a==list[1]) then
                    s.strike=release
                    s.next_hit=ts+(tonumber(a.cooldown) or 1.5)
                end
            end
        end
    end
end
-- Shorten only the tail of a single, identified basic attack. A projectile in
-- flight or applied melee damage is required. Never alter the attack timer.
local function recover_frames(e,s,R,now)
    local sp=e.render and e.render.sprites and e.render.sprites[1]
    if not sp or sp.loop or sp.loop_forced or type(sp.ts)~="number" or type(sp.name)~="string"
        or sp.ts==s.trimmed or sp.ts>now or now-sp.ts>1.45 or stunned(e) then return end
    if sp.name:find("skill",1,true) or sp.name:find("cast",1,true) or sp.name:find("special",1,true) then return end
    local record=R.roster and R.roster[e]
    local ranged=R.released and R.released[e]
    local shot=ranged and basic(e.ranged and e.ranged.attacks)
    local melee=record and record.close and record.close>=sp.ts and basic(e.melee and e.melee.attacks)
    local a=shot or melee
    if not a or a.disabled or a.hit_times or a.shoot_times or type(a.loops)=="number" and a.loops>1
        or type(a.animation)~="string" or not (sp.name==a.animation or sp.name:sub(1,#a.animation+1)==a.animation.."_")
        or not a.basic_attack and a~=(shot and e.ranged or e.melee).attacks[1] then return end
    local impact=tonumber(shot and a.shoot_time or a.hit_time)
    if not impact or now-sp.ts<impact+.025 or type(a.ts)~="number" or a.ts<sp.ts-.09 then return end
    if shot and (not a.bullet or ranged.template_name~=a.bullet) then return end
    local frames=shot and 3 or 2
    if record and record.rank>=8 then frames=frames+(record.rank==10 and 2 or 1) end
    sp.ts=sp.ts-frames/(FPS or 30)
    s.trimmed=sp.ts
    if R.trace then R.pack.trace.event(R,e,"short-recovery",nil,"frames="..frames) end
end

local function casting(e,now,s)
    local sp=e.render and e.render.sprites and e.render.sprites[1]
    if not sp then return false end
    local n=sp.name
    if type(n)~="string" or type(sp.ts)~="number" then return false end
    local age=now-sp.ts
    if age<0 then return false end
    if n:find("skill",1,true) or n:find("ult",1,true) or n:find("cast",1,true)
        or n:find("special",1,true) or n:find("teleport",1,true) then return age<1.6 end
    -- A new close threat must not cancel an arrow that has yet to leave the bow.
    if n:find("attack",1,true) or n:find("shoot",1,true) then
        local shot=basic(e.ranged and e.ranged.attacks)
        local hit=basic(e.melee and e.melee.attacks)
        local before=shot and shot.shoot_time or hit and hit.hit_time
        return age<min(.65,tonumber(before) or .27) and not (s.strike and s.strike<=now)
    end
    return false
end

-- Never initiate a move into a hit that can finish this hero. Keep this
-- separate from the current melee target: the dangerous attacker can be second.
local function lethal_at(e,pos,enemies)
    local closest,dist=nil,math.huge
    for _,other in ipairs(enemies) do
        local d=gap(pos,other.pos)
        if d<dist and d<90 and not stunned(other) and ground(other) then
            local a=basic(other.melee and other.melee.attacks)
            local range=other.melee and tonumber(other.melee.range) or 0
            if a and d<max(68,range) and e.health.hp<=(tonumber(a.damage_max) or 0)*1.12 then
                closest,dist=other,d
            end
        end
    end
    return closest,dist
end
local function threats(e,enemies,groundOnly)
    local nearest,d,count,pack=nil,math.huge,0,0
    for _,f in ipairs(enemies) do
        local r=gap(e.pos,f.pos)
        if (not groundOnly or ground(f)) and (r<d or r==d and nearest and (f.id or 0)<(nearest.id or 0)) then nearest,d=f,r end
        if r<78 then count=count+1 end
        if r<145 then pack=pack+1 end
    end
    return nearest,d,count,pack
end
local function risk(p,enemies,omit)
    local cost=0
    for _,f in ipairs(enemies) do
        if f~=omit then
            local d=gap(p,f.pos)
            if d<125 then cost=cost+max(0,115-d)*.35+max(0,72-d)*2.5 end
        end
    end
    return cost
end
local function traversable(grid,mask,p)
    if type(mask)~="number" or not grid.cell_type then return true end
    local cell=grid:cell_type(p.x,p.y)
    return cell and bit.band(cell,mask)~=0 and (not TERRAIN_NOWALK or bit.band(cell,TERRAIN_NOWALK)==0)
end
local function path(e,from,p,transfer,search)
    local grid=require("grid_db")
    local mask=e.nav_grid.valid_terrains or TERRAIN_LAND
    if not traversable(grid,mask,p) then return end
    local route
    if M.lane then route=M.lane.route(e,from,p,transfer,search)
    else route=grid:find_waypoints(from,e.nav_rally.center,p,mask) end
    if not route or #route==0 then return end
    local len,prev=0,from
    for _,node in ipairs(route) do
        if not (node.x and node.y) then return end
        local length=gap(prev,node)
        if ground(e) and length>4 then
            local sections=math.ceil(length/4)
            for i=1,sections-1 do
                local t=i/sections
                local sample=V.v(prev.x+(node.x-prev.x)*t,prev.y+(node.y-prev.y)*t)
                if not traversable(grid,mask,sample) then return end
            end
        end
        if not traversable(grid,mask,node) then return end
        len=len+length
        prev=node
    end
    -- Refuse detours round walls, even when the end cell is close in a straight line.
    if len>gap(from,p)*(transfer and 2.45 or 1.6)+18 then return end
    return route
end
local function move(e,s,p,now,prechecked)
    if gap(e.pos,p)<7 then return false end
    local way=prechecked or path(e,e.pos,p)
    if not way then return false end
    local rally=e.nav_rally
    local length,prev=0,e.pos
    for _,q in ipairs(way) do length=length+gap(prev,q) prev=q end
    accelerate(e,s,p,now,length)
    e.nav_grid.waypoints=way
    rally.center,rally.pos=point(p),point(p)
    rally.move_order,rally.new=0,true
    s.last=point(p)
    s.moved=true
    s.automatic=true
    s.wait=now+.2
    return true
end
local function cancel_approach(e,s,now)
    -- Only discard waypoints that this controller issued.
    if not s.automatic then return end
    clear_step(e,s)
    local rally=e.nav_rally
    rally.pos,rally.center=point(e.pos),point(e.pos)
    e.nav_grid.waypoints={}
    rally.move_order,rally.new=0,true
    s.last,s.automatic,s.wait=point(e.pos),nil,now+.25
end
-- Sample the backward arc. Penalize both the new position and the path across it.
local angles={0,.48,-.48,.94,-.94,1.36,-1.36}
local steps={1,.72,.48}
local escapeAngles={0,.32,-.32,.64,-.64,.96,-.96,1.25,-1.25,1.52,-1.52}
local escapeSteps={1,.72,.48,.34,.25}
local function back(e,s,f,enemies,now,dest,limit,emergency)
    local dx,dy=e.pos.x-f.pos.x,(e.pos.y-f.pos.y)/.7
    local d=sqrt(dx*dx+dy*dy)
    if d<.01 then dx,dy=-1,0 else dx,dy=dx/d,dy/d end
    -- A small shuffle inside melee reach cancels a blow but doesn't avoid one.
    local breakout=emergency and e.template_name=="hero_connor" and e.soldier and e.soldier.target_id and d<=62
        and max(70,(tonumber(f.melee and f.melee.range) or 46)+12) or 0
    local options={}
    local step=max(14,dest-d)
    local present=risk(e.pos,enemies,f)
    local function crossfire(pos)
        local danger=0
        for _,q in ipairs(s.R.shooters or {}) do
            local r=gap(pos,q.f.pos)
            if r>=(q.a.min_range or 0) and r<=q.a.max_range+3 then
                danger=danger+50+(q.a.max_range-r)*.22
            end
        end
        return danger
    end
    for _,scale in ipairs(emergency and escapeSteps or steps) do
        for _,theta in ipairs(emergency and escapeAngles or angles) do
            local c,b=math.cos(theta),math.sin(theta)
            local p=V.v(e.pos.x+(dx*c-dy*b)*step*scale,e.pos.y+.7*(dy*c+dx*b)*step*scale)
            local dist=gap(p,f.pos)
            local home=gap(p,s.home)
            local cost=risk(p,enemies,f)
            local mid=V.v((p.x+e.pos.x)*.5,(p.y+e.pos.y)*.5)
            if dist>=max(breakout,d+7) and dist<=limit and cost<=present+6 and risk(mid,enemies,f)<=present+10
                and home<=(emergency and 215 or 150) then
                local score=abs(dist-dest)+home*.08+cost*2+abs(theta)*6+crossfire(p)
                options[#options+1]={p=p,score=score}
            end
        end
    end
    table.sort(options,function(a,b)return a.score<b.score end)
    local grid,tries=require("grid_db"),0
    for _,candidate in ipairs(options) do
        -- Off-road cells must not consume the pathfinding budget.
        if traversable(grid,e.nav_grid.valid_terrains,candidate.p) and (not M.lane or M.lane.valid(e,candidate.p)) then
            if move(e,s,candidate.p,now) then return true end
            tries=tries+1
            if tries>=9 then break end
        end
    end
    -- At the edge of the assigned area, turn sideways instead of getting pinned.
    -- The midpoint must stay clear of contact and other enemies.
    if d>42 and gap(e.pos,s.home)>75 then
        for _,theta in ipairs({1.63,-1.63,1.82,-1.82,1.96,-1.96}) do
            local c,b=math.cos(theta),math.sin(theta)
            local length=min(96,max(68,d+9))
            local p=V.v(e.pos.x+(dx*c-dy*b)*length,e.pos.y+.7*(dy*c+dx*b)*length)
            local mid=V.v((p.x+e.pos.x)*.5,(p.y+e.pos.y)*.5)
            if gap(p,s.home)<=(emergency and 215 or 150)
                and gap(p,f.pos)>max(breakout,d+8) and gap(p,f.pos)<=limit and gap(mid,f.pos)>50
                and risk(p,enemies,f)<=present+4 and risk(mid,enemies,f)<=present+6
                and move(e,s,p,now) then return true end
        end
    end
    -- At an inside corner the nine longest options can all cut grass.
    -- Check smaller, chiefly lateral steps before giving up the retreat.
    if emergency then
        local budget=8
        for _,len in ipairs({52,36,24,16,10}) do
            for _,theta in ipairs({1.57,-1.57,.79,-.79,0,1.94,-1.94,2.24,-2.24}) do
                local c,b=math.cos(theta),math.sin(theta)
                local q=V.v(e.pos.x+(dx*c-dy*b)*len,e.pos.y+.7*(dy*c+dx*b)*len)
                if gap(q,f.pos)>max(breakout,d+7) and gap(q,f.pos)<=limit and gap(q,s.home)<=215
                    and risk(q,enemies,f)<=present+4 and traversable(grid,e.nav_grid.valid_terrains,q) and (not M.lane or M.lane.valid(e,q)) then
                    if move(e,s,q,now) then return true end
                    budget=budget-1
                    if budget==0 then s.wait=now+.3 return false end
                end
            end
        end
    end
    s.wait=now+.3
    return false
end
local function close_point(e,f,keep)
    local d=gap(e.pos,f.pos)
    if d<=keep then return point(e.pos) end
    return V.v(f.pos.x+(e.pos.x-f.pos.x)*keep/d,f.pos.y+(e.pos.y-f.pos.y)*keep/d)
end

-- Leave the actual hammer to the hero script. Abort the approach if the
-- attack stops being safe. A new stun or a completed attack starts the peel.
local function hammer(e,s,f,d,pack,enemies,now,R)
    local skill=e.hero.skills and e.hero.skills.skill_a
    local a=e.melee and e.melee.attacks and e.melee.attacks[2]
    if s.dive then
        local done=not a or a.ts~=s.hammer or stunned(f) or now>s.dive
            or f~=s.victim or pack>1 or e.health.hp<e.health.hp_max*.56
        if not done then return true end
        s.dive,s.victim,s.lock=nil,nil,now+3
        if d<100 then back(e,s,f,enemies,now,117,146) end
        return true
    end
    if not skill or skill.disabled or (skill.level or 0)<1 or not ready(a,now)
        or now<(s.lock or 0) or d>110 or pack>1 or not ground(f)
        or R.pack.recovery.boss(f) or f.health.ignore_damage or stunned(f)
        or e.health.hp<e.health.hp_max*.78 then return false end
    local p=close_point(e,f,24)
    if gap(p,s.home)>110 or risk(p,enemies,f)>0 or lethal_at(e,p,enemies) or gap(p,e.pos)<8 and d>50 then return false end
    local out=gap(p,e.pos)<8 or path(e,e.pos,p)
    local escape=d>=78 and e.pos or V.v(f.pos.x-108,f.pos.y)
    if not out or not path(e,p,escape) then return false end
    if out==true or move(e,s,p,now,out) then
        s.reason='hammer'
        s.dive,s.hammer,s.victim=now+gap(e.pos,p)/70+1.35,a.ts,f
        return true
    end
    return false
end

-- Buy the native caster a short window when the group it needs is in range.
-- No injected casts or cooldown edits. Yield once per ready period.
local function cast_window(e,s,now,pack,d,enemies)
    local list=e.timed_attacks and e.timed_attacks.list
    if not list then return end
    for _,a in ipairs(list) do
        local wind=tonumber(a.cast_time) or tonumber(a.shoot_time) or tonumber(a.hit_time)
        local outer=tonumber(a.max_range) or tonumber(a.range) or tonumber(a.detection_radius) or tonumber(a.detection_range)
        if ready(a,now) and (wind or outer) and s.reserved[a]~=(a.ts or false) then
            local count=0
            for _,other in ipairs(enemies) do
                local r=gap(e.pos,other.pos)
                if r>=(tonumber(a.min_range) or 0) and r<=(outer or 125) then count=count+1 end
            end
            if count>=(tonumber(a.min_targets) or 1) then
                s.reserved[a]=a.ts or false
                s.reason="cast-window"
                s.busy=now+min(.75,(wind or .24)+.06)
                return true
            end
        end
    end
end

local function ranged(e,s,p,f,d,pack,enemies,now,R)
    local shot=basic(e.ranged and e.ranged.attacks)
    local inner=shot and shot.min_range or p.min
    local reach=shot and shot.max_range or p.reach
    local band=reach*p.band
    if p.style=="hammer" and hammer(e,s,f,d,pack,enemies,now,R) then return end
    if p.style=="mirror" and pack>1 then band=reach*.91 end
    if p.style=="flame" and pack>2 then band=reach*.60 end
    if p.style=="venom" and (f.health.hp/f.health.hp_max)<.35 then band=reach*.7 end
    if p.style=="blink" and pack>1 then
        local pulse=e.hero.skills and e.hero.skills.skill_b
        band=pulse and not pulse.disabled and (pulse.level or 0)>0 and pack>=3 and 84 or reach*.8
    end
    if p.style=="gunner" and f.ranged then band=reach*.91 end
    if p.style=="archer" and pack>1 then band=reach*.9 end
    if p.style=="runner" and pack>1 then band=reach*.88 end
    band=max(inner+12,min(reach-6,band))
    local released=s.strike and s.strike<=now and now-s.strike<.6
    -- Close the gap only back toward the player's post. Never pursue a runner off lane.
    if d>reach and gap(s.home,e.pos)>22 and gap(s.home,f.pos)<reach
        and gap(s.home,f.pos)>inner+22 and risk(s.home,enemies,nil)<9 then
        move(e,s,s.home,now)
    elseif d<inner+12 or (p.style=="runner" and d<inner+23) then
        back(e,s,f,enemies,now,band,reach-4)
        s.strike=nil
    elseif p.style=="gunner" and d<=reach and ready(shot,now) then
        s.reason="rifle-ready"
    elseif cast_window(e,s,now,pack,d,enemies) then
        return
    elseif released and d<band-9 then
        local interval=max(.18,(s.next_hit or now+.5)-now-.12)
        local travel=min(p.step,(e.motion.max_speed or 65)*interval)
        if travel>=8 then
            s.reason="kite"
            back(e,s,f,enemies,now,min(band,d+travel),reach-4)
        end
        s.strike=nil
    end
end

local function melee(e,s,p,f,d,near,enemies,now)
    if not ground(f) then return end
    local style=p.style
    if s.return_at then
        if now<s.return_at then return end
        s.return_at=nil
        if d>38 and gap(s.home,f.pos)<105 and near<3 then
            local q=close_point(e,f,style=="guard" and 39 or 26)
            if risk(q,enemies,f)<60 and not lethal_at(e,q,enemies) and move(e,s,q,now) then return end
        end
        if d>58 then s.regroup=true end
        return
    end
    if s.regroup and gap(e.pos,s.home)>18 and gap(e.pos,f.pos)>46 then
        -- Back to the assigned road, never chase an enemy past it.
        if near<2 and risk(s.home,enemies,f)<70 and not lethal_at(e,s.home,enemies) then
            if move(e,s,s.home,now) then s.regroup=nil end
        end
        return
    end
    if d<46 then s.regroup=nil end
    -- Intercept a lone straggler just outside native block radius, but keep
    -- defenders near their post. Only consent to one small approach per cooldown.
    local fence=(style=="guard" or style=="shield") and 64 or 88
    if d>(style=="risk" and 37 or 52) and d<fence and gap(s.home,f.pos)<fence and not s.strike
        and now>=(s.intercept or 0) and e.health.hp>e.health.hp_max*p.resume
        and not f.boss and not f.enemy.boss and not f.health.ignore_damage
        and not (e.soldier and e.soldier.target_id) then
        local q=close_point(e,f,28)
        if risk(q,enemies,f)<20 and not lethal_at(e,q,enemies) and move(e,s,q,now) then
            s.intercept=now+2.5
            return
        end
    end
    if not s.strike or now<s.strike then return end
    s.strike=nil
    local attack=basic(f.melee and f.melee.attacks)
    if not attack or stunned(f) or d>58 then return end
    -- Only give up a block to evade a plausible counterattack. A stunned
    -- target or an enemy still on cooldown is a window for another free hit.
    local nextEnemy=(tonumber(attack.ts) or -100)+(tonumber(attack.cooldown) or 0)
    local nextSelf=s.next_hit or now+1
    if nextEnemy>nextSelf then return end
    if near>=2 and cast_window(e,s,now,near,d,enemies) then return end
    local hp=e.health.hp/e.health.hp_max
    local allies=f.enemy and f.enemy.blockers
    local solo=type(allies)=="table" and #allies==1 and allies[1]==e.id
    if (style=="shield" and solo and hp>.5) or (style=="guard" and near>=2) then return end
    if e.template_name=="hero_malik" and e.soldier and e.soldier.target_id then
        -- A timestamp is not an impact. Keep the hammer in contact until
        -- there is real damage and an actual counterattack to evade.
        s.reason="hold-hammer"
        return
    end
    if (style=="cleave" or style=="burn") and near>=2 and hp>.55 then return end
    if style=="duel" and f.health.hp/f.health.hp_max<.25 then return end
    if style=="parry" and e.dodge and (e.dodge.active or e.dodge.counter_attack_pending) then return end
    -- Connor needs contact for his counter and combat recovery. Break away
    -- from a real threat, never on a prediction from his own swing clock.
    if style=="risk" then s.reason="hold-contact" return end
    local span=max(54,(tonumber(f.melee.range) or 40)+8,d+p.step)
    if span>90 then return end
    local speed=max(25,tonumber(e.motion.max_speed) or 60)
    local budget=(nextSelf-now-.06)*speed
    local contact=style=="guard" and 39 or 26
    if budget<span-d+span-contact then span=min(span,(budget+d+contact)/2) end
    if span<max(50,(tonumber(f.melee.range) or 40)+2) then return end
    if back(e,s,f,enemies,now,span,94) then
        s.reason="bait"
        s.return_at=max(now+.2,nextSelf-(gap(s.last,f.pos)-contact)/speed-.06)
    end
end
-- Only commit to legal destinations. Block along the path, not behind a runner.
local function redeploy(e,s,p,j,enemies,now)
    local f=j.f
    local aim=not p.reach and s.R.pack.director.intercept(e,j) or j.point
    local keep=not j.guard and p.reach and p.reach*p.band or 0
    local dx,dy=e.pos.x-aim.x,(e.pos.y-aim.y)/.7
    local length=max(.01,sqrt(dx*dx+dy*dy))
    dx,dy=dx/length,dy/length
    local candidates={}
    if keep>0 then
        for _,theta in ipairs({0,.52,-.52,1.05,-1.05,1.57,-1.57,2.1,-2.1,3.14}) do
            local c,b=math.cos(theta),math.sin(theta)
            local pos=V.v(aim.x+keep*(dx*c-dy*b),aim.y+.7*keep*(dy*c+dx*b))
            local riskHere=risk(pos,enemies,nil)
            local archers=0
            for _,shot in ipairs(s.R.shooters) do
                local d=gap(pos,shot.f.pos)
                if d>= (shot.a.min_range or 0) and d<=shot.a.max_range then archers=archers+1 end
            end
            if riskHere<34 and not lethal_at(e,pos,enemies) then
                candidates[#candidates+1]={pos=pos,cost=gap(pos,e.pos)+riskHere*3+archers*95}
            end
        end
        table.sort(candidates,function(a,b)return a.cost<b.cost end)
    else
        local close=close_point(e,f,21)
        for _,pos in ipairs({aim,close,f.pos,V.v(aim.x+14,aim.y),V.v(aim.x-14,aim.y),
            V.v(aim.x,aim.y+10),V.v(aim.x,aim.y-10)}) do
            if j.guard or s.fearless or not lethal_at(e,pos,enemies) then candidates[#candidates+1]={pos=pos} end
        end
    end
    local R=s.R
    local search=s.tree
    local mask=e.nav_grid.valid_terrains or TERRAIN_LAND
    if not search or search.invalid or search.origin.x~=e.pos.x or search.origin.y~=e.pos.y
        or mask~=search.mask or now>search.expires then
        search={origin=point(e.pos),mask=mask,expires=now+.65}
    else search.resumed=true end
    search.pending=false
    if R.routeClock and M.lane and M.lane.grow then
        search.clock=R.routeClock
        local start=search.clock()
        search.deadline=start+math.min(.0016,math.max(0,R.routeBudget))
        search.started=start
    end
    s.tree=nil
    local function done()
        if search.clock then
            R.routeBudget=R.routeBudget-(search.clock()-search.started)
        end
        return true
    end
    for _,q in ipairs(candidates) do
        if gap(e.pos,q.pos)<8 then return done() end
        local route=path(e,e.pos,q.pos,true,search)
        if route and move(e,s,q.pos,now,route) then
            s.home,s.transfer,s.failed=point(q.pos),f,nil
            s.trackAt=now+.65
            s.return_at,s.regroup,s.dive=nil,nil,nil
            return done()
        end
    end
    -- Approach the last bend from the road side when the final node is off-screen.
    if j.guard then
        for _,len in ipairs({32,58,86}) do
            for _,theta in ipairs({0,.6,-.6,1.3,-1.3}) do
                local c,b=math.cos(theta),math.sin(theta)
                local q=V.v(f.pos.x+len*(dx*c-dy*b),f.pos.y+.7*len*(dy*c+dx*b))
                if gap(q,f.pos)<gap(e.pos,f.pos)-7 then
                    local route=path(e,e.pos,q,true,search)
                    if route and move(e,s,q,now,route) then
                        s.home,s.transfer,s.failed=point(q),f,nil
                        return done()
                    end
                end
            end
        end
    end
    done()
    if search.pending or search.invalid then
        if not search.invalid then s.tree=search end
        s.guardAt,s.reason=now+.08,"route-pending"
        return false
    end
    s.failed,s.retry,s.reason=f,now+.65,"no-route"
    return false
end

-- Gerald's death handler tests slot 3 with a strict elapsed > cooldown.
-- It owns the revival, knockback, healing and clock. Never synthesize a proc.
local function relic_ready(e,now)
    if e.template_name~="hero_gerald" then return false end
    local skill=e.hero.skills and e.hero.skills.skill_c
    local a=e.timed_attacks and e.timed_attacks.list and e.timed_attacks.list[3]
    if not skill or skill.disabled or not a or a.disabled then return false end
    local level=tonumber(skill.level)
    if level and level<=0 or not level and a.disabled~=false then return false end
    return type(a.ts)=="number" and type(a.cooldown)=="number" and a.cooldown>0 and now-a.ts>a.cooldown
end
local function plan(e,p,game,R,enemies,now)
    local rally=e.nav_rally
    local shot=basic(e.ranged and e.ranged.attacks)
    if p.reach and shot and shot.max_range and shot.max_range>0 and p.reach~=shot.max_range then
        p=setmetatable({reach=shot.max_range},{__index=p})
    end
    local s=states[e]
    if not s then s={} states[e]=s end
    s.R,s.e=R,e
    s.reason,s.foe="idle",nil
    if s.untilManual and now<s.untilManual then s.reason="manual" return end
    s.untilManual=nil
    local function reset()
        s.home=point(rally.center)
        s.last=point(rally.center)
        s.busy=0
        s.automatic,s.victim,s.lock,s.intercept,s.next_hit=nil,nil,nil,nil,nil
        s.transfer,s.trackAt,s.cutUntil=nil,nil,nil
        s.stamps,s.reserved,s.regroup={},{},nil
        s.wait=now
        s.manual,s.dive,s.return_at,s.strike,s.healing,s.breakAt=nil,nil,nil,nil,nil,nil
    end
    if (game.comfort_orders and game.comfort_orders[e]) or
        (game.comfort_routes and game.comfort_routes[e]) then
        s.manual,s.home,s.reason=true,nil,'manual'
        return
    end
    if not s.home or gap(s.last,rally.center)>2 then reset() end
    observe(e.ranged and e.ranged.attacks,s,now,"shot")
    observe(e.melee and e.melee.attacks,s,now,"hit")
    observe(e.timed_attacks and e.timed_attacks.list,s,now,"skill")
    recover_frames(e,s,R,now)
    if s.strike and now-s.strike>.65 then s.strike=nil end
    if stunned(e) or e.health.ignore_damage or e.hero.disabled then s.reason="disabled" return end
    local hpRatio=e.health.hp/e.health.hp_max
    local pressed=p.reach and hpRatio<.53 and e.soldier and e.soldier.target_id
    local job=R.jobs[e]
    local berserker=p.style=="risk"
    local parry=berserker and e.dodge and (e.dodge.active or e.dodge.counter_attack_pending)
    local fearless=relic_ready(e,now)
    s.fearless=fearless
    if fearless then
        s.healing,s.return_at,s.regroup,s.breakAt=nil,nil,nil,nil
    end
    local record=R.roster and R.roster[e]
    if record and record.casting then
        s.reason="cast-locked"
        return
    end
    local winding=now<s.busy or casting(e,now,s)
    if winding then s.reason="windup" return end
    if M.lane and not M.lane.valid(e,e.pos) and not e.in_cinematic and not rally.new
        and (e.motion.arrived~=false or pressed) and now>=(s.checkEdge or 0) then
        s.checkEdge=now+.35
        local dest=M.lane.exit(e,enemies)
        if dest and move(e,s,dest,now,{dest}) then
            s.home,s.reason=point(dest),"road-return"
            return
        end
    end
    if R.pack.strike and not fearless and not (job and job.guard) and not parry and not rally.new and e.motion.arrived~=false
        and not e.in_cinematic then
        local threat,radius,remaining=R.pack.strike.danger(R,e,now)
        local canEscape=threat and ((radius+5-gap(e.pos,threat.pos))<=max(0,remaining-.04)*(e.motion.max_speed or 65)*1.12)
        local hammerReady=e.template_name=="hero_malik" and e.soldier and e.soldier.target_id and
            (not record or not record.close or now-record.close>1 or record.lastTarget~=e.soldier.target_id)
        if threat and (p.reach or canEscape and not hammerReady or lethal_at(e,e.pos,enemies)) and not (s.dodgeUntil and now<s.dodgeUntil)
            and (not berserker or hpRatio<=p.low or lethal_at(e,e.pos,enemies))
            and (p.reach or hpRatio<p.resume or not (p.style=="shield" or p.style=="guard")) then
            local dest=math.max(radius+12,p.reach and p.min+12 or 0)
            if back(e,s,threat,enemies,now,dest,math.max(dest+42,120),true) then
                s.reason,s.foe,s.dodgeUntil="sidestep",threat,now+remaining+.12
                s.dive,s.strike=nil,nil
                if not p.reach then s.return_at=s.dodgeUntil end
                return
            end
        end
    end
    local archer,dist,outer,pressure,focused=R.pack.director.exposed(e,R,now)
    local crossfire=p.reach and (pressure>=3 or pressure>=2 and focused and hpRatio<.65)
    local walking=rally.new or (e.motion.arrived==false and not (e.soldier and e.soldier.target_id))
    if walking and not s.automatic then s.reason="player-move" return end
    if not walking then s.automatic,s.transfer=nil,nil end
    local j=R.jobs[e]
    if j and j.guard and (not (e.soldier and e.soldier.target_id)
        or e.soldier.target_id==j.f.id or gap(e.pos,j.f.pos)<90
        or j.eta and j.eta>gap(e.pos,j.point)/max(25,e.motion.max_speed or 60)) then
        s.reason,s.foe="last-line",j.f
        s.healing,s.return_at,s.dive,s.strike=nil,nil,nil,nil
        local engaged=e.soldier and e.soldier.target_id==j.f.id
        if engaged or gap(e.pos,j.f.pos)<30 or gap(e.pos,j.point)<16 then
            if walking and gap(s.last,j.f.pos)>44 then cancel_approach(e,s,now) end
            return
        end
        if walking and s.transfer==j.f and gap(s.last,j.point)<42 then return end
        if now>=(s.guardAt or 0) then
            s.guardAt=now+.34
            redeploy(e,s,p,j,enemies,now)
        end
        return
    end
    local f,d,near,pack=threats(e,enemies,not p.reach)
    local blocked=e.soldier and game.store.entities[e.soldier.target_id]
    if not p.reach and alive(blocked) and gap(e.pos,blocked.pos)>95 then blocked=nil end
    if not p.reach and alive(blocked) and blocked.enemy and ground(blocked) then
        f,d=blocked,gap(e.pos,blocked.pos)
    end
    s.foe=f
    s.reason=f and "engage" or "idle"
    local shooters,marked=pressure,focused
    local hp=e.health.hp/e.health.hp_max
    local body=R.recovery[e]
    local burst=body and body.wound and now-body.wound<1.2 and body.burst/e.health.hp_max or 0
    local lethal,reach=lethal_at(e,e.pos,enemies)
    if lethal then f,d=lethal,reach end
    -- Re-evaluate only our own approach. Do not interrupt a manual route,
    -- another retreat in progress, or a skill whose windup is still active.
    local abort=s.dive and (not f or f~=s.victim or pack>1 or stunned(f)
        or now>=s.dive or hp<.56 or lethal or lethal_at(e,s.last,enemies))
    local critical=pressed or crossfire or lethal or hp<=p.low or (burst>.11 and hp<min(.65,p.low+burst)) or (near>=3 and hp<p.low+.14)
    -- Rejoin only after real recovery. The old 2.4 s timeout could send
    -- a tank back into the same group at a few percent HP.
    local rallyWall=e.template_name=="hero_malik" and (f or j) and not lethal
        and not lethal_at(e,s.home,enemies) and not marked and shooters<2
        and s.breakAt and now-s.breakAt>=2.4 and burst==0 and hp>=.35
    if rallyWall or fearless then critical=false end
    if berserker and alive(blocked) and not lethal then
        if parry then s.reason="counter" return end
        -- Hold through light pressure. Leave on a burst, a real health
        -- emergency or a lethal next blow. Do not recoil on every block.
        if hp>p.low and burst<.16 and near<4 then
            critical=false
            s.healing,s.return_at,s.regroup=nil,nil,nil
        end
    end
    if walking then
        s.reason="moving"
        if not critical and s.cutUntil and now<s.cutUntil and alive(s.transfer)
            and gap(e.pos,s.transfer.pos)>36 then return end
        -- Check for contact before following a stale intercept to the rim.
        -- End only the automated rally so the native soldier can block.
        if not p.reach and s.transfer and not critical and f and d<=36 and
            R.pack.director.blockable(f) and not alive(blocked) then
            s.home,s.transfer,s.reason=point(e.pos),nil,"contact"
            cancel_approach(e,s,now)
            return
        end
        if not p.reach and s.transfer and j and not critical and now>=(s.trackAt or 0) and
            not alive(blocked) and not s.return_at then
            s.trackAt=now+.65
            local intercept=R.pack.director.intercept(e,j)
            local fresher=j.f==s.transfer and gap(intercept,s.last)>65
            local nearer=j.f~=s.transfer and gap(e.pos,j.f.pos)+85<gap(e.pos,s.transfer.pos)
            if (fresher or nearer) and gap(e.pos,intercept)>24 then
                s.reason,s.foe="reposition",j.f
                if redeploy(e,s,p,j,enemies,now) then return end
            end
        end
        if s.transfer and (not alive(s.transfer) or j and j.urgent and j.f~=s.transfer and (p.reach or j.guard)
            or f and d<(p.reach and p.min+8 or 40) and f~=s.transfer
            or archer and (marked or shooters>1) and gap(s.last,archer.pos)<dist) then
            s.transfer=nil
            cancel_approach(e,s,now)
            return
        end
        local approaching=f and gap(s.last,f.pos)<d
        if not abort and not (critical and approaching) then return end
        if s.transfer and critical and approaching then
            s.transfer,s.dive,s.healing=nil,nil,true
            s.home=point(e.pos)
            s.reason="abort-advance"
            cancel_approach(e,s,now)
            return
        end
        if not f or d>=100 then
            s.dive,s.victim,s.lock=nil,nil,now+3
            if not lethal_at(e,s.home,enemies) and risk(s.home,enemies,nil)<16 and move(e,s,s.home,now) then return end
            cancel_approach(e,s,now)
            return
        end
    elseif now<s.wait and not abort and (not critical or s.healing) then return end
    if critical then
        if not s.healing or burst>0 then s.breakAt=now end
        s.healing=true
        s.dive,s.return_at,s.strike=nil,nil,nil
    elseif s.healing and (hp>=p.resume or rallyWall) and (p.reach or not lethal_at(e,s.home,enemies)) then
        s.healing,s.regroup=nil,true
    elseif hp>=p.resume then
        s.breakAt=nil
    end
    -- Homing projectiles already in flight still hit. Break the next volley.
    if archer and not fearless and not s.dive and (marked or shooters>1 or s.healing or burst>0 or s.strike and s.strike<=now) then
        local released=s.strike and now>=s.strike
        local dangerous=marked or shooters>1 or s.healing or burst>0
        if not p.reach and not s.healing and not blocked and shooters==1 and hp>p.resume then
            local q=close_point(e,archer,24)
            if risk(q,enemies,archer)<30 and not lethal_at(e,q,enemies) and move(e,s,q,now) then
                s.reason,s.foe="rush-shooter",archer
                return
            end
        elseif (p.reach or s.healing or not blocked) and (dangerous or released) and now>=(s.peel or 0) then
            local want=outer+(shooters>=3 and 58 or shooters==2 and 36 or 13)
            if not dangerous then
                local budget=(s.next_hit-now-.1)*(e.motion.max_speed or 65)
                want=min(want,dist+max(0,budget),p.reach-3)
            end
            if want>=dist+7 and back(e,s,archer,enemies,now,want,want+8,true) then
                s.reason,s.foe,s.strike,s.peel="evade-volley",archer,nil,now+.45
                s.evaded=now+(shooters>=3 and 2.2 or min(1.25,max(.55,(s.next_hit or now+1)-now)))
                if shooters>=3 then s.home=point(s.last) end
                return
            end
        end
    end
    if s.healing then
        s.reason="recover"
        local safe=p.reach and max(118,p.reach*.86) or 113
        if f and d<safe then
            if not back(e,s,f,enemies,now,safe+18,260,true) then
                if walking then cancel_approach(e,s,now) end
                s.reason="escape-blocked"
                s.home=point(e.pos)
            end
        elseif f and not p.reach and d<150 and gap(e.pos,s.home)>60 then
            -- Hold the recovery position until the higher re-entry threshold.
            s.wait=now+.16
        end
        return
    end
    if not p.reach and alive(blocked) and blocked.enemy and not walking and not winding and
        (fearless or hp>p.resume) and now>=(s.cutAt or 0) and record and record.close and
        record.lastTarget==blocked.id and now-record.close<1.1 then
        local pass=R.pack.director.cutoff(R,e,blocked)
        if pass and redeploy(e,s,p,pass,enemies,now) then
            s.cutAt,s.cutUntil,s.reason,s.foe=now+3.5,now+1.1,"cut-off",pass.f
            return
        end
    end
    if fearless and alive(blocked) and blocked.enemy then
        s.reason,s.foe="relic-hold",blocked
        return
    end
    if abort and f and d<100 then
        s.dive,s.victim,s.lock=nil,nil,now+3
        if not back(e,s,f,enemies,now,117,146) then cancel_approach(e,s,now) end
        return
    end
    if not f then s.home=point(e.pos) s.dive,s.return_at=nil,nil return end

    if p.style=="gunner" and d>(p.reach or 200) and d<=360 and cast_window(e,s,now,pack,d,enemies) then return end
    if s.evaded and now<s.evaded and not (j and j.urgent) and d>(p.reach or 52) then return end
    if s.return_at and now>=s.return_at and d>90 then s.return_at=nil end
    local press=not p.reach and j and gap(e.pos,j.f.pos)>38
        and not (s.regroup and gap(e.pos,s.home)>18 and gap(s.home,j.f.pos)<d and d<240)
    if j and not s.dive and not s.return_at and not alive(blocked) and
        (press or p.reach and (d>p.reach or j.urgent and gap(e.pos,j.f.pos)>p.reach and not j.cover)) then
        s.reason,s.foe=j.cover and "support" or not p.reach and "advance" or "rotate",j.f
        if fearless then s.reason="relic-charge" end
        if redeploy(e,s,p,j,enemies,now) then return end
    end
    if fearless and d<=38 then s.reason="relic-hold" return end
    if d>max(240,p.reach or 0) then
        s.dive,s.return_at=nil,nil
        if gap(e.pos,s.home)>22 and risk(s.home,enemies,nil)==0 and not lethal_at(e,s.home,enemies) then
            if move(e,s,s.home,now) then s.regroup=nil end
        end
        return
    end
    if p.reach then ranged(e,s,p,f,d,pack,enemies,now,R)
    else melee(e,s,p,f,d,near,enemies,now) end
end

function M.tick(R,game)
    local store=game.store
    M.expire(R,store)
    local now=store.tick_ts
    local gui=game.game_gui
    if store.paused or gui.gui_hud_hidden or not store.entities then return end
    if gui.mode and (gui.mode==GUI_MODE_FINISHED or gui.mode==GUI_MODE_CINEMATIC_LOCK
        or gui.mode==GUI_MODE_TUTORIAL_LOCK or gui.mode==GUI_MODE_DISABLED) then return end
    local clock=love and love.timer and love.timer.getTime
    R.routeBudget,R.routeClock=.002,clock
    if now<R.next_plan then
        if clock and M.lane and M.lane.grow then
            local deadline=clock()+R.routeBudget
            for e,s in pairs(states) do
                local tree=s.tree
                if tree and (now>tree.expires or store.entities[e.id]~=e or not alive(e)
                    or tree.origin.x~=e.pos.x or tree.origin.y~=e.pos.y) then s.tree=nil
                elseif tree and tree.pending then
                    M.lane.grow(e,tree,clock,math.min(deadline,clock()+.001))
                    if clock()>=deadline then break end
                end
            end
        end
        return
    end
    R.next_plan=now+.085
    local enemies,heroes={},{}
    for _,e in pairs(store.entities) do
        if alive(e) then
            if type(e.enemy)=="table" and not e.health.ignore_damage and not (e.render and e.render.hidden) then
                enemies[#enemies+1]=e
            elseif type(e.hero)=="table" and M.profile(e) and not e.hero.is_clone and not e.is_clone
                and not (M.guests[e.template_name] and (e.in_cinematic or not e.ui or not e.ui.can_click))
                and e.nav_grid and e.nav_rally
                and e.nav_rally.center and e.motion then
                heroes[#heroes+1]=e
            end
        elseif e.hero then states[e]=nil end
    end
    -- Focus is a timed preference. A movement order or explicit Shift route
    -- already in progress can still finish after its input window expires.
    for e,order in pairs(game.comfort_orders or {}) do
        if order.expires and now>=order.expires then game.comfort_orders[e]=nil end
    end
    R.pack.director.assign(R,game,heroes,enemies,states,now)
    for _,e in ipairs(heroes) do
        local ok,err=pcall(plan,e,M.profile(e),game,R,enemies,now)
        if not ok then
            if R.trace then R.pack.trace.event(R,e,"plan-error") end
            if not states[e].warned then R.log("footwork "..e.template_name.." "..tostring(err)) end
            states[e].warned=true
            R.tactic_error=err
            states[e].wait=now+1
        elseif R.trace then
            local s=states[e]
            if s.moved or now>=(s.report or 0) or (s.lastReason~=s.reason and now>=(s.changed or 0)) then
                local last=s.last or e.pos
                local rate=R.pack.recovery.rate(e) or 0
                local f=s.foe
                R.pack.trace.event(R,e,s.reason,f,string.format("d=%d to=%d,%d regen=%.1f cd=%.2f block=%s",
                    f and math.floor(gap(e.pos,f.pos)) or 0,last.x,last.y,rate,max(0,(s.next_hit or 0)-now),tostring(e.soldier and e.soldier.target_id or "-")))
                if s.moved and s.accelerated then
                    R.pack.trace.event(R,e,"step",nil,string.format("speed=%d->%d",s.normal,s.accelerated))
                end
                s.moved,s.report,s.changed,s.lastReason=nil,now+5,now+.65,s.reason
            end
        end
    end
end
return M

end)()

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

function mod:init()
    if self.initialized then return end
    self.initialized = true
    set_borderless_video()
    local game = require("game")
    local signal = require("hump.signal")
    fit_scenery()
    preserve_mod_setting()
    bind_targeting(game)
    setup(game)
    signal.register("game-start", function()
        local camera = game.camera
        if camera and camera.min_zoom > camera.max_zoom then
            -- The desktop zoom cap was sized for 16:9. Preserve zoom-in on wider displays.
            camera.max_zoom = camera.min_zoom + 0.2
            camera:clamp()
        end
        bind_battle(game)
        bind_orders(game)
        bind_hud(game)
        bind_hero_panel(game)
        start(game)
    end)
end

custom_script = mod
return mod
