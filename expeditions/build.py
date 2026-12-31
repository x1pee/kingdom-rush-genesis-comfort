from pathlib import Path
import sys
root=Path(__file__).resolve().parent
def read(p):return (root/p).read_text('utf-8-sig')
def change(s,a,b):
    if s.count(a)!=1:raise RuntimeError('Missing integration point: '+a[:40])
    return s.replace(a,b)
base=read('../GenesisComfort.lua' if (root.parent/'GenesisComfort.lua').is_file() else '../outputs/GenesisComfort.lua')
assert 'Genesis Comfort 1.1.2' in base
modules=[]
for name,source in (('levels','levels/module'),('roads','levels/roads'),('land','land'),('heroes','heroes/module'),('arsenal','arsenal/module'),('art','art'),('company','company'),('fieldworks','fieldworks'),('talents','talents'),('banners','banners'),('ui','ui'),('career','career'),('workshop','workshop'),('roster','roster'),('spells','spells'),('grimoire','grimoire'),('legacy','legacy')):
    path=root/(source+'.lua')
    if not path.exists() or name in sys.argv[1:]:
        if '--partial' in sys.argv:continue
        raise RuntimeError('Missing module '+name)
    code=read(path)
    modules.append('R.pack.'+name+'=(function()\n'+code+'\nend)()\n')
s=change(base,'function mod:init()',change(read('core.lua'),'-- @MODULES@','\n'.join(modules))+'\nfunction mod:init()')
s=change(s,'    bind_targeting(game)\n','    bind_targeting(game)\n    setup(game)\n')
s=change(s,'        bind_hero_panel(game)\n','        bind_hero_panel(game)\n        start(game)\n')
build=root/('candidate' if '--candidate' in sys.argv else 'build')
build.mkdir(exist_ok=True)
(build/'GenesisComfort.lua').write_text(s,encoding='utf8',newline='\n')
print('Build',len(s),'chars,',len(modules),'modules')
