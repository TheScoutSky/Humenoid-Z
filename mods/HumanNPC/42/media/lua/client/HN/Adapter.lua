-- Isolates the installed Bandits APIs from NPC rules and world simulation.
local A={}
function A.brain(actor) return BanditBrain and BanditBrain.Get(actor) end
function A.characterID(actor) return BanditUtils and BanditUtils.GetCharacterID and BanditUtils.GetCharacterID(actor) end
function A.spawn(player,args)
 if not BanditServer or not BanditServer.Spawner or not BanditServer.Spawner.Clan then
  return false,'Bandits spawner unavailable'
 end
 return pcall(BanditServer.Spawner.Clan,player,args)
end
function A.clan()
 if not BanditCustom then return nil end
 for cid in pairs(BanditCustom.ClanGetAll()) do
  local options=BanditCustom.GetFromClan(cid)
  if options then for _ in pairs(options) do return cid end end
 end
end
function A.move(actor,x,y,z,walkType)
 local d=math.sqrt((actor:getX()-x)^2+(actor:getY()-y)^2)
 return BanditUtils.GetMoveTask(0,x,y,z,walkType or 'Walk',d,true)
end
-- Climb a hoppable / low fence using Bandits + vanilla ClimbOverFenceState.
function A.climbFence(actor,from,to)
 local tx=(to and (to.getX and to:getX()+0.5 or to.x)) or actor:getX()
 local ty=(to and (to.getY and to:getY()+0.5 or to.y)) or actor:getY()
 local tz=(to and (to.getZ and to:getZ() or to.z)) or actor:getZ()
 if actor.faceLocationF then actor:faceLocationF(tx,ty)
 elseif actor.faceLocation then actor:faceLocation(math.floor(tx),math.floor(ty)) end
 local climbed=false
 pcall(function()
  if not ClimbOverFenceState or not IsoDirections then return end
  local dx=math.floor(tx)-math.floor(actor:getX())
  local dy=math.floor(ty)-math.floor(actor:getY())
  local dir=IsoDirections.N
  if math.abs(dx)>=math.abs(dy) then
   dir=dx>=0 and IsoDirections.E or IsoDirections.W
  else
   dir=dy>=0 and IsoDirections.S or IsoDirections.N
  end
  ClimbOverFenceState.instance():setParams(actor,dir)
  actor:changeState(ClimbOverFenceState.instance())
  if actor.setBumpType then actor:setBumpType('ClimbFenceEnd') end
  climbed=true
 end)
 if climbed then
  return {action='ClimbFence',anim='ClimbFenceEnd',lock=true,x=tx,y=ty,z=tz,time=70}
 end
 -- Fallback: short move into the tile so Bandits ManageCollisions can climb.
 return A.move(actor,tx,ty,tz,'Walk')
end
function A.clear(actor)
 Bandit.ClearTasks(actor)
 local finder=actor:getPathFindBehavior2()
 if finder then finder:cancel(); finder:reset() end
 actor:setPath2(nil)
end
function A.rest(actor,delta)
 if Bandit and Bandit.UpdateEndurance then Bandit.UpdateEndurance(actor,delta) end
end
function A.syncInventory(actor)
 local brain=A.brain(actor)
 if not brain or not Bandit or not Bandit.UpdateItemsToSpawnAtDeath then return false end
 return pcall(Bandit.UpdateItemsToSpawnAtDeath,actor,brain)
end
function A.hasCombatTask(actor)
 local brain=A.brain(actor)
 if not brain or not brain.tasks then return false end
 for _,t in ipairs(brain.tasks) do
  if t.action=='Smack' or t.action=='Push' or t.action=='Shoot' or t.action=='Aim'
      or t.action=='Rack' or t.action=='Load' or t.action=='Equip' or t.action=='Unequip'
      or t.action=='ClimbFence' then
   return true
  end
 end
 return false
end
-- Keep targeted pursuit in our program; Bandits still executes native attacks.
function A.defendAgainstPlayer(actor)
 local brain=A.brain(actor)
 if not brain or not BanditBrain or not BanditBrain.Update then return false end
 local entering=not brain.hostileP or not brain.program or brain.program.name~='HumanNPC'
 if entering and not A.hasCombatTask(actor) then A.clear(actor) end
 brain.hostileP=true
 brain.loyal=false
 brain.stationary=false
 brain.weaponsHold=false
 brain.program={name='HumanNPC',stage='Main'}
 if actor.setUseless then actor:setUseless(true) end
 BanditBrain.Update(actor,brain)
 if entering and Bandit and Bandit.ForceSyncPart and brain.id then
  Bandit.ForceSyncPart(actor,{id=brain.id,hostileP=true,loyal=false,
   program={name='HumanNPC',stage='Main'}})
 end
 local target=getSpecificPlayer and getSpecificPlayer(0)
 if entering and target and actor.faceThisObject then actor:faceThisObject(target) end
 return true
end
function A.ensureProgram(actor)
 local brain=A.brain(actor)
 if not brain then return false end
 if brain.hostileP or brain.hostile then return false end
 if brain.program and brain.program.name=='HumanNPC' then return true end
 brain.program={name='HumanNPC',stage='Main'}
 if BanditBrain and BanditBrain.Update then BanditBrain.Update(actor,brain) end
 return true
end
function A.restoreHumanNPC(actor)
 local brain=A.brain(actor)
 if not brain or brain.hostileP or brain.hostile then return false end
 brain.program={name='HumanNPC',stage='Prepare'}
 if Bandit and Bandit.ClearTasks then Bandit.ClearTasks(actor) end
 if BanditBrain and BanditBrain.Update then BanditBrain.Update(actor,brain) end
 return true
end
-- IsoDoor.ToggleDoor can throw for non-player characters (NPE on IsoPlayer.isLocalPlayer); fall back to the silent toggle.
function A.toggleDoor(actor,door)
 if not door then return false end
 if pcall(function() door:ToggleDoor(actor) end) then return true end
 return pcall(function() door:ToggleDoorSilent() end)
end
-- Native actions retain Bandits animation, damage, weapon condition and ammunition rules.
-- Firearms only in worst-case scenarios (low health, large groups, no escape, hostile gunner).
function A.firearmAllowed(actor,target,opts)
 opts=opts or {}
 local brain=A.brain(actor)
 local weapons=brain and brain.weapons or {}
 local hasGun=false
 for _,slot in ipairs({'primary','secondary'}) do
  local gun=weapons[slot]
  if gun and gun.name and (gun.bulletsLeft or 0)>0 then hasGun=true; break end
 end
 if not hasGun then return false end
 local health=actor.getHealth and actor:getHealth() or 1
 local maxH=opts.maxHealth or 4
 local ratio=health/math.max(0.1,maxH)
 if opts.playerHostile and opts.enemyFirearm then return true end
 if (opts.groupTier=='large' or (opts.groupSize or 0)>=4) and ratio<0.55 then return true end
 if ratio<=0.35 and (opts.count or 0)>=2 then return true end
 if opts.escape==false and (opts.count or 0)>=2 and ratio<0.6 then return true end
 if (opts.count or 0)>=5 then return true end
 -- Surrounded / melee unreachable with multiple hostiles.
 if (opts.count or 0)>=3 and opts.nearest and opts.nearest<2.2 and ratio<0.7 then return true end
 return false
end
function A.combat(actor,target,kite,escape,retreating,opts)
 opts=opts or {}
 if not target or target:isDead() or actor:getZ()~=target:getZ() then return {},false end
 if target==getSpecificPlayer(0) and target.isGhostMode and target:isGhostMode() then return {},false end
 if instanceof(target,'IsoPlayer') then
  A.defendAgainstPlayer(actor)
 end
 if A.hasCombatTask(actor) then return {},retreating==true end
 local brain=A.brain(actor)
 local weapons=brain and brain.weapons or {}
 local weapon=weapons.melee or 'Base.BareHands'
 local d=math.sqrt((actor:getX()-target:getX())^2+(actor:getY()-target:getY())^2)
 local item=BanditCompatibility and BanditCompatibility.InstanceItem(weapon)
 local reach=item and item:getMaxRange() or 0.9
 reach=math.max(0.5,reach-0.1)
 -- Prefer breaking contact over standing fights; kiting still allows one melee strike first.
 if escape and (
     (opts.avoidFight and (d<2.2 or (opts.groupTier=='medium' and d<3.5)))
     or (kite and retreating and d<4)
     or (kite and opts.groupTier=='medium' and d<3 and not retreating)
    ) then
  return {A.move(actor,escape.x+0.5,escape.y+0.5,escape.z,'Run')},true
 end
 local api=BanditPrograms and BanditPrograms.Weapon
 if actor.faceThisObject then actor:faceThisObject(target) end
 local ownSquare,targetSquare=actor:getSquare(),target:getSquare()
 if not ownSquare or not targetSquare then return {},false end
 local clear=actor:CanSee(target) and not ownSquare:isBlockedTo(targetSquare)
 local allowGun=A.firearmAllowed(actor,target,{
  count=opts.count,groupSize=opts.groupSize,groupTier=opts.groupTier,
  nearest=opts.nearest,escape=escape~=nil,playerHostile=opts.playerHostile,
  enemyFirearm=opts.enemyFirearm,maxHealth=opts.maxHealth,
 })
 if allowGun and clear and api then
  for _,slot in ipairs({'primary','secondary'}) do
   local gun=weapons[slot]
   local gunItem=gun and gun.name and BanditCompatibility and BanditCompatibility.InstanceItem(gun.name)
   if gunItem and (gun.bulletsLeft or 0)>0 and d>4.5 and d<gunItem:getMaxRange() then
    if not actor:isPrimaryEquipped(gun.name) then return api.Switch(actor,gun.name),false end
    if not gun.racked then return api.Rack(actor,slot),false end
    if not Bandit.IsAim(actor) then return api.Aim(actor,target,slot),false end
    return api.Shoot(actor,target,slot),false
   end
  end
 end
 if d>reach or not clear then
  -- Path around walls instead of running into them.
  if ownSquare and targetSquare and ownSquare:isBlockedTo(targetSquare) then
   local Nav=require 'HN/Navigation'
   if Nav and Nav.tryClimbStuck then
    local climb=Nav.tryClimbStuck(actor,opts.npc or {},target:getX(),target:getY())
    if climb then return {climb},false end
   end
  end
  local task=A.move(actor,target:getX(),target:getY(),target:getZ(),'Run')
  task.time=120; task.closeSlow=false; task.hnPursuit=true
  return {task},false
 end
 if actor.isFacingObject and not actor:isFacingObject(target,0.5) then
  return {},false
 end
 if api and actor.isPrimaryEquipped and not actor:isPrimaryEquipped(weapon) then
  return api.Switch(actor,weapon),false
 end
 local id=A.characterID(target)
 if not id then return {},false end
 return {{action='Smack',weapon=weapon,eid=id,x=target:getX(),y=target:getY(),z=target:getZ(),
  time=65,endurance=-0.03,shm=kite==true}},kite==true
end
-- Remove both the persisted Bandits entry and the visible actor, without a death event.
function A.remove(actor)
 local brain=A.brain(actor)
 if not brain or not brain.id or not BanditServer or not BanditServer.Commands
     or not BanditServer.Commands.BanditRemove then return false end
 BanditServer.Commands.BanditRemove(getSpecificPlayer(0),{id=brain.id})
 A.clear(actor)
 BanditBrain.Remove(actor)
 actor:removeFromWorld()
 actor:removeFromSquare()
 return true
end
-- Retarget a running path without completing/cancelling its movement action.
function A.trackCombat(actor,target)
 local brain=A.brain(actor)
 if not brain or not target or target:isDead() then return end
 local task=brain.tasks and brain.tasks[1]
 if not task or not task.hnPursuit or task.action~='Move' then return end
 if actor:getZ()~=target:getZ() or (target.isGhostMode and target:isGhostMode()) then
  A.clearMovement(actor); return
 end
 local dx,dy=target:getX()-task.x,target:getY()-task.y
 if dx*dx+dy*dy>=2.25 then
  task.x=target:getX(); task.y=target:getY(); task.z=target:getZ()
  actor:getPathFindBehavior2():pathToLocation(task.x,task.y,task.z)
 end
 -- Keep a progressing pursuit alive; let failed/stalled paths expire normally.
 local x,y=actor:getX(),actor:getY()
 if not task.hnLastX or (x-task.hnLastX)^2+(y-task.hnLastY)^2>0.01 then task.time=120 end
 task.hnLastX=x; task.hnLastY=y
end
function A.takeFromContainer(itemType,x,y,z,count)
 return {action='TakeFromContainer',anim='Loot',itemType=itemType,x=x,y=y,z=z,cnt=count or 1,time=55}
end
function A.lootApproach(actor,sq)
 if not sq then return nil,false end
 local adjacent=AdjacentFreeTileFinder and AdjacentFreeTileFinder.Find and AdjacentFreeTileFinder.Find(sq,actor)
 if adjacent then
  local d=math.sqrt((actor:getX()-(adjacent:getX()+0.5))^2+(actor:getY()-(adjacent:getY()+0.5))^2)
  if d<=0.95 then return nil,true,'Loot' end
  return A.move(actor,adjacent:getX()+0.5,adjacent:getY()+0.5,adjacent:getZ(),'Walk'),false,'Loot'
 end
 if sq:isFree(false) then
  local d=math.sqrt((actor:getX()-(sq:getX()+0.5))^2+(actor:getY()-(sq:getY()+0.5))^2)
  if d<=1.1 then return nil,true,'LootLow' end
  return A.move(actor,sq:getX()+0.5,sq:getY()+0.5,sq:getZ(),'Walk'),false,'LootLow'
 end
 return nil,false
end
function A.clearMovement(actor)
 local brain=A.brain(actor)
 if not brain or not brain.tasks or #brain.tasks==0 then return false end
 for _,t in ipairs(brain.tasks) do
  if t.action~='Move' and t.action~='GoTo' and t.action~='ClimbFence' then return false end
 end
 A.clear(actor)
 return true
end
function A.resumeProgram(actor)
 local brain=A.brain(actor)
 if not brain or brain.hostileP or brain.hostile then return false end
 if brain.program and brain.program.name=='HumanNPC' then return true end
 if Bandit and Bandit.ClearTasks then Bandit.ClearTasks(actor) end
 brain.program={name='HumanNPC',stage='Prepare'}
 if BanditBrain and BanditBrain.Update then BanditBrain.Update(actor,brain) end
 return true
end
function A.appearance(actor,appearance,plan)
 if not appearance or not Bandit or not Bandit.ApplyBody or not Bandit.ApplyClothing or not ImmutableColor then return false end
 local brain=A.brain(actor)
 if not brain then return false end
 local female=appearance.gender=='female'
 local palette={brown={0.30,0.16,0.08},blond={0.75,0.58,0.27},
  grey={0.55,0.55,0.53},black={0.08,0.07,0.06}}
 local rgb=palette[appearance.hairColor] or palette.brown
 local ok=pcall(function()
  brain.female=female
  brain.skin=appearance.skinTone=='dark' and 4 or 1
  local styles=female and Bandit.femaleHairStyles or Bandit.maleHairStyles
  if styles and appearance.hairStyle then
   for index,style in ipairs(styles) do if style==appearance.hairStyle then brain.hairType=index; break end end
  end
  if Bandit.beardStyles then
   for index,style in ipairs(Bandit.beardStyles) do
    if style==(appearance.beardStyle or '') then brain.beardType=index; break end
   end
  end
  actor:setFemaleEtc(female)
  Bandit.ApplyBody(actor,brain)
  local visual=actor:getHumanVisual()
  visual:setHairModel(appearance.hairColor=='bald' and '' or (appearance.hairStyle or ''))
  visual:setBeardModel(female and '' or (appearance.beardStyle or ''))
  if appearance.hairColor~='bald' then visual:setHairColor(ImmutableColor.new(rgb[1],rgb[2],rgb[3],1)) end
  local clothing={}; for slot,item in pairs(appearance.outfit or {}) do clothing[slot]=item end
  local bag
  for _,entry in ipairs(plan or {}) do
   if entry.category=='vest' then clothing.TorsoExtraVestBullet=entry.item end
   if entry.category=='bag' then bag={name=entry.item} end
  end
  brain.clothing=clothing; brain.tint={}
  if plan then brain.bag=bag end
  Bandit.ApplyClothing(actor,brain)
  if BanditBrain.Update then BanditBrain.Update(actor,brain) end
  actor:resetModel()
 end)
 return ok
end
function A.configureCombat(actor,plan)
 if not BanditBrain or not BanditBrain.Update or not Bandit or not Bandit.UpdateItemsToSpawnAtDeath then return false end
 local brain=A.brain(actor)
 if not brain then return false end
 local ok=pcall(function()
  local melee='Base.BareHands'; local firearm=false; local magazines=1
  for _,entry in ipairs(plan or {}) do
   if entry.category=='melee' then melee=entry.item end
   if entry.category=='firearm' then firearm=true end
   if entry.category=='magazines' then magazines=entry.count end
  end
  brain.weapons=brain.weapons or {}
  brain.weapons.melee=melee
  brain.weapons.primary={bulletsLeft=0,magCount=0}
  brain.weapons.secondary={bulletsLeft=0,magCount=0}
  if firearm then
   brain.weapons.primary={type='mag',clipIn=true,racked=false,name='Base.Pistol',
    magName='Base.9mmClip',magSize=15,bulletsLeft=15,magCount=math.max(0,magazines-1)}
  end
  BanditBrain.Update(actor,brain)
  Bandit.UpdateItemsToSpawnAtDeath(actor,brain)
 end)
 return ok
end
function A.prepare(actor)
 Bandit.ForceStationary(actor,false)
 if actor.setUseless then actor:setUseless(true) end
end
return A
