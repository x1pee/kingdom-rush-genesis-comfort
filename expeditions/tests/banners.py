"""Exercise 0.7 battle additions without starting the game or touching a save."""
from pathlib import Path
import sys
root=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(root/'arsenal'))
from test_contracts import SETUP, run
src=SETUP.split("local M=(function()")[0]
for k,p in [('levels','levels/module'),('arsenal','arsenal/module'),('banners','banners'),('ui','ui')]:
    src+='R.pack.'+k+'=(function()\n'+(root/(p+'.lua')).read_text('utf-8-sig')+'\nend)()\n'
src+=r'''
local B=R.pack.banners
R.pack.arsenal.install(R)
local st,game,s
local function reset()
 st={entities={},damage_queue={},wave_group_total=12,level_mode=1,level_idx=3,level_difficulty=3,wave_group_number=1}
 game={store=st,simulation={queue_insert_entity=function(_,e) st.entities[e.id]=e end},game_gui={mode="IDLE"}}
 R.battle=st R.pet={origin=vec(0,0)} R.time=0 R.ui={open=false,page=1,points=4,taken={},noticeEnd=0}
 B.start(R,game) s=R.banners
end
local function tick(t)
 local dt=t-R.time R.time=t B.tick(R,game,dt)
end
local function add(id,x,foe,hp)
 local e=make(id,x,foe,hp) st.entities[id]=e return e
end
local function sum()
 local v=0
 for _,d in ipairs(st.damage_queue) do v=v+d.value end
 return v
end
local seen={}
local function hire(k,path)
 local a=B.offers(R,game)
 assert(#a==4 and a[k].take() and not a[k].take())
 assert(not a[k%4+1].take())
 local b=B.offers(R,game)
 assert(#b==2 and b[path].take() and not b[3-path].take())
 local c=B.offers(R,game)
 assert(#c==1 and c[1].take() and not c[1].take())
 for _,card in ipairs({a[k],b[path],c[1]}) do seen[card.id]=true end
 assert(#B.offers(R,game)==0 and s.unit.ui.can_select and s.unit.reinforcement.squad_id==s.unit.id)
end
for k=1,4 do for path=1,2 do
 reset()
 hire(k,path)
 local e=add(1,20,true,80) e.enemy.blockers={123}
 local y=add(4,17,false,40)
 local u=add(5,25,false,50)
 if k~=2 or path==1 then add(2,35,true,95) add(3,62,true,100) end
 if k==4 then add(8,76,true) add(9,79,true) end
 tick(1.2)
 if k==1 then assert(sum()==(path==1 and 30 or 40))
 elseif k==2 then assert(sum()==(path==1 and 36 or 40))
 elseif k==3 then
  assert(y.health.hp==58 and u.health.hp==(path==1 and 62 or 50) and sum()==(path==1 and 0 or 24))
 else
  assert(sum()==0 and s.mine)
  if path==2 then e.pos.x=230 end
  tick(2.4)
  assert(sum()==(path==1 and 80 or 16))
 end
 tick(7) tick(8.3) tick(13) tick(14.2)
 assert(s.hits==3)
 if k==1 then assert(y.health.hp==58)
 elseif k==2 then assert(sum()==(path==1 and 144 or 132))
 elseif k==3 then assert(y.health.hp+u.health.hp==(path==1 and 204 or 168))
 else assert(s.mine and not s.mine.echo) local v=sum() tick(15.4) assert(sum()>v and not s.mine) end
 local id=s.unit.id s.unit.health.dead=true
 tick(16) assert(not s.unit)
 tick(17) assert(not s.unit)
 st.wave_group_number=2 tick(18) assert(s.unit.id~=id and s.veteran and s.path==path+1)
end end
local n=0 for _ in pairs(seen) do n=n+1 end assert(n==16)
-- Exercise the ordinary C menu and order spending. Closing does not award free points.
reset()
R.pack.grimoire={key=function()end}
R.pack.company={offers=function()return{}end}
R.pack.workshop={key=function()end}
R.pack.talents={offers=function()return{}end}
R.pack.arsenal.offers=function()return{}end
love.keyboard={isDown=function() return false end}
for _,k in ipairs({"с","1","c","2","c","1"}) do assert(R.pack.ui.key(R,game,k,false)) end
assert(s.kind==1 and s.path==3 and s.veteran and R.ui.points==1 and not R.ui.open)
local function ambush(k)
 reset()
 local first=add(1,10,true)
 first.vis.flags=bit.bor(F_ENEMY,F_BOSS)
 add(2,20,true).vis.flags=bit.bor(F_ENEMY,F_FLYING)
 local e=add(3,40,true) e.enemy.blockers=k==5 and {} or {9}
 local a=add(9,60,false,100)
 local b=k~=3 and add(10,65,false,100)
 s.wave=1 s.offer=k s.opened=0
 tick(.25)
 assert(s.elite and s.elite.e==e)
 tick(1.4) assert(s.elite.pos and sum()==0)
 return e,a,b
end
for k=1,6 do
 for case=1,4 do
  local e,a,b=ambush(k)
  if case==2 then a.pos.x=500 if b then b.pos.x=500 end
  elseif case==3 then e.unit.is_stunned=true
  elseif case==4 then
   if k==2 then e.enemy.blockers={}
   elseif k==3 then add(15,62,false,100)
   elseif k==4 then b.pos.x=500
   elseif k==5 then e.enemy.blockers={1}
   else e.health.dead=true end
  end
  tick(3.2)
  if case==1 then
   assert(sum()>0,"effect "..k)
   local damage=sum() tick(4.4)
   assert(sum()==damage*(k==6 and 2 or 1))
  else assert(sum()==0,"counter "..k.."/"..case) end
 end
end
reset()
st.paused=true
assert(not B.offers(R,game)[1].take())
st.paused=false st.game_outcome="victory"
assert(not B.offers(R,game)[1].take())
reset() st.level_mode=2 B.start(R,game) assert(not R.banners)
for _,host in ipairs({1,2,3,4}) do
 reset() s.tier=host
 local count=0 for w=1,12 do if B.schedule(s,w) then count=count+1 end end
 assert(count==({3,4,4,5})[host])
end
return "PASS 16 order cards, 8 complete paths, C menu, 6 threats x 4 outcomes, 4 difficulties, battle reset"
'''
print(run(Path(sys.argv[1]),src))
