from pathlib import Path
import sys
import base64
root=Path(__file__).resolve().parent
def read(p):return (root/p).read_text('utf-8-sig')
def change(s,a,b):
    if s.count(a)!=1:raise RuntimeError('Missing integration point: '+a[:40])
    return s.replace(a,b)
base=read('../GenesisComfort.lua' if (root.parent/'GenesisComfort.lua').is_file() else '../outputs/GenesisComfort.lua')
assert 'Genesis Comfort 1.1.3' in base
modules=[]
for name,source in (('levels','levels/module'),('roads','levels/roads'),('land','land'),('trace','trace'),('line','line'),('fourth','fourth'),('crests','crests'),('wheel','wheel'),('loadout','loadout'),('meter','meter'),('service','service'),('tempo','tempo'),('director','director'),('recovery','recovery'),('lane','lane'),('strike','strike'),('panel','panel'),('cadence','cadence'),('discount','discount'),('tactics','tactics')):
    path=root/(source+'.lua')
    if not path.exists():
        raise RuntimeError('Missing module '+name)
    code=read(path)
    if name=="crests":
        data=(root/"assets/crests.png").read_bytes()
        assert data[:8]==b"\x89PNG\r\n\x1a\n"
        code=change(code,"__EMBED_CRESTS__",base64.b64encode(data).decode("ascii"))
    modules.append('R.pack.'+name+'=(function()\n'+code+'\nend)()\n')
s=change(base,'function mod:init()',change(read('core.lua'),'-- @MODULES@','\n'.join(modules))+'\nfunction mod:init()')
s=change(s,'    bind_targeting(game)\n','    bind_targeting(game)\n    setup(game)\n')
s=change(s,'        bind_hero_panel(game)\n','        bind_hero_panel(game)\n        start(game)\n')
s=change(s,'    local function draw_panel(self, entity)\n',
         '    local function draw_panel(self, entity)\n        mod.expedition.pack.meter.tab(mod.expedition,self,g,font,entity,russian)\n        mod.expedition.pack.panel.draw(mod.expedition, self, gui, g, font, entity, russian)\n')
s=change(s,'        call_with_field(gui, "c_deselect", keep_selection, gui.c_set_rally, ctx)\n',
         '        call_with_field(gui, "c_deselect", keep_selection, gui.c_set_rally, ctx)\n        mod.expedition.pack.tactics.manual(unit, false, game.store.tick_ts)\n')
s=s[:s.index('-- Cancel locomotion without disabling')] + '''-- Cancel the order without changing the existing manual window.
local function stop_unit(game, unit)
    game.comfort_orders[unit], game.comfort_routes[unit] = nil, nil
    if not unit.hero or unit.nav_rally.new or (unit.motion and unit.motion.arrived == false) then
        hold_position(unit)
    end
    if unit.hero then mod.expedition.pack.tactics.manual(unit, true) end
end

''' + s[s.index('local function stop_selected(game)'):]
s=change(s,'or key == "Ы" then','or key == "Ы" or key == "и" or key == "И" then')
s=change(s,'    game.comfort_orders[unit] = order\n',
         '    order.expires = mod.expedition.pack.tactics.manual(unit, false, game.store.tick_ts)\n    game.comfort_orders[unit] = order\n')
s=change(s,'    route[#route + 1] = point\n',
         '    route[#route + 1] = point\n    mod.expedition.pack.tactics.manual(unit, false, game.store.tick_ts)\n')
s=change(s,'        elseif store.tick_ts >= order.next_check then',
         '        elseif order.expires and store.tick_ts >= order.expires then\n            game.comfort_orders[unit] = nil\n        elseif store.tick_ts >= order.next_check then')
s=s[:s.index('    -- Center the two single-row hero stats')] + """    local panel=mod.expedition.pack.panel
    panel.bind(bar,gui)
""" + s[s.index('    bar._comfort_skills = true'):]
s=change(s,'        if not e then return draw_children(self, ...) end',"""        if not e then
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
        end""")
s=change(s,'require("grid_db"):find_waypoints(last, last, point, unit.nav_grid.valid_terrains)',
         'mod.expedition.pack.lane.route(unit,last,point,true)')
s=change(s,'require("grid_db"):find_waypoints(unit.pos, rally.center, point,\n                    unit.nav_grid.valid_terrains)',
         'mod.expedition.pack.lane.route(unit,unit.pos,point,true)')
s=change(s,'grid:find_waypoints(unit.pos, unit.nav_rally.center, target.pos, unit.nav_grid.valid_terrains)',
         'mod.expedition.pack.lane.route(unit,unit.pos,target.pos,true)')
s=change(s,'    function gui:mousepressed(x, y, button, is_touch, ...)\n',"""    function gui:mousepressed(x, y, button, is_touch, ...)
        local r=mod.expedition
        if not is_touch and (button==1 or button==2) and active() and not r.failed.board
            and self.window and self.window._damage_table then
            local ok,handled=pcall(r.pack.meter.click,r,self,x,y,button,as_mouse)
            if ok and handled then state.panel_press[button]=true return end
            if not ok then r.pack.trace.event(r,nil,"meter-click-error",nil,tostring(handled)) end
        end
""")
build=root/('candidate' if '--candidate' in sys.argv else 'build')
build.mkdir(exist_ok=True)
(build/'GenesisComfort.lua').write_text(s,encoding='utf8',newline='\n')
print('Build',len(s),'chars,',len(modules),'modules')
