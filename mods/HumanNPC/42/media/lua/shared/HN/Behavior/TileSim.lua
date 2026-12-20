-- Abstract tile simulation (NPC Behavior §3).
local C=require 'HN/Config'
local Profile=require 'HN/Profile'
local Core=require 'HN/Core'
local States=require 'HN/Behavior/States'
local Needs=require 'HN/Behavior/Needs'
local Activities=require 'HN/Behavior/Activities'
local TileSim={}
-- §3.14: long gaps are caught up in a few summarized chunks instead of one step per tick.
TileSim.CATCHUP_CHUNK_HOURS=6
TileSim.CATCHUP_MAX_CHUNKS=8
-- Session-only event log for the debug tile view; never persisted.
TileSim.MAX_EVENTS=120
TileSim.events={}
TileSim.stats={}
function TileSim.note(n,hour,kind,text,tileID)
 local events=TileSim.events
 events[#events+1]={hour=hour or 0,kind=kind,uuid=n and n.uuid,name=n and n.name,
  tileID=tileID or (n and n.tileID),text=text}
 while #events>TileSim.MAX_EVENTS do table.remove(events,1) end
end
local function moveTo(world,n,target,placeFn,hour,why)
 local from=n.tileID
 placeFn(world,n,target)
 TileSim.note(n,hour,'move',(why or 'travelled')..' '..tostring(from)..' -> '..tostring(target.id),target.id)
end
local function chance(world,n,tick,salt)
 return Profile.rng(world.seed..':'..n.uuid..':'..tostring(tick)..':'..salt)()
end
local function tileCoords(id)
 local x,y=tostring(id or ''):match('^(-?%d+):(-?%d+)$')
 return tonumber(x),tonumber(y)
end
local function tileDistance(a,b)
 local ax,ay=tileCoords(a); local bx,by=tileCoords(b)
 if not ax or not bx then return nil end
 return math.max(math.abs(ax-bx),math.abs(ay-by))
end
local function neighborTiles(world,tile,hour)
 local list={}
 for _,id in ipairs(tile.neighbors or {}) do
  local x,y=tileCoords(id)
  if x then
   local W=require 'HN/World'
   list[#list+1]=W.ensure(world,x,y,nil,hour)
  end
 end
 return list
end
local function supplies(tile)
 local r=tile.resources or {}
 return (r.food or 0)+(r.water or 0)+(r.medical or 0)
end
-- Target tile of the current task: explicit tileID, or the player tile while following.
function TileSim.taskTile(world,n)
 local b=n.behavior
 local task=b and b.mainTask
 if not task then return nil end
 if task.type=='Following' then return world.playerTileID end
 return task.tileID
end
function TileSim.pickDestination(world,tile,n,tick)
 local best,bestScore=tile,-1e9
 local hour=tick*C.tileTickHours
 local goal=TileSim.taskTile(world,n)
 local goalDist=goal and tileDistance(tile.id,goal)
 for _,candidate in ipairs(neighborTiles(world,tile,hour)) do
  local score=(candidate.urbanization or 0)-(candidate.zombieDanger or 0)*0.7
  if candidate.faction and n.faction and candidate.faction==n.faction then score=score+15 end
  if n.hostileFactions and candidate.faction and n.hostileFactions[candidate.faction] then score=score-40 end
  if n.groupID and candidate.groups and candidate.groups[n.groupID] then score=score+20 end
  Needs.ensure(n)
  if Needs.level(n,'hunger')>55 then
   score=score+(candidate.resources and candidate.resources.food or 0)
  end
  if Needs.level(n,'thirst')>55 then
   score=score+(candidate.resources and candidate.resources.water or 0)
  end
  -- Fully looted tiles are avoided (§3.4).
  if supplies(candidate)<3 then score=score-25 end
  if candidate.id==goal then score=score+60
  elseif goalDist then
   local d=tileDistance(candidate.id,goal)
   if d and d<goalDist then score=score+40 end
  end
  -- Frightened or injured NPCs prefer remote tiles (§2.2.1).
  if (n.emotions and n.emotions.fear or 0)>=35 or (n.health or 1)<0.5 then
   score=score-(candidate.urbanization or 0)*0.8+(candidate.kind=='forest' and 15 or 0)
  end
  if candidate.kind=='inaccessible' then score=-1e9 end
  if score>bestScore then best,bestScore=candidate,score end
 end
 return best
end
function TileSim.pickActivity(world,n,tile,hour)
 States.ensure(n)
 Needs.ensure(n)
 local a=n.abstract or {}
 if a.hiddenUntil and hour<a.hiddenUntil then return 'Hiding',n.behavior end
 local danger=tile.zombieDanger or 0
 local observation={count=danger>55 and 3 or danger>30 and 1 or 0,
  nearest=danger>55 and 4 or 12,escape=true,triggered=danger>55,
  have={food=(a.food or 0)>0,water=(a.water or 0)>0,medical=(a.medical or 0)>0}}
 local b=States.evaluate(n,observation,hour)
 if b.state=='Fleeing' then return 'Fleeing',b end
 if b.state=='Danger' then return 'Fighting',b end
 local urgent=Needs.urgent(n,observation.have)
 if urgent then return urgent,b end
 if Needs.level(n,'hunger')>55 and (tile.resources.food or 0)>0 then return 'Looting',b end
 if Needs.level(n,'thirst')>50 and (tile.resources.water or 0)>0 then return 'Looting',b end
 if Needs.level(n,'fatigue')>70 then return 'Sleeping',b end
 if (n.health or 1)<0.6 and (a.medical or 0)>0 then return 'Healing',b end
 local task=b.mainTask
 if task and task.type=='Following' then
  return world.playerTileID and world.playerTileID~=tile.id and 'Traveling' or 'Waiting',b
 end
 if task and Activities.allowed(b.state,task.type) then return task.type,b end
 if a.destination and a.destination~=tile.id then return 'Traveling',b end
 return 'Wandering',b
end
local function remember(n,text,hour,weight,kind)
 pcall(Core.remember,n,text,hour,weight,kind,text)
end
local function die(world,n,tile,hour,cause,lost)
 n.dead=true
 n.health=0
 n.abstract.state='dead'
 n.death={hour=hour,tileID=tile.id,cause=cause,lost=lost or {}}
 TileSim.note(n,hour,'death','died ('..tostring(cause)..')',tile.id)
 local W=require 'HN/World'; W.leaveGroup(world,n)
end
-- Abstract combat (§3.8): no animation, only a weighted outcome from strength vs. tile danger.
function TileSim.resolveFight(world,n,tile,hour,roll,placeFn,tick)
 local a=n.abstract
 local skills=(n.profile and n.profile.skills) or {}
 local t=n.traits or {}
 local power=(skills.combat or 1)*6+(n.health or 1)*30+(t.courage or 0)/5-(n.emotions and n.emotions.fear or 0)/4
 if (a.melee or 0)>0 then power=power+10 end
 local gun=(a.firearms or 0)>0 and (a.ammo or 0)>0
 if gun then power=power+15 end
 if n.groupID then power=power+8 end
 local threat=(tile.zombieDanger or 0)*0.6+(tile.kind=='downtown' and 8 or 0)
 local margin=power-threat+(roll-0.5)*40
 local result
 if gun then
  a.ammo=math.max(0,(a.ammo or 0)-2)
  tile.zombieDanger=math.min(100,(tile.zombieDanger or 0)+6)
 end
 if (a.melee or 0)>0 and roll<0.15 then a.melee=a.melee-1 end
 if margin>=15 then
  result='won'
  tile.zombieDanger=math.max(0,(tile.zombieDanger or 0)-8)
  remember(n,'I fought off zombies in '..tostring(tile.kind)..'.',hour,4,'fight')
 elseif margin>=0 then
  result='injured'
  tile.zombieDanger=math.max(0,(tile.zombieDanger or 0)-4)
  n.health=math.max(0,(n.health or 1)-0.1)
  n.needs.pain=math.min(100,(n.needs.pain or 0)+10)
 elseif margin>=-15 then
  result='fled'
  n.health=math.max(0,(n.health or 1)-0.05)
  local target=TileSim.pickDestination(world,tile,n,tick)
  if target.id~=tile.id then moveTo(world,n,target,placeFn,hour,'fled') end
  remember(n,'I had to flee from '..tostring(tile.kind)..'.',hour,5,'flee')
 elseif margin>=-30 then
  result='hid'
  a.hiddenUntil=hour+2
  remember(n,'I hid from the dead in '..tostring(tile.kind)..'.',hour,4,'hide')
 else
  result='overrun'
  n.health=math.max(0,(n.health or 1)-0.35)
  n.needs.pain=math.min(100,(n.needs.pain or 0)+30)
  if roll<0.2 and (a.food or 0)>0 then a.food=a.food-1 end
 end
 if n.groupID and margin<-15 and roll<0.3 then
  local W=require 'HN/World'; W.leaveGroup(world,n)
  remember(n,'I was separated from my group.',hour,6,'group')
  result=result..'+separated'
 end
 TileSim.note(n,hour,'fight',result..' (danger '..math.floor(tile.zombieDanger or 0)..')',tile.id)
 if (n.health or 1)<=0 then die(world,n,tile,hour,'zombies',{food=a.food,water=a.water}) end
 a.lastFight={hour=hour,result=result}
 return result
end
-- Tile zombie danger drifts (§3.9): long quiet lowers it, NPC noise raises it.
local function driftDanger(tile,hour,elapsed)
 local base=tile.baseDanger or tile.zombieDanger or 0
 tile.baseDanger=base
 local quiet=hour-(tile.lastNoiseHour or tile.lastHour or hour)
 if quiet>=6 and (tile.zombieDanger or 0)>base*0.6 then
  tile.zombieDanger=math.max(math.floor(base*0.6),(tile.zombieDanger or 0)-elapsed*0.5)
 end
end
local function stepOnce(world,n,tile,elapsed,placeFn,lootFn)
 Core.decay(n,n.lastSimHour)
 Needs.ensure(n)
 -- Dual-write legacy + concept need keys.
 n.needs.food=math.min(100,(n.needs.food or 0)+elapsed*2)
 n.needs.hunger=n.needs.food
 n.needs.hydration=math.max(0,(n.needs.hydration or 100)-elapsed*2.8)
 n.needs.thirst=100-n.needs.hydration
 n.needs.energy=math.max(0,(n.needs.energy or 100)-elapsed*1.4)
 n.needs.fatigue=100-n.needs.energy
 Needs.tick(n,elapsed,{danger=(tile.zombieDanger or 0)>40,night=false})
 local a=n.abstract or {food=0,water=0,medical=0,travelProgress=0}
 n.abstract=a
 local tick=math.floor(n.lastSimHour/C.tileTickHours)
 driftDanger(tile,n.lastSimHour,elapsed)
 -- Consume carried supplies before picking a new tile activity (legacy clock).
 if n.needs.food>55 and (a.food or 0)>0 then
  a.food=a.food-1; n.needs.food=math.max(0,n.needs.food-35); n.needs.hunger=n.needs.food
  a.state='Eating'; States.setActivity(n,'Eating'); return
 end
 if n.needs.hydration<45 and (a.water or 0)>0 then
  a.water=a.water-1; n.needs.hydration=math.min(100,n.needs.hydration+40); n.needs.thirst=100-n.needs.hydration
  a.state='Drinking'; States.setActivity(n,'Drinking'); return
 end
 local activity=TileSim.pickActivity(world,n,tile,n.lastSimHour)
 if a.state~=activity then TileSim.note(n,n.lastSimHour,'activity',tostring(a.state)..' -> '..activity,tile.id) end
 a.state=activity
 if activity~='Fleeing' then States.setActivity(n,activity) end
 if activity=='Eating' and a.food and a.food>0 then
  a.food=a.food-1; n.needs.food=math.max(0,n.needs.food-35); n.needs.hunger=n.needs.food
 elseif activity=='Drinking' and a.water and a.water>0 then
  a.water=a.water-1; n.needs.hydration=math.min(100,n.needs.hydration+40); n.needs.thirst=100-n.needs.hydration
 elseif activity=='Sleeping' or activity=='Resting' then
  n.needs.energy=math.min(100,n.needs.energy+elapsed*12); n.needs.fatigue=100-n.needs.energy
 elseif activity=='Looting' then
  local skill=(n.profile and n.profile.skills and n.profile.skills.looting) or 3
  local found
  if n.needs.hydration<40 and tile.resources.water>0 then found=lootFn(world,n,tile,'water',1)
  elseif n.needs.food>45 and tile.resources.food>0 then
   found=lootFn(world,n,tile,'food',1+math.floor(skill/5))
  elseif tile.resources.medical and tile.resources.medical>0 and ((n.needs.pain or 0)>40 or (a.medical or 0)<1) then
   found=lootFn(world,n,tile,'medical',1)
  elseif (a.melee or 0)<1 and (tile.resources.melee or 0)>0 then found=lootFn(world,n,tile,'melee',1)
  elseif (tile.resources.food or 0)>0 then found=lootFn(world,n,tile,'food',1) end
  if found and found>0 then TileSim.note(n,n.lastSimHour,'loot','found '..found..' supplies',tile.id) end
  if found and found>=2 then remember(n,'I found good supplies in '..tostring(tile.kind)..'.',n.lastSimHour,3,'loot') end
 elseif activity=='Healing' and a.medical and a.medical>0 then
  a.medical=a.medical-1; n.needs.pain=math.max(0,(n.needs.pain or 0)-20)
  n.needs.bleeding=math.max(0,(n.needs.bleeding or 0)-50)
  n.health=math.min(1,(n.health or 1)+0.08)
 elseif activity=='Fighting' then
  tile.lastNoiseHour=n.lastSimHour
  TileSim.resolveFight(world,n,tile,n.lastSimHour,chance(world,n,tick,'fight'),placeFn,tick)
 elseif activity=='Fleeing' then
  States.setActivity(n,'Traveling')
  local target=TileSim.pickDestination(world,tile,n,tick)
  if target.id~=tile.id then
   a.destination=target.id; a.travelProgress=(a.travelProgress or 0)+elapsed*1.4
   if a.travelProgress>=1 then moveTo(world,n,target,placeFn,n.lastSimHour,'fled'); a.travelProgress=a.travelProgress-1; a.destination=nil end
  end
 elseif activity=='Hiding' or activity=='Guarding' or activity=='Waiting' then
  -- Stays inside the current tile (§3.11); hiding still costs a little stress.
  if activity=='Hiding' then n.needs.stress=math.min(100,(n.needs.stress or 0)+elapsed) end
 elseif activity=='Traveling' or activity=='Wandering' or activity=='Patrolling' then
  local target=a.destination and world.tiles[a.destination] or TileSim.pickDestination(world,tile,n,tick)
  if not target or target.id==tile.id then
   target=TileSim.pickDestination(world,tile,n,tick)
   a.destination=target.id
  end
  if target.id~=tile.id and chance(world,n,tick,'travel')<0.55 then
   a.travelProgress=(a.travelProgress or 0)+elapsed
   if a.travelProgress>=1 then moveTo(world,n,target,placeFn,n.lastSimHour,'travelled'); a.travelProgress=a.travelProgress-1; a.destination=nil end
  end
 end
 -- Injuries improve with rest and medicine, worsen with bleeding or when starving (§3.10).
 if (n.needs.bleeding or 0)>=50 then
  n.health=math.max(0,(n.health or 1)-elapsed*0.04)
 elseif (n.health or 1)<1 and (activity=='Sleeping' or activity=='Resting' or activity=='Hiding') then
  n.health=math.min(1,(n.health or 1)+elapsed*0.01)
 end
 if n.needs.hydration==0 or n.needs.food>=100 then
  n.needs.pain=math.min(100,n.needs.pain+elapsed*2)
  n.health=math.max(0,(n.health or 1)-elapsed*0.01)
 end
 if not n.dead and (n.health or 1)<=0 then
  die(world,n,tile,n.lastSimHour,(n.needs.bleeding or 0)>=50 and 'bleeding'
   or ((n.needs.hydration==0 or n.needs.food>=100) and 'starvation' or 'injuries'))
 end
end
function TileSim.stepNPC(world,n,hour,placeFn,lootFn)
 if n.mode~='abstract' or n.dead or not n.tileID then return 0 end
 -- Preserve isolation: missing needs must fail this NPC only (pcall in World.step).
 if type(n.needs)~='table' then error('NPC needs missing') end
 local last=n.lastSimHour or hour
 local steps=math.floor((hour-last)/C.tileTickHours)
 if steps<=0 then return 0 end
 if not world.tiles[n.tileID] then return 0 end
 local total=steps*C.tileTickHours
 local chunk=math.max(C.tileTickHours,TileSim.CATCHUP_CHUNK_HOURS)
 local chunks=math.min(TileSim.CATCHUP_MAX_CHUNKS,math.ceil(total/chunk))
 local each=total/chunks
 for _=1,chunks do
  if n.dead then break end
  local tile=world.tiles[n.tileID]
  if not tile then break end
  n.lastSimHour=n.lastSimHour and n.lastSimHour+each or last+each
  stepOnce(world,n,tile,each,placeFn,lootFn)
  tile.lastHour=n.lastSimHour
 end
 n.lastSimHour=last+total
 return 1
end
return TileSim
