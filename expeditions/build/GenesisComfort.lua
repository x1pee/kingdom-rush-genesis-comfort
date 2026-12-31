-- Genesis Comfort 1.1.2 | Windows / Kingdom Rush Genesis 3.00.018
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
    local path = require("grid_db"):find_waypoints(last, last, point, unit.nav_grid.valid_terrains)
    if not path or #path == 0 then return true end
    if not route then
        route = { goal = V.v(rally.pos.x, rally.pos.y) }
        game.comfort_routes[unit] = route
    end
    route[#route + 1] = point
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
                local path = require("grid_db"):find_waypoints(unit.pos, rally.center, point,
                    unit.nav_grid.valid_terrains)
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

-- Cancel locomotion without disabling the game's normal attack logic.
-- The stop command never follows an enemy beyond acquisition range.
local function stop_unit(game, unit)
    game.comfort_orders[unit], game.comfort_routes[unit] = nil, nil
    hold_position(unit)
    if not unit.hero then return end
    local nearest, best
    for id, enemy in pairs(game.store.entities) do
        if enemy_alive(enemy) then
            local dx, dy = enemy.pos.x - unit.pos.x, (enemy.pos.y - unit.pos.y) / 0.7
            local dist = dx*dx + dy*dy
            if (not best or dist < best) and contact(game, unit, { only = { [id] = enemy } }) then
                nearest, best = enemy, dist
            end
        end
    end
    if nearest then
        game.comfort_orders[unit] = {
            next_check = 0, target = nearest, only = { [nearest.id] = nearest },
            holding = true, stationary = true,
        }
    end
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
                    local waypoints = grid:find_waypoints(unit.pos, unit.nav_rally.center, target.pos, unit.nav_grid.valid_terrains)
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
        if key == "s" or key == "ы" or key == "Ы" then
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
    -- Center the two single-row hero stats between the two armor rows.
    local stats = bar:ci("infobar_stats_type_2")
    local offsets = { damage = -11, damage_icon = -11, respawn = 12, respawn_icon = 12 }
    if stats then
        for _, child in ipairs(stats.children or {}) do
            local dy, draw = offsets[child.id], child.draw
            if dy and draw then
                function child:draw(...)
                    if not gui.comfort_panel_hit or not active_hero() then return draw(self, ...) end
                    g.push()
                    g.translate(0, dy)
                    draw(self, ...)
                    g.pop()
                end
            end
        end
    end
    bar._comfort_skills = true
    function bar:_draw_children(...)
        local e = active_hero()
        if not e then return draw_children(self, ...) end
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

    -- Leave desktop pixels outside the window so it does not cover the output.
    -- Some display setups flicker during fullscreen-sized presentation.
    local inset = 0
    if desktop_width and desktop_height and desktop_width >= 800 and desktop_height >= 600
        and not love.filesystem.isFile("ComfortEdgeToEdge.txt") then
        inset = 8
        width, height = width - 2 * inset, height - 2 * inset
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
    if flags.fullscreen or not flags.borderless or flags.vsync ~= true
        or present_w ~= width or present_h ~= height then
        local set_mode = window.updateMode or window.setMode
        if not set_mode(width, height, options) then return end
    end
    local px, py, screen = window.getPosition()
    if px ~= inset or py ~= inset or screen ~= display then window.setPosition(inset, inset, display) end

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

local R={pack={},failed={},version="0.7.0"}
local scene=love.filesystem.isFile("Expeditions.txt") and love.filesystem.read("Expeditions.txt") or ""
R.mission=scene:find("siege",1,true)~=nil
R.pass=scene:find("frontierpass",1,true)~=nil
R.frontier=scene:find("frontier",1,true)~=nil
function R.log(s) print("[Expedition] "..tostring(s)) end
local function call(name,fn,...)
    if R.failed[name] or not fn then return end
    local ok,res=pcall(fn,...)
    if ok then return res end
    R.failed[name]=tostring(res)
    if (name=="company.tick" or name=="company.draw") and R.pack.company then R.pack.company.restore(R) end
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

R.pack.heroes=(function()
-- Battle recovery is independent of idle regen. Neither template stats nor saves change.
local M = {}
local band = require("bit").band
local min, max, floor = math.min, math.max, math.floor
local db
local step = 0.25
local function flagged(e, flag)
    local f = e.vis and e.vis.flags
    return type(f) == "number" and type(flag) == "number" and band(f,flag) ~= 0
end

function M.is_ally(e)
    if not e or e.enemy or e.tower or e.tower_holder or e.barrack or flagged(e,F_ENEMY) then return false end
    local h = e.health
    if not h or h.dead or type(h.hp) ~= "number" or h.hp <= 0 or
       type(h.hp_max) ~= "number" or h.hp_max <= 0 then return false end
    return not not (e.soldier or e.hero or e.reinforcement or (e.unit and flagged(e,F_FRIEND)))
end

-- Percent of maximum HP per second. These are deliberately below native rest rates.
M.rates = {
    hero_gerald=.30, hero_rhodes=.29, hero_malik=.76, hero_connor=.55,
    hero_oni=.45, hero_princess=.50, hero_bolin=.70, hero_zefira=.70,
    hero_myriath=.76, hero_illiana=.68, hero_ignus=.52, hero_osnir=.40,
    hero_ashbite=.22, hero_drakkan=.27, hero_faustus=.24
}

local function base_rate(e)
    if e.expedition_role then
        return ({forge=.53,fern=.72,gale=.63,rock=.46,jay=.77})[e.expedition_role] or .6
    end
    if e.hero then return M.rates[e.template_name] or .55 end
    if e.expedition_unit then return ({.76,1.04,.85,.92})[e.expedition_unit] or .90 end
    if e.reinforcement then return .90 end
    if e.soldier and e.soldier.tower_id then
        if e.ranged then return .58 end
        return (e.health.armor or 0) >= .35 and .45 or .72
    end
    return .82
end

local function latest(list, now, result)
    if list then
        for _,a in pairs(list) do
            local ts = type(a) == "table" and a.ts
            if type(ts) == "number" and ts > result and ts <= now then result = ts end
        end
    end
    return result
end

local function live_enemy(e)
    return e and e.enemy and not e.pending_removal and not (e.hero or e.soldier or e.tower or flagged(e,F_FRIEND))
        and e.health and not e.health.dead and (e.health.hp or 0)>0
end

local function observe(store, e, state, now)
    local h = e.health
    local target = e.soldier and store.entities[e.soldier.target_id]
    if not live_enemy(target) then target = nil end
    if state.target ~= target then state.target, state.since = target, now end
    local hit = e.regen and e.regen.last_hit_ts
    local attack = latest(e.melee and e.melee.attacks, now, 0)
    attack = latest(e.ranged and e.ranged.attacks, now, attack)
    attack = latest(e.timed_attacks and e.timed_attacks.list, now, attack)
    if e.expedition_role or e.expedition_unit then attack=max(attack,e.expedition_strike or 0) end
    -- Snapshot pre-existing timestamps on spawn. Several skills start on cooldown.
    if state.hp then
        if (h.hp < state.hp and h.hp_max == state.hp_max) or
           (type(hit)=="number" and hit > 0 and hit <= now and hit ~= state.hit) then
            state.wound = now
        end
        if attack > state.attack then state.fired = now end
    end
    state.hp, state.hp_max, state.hit, state.attack = h.hp, h.hp_max, hit, attack
    if target then state.blocked = now end
    state.active = now - max(state.wound or -99, state.fired or -99, state.blocked or -99) <= 3.25
    state.rate = base_rate(e)
    state.support = 0
    if not state.active or h.hp >= h.hp_max then state.bank = 0 end
end

local function dist2(a,b)
    if not (a.pos and b.pos) then return math.huge end
    local x,y = a.pos.x-b.pos.x, a.pos.y-b.pos.y
    return x*x+y*y
end

local function assist(s, bonus)
    -- Overlapping banners keep the best effect.
    s.support = max(s.support, bonus)
end

local function strike(store, source, s, enemy, now, interval, scale)
    if not db or not store.damage_queue or not DAMAGE_PHYSICAL or not live_enemy(enemy)
        or enemy.health.ignore_damage or flagged(enemy,F_FLYING) or now < (s.ready or 0)
        or (source.unit and source.unit.is_stunned) or source.health.ignore_damage
        or not source.id or not enemy.id then return end
    local hit = db:create_entity("damage")
    local level = min(10, max(1, tonumber(source.hero.level) or 1))
    hit.source_id, hit.target_id, hit.damage_type = source.id, enemy.id, DAMAGE_PHYSICAL
    hit.value = floor((8 + level*2) * scale + .5)
    table.insert(store.damage_queue,hit)
    s.ready = now + interval
end

local function traits(store, e, states, allies, now)
    local s, name = states[e], e.template_name
    local hp = e.health.hp / e.health.hp_max
    local block = s.target and now-s.since or 0
    if name == "hero_oni" then
        if block >= 1 and block < 4 then s.rate = s.rate+.40 end
    elseif name == "hero_connor" then
        if hp < .4 then s.rate = s.rate+.50 end
    elseif name == "hero_malik" then
        if block >= 2 then s.rate = s.rate+.50 end
        if block >= 3 and (s.target.health.hp_max or 0) >= e.health.hp_max*1.5 and dist2(e,s.target)<=94^2 then
            strike(store,e,s,s.target,now,7,1.3)
        end
    elseif name == "hero_princess" then
        if s.target and s.wound and now-s.wound <= .5 and dist2(e,s.target)<=94^2 then
            strike(store,e,s,s.target,now,4,1)
        end
    elseif name == "hero_ignus" then
        if not s.target and s.blocked and now-s.blocked <= 2 then s.rate = s.rate+.60 end
        if block>=2 and dist2(e,s.target)<=94^2 and hp<.6 then
            strike(store,e,s,s.target,now,5,1.1)
        end
    elseif name == "hero_zefira" then
        if e.pos then
            if not s.anchorX then s.anchorX,s.anchorY = e.pos.x,e.pos.y end
            if (e.pos.x-s.anchorX)^2+(e.pos.y-s.anchorY)^2 >= 100^2 then
                s.anchorX,s.anchorY,s.mobile = e.pos.x,e.pos.y,now
            end
        end
        if s.mobile and now-s.mobile<=4 then s.rate=s.rate+.65 end
    else
        local paired, focus, best = false, nil, math.huge
        for i=1,#allies do
            local other = allies[i]
            local t = states[other]
            if e ~= other and t.active then
                local d = dist2(e,other)
                local kind = other.template_name or ""
                if name=="hero_bolin" and t.target and now-t.since >= 1 then
                    local distance = dist2(e,t.target)
                    if distance >= 70^2 and distance <= 200^2 and
                       (distance < best or distance == best and t.target.id < focus.id) then
                        focus,best=t.target,distance
                    end
                elseif name=="hero_gerald" and d<=105^2 and t.target then
                    assist(t,.45)
                    paired = true
                elseif name=="hero_rhodes" and d<=90^2 and block>=3 and other.health.hp<other.health.hp_max*.5 then
                    assist(t,.55)
                elseif name=="hero_myriath" and d<=130^2 and kind:find("^soldier_myriath_") then
                    assist(t,.95)
                    if t.target and dist2(e,t.target)<best and dist2(e,t.target)<=175^2 then
                        focus,best=t.target,dist2(e,t.target)
                    end
                    paired = true
                elseif name=="hero_drakkan" and d<=160^2 and kind=="soldier_drakkan_clone" then
                    assist(t,.55)
                    paired = true
                elseif name=="hero_illiana" and d<=165^2 and t.target and not s.target then
                    paired = true
                elseif name=="hero_osnir" and d<=120^2 and other.reinforcement then
                    assist(t,.55)
                elseif name=="hero_faustus" and d<=140^2 and kind:find("^soldier_faustus_husk") then
                    assist(t,.65)
                elseif name=="hero_ashbite" and d<=95^2 and t.target and other.health.hp<other.health.hp_max*.35 then
                    assist(t,.35)
                end
            end
        end
        if paired then
            local bonus = name=="hero_myriath" and .75 or name=="hero_illiana" and .45 or .20
            s.rate = s.rate + bonus
        end
        if focus then strike(store,e,s,focus,now,name=="hero_myriath" and 5 or 4,name=="hero_myriath" and .85 or 1.25) end
    end
end

function M.install(R)
    db = require("entity_db")
end

local session

-- UI and battle checks read the rate actually used by the last simulation tick.
function M.recovery(e)
    local s = session and session.states[e]
    if not s or not M.is_ally(e) then return end
    return s.per_second, s.active and e.health.hp < e.health.hp_max, s.restored or 0
end

function M.start(R, game)
    session = {store=game.store, elapsed=0, now=0, states=setmetatable({}, {__mode="k"})}
end

function M.tick(R, game, dt)
    local store = game and game.store
    if not store or not store.entities or store.paused or not dt or dt<=0 then return end
    if not session or session.store~=store then M.start(R,game) end
    local q = session
    q.elapsed = q.elapsed + dt
    if q.elapsed + 1e-8 < step then return end
    -- A long frame cannot retroactively credit several seconds of combat.
    local elapsed = min(.5,q.elapsed)
    q.now, q.elapsed = q.now + q.elapsed, 0
    local now = store.tick_ts or q.now
    local allies, states = {}, q.states
    for _,e in pairs(store.entities) do
        if e.enemy and R.pressure then R.pack.levels.spawn(R,e) end
        -- Disable only natural enemy recovery. Keep spell healing and unit scripts intact.
        if e.regen and type(e.regen.health)=="number" and e.regen.health~=0 then
            local owner=e.aura and e.ignore_base_regen and game.store.entities[e.aura.source_id]
            if e.enemy or (owner and owner.enemy) then e.regen.health=0 end
        end
        if not e.pending_removal and M.is_ally(e) then
            local s = states[e] or {bank=0}
            states[e],allies[#allies+1] = s,e
            observe(store,e,s,now)
            if s.target and not e.hero and e.soldier and now-s.since>=2 then
                local owner=store.entities[e.soldier.tower_id]
                local group=owner and owner.tower and owner.tower.type
                if group=="knights" or group=="elven_barrack" then assist(s,.28) end
            end
        else
            states[e]=nil
        end
    end
    for i=1,#allies do
        local e=allies[i]
        if e.hero and states[e].active and M.rates[e.template_name] then
            traits(store,e,states,allies,now)
        end
    end
    for i=1,#allies do
        local e=allies[i]
        local h,s=e.health,states[e]
        local factor = R.healing_factor and R.healing_factor(e) or 1
        if type(factor) ~= "number" or factor ~= factor then factor = 1 end
        local rate = min(2.5, (s.rate + s.support) * max(0, min(3, factor)))
        s.per_second = h.hp_max * rate / 100
        if s.active and h.hp < h.hp_max then
            s.bank = s.bank + s.per_second * elapsed
            local gain = min(floor(s.bank + 1e-8), h.hp_max - h.hp)
            if gain > 0 then
                s.bank = max(0, s.bank - gain)
                h.hp = h.hp + gain
                s.hp = h.hp
                s.restored = (s.restored or 0) + gain
            end
        end
    end
end
return M

end)()

R.pack.arsenal=(function()
-- Arsenal, KR Genesis 3.00.018. All instance data lives for one battle.
-- Keep the original attack, powers, buy/sell path and rally controls intact.
local M = {}
local E, P, band
local min, max, floor, sqrt = math.min, math.max, math.floor, math.sqrt
local classes = {
    bow = "archers ranger crossbows sniper owl archer_kr1 musketeer_kr1 ranger_kr1",
    rune = "wizard sunray_master light_priestess forger mage_kr1 sorcerer_kr1 arcane_wizard_kr1",
    siege = "catapult culverine alchemist engineer_kr1 tesla_kr1 bfg_kr1",
    guard = "knights wildcat miners elven_barrack tree barrack_kr1 paladin_kr1 barbarian_kr1"
}
local class = {}
for group, names in pairs(classes) do
    for name in names:gmatch("%S+") do class[name] = group end
end
-- Scripted buildings only participate once they have an actual weapon or squad.
local special = {
    stage_04_crane="siege",stage_07_barn="guard",stage_08_catapult="siege",stage_11_camp="guard",
    stage_13_sunray_tower="rune",stage_13_sunray_obelisk="rune",stage_14_armory="guard",
    stage_16_treant_attacker="rune",stage_16_treant_healer="rune",stage_16_treant_killer="siege",
    stage_16_treant_rooter="rune",stage_17_paladin_barracks="guard",barracks_stage_19="guard",
    update1_hunter_outpost="bow",stage_23_druid="guard"
}
local function normalize(name)
    if type(name) ~= "string" then return "" end
    return (name:gsub("^tower_build_", ""):gsub("^tower_", ""):gsub("_lvl%d+.*$", ""))
end
local function classify(e)
    local t, name = e.tower, e.template_name or ""
    if not t or not e.pos or e.pending_removal or t.type == "holder" or
       name:match("^tower_build_") or name:match("^tower_holder") then return end
    local k = normalize(name)
    if class[k] then return class[k], k end
    if special[k] then
        if e.barrack or e.attacks then return special[k], k end
    elseif class[t.type] then return class[t.type], t.type end
end

M.classify=classify
-- Every path has a signature weapon, one evolution and two exclusive caps.
local paths = {
    {"lance","bow","arrow",4.2,
        {"Башня-скорпион","Стрелки раз в 4,2 с бьют по самой живучей цели. Болт прошивает до трёх врагов на линии."},
        {"Гранёное остриё","Болт скорпиона проходит сквозь броню врагов, которых удерживают бойцы."},
        {"Раскол болта","У главной цели болт раскалывается. Два осколка поражают врагов вне линии выстрела."},
        {"Долгий взвод","После 3 с ожидания с полным зарядом скорпион бьёт вдвое сильнее по всей линии."}},
    {"swifts","bow","leaf",3.1,
        {"Ласточкино гнездо","Стрелки раз в 3,1 с мечут три клинка в разных слабых врагов. Лишние клинки пропадают."},
        {"Небесный дозор","Клинки гнезда сначала бьют летающих врагов и наносят им ещё один удар магией."},
        {"Одинокая добыча","Если у гнезда одна цель, два свободных клинка тоже летят в неё."},
        {"Кровавый клюв","Клинок, попавший во врага с запасом здоровья ниже трети, лечит раненого союзника рядом."}},
    {"coil","rune","storm",3.8,
        {"Грозовой орган","Маги бьют молнией по ближнему врагу. Разряд прыгает дважды на расстояние до 75 шагов."},
        {"Мост разрядов","Молния проходит до пяти целей. От врага в рукопашной разряд прыгает вдвое дальше."},
        {"Замкнутый круг","После трёх и более попаданий молния возвращается в первую цель и наносит чистый урон."},
        {"Путь к земле","В конце цепи молния лечит раненого союзника рядом. Чем длиннее цепь, тем сильнее лечение."}},
    {"eclipse","rune","skull",5,
        {"Призма затмения","Маги бьют лучом по самой живучей цели. Каждый из четырёх импульсов сильнее предыдущего."},
        {"Смена фокуса","Если цель погибла или ушла, призма переносит оставшиеся импульсы на нового врага."},
        {"Вспышка затмения","Четвёртый импульс взрывается и задевает до четырёх других врагов вокруг цели."},
        {"Ночная жатва","Луч лечит раненого союзника рядом с жертвой. Последний импульс пробивает магическую защиту."}},
    {"forge","siege","fire",5.5,
        {"Огненная мортира","Осадные башни целят в гущу боя. Через 0,9 с снаряд задевает до пяти наземных целей."},
        {"Расплавленная земля","В месте попадания остаются угли. Две огненные волны с интервалом в секунду бьют по земле."},
        {"Сердце печи","Враги в центре взрыва мортиры получают ещё один удар сквозь броню."},
        {"Огненный вал","Угли разлетаются на 95 шагов. Каждая волна достаёт до восьми врагов."}},
    {"snare","siege","gear",4.8,
        {"Шахта ловушек","Осадные башни ставят мину у ближнего врага. После взведения она до 4 с ждёт две цели на земле."},
        {"Чуткий взрыватель","Мина сработает и от одного врага, если он вступил в бой, носит броню или является боссом."},
        {"Двойное дно","Спустя секунду на том же месте взрывается вторая мина. Ей достаточно одной цели."},
        {"Кумулятивный заряд","Мина наносит чистый урон самой живучей цели вдобавок к взрыву. Броня усиливает этот удар."}},
    {"sanctum","guard","leaf",4.5,
        {"Походный лазарет","Гарнизоны раз в 4,5 с перевязывают самого израненного бойца в своём отряде."},
        {"Вторая перевязка","Ещё один раненый союзник рядом получает половину силы перевязки. Помогает и героям."},
        {"Цена крови","Перевязка обжигает до трёх врагов рядом с бойцом. Урон зависит от восстановленного здоровья."},
        {"Спасательный круг","Ниже четверти здоровья боец получает двойную перевязку. Следующий заряд готов вдвое быстрее."}},
    {"horn","guard","blade",3.6,
        {"Бастион рога","Раз в 3,6 с боец гарнизона бьёт щитом до трёх наземных врагов рядом."},
        {"Клинья строя","Два бойца того же отряда рядом с ударившим добавляют по удару по главной цели."},
        {"Месть дозора","При здоровье ниже половины удар щитом проходит сквозь броню и лечит бойца за каждую цель."},
        {"Сомкнуть ряды","Если главный враг занят рукопашной, ответный удар повторяется через секунду в той же точке."}}
}
local byKey = {}
for _, branch in ipairs(paths) do byKey[branch[1]] = branch end

local function available(st)
    local out, banned = {}, {}
    local level = st.level or {}
    for _,v in pairs(level.locked_towers or {}) do
        if type(v)=="string" and (v:match("^tower_build_") or v:match("_lvl1$")) then
            banned[normalize(v)] = true
        end
    end
    local deck = level.available_towers or st.selected_towers or {}
    for _,v in pairs(deck) do
        local k = normalize(v)
        if class[k] and not banned[k] then out[class[k]]=true end
    end
    for _,e in pairs(st.entities or {}) do
        local g=classify(e)
        if g then out[g]=true end
    end
    return out
end
function M.install(R)
    E, P, band = require("entity_db"), require("path_db"), require("bit").band
end
function M.start(R, game)
    R.arsenal = { choices={}, guns={}, fx={}, now=0, nextScan=0, active=false }
end
function M.offers(R, game)
    local s, st = R.arsenal, game.store
    if not s or not st then return {} end
    local allowed, result = available(st), {}
    local function add(branch, rank)
        local key, group = branch[1], branch[2]
        local card = branch[rank+4]
        local id = "arsenal_"..key.."_"..rank
        local prior = s.choices[group]
        result[#result+1] = {
            id=id, title=card[1], body=card[2], icon=branch[3],
            take=function()
                if R.arsenal~=s or s.choices[group]~=prior then return false end
                s.choices[group]={key=key, rank=rank}
                s.active, s.nextScan = true, 0
                if R.log then R.log("arsenal "..id) end
                return true
            end
        }
    end
    for _,p in ipairs(paths) do
        local v=s.choices[p[2]]
        if allowed[p[2]] then
            if not v then add(p,1)
            elseif v.key==p[1] then
                if v.rank==1 then add(p,2)
                elseif v.rank==2 then add(p,3) add(p,4) end
            end
        end
    end
    return result
end

local function distance(a,b)
    local x,y=a.x-b.x,(a.y-b.y)/.7
    return x*x+y*y
end
local function copyPos(p) return {x=p.x,y=p.y} end
local function alive(e)
    local h=e and e.health
    return e and e.pos and h and not (e.pending_removal or h.dead) and h.hp>0
end
local function flying(e) return band(e.vis.flags,F_FLYING)~=0 end
local function blocked(e) return type(e.enemy.blockers)=="table" and next(e.enemy.blockers)~=nil end
local function valid(e)
    local path, vis=e.nav_path,e.vis
    return alive(e) and path and path.pi and path.ni and vis and vis.flags and
        not e.health.ignore_damage and P:is_node_valid(path.pi,path.ni)
end
local function allowed(e,ground)
    if ground and flying(e) then return false end
    return band(e.vis.bans or 0,ground and F_AREA or F_RANGED)==0
end
local function stronger(a,b) return a.health.hp>b.health.hp end
local function weakest(a,b) return a.health.hp<b.health.hp end
local function byAir(a,b)
    if flying(a)~=flying(b) then return flying(a) end
    return weakest(a,b)
end
local function inMelee(a,b)
    if blocked(a)~=blocked(b) then return blocked(a) end
    return stronger(a,b)
end
-- Stable tie-breaking avoids changing who gets hit when the entity table grows.
local function selectOne(list,p,r,ground,priority,exclude)
    local best,d2
    for _,e in ipairs(list) do
        if not (exclude and exclude[e]) and allowed(e,ground) then
            local d=distance(p,e.pos)
            if d<=r*r and (not best or (priority and priority(e,best))
                or ((not priority or not priority(best,e)) and (d<d2 or (d==d2 and e.id<best.id)))) then
                best,d2=e,d
            end
        end
    end
    return best
end
local function nearby(list,p,r,ground,priority,skip)
    local result={}
    for _,e in ipairs(list) do
        if (not skip or not skip[e]) and allowed(e,ground) and distance(p,e.pos)<=r*r then
            result[#result+1]=e
        end
    end
    table.sort(result,function(a,b)
        if priority then
            if priority(a,b) then return true end
            if priority(b,a) then return false end
        end
        local x,y=distance(a.pos,p),distance(b.pos,p)
        if x==y then return a.id<b.id end
        return x<y
    end)
    return result
end
local function injured(list,p,r,skip)
    local best,frac=nil,1
    for _,e in ipairs(list or {}) do
        if e~=skip and e.health.hp<e.health.hp_max and (not p or distance(p,e.pos)<=r*r) then
            local f=e.health.hp/e.health.hp_max
            if f<frac or (f==frac and best and e.id<best.id) then best,frac=e,f end
        end
    end
    return best
end
local function fx(s,a,b,kind,key,length,radius)
    if #s.fx>=100 then return end
    s.fx[#s.fx+1]={a=copyPos(a),b=copyPos(b),kind=kind,key=key,ts=s.now,
        duration=length or .25,radius=radius}
end
local function heal(s,g,e,value)
    if not e then return 0 end
    local h=e.health
    local n=min(h.hp_max-h.hp,floor(value+.5))
    if n<=0 then return 0 end
    h.hp=h.hp+n
    fx(s,e.pos,e.pos,"heal","sanctum",.65)
    return n
end
local function damage(s,g,e,value,kind)
    local d=E:create_entity("damage")
    d.target_id=e.id
    d.source_id=g.e.id
    d.value=max(1,floor(value+.5))
    d.damage_type=kind
    table.insert(s.store.damage_queue,d)
end
local function ring(s,g,p,r,limit,value,kind,additional)
    local targets=nearby(s.enemies,p,r,true)
    fx(s,p,p,"ring",g.key,.42,r)
    for i=1,min(#targets,limit) do
        local t=targets[i]
        damage(s,g,t,value,kind)
        if additional then additional(t) end
    end
    return min(limit,#targets)
end
local function ray(s,g,p,e,base,kind)
    fx(s,p,e.pos,"ray",g.key)
    damage(s,g,e,base,kind)
end
local function muzzle(g)
    return {x=g.e.pos.x,y=g.e.pos.y+g.height}
end
local function at(s,g,p,delay,action)
    g.pending={center=copyPos(p),due=s.now+delay,action=action}
end
M.tools={valid=valid,allowed=allowed,nearby=nearby,injured=injured,heal=heal,ray=ray,ring=ring,distance=distance,
    flying=flying,blocked=blocked,weakest=weakest,stronger=stronger}
local weapons={}
function weapons.lance(s,g,rank)
    local origin=g.origin
    local target=selectOne(s.enemies,origin,g.range,false,stronger)
    if not target then return end
    local hit,rest={[target]=true},{}
    local dx,dy=target.pos.x-origin.x,(target.pos.y-origin.y)/.7
    local norm=max(.01,sqrt(dx*dx+dy*dy))
    dx,dy=dx/norm,dy/norm
    for _,e in ipairs(nearby(s.enemies,origin,g.range,false,nil,hit)) do
        local x,y=e.pos.x-origin.x,(e.pos.y-origin.y)/.7
        if dx*x+dy*y>0 and math.abs(dx*y-dy*x)<18 then
            rest[#rest+1]=e
            if #rest==2 then break end
        end
    end
    local force=g.power*1.65*(rank==4 and s.now-g.ready>=3 and 2 or 1)
    local function strike(t)
        hit[t]=true
        damage(s,g,t,force,(rank>=2 and blocked(t)) and DAMAGE_TRUE or DAMAGE_PHYSICAL)
        fx(s,t.pos,t.pos,"ring",g.key,.25,12)
    end
    strike(target)
    for _,e in ipairs(rest) do strike(e) end
    fx(s,muzzle(g),{x=origin.x+dx*g.range,y=origin.y+dy*.7*g.range},"bolt",g.key,.32)
    if rank==3 then
        local shards=nearby(s.enemies,target.pos,88,false,nil,hit)
        for i=1,min(2,#shards) do ray(s,g,target.pos,shards[i],g.power*.8,DAMAGE_PHYSICAL) end
    end
    return true
end
function weapons.swifts(s,g,rank)
    local ts=nearby(s.enemies,g.origin,g.range,false,rank>=2 and byAir or weakest)
    if #ts<1 then return end
    for i=1,min(3,#ts) do
        local e=ts[i]
        local shots=rank==3 and #ts==1 and 3 or 1
        local p=muzzle(g)
        for j=1,shots do
            p.x=g.e.pos.x+((shots==1 and i or j)-2)*11
            ray(s,g,p,e,g.power*.7,DAMAGE_PHYSICAL)
            if rank>=2 and flying(e) then damage(s,g,e,g.power*.42,DAMAGE_MAGICAL) end
        end
        if rank==4 and e.health.hp*3<e.health.hp_max then
            heal(s,g,injured(s.allies,e.pos,95),g.power*.75)
        end
    end
    return true
end
function weapons.coil(s,g,rank)
    local first=selectOne(s.enemies,g.origin,g.range,false)
    if not first then return end
    local seen,current,p={},first,muzzle(g)
    local count=0
    while current and count<(rank>=2 and 5 or 3) do
        ray(s,g,p,current,g.power*(count==0 and 1.15 or .72),DAMAGE_MAGICAL)
        count=count+1
        seen[current]=true
        p=current.pos
        current=selectOne(s.enemies,p,(rank>=2 and blocked(current)) and 150 or 75,false,nil,seen)
    end
    if rank==3 and count>=3 then ray(s,g,p,first,g.power,DAMAGE_TRUE)
    elseif rank==4 then heal(s,g,injured(s.allies,p,115),g.power*.38*count) end
    return true
end
local function pulse(s,g,rank)
    local t=g.target
    if not t or not s.live[t] or not allowed(t,false) or distance(g.origin,t.pos)>g.range*g.range then
        if g.step>0 and rank==1 then g.target=nil return end
        t=selectOne(s.enemies,g.origin,g.range,false,stronger)
        if not t then g.target=nil return end
    end
    g.target=t
    g.step=g.step+1
    local strength=g.power*g.step*.36
    ray(s,g,muzzle(g),t,strength,rank==4 and g.step==4 and DAMAGE_TRUE or DAMAGE_MAGICAL)
    if rank==4 then heal(s,g,injured(s.allies,t.pos,110),strength*.65) end
    if g.step<4 then
        at(s,g,t.pos,.6,pulse)
    else
        if rank==3 then
            local others=nearby(s.enemies,t.pos,68,false,nil,{[t]=true})
            fx(s,t.pos,t.pos,"ring",g.key,.42,68)
            for i=1,min(4,#others) do damage(s,g,others[i],g.power,DAMAGE_MAGICAL) end
        end
        g.target=nil
    end
    return true
end
function weapons.eclipse(s,g,rank)
    g.step=0
    return pulse(s,g,rank)
end
local function ember(s,g,rank,p)
    ring(s,g,p,rank==4 and 95 or 56,rank==4 and 8 or 5,g.power*.4,DAMAGE_MAGICAL)
    g.burns=g.burns-1
    if g.burns>0 then at(s,g,p,1,ember) end
end
local function erupt(s,g,rank,p)
    ring(s,g,p,56,5,g.power*1.4,DAMAGE_EXPLOSION,function(t)
        if rank==3 and distance(t.pos,p)<=28^2 then damage(s,g,t,g.power,DAMAGE_TRUE) end
    end)
    if rank>=2 then g.burns=2 at(s,g,p,1,ember) end
end
function weapons.forge(s,g,rank)
    local target=selectOne(s.enemies,g.origin,g.range,true,inMelee)
    if not target then return end
    local p=target.pos
    fx(s,muzzle(g),p,"shell",g.key,.9,56)
    at(s,g,p,.9,erupt)
    return true
end
local function secondMine(s,g,rank,p)
    ring(s,g,p,58,5,g.power,DAMAGE_EXPLOSION)
end
local function checkMine(s,g,rank,p)
    local ts=nearby(s.enemies,p,58,true,stronger)
    local t=ts[1]
    local trigger=#ts>=2 or (rank>=2 and t and (blocked(t) or (t.health.armor or 0)>0 or band(t.vis.flags,F_BOSS)~=0))
    if trigger then
        ring(s,g,p,58,5,g.power*1.65,DAMAGE_EXPLOSION)
        if rank==3 then
            at(s,g,p,1,secondMine)
            fx(s,p,p,"mine",g.key,1,58)
        elseif rank==4 then damage(s,g,t,g.power*(.75+min(1,t.health.armor or 0)*2),DAMAGE_TRUE) end
    elseif s.now<g.expire then
        at(s,g,p,.1,checkMine)
        return
    end
    g.trap=nil
end
function weapons.snare(s,g,rank)
    local t=selectOne(s.enemies,g.origin,g.range,true)
    if not t then return end
    g.trap=copyPos(t.pos)
    g.expire=s.now+4.35
    fx(s,muzzle(g),t.pos,"shell",g.key,.35,58)
    at(s,g,t.pos,.35,checkMine)
    return true
end
function weapons.sanctum(s,g,rank)
    local e=injured(g.squad)
    if not e then return end
    local critical=rank==4 and e.health.hp*4<e.health.hp_max
    local amount=g.power*2.7
    local given=heal(s,g,e,amount*(critical and 2 or 1))
    fx(s,muzzle(g),e.pos,"ray",g.key,.38)
    if rank>=2 then heal(s,g,injured(s.allies,e.pos,100,e),amount*.5) end
    if rank==3 then ring(s,g,e.pos,60,3,given*.8,DAMAGE_MAGICAL) end
    return true,critical and .5 or 1
end
local function echo(s,g,rank,p)
    ring(s,g,p,55,3,g.power*1.15,DAMAGE_PHYSICAL)
end
function weapons.horn(s,g,rank)
    local lead,target
    for _,e in ipairs(g.squad) do
        local t=selectOne(s.enemies,e.pos,55,true,inMelee)
        if t and (not target or inMelee(t,target)) then lead,target=e,t end
    end
    if not lead then return end
    local critical=rank==3 and lead.health.hp*2<lead.health.hp_max
    local n=ring(s,g,lead.pos,55,3,g.power*1.15,critical and DAMAGE_TRUE or DAMAGE_PHYSICAL)
    if critical then heal(s,g,lead,g.power*.65*n) end
    if rank>=2 then
        local count=0
        for _,ally in ipairs(g.squad) do
            if ally~=lead and distance(lead.pos,ally.pos)<80^2 then
                ray(s,g,ally.pos,target,g.power*.5,DAMAGE_PHYSICAL)
                count=count+1
                if count==2 then break end
            end
        end
    end
    if rank==4 and blocked(target) then at(s,g,lead.pos,1,echo) end
    return true
end

-- A scan is shared by all guns. Only a ready weapon looks for targets.
local power = {6,13,22,32}
local fallbackRange={bow=180,rune=165,siege=180,guard=150}
local function scan(s,st)
    local enemies,allies,owners,guns,live={},{},{},{},{}
    s.store,s.enemies,s.allies,s.live=st,enemies,allies,live
    for _,e in pairs(st.entities) do
        if e.tower then
            local group,name=classify(e)
            local pick=s.choices[group]
            if pick then
                local template=e.template_name or ""
                local lvl=min(4,max(1,tonumber(e.tower.level) or tonumber(template:match("_lvl(%d)")) or 1))
                if name:match("_kr1$") and not template:match("_lvl%d") then lvl=4 end
                local g=s.guns[e] or {e=e,ready=s.now+.5+(e.id%7)*.09}
                g.key,g.rank,g.squad,g.group=pick.key,pick.rank,{},group
                g.range=min(360,tonumber(e.attacks and e.attacks.range) or fallbackRange[group])
                g.power=power[lvl]
                if name=="tree" or name=="miners" or name=="culverine" then
                    g.power=g.power+lvl
                end
                g.height=(group=="guard" and 37 or group=="siege" and 43 or 54)+(lvl-1)*4
                g.origin=e.pos
                g.name=name
                guns[e]=g
                owners[e.id]=g
            end
        elseif e.enemy and valid(e) then
            enemies[#enemies+1]=e
            live[e]=true
        elseif not e.enemy and (e.soldier or e.hero or e.reinforcement) and alive(e) and (e.health.hp_max or 0)>0 then
            allies[#allies+1]=e
        end
    end
    s.guns=guns
    local linked={}
    local function attach(g,e)
        if e and not linked[e] and not e.hero and e.pos and not e.pending_removal
           and not (e.unit and e.unit.is_stunned) and (alive(e) or (not e.health and g.name=="owl")) then
            g.squad[#g.squad+1]=e
            linked[e]=true
        end
    end
    for e,g in pairs(guns) do
        if e.barrack and e.barrack.soldiers then
            for _,u in pairs(e.barrack.soldiers) do
                local ally=type(u)=="table" and u or st.entities[u]
                if ally and st.entities[ally.id]==ally then attach(g,ally) end
            end
        end
    end
    for _,e in ipairs(allies) do
        local g=owners[(e.soldier and e.soldier.tower_id) or e.tower_id]
        if g then attach(g,e) end
    end
    for e,g in pairs(guns) do
        local t=e.tower
        g.disabled=t.blocked or (t.block_count or 0)>0 or t.sell or t.destroy
            or (e.unit and e.unit.is_stunned) or (g.name=="owl" and #g.squad==0)
        if g.disabled then
            g.pending,g.trap,g.target=nil,nil,nil
        else
            if g.name=="owl" then g.origin,g.range=g.squad[1].pos,160 end
            if g.pending and s.now>=g.pending.due then
                local action=g.pending
                g.pending=nil
                action.action(s,g,g.rank,action.center)
            end
            if s.now>=g.ready and not g.pending then
                local ok,scale=weapons[g.key](s,g,g.rank)
                if ok then
                    g.fired=s.now
                    g.ready=s.now+byKey[g.key][4]*(scale or 1)
                    -- Summoned escorts of ranged towers defend their own local front.
                    if g.group~="guard" and g.name~="owl" then
                        for _,ally in ipairs(g.squad) do
                            local foe=selectOne(enemies,ally.pos,62,true)
                            if foe then
                                ray(s,g,ally.pos,foe,g.power*.6,DAMAGE_PHYSICAL)
                                break
                            end
                        end
                    end
                end
            end
        end
    end
end
function M.tick(R,game,dt)
    local s,st=R.arsenal,game.store
    if not (s and s.active and st and st.entities and st.damage_queue) or st.paused or dt<=0 then return end
    s.now=s.now+dt
    for i=#s.fx,1,-1 do
        local f=s.fx[i]
        if s.now>=f.ts+f.duration then table.remove(s.fx,i) end
    end
    if s.now>=s.nextScan then
        s.nextScan=s.now+.09
        scan(s,st)
    end
end

-- Original silhouettes in world units. The game renders colour in byte space.
local inks={
    lance={252,184,67}, swifts={139,244,185}, coil={88,226,255},
    eclipse={203,136,255}, forge={255,106,38}, snare={255,208,66},
    sanctum={116,247,103}, horn={250,117,91}
}
local edge,steel,gold,ivory,wood={45,31,34},{83,104,121},{234,166,68},{255,244,186},{140,77,39}
local function color(a,c,alpha) a.setColor(c[1],c[2],c[3],alpha or 255) end
local function poly(a,c,...)
    color(a,c) a.polygon("fill",...)
    a.setLineWidth(1.65) color(a,edge) a.polygon("line",...)
end
local function rod(a,c,w,...)
    a.setLineWidth(w+2.5) color(a,edge) a.line(...)
    a.setLineWidth(w) color(a,c) a.line(...)
end
local function gem(a,c,x,y,r)
    color(a,edge) a.circle("fill",x,y,r+1.4,12)
    color(a,c) a.circle("fill",x,y,r,12)
    color(a,ivory) a.circle("fill",x-r*.28,y-r*.35,r*.32,7)
end
local function drawGun(a,s,g)
    local c=g.disabled and steel or inks[g.key]
    local lit=not g.disabled and s.now>=g.ready
    local kick=max(0,1-(s.now-(g.fired or -10))/.25)
    local rank=g.rank
    color(a,edge,135) a.ellipse("fill",0,10,19,4,16)
    if rank>=2 then
        for sign=-1,1,2 do
            a.push() a.scale(sign,1)
            rod(a,gold,2,11,6,17,-8)
            poly(a,rank==4 and ivory or c,13,3,21,0,20,rank>=3 and 18 or 11,15,8,12,12)
            if rank>=3 then gem(a,rank==3 and c or ivory,17,-9,2.4) end
            a.pop()
        end
    end
    poly(a,wood,-15,3,0,-2,15,3,12,10,0,13,-12,10)
    poly(a,gold,-15,3,0,6,15,3,14,6,0,9,-14,6)
    a.translate(0,kick*2)
    if g.key=="lance" then
        rod(a,ivory,1,-21,-1,0,7,21,-1)
        rod(a,gold,4,-21,-1,-13,-7,0,-9,13,-7,21,-1)
        rod(a,steel,4,0,6,0,-16)
        poly(a,c,-5,-11,0,-22,5,-11,0,-13)
        gem(a,lit and ivory or c,0,0,4)
    elseif g.key=="swifts" then
        for h=-1,1,2 do
            a.push() a.scale(h,1)
            poly(a,c,1,-2,22,-16,16,-4,4,3)
            poly(a,ivory,3,1,17,-4,13,3,4,6)
            a.pop()
        end
        poly(a,steel,-6,-6,0,-13,6,-6,0,7)
        gem(a,lit and ivory or c,0,-6,3)
    elseif g.key=="coil" then
        for x=-1,1 do
            local y=x==0 and -16 or -9
            rod(a,steel,5,x*11,3,x*13,y)
            gem(a,lit and c or gold,x*13,y,4.2)
            if lit and x~=0 then
                color(a,c,186) a.setLineWidth(1.4) a.line(0,-16,x*7,-16,x*5,-11,x*13,-9)
            end
        end
    elseif g.key=="eclipse" then
        color(a,edge) a.setLineWidth(5.5) a.circle("line",0,-7,12,20)
        color(a,gold) a.setLineWidth(2.6) a.circle("line",0,-7,12,20)
        poly(a,c,0,-22,8,-7,0,7,-8,-7)
        poly(a,lit and ivory or steel,-4,-7,0,-13,4,-7,0,-2)
    elseif g.key=="forge" then
        poly(a,steel,-9,4,-13,-13,12,-13,9,4)
        color(a,edge) a.ellipse("fill",0,-13,15,6,16)
        color(a,gold) a.ellipse("fill",0,-13,13,4.5,16)
        color(a,lit and c or edge) a.ellipse("fill",0,-13,9,3,16)
        rod(a,gold,2,-10,-4,0,-2,10,-4)
        if lit then poly(a,c,-5,-14,-5,-21,-1,-18,2,-26,5,-16,1,-13) end
    elseif g.key=="snare" then
        for i=0,5 do
            a.push() a.translate(0,-6) a.rotate(i*math.pi/3)
            rod(a,steel,5,0,-7,0,-14) a.pop()
        end
        gem(a,gold,0,-6,10)
        gem(a,lit and c or edge,0,-6,6)
        rod(a,ivory,1,0,-6,5,-9)
    elseif g.key=="sanctum" then
        rod(a,gold,3,0,4,0,-19)
        poly(a,ivory,-15,-9,0,-19,15,-9,11,3,-11,3)
        color(a,c) a.rectangle("fill",-2,-13,4,14) a.rectangle("fill",-7,-8,14,4)
        gem(a,lit and ivory or c,0,-20,3)
    else
        for sign=-1,1,2 do
            a.push() a.scale(sign,1)
            poly(a,ivory,3,-6,13,-8,20,-18,18,-6,10,3,4,4)
            a.pop()
        end
        poly(a,c,-10,-12,0,-16,10,-12,9,0,0,8,-9,0)
        rod(a,gold,2,0,-12,0,3)
        gem(a,lit and ivory or steel,0,-5,4)
    end
    if g.disabled then rod(a,edge,2,-11,-13,11,7) end
end
local function drawFx(a,gui,z,s,f)
    local x,y=gui:g2s(f.a)
    local u,v=gui:g2s(f.b)
    local c=inks[f.key]
    local t=min(1,(s.now-f.ts)/f.duration)
    local alpha=255*(1-t*t)
    a.push() a.translate(u,v) a.scale(z,z)
    if f.kind=="ring" or f.kind=="mine" then
        local r=f.radius*(f.kind=="mine" and 1 or .35+.65*t)
        color(a,c,alpha*.15) a.ellipse("fill",0,0,r,r*.7,28)
        a.setLineWidth(1.8) color(a,c,alpha) a.ellipse("line",0,0,r,r*.7,28)
    elseif f.kind=="shell" then
        color(a,c,180) a.setLineWidth(1.5)
        a.ellipse("line",0,0,f.radius,.7*f.radius,24)
        gem(a,c,(x-u)/z*(1-t),(y-v)/z*(1-t)-math.sin(t*math.pi)*62,5)
    elseif f.kind=="heal" then
        a.translate(0,-20-18*t)
        color(a,c,alpha) a.rectangle("fill",-2,-6,4,12) a.rectangle("fill",-6,-2,12,4)
    else
        local dx,dy=(x-u)/z,(y-v)/z
        local dest=f.kind=="bolt" and 0 or -9
        local points
        if f.key=="coil" then
            points={dx,dy,dx*.66-6,dy*.66+7,dx*.43+7,dy*.43-8,0,dest}
        else points={dx,dy,0,dest} end
        color(a,c,alpha*.64) a.setLineWidth(f.kind=="bolt" and 6 or 4) a.line(points)
        color(a,ivory,alpha) a.setLineWidth(1.45) a.line(points)
        color(a,c,alpha) a.circle("fill",0,dest,5*(1-t),9)
    end
    a.pop()
end
function M.draw(R,game)
    local s,gui=R.arsenal,game.game_gui
    if not s or not s.active or not gui or gui.gui_hud_hidden or not game.store then return end
    local a=love.graphics
    local z=(game.camera and game.camera.zoom or 1)*(game.game_scale or 1)
    if z<=0 then return end
    a.push("all")
    for e,g in pairs(s.guns) do
        if not e.pending_removal then
            local x,y=gui:g2s(e.pos)
            a.push() a.translate(x,y-z*g.height) a.scale(z,z)
            drawGun(a,s,g)
            a.pop()
            if g.trap then
                x,y=gui:g2s(g.trap)
                a.push() a.translate(x,y) a.scale(z,z)
                gem(a,inks.snare,0,0,5)
                color(a,inks.snare,155) a.setLineWidth(1) a.ellipse("line",0,0,58,40.6,26)
                a.pop()
            end
        end
    end
    for _,f in ipairs(s.fx) do drawFx(a,gui,z,s,f) end
    a.pop()
end
return M

end)()

R.pack.art=(function()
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

end)()

R.pack.company=(function()
local M={}
local bit=require("bit")
local E=require("entity_db")
local vec=require('klua.vector').v
local floor,min,max=math.floor,math.min,math.max
local g=love.graphics
M.roster={
 {key="forge",name="Горн",job="Осадный автомат",hp=206,armor=.2,speed=75,lo=4,hi=7,r=168,delay=2.6,cd=23,
  passive="Снаряд на 20 урона. Каждый третий взрывается в толпе.",skill="Заградогонь",desc="Три залпа по 43 в одну точку. Задержи врага на месте."},
 {key="fern",name="Ива",job="Полевой лекарь",hp=150,armor=.05,speed=103,lo=3,hi=6,r=152,delay=2.2,cd=22,
  passive="Лечит раненого на 14. Если все здоровы, бьёт врага на 12.",skill="Корни жизни",desc="Лечит пятерых на 45. За каждого раненого бьёт врагов рядом сильнее."},
 {key="gale",name="Сивер",job="Грозовой шаман",hp=148,armor=.05,speed=92,lo=4,hi=5,r=156,delay=2.15,cd=19,
  passive="Молния на 13 отскакивает к соседу за 8 урона.",skill="Цепная гроза",desc="До 6 целей по 38. Одиночная цель получает ещё 72."},
 {key="rock",name="Кряж",job="Щитоносец",hp=306,armor=.32,speed=73,lo=7,hi=11,r=78,delay=2.9,cd=26,
  passive="В бою бьёт щитом по трём врагам на 10 урона.",skill="Держать строй",desc="На 6 с закрывает заслоном отряд. Возвращает половину потерь и бьёт в ответ."},
 {key="jay",name="Сойка",job="Охотница",hp=172,armor=.12,speed=137,lo=7,hi=12,r=118,delay=1.6,cd=21,
  passive="Нож на 9 урона. При здоровье ниже трети цели наносит 25.",skill="Чёрная метка",desc="До 3 раненых теряют 44 ОЗ. Гибель за 0,65 с вернёт 8 с."}
}
-- A captain's contract trades a command point for a change in play.
local contracts={
    forge={
        {"Живая наводка","gear","Залпы R следуют за выбранным врагом. Если он пал, обстрел продолжается на месте."},
        {"Мина под пеплом","fire","После третьего залпа R остаётся мина на 10 с. Первый враг подрывает её на 54 урона."}},
    fern={
        {"Терновая нить","leaf","При обычном лечении шипы бьют на 13 ближайшего к пациенту противника."},
        {"Лесной приют","guard","R оставляет на земле рощу. За 6 с она трижды лечит до пяти бойцов на 12."}},
    gale={
        {"Заземление","storm","Если молнии R некуда прыгнуть, она ищет ближайшего раненого союзника и лечит на 33."},
        {"Обратный ток","bolt","После третьего прыжка R возвращается к первой цели и наносит 36 чистого урона."}},
    rock={
        {"Круговая порука","guard","Первый ответный взмах за стойку лечит четверых раненых рядом на 22."},
        {"Громовой щит","storm","Каждый ответный взмах пускает разряд на 16 во врага за пределами щита."}},
    jay={
        {"Второй нож","blade","От раненой цели обычный нож рикошетит в соседа на 12 чистого урона."},
        {"Трофейная кровь","skull","При гибели отмеченной цели Сойка лечит на 42 самого раненого союзника рядом."}}
}
M.contracts=contracts
function M.offers(R,game)
    local a=R.pet
    if not a or a.contract or R.battle.wave_group_number<3 then return {} end
    local list={}
    for i,c in ipairs(contracts[a.card.key]) do
        local choice=i
        list[i]={id="contract_"..a.card.key.."_"..i,title=c[1],icon=c[2],body=c[3],
            owner=a.card.name,take=function()
                if R.pet~=a or a.contract then return false end
                a.contract=choice R.log("contract "..a.card.key.." "..choice) return true
            end}
    end
    return list
end
local function living(e)
    local h=e and e.health
    return h and h.hp>0 and not h.dead and not e.pending_removal
end
local aspect=.86
local function d2(p,q) return (p.x-q.x)^2+((p.y-q.y)/aspect)^2 end
local function point(p) return vec(p.x,p.y) end
local function targets(R,p,r,allies,wounded,weak)
    local ls={}
    for _,e in pairs(R.battle.entities) do
        if e.pos and living(e) and d2(p,e.pos)<=r*r and (not wounded or e.health.hp<e.health.hp_max) then
            local ok
            if allies then ok=R.heroes.is_ally(e)
            elseif e.enemy and not e.health.ignore_damage and e.nav_path then
                local n=e.nav_path
                ok=require("path_db"):is_node_valid(n.pi,n.ni)
            end
            if ok then ls[#ls+1]=e end
        end
    end
    table.sort(ls,function(a,b)
        if weak then
            local h1,h2=a.health.hp/a.health.hp_max,b.health.hp/b.health.hp_max
            if h1~=h2 then return h1<h2 end
        end
        local x,y=d2(p,a.pos),d2(p,b.pos)
        return x<y or x==y and a.id<b.id
    end)
    return ls
end
local function hit(R,src,v,n,kind)
    if not living(v) or v.health.ignore_damage then return end
    local q=E:create_entity("damage")
    q.target_id=v.id q.source_id=src.id q.value=n q.damage_type=kind or DAMAGE_MAGICAL
    table.insert(R.battle.damage_queue,q)
end
local function heal(v,n)
    if living(v) then v.health.hp=min(v.health.hp_max,v.health.hp+n) end
end
local function fx(R,key,a,b,r,duration)
    local s=R.effects
    s[#s+1]={key=key,a=point(a),b=b and point(b),r=r,ts=R.time,ttl=duration or .32}
end
local function burst(R,key,e,p,r,limit,n,kind,friendly)
    local list=targets(R,p,r,friendly)
    for i=1,min(#list,limit) do hit(R,e,list[i],n,kind) end
    fx(R,key,p,nil,r,.5)
end
local function aim(e)
    if R.failed["company.draw"] or R.failed["company.tick"] then return end
    for _,s in ipairs(e.render.sprites) do s.hidden=true end
    if e.health_bar then e.health_bar.hidden=true end
end
function M.restore(R)
    local function reveal(a)
        local e=a and a.e
        if e and e.render then
            for _,s in ipairs(e.render.sprites) do s.hidden=false end
            if e.health_bar then e.health_bar.hidden=false end
        end
    end
    reveal(R.boss) reveal(R.pet)
end
local function spawn(R,game)
    local a=R.pet
    local c=a.card
    local e=E:create_entity("soldier_reinforcement_base")
    e.pos=point(a.origin)
    e.nav_rally.pos=point(e.pos) e.nav_rally.center=point(e.pos)
    e.reinforcement.duration=86400 e.reinforcement.squad_id=e.id
    e.reinforcement.ts=R.time e.reinforcement.fade=false
    e.ui.can_select=false e.ui.can_click=false
    e.health.hp=c.hp e.health.hp_max=c.hp e.health.armor=c.armor
    e.motion.max_speed=c.speed e.level=a.level or 1
    e.expedition_role=c.key
    local melee=e.melee.attacks[1]
    melee.damage_min=c.lo melee.damage_max=c.hi
    a.e=e a.respawn=nil a.spawned=R.time a.next=R.time+.6 a.face=1 a.x=e.pos.x
    a.queue={} a.goal=nil a.guard=nil a.last=nil
    aim(e) game.simulation:queue_insert_entity(e)
    R.log("captain "..c.key.." id "..e.id)
end
function M.hire(R,game,k)
    if R.pet or not M.roster[k] then return false end
    local spot
    local design=R.frontier and R.battle.level_mode==GAME_MODE_CAMPAIGN and R.pack.roads.data(R.battle.level_idx)
    if design then spot=design.spawn[3] end
    for i=1,2 do
        local w=game.game_gui.window:ci("hero_portrait_"..i)
        local e=w and w.hero_entity
        if not spot and e and e.pos and e.nav_grid then spot=e.pos end
    end
    if not spot then
        for _,e in pairs(R.battle.entities) do
            if e.tower and e.tower.default_rally_pos then spot=e.tower.default_rally_pos break end
        end
    end
    if not spot then return false end
    R.pet={card=M.roster[k],origin=point(spot),ready=0,shots=0,selected=true}
    if R.pack and R.pack.career then R.pack.career.apply(R,k) end
    spawn(R,game)
    return true
end
local function rally(a,p)
    local e=a.e
    if not living(e) then return false end
    local path=require("grid_db"):find_waypoints(e.pos,e.nav_rally.center,p,e.nav_grid.valid_terrains)
    if path and #path>0 then
        e.nav_grid.waypoints=path e.nav_rally.center=point(p)
        e.nav_rally.pos=point(p) e.nav_rally.new=true
        a.goal=point(p)
        return true
    end
    return false
end
function M.move(R,p,append)
    local a=R.pet
    if not a or not a.e then return end
    if append and a.goal then
        if #a.queue<6 then
            local prev=a.queue[#a.queue] or a.goal
            local way=require("grid_db"):find_waypoints(prev,prev,p,a.e.nav_grid.valid_terrains)
            if way and #way>0 then a.queue[#a.queue+1]=point(p) return true end
        end
    else a.queue={} return rally(a,p) end
end
function M.stop(R)
    local a=R.pet
    if a and a.e then
        a.queue={} rally(a,point(a.e.pos)) a.goal=nil
    end
end
local function passive(R,a)
    local c,e=a.card,a.e
    local key=c.key
    if key=="fern" then
        local ally=targets(R,e.pos,c.r,true,true,true)[1]
        if ally then
            heal(ally,14) fx(R,key,e.pos,ally.pos)
            if a.contract==1 then
                local v=targets(R,ally.pos,86)[1]
                if v then hit(R,e,v,13) fx(R,key,ally.pos,v.pos) end
            end
            return true
        end
    end
    local ls=targets(R,e.pos,c.r,false,false,key=="jay")
    local v=ls[1]
    if not v then return false end
    a.face=v.pos.x>e.pos.x and 1 or -1
    a.shots=a.shots+1
    fx(R,key,e.pos,v.pos)
    if key=="forge" then
        if a.shots%3==0 then burst(R,key,e,v.pos,59,5,20,DAMAGE_EXPLOSION)
        else hit(R,e,v,20,DAMAGE_PHYSICAL) end
    elseif key=="fern" then hit(R,e,v,12)
    elseif key=="rock" then burst(R,key,e,e.pos,c.r,3,10,DAMAGE_PHYSICAL)
    elseif key=="jay" then
        hit(R,e,v,v.health.hp<v.health.hp_max/3 and 25 or 9,DAMAGE_PHYSICAL)
        if a.contract==1 and v.health.hp<v.health.hp_max then
            for _,near in ipairs(targets(R,v.pos,74)) do
                if near~=v then hit(R,e,near,12,DAMAGE_TRUE) fx(R,key,v.pos,near.pos) break end
            end
        end
    else
        hit(R,e,v,13)
        for i=2,#ls do
            if d2(ls[i].pos,v.pos)<95^2 then
                hit(R,e,ls[i],8) fx(R,key,v.pos,ls[i].pos) break
            end
        end
    end
    return true
end
function M.cast(R)
    local a=R.pet
    if not a or not living(a.e) or R.time<a.ready or (a.e.unit and a.e.unit.is_stunned) then return false end
    local c,e=a.card,a.e
    local key=c.key
    local ls=targets(R,e.pos,key=="fern" and 175 or c.r+35,false,key=="jay",key=="jay")
    local v=ls[1]
    if key=="rock" then
        a.guard=R.time+6 a.last={} a.counter=0 a.restored=false
        fx(R,key,e.pos,nil,108)
    elseif key=="fern" then
        local team=targets(R,e.pos,175,true,true,true)
        local n=min(5,#team)
        if n==0 and not v then return false end
        for i=1,n do heal(team[i],45) fx(R,key,e.pos,team[i].pos) end
        burst(R,key,e,e.pos,175,6,12+9*n,DAMAGE_MAGICAL)
        if a.contract==2 then a.grove={pos=point(e.pos),next=R.time+2,n=3} end
    elseif not v then return false
    elseif key=="forge" then
        a.barrage={pos=point(v.pos),ts=R.time+.48,n=3,target=v}
    elseif key=="gale" then
        local seen,prev,count={},e,0
        while v and count<6 do
            fx(R,key,prev.pos,v.pos,nil,.5)
            hit(R,e,v,38) seen[v]=true prev=v count=count+1 v=nil
            for _,x in ipairs(targets(R,prev.pos,121)) do if not seen[x] then v=x break end end
        end
        if count==1 then hit(R,e,prev,72) end
        if a.contract==1 and count<6 then
            local patient=targets(R,prev.pos,170,true,true,false)[1]
            if patient then heal(patient,33) fx(R,key,prev.pos,patient.pos) end
        elseif a.contract==2 and count>=4 then
            hit(R,e,ls[1],36,DAMAGE_TRUE) fx(R,key,prev.pos,ls[1].pos)
        end
    else
        a.mark={ts=R.time+.65,targets={}}
        for i=1,min(3,#ls) do
            hit(R,e,ls[i],44,DAMAGE_TRUE) fx(R,key,e.pos,ls[i].pos)
            a.mark.targets[i]=ls[i]
        end
    end
    a.strike=R.time e.expedition_strike=R.time a.ready=R.time+c.cd
    if (a.medic or 0)>0 then
        local patients=targets(R,e.pos,165,true,true,true)
        for i=1,min(#patients,a.medic) do heal(patients[i],24) fx(R,"fern",e.pos,patients[i].pos) end
    end
    R.log("cast "..key)
    return true
end
local function guard(R,a)
    local counter=false
    for _,v in ipairs(targets(R,a.e.pos,108,true)) do
        local prev=a.last[v]
        if prev and prev.hp>v.health.hp and R.time-prev.ts<.21 then
            heal(v,floor((prev.hp-v.health.hp)*.5))
            counter=true
        end
        a.last[v]={hp=v.health.hp,ts=R.time}
    end
    if counter and a.counter<=R.time then
        a.counter=R.time+.65
        burst(R,"rock",a.e,a.e.pos,108,4,12,DAMAGE_PHYSICAL)
        if a.contract==1 and not a.restored then
            a.restored=true
            local team=targets(R,a.e.pos,108,true,true,true)
            for i=1,min(#team,4) do heal(team[i],22) fx(R,"rock",a.e.pos,team[i].pos) end
        elseif a.contract==2 then
            for _,v in ipairs(targets(R,a.e.pos,205)) do
                if d2(v.pos,a.e.pos)>108^2 then
                    hit(R,a.e,v,16) fx(R,"gale",a.e.pos,v.pos) break
                end
            end
        end
    end
end
local function captain(R,game,a)
    if not a.e then
        if R.time>=a.respawn then spawn(R,game) end
        return
    end
    local e=a.e
    if not living(e) or R.time-a.spawned>.6 and R.battle.entities[e.id]~=e then
        a.e=nil a.respawn=R.time+24 a.selected=false a.barrage=nil a.mark=nil
        a.mine=nil a.grove=nil return
    end
    aim(e)
    if math.abs(e.pos.x-a.x)>.05 then a.face=e.pos.x>a.x and 1 or -1 end
    a.x=e.pos.x
    if a.goal and (d2(a.goal,e.pos)<9^2 or e.motion.arrived and not e.nav_rally.new and not e.soldier.target_id) then
        a.goal=nil
        while #a.queue>0 do if rally(a,table.remove(a.queue,1)) then break end end
    end
    if a.mark and R.time>=a.mark.ts then
        for _,v in ipairs(a.mark.targets) do
            if v.health.dead or v.health.hp<=0 then
                a.ready=a.ready-8
                if a.contract==2 then
                    local ally=targets(R,e.pos,175,true,true,true)[1]
                    if ally then heal(ally,42) fx(R,"jay",e.pos,ally.pos) end
                end
                break
            end
        end
        a.mark=nil
    end
    if a.grove and a.grove.next<=R.time then
        local tree=a.grove
        local team=targets(R,tree.pos,98,true,true,true)
        for i=1,min(#team,5) do heal(team[i],12) end
        fx(R,"fern",tree.pos,nil,98)
        tree.next=R.time+2 tree.n=tree.n-1
        if tree.n==0 then a.grove=nil end
    end
    if a.mine then
        if R.time>a.mine.expiry then a.mine=nil
        elseif targets(R,a.mine.pos,28)[1] then
            burst(R,"forge",e,a.mine.pos,74,6,54,DAMAGE_EXPLOSION) a.mine=nil
        end
    end
    if a.barrage and a.contract==1 and living(a.barrage.target) then a.barrage.pos=point(a.barrage.target.pos) end
    if a.barrage and a.barrage.ts<=R.time then
        local b=a.barrage
        burst(R,"forge",e,b.pos,75,7,43,DAMAGE_EXPLOSION)
        b.n=b.n-1 b.ts=R.time+.55
        if b.n==0 then
            if a.contract==2 then a.mine={pos=point(b.pos),expiry=R.time+10} end
            a.barrage=nil
        end
    end
    if a.guard and a.guard>=R.time then guard(R,a) end
    if a.next<=R.time then
        if not (e.unit and e.unit.is_stunned) and passive(R,a) then
            a.strike=R.time e.expedition_strike=R.time a.next=R.time+a.card.delay
            a.combo=(a.combo or 0)+1
            if (a.echo or 0)>0 and a.combo>=7-a.echo then
                a.combo=0 passive(R,a)
            end
            if (a.focus or 0)>0 and a.ready>R.time then a.ready=max(R.time,a.ready-a.focus*.25) end
        else a.next=R.time+.18 end
    end
end
local function commander(R)
    local st=R.battle
    if not R.frontier or st.level_mode~=GAME_MODE_CAMPAIGN or st.wave_group_number~=12 or (st.level_idx~=3 and st.level_idx~=6) then return end
    local b=R.boss
    local mint=st.level_idx==3
    if not b then
        local name=mint and "enemy_dark_slayer" or "enemy_troll_crusher"
        for _,e in pairs(st.entities) do
            if e.template_name==name and living(e) and e.nav_path and e.nav_path.pi==(mint and 2 or 3) and e.nav_path.ni<14 then
                b={key=mint and "foundry" or "winter",e=e,next=R.time+6,ts=R.time,
                    name=mint and "Литейщик" or "Стылый князь",face=-1,x=e.pos.x,phase=1}
                R.boss=b
                local health=e.health
                local hp=math.max(health.hp_max,math.floor((mint and 4050 or 4850)*(.8+.1*st.level_difficulty)))
                health.hp_max=hp health.hp=hp
                if mint then health.armor=min(.65,health.armor or 0) end
                if e.vis then
                    e.vis.bans=bit.bor(e.vis.bans or 0,F_INSTAKILL,F_POLYMORPH,F_EAT)
                    e.vis.flags=bit.bor(e.vis.flags or 0,F_BOSS)
                end
                if e.enemy then e.enemy.lives_cost=20 end
                R.log("boss "..b.key.." hp "..hp.." armor "..tostring(health.armor))
                break
            end
        end
        return
    end
    local e=b.e
    if not e then return end
    if not living(e) or st.entities[e.id]~=e then b.e=nil return end
    aim(e)
    if math.abs(e.pos.x-b.x)>.05 then b.face=e.pos.x>b.x and 1 or -1 end
    b.x=e.pos.x
    if b.phase==1 and e.health.hp<e.health.hp_max*.5 then
        b.phase=2 fx(R,b.key,e.pos,nil,118)
    end
    if b.wind and R.time>=b.wind then
        for i,p in ipairs(b.marks) do
            burst(R,b.key,e,p,mint and 72 or 53,8,mint and 53 or 34,DAMAGE_MAGICAL,true)
        end
        b.wind=nil b.marks=nil b.next=R.time+(b.phase==1 and 8 or 5.2)
    elseif not b.wind and R.time>b.next then
        local team=targets(R,e.pos,230,true)
        if #team>0 then
            b.wind=R.time+1.95 b.marks={point(team[1].pos)}
            if not mint or b.phase>1 then
                for _,ally in ipairs(team) do
                    if d2(b.marks[1],ally.pos)>(mint and 145 or 108)^2 then b.marks[2]=point(ally.pos) break end
                end
            end
            b.strike=R.time
        else b.next=R.time+.45 end
    end
end
function M.start(R,game)
    R.effects={} R.boss=nil R.scan=0
end
function M.tick(R,game,dt)
    if dt<=0 or R.time<R.scan then return end
    R.scan=R.time+.045
    for i=#R.effects,1,-1 do
        local s=R.effects[i]
        if R.time-s.ts>=s.ttl then table.remove(R.effects,i) end
    end
    if R.pet then captain(R,game,R.pet) end
    commander(R)
end
function M.draw(R,game)
    local gui=game.game_gui
    local function screen(p) return gui:g2s(p) end
    local z=game.game_scale*game.camera.zoom
    local art=R.pack.art
    local b=R.boss
    local function ring(p,r,color,alpha)
        local x,y=screen(p)
        g.setColor(color[1],color[2],color[3],alpha*.16)
        g.ellipse("fill",x,y,r*z,r*z*aspect,60)
        g.setColor(color[1],color[2],color[3],alpha) g.setLineWidth(z*1.25)
        g.ellipse("line",x,y,r*z,r*z*aspect,60)
    end
    if b and b.e and b.wind then
        for _,p in ipairs(b.marks) do
            local r=b.key=="foundry" and 72 or 53
            ring(p,r,{249,65,41},220)
            ring(p,r*max(0,(b.wind-R.time)/1.95),{255,185,69},230)
        end
    end
    local function draw(a,size,hostile)
        local e=a.e
        local x,y=screen(e.pos)
        local k=a.key or a.card.key
        if a.selected then
            ring(e.pos,a.card.r,{128,224,69},128)
            ring(e.pos,17,{195,255,128},230)
            if a.goal then
                ring(a.goal,8,{253,221,92},205)
                for _,p in ipairs(a.queue) do ring(p,6,{211,253,119},165) end
            end
        end
        if a.guard and R.time<a.guard then ring(e.pos,108,{255,191,70},190) end
        if a.barrage then ring(a.barrage.pos,75,{255,169,32},220) end
        if a.grove then ring(a.grove.pos,98,{136,243,92},190) end
        if a.mine then ring(a.mine.pos,28,{246,156,22},235) end
        local s=z*size
        g.setColor(30,26,22,93) g.ellipse("fill",x,y+1,s*13,s*4)
        local attack=max(a.strike or -5,e.melee and e.melee.attacks[1] and e.melee.attacks[1].ts or -5)
        art.actor(k,x,y,s,a.face,R.time,e.motion and not e.motion.arrived,min(1,max(0,(R.time-attack)/.43)))
        local w=hostile and 45 or 27
        g.setColor(25,18,20,225) g.rectangle("fill",x-w*s*.5,y-40*s,w*s,4*s)
        g.setColor(hostile and 236 or 122,hostile and 69 or 221,54,255)
        g.rectangle("fill",x-(w*.5-1)*s,y-39*s,(w-2)*s*min(1,e.health.hp/e.health.hp_max),s*2)
    end
    if b and b.e then draw(b,1.71,true) end
    if R.pet and R.pet.e then draw(R.pet,1.06,false) end
    for _,f in ipairs(R.effects) do
        local col=art.palette[f.key][2]
        local t=(R.time-f.ts)/f.ttl
        if f.r then ring(f.a,f.r*(.2+.8*t),col,220*(1-t))
        else
            local x,y=screen(f.a) local u,v=screen(f.b)
            y=y-17*z v=v-14*z
            local a1=math.min(1,t*3)
            g.setColor(col[1],col[2],col[3],230*(1-t)) g.setLineWidth(2*z)
            if f.key=="gale" then
                g.line(x,y,x*.6+u*.4,y*.6+v*.4+6*z,x*.52+u*.48,y*.52+v*.48-6*z,u,v)
            else
                g.line(x+(u-x)*max(0,a1-.28),y+(v-y)*max(0,a1-.28),x+(u-x)*a1,y+(v-y)*a1)
            end
        end
    end
end
return M

end)()

R.pack.fieldworks=(function()
-- Three relocatable field emplacements with no change to native tower slots.
local M={}
local E=require("entity_db")
local P=require("path_db")
local band=require("bit").band
local min,max,floor=math.min,math.max,math.floor
local g=love.graphics
local function range(p,q) return (p.x-q.x)^2+((p.y-q.y)/.76)^2 end
local function active(v)
    local n=v.nav_path
    return v.enemy and n and n.pi and n.ni and v.pos and v.health and not v.health.dead and
        v.health.hp>0 and not v.health.ignore_damage and not v.pending_removal and
        not (v.vis and F_RANGED and band(v.vis.bans or 0,F_RANGED)~=0) and P:is_node_valid(n.pi,n.ni)
end
local function damage(R,a,e,v,kind)
    local d=E:create_entity("damage")
    d.target_id=e.id d.source_id=a.id
    d.damage_type=kind d.value=floor(v+.5)
    table.insert(R.battle.damage_queue,d)
end
function M.start(R,game)
    local st=game.store
    local level=st.level_idx
    if R.frontier and st.level_mode==GAME_MODE_CAMPAIGN and (level==3 or level==6) then level=17 end
    R.field=nil
    if st.level_mode~=GAME_MODE_CAMPAIGN or not level or level<1 or level>24 then return end
    local force=({9,14,16,19,24,28,30,31,34,36,39,41,44,47,50,53,56,60,55,59,61,64,67,70})[level]
    R.field={when=0,mode=nil,enabled=R.pack.roster and R.pack.roster.load(R) or {b=true,v=true,n=true},
        n={name="Родник",key="n",power=14+floor(force*.25),r=168,period=3,delay=16,ready=0,cycle=0,price=160},
        b={name="Дозорная башня",key="b",power=force,r=220,period=1.05,delay=12,ready=0,cycle=0},
        v={name="Огненный маяк",key="v",power=floor(force*1.65),r=197,period=1.85,delay=14,ready=0,cycle=0}}
end
local function valid(R,key,p,pad)
    if not R.field or not R.field[key] or not p or not p.x then return false end
    local old=R.field[key]
    if not R.field.enabled[key] or old.ready>R.time then return false end
    if pad and (R.battle.entities[pad.id]~=pad or not pad.tower or pad.tower.type~="holder" or pad.pending_removal or pad.tower.upgrade_to or pad.tower.blocked or (pad.tower.block_count or 0)>0 or pad.expeditionOwner) then return false end
    if not old.p and not old.paid and (old.price or 0)>(R.battle.player_gold or 0) then return false end
    for _,k in ipairs({"b","v","n"}) do
        local other=R.field[k]
        if k~=key and other.p and range(other.p,p)<52^2 then return false end
    end
    local near=false
    for _,e in pairs(R.battle.entities) do
        if e.tower and e.pos then
            local r=range(e.pos,p)
            if e~=pad and r<49^2 then return false end
            if r<280^2 then near=true end
        end
    end
    return near
end
local function release(t)
    local pad=t.pad
    if not pad then return end
    pad.expeditionOwner=nil
    if pad.ui then pad.ui.can_click,pad.ui.can_select=t.click,t.select end
    for _,v in ipairs(t.sprites) do v[1].hidden=v[2] end
    t.sprites=nil t.pad=nil
end
function M.place(R,key,p,pad)
    if R.battle.paused or R.battle.game_outcome or not valid(R,key,p,pad) then return false end
    local t=R.field[key]
    if not t.p and t.price and not t.paid then t.paid=true R.battle.player_gold=R.battle.player_gold-t.price end
    release(t)
    if pad then
        t.pad=pad pad.expeditionOwner=key
        if pad.ui then
            t.click,t.select=pad.ui.can_click,pad.ui.can_select
            pad.ui.can_click,pad.ui.can_select=false,false
        end
        t.sprites={}
        for _,v in ipairs(pad.render and pad.render.sprites or {}) do
            t.sprites[#t.sprites+1]={v,v.hidden} v.hidden=true
        end
    end
    t.p={x=p.x,y=p.y}
    t.ready=R.time+t.delay t.fire=R.time+1.35
    t.cycle=0 t.born=R.time t.targets=nil t.angle=0 t.shots=t.shots or 0
    R.field.mode=nil
    return true
end
local function operator(R)
    local source=R.pet and R.pet.e
    if source and source.health and not source.health.dead and source.health.hp>0 then return source end
    local anchor
    for _,e in pairs(R.battle.entities) do
        if e.hero and not e.enemy and e.health and not e.health.dead and e.health.hp>0 and not e.pending_removal then return e end
        if e.tower and not e.enemy and not e.pending_removal and (not anchor or e.id<anchor.id) then anchor=e end
    end
    -- Keep deployed weapons working while the party is awaiting respawn.
    return anchor
end
M.operator=operator
-- Explicit second use after the purchase. Preserve the charge on an empty field.
function M.seconds(left)
    -- Avoid showing a phantom extra second immediately after the cast.
    if left<=0 then return 0 end
    return max(1,math.ceil(left-1e-6))
end
function M.special(R,key,focus)
    local f=R.field
    local t=f and f[key]
    if not t or not t.master or R.battle.paused or R.battle.game_outcome then return false,"Сначала улучши башню" end
    if focus and key~="b" then return false,"Только для дозорной башни" end
    if t.cool and t.cool>R.time then return false,"Перезарядка   "..M.seconds(t.cool-R.time).." с" end
    local source=operator(R)
    if not source then return false,"Командир ещё не в бою" end
    local list={}
    for _,e in pairs(R.battle.entities) do
        if active(e) and (not focus or range(e.pos,t.p)<=t.r*t.r) then
            local n=e.nav_path
            list[#list+1]={v=e,left=P:nodes_to_goal(n.pi,n.spi or 1,n.ni)}
        end
    end
    if #list==0 then return false,focus and "Нет цели в радиусе" or "Нет цели" end
    table.sort(list,function(a,b)
        if key=="b" and a.v.health.hp~=b.v.health.hp then return a.v.health.hp>b.v.health.hp end
        if a.left~=b.left then return a.left<b.left end
        return a.v.id<b.v.id
    end)
    t.burst={} t.burst_time=R.time t.focus=focus
    if key=="b" then
        -- A single local target trades map-wide coverage for a concentrated shot.
        for i=1,(focus and 3 or min(3,#list)) do
            local v=list[focus and 1 or i].v
            local n=t.power*7+min(2100,v.health.hp_max*.14)
            damage(R,source,v,n,DAMAGE_TRUE)
            t.burst[i]={x=v.pos.x,y=v.pos.y}
        end
    else
        local seen={}
        for _,a in ipairs(list) do
            local p=a.v.pos
            if not seen[a.v] then
                t.burst[#t.burst+1]={x=p.x,y=p.y}
                for _,b in ipairs(list) do
                    local e=b.v
                    if not seen[e] and range(e.pos,p)<107^2 then
                        seen[e]=true
                        damage(R,source,e,t.power*4.5,DAMAGE_MAGICAL)
                    end
                end
                if #t.burst==3 then break end
            end
        end
    end
    t.cool=R.time+(key=="b" and 29 or 32)
    return true,focus and "Залп в упор" or key=="b" and "Осадная стрела" or "Огни застав"
end
function M.cost(key) return key=="b" and 340 or 380 end
function M.upgrade(R,key)
    local f=R.field
    local t=f and f[key]
    if not t or not t.p then return false,"Сначала поставь башню" end
    if t.master then return false,"Улучшение уже куплено" end
    local price=M.cost(key)
    local st=R.battle
    if st.paused or st.game_outcome or not st.player_gold or st.player_gold<price then
        return false,"Нужно монет  "..price
    end
    st.player_gold=st.player_gold-price
    t.master=true f.mode=nil
    return true,key=="b" and "Осадный клин" or "Огненный след"
end
function M.aim(R,key)
    local field=R.field
    if not field or not field[key] or not field.enabled[key] then return false end
    if field[key].ready>R.time then return true end
    if key=="n" and not field.n.p and not field.n.paid and (R.battle.player_gold or 0)<field.n.price then
        R.ui.notice="Нужно монет  "..field.n.price R.ui.noticeEnd=R.time+1.6
        field.mode=nil return true
    end
    if field.mode==key then field.mode=nil else field.mode=key end
    if R.pet then R.pet.selected=false end
    return true
end
local function spring(R,t)
    if not t.p or R.time<t.fire then return end
    t.fire=R.time+.25
    local wounded={}
    for _,e in pairs(R.battle.entities) do
        local h=e.health
        if not e.enemy and h and e.pos and h.hp>0 and h.hp<h.hp_max and not h.dead and
            not e.pending_removal and R.heroes.is_ally(e) and range(e.pos,t.p)<=t.r^2 then
            wounded[#wounded+1]=e
        end
    end
    if not wounded[1] then return end
    table.sort(wounded,function(a,b)
        local m=a.health.hp/a.health.hp_max-b.health.hp/b.health.hp_max
        return m<0 or (m==0 and a.id<b.id)
    end)
    t.cycle=t.cycle%3+1 t.shots=t.shots+1 t.fired=R.time t.targets={}
    t.fire=R.time+t.period
    for j=1,min(#wounded,t.cycle==3 and 4 or 1) do
        local e=wounded[j]
        e.health.hp=min(e.health.hp_max,e.health.hp+t.power)
        t.targets[j]={x=e.pos.x,y=e.pos.y}
    end
end
function M.tick(R,game,dt)
    local s=R.field
    if not s or dt<=0 or R.time<s.when then return end
    s.when=R.time+.085
    if game.game_gui.mode~="IDLE" then s.mode=nil end
    for _,k in ipairs({"b","v","n"}) do
        local t=s[k]
        if t.pad and (R.battle.entities[t.pad.id]~=t.pad or t.pad.tower.upgrade_to or t.pad.pending_removal) then
            release(t) t.p=nil t.ready=R.time
        end
    end
    spring(R,s.n)
    if not s.b.p and not s.v.p then return end
    local source=operator(R)
    if not source then return end
    for _,key in ipairs({"b","v"}) do
        local t=s[key]
        if t.trail and R.time>=t.trail.next then
            local ash=t.trail
            local count=0
            for _,e in pairs(R.battle.entities) do
                if e.enemy and e.pos and range(ash.p,e.pos)<96^2 and active(e) then
                    damage(R,source,e,t.power*.7,DAMAGE_MAGICAL)
                    count=count+1
                    if count>=7 then break end
                end
            end
            ash.n=ash.n-1 ash.next=R.time+.55
            if ash.n<=0 then t.trail=nil end
        end
        if t.p and t.fire<=R.time then
            local list={}
            for _,e in pairs(R.battle.entities) do
                if e.enemy and e.pos and range(t.p,e.pos)<=t.r*t.r and active(e) then
                    local n=e.nav_path
                    list[#list+1]={e=e,left=P:nodes_to_goal(n.pi,n.spi or 1,n.ni)}
                end
            end
            if #list>0 then
                table.sort(list,function(a,b)
                    if a.left==b.left then return a.e.id<b.e.id end
                    return a.left<b.left
                end)
                t.shots=t.shots+1 t.fired=R.time t.cycle=t.cycle%3+1 t.fire=R.time+t.period
                t.targets={}
                local first=list[1].e
                local power=t.power
                if key=="b" then
                    if t.master and t.cycle==3 then
                        local heavy=first
                        for _,o in ipairs(list) do
                            if o.e.health.hp>heavy.health.hp then heavy=o.e end
                        end
                        damage(R,source,heavy,power*4+min(470,heavy.health.hp_max*.022),DAMAGE_TRUE)
                        t.targets[#t.targets+1]={x=heavy.pos.x,y=heavy.pos.y}
                    end
                    local arrows=t.cycle==3 and 5 or 2
                    for i=1,min(arrows,#list) do
                        local e=list[i].e
                        damage(R,source,e,power*(i==1 and 1.65 or 1),t.cycle==3 and DAMAGE_TRUE or DAMAGE_PHYSICAL)
                        t.targets[#t.targets+1]={x=e.pos.x,y=e.pos.y}
                    end
                else
                    local best,count=first,0
                    for i=1,min(9,#list) do
                        local n=0
                        for _,o in ipairs(list) do if range(o.e.pos,list[i].e.pos)<79^2 then n=n+1 end end
                        if n>count then best,count=list[i].e,n end
                    end
                    local n=0
                    for _,o in ipairs(list) do
                        if range(o.e.pos,best.pos)<79^2 then
                            damage(R,source,o.e,power*(count==1 and 2 or 1),DAMAGE_MAGICAL)
                            n=n+1
                            if n==6 then break end
                        end
                    end
                    t.targets[1]={x=best.pos.x,y=best.pos.y}
                    if t.master then t.trail={p=t.targets[1],n=3,next=R.time+.5} end
                end
                local p=t.targets[1]
                t.angle=math.atan2(-(p.y-t.p.y)+9,p.x-t.p.x)
            end
        end
    end
end
local ink={48,29,25}
local metal={98,128,139}
local gold={233,164,62}
local glow={255,237,157}
local timber={144,76,45}
local stone={183,162,124}
local function line(c,w,...) g.setColor(c) g.setLineWidth(w) g.line(...) end
local function block(c,...)
    g.setColor(c) g.polygon("fill",...)
    g.setColor(ink) g.setLineWidth(1.3) g.polygon("line",...)
end
local function post(t,tm)
    local lift=t.born and min(1,(tm-t.born)*1.5) or 1
    local r=t.fired and max(0,1-(tm-t.fired)/.34) or 0
    g.setColor(35,21,17,94) g.ellipse("fill",0,1,23,8,24)
    g.translate(0,4*(1-lift)) g.scale(1,.78+.22*lift)
    block(stone,-19,0,-15,-9,15,-9,19,0,10,5,-11,5)
    block(metal,-14,-2,-10,-20,11,-20,14,-2,7,1,-7,1)
    block(timber,-5,1,-4,-12,4,-12,5,1)
    line(ink,2,-13,-6,-5,-5) line(ink,2,6,-5,13,-6)
    block(gold,-16,-20,-11,-24,11,-24,16,-20,15,-15,-15,-15)
    if t.master then
        block(glow,-4,-10,0,-15,4,-10,0,-5)
    end
    if t.key=="n" then
        local leaf={78,183,116}
        local v=math.sin(tm*3)*2-r*4
        block(leaf,-5,-22,-17,-32,-9,-31,0,-24,8,-31,17,-32,7,-22)
        block(gold,-13,-22,-8,-17,9,-17,13,-22)
        block({80,227,208},0,-45+v,7,-32+v,5,-27+v,0,-25+v,-6,-29+v,-6,-34+v)
        line(glow,2,-1,-38+v,-3,-33+v)
        line(leaf,2.4,-12,-11,-6,-11)
        line(leaf,2.4,-9,-14,-9,-8)
    elseif t.key=="b" then
        g.translate(0,-21) g.rotate(t.angle)
        g.translate(-r*4,0)
        line(ink,6,-12,0,18,0) line(timber,3,-11,0,18,0)
        line(ink,5,-3,-14,7,-9,10,0,7,9,-3,14)
        line(gold,2.4,-3,-14,7,-9,10,0,7,9,-3,14)
        line(ink,1,-3,-14,-9,0,-3,14)
        block(glow,12,-4,23,0,12,4)
        g.setColor(ink) g.circle("fill",-2,0,4)
        g.setColor(t.cycle==2 and glow or gold) g.circle("fill",-2,0,2.7)
    else
        local h=math.sin(tm*7)*2+r*6
        block({190,66,34},-10,-22,-9,-34,-4,-30,2,-44-h,10,-29,8,-21,0,-18)
        g.setColor(255,157,25) g.polygon("fill",-7,-24,1,-37-h,6,-27,4,-22,-4,-22)
        g.setColor(glow) g.ellipse("fill",0,-26,3.8,5+r*1.4)
        block(timber,-13,-25,-7,-19,7,-19,13,-25,10,-16,-10,-16)
        line(gold,2,-9,-19,9,-19)
    end
end
M.post=post
function M.draw(R,game)
    local s=R.field
    if not s then return end
    local gui=game.game_gui
    local zoom=game.camera.zoom*game.game_scale
    g.push("all") g.setLineJoin("bevel")
    for _,t in ipairs({s.b,s.v,s.n}) do
        if t.p then
            local x,y=gui:g2s(t.p)
            g.push() g.translate(x,y) g.scale(zoom) post(t,R.time) g.pop()
            if t.burst and R.time-t.burst_time<.56 then
                local fraction=(R.time-t.burst_time)/.56
                for i,target in ipairs(t.burst) do
                    local a,b=gui:g2s(target)
                    if t.key=="b" then
                        local delta=t.focus and (i-2)*zoom*10 or 0
                        line({255,241,172,226*(1-fraction)},zoom*2.6,x,y-25*zoom,(x+a)/2+delta,(y+b)/2-19*zoom-delta,a,b-12*zoom)
                    else
                        g.setColor(255,154,46,242*(1-fraction)) g.setLineWidth(zoom*2)
                        local radius=107*zoom*min(1,fraction*2+.04)
                        g.ellipse("line",a,b,radius,radius*.76)
                    end
                end
            end
            if t.trail then
                local tx,ty=gui:g2s(t.trail.p)
                g.setColor(238,117,43,20+6*t.trail.n)
                g.ellipse("fill",tx,ty,96*zoom,73*zoom)
                g.setColor(246,131,38,120) g.setLineWidth(zoom)
                g.ellipse("line",tx,ty,96*zoom,73*zoom)
            end
            local elapsed=t.fired and R.time-t.fired or 10
            if elapsed<.3 and t.targets then
                local f=elapsed/.3
                for _,p in ipairs(t.targets) do
                    local a,b=gui:g2s(p)
                    local c=t.key=="n" and {105,255,194,225*(1-f)} or t.key=="b" and {255,233,163,193*(1-f)} or {255,145,27,222*(1-f)}
                    line(c,zoom*2,x,y-22*zoom,a,b-12*zoom)
                    if t.key=="v" then
                        g.setColor(c) g.ellipse("line",a,b,zoom*f*79,zoom*f*60)
                    end
                end
            end
        end
    end
    if s.mode and not game.store.paused then
        local x,y=love.mouse.getPosition()
        local ctx=battle_point(game,x,y)
        local tx,ty
        if ctx then tx,ty=gui:s2g(ctx) end
        g.setColor(tx and valid(R,s.mode,{x=tx,y=ty}) and {159,238,85,155} or {249,79,49,185})
        local radius=s[s.mode].r*zoom
        g.setLineWidth(zoom*1.4) g.ellipse("line",x,y,radius,radius*.76,64)
        g.circle("fill",x,y,6*zoom)
    end
    g.pop()
end
return M
end)()

R.pack.talents=(function()
-- Battle-only specializations. No writes to templates or temporary changes
-- to armour, immunity, damage factors, attack schedules or control flags.
local M={}
local E,P
local band=require("bit").band
local min,max,floor=math.min,math.max,math.floor
local paths={
    {"keep","hero","guard",
        {"Живая крепость","Герой при угрозе 5 с возвращает 65% несмертельных потерь и втрое усиливает боевое лечение."},
        {"Под защитой стен","В стойке герой каждые 2 с лечит до трёх раненых союзников рядом. Первый импульс мгновенный."}},
    {"ram","hero","bolt",
        {"Разбег","Пройдя 90 шагов, герой таранит ближайшего наземного врага. Таран заряжается даже в бою."},
        {"Ударная волна","Таран бьёт ещё до трёх врагов вокруг цели. За каждого задетого врага герой лечится."}},
    {"line","unit","blade",
        {"Плечом к плечу","Получив удар рядом с другим бойцом, солдат контратакует наземного врага. Откат 4 с."},
        {"Связка щитов","Контратака ранит второго врага и на 4 с удваивает боевое лечение обоих бойцов."}},
    {"relay","unit","leaf",
        {"Эстафета","Когда у бойца остаётся меньше половины здоровья, он лечит другого раненого союзника рядом."},
        {"Вернуть долг","Боец получает половину переданного лечения. У обоих на 5 с боевое лечение растёт в 2,5 раза."}}
}
function M.install(R)
    E,P=require("entity_db"),require("path_db")
end
function M.start(R,game)
    local s={store=game.store,now=0,nextScan=0,picks={},units={},fx={}}
    R.talentState=s
    R.healing_factor=function(e)
        local state=s.units[e]
        if not state then return 1 end
        local n=(state.stance or 0)>s.now and 3 or 1
        if (state.aura or 0)>s.now then n=max(n,2) end
        if (state.relay or 0)>s.now then n=max(n,2.5) end
        return n
    end
end
local function isHero(e)
    return e.hero or type(e.expedition_role)=="string"
end
local function ally(R,e)
    if not e.pos or e.pending_removal or e.enemy then return false end
    if R.pack.heroes.is_ally(e) then return true end
    local h=e.health
    return type(e.expedition_role)=="string" and h and not h.dead and h.hp>0 and h.hp_max>0
end
function M.offers(R,game)
    local s=R.talentState
    if not s or not game.store then return {} end
    local valid={unit=true}
    for _,e in pairs(game.store.entities or {}) do
        if isHero(e) and not e.pending_removal and not e.enemy then valid.hero=true break end
    end
    -- Heroes may be waiting to enter at wave zero.
    local team=game.store.selected_team
    if type(team)=="table" and next(team) then valid.hero=true end
    local out={}
    local function add(p,stage,previous)
        local k,group=p[1],p[2]
        local card=p[stage+3]
        local id="talent_"..k.."_"..stage
        out[#out+1]={id=id,title=card[1],body=card[2],icon=p[3],take=function()
            if R.talentState~=s or s.picks[group]~=previous then return false end
            s.picks[group]={key=k,tier=stage}
            s.nextScan=0
            if R.log then R.log("talent "..id) end
            return true
        end}
    end
    for _,p in ipairs(paths) do
        local chosen=s.picks[p[2]]
        if valid[p[2]] then
            if not chosen then add(p,1)
            elseif chosen.key==p[1] and chosen.tier==1 then add(p,2,chosen) end
        end
    end
    return out
end
local function d2(a,b)
    local dx,dy=a.x-b.x,(a.y-b.y)/.7
    return dx*dx+dy*dy
end
local function nearest(list,pos,r,skip)
    local best,d=nil,r*r
    for _,e in ipairs(list) do
        if e~=skip then
            local q=d2(pos,e.pos)
            if q<d or (q==d and (not best or e.id<best.id)) then best,d=e,q end
        end
    end
    return best
end
local function wounded(list,e,r,skip)
    local best,frac=nil,1
    for _,u in ipairs(list) do
        if u~=e and not (skip and skip[u]) and u.health.hp<u.health.hp_max and d2(u.pos,e.pos)<=r*r then
            local x=u.health.hp/u.health.hp_max
            if x<frac or (x==frac and best and u.id<best.id) then best,frac=u,x end
        end
    end
    return best
end
local function fx(s,a,b,kind)
    if #s.fx>=48 then return end
    s.fx[#s.fx+1]={from={x=a.x,y=a.y+10},to={x=b.x,y=b.y+10},kind=kind,t=s.now}
end
local function heal(e,amount)
    local h=e.health
    local n=min(h.hp_max-h.hp,floor(amount+.5))
    if n>0 then h.hp=h.hp+n end
    return max(0,n)
end
local function strike(s,e,target,value)
    local hit=E:create_entity("damage")
    hit.source_id,hit.target_id,hit.value=e.id,target.id,floor(value+.5)
    hit.damage_type=DAMAGE_PHYSICAL
    table.insert(s.store.damage_queue,hit)
    fx(s,e.pos,target.pos,"hit")
end
-- Damage is sampled after the game resolves it. Lethal hits cannot resurrect.
local function keep(s,e,u,tier,loss)
    local h=e.health
    if s.now>=u.ready and (loss>=h.hp_max*.18 or h.hp<=h.hp_max*.42) then
        u.stance,u.ready,u.pulse=s.now+5,s.now+23,s.now
        fx(s,e.pos,e.pos,"shield")
    end
    if (u.stance or 0)<=s.now then return end
    if loss>0 then
        u.bank=(u.bank or 0)+loss*.65
        local amount=floor(u.bank)
        u.bank=u.bank-amount
        heal(e,amount)
    end
    if tier==2 and s.now>=u.pulse then
        u.pulse=s.now+2
        local seen={}
        for i=1,3 do
            local friend=wounded(s.allies,e,110,seen)
            if not friend then break end
            seen[friend]=true
            heal(friend,min(32,max(5,friend.health.hp_max*.085)))
            fx(s,e.pos,friend.pos,"heal")
        end
    end
end
local function ram(s,e,u,tier)
    local step=math.sqrt(d2(e.pos,u.pos))
    if step<=60 then u.dist=min(90,u.dist+step) end
    if u.dist<90 or s.now<u.ready then return end
    local t=nearest(s.foes,e.pos,92)
    if not t then return end
    u.dist,u.ready=0,s.now+4
    local power=min(48,15+floor(e.health.hp_max*.055))
    strike(s,e,t,power)
    if tier==2 then
        local n=1
        for _,v in ipairs(s.foes) do
            if v~=t and d2(v.pos,t.pos)<=65^2 then
                strike(s,e,v,power*.65)
                n=n+1
                if n==4 then break end
            end
        end
        heal(e,n*min(10,max(3,e.health.hp_max*.018)))
        fx(s,e.pos,e.pos,"heal")
    end
end
local function line(s,e,u,tier,loss)
    if loss<=0 or s.now<u.ready then return end
    local friend=nearest(s.soldiers,e.pos,65,e)
    if not friend then return end
    local t=nearest(s.foes,e.pos,64)
    if not t then return end
    u.ready=s.now+4
    local amount=min(25,5+e.health.hp_max*.075)
    strike(s,e,t,amount)
    if tier==2 then
        local other=nearest(s.foes,e.pos,64,t)
        if other then strike(s,e,other,amount) end
        u.aura=s.now+4
        s.units[friend].aura=u.aura
        fx(s,e.pos,friend.pos,"shield")
    end
end
local function relay(s,e,u,tier)
    if s.now<u.ready or e.health.hp*2>=e.health.hp_max then return end
    local friend=wounded(s.allies,e,100)
    if not friend then return end
    local n=heal(friend,min(32,max(6,e.health.hp_max*.15)))
    if n<=0 then return end
    fx(s,e.pos,friend.pos,"heal")
    u.ready=s.now+12
    if tier==2 then
        heal(e,n*.5)
        u.relay=s.now+5
        s.units[friend].relay=u.relay
    end
end
local skills={keep=keep,ram=ram,line=line,relay=relay}
local function groundEnemy(e)
    local path,vis,h=e.nav_path,e.vis,e.health
    return e.pos and h and not e.pending_removal and not h.dead and h.hp>0 and not h.ignore_damage
        and vis and vis.flags and band(vis.flags,F_FLYING)==0 and band(vis.bans or 0,F_AREA)==0
        and path and path.pi and path.ni and P:is_node_valid(path.pi,path.ni)
end
function M.tick(R,game,dt)
    local st,s=game.store,R.talentState
    if not s or st~=s.store or not next(s.picks) or st.paused or dt<=0 then return end
    s.now=s.now+dt
    if s.now<s.nextScan then return end
    s.nextScan=s.now+.09
    for i=#s.fx,1,-1 do
        if s.now-s.fx[i].t>=.48 then table.remove(s.fx,i) end
    end
    local units,allies,soldiers,foes={},{},{},{}
    for _,e in pairs(st.entities) do
        if ally(R,e) then
            local u=s.units[e] or {pos={x=e.pos.x,y=e.pos.y},ready=0,dist=0,hp=e.health.hp}
            units[e]=u
            allies[#allies+1]=e
            if not isHero(e) then soldiers[#soldiers+1]=e end
            u.loss=max(0,u.hp-e.health.hp)
        elseif e.enemy and groundEnemy(e) then foes[#foes+1]=e end
    end
    s.units,s.allies,s.soldiers,s.foes=units,allies,soldiers,foes
    for _,e in ipairs(allies) do
        local choice=s.picks[isHero(e) and "hero" or "unit"]
        local u=units[e]
        if choice and not (e.unit and e.unit.is_stunned) then
            skills[choice.key](s,e,u,choice.tier,u.loss)
        end
        u.pos.x,u.pos.y=e.pos.x,e.pos.y
    end
    for e,u in pairs(units) do u.hp=e.health.hp end
end
function M.draw(R,game)
    local s,gui=R.talentState,game.game_gui
    if not s or not gui or gui.gui_hud_hidden or not next(s.picks) then return end
    local g=love.graphics
    local z=(game.camera and game.camera.zoom or 1)*(game.game_scale or 1)
    g.push("all")
    for e,u in pairs(s.units) do
        if (u.stance or 0)>s.now and not e.pending_removal then
            local x,y=gui:g2s(e.pos)
            g.push() g.translate(x,y) g.scale(z,z)
            g.setColor(39,149,187,45) g.ellipse("fill",0,-13,22,25,24)
            g.setLineWidth(1.7) g.setColor(149,243,255,190) g.ellipse("line",0,-13,22,25,24)
            g.setColor(20,46,71,225) g.polygon("fill",-7,-32,7,-32,6,-24,0,-19,-6,-24)
            g.setColor(255,215,119) g.polygon("line",-7,-32,7,-32,6,-24,0,-19,-6,-24)
            g.pop()
        elseif u.dist>=90 then
            local x,y=gui:g2s(e.pos)
            g.setColor(249,202,79,230) g.setLineWidth(max(1,1.8*z))
            g.line(x-6*z,y+4*z,x,y+7*z,x+6*z,y+4*z)
        end
    end
    for _,f in ipairs(s.fx) do
        local t=min(1,(s.now-f.t)/.48)
        local x,y=gui:g2s(f.from)
        local u,v=gui:g2s(f.to)
        local r=(4+10*t)*z
        local alpha=225*(1-t)
        g.setLineWidth(max(1,z*1.6))
        if f.kind=="heal" then g.setColor(130,250,116,alpha)
        elseif f.kind=="shield" then g.setColor(153,233,255,alpha)
        else g.setColor(255,189,72,alpha) end
        if u~=x or v~=y then g.line(x,y,u,v) end
        g.circle("line",u,v,r,14)
    end
    g.pop()
end
return M

end)()

R.pack.banners=(function()
-- One company companion per battle. An order buys a recruit, a doctrine or a veteran drill.
-- Each regiment owns its entity and moves with the normal reinforcement controls.
local M={}
local E=require("entity_db")
local vec=require("klua.vector").v
local bit=require("bit")
local min,max,floor=math.min,math.max,math.floor
local troops={
 {name="Копейщик",icon="blade",hp=148,armor=.2,cd=3.5,
  {"Держит строй","Бьёт связанного боем врага на 18. Радиус 84, откат 3,5 с."},
  {"Второй ряд","Заодно бьёт другого врага рядом с целью на 12."},
  {"Зазубрина","Ранит ещё на 22, если цель уже потеряла половину здоровья."},
  {"Смена караула","Каждый третий выпад лечит до трёх бойцов у цели на 18."}},
 {name="Арбалетчик",icon="arrow",hp=85,armor=.05,cd=3.8,
  {"Высокая дуга","Болт на 20 раз в 3,8 с. Дальность 175. Сначала бьёт летунов."},
  {"Рикошет","Болт отскакивает от цели ещё в двух врагов по 8."},
  {"Клин","По одиночной цели добавляет 20 магического урона."},
  {"Сигнал к залпу","Каждый третий выстрел зовёт залп по четырём целям на 12."}},
 {name="Полевой лекарь",icon="leaf",hp=102,armor=.08,cd=4.8,
  {"Перевязка","Лечит на 18 самого раненого в радиусе 120 раз в 4,8 с."},
  {"Пара носилок","Второй раненый союзник получает 12 здоровья."},
  {"Жгучая мазь","Лечение обжигает до двух врагов у раненого на 12."},
  {"Сбор трав","Каждая третья перевязка лечит весь отряд рядом ещё на 12."}},
 {name="Подрывник",icon="gear",hp=111,armor=.12,cd=5.5,
  {"Запал","Ставит мину под врагом. Через 1 с взрыв на 16 по трём. Бросок до 130."},
  {"Картечь","Увеличивает радиус с 43 до 68. Цепляет до пяти врагов."},
  {"Липкая смола","Мина следует за целью до взрыва, даже если цель бежит."},
  {"Двойное дно","Каждая третья мина взрывается повторно спустя секунду."}}
}
M.troops=troops
local function live(e)
 return e and e.pos and e.health and not e.pending_removal and not e.health.dead and e.health.hp>0
end
local function copy(p) return vec(p.x,p.y) end
local function d2(p,q) return (p.x-q.x)^2+((p.y-q.y)/.75)^2 end
local function nearby(list,p,r,skip,pref)
 local targets={}
 for _,e in ipairs(list) do
  if e~=skip and d2(p,e.pos)<=r*r then targets[#targets+1]=e end
 end
 table.sort(targets,function(a,b)
  if pref then
   local x,y=pref(a),pref(b)
   if x~=y then return x<y end
  end
  local x,y=d2(p,a.pos),d2(p,b.pos)
  return x<y or (x==y and a.id<b.id)
 end)
 return targets
end
local function hit(s,e,t,n,kind)
 if not live(e) or not live(t) or t.health.ignore_damage then return end
 local q=E:create_entity("damage")
 q.target_id=t.id q.source_id=e.id q.value=n q.damage_type=kind or DAMAGE_PHYSICAL
 table.insert(s.store.damage_queue,q)
end
local function heal(e,n)
 if live(e) then e.health.hp=min(e.health.hp_max,e.health.hp+n) end
end
local function drawLine(s,a,b,key)
 if #s.fx<18 then s.fx[#s.fx+1]={a=copy(a),b=copy(b),ts=s.now,key=key} end
end
local function recruit(s)
 local captain=s.R.pet
 local pos=captain and (live(captain.e) and captain.e.pos or captain.origin)
 if not pos then return false end
 local data=troops[s.kind]
 local e=E:create_entity("soldier_reinforcement_base")
 e.pos=copy(pos)
 e.nav_rally.pos=copy(pos) e.nav_rally.center=copy(pos)
 e.reinforcement.duration=86400 e.reinforcement.ts=s.now e.reinforcement.fade=false
 e.reinforcement.squad_id=e.id
 e.ui.can_select=true e.ui.can_click=true
 e.health.hp=data.hp e.health.hp_max=data.hp e.health.armor=data.armor
 e.melee.attacks[1].damage_min=2 e.melee.attacks[1].damage_max=4
 e.motion.max_speed=88 e.level=1
 e.expedition_unit=s.kind
 s.game.simulation:queue_insert_entity(e)
 s.unit=e s.ready=s.now+1 s.inserting=s.now+1 s.hits=0 s.respawn=nil
 return true
end
function M.offers(R,game)
 local s=R.banners
 if not s or not R.pet or s.store~=game.store or s.veteran then return {} end
 local out={}
 local function offer(i,n)
  local t=troops[i]
  local data=t[n]
  local id="escort_"..i.."_"..n
  out[#out+1]={id=id,icon=t.icon,title=n==1 and t.name or data[1],body=data[2],
   owner=n==1 and "Нанять бойца" or n==4 and "Ветеран" or t.name,
   take=function()
    if R.banners~=s or R.battle~=s.store or s.store.game_outcome or s.store.paused or not R.pet or s.veteran then return false end
    if n==1 and not s.kind then
     s.kind=i
     if not recruit(s) then s.kind=nil return false end
    elseif s.kind==i and not s.path and (n==2 or n==3) then s.path=n
    elseif s.kind==i and s.path and n==4 then s.veteran=true
    else return false end
    return true
   end}
 end
 if not s.kind then for i=1,#troops do offer(i,1) end
 elseif not s.path then offer(s.kind,2) offer(s.kind,3)
 else offer(s.kind,4) end
 return out
end
local function fraction(e) return e.health.hp/e.health.hp_max end
local function air(e) return bit.band(e.vis.flags,F_FLYING)~=0 and 0 or 1 end
local function bound(e) return e.enemy.blockers and next(e.enemy.blockers)~=nil end
local function explode(s,e)
 local m=s.mine
 if m.lock and live(m.lock) then m.pos=copy(m.lock.pos) end
 if s.now<m.due then return end
 local targets=nearby(s.foes,m.pos,m.radius)
 for i=1,min(#targets,m.limit) do
  hit(s,e,targets[i],16,DAMAGE_EXPLOSION)
  drawLine(s,m.pos,targets[i].pos,4)
 end
 if m.echo then m.echo=false m.due=s.now+1 m.lock=nil else s.mine=nil end
end
local function assist(s,e)
 if s.mine then explode(s,e) end
 if s.ready>s.now or (e.unit and e.unit.is_stunned) then return end
 local k,path=s.kind,s.path
 local target
 if k==1 then
  for _,u in ipairs(nearby(s.foes,e.pos,84)) do
   if bound(u) and air(u)==1 then target=u break end
  end
 elseif k==2 then target=nearby(s.foes,e.pos,175,nil,air)[1]
 elseif k==3 then
  target=nearby(s.friends,e.pos,120,nil,fraction)[1]
  if target and fraction(target)>=1 then target=nil end
 else
  for _,u in ipairs(nearby(s.foes,e.pos,130)) do if air(u)==1 then target=u break end end
 end
 if not target then return end
 s.hits=s.hits+1 e.expedition_strike=s.now
 local proc=s.veteran and s.hits%3==0
 s.ready=s.now+troops[k].cd
 drawLine(s,e.pos,target.pos,k)
 if k==1 then
  hit(s,e,target,18)
  if path==2 then
   local other=nearby(s.foes,target.pos,48,target)[1]
   if other then hit(s,e,other,12) end
  elseif path==3 and fraction(target)<=.5 then hit(s,e,target,22) end
  if proc then
   local friends=nearby(s.friends,target.pos,82,nil,fraction)
   for i=1,min(3,#friends) do heal(friends[i],18) end
  end
 elseif k==2 then
  hit(s,e,target,20)
  local group=nearby(s.foes,target.pos,65,target)
  if path==2 then
   for i=1,min(#group,2) do hit(s,e,group[i],8) drawLine(s,target.pos,group[i].pos,k) end
  elseif path==3 and #group==0 then hit(s,e,target,20,DAMAGE_MAGICAL) end
  if proc then
   local list=nearby(s.foes,target.pos,85)
   for i=1,min(4,#list) do hit(s,e,list[i],12) end
  end
 elseif k==3 then
  heal(target,18)
  if path==2 then
   local other=nearby(s.friends,e.pos,120,target,fraction)[1]
   if other then heal(other,12) drawLine(s,e.pos,other.pos,k) end
  elseif path==3 then
   local foes=nearby(s.foes,target.pos,65)
   for i=1,min(2,#foes) do hit(s,e,foes[i],12,DAMAGE_MAGICAL) end
  end
  if proc then for _,u in ipairs(nearby(s.friends,e.pos,120)) do heal(u,12) end end
 else
  s.mine={pos=copy(target.pos),radius=path==2 and 68 or 43,limit=path==2 and 5 or 3,
   lock=path==3 and target or nil,due=s.now+1,echo=proc}
 end
end
-- Specialists are variants of ordinary enemies already scheduled for a lane.
-- Never spawn extra scripted enemies, award extra gold, reset HP or change navigation.
local threats={
 {"Пращник","Уводи бойцов из круга",145,38,2,18},
 {"Громила","Отводи блокирующих перед ударом",56,47,3,22},
 {"Ловчий","Держи отряд вместе",153,34,1,29},
 {"Грозовик","Не собирай бойцов в кучу",118,58,4,14},
 {"Часовой","Заблокируй до выстрела",174,39,2,23},
 {"Отравитель","Уйди из облака после первого удара",125,45,3,11}
}
M.threats=threats
local period={4,3,3,2}
local mult={.70,.90,1,1.15}
local function schedule(s,w)
 local first=s.total<=6 and 2 or 3
 if w<first or w>s.total or (w-first)%period[s.tier]~=0 then return end
 -- Fewer special attacks on maps that barely passed the previous tier-four run.
 if s.tight and w>math.floor(s.total*.65) then return end
 return 1+(s.id*5+s.offset+floor((w-first)/period[s.tier]))%#threats
end
M.schedule=schedule
local function eligible(s,e)
 local flags=e.vis.flags
 return not (e.hero or e.boss or e.soldier or e.enemy.boss or e.expedition_role or
  (s.R.boss and s.R.boss.e==e) or bit.band(flags,bit.bor(F_BOSS,F_FLYING))~=0)
  and (e.health.hp_max or 0)>=25 and e.health.hp_max<=1500
  and (e.enemy.lives_cost or 1)<5 and (e.nav_path.ni or 999)<=48
end
local function dangerous(s,b)
 local e=b.e
 local def=threats[b.kind]
 local now=s.now
 if not live(e) or s.store.entities[e.id]~=e or not s.R.pack.arsenal.tools.valid(e) then s.elite=nil return end
 if (e.unit and e.unit.is_stunned) or (b.kind==5 and bound(e)) then
  b.pos=nil b.repeatAt=nil b.ready=now+1.5 return
 end
 if now<b.ready then return end
 if not b.pos then
  local near=nearby(s.friends,e.pos,def[3])
  local target=near[1]
  if b.kind==2 and not bound(e) then return end
  if b.kind==3 or b.kind==4 then
   target=nil
   for _,u in ipairs(near) do
    local isolated=#nearby(s.friends,u.pos,def[4],u)==0
    if (b.kind==3)==isolated then target=u break end
   end
  end
  if not target then return end
  b.pos=copy(target.pos) b.ready=now+1.6 b.started=now
  return
 end
 local list=nearby(s.friends,b.pos,def[4])
 if (b.kind~=3 or #list==1) and (b.kind~=4 or #list>1) and (b.kind~=2 or bound(e)) then
  for i=1,min(#list,def[5]) do
   local amount=floor(def[6]*mult[s.tier]+.5)
   hit(s,e,list[i],amount,b.kind>=4 and DAMAGE_MAGICAL or DAMAGE_PHYSICAL)
   drawLine(s,e.pos,list[i].pos,5)
  end
 end
 if b.kind==6 and not b.repeatAt then
  b.repeatAt=true b.ready=now+1 b.started=now
 else b.pos=nil b.repeatAt=nil b.ready=now+6.5 end
end
function M.start(R,game)
 local st=game.store
 R.banners=nil
 if st.level_mode~=GAME_MODE_CAMPAIGN or not st.level_idx or not R.pack.levels.profiles()[st.level_idx] then return end
 local id=st.level_idx
 R.banners={R=R,game=game,store=st,id=id,total=st.wave_group_total or 0,
  tight=not R.mission and not R.frontier and (id==11 or id==13 or id==21),
  offset=R.frontier and 3 or R.mission and 2 or 0,tier=max(1,min(4,st.level_difficulty or 2)),
  next=0,now=R.time,wave=0,fx={},marked=0}
end
function M.tick(R,game,dt)
 local s=R.banners
 if not s or s.store~=game.store or game.store.game_outcome or game.store.paused or dt<=0 or R.time<s.next then return end
 local now=R.time
 s.now=now s.next=now+.15
 for i=#s.fx,1,-1 do if now-s.fx[i].ts>.35 then table.remove(s.fx,i) end end
 local w=s.store.wave_group_number or 0
 if w>s.wave then
  s.wave=w s.total=s.store.wave_group_total or s.total
  s.offer=schedule(s,w)
  s.opened=now
 end
 if s.offer and now-s.opened>18 then s.offer=nil end
 if not (s.kind or s.offer or s.elite) then return end
 local tools=R.pack.arsenal.tools
 s.friends={} s.foes={}
 local leader
 for _,e in pairs(s.store.entities) do
  if e.enemy then
   if tools.valid(e) and tools.allowed(e,false) then
    s.foes[#s.foes+1]=e
    if s.offer and not s.elite and eligible(s,e) and (not leader or e.id<leader.id) then leader=e end
   end
  elseif live(e) and not e.health.ignore_damage and R.heroes.is_ally(e) then
   s.friends[#s.friends+1]=e
  end
 end
 if leader then
  local n=s.offer
  s.offer=nil s.marked=s.marked+1
  s.elite={kind=n,e=leader,ready=now+1}
  if R.ui and not R.ui.open and (R.ui.noticeEnd or 0)<=now then
   R.ui.notice=threats[n][1].."   ·   "..threats[n][2] R.ui.noticeEnd=now+3.4
  end
 end
 if s.elite then dangerous(s,s.elite) end
 if not s.kind then return end
 local e=s.unit
 if e and s.store.entities[e.id]~=e and now<s.inserting then return end
 if live(e) and s.store.entities[e.id]==e then assist(s,e)
 else
  s.unit=nil s.mine=nil
  if not s.respawn then s.respawn=w+1 end
  if w>=s.respawn and w<=s.total then recruit(s) end
 end
end

-- Original insignia above the existing battle sprites. The danger ring stays on the ground.
local colors={{252,190,88},{112,203,255},{113,245,143},{255,151,82},{253,93,76}}
local function badge(g,x,y,z,n,enemy)
 g.push("all") g.translate(x,y) g.scale(z,z)
 g.setColor(42,22,22,245)
 g.polygon("fill",-8,-6,8,-6,8,2,0,9,-8,2)
 g.setColor(unpack(colors[enemy and 5 or n])) g.setLineWidth(1.7)
 g.line(-7,-5,7,-5,7,2,0,8,-7,2,-7,-5)
 if n==1 then g.line(0,5,0,-3) g.line(-3,0,0,-3,3,0)
 elseif n==2 then g.line(-4,-2,4,3) g.line(-4,3,4,-2)
 elseif n==3 then g.line(0,-3,0,4) g.line(-3,0,3,0)
 elseif n==4 then g.line(-4,-2,0,4,4,-2)
 elseif n==5 then g.circle("line",0,0,3)
 else g.line(2,-4,-2,0,2,0,-2,4) end
 g.pop()
end
function M.draw(R,game)
 local s=R.banners
 if not s or game.game_gui.gui_hud_hidden then return end
 local g=love.graphics
 local z=game.game_scale*game.camera.zoom
 local function pin(e,k,enemy)
  if not live(e) then return end
  local x,y=game.game_gui:g2s(e.pos)
  badge(g,x,y-(enemy and 53 or 42)*z,z,k,enemy)
 end
 local function ring(p,r,bad)
  local x,y=game.game_gui:g2s(p)
  local c=colors[bad and 5 or 2]
  g.setColor(c[1],c[2],c[3],47) g.ellipse("fill",x,y,r*z,r*z*.75,32)
  g.setLineWidth(1.8*z) g.setColor(c[1],c[2],c[3],224) g.ellipse("line",x,y,r*z,r*z*.75,32)
 end
 g.push("all")
 pin(s.unit,s.kind,false)
 if s.mine then ring(s.mine.pos,s.mine.radius,false) end
 local b=s.elite
 if b then
  pin(b.e,b.kind,true)
  if b.pos then ring(b.pos,threats[b.kind][4],true) end
 end
 for _,f in ipairs(s.fx) do
  local x,y=game.game_gui:g2s(f.a)
  local u,v=game.game_gui:g2s(f.b)
  local c=colors[f.key]
  g.setColor(c[1],c[2],c[3],max(0,215*(1-(R.time-f.ts)/.35)))
  g.setLineWidth(2*z) g.line(x,y-16*z,u,v-12*z)
 end
 g.pop()
end
return M

end)()

R.pack.ui=(function()
local M={}
local g=love.graphics
local floor,min,max=math.floor,math.min,math.max
local ink={37,23,24}
local ochre={166,99,53}
local edge={247,186,82}
local gold={255,220,123}
local silver={211,227,233}
local ivory={255,245,210}
local stone={64,59,68}
local shale={41,40,49}
local jade={151,238,140}
local function metrics()
    local w,h=g.getDimensions()
    local z=min(w/1220,h/765)
    return z,w/z,h/z
end
local function shape(x,y,w,h,c,k)
    k=k or 7
    g.setColor(c)
    g.polygon("fill",x+k,y,x+w-k,y,x+w,y+k,x+w,y+h-k,x+w-k,y+h,x+k,y+h,x,y+h-k,x,y+k)
end
local function panel(x,y,w,h,c,rim)
    shape(x-1,y-1,w+2,h+4,ink,10)
    shape(x+1,y+1,w-2,h-2,rim or ochre,9)
    shape(x+2,y+2,w-4,h-6,ink,8)
    shape(x+4,y+4,w-8,h-10,c or shale,6)
    g.setColor(255,244,197,47) g.rectangle("fill",x+10,y+4,w-20,1.5)
end
local function text(f,s,x,y,h,c,w,left)
    s=tostring(s)
    local k=min(h/f:getHeight(),w/max(1,f:getWidth(s)))
    if not left then x=x-f:getWidth(s)*k*.5 end
    g.setFont(f)
    g.setColor(ink) g.print(s,x,y+1.6,0,k,k)
    g.setColor(c) g.print(s,x,y,0,k,k)
end
local function wrap(f,s,x,y,width,h,c,limit)
    local _,lines=f:getWrap(s,width*f:getHeight()/h)
    if #lines>limit then
        h=h*limit/#lines
        _,lines=f:getWrap(s,width*f:getHeight()/h)
    end
    for i,line in ipairs(lines) do text(f,line,x,y+(i-1)*h,h,c,width) end
end
local function inside(x,y,w,h,m,n) return m>=x and n>=y and m<x+w and n<y+h end
local function ready(R,game)
    local gui,st=game.game_gui,game.store
    return gui and st and st==R.battle and not st.paused and not gui.gui_hud_hidden and
        (gui.mode=="IDLE" or gui.mode==GUI_MODE_RALLY_HERO or gui.mode==GUI_MODE_RALLY_RE)
end
local function cards(R,game)
    local r={}
    for _,k in ipairs({"company","banners","arsenal","talents"}) do
        if R.pack[k] then
            for _,c in ipairs(R.pack[k].offers(R,game)) do r[#r+1]=c end
        end
    end
    R.ui.cards=r
    R.ui.page=min(R.ui.page,max(1,math.ceil(#r/4)))
end
local function open(R,game)
    local u=R.ui
    u.open=not u.open u.notice=nil
    if u.open then
        local gui=game.game_gui
        if gui.mode==GUI_MODE_RALLY_HERO or gui.mode==GUI_MODE_RALLY_RE then gui.c_deselect() end
        if R.pet then R.pet.selected=false end
        cards(R,game)
        if u.cards[1] and u.cards[1].owner then u.page=1 end
    end
end
local function choose(R,game,i)
    local u=R.ui
    if not R.pet then
        if R.pack.company.hire(R,game,i) then
            u.open=false
            u.page=1
            u.notice="C    Выбрать первый перк"
            u.noticeEnd=R.time+6
        end
    else
        local c=u.cards[(u.page-1)*4+i]
        if i<=4 and c and u.points>0 and c.take() then
            u.points=u.points-1 u.open=false u.notice=c.title u.noticeEnd=R.time+2.6
            u.taken[#u.taken+1]=c.title
        end
    end
end
function M.start(R,game)
    R.ui={open=false,page=1,points=1,taken={},awarded=0,noticeEnd=0}
    R.ui.font=require("klove.font_db"):f("hud",40) or game.game_gui.comfort_font
    R.ui.body=game.game_gui.comfort_font or R.ui.font
end
function M.tick(R,game)
    local u=R.ui
    local earned=floor((game.store.wave_group_number or 0)/2)
    if earned>u.awarded then
        u.points=u.points+earned-u.awarded u.awarded=earned
        u.notice="Новый приказ    +1" u.noticeEnd=R.time+3
    end
    if not ready(R,game) then
        u.open=false R.shop.open=false
    elseif not u.introduced and not R.pet and not u.open and game.game_gui.mode=="IDLE" then
        u.introduced=true
        u.notice="C    Выбрать капитана"
        u.noticeEnd=R.time+6
    end
end
local translate={["в"]="d",["В"]="d",["т"]="n",["Т"]="n",["п"]="g",["П"]="g",["и"]="b",["И"]="b",["м"]="v",["М"]="v",["с"]="c",["С"]="c",["е"]="t",["Е"]="t",["к"]="r",["К"]="r",["ы"]="s",["Ы"]="s"}
function M.key(R,game,k,rep)
    if type(k)~="string" then return end
    k=translate[k] or k
    local gui=game.game_gui
    if R.pack.grimoire.key(R,game,k,rep) then return true end
    if R.field and R.field[k] and (k=="b" or k=="v" or k=="n") and not R.field.enabled[k] then return end
    if k=="g" and gui.mode=="TOWER_MENU" and not game.store.paused and not gui.gui_hud_hidden then
        return R.pack.workshop.key(R,game,k,rep)
    end
    if not rep and not game.store.paused and not gui.gui_hud_hidden and
       gui.mode and gui.mode:match("^POWER_") and
       (k=="c" or k=="g" or (k=="t" and R.pet) or (R.field and (k=="b" or k=="v" or k=="n"))) then
        gui.c_deselect()
    end
    if not ready(R,game) then return end
    local u,a=R.ui,R.pet
    if R.pack.workshop.key(R,game,k,rep) then return true end
    local field=R.field
    if field and not u.open and (k=="b" or k=="v" or k=="n") then
        if not rep then
            if gui.mode~="IDLE" then gui.c_deselect() end
            if k=="n" then R.pack.fieldworks.aim(R,k)
            elseif k=="b" and (love.keyboard.isDown("lctrl") or love.keyboard.isDown("rctrl")) then
                local _,msg=R.pack.fieldworks.special(R,k,true)
                u.notice=msg u.noticeEnd=R.time+1.8
            elseif love.keyboard.isDown("lshift") or love.keyboard.isDown("rshift") then
                local action=field[k].master and R.pack.fieldworks.special or R.pack.fieldworks.upgrade
                local _,msg=action(R,k)
                u.notice=msg u.noticeEnd=R.time+1.8
            else
                R.pack.fieldworks.aim(R,k)
            end
        end
        return true
    end
    if field and field.mode then
        field.mode=nil
        if k=="escape" or k=="s" then return true end
    end
    if k=="c" or (u.open and k=="escape") then
        if not rep then open(R,game) end
        return true
    end
    if u.open then
        if love.keyboard.isDown("lalt","ralt") then return true end
        if not rep then
            if k:match("^[1-5]$") then choose(R,game,tonumber(k))
            elseif a and (k=="left" or k=="right" or k=="tab") then
                u.page=1+(u.page-1+(k=="left" and -1 or 1))%max(1,math.ceil(#u.cards/4))
            end
        end
        return true
    end
    if a then
        if k=="t" then
            if not rep and a.e then
                local gui=game.game_gui
                if gui.mode~= "IDLE" then gui.c_deselect() end
                a.selected=not a.selected
            end
            return true
        elseif k=="r" then
            if not rep and not R.pack.company.cast(R) and a.e and R.time>=a.ready then
                u.notice=a.card.key=="jay" and "Нет раненых врагов" or "Нет цели в радиусе"
                u.noticeEnd=R.time+1.5
            end
            return true
        elseif a.selected and k=="s" then
            if not rep then R.pack.company.stop(R) end
            return true
        elseif k=="escape" and a.selected then a.selected=false return true
        elseif k:match("^[0-9qwe]$") then a.selected=false end
    end
end
local function boxes(a,u,w,h,field)
    local boxes={}
    local function add(x,y,width,height,act) boxes[#boxes+1]={x,y,width,height,act} end
    local right=w-103
    add(right-135,4,135,42,"c")
    if not u.open then
        local left=a and right-344 or right-135
        if field then
            for _,k in ipairs({"v","b","n"}) do
                if field.enabled[k] then left=left-50 add(left+1,4,47,42,k) end
            end
        end
        add(left-49,4,47,42,"g")
    end
    if a then
        add(right-344,4,147,42,"t")
        add(right-194,4,56,42,"r")
    end
    if u.open then
        local count=a and 4 or 5
        local x=w/2-count*110
        local y=h/2-172
        for i=1,count do add(x+(i-1)*220+4,y,212,350,i) end
        if a then
            local n=math.ceil(#u.cards/4)
            for i=1,n do add(w/2-n*23+3+(i-1)*46,y+363,40,33,"p"..i) end
        end
    end
    return boxes
end
function M.press(R,game,x,y,b)
    if R.pack.roster.press(R,game,x,y,b) then return true end
    if not ready(R,game) then return end
    local z,w,h=metrics()
    local a,u=R.pet,R.ui
    if R.pack.workshop.press(R,game,x,y,b) then return true end
    for _,box in ipairs(boxes(a,u,w,h,R.field)) do
        local bx,by,bw,bh,act=unpack(box)
        if inside(bx,by,bw,bh,x/z,y/z) then
            if b==1 then
                if type(act)=="number" then choose(R,game,act)
                elseif act:sub(1,1)=="p" then u.page=tonumber(act:sub(2))
                elseif not u.open or act=="c" then M.key(R,game,act,false) end
            end
            return true
        end
    end
    if R.pack.grimoire.press(R,game,x,y,b) then return true end
    if u.open then u.open=false return true end
    if R.field and R.field.mode then
        if b==2 then R.field.mode=nil return true end
        local ctx=battle_point(game,x,y)
        if b==1 and ctx then
            local tx,ty=game.game_gui:s2g(ctx)
            if not R.pack.fieldworks.place(R,R.field.mode,{x=tx,y=ty}) then
                u.notice="Нужно свободное место" u.noticeEnd=R.time+1.25
            end
        elseif b==1 then R.field.mode=nil return false end
        return true
    end
    if R.pack.roster.inspect(R,game,x,y,b) then return true end
    if a and a.e then
        local gui=game.game_gui
        local ctx=battle_point(game,x,y)
        if not ctx then
            if b==1 then a.selected=false end
            return
        end
        if b==1 and a.selected then a.selected=false return true end
        if b==1 and gui.mode=="IDLE" then
            local sx,sy=gui:g2s(a.e.pos)
            local f=game.game_scale*game.camera.zoom
            if math.abs(x-sx)<17*f and y<=sy+7*f and y>=sy-35*f then a.selected=true return true end
        elseif b==2 and a.selected then
            local tx,ty=gui:s2g(ctx)
            local append=love.keyboard.isDown("lshift") or love.keyboard.isDown("rshift")
            if not R.pack.company.move(R,{x=tx,y=ty},append) then
                u.notice="Нужна точка на дороге" u.noticeEnd=R.time+1.4
            end
            return true
        end
    end
end
local marks={storm="gale",frost="gale",fire="forge",gear="forge",leaf="fern",guard="rock",blade="jay",skull="jay",arrow="fern",bolt="forge"}
local function symbol(key,col)
    local function stroke(w,...)
        g.setColor(ink) g.setLineWidth(w+4) g.line(...)
        g.setColor(col) g.setLineWidth(w) g.line(...)
    end
    if key=="guard" then
        g.setColor(col) g.polygon("fill",-22,-18,0,-24,22,-18,18,8,0,24,-18,8)
        g.setColor(shale) g.polygon("fill",0,-18,16,-14,12,6,0,17)
    elseif key=="fire" or key=="leaf" then
        g.setColor(col) g.polygon("fill",-18,8,-14,-8,8,-28,17,0,12,18,-6,25)
        stroke(3,-14,26,3,-8)
    elseif key=="arrow" or key=="blade" then
        stroke(7,-19,20,16,-17)
        if key=="arrow" then stroke(5,2,-18,19,-20,18,-3) else stroke(4,-17,0,1,16) end
    elseif key=="skull" then
        g.setColor(col) g.circle("fill",0,-5,20) g.rectangle("fill",-10,7,20,15)
        g.setColor(ink) g.circle("fill",-8,-3,5) g.circle("fill",8,-3,5)
    elseif key=="gear" or key=="frost" then
        for i=0,2 do g.rotate(math.pi/3) stroke(5,-23,0,23,0) end
        g.setColor(col) g.circle("fill",0,0,11) g.setColor(ink) g.circle("fill",0,0,6)
    else
        g.setColor(col) g.polygon("fill",2,-26,19,-26,3,-5,16,-5,-16,27,-5,5,-18,5)
    end
end
local function option(R,box,c,i,hover)
    local u=R.ui
    local f,b=u.font,u.body
    local art=R.pack.art
    local x,y,w,h=unpack(box)
    local key=c.key or marks[c.icon] or "rock"
    local palette=art.palette[key]
    local mid=x+w/2
    panel(x,y,w,h,hover and {71,62,65} or shale,hover and gold or ochre)
    shape(x+9,y+10,w-18,99,palette[1],5)
    g.setColor(31,23,36,95)
    g.circle("fill",mid,y+60,42)
    if c.key then art.actor(key,mid,y+98,2.25,1,R.time,false,0)
    else
        g.push("all") g.translate(mid,y+60) symbol(c.icon,palette[3]) g.pop()
    end
    shape(x+11,y+12,29,30,ink,5)
    text(f,i,x+25,y+15,22,gold,20)
    text(f,c.name or c.title,mid,y+117,26,ivory,w-22)
    if c.key then
        text(b,c.job.."   ·   "..c.hp.." ОЗ",mid,y+148,17,palette[3],w-18)
        wrap(b,c.passive,mid,y+174,w-23,18,silver,4)
        text(f,"R   "..c.skill,mid,y+243,21,gold,w-24)
        wrap(b,c.desc.."  "..c.cd.." с",mid,y+270,w-22,17,ivory,4)
    else
        wrap(b,c.body,mid,y+167,w-25,20,silver,6)
        local rank=tonumber(c.id:match("(%d+)$")) or 1
        local label=c.owner or (rank==1 and "Выбрать путь" or rank==2 and "Развить" or "Вершина пути")
        text(f,u.points>0 and label or "Нет приказов",mid,y+301,21,u.points>0 and gold or silver,w-30)
    end
end
local function draw_recovery(R,game,z,w,h)
    local pet = R.pet
    local unit = pet and pet.selected and pet.e or game.game_gui.selected_entity
    if not unit or not unit.pos then return end
    local rate, healing = R.heroes.recovery(unit)
    if not rate or rate <= 0 then return end
    local x,y = game.game_gui:g2s(unit.pos)
    x = max(66,min(w-66,x/z))
    y = y/z + 23
    if y > h-104 then y = y-110 end
    local value = string.format("+%.1f ОЗ/с", rate):gsub("%.", ",")
    local label = healing and value or ("В бою  "..value)
    local width = healing and 88 or 126
    g.setColor(26,19,28,205)
    g.rectangle("fill",x-width/2,y,width,22,5)
    text(R.ui.body,label,x,y+2,17,healing and jade or silver,width-7)
end

function M.draw(R,game)
    if R.pack.roster.build(R,game) then return end
    if not ready(R,game) then return end
    local u,a=R.ui,R.pet
    local z,w,h=metrics()
    local mx,my=love.mouse.getPosition()
    mx,my=mx/z,my/z
    local f,b=u.font,u.body
    g.scale(z,z)
    if R.shop.open then return R.pack.workshop.draw(R,game,z,w,h,mx,my) end
    R.pack.grimoire.hud(R,z,w,h,mx,my)
    if not u.open and not (R.field and R.field.mode) then draw_recovery(R,game,z,w,h) end
    local right=w-103
    local hint
    if u.open then
        g.setColor(14,12,21,170) g.rectangle("fill",0,0,w,h)
        local y=h/2-172
        local d=R.frontier and R.pack.roads.data(R.battle.level_idx)
        local title=a and ("Приказы отряду    ·    "..u.points) or ((d and d.title.."    ·    " or "").."Выбери капитана")
        text(f,title,w/2,y-63,39,gold,1040)
        if a then
            text(b,"Новый приказ каждые две волны. Ветки одного класса исключают друг друга.",w/2,y-26,18,ivory,1000)
            local known=table.concat(u.taken,"   /   ")
            text(b,known~="" and known or "Стрелки листают страницы",w/2,y+406,18,jade,1020)
        else
            text(b,"Один капитан на бой.   T   выбор       ПКМ   идти       Shift   маршрут       R   способность",w/2,y+371,21,ivory,1060)
        end
        text(b,"С    закрыть     ·     Бой продолжается",w/2,y+438,17,ivory,684)
    end
    for _,box in ipairs(boxes(a,u,w,h,R.field)) do
        local x,y,bw,bh,act=unpack(box)
        local hover=inside(x,y,bw,bh,mx,my)
        if type(act)=="number" then
            local c=a and u.cards[act+(u.page-1)*4] or not a and R.pack.company.roster[act]
            if c then option(R,box,c,act,hover) end
        elseif act:sub(1,1)=="p" then
            local page=tonumber(act:sub(2))
            panel(x,y,bw,bh,stone,(u.page==page or hover) and gold or ochre)
            text(f,page,x+bw/2,y+5,20,u.page==page and gold or silver,28)
        else
            local on=act=="t" and a.selected or act=="c" and (u.points>0 or not a)
            panel(x,y,bw,bh,on and {89,62,39} or shale,(on or hover) and gold or ochre)
            if act=="g" then
                text(f,"G",x+bw/2,y+9,21,gold,bw-9)
                if hover then
                    panel(x-35,50,268,42,shale,ochre)
                    text(b,"Мастерская   ·   5 улучшений",x+99,60,18,ivory,247)
                end
            elseif act=="b" or act=="v" or act=="n" then
                local t=R.field[act]
                local wait=t.ready-R.time
                local label=wait>0 and R.pack.fieldworks.seconds(wait).."с" or act:upper()
                if wait>0 then
                    text(f,label,x+bw/2,y+9,21,silver,bw-9)
                else
                    R.pack.roster.icon(R,act,x+19,y+34,.63,R.time)
                    text(b,label,x+bw-11,y+7,14,R.field.mode==act and jade or gold,13)
                end
                if t.master then
                    local f=t.cool and 1-max(0,t.cool-R.time)/(act=="b" and 29 or 32) or 1
                    g.setColor(f<1 and edge or jade)
                    g.rectangle("fill",x+9,y+bh-9,(bw-18)*f,2.5)
                end
                if hover then hint=t end
            elseif act=="c" then
                text(f,a and "C   Перки  "..u.points or "C   Капитан",x+bw/2,y+9,21,on and gold or ivory,bw-19)
            elseif act=="r" then
                local wait=a.e and a.ready or a.respawn
                text(f,wait>R.time and R.pack.fieldworks.seconds(wait-R.time).."с" or "R",x+bw/2,y+8,22,wait>R.time and silver or jade,bw-12)
                if hover then hint=a.card.skill.."    ·    "..a.card.cd.." с" end
            else
                R.pack.art.actor(a.card.key,x+24,y+36,.9,1,R.time,false,0)
                text(f,"T   "..a.card.name,x+90,y+4,20,ivory,86)
                shape(x+48,y+28,85,6,ink,2)
                if a.e then g.setColor(jade) g.rectangle("fill",x+49,y+29,83*a.e.health.hp/a.e.health.hp_max,4) end
                if hover then hint="Ур. "..(a.level or 1).."   "..a.card.job.."    ·    "..(a.e and floor(a.e.health.hp) or 0).." / "..a.card.hp end
            end
        end
    end
    if not u.open then
        if type(hint)=="table" and hint.key=="n" then
            panel(right-522,50,365,142,shale,ochre)
            text(f,hint.name,right-340,60,22,gold,330)
            wrap(b,"Раз в 3 с лечит самого раненого на "..hint.power.." ОЗ. Каждый третий раз лечит до четырёх бойцов.",right-340,88,330,17,ivory,3)
            text(b,hint.p and "Перенос раз в 16 с    ·    G улучшения" or "Постройка   160 монет",right-340,157,17,jade,334)
        elseif type(hint)=="table" then
            local t=hint
            panel(right-442,50,365,t.master and t.key=="b" and 232 or 193,shale,ochre)
            text(f,t.name,right-259,59,22,gold,330)
            local sentence=t.key=="b" and "Два болта, каждый третий залп пробивает броню и задевает до пяти целей." or "Бьёт по скоплению до шести целей. Если цель одна, урон удваивается."
            wrap(b,sentence,right-259,87,333,17,ivory,3)
            local first=t.key=="b" and math.floor(t.power*1.65+.5) or t.power
            text(b,string.format("Урон %d   ·   %.2f с   ·   Перенос %d с",first,t.period,t.delay),right-259,145,17,jade,334)
            local effect=t.key=="b" and "Третий залп бьёт и самую живучую цель." or "После удара земля обжигает врагов трижды."
            local prompt=t.master and "Активно" or ("Shift + "..t.key:upper().."    "..R.pack.fieldworks.cost(t.key).." монет")
            if t.master then
                local seconds=R.pack.fieldworks.seconds((t.cool or 0)-R.time)
                prompt="Shift + "..t.key:upper().."   "..(seconds>0 and (seconds.." с") or "Готово")
                effect=t.key=="b" and "Раз в 29 с бьёт три самые живучие цели сквозь броню." or "Раз в 32 с поджигает до трёх групп у выхода."
            end
            text(f,prompt,right-259,169,18,gold,332)
            wrap(b,effect,right-259,193,329,16,ivory,2)
            if t.master and t.key=="b" then
                wrap(b,"Ctrl + B    Те же три стрелы в одну сильную цель в радиусе. Общая перезарядка.",right-259,233,329,16,jade,2)
            end
        elseif hint then
            panel(right-343,50,341,113,shale,ochre)
            text(f,hint,right-172,60,21,gold,309)
            wrap(b,mx>right-197 and a.card.desc or a.card.passive,right-172,91,309,18,ivory,3)
        elseif R.field and R.field.mode and not (u.notice and R.time<u.noticeEnd) then
            panel(right-370,50,369,36,shale,ochre)
            text(b,"ЛКМ   поставить       ПКМ   отменить",right-186,58,18,ivory,340)
        elseif u.notice and R.time<u.noticeEnd then
            panel(right-256,51,255,36,shale,ochre)
            text(b,u.notice,right-129,58,18,gold,232)
        end
        local boss=R.boss
        if boss and boss.e then
            local bx=min(w/2,w-777)
            panel(bx-123,4,246,43,shale,ochre)
            text(f,boss.name,bx,7,19,gold,224)
            g.setColor(220,64,42,255) g.rectangle("fill",bx-106,32,212*boss.e.health.hp/boss.e.health.hp_max,5)
        end
    end
end
M.skin={metrics=metrics,panel=panel,text=text,wrap=wrap,inside=inside,shape=shape}
return M

end)()

R.pack.career=(function()
-- Account for each captain separately. No writes to the game's slot format.
local M={}
local g=love.graphics
local min,max,floor=math.min,math.max,math.floor
local function slot()
    local i=tonumber(require("storage").active_slot_idx) or tonumber(main.params.slot)
    return i and i>=1 and i<=99 and i%1==0 and i or nil
end
M.slot=slot
local function file(i,seq) return "Captains-"..i.."-"..(seq%2)..".txt" end
local function level(h) return 1+floor(h.xp/5) end
local function free(h) return level(h)-1-h[1]-h[2]-h[3] end
local function decode(raw,i)
    if not raw or #raw>512 then return end
    local seq,k,body=raw:match("^C1 (%d+) ([0-5])\n(.*)end\n$")
    if not body or #seq>10 then return end
    local p={slot=i,seq=tonumber(seq),pick=tonumber(k)}
    for row in body:gmatch("([^\n]+)\n") do
        local x,a,b,c,d=row:match("^(%d+) ([0-3]) ([0-3]) ([0-3]) ([0-2])$")
        if not x or tonumber(x)>45 then return end
        local h={tonumber(a),tonumber(b),tonumber(c),xp=tonumber(x),path=tonumber(d)}
        if free(h)<0 or h.path>0 and level(h)<3 then return end
        p[#p+1]=h
    end
    if #p==5 then return p end
end
function M.load(i)
    local p={slot=i,seq=0,pick=0}
    for k=1,5 do p[k]={0,0,0,xp=0,path=0} end
    if i then
        for n=0,1 do
            local f=file(i,n)
            if love.filesystem.isFile(f) then
                local prev=decode(love.filesystem.read(f),i)
                if prev and prev.seq>p.seq then p=prev end
            end
        end
    end
    return p
end
function M.save(p)
    if not p.slot then return false end
    local seq=p.seq+1
    local data={"C1 "..seq.." "..p.pick}
    for _,h in ipairs(p) do data[#data+1]=table.concat({h.xp,h[1],h[2],h[3],h.path}," ") end
    local s=table.concat(data,"\n").."\nend\n"
    local f=file(p.slot,seq)
    if not decode(s,p.slot) or not love.filesystem.write(f,s) or love.filesystem.read(f)~=s then return false end
    p.seq=seq
    return true
end
function M.apply(R,k)
    local a=R.pet
    local h=R.career.profile[k]
    a.index=k a.level=level(h)
    a.echo,a.medic,a.focus=h[1],h[2],h[3]
    if h.path>0 then a.contract=h.path end
    if a.e then a.e.level=a.level end
end
function M.start(R,game)
    R.career={profile=M.load(slot()),paid=max(0,(game.store.wave_group_number or 0)-1)}
end
function M.reward(R,st)
    local c=R.career
    local a=R.pet
    if not c or st~=R.battle or c.finished then return end
    local win=type(st.game_outcome)=="table" and st.game_outcome.victory
    local paid=win and (st.wave_group_total or st.wave_group_number or 0)+2 or max(0,(st.wave_group_number or 0)-1)
    if win then c.finished=true end
    if paid<=c.paid then return end
    local gain=paid-c.paid
    c.paid=paid
    if not a or not a.index then return end
    local h=c.profile[a.index]
    if h.xp>=45 then return end
    local old=level(h)
    h.xp=min(45,h.xp+gain)
    M.apply(R,a.index)
    local ok=M.save(c.profile)
    if R.ui and (not ok or level(h)>old) then
        R.ui.notice=ok and a.card.name.."    Ур. "..level(h).."   +1 очко" or "Опыт не сохранён"
        R.ui.noticeEnd=R.time+4
    end
end
function M.tick(R,game)
    local c=R.career
    if c.profile.slot==nil and slot() then c.profile=M.load(slot()) end
    if not R.pet and c.profile.pick>0 and not game.store.game_outcome and R.time>=(c.retry or 0) then
        c.retry=R.time+.25
        if R.pack.company.hire(R,game,c.profile.pick) then
            R.pet.selected=false
            R.ui.introduced=true
        end
    end
    M.reward(R,game.store)
end

local brass={238,182,71}
local gold={255,220,133}
local cream={255,245,219}
local slate={64,61,79}
local wood={61,43,32}
local dark={37,28,21}
local green={161,246,132}
local moss={53,94,58}
local function action(v,k)
    local p,i=v.p,v.i
    local h=p[i]
    if k=="tab" then v.open=not v.open v.err=nil return end
    if k<0 then v.i=-k return end
    if k==0 then p.pick=p.pick==i and 0 or i
    elseif k==6 then h[1],h[2],h[3],h.path=0,0,0,0
    elseif k<=3 and h[k]<3 and free(h)>0 then h[k]=h[k]+1
    elseif (k==4 or k==5) and level(h)>=3 then h.path=k-3
    else return end
    if not M.save(p) then v.p=M.load(p.slot) v.err=true else v.err=nil end
end
local function draw(R,v)
    local s=R.pack.ui.skin
    local z,w,h=s.metrics()
    local x,y=(w-870)/2,(h-600)/2
    local mx,my=love.mouse.getPosition()
    mx,my=mx/z,my/z
    local panel,text,wrap=s.panel,s.text,s.wrap
    local f,b=v.font,v.body
    local p,i=v.p,v.i
    local a=p[i]
    local list=R.pack.company.roster
    local card=list[i]
    v.boxes={}
    local function box(id,l,t,bw,bh,color,on)
        local hot=s.inside(l,t,bw,bh,mx,my)
        v.boxes[#v.boxes+1]={l*z,t*z,bw*z,bh*z,id}
        panel(l,t,bw,bh,color,hot and cream or on and brass or {130,118,110})
    end
    g.scale(z,z)
    if not v.open then
        local l=w/2+363
        local t=h/2-239
        box("tab",l,t,181,70,wood,true)
        local picked=p.pick>0 and list[p.pick]
        R.pack.art.actor((picked or card).key,l+31,t+54,1.25,1,love.timer.getTime(),false,0)
        text(f,"Капитаны",l+110,t+11,23,gold,116)
        text(b,picked and picked.name.."   ·   "..level(p[p.pick]) or "Выбрать",l+110,t+38,17,picked and green or cream,114)
        return
    end
    g.setColor(12,9,13,170) g.rectangle("fill",0,0,w,h)
    panel(x,y,870,600,wood,{164,162,183})
    panel(x+7,y+6,856,56,slate,{167,161,182})
    text(f,"Капитаны",x+435,y+15,32,cream,484)
    box("tab",x+22,y+13,128,40,wood)
    text(f,"‹  Герои",x+86,y+20,21,cream,108)
    for k,c in ipairs(list) do
        local l=x+19+(k-1)*167
        box(-k,l,y+75,163,86,k==i and {95,65,41} or dark,k==i)
        R.pack.art.actor(c.key,l+36,y+139,1.52,1,love.timer.getTime(),false,0)
        text(f,c.name,l+107,y+89,23,k==i and gold or cream,89)
        text(b,"Ур. "..level(p[k]),l+107,y+116,17,cream,89)
        if p.pick==k then text(b,"В отряде",l+107,y+135,15,green,89) end
    end
    panel(x+19,y+175,282,350,dark)
    text(f,card.job,x+160,y+190,24,gold,252)
    R.pack.art.actor(card.key,x+160,y+343,3.55,1,love.timer.getTime(),false,0)
    text(b,level(a)==10 and "Уровень 10" or "Уровень "..level(a).."     Опыт "..(a.xp%5).." / 5",x+160,y+353,19,cream,250)
    for j=1,5 do
        s.shape(x+41+(j-1)*48,y+379,45,9,(a.xp%5>=j or level(a)==10) and {88,196,250} or slate,2)
    end
    wrap(b,card.passive,x+160,y+399,250,17,cream,3)
    text(f,"R   "..card.skill.."   ·   "..card.cd.." с",x+160,y+450,19,gold,251)
    wrap(b,card.desc,x+160,y+474,253,16,cream,3)
    text(f,"Навыки    ·    Очки "..free(a),x+324,y+181,25,gold,325,true)
    box(6,x+702,y+176,148,34,slate)
    text(b,"Сбросить",x+776,y+182,17,cream,132)
    local skills={{"Двойной приём","Повторяет каждое "..(7-min(3,a[1]+1)).."-е применение пассивки."},
        {"Перевязка","При R лечит до "..min(3,a[2]+1).." раненых рядом на 24 ОЗ."},
        {"Боевой ритм","Пассивка сокращает откат R на "..(.25*min(3,a[3]+1)).." с."}}
    for j,d in ipairs(skills) do
        local t=y+219+(j-1)*57
        local ok=free(a)>0 and a[j]<3
        box(j,x+316,t,535,54,ok and {81,59,38} or dark,ok)
        text(f,d[1].."    "..a[j].."/3",x+332,t+4,20,cream,365,true)
        text(b,(a[j]<3 and "Далее  " or "")..d[2],x+332,t+27,16,gold,455,true)
        text(f,ok and "+" or a[j]==3 and "III" or "",x+819,t+10,25,green,42)
    end
    text(f,level(a)<3 and "Специализация с 3-го уровня" or "Выбери одну специализацию",x+583,y+395,21,gold,512)
    for j,d in ipairs(R.pack.company.contracts[card.key]) do
        local l=x+316+(j-1)*270
        box(j+3,l,y+424,265,101,a.path==j and moss or dark,a.path==j)
        text(f,d[1],l+132,y+432,20,a.path==j and green or gold,241)
        wrap(b,d[3],l+132,y+458,241,15,cream,4)
    end
    box(0,x+19,y+537,282,48,p.pick==i and slate or moss,true)
    text(f,p.pick==i and "Убрать из отряда" or "Взять в отряд",x+160,y+546,24,cream,253)
    text(b,v.err and "Ошибка записи. Проверь свободное место." or "Дополнительное место в отряде. Выбор сохраняется.",x+585,y+539,17,v.err and {255,114,92} or green,516)
    text(b,"За волну +1 опыта, за победу ещё +2. Сброс бесплатный.",x+585,y+562,16,cream,514)
end

function M.install(R)
    local director=require("director")
    local room,v
    local function visible()
        local screen=director.active_item
        if not screen or screen~=package.loaded.screen_map or not screen.window then room=nil v=nil return end
        local current=room and room.parent==screen.window and room or screen.window:ci("hero_room_view")
        if not current or current.hidden then room=current v=nil return end
        if not v or room~=current or v.p.slot~=slot() then
            local p=M.load(slot())
            v={p=p,i=max(1,p.pick),boxes={},font=require("klove.font_db"):f("hud",40),body=g.newFont("_assets/kr6-desktop/fonts/DroidSansBold.ttf",30)}
            room=current
        end
        return v
    end
    local present=g.present
    function g.present(...)
        local view=visible()
        if view and not R.failed.room then
            g.push("all") g.origin() g.setScissor() g.setShader()
            local ok,err=pcall(draw,R,view)
            g.pop()
            if not ok then R.failed.room=err R.log(err) end
        end
        return present(...)
    end
    local down,up,keys,release=love.mousepressed,love.mousereleased,love.keypressed,love.keyreleased
    local captured={}
    function love.mousepressed(x,y,b,...)
        local view=visible()
        if view and not R.failed.room then
            if b==1 then
                for _,box in ipairs(view.boxes) do
                    if R.pack.ui.skin.inside(box[1],box[2],box[3],box[4],x,y) then
                        captured[b]=true action(view,box[5]) view.boxes={} return
                    end
                end
            end
            if view.open then
                if b==2 then view.open=false view.boxes={} end
                captured[b]=true return
            end
        end
        if down then return down(x,y,b,...) end
    end
    function love.mousereleased(x,y,b,...)
        if captured[b] then captured[b]=nil return end
        if up then return up(x,y,b,...) end
    end
    function love.keypressed(k,...)
        if v and v.open and not R.failed.room and visible() then
            captured[k]=true
            if k=="escape" then v.open=false v.boxes={}
            elseif k=="left" or k=="right" then v.i=(v.i-1+(k=="left" and -1 or 1))%5+1
            elseif k:match("^[1-5]$") then v.i=tonumber(k) end
            return
        end
        if keys then return keys(k,...) end
    end
    function love.keyreleased(k,...)
        if captured[k] then captured[k]=nil return end
        if release then return release(k,...) end
    end
    local update=R.game.update
    function R.game:update(...)
        local st=self.store
        local result=update(self,...)
        if st and st.game_outcome and not R.failed.reward then
            local ok,err=pcall(M.reward,R,st)
            if not ok then R.failed.reward=err R.log(err) end
        end
        return result
    end
end
return M

end)()

R.pack.workshop=(function()
-- Each purchase belongs to one site. Branches from C remain independent.
local M={}
local min,max,floor=math.min,math.max,math.floor
local families={
    bow={"Стрелки","hunt","sky","fork","pick","rescue"},
    rune={"Магия","arc","drain","solo","spark","ward"},
    siege={"Артиллерия","shell","crush","scatter","bore","flare"},
    guard={"Казармы","aid","breakout","cover","triage","charge"},
    n={"Родник","dew","cascade","thorns","sanctuary","tide"},
    b={"Дозорная башня","skewer","falcon","pin","bounty","rear"},
    v={"Огненный маяк","kiln","wildfire","cinder","brand","comet"}
}
-- A signature replaces the opening order without removing the four later tools.
local signatures={
 ranger="fletch",ranger_kr1="fletch",owl="fletch",
 crossbows="duet",sniper="duet",musketeer_kr1="duet",
 sunray_master="lens",arcane_wizard_kr1="lens",
 forger="exchange",light_priestess="exchange",sorcerer_kr1="exchange",
 alchemist="bubbles",tesla_kr1="bubbles",culverine="salvo",bfg_kr1="salvo",
 miners="pickaxe",wildcat="pickaxe",barbarian_kr1="pickaxe",
 elven_barrack="oath",tree="oath",paladin_kr1="oath"
}
local upgrades={
    bore={"Буровой заряд",95,8,"Бьёт по земле. Чем выше броня цели, тем мощнее пробой."},
    breakout={"Прорыв",75,6,"В бою щитоносец бьёт до двух врагов у блокирующего бойца."},
    cover={"Парный дозор",95,7,"Залп из-за плеча раненого союзника, затем перевязка."},
    triage={"Последний рубеж",115,10,"Спасает одного бойца ниже половины ОЗ. Излишек лечения бьёт по врагу."},
    fletch={"Оперение",75,6,"Попадает в дальнего. Если в зоне есть летун, добивает его второй стрелой."},
    duet={"Перекрёсток",85,7,"Выстрел в ближнего и в самую здоровую другую цель. В одиночку пробивает броню."},
    lens={"Линза",85,7,"Выжигает самую защищённую магией цель, превращая её защиту в чистый урон."},
    exchange={"Обмен",80,7,"Выстрел от раненого союзника. Без раненых заряд делится между двумя врагами."},
    bubbles={"Реактив",90,8,"Три взрыва с убывающей силой. Каждый ищет новую соседнюю цель."},
    salvo={"Разнос",100,8,"Два взрыва у крайних целей. Если они рядом, вместо второго идёт пробой."},
    pickaxe={"Раскол",75,7,"Бьёт врага в блоке. Без блока достаёт ближайшего и лечит своего бойца."},
    oath={"Обет",75,7,"Лечит раненого. Если рядом есть враги, выпускает из него защитную волну."},
    skewer={"Стальной вертел",85,6,"Болт летит в дальнюю цель, пробивая до трёх врагов на пути."},
    falcon={"Соколиная охота",70,5,"Сбивает летуна. Второй болт уходит в наземную цель под ним."},
    pin={"В упор",95,6,"Бьёт сквозь броню занятого в бою врага и лечит союзника рядом."},
    bounty={"Кровавая зарубка",100,8,"Удар по цели ниже трети ОЗ. При гибели за 1 с взводит новый залп."},
    rear={"Тетива-близнец",110,7,"Стреляет в ближнего и дальнего. Если враг один, второй болт пробивает броню."},
    kiln={"Жар кузни",90,7,"Взрыв по плотной группе. За каждого задетого врага лечит бойца рядом."},
    wildfire={"Беглый огонь",115,8,"Пламя прыгает до четырёх раз. Каждый прыжок удлиняет следующий."},
    cinder={"Зола",75,5,"Обжигает врага. Через секунду пепел взрывается на том же месте."},
    brand={"Тавро",95,7,"Метка на сильнейшем. Через 2 с вспыхивает там, куда он дошёл."},
    comet={"Раскол солнца",120,10,"Три метеора бьют разные цели. Лишние летят в самую сильную."},
    dew={"Живая роса",70,6,"Лечит раненого. Остаток лечения переходит следующему бойцу."},
    cascade={"Каскад",90,8,"Лечение проходит цепью до четырёх бойцов, выходя за радиус башни."},
    thorns={"Терновая чаша",85,6,"От раненого бойца летят шипы в трёх врагов вокруг него."},
    sanctuary={"Последний рубеж",125,12,"Спасает бойца ниже трети ОЗ и ускоряет следующий импульс родника."},
    tide={"Прилив",105,9,"Волна лечит до пяти бойцов. За каждого раненого бьёт ещё одного врага."},
    hunt={"Следопыт",65,6,"Стрела в самого раненого. При ОЗ ниже трети пробивает броню."},
    sky={"Перехват",55,4,"Сбивает до двух воздушных целей магическим залпом."},
    fork={"Развилка",80,7,"Три стрелы бьют разных врагов. Нужны хотя бы две цели."},
    pick={"Бронебой",100,9,"Чистый урон по врагу с наибольшим запасом здоровья."},
    rescue={"Прикрытие",90,7,"Защищает раненого бойца выстрелом в ближайшего к нему врага."},
    arc={"Перемычка",90,7,"Молния бьёт первую цель и её соседа в радиусе 90."},
    drain={"Переливание",105,9,"Бьёт магией и лечит самого раненого союзника поблизости."},
    solo={"Поединок",75,6,"Если в радиусе ровно один противник, его пронзает луч."},
    spark={"Отражение",85,7,"Удар по двум сильнейшим врагам, включая летающих."},
    ward={"Оберег",110,10,"Лечит до трёх бойцов, у которых меньше половины ОЗ."},
    shell={"Картечь",100,8,"Взрыв вокруг ближайшей наземной цели. Задевает четверых."},
    crush={"Тиски",70,5,"Пробивает броню противника, связанного рукопашным боем."},
    scatter={"Осколки",90,7,"Осколки разлетаются от сильнейшего врага в трёх его соседей."},
    flare={"Огненный круг",115,9,"Поджигает группу из трёх и более наземных целей в одном месте."},
    aid={"Лазарет",65,6,"Лечит одного бойца с наименьшей долей здоровья."},
    charge={"Вылазка",110,8,"Бьёт до трёх врагов у ближайшего к противнику бойца."}
}
M.upgrades=upgrades
M.families=families
function M.options(t)
    local f=families[t.group]
    local first=signatures[t.family]
    if first then return {f[1],first,f[3],f[4],f[5],f[6]} end
    return f
end
function M.start(R)
    R.shop={sites={},list={},scan=0}
end
local function site(e)
    local h=e.tower.holder_id
    if h and h~=0 and h~=-1 then return "h"..tostring(h) end
    return "p"..floor(e.pos.x+.5).."/"..floor(e.pos.y+.5)
end
local function disabled(e)
    local t=e.tower
    return e.pending_removal or t.blocked or (t.block_count or 0)>0 or t.sell or t.destroy or t.upgrade_to or
        (e.unit and e.unit.is_stunned)
end
local function scan(R)
    local s=R.shop
    local list,keep,empty={},{},{}
    local function add(k,group,p,e,family)
        local old=s.sites[k]
        local t=old and old.group==group and old or {id=k,group=group,owned={},due={}}
        t.family=family
        t.p,t.e,t.sleep=p,e,e and disabled(e) or false
        if not keep[k] then list[#list+1]=t end
        keep[k]=t
    end
    for _,e in pairs(R.battle.entities) do
        if e.pos and e.tower and not e.pending_removal then
            local k=site(e)
            local group,family=R.pack.arsenal.classify(e)
            if group and not e.tower.sell and not e.tower.destroy then add(k,group,e.pos,e,family)
            elseif e.tower.type=="holder" or e.tower.sell or e.tower.destroy then empty[k]=true end
        end
    end
    if R.field then
        for _,k in ipairs({"b","v","n"}) do
            local t=R.field[k]
            if t.p then add(k,k,t.p) end
        end
    end
    for k,t in pairs(s.sites) do
        if not keep[k] and not empty[k] and t.e and not t.e.tower.sell and not t.e.tower.destroy then
            t.missing=t.missing or R.time
            if R.time-t.missing<2 then t.sleep=true keep[k]=t end
        end
    end
    table.sort(list,function(a,b)
        if a.p.x~=b.p.x then return a.p.x<b.p.x end
        if a.p.y~=b.p.y then return a.p.y<b.p.y end
        return a.id<b.id
    end)
    s.list,s.sites=list,keep
    local at
    for i,t in ipairs(list) do
        t.missing=nil t.order=i
        if t.id==s.id then at=i end
    end
    s.target=list[at or 1]
    s.id=s.target and s.target.id
    s.scan=R.time+.2
end
function M.buy(R,i)
    local st,s=R.battle,R.shop
    if st.paused or st.game_outcome or not s.open or not s.target then return false end
    local id=s.target.id
    scan(R)
    local t=s.target
    if not t or t.id~=id or t.sleep or t.owned[i] or i<1 or i>5 then return false end
    local def=upgrades[M.options(t)[i+1]]
    if st.player_gold<def[2] then return false end
    st.player_gold=st.player_gold-def[2]
    t.owned[i]=true t.due[i]=R.time+.35
    s.active=true R.arsenal.active=true
    return true
end
-- Field equipment uses its own actions, with delayed effects bound to the purchase.
local function fieldAction(R,t,key,src)
    local s,a=R.arsenal,R.pack.arsenal.tools
    local field=R.field[t.id]
    local p,r=t.p,field.r
    local g={e=src,key=({b="lance",v="forge",n="sanctum"})[t.id]}
    local from={x=p.x,y=p.y+29}
    local power=8+min(18,(R.battle.level_idx or 1))*.6
    local function strike(target,mult,kind,origin)
        a.ray(s,g,origin or from,target,power*mult,kind or DAMAGE_MAGICAL)
    end
    local function heal(e,n) return a.heal(s,g,e,n) end
    if t.id=="n" then
        local first=a.injured(s.allies,p,r)
        if not first then return false end
        if key=="dew" then
            local pool=floor(power*2.7)
            local extra=pool-heal(first,pool)
            if extra>0 then heal(a.injured(s.allies,p,r,first),extra) end
        elseif key=="cascade" then
            local prev=first
            local seen={}
            for i=1,4 do
                if not prev then break end
                heal(prev,power) seen[prev]=true
                local best,d=nil,113^2
                for _,ally in ipairs(s.allies) do
                    local delta=a.distance(prev.pos,ally.pos)
                    if delta<=d and not seen[ally] and ally.health.hp<ally.health.hp_max then best,d=ally,delta end
                end
                prev=best
            end
        elseif key=="thorns" then
            local foes=a.nearby(s.enemies,first.pos,89,false)
            if not foes[1] then return false end
            for i=1,min(3,#foes) do strike(foes[i],1.2,DAMAGE_PHYSICAL,first.pos) end
        elseif key=="sanctuary" then
            if first.health.hp*3>=first.health.hp_max then return false end
            heal(first,power*4)
            field.fire=min(field.fire or R.time,R.time+.15)
        elseif key=="tide" then
            local n=0
            for _,e in ipairs(s.allies) do
                if a.distance(p,e.pos)<=r*r and heal(e,power)>0 then
                    n=n+1 if n>=5 then break end
                end
            end
            local foes=a.nearby(s.enemies,p,r,false)
            for i=1,min(n,#foes) do strike(foes[i],1) end
        else return false end
        return true
    end
    local foes=a.nearby(s.enemies,p,r,key=="kiln" or key=="brand" or key=="cinder",key=="comet" and a.stronger or nil)
    local e=foes[1]
    if not e then return false end
    local far=foes[#foes]
    if key=="skewer" then
        strike(far,1.7,DAMAGE_PHYSICAL)
        local dx,dy=far.pos.x-p.x,far.pos.y-p.y
        local d=max(1,dx*dx+dy*dy)
        local count=0
        for i=1,#foes-1 do
            local x,y=foes[i].pos.x-p.x,foes[i].pos.y-p.y
            local f=(x*dx+y*dy)/d
            if f>=0 and f<=1 and (x*dy-y*dx)^2<=17^2*d then
                strike(foes[i],1.45,DAMAGE_PHYSICAL)
                count=count+1 if count==3 then break end
            end
        end
    elseif key=="falcon" then
        for _,v in ipairs(foes) do
            if a.flying(v) then
                strike(v,2.1,DAMAGE_TRUE)
                for _,u in ipairs(foes) do
                    if not a.flying(u) and a.distance(u.pos,v.pos)<84^2 then strike(u,1.7,DAMAGE_PHYSICAL,v.pos) break end
                end
                return true
            end
        end
        return false
    elseif key=="pin" then
        for _,v in ipairs(foes) do
            if a.blocked(v) then
                strike(v,2,DAMAGE_TRUE)
                heal(a.injured(s.allies,v.pos,74),power)
                return true
            end
        end
        return false
    elseif key=="bounty" then
        for _,v in ipairs(foes) do
            if v.health.hp*3<v.health.hp_max then
                strike(v,2.6,DAMAGE_PHYSICAL)
                t.bounty={e=v,untilTime=R.time+1}
                return true
            end
        end
        return false
    elseif key=="rear" then
        strike(e,1.65,DAMAGE_PHYSICAL)
        strike(far,1.65,e==far and DAMAGE_TRUE or DAMAGE_PHYSICAL)
    elseif key=="kiln" then
        local best,n=nil,1
        for _,v in ipairs(foes) do
            local hits=#a.nearby(foes,v.pos,57,true)
            if hits>n then best,n=v,hits end
            if n>=5 then break end
        end
        if not best then return false end
        local hits=a.ring(s,g,best.pos,57,5,power*1.35,DAMAGE_MAGICAL)
        heal(a.injured(s.allies,best.pos,112),hits*5)
    elseif key=="wildfire" then
        local prev,seen=from,{}
        for j=1,5 do
            strike(e,1,DAMAGE_MAGICAL,prev)
            seen[e]=true prev=e.pos
            e=a.nearby(s.enemies,prev,45+j*15,false,nil,seen)[1]
            if not e then break end
        end
    elseif key=="cinder" then
        strike(e,1.1)
        t.cinder={p={x=e.pos.x,y=e.pos.y},due=R.time+1,damage=power*1.55}
    elseif key=="brand" then
        for _,v in ipairs(foes) do if v.health.hp>e.health.hp then e=v end end
        strike(e,.7)
        t.brand={p={x=e.pos.x,y=e.pos.y},e=e,due=R.time+2,damage=power*2}
    elseif key=="comet" then
        for j=1,3 do strike(foes[j] or e,1.75,DAMAGE_MAGICAL,{x=(foes[j] or e).pos.x+24*j,y=(foes[j] or e).pos.y+148}) end
    else return false end
    return true
end
local function resolve(R,t,src)
    if t.bounty then
        local q=t.bounty
        if R.time>q.untilTime then t.bounty=nil
        elseif q.e.health.dead or q.e.health.hp<=0 then
            local b=R.field.b
            b.fire=R.time b.cycle=2
            t.bounty=nil
        end
    end
    for _,key in ipairs({"brand","cinder"}) do
        local d=t[key]
        if d and R.time>=d.due then
            local target=d.e and R.arsenal.live[d.e] and d.e.pos or d.p
            R.pack.arsenal.tools.ring(R.arsenal,{e=src,key="forge"},target,68,5,d.damage,DAMAGE_MAGICAL)
            t[key]=nil
        end
    end
end
local function fire(R,t,key,src)
    if not t.e then return fieldAction(R,t,key,src) end
    local a=R.pack.arsenal.tools
    local s=R.arsenal
    local pos=t.p
    local radius=min(320,tonumber(t.e.attacks and t.e.attacks.range) or 170)
    local ground=t.group=="siege" or t.group=="guard" or key=="shell" or key=="flare" or key=="crush" or key=="scatter" or key=="charge"
    local g={e=src,key=ground and "forge" or "coil"}
    local from={x=pos.x,y=pos.y+36}
    local force=7+min(18,(R.battle.level_idx or 1))*.6
    local function shot(e,f,d,p) a.ray(s,g,p or from,e,force*f,d or DAMAGE_MAGICAL) end
    if key=="oath" then
        local u=a.injured(s.allies,pos,radius)
        if not u then return false end
        a.heal(s,g,u,force*1.35)
        a.ring(s,g,u.pos,63,3,force*.85,DAMAGE_MAGICAL)
        return true
    elseif key=="triage" then
        local u=a.injured(s.allies,pos,radius)
        if not u or u.health.hp*2>=u.health.hp_max then return false end
        local excess=floor(force*3+.5)-a.heal(s,g,u,force*3)
        if excess>0 then a.ring(s,g,u.pos,65,1,excess,DAMAGE_TRUE) end
        return true
    elseif key=="aid" then
        return a.heal(s,g,a.injured(s.allies,pos,radius),force*1.6)>0
    elseif key=="ward" then
        local n=0
        for _,e in ipairs(s.allies) do
            if e.health.hp*2<e.health.hp_max and a.distance(pos,e.pos)<=radius^2 then
                a.heal(s,g,e,force*2) n=n+1
                if n==3 then break end
            end
        end
        return n>0
    end
    local ls=a.nearby(s.enemies,pos,radius,ground,(key=="pick" or key=="spark" or key=="scatter") and a.stronger or key=="hunt" and a.weakest)
    local e=ls[1]
    if not e then return false end
    if key=="bore" or key=="lens" then
        local stat=key=="bore" and "armor" or "magic_armor"
        for _,v in ipairs(ls) do if (v.health[stat] or 0)>(e.health[stat] or 0) then e=v end end
        shot(e,1.4+min(.9,max(0,e.health[stat] or 0))*2,DAMAGE_TRUE)
    elseif key=="pickaxe" or key=="breakout" then
        for _,v in ipairs(ls) do if a.blocked(v) then e=v break end end
        if key=="breakout" then
            if not a.blocked(e) then return false end
            a.ring(s,g,e.pos,55,2,force*1.45,DAMAGE_PHYSICAL)
        elseif a.blocked(e) then shot(e,2.1,DAMAGE_TRUE)
        else shot(e,1.1,DAMAGE_PHYSICAL) a.heal(s,g,a.injured(s.allies,pos,radius),force) end
    elseif key=="cover" or key=="exchange" then
        local u=a.injured(s.allies,pos,radius)
        if u then
            shot(e,1.55,key=="cover" and DAMAGE_PHYSICAL or DAMAGE_MAGICAL,u.pos)
            a.heal(s,g,u,force)
        elseif key=="cover" then return false
        else
            shot(e,1.2)
            if ls[2] then shot(ls[2],1.2) end
        end
    elseif key=="salvo" or key=="fletch" then
        local far=e
        for _,v in ipairs(ls) do if a.distance(v.pos,pos)>a.distance(far.pos,pos) then far=v end end
        if key=="salvo" then
            a.ring(s,g,e.pos,43,2,force,DAMAGE_EXPLOSION)
            if a.distance(e.pos,far.pos)>86^2 then a.ring(s,g,far.pos,43,2,force,DAMAGE_EXPLOSION)
            else shot(far,1.3,DAMAGE_TRUE) end
        else
            shot(far,1.7,DAMAGE_PHYSICAL)
            for _,v in ipairs(ls) do if a.flying(v) then shot(v,1.2,DAMAGE_PHYSICAL) break end end
        end
    elseif key=="duet" then
        if not ls[2] then shot(e,2,DAMAGE_TRUE)
        else
            local big=ls[2]
            for i=3,#ls do if a.stronger(ls[i],big) then big=ls[i] end end
            shot(e,1.4,DAMAGE_PHYSICAL) shot(big,1.4,DAMAGE_PHYSICAL)
        end
    elseif key=="bubbles" then
        local skip={}
        for i=1,3 do
            shot(e,2-i*.35,DAMAGE_EXPLOSION)
            skip[e]=true
            e=a.nearby(s.enemies,e.pos,66,true,nil,skip)[1]
            if not e then break end
        end
    elseif key=="hunt" then shot(e,1.8,e.health.hp*3<e.health.hp_max and DAMAGE_TRUE or DAMAGE_PHYSICAL)
    elseif key=="pick" then shot(e,2.4,DAMAGE_TRUE)
    elseif key=="solo" then
        if ls[2] then return false end
        shot(e,3.2)
    elseif key=="fork" or key=="spark" then
        if not ls[2] then return false end
        for j=1,min(#ls,key=="fork" and 3 or 2) do shot(ls[j],1.3,key=="fork" and DAMAGE_PHYSICAL or DAMAGE_MAGICAL) end
    elseif key=="sky" then
        local n=0
        for _,v in ipairs(ls) do
            if a.flying(v) then shot(v,1.6) n=n+1 if n>=2 then break end end
        end
        return n>0
    elseif key=="crush" then
        for _,v in ipairs(ls) do if a.blocked(v) then shot(v,1.9,DAMAGE_TRUE) return true end end
        return false
    elseif key=="drain" then
        local ally=a.injured(s.allies,pos,radius)
        if not ally then return false end
        shot(e,1.7) a.heal(s,g,ally,force*1.7)
    elseif key=="arc" or key=="scatter" then
        local others=a.nearby(s.enemies,e.pos,90,ground,nil,{[e]=true})
        if not others[1] then return false end
        if key=="arc" then shot(e,1.5) end
        for j=1,min(key=="arc" and 1 or 3,#others) do shot(others[j],1.3,DAMAGE_MAGICAL,e.pos) end
    elseif key=="rescue" or key=="charge" then
        local best,chosen,d=72^2
        for _,v in ipairs(s.allies) do
            if key=="charge" or v.health.hp<v.health.hp_max then
                for _,foe in ipairs(ls) do
                    local n=a.distance(v.pos,foe.pos)
                    if n<best then best,chosen,d=n,v,foe end
                end
            end
        end
        if not chosen then return false end
        if key=="rescue" then shot(d,2.3,DAMAGE_PHYSICAL)
        else a.ring(s,g,chosen.pos,72,3,force*1.7,DAMAGE_PHYSICAL) end
    elseif key=="shell" then a.ring(s,g,e.pos,61,4,force*1.4,DAMAGE_EXPLOSION)
    elseif key=="flare" then
        for _,v in ipairs(ls) do
            if #a.nearby(s.enemies,v.pos,63,true)>=3 then
                a.ring(s,g,v.pos,63,5,force*1.6,DAMAGE_MAGICAL) return true
            end
        end
        return false
    else return false end
    return true
end
function M.tick(R,game,dt)
    local s=R.shop
    if not (s.open or s.active) or R.time<s.scan or R.battle.game_outcome then return end
    scan(R)
    if not s.active or not R.arsenal.enemies then return end
    for _,t in ipairs(s.list) do
        if not t.sleep and next(t.owned) then
            local src=t.e or R.pack.fieldworks.operator(R)
            if src then
                if not t.e then resolve(R,t,src) end
                for i=1,5 do
                    if t.owned[i] and t.due[i]<=R.time then
                        local key=M.options(t)[i+1]
                        local fired=fire(R,t,key,src)
                        t.due[i]=R.time+(fired and upgrades[key][3] or .45)
                    end
                end
            end
        end
    end
end

function M.inspect(R,k)
    local s=R.shop
    s.id=k s.flashFor=nil scan(R)
    if s.id~=k then return false end
    s.open=true
    if R.pet then R.pet.selected=false end
    return true
end
local function change(s,delta)
    if #s.list==0 then return end
    s.target=s.list[1+(s.target.order-1+delta)%#s.list]
    s.id=s.target.id
end
local function selectNear(R,gui,x,y)
    local s=R.shop
    local z=R.pack.ui.skin.metrics()
    local best=58^2
    for _,v in ipairs(s.list) do
        local u,w=gui:g2s(v.p)
        local d=((u-x)/z)^2+((w-y)/z-14)^2
        if d<best then best=d s.id=v.id s.target=v end
    end
end
function M.key(R,game,k,rep)
    local s=R.shop
    if not s.open and k~="g" then return end
    if rep then return true end
    if k=="g" or k=="escape" then
        s.open=not s.open
        if s.open then
            R.ui.open=false
            if R.pet then R.pet.selected=false end
            if R.field then R.field.mode=nil end
            local gui=game.game_gui
            local e=gui.selected_entity
            local selected=e and e.tower and e.pos and site(e)
            if gui.mode~="IDLE" then gui.c_deselect() end
            if selected then s.id=selected end
            scan(R)
            if not selected then selectNear(R,gui,love.mouse.getPosition()) end
        end
    elseif k=="left" then change(s,-1)
    elseif k=="right" or k=="tab" then change(s,1)
    elseif k:match("^[1-5]$") then M.buy(R,tonumber(k))
    elseif k=="c" or k=="n" or k=="v" or k=="b" or k=="t" then s.open=false return end
    return true
end
local function layout(w,h) return w-400,(h-535)*.5 end
function M.press(R,game,x,y,b)
    local s=R.shop
    if not s.open then return end
    local skin=R.pack.ui.skin
    local z,w,h=skin.metrics()
    local l,t=layout(w,h)
    local u,v=x/z-l,y/z-t
    if b~=1 or skin.inside(326,8,41,40,u,v) then s.open=false
    elseif s.target and (s.target.group=="b" or s.target.group=="v") and skin.inside(0,535,378,53,u,v) then
        local k=s.target.group
        local device=R.field[k]
        local use=device.master
        local act=use and R.pack.fieldworks.special or R.pack.fieldworks.upgrade
        local ok,msg=act(R,k,use and k=="b" and u>=204)
        s.flash,s.untilTime,s.flashFor=msg,R.time+1.6,k
        if ok and use then s.open=false R.ui.notice=msg R.ui.noticeEnd=R.time+1.6 end
    elseif skin.inside(0,0,378,535,u,v) then
        if skin.inside(12,54,49,42,u,v) then change(s,-1)
        elseif skin.inside(317,54,49,42,u,v) then change(s,1)
        else
            for i=1,5 do
                if skin.inside(12,105+(i-1)*76,354,72,u,v) then M.buy(R,i) end
            end
        end
    else selectNear(R,game.game_gui,x,y) end
    return true
end
function M.draw(R,game,z,w,h,mx,my)
    local s=R.shop
    local sk=R.pack.ui.skin
    local panel,text,wrap=sk.panel,sk.text,sk.wrap
    local f,b=R.ui.font,R.ui.body
    local gold,cream,green={255,211,113},{255,245,219},{148,249,153}
    local slate,wood={63,59,75},{62,43,32}
    local l,t=layout(w,h)
    local v=s.target
    if v then
        local x,y=game.game_gui:g2s(v.p)
        local g=love.graphics
        g.setColor(green) g.setLineWidth(3)
        g.ellipse("line",x/z,y/z,41,22,44)
        g.polygon("fill",x/z-8,y/z-73,x/z+8,y/z-73,x/z,y/z-62)
    end
    panel(l,t,378,535,wood,{164,162,183})
    panel(l+6,t+5,366,46,slate)
    text(f,"Мастерская",l+22,t+13,24,cream,174,true)
    text(b,game.store.player_gold.." мон.",l+261,t+16,18,gold,112)
    text(f,"X",l+346,t+14,21,cream,32)
    if not v then
        wrap(b,"Сначала построй башню или поставь полевую установку.",l+189,t+196,297,21,cream,4)
        text(f,"G    Закрыть",l+189,t+303,22,gold,270)
        return
    end
    local fam=M.options(v)
    text(f,"<",l+36,t+61,24,gold,30)
    text(f, fam[1].."    "..v.order.."/"..#s.list,l+189,t+61,22,gold,256)
    text(f,">",l+342,t+61,24,gold,30)
    for i=1,5 do
        local d=upgrades[fam[i+1]]
        local y=t+105+(i-1)*76
        local hot=sk.inside(l+12,y,354,72,mx,my)
        local own=v.owned[i]
        panel(l+12,y,354,72,own and {41,66,47} or {39,30,26},hot and cream or own and green or nil)
        text(f,i.."   "..d[1],l+25,y+6,20,cream,192,true)
        local left=math.ceil((v.due[i] or 0)-R.time)
        text(b,own and (left>1 and left.." с" or "Куплено") or d[2].." мон.",l+305,y+9,16,
            own and green or game.store.player_gold>=d[2] and gold or {247,148,123},97)
        wrap(b,d[4].."   "..d[3].." с",l+189,y+30,326,16,cream,2)
    end
    if v.group=="b" or v.group=="v" then
        local device=R.field[v.group]
        local seconds=R.pack.fieldworks.seconds((device.cool or 0)-R.time)
        local split=device.master and v.group=="b"
        local bw=split and 202 or 378
        local label=device.master and (v.group=="b" and "Общий залп" or "Огни застав") or
            ("Открыть умение    "..R.pack.fieldworks.cost(v.group).." мон.")
        if seconds>0 then label=label.."    "..seconds.." с" end
        if s.flashFor==v.group and R.time<s.untilTime then label=s.flash end
        panel(l,t+536,bw,48,slate,gold)
        text(f,label,l+bw/2,t+547,19,gold,bw-20)
        if split then
            panel(l+204,t+536,174,48,slate,gold)
            text(f,"В одну цель",l+291,t+547,19,gold,150)
        end
    end
    text(b,v.sleep and "Башня временно недоступна" or "ЛКМ по башне или стрелки    ·    1–5 купить",l+189,t+487,16,gold,345)
    text(b,"G   Закрыть    ·    Бой продолжается",l+189,t+507,15,cream,340)
end
return M

end)()

R.pack.roster=(function()
-- Field cards share the tower room's grid, leaving the five native choices intact.
local M={}
local g=love.graphics
local keys={"b","v","n"}
local info={
    b={"Дозорная башня","Два болта за залп. Каждый третий залп пробивает броню и поражает до пяти целей.",{37,94,123}},
    v={"Огненный маяк","Ищет скопления врагов. Удар по одиночной цели наносит двойной урон.",{136,60,28}},
    n={"Родник","Каждые 3 с лечит самого раненого. Каждый третий импульс лечит до четырёх бойцов.",{31,100,81}}
}
local gold,ivory,mint={255,201,83},{255,245,213},{149,252,159}
local wood,dark,steel={60,42,29},{42,31,21},{145,142,163}
local function filename(slot) return "FieldDeck-"..slot..".txt" end
local function encode(deck)
    return (deck.b and "1" or "0")..(deck.v and "1" or "0")..(deck.n and "1" or "0")
end
function M.load(R)
    local idx=R.pack.career.slot()
    local name=idx and filename(idx)
    local s=name and love.filesystem.isFile(name) and love.filesystem.read(name)
    if not s or not s:match("^[01][01][01]$") then s="111" end
    return {b=s:sub(1,1)=="1",v=s:sub(2,2)=="1",n=s:sub(3)=="1"}
end
local function toggle(R,v)
    local idx=R.pack.career.slot()
    local k=v.k
    if not idx or v.slot~=idx or not k then return end
    local name=filename(idx)
    v.deck[k]=not v.deck[k]
    local data=encode(v.deck)
    v.error=not love.filesystem.write(name,data) or love.filesystem.read(name)~=data
    if v.error then v.deck=M.load(R) end
end
local function icon(R,k,x,y,size,clock)
    g.push("all") g.translate(x,y) g.scale(size)
    R.pack.fieldworks.post({key=k,angle=-.41,cycle=2},clock)
    g.pop()
end
M.icon=icon
local function draw(R,v)
    local sk=R.pack.ui.skin
    local panel,text,wrap=sk.panel,sk.text,sk.wrap
    local w,h=g.getDimensions()
    local z=math.min(w/1024,h/768)
    local mx,my=love.mouse.getPosition()
    mx,my=(mx-w/2)/z,(my-h/2)/z
    g.translate(w/2,h/2) g.scale(z,z)
    v.boxes={}
    local function box(id,x,y,a,b)
        v.boxes[#v.boxes+1]={w/2+x*z,h/2+y*z,a*z,b*z,id}
        return sk.inside(x,y,a,b,mx,my)
    end
    local tick=love.timer.getTime()
    local f,b=v.font,v.body
    for i,k in ipairs(keys) do
        local x=-95+(i-1)*61.5
        local hover=box(k,x,-135,52,52)
        panel(x,-135,52,52,info[k][3],v.k==k and gold or hover and ivory or steel)
        icon(R,k,x+26,-90,.88,tick)
        if v.deck[k] then
            g.setColor(25,41,23,255) g.circle("fill",x+46,-89,9)
            g.setColor(mint) g.setLineWidth(3) g.line(x+41,-89,x+45,-85,x+51,-94)
        end
    end
    text(b,"Полевые башни",121,-127,18,gold,159,true)
    text(b,"Выбор на весь поход",121,-107,14,ivory,172,true)
    if not v.k then return end
    local k=v.k
    local a=info[k]
    local fam=R.pack.workshop.families[k]
    box("shield",-349,-70,698,345)
    panel(-349,-70,698,345,wood,steel)
    panel(-340,-61,242,325,dark)
    text(f,a[1],-219,-49,24,gold,220)
    icon(R,k,-219,86,2.4,tick)
    wrap(b,a[2],-219,109,214,16,ivory,4)
    text(b,(k=="n" and "160 монет" or "Бесплатно").."    ·    "..k:upper(),-219,184,17,gold,207)
    local hover=box("equip",-329,209,220,43)
    panel(-329,209,220,43,v.deck[k] and {72,69,85} or {54,104,61},hover and ivory or gold)
    text(f,v.deck[k] and "Убрать из набора" or "Взять в бой",-219,218,21,ivory,202)
    text(f,"Улучшения в бою",-80,-53,25,gold,318,true)
    local back=box("back",301,-60,35,34)
    panel(301,-60,35,34,{73,67,84},back and gold or steel)
    text(b,"×",318,-56,23,ivory,29)
    for i=1,5 do
        local y=-16+(i-1)*50
        local d=R.pack.workshop.upgrades[fam[i+1]]
        text(f,d[1],-79,y,18,gold,248,true)
        text(b,d[2].." мон.   ·   "..d[3].." с",199,y,15,ivory,130,true)
        local _,lines=b:getWrap(d[4],403*b:getHeight()/14)
        for j,line in ipairs(lines) do text(b,line,-79,y+19+(j-1)*14,14,ivory,404,true) end
    end
    text(b,v.error and "Не удалось сохранить выбор" or "Дополнительные места   ·   По одной башне каждого вида",122,238,15,v.error and {255,135,125} or mint,401)
end
function M.install(R)
    local director=require("director")
    local room,v,locked,power
    local function visible()
        local screen=director.active_item
        if R.failed.towerRoom or not screen or screen~=package.loaded.screen_map or not screen.window then room=nil v=nil return end
        if not room or room.parent~=screen.window then room=screen.window:ci("tower_room_view") end
        if not power or power.parent~=screen.window then power=screen.window:ci("power_room_view") end
        local magic=power and not power.hidden
        if not magic and (not room or room.hidden) then v=nil return end
        if not v or v.magic~=magic or v.slot~=R.pack.career.slot() then
            v={slot=R.pack.career.slot(),magic=magic,deck=magic and R.pack.spells.load(R) or M.load(R),boxes={},font=require("klove.font_db"):f("hud",40),
                body=g.newFont("_assets/kr6-desktop/fonts/DroidSansBold.ttf",30)}
        end
        if magic then
            if not v.schools then v.schools=R.pack.legacy.load(R) end
            v.focus=R.pack.legacy.index[power.unit_shown] or v.focus or 1
        end
        return v
    end
    local present,down,up,key,keyUp=g.present,love.mousepressed,love.mousereleased,love.keypressed,love.keyreleased
    local captured={}
    function g.present(...)
        local function render()
            local current=visible()
            if current then
                g.push("all") locked=true g.origin() g.setScissor() g.setShader()
                if current.magic then R.pack.grimoire.room(R,current) else draw(R,current) end
            end
        end
        if director.active_item==package.loaded.screen_map and director.active_item then
            local ok,err=pcall(render)
            if locked then g.pop() locked=false end
            if not ok then R.failed.towerRoom=err R.log("towerRoom ERROR "..err) end
        elseif v then v=nil room=nil end
        return present(...)
    end
    function love.mousepressed(x,y,b,...)
        local state=visible()
        if state then
            for i=#state.boxes,1,-1 do
                local box=state.boxes[i]
                if R.pack.ui.skin.inside(box[1],box[2],box[3],box[4],x,y) then
                    local act=box[5]
                    if b==2 or act=="back" then state.k=nil
                    elseif b==1 and state.magic then R.pack.grimoire.action(R,state,act)
                    elseif b==1 and act=="equip" then toggle(R,state)
                    elseif b==1 and info[act] then state.k=act end
                    captured[b]=true return
                end
            end
            state.k=nil state.boxes={}
        end
        if down then return down(x,y,b,...) end
    end
    function love.mousereleased(x,y,b,...)
        if captured[b] then captured[b]=nil return end
        if up then return up(x,y,b,...) end
    end
    function love.keypressed(k,sc,rep,...)
        if visible() then
            local a=sc or k
            if v.magic then
                if v.k and (k=="escape" or k=="left" or k=="right" or k=="return") then
                    if not rep then
                        if k=="escape" then v.k=nil
                        elseif k=="return" then R.pack.grimoire.action(R,v,"equip")
                        elseif v.k>4 then R.pack.grimoire.action(R,v,5+(v.k-5+(k=="left" and -1 or 1))%12)
                        else R.pack.grimoire.action(R,v,1+(v.k-1+(k=="left" and -1 or 1))%4) end
                    end
                    captured[k]=true return
                end
            elseif info[a] or v.k and (k=="escape" or k=="return" or k=="left" or k=="right") then
                if not rep then
                    if info[a] then v.k=a
                    elseif k=="escape" then v.k=nil
                    elseif k=="return" then toggle(R,v)
                    else v.k=keys[1+(({b=0,v=1,n=2})[v.k]+(k=="left" and -1 or 1))%3] end
                end
                captured[k]=true return
            end
        end
        if key then return key(k,sc,rep,...) end
    end
    function love.keyreleased(k,...)
        if captured[k] then captured[k]=nil return end
        if keyUp then return keyUp(k,...) end
    end
end

local function holder(R,game)
    local gui=game.game_gui
    local e=gui.selected_entity
    if R.field and gui.mode=="TOWER_MENU" and not game.store.paused and not gui.gui_hud_hidden and
       e and e.pos and e.tower and e.tower.type=="holder" and not e.expeditionOwner and not e.tower.upgrade_to and
       not e.tower.blocked and (e.tower.block_count or 0)==0 then return e end
end
local function rows(R,game,pad)
    local z,w,h=R.pack.ui.skin.metrics()
    local x,y=game.game_gui:g2s(pad.pos)
    x,y=x/z,y/z
    local list={}
    for _,k in ipairs(keys) do if R.field.enabled[k] then list[#list+1]=R.field[k] end end
    local a=x>w/2 and x-426 or x+177
    local top=math.max(58,math.min(h-91-62*#list,y-31*#list-42))
    return list,a,top,z
end
function M.build(R,game)
    local pad=holder(R,game)
    if not pad then return end
    local list,x,y,z=rows(R,game,pad)
    if #list==0 then return true end
    local sk=R.pack.ui.skin
    local mx,my=love.mouse.getPosition()
    g.scale(z,z)
    sk.panel(x,y,250,42+#list*62,wood,steel)
    sk.text(R.ui.font,"Полевые башни",x+125,y+7,20,gold,224)
    for i,t in ipairs(list) do
        local top=y+32+(i-1)*62
        local hot=sk.inside(x+7,top,236,58,mx/z,my/z)
        local wait=R.pack.fieldworks.seconds(t.ready-R.time)
        local cost=(not t.paid and t.price or 0)
        local label=wait>0 and ("Перенос через "..wait.." с") or t.p and "Перенести" or cost==0 and "Построить бесплатно" or ("Построить   "..cost.." мон.")
        sk.panel(x+7,top,236,58,dark,hot and gold or steel)
        icon(R,t.key,x+39,top+47,.94,R.time)
        sk.text(R.ui.font,t.name,x+66,top+6,18,ivory,162,true)
        sk.text(R.ui.body,label,x+66,top+31,15,wait>0 and steel or cost>game.store.player_gold and {255,135,118} or mint,162,true)
    end
    return true
end
function M.press(R,game,x,y,b)
    local pad=holder(R,game)
    if not pad or b~=1 then return end
    local list,l,top,z=rows(R,game,pad)
    if #list==0 or not R.pack.ui.skin.inside(l,top,250,42+#list*62,x/z,y/z) then return end
    for i,t in ipairs(list) do
        if R.pack.ui.skin.inside(l+7,top+32+(i-1)*62,236,58,x/z,y/z) then
            if R.pack.fieldworks.place(R,t.key,pad.pos,pad) then
                game.game_gui.c_deselect()
                R.ui.notice="ЛКМ по башне   ·   Улучшения" R.ui.noticeEnd=R.time+3
            end
            break
        end
    end
    return true
end
function M.inspect(R,game,x,y,b)
    if not R.field or game.game_gui.mode~="IDLE" or b~=1 or R.ui.open or R.field.mode then return end
    local z=game.game_scale*game.camera.zoom
    for _,k in ipairs(keys) do
        local t=R.field[k]
        if t.p then
            local u,v=game.game_gui:g2s(t.p)
            if math.abs(x-u)<24*z and y>=v-42*z and y<=v+7*z then
                return R.pack.workshop.inspect(R,k)
            end
        end
    end
end
return M

end)()

R.pack.spells=(function()
-- One auxiliary spell. Progress belongs to the current identity and slot.
local M={}
local min,max,floor=math.min,math.max,math.floor
local E=require("entity_db")
local vec=require("klua.vector").v
local g=love.graphics
M.book={
    {name="Грозовой узел",style="gale",r=103,cd=24,
     body="Молния бьёт до четырёх врагов цепью. Каждый разряд наносит 36 магического урона.",
     {{"Громоотвод","Ещё три разряда по 18 в круге с интервалом 1 с."},
      {"Батарея","Каждый повторный удар лечит раненого рядом на 18 ОЗ."}},
     {{"Зазубрина","Через секунду первая цель получает 60 чистого урона."},
      {"Наследник","Если жертва пала, заряд бьёт двух соседей по 60."}}},
    {name="Песочные часы",style="jay",r=111,cd=31,
     body="До шести врагов теряют 24 ОЗ. Через 3 с метка возвращает им ещё половину потерь, до 90 урона.",
     {{"Обратный ход","Через 3 с союзники возвращают потерянные с момента каста ОЗ."},
      {"Второй шанс","Ещё через 3 с повторяет лечение от той же отметки."}},
     {{"Осыпь","На месте каждой павшей цели осколки бьют до трёх врагов по 25."},
      {"Последний миг","Уцелевшие получают вторую метку на 3 с и ещё один удар на 24."}}},
    {name="Цветущий круг",style="fern",r=104,cd=29,
     body="Четыре импульса за 6 с. Каждый лечит до пяти союзников на 22 ОЗ и бьёт до трёх врагов на 12.",
     {{"Вьюнок","Круг следует за ближайшим к центру союзником."},
      {"Эстафета","Каждый импульс переносит круг к самому раненому бойцу в радиусе 175."}},
     {{"Терновник","За каждого вылеченного бойца в одного врага летит шип на 15."},
      {"Пышный цвет","Если лечить некого, круг выпускает три шипа."}}},
    {name="Клятва стражи",style="rock",r=97,cd=37,
     body="У наземной цели на 18 с появляются два стража. У каждого 150 ОЗ. Удар наносит 6–10 урона.",
     {{"Братство","Вдвоём стражи каждые 2 с лечат друг друга на 16 ОЗ."},
      {"Последний щит","При гибели напарника второй выздоравливает, откат сокращается на 8 с."}},
     {{"Копьемёт","Каждый страж раз в 2 с бросает копьё на 16 физического урона."},
      {"Навылет","Копьё пробивает цель и ранит ещё до двух врагов за ней."}}}
}
local function filename(slot,seq,native) return (native and "Schools-" or "Spellbook-")..slot.."-"..(seq%2)..".txt" end
local function read(raw,slot,native)
    if not raw or #raw>128 then return end
    local n,k,body=raw:match("^S1 (%d+) ([0-4]) (%d+)$")
    if not n or #n>10 or #body~=(native and 36 or 12) then return end
    local data={native=native,slot=slot,seq=tonumber(n),pick=tonumber(k)}
    for x,b,t in body:gmatch("(%d)(%d)(%d)") do
        x,b,t=tonumber(x),tonumber(b),tonumber(t)
        if x>5 or b>2 or t>2 or (b==0)~=(t==0) or (t==1 and x<2) or (t==2 and x<5) then return end
        data[#data+1]={xp=x,path=b,tier=t}
    end
    return data
end
function M.load(R,native)
    local idx=R.pack.career.slot()
    local data=read("S1 0 0 "..string.rep("000",native and 12 or 4),idx,native)
    if idx then
        for seq=0,1 do
            local file=filename(idx,seq,native)
            local p=love.filesystem.isFile(file) and read(love.filesystem.read(file),idx,native)
            if p and p.seq>data.seq then data=p end
        end
    end
    return data
end
function M.save(p)
    if not p.slot then return false end
    local n=p.seq+1
    local bytes="S1 "..n.." "..p.pick.." "
    for _,a in ipairs(p) do bytes=bytes..a.xp..a.path..a.tier end
    local file=filename(p.slot,n,p.native)
    if not read(bytes,p.slot,p.native) or not love.filesystem.write(file,bytes) or love.filesystem.read(file)~=bytes then return false end
    p.seq=n
    return true
end
function M.start(R)
    local p=M.load(R)
    R.magic={data=p,id=p.pick,card=M.book[p.pick],ready=0,aim=false,casts=0}
end
local function point(p) return vec(p.x,p.y) end
local function d2(p,q) return (p.x-q.x)^2+((p.y-q.y)/.78)^2 end
local function living(R,e)
    return e and e.pos and e.health and not e.health.dead and e.health.hp>0 and
        not e.pending_removal and R.battle.entities[e.id]==e
end
local function target(R,e)
    local a=R.pack.arsenal.tools
    return e and e.enemy and living(R,e) and a.valid(e) and a.allowed(e,false)
end
local function nearby(R,p,r,team,weak)
    local list={}
    for _,e in pairs(R.battle.entities) do
        if e.pos and e.health and d2(p,e.pos)<=r*r and
            ((team and living(R,e) and R.heroes.is_ally(e)) or (not team and target(R,e))) then
            list[#list+1]=e
        end
    end
    table.sort(list,function(a,b)
        if weak then
            local x,y=a.health.hp/a.health.hp_max,b.health.hp/b.health.hp_max
            if x~=y then return x<y end
        end
        local x,y=d2(p,a.pos),d2(p,b.pos)
        return x<y or x==y and a.id<b.id
    end)
    return list
end
local function fx(R,c,p,to,r)
    R.effects[#R.effects+1]={key=c.card.style,a=point(p),b=to and point(to),r=r,ts=R.time,ttl=.45}
end
local function hit(R,c,e,n,p,kind)
    if not target(R,e) or n<1 then return end
    local source=R.pack.fieldworks.operator(R)
    if not source then return end
    local d=E:create_entity("damage")
    d.target_id=e.id d.source_id=source.id d.damage_type=kind or DAMAGE_MAGICAL d.value=floor(n)
    table.insert(R.battle.damage_queue,d)
    fx(R,c,p,e.pos)
    c.hits=c.hits+1
end
local function heal(R,c,e,n)
    if not living(R,e) or n<=0 or not R.heroes.is_ally(e) then return false end
    local h=e.health
    local gain=min(n,h.hp_max-h.hp)
    if gain<=0 then return false end
    h.hp=h.hp+gain c.healed=c.healed+gain
    fx(R,c,e.pos,nil,18)
    return true
end
M.tools={nearby=nearby,hit=hit,fx=fx,heal=heal,point=point,target=target,d2=d2,living=living}
local function summon(R,c,anchor)
    c.guards={}
    for i=1,2 do
        local e=E:create_entity("soldier_reinforcement_base")
        e.pos=point(anchor.pos)
        e.nav_rally.pos=point(e.pos) e.nav_rally.center=point(e.pos)
        e.reinforcement.duration=18 e.reinforcement.ts=R.time e.reinforcement.fade=true
        -- The generic reinforcement prefab lacks the desktop squad panel binding.
        e.info.portrait="gui_bottom_info_image_soldiers_0002"
        e.info.i18n_key="SOLDIER_REINFORCEMENTS_M_2"
        e.render.sprites[1].prefix="reinforcements_lvl1_2"
        c.squad=c.squad or e.id
        e.reinforcement.squad_id=c.squad
        e.ui.can_select=true e.ui.can_click=true
        e.motion.max_speed=88 e.health.hp_max=150 e.health.hp=150 e.health.armor=.16
        e.melee.attacks[1].damage_min=6 e.melee.attacks[1].damage_max=10
        e.level=1
        e.expedition_role="oath"
        for _,spr in ipairs(e.render.sprites) do spr.hidden=true end
        if e.health_bar then e.health_bar.hidden=true end
        c.guards[i]=e
        R.game.simulation:queue_insert_entity(e)
    end
    c.next=R.time+(c.path==2 and .35 or 2) c.untilTime=R.time+18
end
local function garden(R,c)
    if c.path==1 then
        if living(R,c.anchor) then c.p=point(c.anchor.pos) end
        if c.tier==2 then
            local other=nearby(R,c.p,175,true,true)[1]
            if other and other.health.hp<other.health.hp_max then c.anchor=other c.p=point(other.pos) end
        end
    end
    local allies=nearby(R,c.p,c.card.r,true,true)
    local enemies=nearby(R,c.p,c.card.r,false)
    local n=0
    for i=1,min(#allies,5) do if heal(R,c,allies[i],22) then n=n+1 end end
    for i=1,min(#enemies,3) do hit(R,c,enemies[i],12,c.p) end
    if c.path==2 and enemies[1] then
        if n==0 and c.tier==2 then n=3 end
        for j=1,n do hit(R,c,enemies[1+(j-1)%#enemies],15,c.p,DAMAGE_PHYSICAL) end
    end
    fx(R,c,c.p,nil,c.card.r)
    c.count=c.count+1 c.next=R.time+2
end
local function mark(R,c,e)
    c.marked[#c.marked+1]={e=e,hp=e.health.hp,p=point(e.pos)}
    hit(R,c,e,24,c.p,DAMAGE_TRUE)
end
local function rewind(R,c)
    local old=c.marked c.marked={}
    for _,m in ipairs(old) do
        if target(R,m.e) then
            hit(R,c,m.e,min(90,(m.hp-m.e.health.hp)*.5),m.p,DAMAGE_TRUE)
            if c.path==2 and c.tier==2 and c.count==0 then mark(R,c,m.e) end
        elseif c.path==2 and (m.e.health.dead or m.e.health.hp<=0) then
            local victims=nearby(R,m.e.pos or m.p,70,false)
            for i=1,min(3,#victims) do hit(R,c,victims[i],25,m.p) end
            fx(R,c,m.p,nil,70)
        end
    end
    for _,m in ipairs(c.team) do heal(R,c,m.e,m.hp-m.e.health.hp) end
    c.count=c.count+1 c.next=R.time+3
end
function M.cast(R,p)
    local s=R.magic
    if not s or not s.card or R.battle.paused or R.battle.game_outcome or not p or R.time<s.ready then return false end
    local a=s.data[s.id]
    local c={id=s.id,card=s.card,path=a.path,tier=a.tier,p=point(p),start=R.time,hits=0,healed=0,count=0}
    local enemies=nearby(R,p,c.card.r,false)
    local allies=nearby(R,p,c.card.r,true)
    if not R.pack.fieldworks.operator(R) then return false end
    local first=enemies[1]
    if c.id==1 then
        if not first then return false end
        local prev,v,seen=p,first,{}
        for j=1,4 do
            hit(R,c,v,36,prev)
            prev=v.pos seen[v]=true v=nil
            for _,e in ipairs(nearby(R,prev,108,false)) do if not seen[e] then v=e break end end
            if not v then break end
        end
        c.anchor=first c.last=point(first.pos) c.next=R.time+1
        c.untilTime=R.time+(c.path==1 and 3.25 or 1.25)
    elseif c.id==2 then
        if not first and not (c.path==1 and allies[1]) then return false end
        c.marked={} c.team={}
        for i=1,min(6,#enemies) do mark(R,c,enemies[i]) end
        if c.path==1 then
            for _,e in ipairs(allies) do c.team[#c.team+1]={e=e,hp=e.health.hp} end
        end
        c.next=R.time+3 c.untilTime=R.time+(c.tier==2 and 6.25 or 3.25)
    elseif c.id==3 then
        if not first and not allies[1] then return false end
        c.anchor=allies[1] c.untilTime=R.time+6.25
        garden(R,c)
    else
        local anchor
        for _,e in ipairs(allies) do
            if e.nav_grid and not (e.vis and e.vis.flags and R.pack.arsenal.tools.flying(e)) then anchor=e break end
        end
        for _,e in ipairs(enemies) do
            if not R.pack.arsenal.tools.flying(e) and (not anchor or d2(e.pos,p)<d2(anchor.pos,p)) then anchor=e break end
        end
        if not anchor then return false end
        c.p=point(anchor.pos) summon(R,c,anchor)
    end
    fx(R,c,c.p,nil,c.card.r)
    s.aim=false s.ready=R.time+c.card.cd s.active=c s.casts=s.casts+1
    if a.xp<5 then
        a.xp=a.xp+1
        local saved=M.save(s.data)
        if not saved or a.xp==2 or a.xp==5 then
            R.ui.notice=saved and "Новая ступень в заклинаниях" or "Опыт не сохранён"
            R.ui.noticeEnd=R.time+3
        end
    end
    return true
end
local function guards(R,c)
    local n,alive=0,nil
    for _,e in ipairs(c.guards) do
        if living(R,e) then
            n=n+1 alive=e
            for _,spr in ipairs(e.render.sprites) do spr.hidden=true end
        end
    end
    if n==1 and c.path==1 and c.tier==2 and not c.lastStand and R.time<c.untilTime-.1 then
        local lost=c.guards[1]==alive and c.guards[2] or c.guards[1]
        if lost.health.dead or lost.health.hp<=0 then
            heal(R,c,alive,150)
            c.lastStand=true R.magic.ready=max(R.time,R.magic.ready-8)
        end
    end
    if R.time<c.next then return end
    c.next=R.time+2
    for _,e in ipairs(c.guards) do
        if living(R,e) and not (e.unit and e.unit.is_stunned) then
            if c.path==1 and n==2 then heal(R,c,e,16)
            elseif c.path==2 then
                local list=nearby(R,e.pos,155,false)
                local v=list[1]
                if v then
                    hit(R,c,v,16,e.pos,DAMAGE_PHYSICAL)
                    if c.tier==2 then
                        local dx,dy=v.pos.x-e.pos.x,v.pos.y-e.pos.y
                        -- A guard may spawn on its first target. Aim along the next
                        -- enemy in that case, so a point-blank spear can pierce.
                        if dx*dx+dy*dy<1 and list[2] then
                            dx,dy=list[2].pos.x-e.pos.x,list[2].pos.y-e.pos.y
                        end
                        local d=max(1,dx*dx+dy*dy)
                        local total=0
                        for i=2,#list do
                            local x,y=list[i].pos.x-e.pos.x,list[i].pos.y-e.pos.y
                            if x*dx+y*dy>=d-.001 and (x*dy-y*dx)^2<=18^2*d then
                                hit(R,c,list[i],16,v.pos,DAMAGE_PHYSICAL)
                                total=total+1 if total==2 then break end
                            end
                        end
                    end
                end
            end
        end
    end
end
function M.tick(R,game,dt)
    local s=R.magic
    if not s.data.slot and R.pack.career.slot() then M.start(R) s=R.magic end
    if game.game_gui.mode~="IDLE" or game.game_gui.gui_hud_hidden or R.battle.game_outcome then s.aim=false end
    local c=s.active
    if not c or dt<=0 or R.battle.game_outcome then return end
    if c.id==4 then guards(R,c)
    elseif R.time>=c.next then
        if c.id==1 then
            if c.path==1 and c.count<3 then
                local v=nearby(R,c.p,c.card.r,false)[1]
                if v then
                    hit(R,c,v,18,c.p)
                    if c.tier==2 then heal(R,c,nearby(R,c.p,c.card.r,true,true)[1],18) end
                end
                c.count=c.count+1 c.next=R.time+1
            elseif c.path==2 and c.count==0 then
                if target(R,c.anchor) then hit(R,c,c.anchor,60,c.last,DAMAGE_TRUE)
                elseif c.tier==2 and (c.anchor.health.dead or c.anchor.health.hp<=0) then
                    local ls=nearby(R,c.anchor.pos or c.last,135,false)
                    for i=1,min(#ls,2) do hit(R,c,ls[i],60,c.last,DAMAGE_TRUE) end
                end
                c.count=1
            end
        elseif c.id==2 and c.count<(c.tier==2 and 2 or 1) then rewind(R,c)
        elseif c.id==3 and c.count<4 then garden(R,c) end
    end
    if R.time>=c.untilTime then
        if c.guards then
            for _,e in ipairs(c.guards) do
                if living(R,e) then e.health.hp=0 end
            end
        end
        s.active=nil
    end
end
function M.draw(R,game)
    local s=R.magic
    if not s or not s.card then return end
    local gui=game.game_gui
    local z=game.game_scale*game.camera.zoom
    local color=R.pack.art.palette[s.card.style][2]
    local function ring(p,r,alpha)
        local x,y=gui:g2s(p)
        g.setColor(color[1],color[2],color[3],alpha*.12)
        g.ellipse("fill",x,y,r*z,r*z*.78,56)
        g.setColor(color[1],color[2],color[3],alpha)
        g.setLineWidth(z*1.6) g.ellipse("line",x,y,r*z,r*z*.78,56)
        for j=1,6 do
            local angle=j*math.pi/3+R.time*.72
            local u,v=x+math.cos(angle)*r*z,y+math.sin(angle)*r*z*.78
            g.polygon("fill",u-3*z,v,u,v-5*z,u+3*z,v,u,v+5*z)
        end
    end
    if s.aim then
        local ctx=battle_point(game,love.mouse.getPosition())
        if ctx then
            local x,y=gui:s2g(ctx)
            ring({x=x,y=y},s.card.r,220)
        end
    end
    local c=s.active
    if not c then return end
    if c.id==4 then
        for i,e in ipairs(c.guards) do
            if living(R,e) then
                local x,y=gui:g2s(e.pos)
                x=x+(i==1 and -6 or 6)*z
                local atk=e.melee.attacks[1].ts or -10
                R.pack.art.actor("rock",x,y,.85*z,i==1 and 1 or -1,R.time,not e.motion.arrived,max(0,min(1,(R.time-atk)/.43)))
                g.setColor(33,25,24,235) g.rectangle("fill",x-12*z,y-34*z,24*z,4*z)
                g.setColor(124,239,98,255) g.rectangle("fill",x-11*z,y-33*z,22*z*e.health.hp/e.health.hp_max,2*z)
            end
        end
    elseif c.id==2 then
        for _,m in ipairs(c.marked) do if living(R,m.e) then ring(m.e.pos,13,185) end end
        for _,m in ipairs(c.team) do if living(R,m.e) then ring(m.e.pos,15,155) end end
    elseif c.id==3 or c.path==1 then ring(c.p,c.card.r,151)
    elseif c.path==2 and living(R,c.anchor) then ring(c.anchor.pos,18,218) end
end
return M

end)()

R.pack.grimoire=(function()
local M={}
local g=love.graphics
local min,max=math.min,math.max
local ink,wood,slate={40,28,21},{64,43,29},{63,58,77}
local silver,gold,cream,jade={166,157,174},{255,210,97},{255,244,218},{153,246,145}
local function icon(R,k,x,y,size,clock)
    local pal=R.pack.art.palette[R.pack.spells.book[k].style]
    local pulse=math.sin(clock*2.7)*1.3
    g.push("all") g.translate(x,y) g.scale(size/56)
    g.setColor(pal[1]) g.circle("fill",0,0,23,24)
    g.setColor(pal[2][1],pal[2][2],pal[2][3],91) g.circle("fill",0,0,18+pulse,24)
    local function fill(c,...)
        g.setColor(c) g.polygon("fill",...)
        g.setLineWidth(1.7) g.setColor(ink) g.polygon("line",...)
    end
    local function line(c,width,...)
        g.setLineWidth(width+2.5) g.setColor(ink) g.line(...)
        g.setLineWidth(width) g.setColor(c) g.line(...)
    end
    if k==1 then
        line(pal[2],2,-19,-4,-12,1,-17,9)
        line(pal[2],2,10,-10,20,-7,16,-2)
        fill(gold,2,-20,13,-20,2,-4,12,-4,-11,21,-4,4,-14,4)
        g.setColor(pal[3]) g.polygon("fill",4,-17,8,-17,-5,0,-8,0)
    elseif k==2 then
        line(gold,3,-14,-16,14,-16) line(gold,3,-14,16,14,16)
        fill(pal[3],-11,-13,11,-13,9,-7,0,1,-9,-7)
        fill(pal[2],-11,13,11,13,9,7,0,-1,-9,7)
        g.setColor(gold) g.polygon("fill",-6,-9,6,-9,0,-3)
        g.circle("fill",0,4+pulse,2)
    elseif k==3 then
        for i=1,5 do
            g.rotate(math.pi*.4)
            fill(pal[2],0,1,-8,-10,-4,-19,0,-21-pulse,7,-14,6,-7)
            g.setColor(pal[3]) g.polygon("fill",0,-4,-3,-12,0,-16)
        end
        g.setColor(ink) g.circle("fill",0,0,7) g.setColor(gold) g.circle("fill",0,0,5)
    else
        line(cream,3,-16,15,14,-15) line(cream,3,16,15,-14,-15)
        fill(gold,0,-15,15,-10,13,4,8,13,0,19,-8,13,-13,4,-15,-10)
        fill(pal[1],0,-10,10,-7,8,5,0,14,-8,5,-10,-7)
        g.setColor(cream) g.polygon("fill",0,-8,4,0,0,8,-4,0)
    end
    g.pop()
end
function M.action(R,v,act)
    if type(act)=="number" then v.k=act v.error=nil v.info=nil return end
    local old=v.k and v.k>4
    local p,k=old and v.schools or v.deck,old and v.k-4 or v.k
    if not k or p.slot~=R.pack.career.slot() then return end
    local a=p[k]
    if act=="equip" and not old then p.pick=p.pick==k and 0 or k
    elseif act=="reset" then a.path=0 a.tier=0
    elseif act:sub(1,1)=="r" then
        local path,tier=tonumber(act:sub(2,2)),tonumber(act:sub(3,3))
        if a.xp<(tier==1 and 2 or 5) then v.info="Нужно применений   "..(tier==1 and 2 or 5) return end
        if tier==2 and (a.path~=path or a.tier==0) then v.info="Сначала выбери первую ступень" return end
        if a.path==path and a.tier>=tier then return end
        a.path=path a.tier=tier
    else return end
    v.info=nil v.error=not R.pack.spells.save(p)
    if v.error then
        if old then v.schools=R.pack.legacy.load(R) else v.deck=R.pack.spells.load(R) end
    end
end
function M.room(R,v)
    local sk=R.pack.ui.skin
    local panel,text,wrap=sk.panel,sk.text,sk.wrap
    local w,h=g.getDimensions()
    local z=min(w/1024,h/768)
    local mx,my=love.mouse.getPosition()
    mx,my=(mx-w/2)/z,(my-h/2)/z
    g.translate(w/2,h/2) g.scale(z,z)
    v.boxes={}
    local function box(id,x,y,a,b)
        v.boxes[#v.boxes+1]={w/2+x*z,h/2+y*z,a*z,b*z,id}
        return sk.inside(x,y,a,b,mx,my)
    end
    local f,b,clock=v.font,v.body,love.timer.getTime()
    local p=v.deck
    for i=1,4 do
        local x=78+(i-1)*61
        local hover=box(i,x,-174,54,54)
        panel(x,-174,54,54,ink,v.k==i and gold or hover and cream or silver)
        icon(R,i,x+27,-148,53,clock)
        g.setColor(ink) g.circle("fill",x+5,-126,9)
        text(b,p[i].tier+1,x+5,-133,13,cream,12)
        if p.pick==i then
            g.setColor(ink) g.circle("fill",x+48,-126,9)
            g.setColor(jade) g.setLineWidth(3) g.line(x+43,-126,x+47,-122,x+54,-131)
        end
    end
    local k=v.k
    local old=k and k>4
    local current=old and k-4 or v.focus or 1
    local show=box(4+current,-164,301,328,53)
    panel(-164,301,328,53,old and slate or wood,show and cream or gold)
    text(f,"Школы заклинаний",-1,306,20,gold,300)
    text(b,R.pack.legacy.book[current].name,-1,330,14,cream,305)
    if not k then return end
    if old then k=current p=v.schools end
    local a,card=p[k],(old and R.pack.legacy or R.pack.spells).book[k]
    box("shield",-349,-99,698,374)
    panel(-349,-99,698,374,wood,silver)
    panel(-341,-90,242,355,ink)
    text(f,card.name,-220,-81,23,gold,222)
    if old then
        local pal=R.pack.art.palette[card.style]
        for j=-1,1,2 do
            local x=-220+j*85
            local hot=box(5+(k-1+j)%12,x-21,-18,42,45)
            panel(x-21,-18,42,45,slate,hot and gold or silver)
            g.setColor(cream) g.setLineWidth(4)
            g.line(x-j*4,-5,x+j*5,4,x-j*4,13)
        end
        for j=-1,1,2 do
            local x=-220+j*22
            g.setColor(pal[1]) g.polygon("fill",-220,-23,x,-33,x+j*17,-28,x+j*17,23,x,19,-220,27)
            g.setColor(gold) g.setLineWidth(3) g.polygon("line",-220,-23,x,-33,x+j*17,-28,x+j*17,23,x,19,-220,27)
            for n=1,3 do g.setColor(cream) g.line(x-j*10,-17+n*8,x+j*7,-20+n*8) end
        end
        text(b,k.." / 12",-220,40,16,jade,215)
        wrap(b,"Эффект срабатывает вместе с заклинанием. Радиус 125. Без прицела центр у первого живого героя.",-220,68,216,15,cream,6)
    else
    icon(R,k,-220,2,106,clock)
    text(b,"Откат  "..card.cd.." с    ·    Радиус  "..card.r,-220,59,16,jade,217)
    wrap(b,card.body,-220,84,216,16,cream,5)
    end
    text(b,"Опыт   "..a.xp.." / 5",-220,168,16,cream,210)
    for j=1,5 do sk.shape(-318+(j-1)*40,191,37,8,j<=a.xp and {90,208,251} or slate,2) end
    local equip=box(old and "back" or "equip",-329,209,218,45)
    panel(-329,209,218,45,p.pick==k and slate or {46,100,64},equip and cream or gold)
    text(f,old and "К выбору" or p.pick==k and "Убрать из набора" or "Взять в бой",-220,218,22,cream,200)
    text(f,"Две школы",-81,-81,25,gold,200,true)
    local hover=box("reset",170,-86,117,34)
    panel(170,-86,117,34,slate,hover and gold or silver)
    text(b,"Сбросить",228,-79,16,cream,102)
    local close=box("back",300,-86,35,34)
    panel(300,-86,35,34,slate,close and gold or silver)
    text(b,"×",317,-82,22,cream,30)
    text(b,"Выбери один путь. Сменить его можно бесплатно.",122,-43,15,cream,417)
    for path=1,2 do
        local l=-89+(path-1)*216
        for tier=1,2 do
            local y=-16+(tier-1)*117
            local d=card[path][tier]
            local active=a.path==path and a.tier>=tier
            local need=tier==1 and 2 or 5
            local hot=box("r"..path..tier,l,y,209,109)
            local ok=a.xp>=need and (tier==1 or a.path==path)
            panel(l,y,209,109,active and {47,82,52} or ink,hot and cream or active and jade or ok and gold or silver)
            text(f,d[1],l+104,y+7,18,active and jade or gold,189)
            wrap(b,d[2],l+104,y+31,187,14,cream,4)
            text(b,active and "Изучено" or ok and "Изучить" or a.xp<need and ("Нужно опыта   "..need) or "Нужна I ступень",l+104,y+86,14,active and jade or ok and gold or silver,185)
        end
        g.setColor(a.path==path and jade or silver)
        g.polygon("fill",l+98,91,l+110,91,l+104,100)
    end
    text(b,v.error and "Не удалось записать выбор" or v.info or "За успешное применение +1 опыта",122,218,16,gold,410)
    text(b,old and "Выбор и базовые улучшения остались в списке" or "Дополнительное место    ·    ЛКМ или D в бою",122,241,15,cream,410)
end
local function rect(R,w,h)
    local gui=R.game.game_gui
    local extra=gui.window:ci("power_button_4")
    if extra and not extra.hidden then return w-91,h-103,69 end
    return 389,h-82,69
end
function M.key(R,game,k,rep)
    local s=R.magic
    if not s or not s.card then return end
    local gui=game.game_gui
    if k=="d" and not game.store.paused and not gui.gui_hud_hidden and not R.ui.open and not R.shop.open and
        (gui.mode=="IDLE" or gui.mode==GUI_MODE_RALLY_HERO or gui.mode==GUI_MODE_RALLY_RE or (gui.mode or ""):match("^POWER_")) then
        if not rep then
            if gui.mode~="IDLE" then gui.c_deselect() end
            if R.time>=s.ready then
                if R.field then R.field.mode=nil end
                if R.pet then R.pet.selected=false end
                s.aim=not s.aim
            end
        end
        return true
    elseif s.aim and not rep then
        s.aim=false
        if k=="escape" or k=="s" then return true end
    end
end
function M.press(R,game,x,y,b)
    local s=R.magic
    if not s or not s.card or R.ui.open then return end
    local sk=R.pack.ui.skin
    local z,w,h=sk.metrics()
    local l,t,size=rect(R,w,h)
    if sk.inside(l,t,size,size,x/z,y/z) then
        if b==1 then M.key(R,game,"d",false) else s.aim=false end
        return true
    end
    if not s.aim then return end
    if b~=1 then s.aim=false return true end
    local ctx=battle_point(game,x,y)
    if not ctx then s.aim=false return end
    local u,v=game.game_gui:s2g(ctx)
    if not R.pack.spells.cast(R,{x=u,y=v}) then
        R.ui.notice=s.id==4 and "Нужна наземная цель" or "Нет подходящей цели"
        R.ui.noticeEnd=R.time+1.4
    end
    return true
end
function M.hud(R,z,w,h,mx,my)
    local s=R.magic
    if not s or not s.card or R.ui.open then return end
    local sk=R.pack.ui.skin
    local x,y,size=rect(R,w,h)
    local f,b=R.ui.font,R.ui.body
    local card=s.card
    local a=s.data[s.id]
    local hover=sk.inside(x,y,size,size,mx,my)
    local wait=R.pack.fieldworks.seconds(s.ready-R.time)
    sk.panel(x,y,size,size,ink,s.aim and jade or hover and cream or gold)
    icon(R,s.id,x+34,y+33,65,R.time)
    if wait>0 then
        sk.shape(x+3,y+3,size-6,size-7,{16,14,24,164},7)
        sk.text(f,wait.."с",x+35,y+18,27,cream,55)
    end
    sk.panel(x+19,y+53,31,20,slate,silver)
    sk.text(b,"D",x+34,y+54,14,cream,22)
    if hover or s.aim then
        local l=max(6,min(w-343,x-115))
        if s.aim and not hover then
            sk.panel(l,y-42,337,35,ink,silver)
            sk.text(b,"ЛКМ   применить     ПКМ   отменить",l+168,y-35,16,cream,317)
        else
            local top=y-159-a.tier*52
            sk.panel(l,top,337,152+a.tier*52,ink,silver)
            sk.text(f,card.name.."   ·   "..card.cd.." с",l+168,top+9,21,gold,311)
            sk.wrap(b,card.body,l+168,top+38,307,16,cream,4)
            for i=1,a.tier do
                local d=card[a.path][i]
                sk.wrap(b,d[1].."   "..d[2],l+168,top+104+52*(i-1),305,15,jade,3)
            end
            sk.text(b,"Опыт  "..a.xp.."/5     ·     ЛКМ или D",l+168,y-37,16,gold,301)
        end
    end
end
M.rect=rect
return M

end)()

R.pack.legacy=(function()
-- Native spells keep their own equipment, targeting, levels and cooldowns.
local M={}
local min,max=math.min,math.max
local function card(id,name,style,a,b,c,d,e,f,g,h)
    return {id=id,name=name,style=style,{{a,b},{c,d}},{{e,f},{g,h}}}
end
M.book={
 card("reinforcements","Подкрепление","rock",
 "Перевязка","Через 2 с до трёх бойцов в круге лечатся на 18 ОЗ.","Сомкнуть строй","На 5-й секунде лечение повторяется у самого раненого.",
 "Засада","Через 2 с до трёх врагов получают по 16 урона.","Перехват","Удерживаемые цели получают ещё 18 чистого урона."),
 card("rain_of_fire","Огненный дождь","forge",
 "Угли","Через 3 и 5 с обжигают до пяти врагов на 14.","Горячий след","Третий залп на 7-й секунде следует за уцелевшей целью.",
 "Клеймо","Через 4 с сильнейший теряет ещё треть потерянных ОЗ, до 120.","Детонация","Если цель погибла, взрыв ранит до четырёх соседей на 38."),
 card("royal_edict","Королевский указ","rock",
 "Защита короны","Самый раненый в круге лечится на 45 ОЗ.","Свита","Через 2 с вокруг него до четырёх союзников лечатся на 24.",
 "Вызов","По сильнейшему врагу проходит 50 чистого урона.","Поединок","Через 3 с второй удар на 70, если цель ещё в круге."),
 card("teleportation_sigil","Печать телепортации","jay",
 "Разрыв","Через 2 с до четырёх врагов в точке каста теряют 22 ОЗ.","Второй разлом","На 5-й секунде разрыв повторяется у ближайшего врага.",
 "Проводник","Метка следует за раненым союзником и через 2 с лечит на 52.","Дорожная пыль","При лечении до трёх врагов рядом получают по 34 урона."),
 card("regeneration_circle","Дикий мудрец","fern",
 "Кора","Через 4 с до пяти бойцов возвращают потерянные ОЗ, до 50.","Годовые кольца","Через 7 с вторая проверка по исходной отметке.",
 "Шиповник","Через 2 с за каждого бойца до пяти шипов бьют по 19.","Семена","Через 5 с повторяет залп от самого раненого бойца."),
 card("musketeers","Элитные мушкетёры","forge",
 "Картечь","Через 1 с до пяти врагов получают по 20 физического урона.","Второй ряд","Через 3 с залп повторяется за ближайшей целью.",
 "Охотник","Через 2 с 75 чистого урона по самой крепкой цели.","Смена цели","При гибели жертвы выстрел переходит на следующую."),
 card("sheepmorph","Овцевание","fern",
 "Отбившийся","Через 2 с самый дальний в круге получает 64 урона.","Пастуший пёс","Если рядом с ним никого нет, ещё 65 чистого урона.",
 "Переполох","Через 1 с бьёт до шести целей на 15.","Стадо","При четырёх попаданиях через 2 с бьёт снова в том же месте."),
 card("soaring_shop","Гномья лавка","jay",
 "Аптечка","Через 1 с лечит до двух самых раненых на 40 ОЗ.","Запасной ящик","Через 5 с аптечка падает у союзника с наименьшей долей ОЗ.",
 "Порох","Через 3 с до трёх врагов получают по 32 физического урона.","Страховка","Если промахнулся, через 2 с срабатывает на ближайшей цели."),
 card("regson","Смертный приговор","jay",
 "Наследство","Если слабейшая цель пала за 3 с, до трёх бойцов лечатся на 36.","Расплата","Если выжила, получает 92 чистого урона.",
 "Лезвия","Через 1 с до трёх целей с малой долей ОЗ теряют по 28.","Добивание","Каждая из них ниже трети ОЗ получает ещё 34 чистого урона."),
 card("thunder_zapper","Грозовой разрядчик","gale",
 "Дуга","Разряд на 24 скачет между четырьмя соседями без повторов.","Заземление","Последняя цель замыкает круг ударом на 46 чистого урона.",
 "Конденсатор","Через 2 и 4 с разряд на 40 бьёт самого крепкого в круге.","Перегрузка","Повторное попадание в ту же цель бьёт ещё на 54."),
 card("wintersongs_wrath","Леденящий гнев","gale",
 "Ледоход","Через 2 с до четырёх врагов получают по 22 урона.","Трещина","Через 4 с удар повторяется у самой далёкой цели.",
 "Иней","Через 3 с до пяти врагов из исходной группы в круге теряют по 24.","Хрупкость","Каждый оставшийся в круге теряет ещё 22 чистого урона."),
 card("aspect_of_sol","Воплощённый светом","forge",
 "Рассвет","Через 1 с лечит до четырёх бойцов на 24 ОЗ.","Полдень","За каждого вылеченного луч бьёт врага на 26.",
 "Затмение","Через 2 с до трёх врагов теряют по 34 ОЗ.","Закат","За каждого задетого слабейший союзник получает 25 ОЗ.")
}
local index={}
for i,v in ipairs(M.book) do index[v.id]=i end
M.index=index
function M.load(R) return R.pack.spells.load(R,true) end

local function apply(R,c)
    local A=R.pack.spells.tools
    local p=c.pos
    local function enemies(q,r,weak) return A.nearby(R,q or p,r or 125,false,weak) end
    local function friends(q,r) return A.nearby(R,q or p,r or 125,true,true) end
    local function strong(q)
        local best
        for _,e in ipairs(enemies(q)) do
            if not best or e.health.hp>best.health.hp then best=e end
        end
        return best
    end
    local function later(t,f)
        local list=R.schools.pending
        list[#list+1]={at=R.time+t,run=f}
    end
    local function fire(e,n,q,kind) if e then A.hit(R,c,e,n,q or p,kind) end end
    local function volley(q,cap,n,kind)
        local list=enemies(q)
        for i=1,min(#list,cap) do fire(list[i],n,q,kind) end
        return min(#list,cap),list[1]
    end
    local function heal(q,cap,n)
        local list=friends(q)
        local count=0
        for i=1,min(#list,cap) do if A.heal(R,c,list[i],n) then count=count+1 end end
        return count
    end
    local function at(e) return e and A.living(R,e) and e.pos or p end
    local k,first,top=c.id,c.path==1,c.tier==2
    A.fx(R,c,p,nil,125)
    if k==1 then
        later(2,function()
            if first then heal(p,3,18) return end
            local list=enemies()
            for i=1,min(3,#list) do
                local e=list[i]
                fire(e,16)
                if top then
                    for _,u in ipairs(friends(e.pos,100)) do
                        if u.soldier and u.soldier.target_id==e.id then fire(e,18,p,DAMAGE_TRUE) break end
                    end
                end
            end
        end)
        if top and first then later(5,function() heal(at(friends()[1]),3,18) end) end
    elseif k==2 and first then
        local e=enemies()[1]
        local function burn() volley(p,5,14) end
        later(3,burn) later(5,burn)
        if top then later(7,function() volley(at(e),5,14) end) end
    elseif k==2 then
        local e=strong()
        if not e then return end
        local hp,q=e.health.hp,A.point(e.pos)
        later(4,function()
            if A.target(R,e) then fire(e,min(120,(hp-e.health.hp)/3))
            elseif top and (e.health.dead or e.health.hp<=0) then volley(q,4,38) end
        end)
    elseif k==3 and first then
        local e=friends()[1]
        heal(p,1,45)
        if top then later(2,function() heal(at(e),4,24) end) end
    elseif k==3 then
        local e=strong()
        fire(e,50,p,DAMAGE_TRUE)
        if top and e then later(3,function() if A.d2(p,at(e))<=125^2 then fire(e,70) end end) end
    elseif k==4 and first then
        later(2,function() volley(p,4,22) end)
        if top then later(5,function() volley(at(enemies(p,220)[1]),4,22) end) end
    elseif k==4 then
        local e=friends()[1]
        later(2,function()
            if e and A.heal(R,c,e,52) and top then volley(e.pos,3,34) end
        end)
    elseif k==5 and first then
        local mark={}
        for i,e in ipairs(friends()) do if i<=5 then mark[e]=e.health.hp end end
        local function rewind()
            for e,hp in pairs(mark) do A.heal(R,c,e,min(50,hp-e.health.hp)) end
        end
        later(4,rewind) if top then later(7,rewind) end
    elseif k==5 then
        local function thorns(q)
            local targets=enemies(q)
            if #targets==0 then return end
            for i=1,min(#friends(q),5) do fire(targets[1+(i-1)%#targets],19,q) end
        end
        later(2,function() thorns(p) end)
        if top then later(5,function() thorns(at(friends()[1])) end) end
    elseif k==6 and first then
        later(1,function() volley(p,5,20,DAMAGE_PHYSICAL) end)
        if top then later(3,function()
            local q=at(enemies()[1])
            volley({x=2*q.x-p.x,y=2*q.y-p.y},5,20,DAMAGE_PHYSICAL)
        end) end
    elseif k==6 then
        local e=strong()
        later(2,function()
            if top and e and (e.health.dead or e.health.hp<=0) then e=strong() end
            fire(e,75,p,DAMAGE_TRUE)
        end)
    elseif k==7 and first then
        later(2,function()
            local list=enemies()
            local e=list[#list]
            fire(e,64)
            if e and top and #enemies(e.pos,66)==1 then fire(e,65,p,DAMAGE_TRUE) end
        end)
    elseif k==7 then
        later(1,function()
            if volley(p,6,15)>=4 and top then later(2,function() volley(p,6,15) end) end
        end)
    elseif k==8 and first then
        later(1,function() heal(p,2,40) end)
        if top then later(5,function() heal(at(friends(p,280)[1]),2,40) end) end
    elseif k==8 then
        later(3,function()
            if volley(p,3,32,DAMAGE_PHYSICAL)==0 and top then
                later(2,function() volley(at(enemies(p,280)[1]),3,32,DAMAGE_PHYSICAL) end)
            end
        end)
    elseif k==9 and first then
        local e=enemies(p,125,true)[1]
        if e then later(3,function()
            if e.health.dead or e.health.hp<=0 then heal(p,3,36)
            elseif top then fire(e,92,p,DAMAGE_TRUE) end
        end) end
    elseif k==9 then
        later(1,function()
            local list=enemies(p,125,true)
            for i=1,min(#list,3) do
                local e=list[i]
                fire(e,28)
                if top and e.health.hp*3<e.health.hp_max then fire(e,34,p,DAMAGE_TRUE) end
            end
        end)
    elseif k==10 and first then
        local seen,q,last={},p
        for i=1,4 do
            local nextTarget
            for _,e in ipairs(enemies(q,i==1 and 125 or 85)) do if not seen[e] then nextTarget=e break end end
            if not nextTarget then break end
            fire(nextTarget,24,q)
            seen[nextTarget],last,q=true,nextTarget,nextTarget.pos
        end
        if top then fire(last,46,p,DAMAGE_TRUE) end
    elseif k==10 then
        local last
        local function arc()
            local e=strong()
            fire(e,40)
            if top and last==e then fire(e,54) end
            last=e
        end
        later(2,arc) later(4,arc)
    elseif k==11 and first then
        later(2,function() volley(p,4,22) end)
        if top then later(4,function()
            local list=enemies()
            volley(at(list[#list]),4,22)
        end) end
    elseif k==11 then
        local list=enemies()
        later(3,function()
            for i=1,min(#list,5) do
                local e=list[i]
                if A.target(R,e) and A.d2(e.pos,p)<=125^2 then
                    fire(e,24)
                    if top then fire(e,22,p,DAMAGE_TRUE) end
                end
            end
        end)
    elseif k==12 and first then
        later(1,function()
            local n=heal(p,4,24)
            if top then for i=1,n do fire(enemies()[1],26) end end
        end)
    elseif k==12 then
        later(2,function()
            local n=volley(p,3,34)
            if top then heal(p,1,25*n) end
        end)
    end
end
M.apply=apply
function M.start(R)
    R.schools={data=M.load(R),pending={},buttons={},casts=0,aim={}}
end
function M.aim(R,game,x,y)
    local gui=game.game_gui
    local i=tonumber((gui.mode or ""):match("^POWER_(%d+)"))
    if not i or game.store.paused then return end
    local ctx=battle_point(game,x,y)
    if not ctx then return end
    local u,v=gui:s2g(ctx)
    R.schools.aim[i]={x=u,y=v,ts=R.time}
end
local function origin(R,i)
    local p=R.schools.aim[i]
    R.schools.aim[i]=nil
    if p and R.time-p.ts<=1 then return p end
    local best
    for _,e in pairs(R.battle.entities) do
        if e.hero and e.pos and R.heroes.is_ally(e) and (not best or e.id<best.id) then best=e end
    end
    return best and best.pos
end
local function activate(R,i,k)
    local s=R.schools
    local a=s.data[k]
    local p=origin(R,i)
    s.casts=s.casts+1
    if a.xp<5 and s.data.slot and s.data.slot==R.pack.career.slot() then
        a.xp=a.xp+1
        if not R.pack.spells.save(s.data) then a.xp=a.xp-1 R.log("schools: save failed") end
    end
    if a.tier==0 or not p then return end
    local c={pos=R.pack.spells.tools.point(p),id=k,path=a.path,tier=a.tier,card=M.book[k],hits=0,healed=0}
    s.last=c
    apply(R,c)
end
function M.tick(R,game,dt)
    local s=R.schools
    if not s or game.store.paused then return end
    local gui=game.game_gui
    for i,name in ipairs(game.store.selected_powers or {}) do
        local k=index[name]
        if k then
            local prev=s.buttons[i]
            local b=prev and prev.button or gui.window:ci("power_button_"..i)
            if b and b.power_name==name then
                if not prev then prev={button=b} s.buttons[i]=prev end
                local used=prev.ready and b.mode=="cooldown"
                if b.mode=="unlocked" or b.mode=="default" then prev.ready=true
                elseif b.mode=="cooldown" or b.mode=="locked" then prev.ready=false end
                if used then activate(R,i,k) end
            else s.buttons[i]=nil end
        end
    end
    for i=#s.pending,1,-1 do
        local entry=s.pending[i]
        if entry.at<=R.time then table.remove(s.pending,i) entry.run() end
    end
end
return M

end)()

local parts={"levels","roads","land","heroes","arsenal","company","fieldworks","talents","banners","career","workshop","roster","spells","grimoire","legacy","ui"}
local function setup(game)
    R.game=game
    for _,k in ipairs(parts) do
        local m=R.pack[k]
        if m then call(k..".install",m.install,R) end
    end
end
local function start(game)
    local gui,st=game.game_gui,game.store
    R.time,R.battle=st.tick_ts,st
    for k in pairs(R.failed) do
        if not k:match("%.install$") then R.failed[k]=nil end
    end
    R.pet=nil
    R.heroes=R.pack.heroes
    R.healing_factor=nil
    for _,k in ipairs(parts) do
        local m=R.pack[k]
        if m then call(k..".start",m.start,R,game) end
    end
    local win=gui.window
    if not win._expedition then
        win._expedition=true
        local draw=win.draw_child
        function win:draw_child(child,...)
            if child==gui.layer_gui and R.battle==game.store then
                local g=love.graphics
                g.push("all") g.origin() g.setShader()
                for _,k in ipairs({"arsenal","fieldworks","company","talents","spells","banners"}) do
                    local m=R.pack[k]
                    if m then call(k..".draw",m.draw,R,game) end
                end
                g.pop()
            end
            return draw(self,child,...)
        end
        local hud=gui.layer_gui
        local base=hud._draw_children
        function hud:_draw_children(...)
            base(self,...)
            local ui=R.pack.ui
            if ui and R.battle==game.store and not gui.gui_hud_hidden and not game.store.paused then
                local g=love.graphics
                g.push("all") g.origin() g.setShader()
                call("ui.draw",ui.draw,R,game)
                g.pop()
            end
        end
    end
    if not gui._expedition then
        gui._expedition=true
        local update,kp,press,release=gui.update,gui.keypressed,gui.mousepressed,gui.mousereleased
        function gui:update(...)
            update(self,...)
            local s=game.store
            if not s or R.battle~=s or s.paused then return end
            local dt=math.max(0,math.min(.25,s.tick_ts-R.time))
            R.time=s.tick_ts
            for _,k in ipairs(parts) do
                local m=R.pack[k]
                if m and m.tick then call(k..".tick",m.tick,R,game,dt) end
            end
        end
        function gui:keypressed(key,rep,...)
            if R.pack.ui and call("ui.key",R.pack.ui.key,R,game,key,rep) then return true end
            return kp(self,key,rep,...)
        end
        function gui:mousepressed(x,y,b,touch,...)
            if not touch and R.pack.ui and call("ui.press",R.pack.ui.press,R,game,x,y,b) then
                R.buttons[b]=true
                return
            end
            if b==1 and R.battle==game.store then
                call("legacy.aim",R.pack.legacy.aim,R,game,x,y)
            end
            return press(self,x,y,b,touch,...)
        end
        function gui:mousereleased(x,y,b,touch,...)
            if R.buttons[b] then R.buttons[b]=nil return end
            return release(self,x,y,b,touch,...)
        end
    end
    R.buttons={}
    R.log("stage "..st.level_idx.." / "..st.wave_group_total)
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
