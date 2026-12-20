-- Read-only view model for the debug tile simulation panel (UI draws, this module formats).
local World=require 'HN/World'
local TileSim=require 'HN/Behavior/TileSim'
local TileDebug={}
TileDebug.KIND_SHORT={downtown='DT',residential='RES',industrial='IND',commercial='COM',farm='FRM',
 rural='RUR',forest='FOR',road='RD',highway='HWY',special='SPC',inaccessible='X'}
local function fmt(v) return tostring(math.floor((v or 0)+0.5)) end
local function coords(id)
 local x,y=tostring(id or ''):match('^(-?%d+):(-?%d+)$')
 return tonumber(x),tonumber(y)
end
-- Green (safe) → yellow → red (dangerous).
function TileDebug.dangerColor(danger)
 local d=math.max(0,math.min(100,danger or 0))/100
 if d<0.5 then return d*2,0.75,0.2 end
 return 1,0.75*(1-(d-0.5)*2),0.2
end
local function npcsByUUID(npcs)
 local out={}
 for _,n in pairs(npcs or {}) do if n.uuid then out[n.uuid]=n end end
 return out
end
function TileDebug.npcsInTile(world,npcs,tileID)
 local list={}
 local tile=world and world.tiles[tileID]
 local byUUID=npcsByUUID(npcs)
 for uuid in pairs(tile and tile.npcs or {}) do
  if byUUID[uuid] then list[#list+1]=byUUID[uuid] end
 end
 -- Dead NPCs are no longer listed in tile.npcs after leaving; show them by death tile too.
 for _,n in pairs(npcs or {}) do
  if n.dead and n.death and n.death.tileID==tileID and not (tile and tile.npcs[n.uuid]) then list[#list+1]=n end
 end
 table.sort(list,function(a,b)
  if (a.dead and true or false)~=(b.dead and true or false) then return not a.dead end
  return tostring(a.name)<tostring(b.name)
 end)
 return list
end
-- Cells around (cx,cy); realSim = player tile or one of its 8 neighbours (§1.3).
function TileDebug.grid(world,npcs,cx,cy,radius,playerTileID)
 local px,py=coords(playerTileID)
 local rows={}
 for dy=-radius,radius do
  local row={}
  for dx=-radius,radius do
   local x,y=cx+dx,cy+dy
   local id=World.id(x,y)
   local tile=world and world.tiles[id]
   local alive,dead,full=0,0,0
   for _,n in ipairs(tile and TileDebug.npcsInTile(world,npcs,id) or {}) do
    if n.dead then dead=dead+1 else alive=alive+1; if n.mode=='full' then full=full+1 end end
   end
   local groups=0
   for _ in pairs(tile and tile.groups or {}) do groups=groups+1 end
   row[#row+1]={id=id,x=x,y=y,tile=tile,known=tile~=nil,
    kind=tile and tile.kind,short=tile and (TileDebug.KIND_SHORT[tile.kind] or tile.kind) or '?',
    danger=tile and tile.zombieDanger or 0,npcs=alive,full=full,dead=dead,groups=groups,
    isPlayer=id==playerTileID,
    realSim=px~=nil and math.max(math.abs(x-px),math.abs(y-py))<=1}
  end
  rows[#rows+1]=row
 end
 return rows
end
function TileDebug.summary(world,npcs)
 local s={tiles=0,abstract=0,full=0,materializing=0,suspended=0,dead=0,groups=0}
 for _ in pairs(world and world.tiles or {}) do s.tiles=s.tiles+1 end
 for _ in pairs(world and world.groups or {}) do s.groups=s.groups+1 end
 for _,n in pairs(npcs or {}) do
  if n.dead then s.dead=s.dead+1
  elseif s[n.mode or 'full']~=nil then s[n.mode or 'full']=s[n.mode or 'full']+1 end
 end
 local st=TileSim.stats or {}
 return s,('Tiles '..s.tiles..' | abstract '..s.abstract..' | real '..s.full..' | spawning '..s.materializing
  ..' | suspended '..s.suspended..' | dead '..s.dead..' | groups '..s.groups
  ..' | last tick '..(st.hour and string.format('%.2fh (+%.0f min, %d stepped)',st.hour,(st.elapsed or 0)*60,st.changed or 0) or 'never'))
end
function TileDebug.tileLines(world,npcs,tileID)
 local tile=world and world.tiles[tileID]
 if not tile then return {'Tile '..tostring(tileID)..': not generated yet'} end
 local r=tile.resources or {}
 local groups={}
 for id in pairs(tile.groups or {}) do groups[#groups+1]=id end
 table.sort(groups)
 return {
  'Tile '..tile.id..' | '..tostring(tile.kind)..(tile.city and (' | '..tile.city) or '')..' | faction '..tostring(tile.faction),
  'Zombie danger '..fmt(tile.zombieDanger)..(tile.baseDanger and (' (base '..fmt(tile.baseDanger)..')') or '')
   ..' | level '..tostring(tile.dangerLevel)..' | buildings '..fmt(tile.buildings)..' | vehicles '..fmt(tile.vehicles),
  'Food '..fmt(r.food)..' | water '..fmt(r.water)..' | medical '..fmt(r.medical)..' | melee '..fmt(r.melee)
   ..' | guns '..fmt(r.firearms)..' | ammo '..fmt(r.ammo)..' | tools '..fmt(r.tools),
  'Groups: '..(#groups>0 and table.concat(groups,', ') or 'none')..' | last update '
   ..string.format('%.2fh',tile.lastHour or 0)..(tile.populationRolled and '' or ' | population not rolled'),
 }
end
function TileDebug.npcLine(n)
 local b=n.behavior or {}
 local a=n.abstract or {}
 local needs=n.needs or {}
 local state=n.dead and 'DEAD' or (n.mode=='full' and 'REAL' or tostring(n.mode or '?'))
 local activity=n.mode=='abstract' and (a.state or b.activity) or b.activity
 return tostring(n.name)..' ['..state..'] '..tostring(b.state or '?')..'/'..tostring(activity or '?')
  ..' | hp '..fmt((n.health or 1)*100)..'% | food '..fmt(needs.food)..' hyd '..fmt(needs.hydration)
  ..' en '..fmt(needs.energy)
end
function TileDebug.npcDetail(n)
 local b=n.behavior or {}
 local a=n.abstract or {}
 local function task(t)
  if not t then return 'none' end
  return tostring(t.type)..' ('..tostring(t.status)..', by '..tostring(t.issuer)
   ..(t.cancelReason and (', '..t.cancelReason) or '')..')'
 end
 local lines={
  TileDebug.npcLine(n),
  'Carried: food '..fmt(a.food)..' water '..fmt(a.water)..' medical '..fmt(a.medical)
   ..' melee '..fmt(a.melee)..' guns '..fmt(a.firearms)..' ammo '..fmt(a.ammo),
  'Travel: '..(a.destination and (tostring(a.destination)..' '..fmt((a.travelProgress or 0)*100)..'%') or 'none')
   ..(a.hiddenUntil and string.format(' | hidden until %.2fh',a.hiddenUntil) or '')
   ..' | sim clock '..string.format('%.2fh',n.lastSimHour or 0),
  'Main: '..task(b.mainTask)..' | Memory: '..task(b.memoryTask),
  'Group '..tostring(n.groupID or 'none')..(n.groupRole and (' as '..n.groupRole) or '')
   ..' | fear '..fmt(n.emotions and n.emotions.fear)..' | pain '..fmt(n.needs and n.needs.pain),
 }
 if a.lastFight then
  lines[#lines+1]=string.format('Last fight: %s at %.2fh',tostring(a.lastFight.result),a.lastFight.hour or 0)
 end
 if n.death then
  lines[#lines+1]=string.format('Died at %.2fh in %s (%s)%s',n.death.hour or 0,tostring(n.death.tileID),
   tostring(n.death.cause),n.death.remainsPlaced and ', remains placed' or '')
 end
 if n.abstractError then lines[#lines+1]='Error: '..tostring(n.abstractError) end
 return lines
end
-- Newest first; filter={tileID=,uuid=}.
function TileDebug.eventLines(filter,limit,now)
 filter=filter or {}
 local out={}
 local events=TileSim.events
 for i=#events,1,-1 do
  local e=events[i]
  if (not filter.tileID or e.tileID==filter.tileID) and (not filter.uuid or e.uuid==filter.uuid) then
   local age=now and math.floor(((now-(e.hour or 0))*60)+0.5)
   out[#out+1]=(age and ('-'..age..'m ') or string.format('%.2fh ',e.hour or 0))
    ..'['..tostring(e.kind)..'] '..tostring(e.name or '?')..' @'..tostring(e.tileID)..': '..tostring(e.text)
   if #out>=(limit or 10) then break end
  end
 end
 return out
end
-- Debug fast-forward: rewinds abstract clocks so the next World.step simulates `hours` extra.
function TileDebug.fastForward(world,npcs,hours,now)
 hours=math.max(0,hours or 1)
 for _,n in pairs(npcs or {}) do
  if n.mode=='abstract' and not n.dead then n.lastSimHour=(n.lastSimHour or now)-hours end
 end
 world.lastTickHour=math.min(world.lastTickHour or now,now)-hours
 local changed=World.step(world,npcs,now)
 TileSim.note(nil,now,'debug','fast-forward +'..hours..'h ('..changed..' NPCs stepped)','world')
 return changed
end
return TileDebug
