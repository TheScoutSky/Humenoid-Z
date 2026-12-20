local C=require 'HN/Config'
local Profile=require 'HN/Profile'
local Core=require 'HN/Core'
local Identity=require 'HN/Identity'
local TileSim=require 'HN/Behavior/TileSim'
local B=require 'HN/BehaviorConfig'
local World={}
-- Concept tile kinds (§1.2) with legacy aliases (urban→downtown).
local kinds={}
for name,model in pairs(B.behavior.tileKinds) do
 kinds[name]={
  chance=model.chance,max=model.max,
  food=model.food,water=model.water,medical=model.medical,
  buildings=model.buildings or 0,vehicles=model.vehicles or 0,zombies=model.zombies or 20,
 }
end
kinds.urban=kinds.downtown -- save / test compatibility
World.kinds=kinds
local KIND_ROLL={
 {0.10,'downtown'},{0.28,'residential'},{0.40,'industrial'},{0.52,'commercial'},
 {0.62,'farm'},{0.72,'rural'},{0.82,'forest'},{0.90,'road'},{0.96,'highway'},{1.0,'special'},
}
local function rollKind(random)
 local roll=random()
 for _,entry in ipairs(KIND_ROLL) do
  if roll<entry[1] then return entry[2] end
 end
 return 'rural'
end
local function urbanization(kind)
 if kind=='downtown' or kind=='urban' then return 90 end
 if kind=='residential' then return 65 end
 if kind=='commercial' then return 70 end
 if kind=='industrial' then return 55 end
 if kind=='special' then return 40 end
 if kind=='farm' then return 18 end
 if kind=='road' or kind=='highway' then return 10 end
 if kind=='rural' then return 8 end
 return 2
end
function World.coordinates(x,y) return math.floor(x/C.tileSize),math.floor(y/C.tileSize) end
function World.id(tx,ty) return tostring(tx)..':'..tostring(ty) end
function World.new(seed,hour) return {version=1,seed=tostring(seed),tiles={},groups={},lastTickHour=hour or 0,initialized=false} end
function World.verify(world)
 assert(type(world)=='table' and world.version==1 and type(world.seed)=='string'
  and type(world.tiles)=='table' and type(world.lastTickHour)=='number','World record')
 world.groups=world.groups or {}
 assert(type(world.groups)=='table','World groups')
 for id,group in pairs(world.groups) do
  assert(type(id)=='string' and type(group)=='table' and type(group.name)=='string'
   and type(group.members)=='table','Group record')
 end
 for id,tile in pairs(world.tiles) do
  assert(type(id)=='string' and type(tile)=='table' and tile.id==id
   and type(tile.npcs)=='table' and type(tile.resources)=='table'
   and type(tile.x)=='number' and type(tile.y)=='number','Tile record')
  -- Normalize legacy urban tiles.
  if tile.kind=='urban' then tile.kind='downtown' end
  for _,amount in pairs(tile.resources) do
   assert(type(amount)=='number' and amount>=0 and amount<100000,'Tile resources')
  end
 end
 return world
end
function World.joinPlayerGroup(world,n,playerID,hour)
 world.groups=world.groups or {}
 local id='player:'..playerID
 if n.groupID and n.groupID~=id then
  local old=world.groups[n.groupID]
  if old and old.kind=='player' then return false,'Already belongs to another player group.' end
  if old then
   old.members[n.uuid]=nil
   if old.leader==n.uuid then
    old.leader=nil; for member in pairs(old.members) do old.leader=member; break end
   end
  end
 end
 local group=world.groups[id]
 if not group then
  group={id=id,name='Survivor group',leader=playerID,kind='player',createdHour=hour,members={}}
  world.groups[id]=group
 end
 group.members[n.uuid]=true; n.groupID=id; n.faction=id
 return true,group
end
function World.leaveGroup(world,n)
 if not world or not world.groups or not n.groupID then return false end
 local group=world.groups[n.groupID]
 if group then
  group.members[n.uuid]=nil
  if group.leader==n.uuid then
   group.leader=nil
   for member in pairs(group.members) do group.leader=member; break end
  end
 end
 n.groupID=false; n.faction='independent'
 return true
end
function World.neighborsOf(tx,ty)
 return {
  World.id(tx+1,ty),World.id(tx-1,ty),World.id(tx,ty+1),World.id(tx,ty-1),
  World.id(tx+1,ty+1),World.id(tx+1,ty-1),World.id(tx-1,ty+1),World.id(tx-1,ty-1),
 }
end
function World.isPlayerSimulated(world,tx,ty,playerTiles)
 -- Real sim when this tile or any neighbor is a player tile (§1.3).
 if not playerTiles then return false end
 local id=World.id(tx,ty)
 if playerTiles[id] then return true end
 for _,nid in ipairs(World.neighborsOf(tx,ty)) do
  if playerTiles[nid] then return true end
 end
 return false
end
function World.ensure(world,tx,ty,kind,hour)
 local id=World.id(tx,ty); if world.tiles[id] then
  local existing=world.tiles[id]
  if existing.kind=='urban' then existing.kind='downtown' end
  return existing
 end
 local random=Profile.rng(world.seed..':tile:'..id)
 kind=kind or rollKind(random)
 if kind=='urban' then kind='downtown' end
 assert(kinds[kind],'unknown tile kind: '..tostring(kind))
 local model=kinds[kind]
 local danger=model.zombies and math.floor(random()*math.min(100,model.zombies+20)) or math.floor(random()*71)
 local tile={
  id=id,x=tx,y=ty,kind=kind,
  city=(kind=='downtown' or kind=='residential' or kind=='commercial') and 'nearby town' or nil,
  urbanization=urbanization(kind),
  zombieDanger=danger,
  buildings=model.buildings or 0,
  vehicles=model.vehicles or 0,
  resources={
   food=model.food,water=model.water,medical=model.medical,
   melee=kind=='downtown' and 4 or 3,
   firearms=(kind=='downtown' or kind=='industrial') and 2 or 0,
   ammo=(kind=='downtown' or kind=='industrial') and 6 or 0,
   clothing=8,tools=5,vehicleParts=model.vehicles or 0,other=4,
  },
  shelters=(kind=='forest' or kind=='rural') and 0 or (kind=='farm' and 1 or 3),
  faction='independent',npcs={},groups={},
  neighbors=World.neighborsOf(tx,ty),
  populationRolled=false,lastHour=hour or 0,dangerLevel=math.floor(danger/20),
 }
 world.tiles[id]=tile; return tile
end
function World.place(world,n,tile)
 if n.tileID and world.tiles[n.tileID] then world.tiles[n.tileID].npcs[n.uuid]=nil end
 tile.npcs[n.uuid]=true; n.tileID=tile.id
end
function World.populate(world,npcs,cx,cy,radius,hour,allocate)
 local created=0; local total=0
 for _ in pairs(npcs) do total=total+1 end
 if total>=C.maximumAbstractNPCs then return 0 end
 for dx=-radius,radius do for dy=-radius,radius do
  local tile=World.ensure(world,cx+dx,cy+dy,nil,hour)
  if not tile.populationRolled then
   tile.populationRolled=true
   local random=Profile.rng(world.seed..':population:'..tile.id)
   local rule=kinds[tile.kind] or kinds.rural
   if random()<rule.chance then
    local count=1+math.floor(random()*rule.max)
    local groupID=count>=2 and random()<0.55 and 'local:'..tile.id or nil
    if groupID then
     world.groups=world.groups or {}
     world.groups[groupID]={id=groupID,name='Local survivors',kind='npc',
      createdHour=hour,leader=nil,members={}}
     tile.groups[groupID]=true
    end
    for _=1,count do
     if total<C.maximumAbstractNPCs then
      local id=allocate()
      local n=Core.new(id,nil,hour,nil,Profile.rng(world.seed..':npc:'..id))
      n.uuid=Identity.uuid(world.seed..':'..id)
      n.mode='abstract'
      n.abstract={food=1,water=1,medical=0,travelProgress=0,state='Wandering'}
      require('HN/Behavior').boot(n)
      if groupID then
       n.groupID=groupID; n.faction=groupID
       local group=world.groups[groupID]
       group.leader=group.leader or n.uuid; group.members[n.uuid]=true
      end
      World.place(world,n,tile); npcs[id]=n; total=total+1; created=created+1
     end
    end
   end
  end
 end end
 world.initialized=true; return created
end
function World.loot(world,n,tile,category,amount)
 local available=tile.resources[category] or 0
 local taken=math.min(available,math.max(0,amount))
 tile.resources[category]=available-taken
 n.abstract[category]=(n.abstract[category] or 0)+taken
 return taken
end
function World.encounter(world,a,b,tile,hour,roll)
 if a.dead or b.dead or a.mode~='abstract' or b.mode~='abstract' then return nil end
 if hour-(a.lastAbstractEncounter or -100)<6 or hour-(b.lastAbstractEncounter or -100)<6 then return nil end
 a.lastAbstractEncounter=hour; b.lastAbstractEncounter=hour
 local hostile=(not a.groupID or a.groupID~=b.groupID)
  and ((a.traits.aggression or 0)+(b.traits.aggression or 0)>40) and roll<0.45
 if hostile then
  local thief,victim=a,b
  if (b.traits.greed or 0)>(a.traits.greed or 0) then thief,victim=b,a end
  if (victim.abstract.food or 0)>0 then
   victim.abstract.food=victim.abstract.food-1; thief.abstract.food=(thief.abstract.food or 0)+1
  end
  victim.health=math.max(0,(victim.health or 1)-0.08)
  victim.needs.pain=math.min(100,victim.needs.pain+8)
  Core.meet(victim,thief,hour,-8)
  Core.remember(victim,thief.name..' attacked me in '..tile.kind..'.',hour,8,'attack','I was attacked.',thief.uuid)
  if victim.health==0 then victim.dead=true end
  return 'conflict'
 end
 Core.meet(a,b,hour,1)
 Core.meet(b,a,hour,1)
 Core.remember(a,'I met '..b.name..' in '..tile.kind..'.',hour,3,'encounter','I met another survivor.',b.uuid)
 Core.remember(b,'I met '..a.name..' in '..tile.kind..'.',hour,3,'encounter','I met another survivor.',a.uuid)
 if roll>0.75 and (a.abstract.food or 0)>1 then
  a.abstract.food=a.abstract.food-1; b.abstract.food=(b.abstract.food or 0)+1
 end
 if roll>=0.4 and roll<0.75 and World.formGroup(world,a,b,tile,hour) then return 'group' end
 return 'meeting'
end
-- §3.7: two lone survivors that trust each other (met repeatedly, not hostile) form a group with a leader.
World.GROUP_MEETINGS=3
function World.formGroup(world,a,b,tile,hour)
 if a.groupID or b.groupID then return false end
 local ab,ba=Core.relation(a,b.id),Core.relation(b,a.id)
 if (ab.familiarity or 0)<World.GROUP_MEETINGS or (ba.familiarity or 0)<World.GROUP_MEETINGS
     or (ab.affinity or 0)<1 or (ba.affinity or 0)<1 then return false end
 local Group=require 'HN/Behavior/Group'
 world.groups=world.groups or {}
 local id='npc:'..tile.id..':'..tostring(a.uuid):sub(1,8)..':'..math.floor(hour)
 local leader=Group.pickLeader({a,b})
 world.groups[id]={id=id,name='Survivor pair',kind='npc',createdHour=hour,leader=leader.uuid,members={}}
 for _,m in ipairs({a,b}) do
  world.groups[id].members[m.uuid]=true; m.groupID=id; m.faction=id
 end
 tile.groups[id]=true
 Group.assignRoles({a,b})
 TileSim.note(a,hour,'group','formed '..id..' with '..tostring(b.name),tile.id)
 Core.remember(a,'I formed a group with '..b.name..'.',hour,6,'group','I formed a group.',b.uuid)
 Core.remember(b,'I formed a group with '..a.name..'.',hour,6,'group','I formed a group.',a.uuid)
 return true
end
function World.step(world,npcs,hour)
 if hour<world.lastTickHour then return 0 end
 if hour-world.lastTickHour+0.000001<C.tileTickHours then return 0 end
 local changed=0
 local abstract,suspended,dead=0,0,0
 for _,n in pairs(npcs) do
  local ok,result=pcall(TileSim.stepNPC,world,n,hour,World.place,World.loot)
  if ok then changed=changed+(result or 0)
  elseif not n.abstractError then
   n.abstractError='NPC abstract simulation paused'; n.mode='suspended'
   TileSim.note(n,hour,'error','abstract simulation paused')
  end
  if n.dead then dead=dead+1
  elseif n.mode=='abstract' then abstract=abstract+1
  elseif n.mode=='suspended' then suspended=suspended+1 end
 end
 TileSim.stats={hour=hour,changed=changed,abstract=abstract,suspended=suspended,dead=dead,
  elapsed=hour-world.lastTickHour}
 local byUUID={}
 for _,n in pairs(npcs) do byUUID[n.uuid]=n end
 for _,tile in pairs(world.tiles) do
  local slot=math.floor(hour/6)
  if tile.encounterSlot~=slot then
   tile.encounterSlot=slot
   local ids={}; for uuid in pairs(tile.npcs) do ids[#ids+1]=uuid end
   table.sort(ids)
   for i=1,#ids-1 do
    local a,b=byUUID[ids[i]],byUUID[ids[i+1]]
    if a and b and a.mode=='abstract' and b.mode=='abstract' then
     local roll=Profile.rng(world.seed..':encounter:'..tile.id..':'..ids[i]..':'..ids[i+1]..':'..slot)()
     if roll<0.15 then
      local ok,result=pcall(World.encounter,world,a,b,tile,hour,roll/0.15)
      if not ok then tile.encounterError=true
      elseif result then TileSim.note(a,hour,'encounter',result..' with '..tostring(b.name),tile.id) end
     end
    end
   end
  end
 end
 world.lastTickHour=hour; return changed
end
return World
