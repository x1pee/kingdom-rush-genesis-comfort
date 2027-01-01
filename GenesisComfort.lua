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

function mod:init()
    if self.initialized then return end
    self.initialized = true
    set_borderless_video()
    local game = require("game")
    local signal = require("hump.signal")
    fit_scenery()
    preserve_mod_setting()
    bind_targeting(game)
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
    end)
end

custom_script = mod
return mod
