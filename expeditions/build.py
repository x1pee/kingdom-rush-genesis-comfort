from pathlib import Path
import sys
root=Path(__file__).resolve().parent
def read(p):return (root/p).read_text('utf-8-sig')
def change(s,a,b):
    if s.count(a)!=1:raise RuntimeError('Missing integration point: '+a[:40])
    return s.replace(a,b)
base=read('../GenesisComfort.lua' if (root.parent/'GenesisComfort.lua').is_file() else '../outputs/GenesisComfort.lua')
assert 'Genesis Comfort 1.1.3' in base
modules=[]
for name,source in (('levels','levels/module'),('roads','levels/roads'),('land','land'),('trace','trace'),('service','service'),('director','director'),('recovery','recovery'),('tactics','tactics')):
    path=root/(source+'.lua')
    if not path.exists():
        raise RuntimeError('Missing module '+name)
    code=read(path)
    modules.append('R.pack.'+name+'=(function()\n'+code+'\nend)()\n')
s=change(base,'function mod:init()',change(read('core.lua'),'-- @MODULES@','\n'.join(modules))+'\nfunction mod:init()')
s=change(s,'    bind_targeting(game)\n','    bind_targeting(game)\n    setup(game)\n')
s=change(s,'        bind_hero_panel(game)\n','        bind_hero_panel(game)\n        start(game)\n')
s=change(s,'    local function draw_panel(self, entity)\n',
         '    local function draw_panel(self, entity)\n        mod.expedition.pack.recovery.draw(g, font, entity, russian)\n')
s=change(s,'        call_with_field(gui, "c_deselect", keep_selection, gui.c_set_rally, ctx)\n',
         '        call_with_field(gui, "c_deselect", keep_selection, gui.c_set_rally, ctx)\n        mod.expedition.pack.tactics.manual(unit, false)\n')
s=s[:s.index('-- Cancel locomotion without disabling')] + '''-- Give the selected hero back to the team planner.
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
         '    mod.expedition.pack.tactics.manual(unit, false)\n    game.comfort_orders[unit] = order\n')
build=root/('candidate' if '--candidate' in sys.argv else 'build')
build.mkdir(exist_ok=True)
(build/'GenesisComfort.lua').write_text(s,encoding='utf8',newline='\n')
print('Build',len(s),'chars,',len(modules),'modules')
