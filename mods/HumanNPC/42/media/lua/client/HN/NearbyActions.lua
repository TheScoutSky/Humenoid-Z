local Rules=require 'HN/Nearby'
local Adapter=require 'HN/Adapter'
local Nav=require 'HN/Navigation'
local LootMemory=require 'HN/Behavior/LootMemory'
local Brain=require 'HN/Behavior/Brain'
local Places=require 'HN/Behavior/Places'
local A={}
function A.attach(H,Core)
 local function hour() return getGameTime():getWorldAgeHours() end
 local function player() return getSpecificPlayer(0) end
 local function square(x,y,z) return getCell():getGridSquare(x,y,z) end
 local function nearbySquares(actor,radius,visit)
  local x,y,z=math.floor(actor:getX()),math.floor(actor:getY()),actor:getZ()
  for d=0,radius do for dx=-d,d do for dy=-d,d do
   if math.max(math.abs(dx),math.abs(dy))==d then
    local sq=square(x+dx,y+dy,z)
    if sq and visit(sq,dx,dy) then return true end
   end
  end end end
 end
 local function roomDoor(sq)
  for d=0,4 do for dx=-d,d do for dy=-d,d do
   if math.max(math.abs(dx),math.abs(dy))==d then
    local near=square(sq:getX()+dx,sq:getY()+dy,sq:getZ())
    local door=near and near.getIsoDoor and near:getIsoDoor()
    if door then return door,near end
   end
  end end end
 end
 local function roomSquare(actor,wantBed)
  local found
  nearbySquares(actor,7,function(sq)
   if not sq.getRoom or not sq:getRoom() or not sq:isFree(false) then return false end
   local objects=sq:getObjects()
   local bed=false
   for i=0,objects:size()-1 do
    local object=objects:get(i)
    local props=object.getProperties and object:getProperties()
    if props and props.has and props:has('BedType') then bed=true end
   end
   if wantBed and not bed then return false end
   if not roomDoor(sq) then return false end
   found=sq; return true
  end)
  return found
 end
 local function closeRoomDoor(actor,sq)
  local door,near=roomDoor(sq)
  if not door then return nil,false end
  if not door:IsOpen() then return nil,true end
  if H.canTouch(actor,near) then Adapter.toggleDoor(actor,door); return nil,not door:IsOpen() end
  local adjacent=AdjacentFreeTileFinder.Find(near,actor)
  if adjacent then
   return Adapter.move(actor,adjacent:getX()+0.5,adjacent:getY()+0.5,adjacent:getZ(),'SneakWalk'),false
  end
  return nil,false
 end
 local function move(actor,n,x,y,z,stop,sneak)
  if actor:getZ()==z and H.distance(actor,{getX=function() return x end,getY=function() return y end,getZ=function() return z end})<=stop then return nil,true end
  return Adapter.move(actor,x,y,z,sneak and 'SneakWalk' or 'Walk'),false
 end
 -- Score and supply kind of an item. Food and water are taken up to the brain's reserve (days of
 -- supply); the brain's loot focus (food/water/medical/weapon) is preferred over other finds.
 local function lootScore(item,counts,n)
  local ok,score,kind=pcall(function()
   local fullType=item:getFullType()
   local days=(n.brain and n.brain.target) or 2
   local fluid=item.getFluidContainer and item:getFluidContainer()
   if counts.water<days*Brain.WATER_PER_DAY and fluid and fluid.getAmount and fluid:getAmount()>0
       and Fluid and Fluid.Water and fluid.contains and fluid:contains(Fluid.Water) then return 100,'water' end
   if counts.food<days*Brain.FOOD_PER_DAY and instanceof(item,'Food') and item:getHungerChange()<0 and not item:isRotten()
       and (not item:isbDangerousUncooked() or item:isCooked()) and item:getPoisonPower()<=0 then
    if item.isFresh and not item:isFresh() and n.needs.food<80 then return 0 end
    return 80+math.min(10,-item:getHungerChange()*10),'food'
   end
   if (fullType=='Base.Bandage' or fullType=='Base.RippedSheets') and counts.bandages<5 then
    return counts.bandages<=2 and 75 or 35,'medical'
   end
   if instanceof(item,'HandWeapon') then
    local quality=Rules.weaponQuality(item)
    if item:isRanged() and (counts.firearms<1 or quality>counts.firearmQuality+8) then return 65+quality/10,'weapon' end
    if not item:isRanged() and (counts.melee<1 or quality>counts.meleeQuality+8) then return 60+quality/10,'weapon' end
   end
   if counts.magazines<2 and counts.magTypes[fullType] then return 45,'weapon' end
   if counts.ammoTypes[fullType] then return 30,'weapon' end
   return 0
  end)
  if not ok or not score or score<=0 then return 0 end
  if n.lootFocus then score=score*(kind==n.lootFocus and 1.5 or 0.7) end
  return score,kind
 end
 local function containerItemCount(container)
  if not container or not container.getItems then return 1 end
  local ok,items=pcall(function() return container:getItems() end)
  if not ok or not items or not items.size then return 1 end
  return math.max(1,items:size())
 end
 local function lootSeconds(count)
  return math.min(14,1.4+count*0.65)
 end
 local function lootAnimTask(seconds,anim)
  return {action='Time',anim=anim or 'Loot',time=math.max(25,math.floor(seconds*45))}
 end
 local function findLoot(actor,n,counts,nearPlayer)
  local best,bestScore
  local h=hour()
  LootMemory.prune(n,h)
  local reachable=not nearPlayer and Nav.scan(actor,Nav.SCAN_RADIUS,n) or nil
  local radius=(require 'HN/Config').lootScanRadius or 7
  local rooms={}
  local seen={}
  nearbySquares(actor,radius,function(sq)
   local info=LootMemory.info(sq)
   local room=info and not info.outdoors and info.roomID
   if room and not rooms[room] then rooms[room]={info=info,useful=false} end
   if LootMemory.isLootedInfo(n,info,h) then return false end
   if nearPlayer and (sq:getZ()~=player():getZ()
       or math.abs(sq:getX()-player():getX())>5 or math.abs(sq:getY()-player():getY())>5) then return false end
   local approach=reachable and Nav.approach(reachable,sq)
   if reachable and not approach then return false end
   local objects=sq:getObjects()
   for oi=0,objects:size()-1 do
    local object=objects:get(oi)
    for ci=0,(object.getContainerCount and object:getContainerCount() or 0)-1 do
     local container=object:getContainerByIndex(ci)
     if container and (not container.isEmpty or not container:isEmpty())
         and not LootMemory.isContainerSearched(n,sq,oi,ci,h) then
      local items=container:getItems()
      for ii=0,items:size()-1 do
       local item=items:get(ii)
       local score,kind=lootScore(item,counts,n)
       if kind then seen[#seen+1]={kind=kind,x=sq:getX(),y=sq:getY(),z=sq:getZ()} end
       if score>0 and not actor:getInventory():hasRoomFor(actor,item) then score=0 end
       if not nearPlayer and Nav.blocked(n,'loot:'..tostring(item:getID())) then score=0 end
       if score>0 and approach then score=score/(1+approach.distance*0.06) end
       if nearPlayer and n.followLootBlocked and (n.followLootBlocked[tostring(item:getID())] or 0)>getTimestampMs()/1000 then score=0 end
       if score>0 and room then rooms[room].useful=true end
       if score>0 and (not bestScore or score>bestScore) then
        bestScore=score
        best={kind='item',x=sq:getX(),y=sq:getY(),z=sq:getZ(),objectIndex=oi,
         containerIndex=ci,itemID=tostring(item:getID()),itemType=item:getFullType(),autonomous=not nearPlayer}
       end
      end
     end
    end
   end
  end)
  -- Other useful finds go into the cognitive map; the brain comes back for them when it needs them.
  for _,spot in ipairs(seen) do
   if not best or spot.x~=best.x or spot.y~=best.y or spot.z~=best.z then
    Places.note(n,spot.kind,spot.x,spot.y,spot.z,h)
   end
  end
  if not nearPlayer then
   -- Rooms fully inside the scan, entered recently or occupied now, without useful supplies count as looted.
   local here=LootMemory.info(actor:getSquare())
   local cx,cy=math.floor(actor:getX()),math.floor(actor:getY())
   for roomID,entry in pairs(rooms) do
    if not entry.useful and ((here and here.roomID==roomID) or LootMemory.entered(n,roomID,h)
        or LootMemory.roomCovered(entry.info,cx,cy,radius)) then
     LootMemory.markInfo(n,entry.info,h)
    end
   end
  end
  return best
 end
 -- After the search animation take the target plus a few other useful items from the same container.
 local function takeUseful(actor,n,container,item)
  if not H.transfer(container,actor:getInventory(),item,actor) then return false,0 end
  local extra=0
  local ok,items=pcall(function() return container:getItems() end)
  if ok and items and items.size then
   for i=items:size()-1,0,-1 do
    if extra>=3 then break end
    local other=items:get(i)
    local counted,counts=pcall(Rules.inventory,actor,Adapter.brain(actor))
    if counted and other and other~=item and actor:getInventory():hasRoomFor(actor,other)
        and lootScore(other,counts,n)>0
        and H.transfer(container,actor:getInventory(),other,actor) then extra=extra+1 end
   end
  end
  return true,extra
 end
 local function lootContainerStep(actor,n,spec,label)
  local container,item,sq=H.resolve(spec)
  if not item or not sq then
   n.nearbyTarget=nil; n.lootSession=nil
   return true,{}
  end
  if not actor:getInventory():hasRoomFor(actor,item) then
   if spec.autonomous then n.navBlocked=n.navBlocked or {}; n.navBlocked['loot:'..spec.itemID]=getTimestampMs()/1000+60 end
   n.nearbyTarget=nil; n.lootSession=nil; n.navPlan=nil
   n.status='Enough to carry; leaving this item'
   return true,{}
  end
  local approach,arrived,anim
  if spec.autonomous then
   n.status='Walking to reachable supplies'
   if not n.lootSession then
    if not n.navPlan or n.navPlan.id~='loot:'..spec.itemID then
     n.navPlan=nil
     if not Nav.planTo(actor,n,{x=sq:getX(),y=sq:getY(),z=sq:getZ()},'loot:'..spec.itemID,
         {approach=true,purpose='loot'}) then
      n.navBlocked=n.navBlocked or {}; n.navBlocked['loot:'..spec.itemID]=getTimestampMs()/1000+60
      n.nearbyTarget=nil; return true,{}
     end
    end
    local steps,done=Nav.step(actor,n)
    if not done then return true,steps end
   end
   arrived=true; anim='Loot'
  else
   approach,arrived,anim=Adapter.lootApproach(actor,sq)
  end
  local labelName=(item.getDisplayName and item:getDisplayName()) or (item.getFullType and item:getFullType()) or 'supplies'
  n.status=label or ('Going to loot '..labelName)
  if not arrived then
   n.lootSession=nil
   if not approach then n.nearbyTarget=nil; return true,{} end
   return true,{approach}
  end
  local now=getTimestampMs()/1000
  local session=n.lootSession
  if not session or session.itemID~=tostring(item:getID()) then
   local count=containerItemCount(container)
   session={itemID=tostring(item:getID()),started=now,duration=lootSeconds(count),count=count,anim=anim or 'Loot'}
   n.lootSession=session
   n.status='Searching the container ('..count..' items)...'
   return true,{lootAnimTask(session.duration,session.anim)}
  end
  if now<session.started+session.duration then
   n.status='Searching the container...'
   local left=session.started+session.duration-now
   return true,{lootAnimTask(left,session.anim)}
  end
  n.status='Taking '..labelName
  local taken,extra=false,0
  if H.canTouch(actor,sq) then
   taken,extra=takeUseful(actor,n,container,item)
  end
  if not taken then
   if spec.autonomous then n.navBlocked=n.navBlocked or {}; n.navBlocked['loot:'..spec.itemID]=now+60 end
   n.nearbyTarget=nil; n.lootSession=nil
   n.status='Could not reach or carry that item; looking elsewhere'
   return true,{}
  end
  Core.remember(n,'I looted '..labelName..(extra>0 and (' and '..extra..' more') or '')..' from a container.',hour(),2,'loot')
  LootMemory.markContainer(n,sq,spec.objectIndex,spec.containerIndex,hour())
  n.nearbyTarget=nil; n.lootSession=nil
  return true,{}
 end
 local function makeBandage(actor,n,counts)
  if counts.bandages>2 or not getScriptManager():FindItem('Base.RippedSheets') then return false end
  local protected={}
  for _,fullType in pairs(n.appearance and n.appearance.outfit or {}) do protected[fullType]=true end
  local inv=actor:getInventory(); local items=inv:getItems()
  for i=0,items:size()-1 do
   local item=items:get(i)
   if item.IsClothing and item:IsClothing() and not actor:isEquipped(item)
       and not protected[item:getFullType()] then
    inv:Remove(item)
    local ok,bandage=pcall(function() return inv:AddItem('Base.RippedSheets') end)
    if not ok or not bandage then inv:AddItem(item); return false end
    Adapter.syncInventory(actor)
    n.status='Made a clean bandage from spare clothing'
    return true
   end
  end
  return false
 end
 local function findWaterSource(actor,n)
  local result
  nearbySquares(actor,5,function(sq)
   local objects=sq:getObjects()
   for i=0,objects:size()-1 do
    local object=objects:get(i)
    local source=object.getFluidContainer and object:getFluidContainer()
    if source and source:getAmount()>0 and Fluid and Fluid.Water and source:contains(Fluid.Water)
        and not (Fluid.TaintedWater and source:contains(Fluid.TaintedWater)) then
     result={square=sq,fluid=source}; return true
    end
   end
  end)
  if result and n then Places.note(n,'waterSource',result.square:getX(),result.square:getY(),result.square:getZ(),hour()) end
  return result
 end
 local function emptyBottle(actor)
  local items=actor:getInventory():getItems()
  for i=0,items:size()-1 do
   local item=items:get(i)
   local fluid=item.getFluidContainer and item:getFluidContainer()
   if fluid and fluid:getFreeCapacity()>0 and (fluid:getAmount()==0 or fluid:contains(Fluid.Water)) then return fluid end
  end
 end
 -- Fill a bottle at a tap or barrel; without a bottle a thirsty NPC drinks there directly.
 local function fillBottle(actor,n,counts)
  local days=(n.brain and n.brain.target) or 2
  if counts.water>=days*Brain.WATER_PER_DAY or not FluidContainer or not FluidContainer.Transfer then return false end
  local bottle=emptyBottle(actor)
  -- Drinking straight from the source is skipped for an hour after it failed (unknown fluid API).
  local thirsty=(n.needs.hydration or 100)<=70 and hour()>=(n.tapFailedUntil or -1)
  if not bottle and not thirsty then return false end
  local source=findWaterSource(actor,n)
  if not source then return false end
  local sq=source.square
  local adjacent=AdjacentFreeTileFinder.Find(sq,actor)
  if not adjacent then return false end
  local movement,arrived=move(actor,n,adjacent:getX()+0.5,adjacent:getY()+0.5,adjacent:getZ(),0.8,false)
  if not arrived then n.status=bottle and 'Going to fill a water bottle' or 'Going to drink at the tap'; return {movement} end
  if H.canTouch(actor,sq) then
   if bottle then
    local amount=math.min(bottle:getFreeCapacity(),source.fluid:getAmount(),1)
    if amount>0 then
     FluidContainer.Transfer(source.fluid,bottle,amount)
     actor:getInventory():setDrawDirty(true); Adapter.syncInventory(actor)
     n.status='Filled a water bottle'
    end
   else
    local used=math.min(0.4,source.fluid:getAmount())
    if used>0 and pcall(function() source.fluid:adjustAmount(source.fluid:getAmount()-used) end) then
     n.needs.hydration=math.min(100,n.needs.hydration+used*180)
     n.status='Drank water at the tap'
    else
     n.tapFailedUntil=hour()+1
    end
   end
  end
  return {}
 end
 local PLACE_KINDS={food={food=true},water={water=true,waterSource=true},medical={medical=true},weapon={weapon=true}}
 local ANY_SUPPLY={food=true,water=true,medical=true,weapon=true}
 local PLACE_LABEL={food='a place with food',water='a place with water',waterSource='a water tap I know',
  medical='a place with bandages',weapon='a place with a weapon'}
 -- Nearest remembered place for the current loot focus (a tap only helps with a bottle or when thirsty).
 local function rememberedPlace(actor,n)
  local kinds=PLACE_KINDS[n.lootFocus] or ANY_SUPPLY
  if kinds.waterSource and not emptyBottle(actor) and (n.needs.hydration or 100)>70 then kinds={water=true} end
  return Places.best(n,kinds,actor:getX(),actor:getY(),actor:getZ(),hour(),60)
 end
 local function roamForLoot(actor,n,label,purpose)
  n.status=label or 'Exploring accessible rooms for supplies'
  local tasks=Nav.explore(actor,n,{purpose=purpose or 'loot'})
  return tasks
 end
 local function try(fn) local ok,value=pcall(fn); if ok then return value end end
 local SIDES={{1,0},{-1,0},{0,1},{0,-1}}
 -- §2.2.7: reachable indoor room whose exits are doors, few windows, away from the last threat.
 local function findHideout(actor,n,threat)
  local cfg=(require 'HN/Config').behavior or {}
  local _,order=Nav.scan(actor,cfg.hideSearchRadius or 12,n)
  local infos={}
  local function roomOf(sq)
   if not sq then return nil end
   local k=Nav.key(sq:getX(),sq:getY(),sq:getZ())
   if infos[k]==nil then
    local info=LootMemory.info(sq)
    infos[k]=info and not info.outdoors and info.roomID or false
   end
   return infos[k] or nil
  end
  local rooms={}
  for _,node in ipairs(order) do
   local roomID=roomOf(node.square)
   if roomID then
    local room=rooms[roomID]
    if not room then room={id=roomID,doors={},open=0,windows=0,nodes={}}; rooms[roomID]=room end
    local entry={node=node,window=false,door=false}
    for _,d in ipairs(SIDES) do
     local other=Nav.square(node.x+d[1],node.y+d[2],node.z)
     if other and roomOf(other)~=roomID then
      if try(function() return node.square:isWindowTo(other) end) then
       room.windows=room.windows+1; entry.window=true
      elseif Nav.doorBetween(node.square,other) then
       room.doors[#room.doors+1]={ax=node.x,ay=node.y,bx=node.x+d[1],by=node.y+d[2],z=node.z}
       entry.door=true
      elseif not try(function() return node.square:isBlockedTo(other) end) then
       room.open=room.open+1
      end
     end
    end
    room.nodes[#room.nodes+1]=entry
   end
  end
  local best,bestScore
  for _,room in pairs(rooms) do
   if not (threat and threat.roomID==room.id) then
    local enclosed=#room.doors>0 and room.open==0
    local roomCost=room.windows*2+(enclosed and 0 or 20+room.open)+(#room.doors==0 and 10 or 0)
    for _,entry in ipairs(room.nodes) do
     local node=entry.node
     local away=threat and math.sqrt((node.x-threat.x)^2+(node.y-threat.y)^2) or 15
     if away>=3 and not Nav.blocked(n,'hide:'..Nav.key(node.x,node.y,node.z)) then
      local score=roomCost+node.distance*0.4+(entry.window and 6 or 0)+(entry.door and 3 or 0)-math.min(15,away)
      if not bestScore or score<bestScore then
       best={x=node.x,y=node.y,z=node.z,roomID=room.id,doors=room.doors,enclosed=enclosed}
       bestScore=score
      end
     end
    end
   end
  end
  return best
 end
 -- Close every door of the hideout from inside; returns a task/true while busy.
 local function closeHideoutDoors(actor,n,spot)
  local here=actor:getSquare()
  for _,d in ipairs(spot.doors or {}) do
   local a,b=Nav.square(d.ax,d.ay,d.z),Nav.square(d.bx,d.by,d.z)
   local door=a and b and Nav.doorBetween(a,b)
   d.tries=d.tries or 0
   if door and d.tries<4 and try(function() return door:IsOpen() end) then
    n.status='Quietly closing the door'
    if here and here:getX()==d.ax and here:getY()==d.ay and here:getZ()==d.z then
     d.tries=d.tries+1
     if actor.faceLocationF then try(function() actor:faceLocationF(d.bx+0.5,d.by+0.5) end) end
     Adapter.toggleDoor(actor,door)
     return {}
    end
    return {Adapter.move(actor,d.ax+0.5,d.ay+0.5,d.z,'SneakWalk')}
   end
  end
  return nil
 end
 local function hideStep(actor,n)
  local threat=H.nearbyThreat and H.nearbyThreat[n.id]
  local enemy=threat and threat.target
  if enemy and enemy.getX then
   local info=enemy.getSquare and LootMemory.info(enemy:getSquare())
   n.lastThreatPos={x=enemy:getX(),y=enemy:getY(),z=enemy:getZ(),
    roomID=info and not info.outdoors and info.roomID or nil}
  end
  local urgent=enemy and threat.triggered and (threat.nearest or 99)<4
  local spot=n.hideTarget
  if spot and (not spot.roomID or Nav.blocked(n,'hide:'..Nav.key(spot.x,spot.y,spot.z))) then spot=nil end
  if spot and n.lastThreatPos and n.lastThreatPos.roomID==spot.roomID then spot=nil end
  if not spot then
   spot=findHideout(actor,n,n.lastThreatPos)
   n.hideTarget=spot; n.navPlan=nil
  end
  if not spot then
   if n.escapeTo then
    local target=n.escapeTo
    n.status='Escaping danger'
    return true,{Adapter.move(actor,target.x+0.5,target.y+0.5,target.z,urgent and 'Run' or 'SneakWalk')}
   end
   n.status='Looking for cover'; return true,roamForLoot(actor,n,'Seeking shelter','shelter')
  end
  local here=actor:getSquare()
  local hereInfo=here and LootMemory.info(here)
  if hereInfo and not hereInfo.outdoors and hereInfo.roomID==spot.roomID then
   n.navPlan=nil
   local closing=closeHideoutDoors(actor,n,spot)
   if closing then return true,closing end
   local movement,arrived=move(actor,n,spot.x+0.5,spot.y+0.5,spot.z,0.8,true)
   if not arrived then n.status='Moving away from the windows'; return true,{movement} end
   local door=spot.doors and spot.doors[1]
   if door and actor.faceLocationF then try(function() actor:faceLocationF(door.ax+0.5,door.ay+0.5) end) end
   n.status=spot.enclosed and 'Hiding in a closed room' or 'Hiding indoors'
   return true,{}
  end
  local id='hide:'..Nav.key(spot.x,spot.y,spot.z)
  local walk=urgent and 'Run' or 'SneakWalk'
  if not n.navPlan or n.navPlan.id~=id then
   if not Nav.planTo(actor,n,spot,id,{purpose='hide',walkType=walk}) then
    n.navBlocked=n.navBlocked or {}; n.navBlocked[id]=getTimestampMs()/1000+60
    n.hideTarget=nil
    n.status='Hideout unreachable; looking for another'
    return true,{}
   end
  end
  n.navPlan.walkType=walk
  n.status=urgent and 'Running to a hideout' or 'Sneaking to a hideout'
  return true,Nav.step(actor,n)
 end
 local function fleeStep(actor,n)
  local threat=H.nearbyThreat and H.nearbyThreat[n.id] or {}
  local target=n.escapeTo
  if target then
   n.status=threat.triggered and 'Running away' or 'Slipping away'
   return true,{Adapter.move(actor,target.x+0.5,target.y+0.5,target.z,threat.triggered and 'Run' or 'SneakWalk')}
  end
  if not threat.target then n.status='Catching breath after fleeing'; return true,{} end
  -- No free square away from the threat this tick: keep distance with short retreats instead of freezing.
  n.status='No clear way out; keeping distance'
  local tasks,retreat=Adapter.combat(actor,threat.target,true,nil,n.combatRetreat,{
   count=threat.count,groupSize=threat.groupSize,groupTier=threat.groupTier,nearest=threat.nearest,
   enemyFirearm=threat.firearm,maxHealth=n.maxHealth,avoidFight=true,npc=n,
  })
  n.combatRetreat=retreat
  return true,tasks or {}
 end
 function H.followLootStep(actor,n,t)
  local d=H.distance(actor,player())
  if n.danger or d>6 then
   if n.followLootTarget then
    n.followLootTarget=nil
    n.lastFollowLootScan=nil
    Adapter.clear(actor)
   end
   return false
  end
  local counts=Rules.inventory(actor,Adapter.brain(actor))
  local spec=n.followLootTarget
  if spec and getTimestampMs()/1000-(n.followLootStarted or getTimestampMs()/1000)>22 then
   n.followLootBlocked=n.followLootBlocked or {}
   n.followLootBlocked[spec.itemID]=getTimestampMs()/1000+30
   n.followLootTarget=nil; n.lootSession=nil; Adapter.clearMovement(actor)
   return false
  end
  if not spec and d>3 then return false end
  local container,item,sq
  if spec then container,item,sq=H.resolve(spec) end
  if not item then
   n.followLootTarget=nil; n.lootSession=nil
   local now=getTimestampMs()/1000
   for id,expires in pairs(n.followLootBlocked or {}) do
    if expires<=now then n.followLootBlocked[id]=nil end
   end
   if now-(n.lastFollowLootScan or -100)<2 then return false end
   n.lastFollowLootScan=now
   spec=findLoot(actor,n,counts,true)
   if not spec then return false end
   n.followLootTarget=spec
   n.followLootStarted=now
   container,item,sq=H.resolve(spec)
  end
  if not item or H.distance(actor,player())>6 then
   n.followLootTarget=nil; n.lootSession=nil; return false
  end
  n.nearbyTarget=spec
  local _,tasks=lootContainerStep(actor,n,spec,'Following and scavenging')
  if not n.nearbyTarget and not n.lootSession then n.followLootTarget=nil end
  return true,tasks or {}
 end
 local function activeTask(n)
  local task=Core.next(n)
  if H.ignoreMode() and task and task.type=='follow' then return nil end
  return task
 end
 function H.updateNearbyState(n,actor)
  local Config=require 'HN/Config'
  local Behavior=require 'HN/Behavior'
  Behavior.boot(n)
  local ignore=Config.ignoreMode==true
  local counts=Rules.inventory(actor,Adapter.brain(actor))
  local threat=H.nearbyThreat and H.nearbyThreat[n.id] or {}
  local task=activeTask(n)
  local playerDist=H.distance(actor,player())
  if not ignore and not task and not n.interaction and not n.danger and not n.playerAggressor and not n.hostilePlayer
      and playerDist<=3.5 and actor:CanSee(player())
      and hour()-(n.lastProximityGreeting or -100)>=2.5 then
   local trust=Core.getTrust(n,H.playerID())
   n.interaction={kind='greeting',started=getTimestampMs()/1000,
    text=trust<0 and ('Acknowledge a stranger cautiously; wait for their response.')
     or ('Acknowledge someone nearby with a casual greeting and leave room for a reply.')}
   n.lastProximityGreeting=hour()
  end
  local observed=H.nearbyObservers and H.nearbyObservers[n.id]
  local observedState=observed and H.state(observed)
  local cfg=Config.behavior or {}
  local sound=Behavior.Perception.soundSummary(n,hour())
  local guardOutside,soundInGuardArea=false,false
  if task and task.type=='guard' and task.target then
   local area=task.guardArea or {x=task.target.x,y=task.target.y,radius=cfg.guardRadius or 6}
   local limit=(area.radius or 6)+(cfg.guardChase or 8)
   guardOutside=math.sqrt((actor:getX()-area.x)^2+(actor:getY()-area.y)^2)>limit
   soundInGuardArea=sound~=nil and math.sqrt((sound.x-area.x)^2+(sound.y-area.y)^2)<=limit
  end
  local hourOfDay
  pcall(function() hourOfDay=getGameTime():getHour() end)
  local state,reason=Rules.choose(n,{ignorePlayer=ignore,count=threat.count or 0,triggered=threat.triggered,
   supplies=counts,hourOfDay=hourOfDay,
   sound=sound,groupAlert=Behavior.Group.summary(n,hour()),hasMedical=counts.bandages>0,
   guardOutside=guardOutside,soundInGuardArea=soundInGuardArea,
   investigatedRecently=sound~=nil and n.investigatedSound==sound.hour,
   memoryCtx=H.taskMemoryContext and H.taskMemoryContext(n,actor),
   armed=threat.armed,targetFirearm=threat.firearm,nearest=threat.nearest,
   groupSize=threat.groupSize,groupTier=threat.groupTier,escape=not n.cornered,
   health=math.max(0,math.min(1,actor:getHealth()/(n.maxHealth or 4))),
   selfArmed=counts.melee>0 or counts.firearms>0,selfFirearm=counts.firearms>0,
   score=n.threat and n.threat.score or 0,guard=task and task.type=='guard',
   busy=task and task.type~='guard',follow=task and task.type=='follow',
   sideActivity=task and task.sideActivity,hour=hour(),
   hasFood=counts.food>0,hasWater=counts.water>0,
   playerNear=not ignore and playerDist<10,
   playerClose=not ignore and playerDist<3.5,
   playerArmed=not ignore and player():getPrimaryHandItem()~=nil,
   playerFirearm=not ignore and player():getPrimaryHandItem() and instanceof(player():getPrimaryHandItem(),'HandWeapon')
       and player():getPrimaryHandItem():isRanged() or false,
   trust=Core.getTrust(n,H.playerID()),wanderReady=hour()-(n.lastWander or n.createdHour)>=(Config.wanderHours or 0.1),
   peerNear=observed and H.distance(actor,observed)<10,
   observeReady=getTimestampMs()/1000-(n.lastObservation or -100)>45,
   peerTrust=observedState and (n.npcRelationships[observedState.id] or 0) or 0,
   scavengeActive=n.scavengeUntil and hour()<n.scavengeUntil,
   scavengeReady=hour()-(n.lastScavengeHour or -100)>=0.5,
   suppliesLow=counts.food<0.6 or counts.water<0.25 or counts.bandages<1 or (counts.melee<1 and counts.firearms<1),
   searchCooling=hour()<(n.searchAgainHour or -100)})
  if state=='Looting' and not n.scavengeUntil then
   n.scavengeUntil=hour()+0.5; n.lastScavengeHour=hour()
  elseif n.scavengeUntil and hour()>=n.scavengeUntil then n.scavengeUntil=nil end
  if n.nearbyState~=state then
   if n.nearbyState=='Rest' then n.sleepStarted=nil end
   if n.nearbyState=='Hide' then n.hideTarget=nil end
   if state=='Neutralize' or state=='Kite' or state=='Hide' or state=='Flee' or state=='Task' or state=='Conversation'
       or state=='Investigate' then
    n.navPlan=nil; n.lootSession=nil
   end
   if n.nearbyState=='Investigate' then n.investigateStarted=nil end
   if state=='Observe' then n.lastObservation=getTimestampMs()/1000 end
   n.nearbyState=state; n.nearbyReason=reason; n.nearbySince=hour()
   n.nearbyTarget=nil
   local code=state..'_'..tostring(reason or '')
   if (threat.count or 0)>0 then
    code=code..'_'..tostring(threat.kind or 'enemy')..'_'..(threat.seen and 'seen' or 'heard')
     ..'_d'..math.floor((threat.nearest or 0)+0.5)
   end
   pcall(function() require('HN/Log').emit('state',n.id,code:gsub('[^%w_]+','_'),hour()) end)
  end
  if state=='Neutralize' and reason=='armed distrusted player' and not n.hostilePlayer then
   n.hostilePlayer=true
   Core.remember(n,'I saw a heavily distrusted armed player come too close.',hour(),7,'threat',
    'I judged the armed player to be a threat.',H.playerID())
   H.say(n,'Stay back. I warned you.')
   Adapter.defendAgainstPlayer(actor)
  end
  if state=='Hide' then n.hideLatch=true end
  -- Urgent changes of mind are said out loud when the player is around (at most every 1.5 hours).
  local brain=n.brain
  if brain and brain.changed and brain.intention and brain.intention.urgent and not ignore and not n.interaction
      and playerDist<=12 and hour()-(n.lastThoughtSaid or -100)>=1.5 then
   n.lastThoughtSaid=hour()
   H.say(n,brain.intention.thought)
  end
  local b=n.behavior
  n.sneak=(b and b.state=='Careful') or (state=='Observe' and threat.count and threat.count>0)
   or state=='Hide' or state=='Investigate' or (state=='Flee' and not threat.triggered)
 end
 -- §2.2.14: sneak toward the approximate source, look around, then give up and resume.
 local function investigateStep(actor,n)
  local target=n.investigateTarget
  local cfg=(require 'HN/Config').behavior or {}
  local function done(text)
   if target then n.investigatedSound=target.hour end
   n.investigateTarget=nil; n.investigateStarted=nil; n.navPlan=nil
   n.status=text
   return true,{}
  end
  if not target then return done('Nothing more to check') end
  local t=getTimestampMs()/1000
  n.investigateStarted=n.investigateStarted or t
  if t-n.investigateStarted>(cfg.investigateSeconds or 60) then return done('Found nothing; going back to what I was doing') end
  local d=math.sqrt((actor:getX()-target.x)^2+(actor:getY()-target.y)^2)
  if d<=3 or target.z~=actor:getZ() then
   n.lookUntil=n.lookUntil or t+6
   n.status='Looking around where the noise came from'
   if t>=n.lookUntil then n.lookUntil=nil; return done('Found nothing; going back to what I was doing') end
   return true,{}
  end
  n.status='Carefully checking a '..tostring(target.kind or 'noise')
  if not n.navPlan or n.navPlan.id~='investigate' then
   if not Nav.planTo(actor,n,{x=math.floor(target.x),y=math.floor(target.y),z=actor:getZ()},'investigate',
       {nearest=true,purpose='investigate'}) then
    return true,{Adapter.move(actor,target.x,target.y,actor:getZ(),'SneakWalk')}
   end
  end
  local steps=Nav.step(actor,n)
  return true,steps
 end
 -- Brain rest, sleep and breathers restore energy and calm over game time.
 local RECOVERY={sleep={energy=12,stress=10},rest={energy=6,stress=8},relax={energy=2,stress=6}}
 local function recover(n,mode)
  local h=hour()
  local dt=math.max(0,math.min(0.1,h-(n.lastRecoverHour or h)))
  n.lastRecoverHour=h
  local rate=RECOVERY[mode] or RECOVERY.rest
  n.needs.energy=math.min(100,(n.needs.energy or 0)+rate.energy*dt)
  n.needs.stress=math.max(0,(n.needs.stress or 0)-rate.stress*dt)
 end
 function H.nearbyStep(actor,n)
  local state=n.nearbyState
  local observed=H.nearbyObservers and H.nearbyObservers[n.id]
  if state=='Neutralize' or state=='Kite' then
   local threat=H.nearbyThreat and H.nearbyThreat[n.id]
   local target=not H.ignoreMode() and (n.playerAggressor or n.hostilePlayer) and player() or threat and threat.target
   n.status=state=='Kite' and 'Fighting with short retreats' or 'Engaging threat'
   local tasks,retreat=Adapter.combat(actor,target,state=='Kite',n.escapeTo,n.combatRetreat,{
    count=threat and threat.count,groupSize=threat and threat.groupSize,groupTier=threat and threat.groupTier,
    nearest=threat and threat.nearest,enemyFirearm=threat and threat.firearm,
    playerHostile=n.playerAggressor or n.hostilePlayer,maxHealth=n.maxHealth,
    avoidFight=state=='Kite' or (n.emotions.fear or 0)>20,npc=n,
   })
   n.combatRetreat=retreat
   local action=tasks and tasks[1] and tasks[1].action
   if not target or target:isDead() then n.status='No living combat target'
   elseif target==player() and target.isGhostMode and target:isGhostMode() then n.status='Target is in ghost mode'
   elseif action=='Move' or action=='GoTo' then n.status=retreat and 'Retreating from threat' or 'Pursuing combat target'
   elseif action=='Smack' or action=='Shoot' then n.status='Attacking combat target'
   elseif action then n.status='Preparing attack: '..action end
   return true,tasks
  end
  if state=='Investigate' then return investigateStep(actor,n) end
  if state=='Hide' then return hideStep(actor,n) end
  if state=='Flee' then return fleeStep(actor,n) end
  if state=='Rest' and not activeTask(n) then
   local mode=n.restMode
   local actions,done,resting=H.restNearby(actor,n,n,{anywhere=mode=='rest',brain=mode~=nil})
   -- Brain rest and sleep recover continuously; the brain ends them once rested (§2.10).
   if mode then
    if resting then recover(n,mode) else n.lastRecoverHour=nil end
   elseif done then n.needs.energy=math.min(100,n.needs.energy+60); n.sleepStarted=nil end
   return true,actions
  end
  if state=='Relax' and not activeTask(n) and not n.interaction then
   n.status='Taking a breather'
   recover(n,'relax')
   Adapter.rest(actor,0.005)
   return true,{}
  end
  if state=='Socialize' and not activeTask(n) and not n.interaction then
   local p=player()
   local target
   if p and not H.ignoreMode() and H.distance(actor,p)<15 and Core.getTrust(n,H.playerID())>=0 then target=p
   elseif observed and H.distance(actor,observed)<15 then target=observed end
   if not target then
    n.status='Looking for some company'
    local tasks=Nav.explore(actor,n,{purpose='wander'})
    return true,tasks
   end
   local d=H.distance(actor,target)
   if d>3 then
    n.status='Walking over to keep someone company'
    return true,{Adapter.move(actor,target:getX(),target:getY(),target:getZ(),'Walk')}
   end
   n.status='Keeping someone company'
   if actor.faceLocationF then pcall(function() actor:faceLocationF(target:getX(),target:getY()) end) end
   return true,{}
  end
  if state=='Looting' and not activeTask(n) then
   local counts=Rules.inventory(actor,Adapter.brain(actor))
   local spec=n.nearbyTarget
   local container,item,sq
   if spec then container,item,sq=H.resolve(spec) end
   if not item then
    if n.navPlan then return true,Nav.step(actor,n) end
    if hour()-(n.lastLootScan or -100)<0.02 then return true,{} end
    n.lastLootScan=hour(); spec=findLoot(actor,n,counts)
    n.nearbyTarget=spec
    if spec then container,item,sq=H.resolve(spec) end
   end
   if not item then
    local fill=fillBottle(actor,n,counts)
    if fill then return true,fill end
    if makeBandage(actor,n,counts) then return true,{} end
    -- Nothing here: head for a remembered place before searching blindly (§2.11).
    local place=rememberedPlace(actor,n)
    if place then
     local steps,travel=Nav.travel(actor,n,place,'place:'..Nav.key(place.x,place.y,place.z),{stop=3,purpose='loot'})
     if travel=='moving' then
      n.lootStuckSince=nil
      n.status='Heading to '..(PLACE_LABEL[place.kind] or 'a place I remember')
      return true,steps
     end
     -- Arrived and found nothing, or no way there: the memory is no longer useful.
     Places.forget(n,place)
    end
    if hour()-(n.lootStuckSince or hour())>0.35 then
     if n.nearbyTarget then
      local _,_,markSq=H.resolve(n.nearbyTarget)
      if markSq then LootMemory.markSquare(n,markSq,hour()) end
     else
      LootMemory.markSquare(n,actor:getSquare(),hour())
     end
     n.lootStuckSince=nil; n.nearbyTarget=nil; n.scavengeUntil=nil; n.searchAgainHour=hour()+0.25
     n.navPlan=nil; Nav.leave(actor,n)
     n.status='Gave up on this search'
     return true,{}
    end
    n.lootStuckSince=n.lootStuckSince or hour()
    n.status='Searching nearby houses for supplies'
    return true,roamForLoot(actor,n)
   end
   n.lootStuckSince=nil
   return lootContainerStep(actor,n,spec,'Walking to the '..(item and item:getDisplayName() or 'container'))
  end
  if state=='Observe' and not activeTask(n) and not n.interaction and not n.sneak then
   local p=n.nearbyReason=='watching another survivor' and observed or player()
   if not p then return true,{} end
   local d=H.distance(actor,p)
   n.status=n.nearbyReason=='watching another survivor'
       and 'Watching another survivor from a distance' or 'Watching the player from a distance'
   if d<4 and d>0.1 then
    local x=actor:getX()+(actor:getX()-p:getX())/d*3
    local y=actor:getY()+(actor:getY()-p:getY())/d*3
    local sq=square(math.floor(x),math.floor(y),actor:getZ())
    if sq and sq:isFree(false) then return true,{Adapter.move(actor,x,y,actor:getZ(),'SneakWalk')} end
   end
   return true,{}
  end
  if state=='Wander' and not activeTask(n) and not n.interaction then
   n.status='Exploring accessible rooms and paths'
   local tasks,done=Nav.explore(actor,n,{purpose='wander'})
   if done then n.lastWander=hour() end
   return true,tasks
  end
  return false
 end
 -- opts.anywhere: a short rest that needs no bed (an indoor room if one is near, else right here).
 -- opts.brain: the brain's own sleep may travel back to the remembered home bed.
 -- Returns tasks, done (one hour rested) and whether the NPC is actually resting now.
 function H.restNearby(actor,n,record,opts)
  opts=opts or {}
  if n.emotions.fear>=20 or n.danger then n.status='Too frightened to rest'; return {},false end
  local bed=record.bedTarget and square(record.bedTarget.x,record.bedTarget.y,record.bedTarget.z)
      or roomSquare(actor,not opts.anywhere)
  if not bed then
   record.bedTarget=nil
   if opts.anywhere then
    n.status='Sitting down for a short rest'
    Adapter.rest(actor,0.01)
    return {},false,true
   end
   if opts.brain and n.home then
    local steps,travel=Nav.travel(actor,n,n.home,'home',{stop=1,purpose='home'})
    if travel=='moving' then n.status='Heading home to sleep'; return steps,false end
   end
   n.status='Looking for a safe bed'
   return roamForLoot(actor,n,'Searching for a house with a bed','bed'),false
  end
  record.bedTarget={x=bed:getX(),y=bed:getY(),z=bed:getZ()}
  local movement,arrived=move(actor,n,bed:getX()+0.5,bed:getY()+0.5,bed:getZ(),0.8,false)
  if not arrived then n.status=opts.anywhere and 'Going inside to rest' or 'Going to a bed'; return {movement},false end
  local doorMove,closed=closeRoomDoor(actor,bed)
  if doorMove then n.status='Closing the room door'; return {doorMove},false end
  if not closed and not opts.anywhere then n.status='Cannot close the room door'; return {},false end
  -- A closed room with a bed becomes home; the brain returns there to sleep.
  if not record.sleepStarted and not opts.anywhere then Places.setHome(n,bed:getX(),bed:getY(),bed:getZ(),hour()) end
  record.sleepStarted=record.sleepStarted or hour()
  n.status=opts.anywhere and 'Resting in a quiet room' or 'Resting in a room with a bed'
  Adapter.rest(actor,0.01)
  return {},hour()-record.sleepStarted>=1,true
 end
end
return A
