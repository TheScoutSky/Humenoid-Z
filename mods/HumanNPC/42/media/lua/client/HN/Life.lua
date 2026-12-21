local Memory=require 'HN/Memory'
local Registry=require 'HN/TaskRegistry'
local Adapter=require 'HN/Adapter'
local World=require 'HN/World'
local Life={}
function Life.attach(H,Core)
 local function hour() return getGameTime():getWorldAgeHours() end
 local function player() return getSpecificPlayer(0) end
 local function now() return getTimestampMs()/1000 end
 local function finish(n,t,ok,text) Core.finish(n,t,ok,text,hour()); H.say(n,text) end
 function H.food(item)
  return instanceof(item,'Food') and item:getHungerChange()<0 and not item:isRotten() and not item:isBurnt()
   and not item:getScriptItem():isCantEat() and item:getPoisonPower()<=0 and (not item:isbDangerousUncooked() or item:isCooked())
 end
 function H.supplyKind(item)
  if item:getFullType()=='Base.Bandage' or item:getFullType()=='Base.RippedSheets' then return 'bandage' end
  if H.food(item) then return 'food' end
 end
 function H.ground(spec)
  local sq=getCell():getGridSquare(spec.x,spec.y,spec.z)
  if not sq then return end
  local objects=sq:getWorldObjects()
  for i=0,objects:size()-1 do local world=objects:get(i); local item=world:getItem()
   if item and tostring(item:getID())==spec.itemID and item:getFullType()==spec.itemType then return world,item,sq end
  end
 end
 function H.pickupGround(actor,spec)
  local world,item,sq=H.ground(spec)
  if not world or not H.canTouch(actor,sq) then return false end
  local inv=actor:getInventory()
  if not inv:hasRoomFor(actor,item) or inv:contains(item) then return false end
  local added=pcall(function() inv:AddItem(item) end)
  if not added or not inv:contains(item) then
   if inv:contains(item) then inv:Remove(item) end
   item:setWorldItem(world); return false
  end
  pcall(function()
   sq:removeWorldObject(world)
   sq:transmitRemoveItemFromSquare(world); world:removeFromWorld(); world:removeFromSquare(); world:setSquare(nil)
  end)
  if sq:getWorldObjects():contains(world) then
   inv:Remove(item); item:setWorldItem(world); return false
  end
  -- If a later engine notification failed after removal, keep the actual item in inventory.
  item:setWorldItem(nil); inv:setDrawDirty(true)
  Adapter.syncInventory(actor)
  return true,item
 end
 function H.receiveSupply(n,actor,item,pid)
  local kind=H.supplyKind(item)
  if not kind or not actor:getInventory():contains(item) then return false end
  if kind=='food' and n.needs.food>=30 then
   local nourishment=math.max(10,math.min(65,-item:getHungerChange()*100))
   actor:getInventory():Remove(item); n.needs.food=math.max(0,n.needs.food-nourishment)
   Adapter.syncInventory(actor)
  elseif kind=='bandage' and n.needs.bandage>0 then
   actor:getInventory():Remove(item)
   Adapter.syncInventory(actor)
   actor:setHealth(math.min(n.maxHealth or 1,actor:getHealth()+0.12+n.profile.skills.medical*0.02))
   n.needs.bandage=0
  end
  if hour()-(n.lastGift or -100)>=1 then Core.event(n,'supplies',hour(),pid); n.lastGift=hour() end
  if n.supplyRequest and n.supplyRequest.kind==kind then n.supplyRequest=nil end
  H.say(n,'Thank you for the '..kind..'. That helps.')
  return true
 end
 function H.markLocation(label)
  local sq=player():getSquare()
  H.data.locations=H.data.locations or {}
  H.data.locations[label]={kind='location',label=label,x=sq:getX(),y=sq:getY(),z=sq:getZ()}
  H.notify('Remembered location: '..label)
 end
 function H.extendedTargets(n,actor,targets)
  targets.self={kind='self',label='yourself',npc_id=n.id}
  for label,spec in pairs(H.data.locations or {}) do targets[label]=Core.copy(spec) end
  local a,b=targets.pointA,targets.pointB
  if a and b then targets.patrolRoute={kind='route',label='patrol between pointA and pointB',points={Core.copy(a),Core.copy(b)}} end
  local inv=actor:getInventory():getItems()
  local cargoCount=0
  for i=inv:size()-1,0,-1 do local item=inv:get(i)
   if cargoCount<6 and not actor:isEquipped(item) then
    targets['cargo-'..item:getID()]={kind='cargo',label=item:getDisplayName(),itemID=tostring(item:getID()),itemType=item:getFullType(),npc_id=n.id}
    cargoCount=cargoCount+1
   end
  end
  local added=0
  for dx=-2,2 do for dy=-2,2 do
   local sq=getCell():getGridSquare(math.floor(actor:getX())+dx,math.floor(actor:getY())+dy,actor:getZ())
   if sq and not actor:getSquare():isBlockedTo(sq) then
    local objects=sq:getWorldObjects()
    for i=0,objects:size()-1 do local world=objects:get(i); local item=world:getItem()
     if item and added<4 then
      targets['ground-'..item:getID()]={kind='ground',label=item:getDisplayName(),x=sq:getX(),y=sq:getY(),z=sq:getZ(),
       itemID=tostring(item:getID()),itemType=item:getFullType()}; added=added+1
     end
    end
   end
  end end
 end
 function H.extendedValidate(n,ctx,p)
  for _,t in ipairs(p.tasks) do
   local spec=ctx.targets[t.target_id]
   if t.type=='pickup' and not H.ground(spec) then return false,'That dropped item is no longer there.' end
   if t.type=='deliver' then
    local items=H.actors[n.id]:getInventory():getItems(); local found=false
    for i=0,items:size()-1 do if tostring(items:get(i):getID())==spec.itemID then found=true end end
    if not found then return false,'I do not have that item.' end
   end
   if t.type=='move' or t.type=='guard' or t.type=='patrol' then
    local points=t.type=='patrol' and spec.points or {spec}
    for _,point in ipairs(points) do
     local sq=getCell():getGridSquare(point.x,point.y,point.z)
     if not sq then return false,'That location is not loaded or known well enough.' end
    end
   end
   if Core.getTrust(n,ctx.player_id)<-25 and (t.type=='patrol' or t.type=='fetch') then
    return false,'I do not trust you enough to head out on an errand yet. We can talk, or stay together.'
   end
  end
  return true
 end
 function H.extendedStep(actor,n,t)
  local kind=t.type
  if kind=='rest' then
   local actions,done=H.restNearby(actor,n,t)
   if done then
    n.needs.energy=math.min(100,n.needs.energy+60)
    Core.change(n,{fear=-3,anger=-2}); finish(n,t,true,'Finished resting in a safe room.')
   end
   return true,actions
  end
  if kind=='move' or kind=='guard' or kind=='patrol' then
   local spec=t.target
   if kind=='patrol' then t.routeIndex=t.routeIndex or 1; spec=spec.points[t.routeIndex] end
   if kind=='guard' then
    local cfg=require('HN/BehaviorConfig').behavior
    t.guardArea=t.guardArea or {x=spec.x,y=spec.y,z=spec.z,radius=cfg.guardRadius or 6,alarm=0}
    local gp=t.guardPoint
    if gp then
     local move,arrived=H.moveTo(actor,n,t,gp.x+0.5,gp.y+0.5,gp.z,0.8)
     if not arrived and now()<gp.expires then n.status='Checking the guarded area'; return true,move and {move} or {} end
     if arrived and not gp.reached then gp.reached=now() end
     if gp.reached and now()-gp.reached<8 then n.status='Watching from the edge of the guarded area'; return true,{} end
     t.guardPoint=nil; t.nextGuardWander=now()+(cfg.guardWanderSeconds or 25)
    end
   end
   local move,arrived=H.moveTo(actor,n,t,spec.x+0.5,spec.y+0.5,spec.z,0.8)
   if arrived then
    if kind=='patrol' then
     t.routeArrivals=(t.routeArrivals or 0)+1; t.routeIndex=t.routeIndex==1 and 2 or 1
     if t.routeArrivals>=2 and H.hasDependent(n,t) then finish(n,t,true,'Completed the patrol route.') end
    elseif kind=='move' or H.hasDependent(n,t) then finish(n,t,true,'Reached the position.')
    else
     n.status='Guarding this position (6-tile radius)'
     local p=player()
     if p and H.distance(actor,p)<=6 and not n.danger and not n.interaction
         and Core.getTrust(n,H.playerID())<20 and hour()-(t.lastChallenge or -100)>=0.5 then
      t.lastChallenge=hour()
      n.interaction={kind='guard',text=Core.getTrust(n,H.playerID())<0
       and 'This area is guarded. Why are you here? Keep your distance until we talk.'
       or 'I am watching this area. What brings you here?',started=now()}
     end
     -- Walk the area inside the guard radius from time to time (§2.2.5).
     local cfg=require('HN/BehaviorConfig').behavior
     t.nextGuardWander=t.nextGuardWander or now()+(cfg.guardWanderSeconds or 25)
     if not n.interaction and not n.danger and now()>=t.nextGuardWander then
      local area=t.guardArea
      t.guardWanders=(t.guardWanders or 0)+1
      local angle=math.rad(t.guardWanders*137)
      local r=math.max(2,area.radius*0.6)
      local sq=getCell():getGridSquare(math.floor(area.x+math.cos(angle)*r),math.floor(area.y+math.sin(angle)*r),area.z)
      if sq and sq:isFree(false) then
       t.guardPoint={x=sq:getX(),y=sq:getY(),z=sq:getZ(),expires=now()+20}
      else
       t.nextGuardWander=now()+5
      end
     end
    end
   end
   return true,move and {move} or {}
  end
  if kind=='pickup' then
   local world,item,sq=H.ground(t.target)
   if not world then finish(n,t,false,'The dropped item is gone.'); return true,{} end
   local adjacent=AdjacentFreeTileFinder.Find(sq,actor)
   if not adjacent then finish(n,t,false,'I cannot reach that dropped item.'); return true,{} end
   local move,arrived=H.moveTo(actor,n,t,adjacent:getX()+0.5,adjacent:getY()+0.5,adjacent:getZ(),0.8)
   if arrived then local ok=H.pickupGround(actor,t.target); finish(n,t,ok,ok and 'Picked up the item.' or 'Could not pick it up.') end
   return true,move and {move} or {}
  end
  if kind=='deliver' then
   local items=actor:getInventory():getItems(); local item
   for i=0,items:size()-1 do local v=items:get(i); if tostring(v:getID())==t.target.itemID and v:getFullType()==t.target.itemType then item=v end end
   if not item then finish(n,t,false,'I no longer carry that item.'); return true,{} end
   local move,arrived=H.moveTo(actor,n,t,player():getX(),player():getY(),player():getZ(),1.3)
   if arrived then
    local ok=H.canTouch(actor,player():getSquare()) and H.transfer(actor:getInventory(),player():getInventory(),item,player())
    finish(n,t,ok,ok and 'Handed the item to you.' or 'Cannot hand over the item here.')
   end
   return true,move and {move} or {}
  end
  return false
 end
 local function ownedSupplies()
  local result={}; local items=player():getInventory():getItems()
  for i=0,items:size()-1 do local item=items:get(i); if H.supplyKind(item) then result[tostring(item:getID())]=true end end
  return result
 end
 function H.updateLife(n,actor)
  local h=hour(); local elapsed=math.max(0,h-n.lastNeedHour); n.lastNeedHour=h
  if n.openQuestion and h-n.openQuestion.hour>24 then n.openQuestion=nil end
  n.needs.food=math.min(100,n.needs.food+elapsed*(2.5-n.profile.skills.endurance*0.08))
  n.needs.hydration=math.max(0,n.needs.hydration-elapsed*3)
  n.needs.energy=math.max(0,n.needs.energy-elapsed*1.2)
  local health=actor:getHealth()
  local desiredHealth=4+n.profile.skills.strength*0.1
  if not n.maxHealth then n.maxHealth=desiredHealth end
  if n.physicalProfileApplied and n.maxHealth<3 then
   -- Preserve the existing injury ratio when upgrading an older survivor.
   health=math.max(0.01,health*desiredHealth/n.maxHealth)
   n.maxHealth=desiredHealth; actor:setHealth(health); n.health=health
  end
  if not n.physicalProfileApplied then
   -- Once per NPC, never heal actors on save reload.
   n.physicalProfileApplied=true
   health=n.abstractHealthPending and math.max(0.01,math.min(n.maxHealth,n.maxHealth*n.abstractHealthPending))
       or n.maxHealth
   n.abstractHealthPending=nil
   actor:setHealth(health); n.health=health
   local brain=Adapter.brain(actor); if brain then brain.accuracyBoost=n.profile.skills.combat-3 end
  end
  local brain=Adapter.brain(actor)
  if brain and brain.health~=health then brain.health=health; if BanditBrain and BanditBrain.Update then BanditBrain.Update(actor,brain) end end
  if health<n.maxHealth*0.65 then n.needs.bandage=1 end
  n.needs.pain=math.max(0,math.min(100,(1-health/n.maxHealth)*100))
  if brain and type(brain.endurance)=='number' then
   n.needs.endurance=math.max(0,math.min(100,brain.endurance*100))
  end
  n.needs.panic=math.max(0,math.min(100,n.emotions.fear*2))
  if n.supplyRequest and (h>n.supplyRequest.expires or n.supplyRequest.player~=H.playerID()) then n.supplyRequest=nil end
  if n.supplyRequest and H.distance(actor,player())<=6 then
   for id in pairs(ownedSupplies()) do n.supplyRequest.ownedIDs[id]=true end
  end
  if n.interaction and now()-n.interaction.started>40 then n.interaction=nil end
  local Config=require 'HN/Config'
  if Config.ignoreMode then n.interaction=nil; return end
  if n.danger or n.dead or n.playerAggressor or n.hostilePlayer or H.distance(actor,player())>12 or not actor:CanSee(player()) then return end
  if not n.interaction and h-n.lastInitiated>=3 then
   local need=n.needs.bandage>0 and 'bandage' or (n.needs.food>=45 and 'food' or nil)
   if need and not n.supplyRequest and ((n.dialogueTurns or #n.history)>0 or need=='bandage' or n.needs.food>=80) then
    local text=need=='bandage' and 'I need a clean bandage. Drop one nearby?'
     or 'Running low on food. Got anything edible?'
    n.interaction={text=text,kind='supply',need=need,started=now()}
    n.lastInitiated=h
   elseif not Core.next(n) and (n.dialogueTurns or #n.history)>=2 then
    local text=Core.question(n,H.playerID(),h)
    if text then n.interaction={text=text,kind='question',started=now()} end
   end
  end
 end
 local function markActivity(n,activity)
  local Behavior=require 'HN/Behavior'
  Behavior.boot(n); Behavior.States.setActivity(n,activity)
 end
 -- §2.2.11: opened, perishable and spoiling food first; long-lasting supplies are kept for later.
 local function foodInfo(item)
  local info={nourishment=math.max(10,-item:getHungerChange()*100)}
  pcall(function()
   if item.getBaseHunger and item:getBaseHunger()~=0 then info.opened=item:getHungerChange()>item:getBaseHunger()+0.001 end
   local offMax=item.getOffAgeMax and item:getOffAgeMax()
   if offMax and offMax<1000000 then
    info.perishable=true
    local age=item.getAge and item:getAge() or 0
    info.freshness=math.max(0,1-age/math.max(1,offMax))
   elseif offMax then info.rare=true end
  end)
  return info
 end
 local function drinkable(item)
  local fluid=item.getFluidContainer and item:getFluidContainer()
  if fluid and fluid:getAmount()>0 and Fluid and Fluid.Water and fluid:contains(Fluid.Water)
      and not (Fluid.TaintedWater and fluid:contains(Fluid.TaintedWater)) then return fluid end
 end
 -- Spec order (§2.9): bleeding/injury, thirst, hunger. Rest/sleep need a safe room (restNearby).
 function H.selfCare(actor,n)
  if n.danger or n.dead then return false end
  local h=hour(); local inv=actor:getInventory(); local items=inv:getItems()
  if h-(n.lastSelfCare or -100)<0.25 then return false end
  local Needs=require 'HN/Behavior/Needs'
  -- The brain rations a small stock and keeps regular meal times when well supplied.
  local Brain=require 'HN/Behavior/Brain'
  local bandage,water,food,foodScore
  for i=0,items:size()-1 do
   local item=items:get(i); local kind=H.supplyKind(item)
   if kind=='bandage' then bandage=bandage or item
   elseif kind=='food' then
    local score=Needs.foodPriority(foodInfo(item),n.needs.food)
    if not foodScore or score>foodScore then food,foodScore=item,score end
   elseif not water and drinkable(item) then water=item end
  end
  if bandage and n.needs.bandage>0 then
   inv:Remove(bandage)
   Adapter.syncInventory(actor)
   actor:setHealth(math.min(n.maxHealth or 1,actor:getHealth()+0.12+n.profile.skills.medical*0.02))
   n.needs.bandage=0; n.needs.bleeding=0; n.lastSelfCare=h
   markActivity(n,'Healing')
   H.say(n,'I used a clean bandage.'); return true
  end
  if water and n.needs.hydration<=Brain.drinkThreshold(n) then
   local fluid=drinkable(water)
   local used=math.min(0.25,fluid:getAmount())
   fluid:adjustAmount(fluid:getAmount()-used)
   n.needs.hydration=math.min(100,n.needs.hydration+used*180)
   n.lastSelfCare=h; inv:setDrawDirty(true)
   markActivity(n,'Drinking')
   H.say(n,'I drank some water.'); return true
  end
  if food and n.needs.food>=Brain.eatThreshold(n) then
   inv:Remove(food); n.needs.food=math.max(0,n.needs.food-math.max(10,-food:getHungerChange()*100))
   Adapter.syncInventory(actor)
   n.lastSelfCare=h
   markActivity(n,'Eating')
   H.say(n,'I ate some food to keep going.'); return true
  end
  return false
 end
 function H.autonomyStep(actor,n)
  if H.ignoreMode() then n.interaction=nil; return {} end
  if H.pending and H.pending.npc==n.id and H.pending.mode=='dialogue' then return {} end
  if n.interaction then
   local interaction=n.interaction
   local move,arrived=H.moveTo(actor,n,interaction,player():getX(),player():getY(),player():getZ(),2.5)
   if arrived then
    if not interaction.generated then H.initiate(n,interaction); return {} end
    n.hasGreetedPlayer=true
    H.say(n,interaction.generated); H.notice=n.name..' wants to talk. Right-click to respond.'
    Core.remember(n,interaction.generated,hour(),2,'conversation','I started a conversation with the player.',H.playerID())
    if interaction.kind=='supply' then
     n.supplyRequest={kind=interaction.need,player=H.playerID(),expires=hour()+3,ownedIDs=ownedSupplies()}
     Core.remember(n,'I asked the player for '..interaction.need..'.',hour(),4,'request','I asked for supplies.',H.playerID())
    end
    n.interaction=nil
   end
   return move and {move} or {}
  end
  if n.supplyRequest and H.distance(actor,player())<=6 then
   -- Only collect items known to be in this speaker's inventory when we asked.
   local targets={}; H.extendedTargets(n,actor,targets)
   for _,spec in pairs(targets) do if spec.kind=='ground' and n.supplyRequest.ownedIDs[spec.itemID] then
    local world,item,sq=H.ground(spec)
    if world and H.supplyKind(item)==n.supplyRequest.kind then
     local adjacent=AdjacentFreeTileFinder.Find(sq,actor)
     if adjacent then
      local move,arrived=H.moveTo(actor,n,n.supplyRequest,adjacent:getX()+0.5,adjacent:getY()+0.5,adjacent:getZ(),0.8)
      if arrived then local pid=n.supplyRequest.player; local ok,taken=H.pickupGround(actor,spec)
       if ok then H.receiveSupply(n,actor,taken,pid) end
      end
      return move and {move} or {}
     end
    end
   end end
  end
  return {}
 end
 -- Remember disposition before player attacks can turn a neutral Bandit hostile.
 H.dispositions=setmetatable({},{__mode='k'}); H.hits=setmetatable({},{__mode='k'}); H.deathSeen=setmetatable({},{__mode='k'})
 function H.observeDisposition(victim)
  local brain=Adapter.brain(victim)
  if not brain then return end
  local id=tostring(Adapter.characterID(victim))
  local own=H.state(victim)
  return {victimID=own and own.id or 'bandit-'..id,name=own and own.name or brain.fullname or 'A survivor',
   disposition=(brain.hostile or brain.hostileP) and 'hostile' or (own or brain.loyal) and 'friendly' or 'neutral'}
 end
 function H.recordHit(victim,attacker)
  if attacker~=player() then return end
  local snapshot=H.dispositions[victim] or H.observeDisposition(victim)
  if not snapshot then return end
  H.hits[victim]={snapshot=Core.copy(snapshot),time=now(),player=H.playerID()}
  local n=H.state(victim)
  if n and not n.dead then
   local pid=H.playerID()
   n.lastAttack={by='player',hour=hour(),player=pid}
   n.playerAggressor=true; n.interaction=nil
   Core.event(n,'injured',hour())
   Core.adjustTrust(n,pid,-20)
   local relation=Core.relation(n,pid)
   relation.affinity=Core.bound(relation.affinity-15)
   relation.fear=Core.bound(relation.fear+12)
   n.relationships[pid]=relation.affinity
   Core.remember(n,'The player attacked and hurt me.',hour(),10,'attack','The player attacked me.',pid,
    'player-attack-'..tostring(math.floor(hour()*60)))
   n.status='Defending against the player'
   H.say(n,'Back off!')
   Adapter.defendAgainstPlayer(victim)
  end
 end
 function H.onDeath(victim)
  if not H.data or not player() then return end
  if H.deathSeen[victim] then return end; H.deathSeen[victim]=true
  local hit=H.hits[victim]
  local snapshot=hit and hit.snapshot or H.dispositions[victim] or H.observeDisposition(victim)
  if not snapshot then return end
  local killer=victim:getAttackedBy()
  local attributed=killer==player()
  local event=Core.copy(snapshot); event.id='death:'..event.victimID
  if attributed then event.killerPlayer=hit and hit.player or H.playerID() end
  local victimState=H.data.npcs[snapshot.victimID]
  if victimState then
   victimState.dead=true; Core.cancel(victimState); victimState.status='Dead'
   World.leaveGroup(H.data.world,victimState)
  end
  for id,observer in pairs(H.actors) do
   if observer~=victim and not observer:isDead() and H.distance(observer,victim)<=20 and observer:CanSee(victim) then
    local n=H.data.npcs[id]
    if Core.witnessDeath(n,event,hour()) then
     H.say(n,event.disposition=='hostile' and 'The immediate threat is over.' or 'They were not our enemy. I will remember this.')
    end
   end
  end
  H.hits[victim]=nil; H.dispositions[victim]=nil
 end
 if Events.OnHitZombie then Events.OnHitZombie.Add(H.recordHit) end
 if Events.OnWeaponHitCharacter then
  Events.OnWeaponHitCharacter.Add(function(attacker,target,weapon,damage)
   if target and not target:isDead() then H.recordHit(target,attacker) end
  end)
 end
 if Events.OnZombieDead then Events.OnZombieDead.Add(H.onDeath) end
 H.memoryContext=Memory.context
 H.taskRegistry=Registry
end
return Life
