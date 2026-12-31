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
