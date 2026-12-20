-- Real simulation decision layer (NPC Behavior §2).
-- Produces concept State + Activity; maps to legacy nearby action labels for adapters.
local States=require 'HN/Behavior/States'
local Tasks=require 'HN/Behavior/Tasks'
local Needs=require 'HN/Behavior/Needs'
local Perception=require 'HN/Behavior/Perception'
local Danger=require 'HN/Behavior/Danger'
local Activities=require 'HN/Behavior/Activities'
local Brain=require 'HN/Behavior/Brain'
local Real={}
local ACTIVITY_ACTION={
 Fighting='Neutralize',Hiding='Hide',Looting='Looting',Wandering='Wander',
 Resting='Rest',Sleeping='Rest',Conversation='Conversation',Investigating='Observe',
 Guarding='Guard',Patrolling='Guard',Following='Task',Waiting='Task',
 Traveling='Task',Eating='Idle',Drinking='Idle',Healing='Idle',Trading='Idle',Thinking='Idle',
 Socializing='Socialize',Relaxing='Relax',
}
function Real.ensure(n)
 States.ensure(n)
 Perception.ensure(n)
 Needs.ensure(n)
 Tasks.ensure(n)
 -- The legacy keys are authoritative in the real simulation; keep the concept keys in step so stale
 -- tile-simulation values cannot trigger urgent needs.
 if n.needs.food then n.needs.hunger=n.needs.food end
 if n.needs.hydration then n.needs.thirst=100-n.needs.hydration end
 if n.needs.energy then n.needs.fatigue=100-n.needs.energy end
 return n.behavior
end
function Real.observationFromThreat(n,threat,extra)
 threat=threat or {}
 extra=extra or {}
 return {
  count=threat.count or 0,
  nearest=threat.nearest or extra.nearest,
  triggered=threat.triggered,
  armed=threat.armed,
  firearm=threat.firearm,
  selfArmed=extra.selfArmed,
  selfFirearm=extra.selfFirearm,
  health=extra.health,
  endurance=extra.endurance or (n.needs and n.needs.endurance),
  allies=extra.allies or 0,
  escape=extra.escape,
  protecting=extra.protecting,
  playerHostile=not extra.ignorePlayer and (n.playerAggressor or n.hostilePlayer),
  conversation=n.interaction~=nil,
  sideActivity=extra.sideActivity,
  reason=extra.reason,
 }
end
function Real.mapAction(b,observation)
 local action=ACTIVITY_ACTION[b.activity] or 'Idle'
 if b.state=='Fleeing' then action=b.activity=='Hiding' and 'Hide' or 'Flee'
 elseif b.state=='Danger' and b.activity=='Fighting' then
  action=(b.dangerScore or 0)>=35 and 'Kite' or 'Neutralize'
 elseif b.state=='Careful' and (b.activity=='Waiting' or b.activity=='Investigating' or b.activity=='Hiding') then
  if b.activity=='Hiding' then action='Hide' else action='Observe' end
 end
 if observation and observation.playerHostile and b.state~='Fleeing' then
  action='Neutralize'
 end
 return action
end
function Real.evaluate(n,observation,hour)
 Real.ensure(n)
 -- Legacy queue bridging happens in choose / Runtime; avoid re-adding ignored follows here.
 local b=States.evaluate(n,observation,hour)
 if observation and observation.playerHostile and b.state~='Fleeing' then
  States.set(n,'Danger',hour,'hostile player')
  States.setActivity(n,'Fighting')
  b=n.behavior
 end
 local action=Real.mapAction(b,observation)
 n.nearbyState=action
 n.nearbyReason=b.stateReason or (b.state..'/'..b.activity)
 n.behaviorMode=States.toLegacyMode(b.state,b.activity)
 n.sneak=b.state=='Careful' or b.activity=='Hiding' or b.activity=='Investigating'
 return b,action
end
-- Running away is the default escape; hiding only when Danger.hideReason says there is no better option.
local function flee(n,hour,reason,observation)
 local hide=Danger.hideReason(n,observation)
 if hide then reason=reason..', '..hide end
 States.set(n,'Fleeing',hour,reason)
 States.setActivity(n,hide and 'Hiding' or 'Traveling')
 n.nearbyState=hide and 'Hide' or 'Flee'; n.nearbyReason=reason
 return n.nearbyState,reason
end
local function decide(n,o)
 Real.ensure(n)
 o=o or {}
 local hour=o.hour or 0
 local b=n.behavior
 -- Hostile player always engages unless Ignore Mode hides the player.
 if not o.ignorePlayer and (n.playerAggressor or n.hostilePlayer) then
  States.set(n,'Danger',hour,'hostile player')
  States.setActivity(n,'Fighting')
  n.nearbyState='Neutralize'; n.nearbyReason='hostile player'
  return 'Neutralize','hostile player'
 end
 if o.ignorePlayer and (b.state=='Danger' or b.state=='Fleeing') and (not o.count or o.count==0) then
  States.set(n,'Idle',hour,'ignore-mode clear')
 end
 -- Drop sticky self/hint tasks that no longer match the observation (the brain manages its own).
 if b.mainTask and not b.mainTask.intention then
  local t=b.mainTask.type
  if t=='Guarding' and not o.guard then b.mainTask=nil
  elseif t=='Looting' and (o.searchCooling or (o.hasFood and o.hasWater and not o.suppliesLow
      and not o.scavengeActive and not o.scavengeReady
      and (n.needs.food or 0)<40 and (n.needs.hydration or 100)>60)) then b.mainTask=nil
  elseif t=='Resting' and (n.needs.energy or 100)>20 then b.mainTask=nil
  elseif t=='Wandering' and not o.wanderReady then b.mainTask=nil
  elseif t=='Fighting' then b.mainTask=nil
  elseif t=='Following' and o.ignorePlayer then b.mainTask=nil
  end
 end
 -- Hiding (§2.2.7): stay in the hideout until nothing was perceived for a while, not just until fear drops.
 -- Being discovered (triggered) releases the latch so the normal flee/fight rules decide.
 if (o.count or 0)>0 then n.lastThreatHour=hour end
 if n.hideLatch then
  local cfg=require('HN/BehaviorConfig').behavior
  local hold=(cfg.hideCalmSeconds or 900)/3600
  if (n.emotions.fear or 0)>25 then hold=hold*2 end
  local calm=hour-(n.lastThreatHour or -1e9)
  if o.triggered or calm>=hold then
   n.hideLatch=nil
  else
   States.set(n,'Careful',hour,'staying hidden')
   States.setActivity(n,'Hiding')
   n.nearbyState='Hide'; n.nearbyReason='staying hidden'
   n.sneak=true
   return 'Hide','staying hidden'
  end
 end
 local observation=Real.observationFromThreat(n,{
  count=o.count,triggered=o.triggered,armed=o.armed,firearm=o.targetFirearm,
  nearest=o.nearest,groupSize=o.groupSize,groupTier=o.groupTier,
 },{
  selfArmed=o.selfArmed,selfFirearm=o.selfFirearm,ignorePlayer=o.ignorePlayer,
  health=o.health,endurance=o.endurance,allies=o.allies,escape=o.escape,
  protecting=o.playerClose and o.selfArmed,
  sideActivity=o.sideActivity,
 })
 observation.groupSize=o.groupSize
 observation.groupTier=o.groupTier
 observation.have={food=o.hasFood,water=o.hasWater,medical=o.hasMedical}
 observation.memoryCtx=o.memoryCtx
 local sound=o.sound
 local cfg=require('HN/BehaviorConfig').behavior
 if sound and (observation.count or 0)==0 then observation.soundDanger=sound.danger end
 if o.groupAlert and o.groupAlert.alert then observation.alert=true end
 -- Bridge Core queue into behavior main task (skip follow under ignore mode).
 Tasks.fromLegacyQueue(n,{skipFollow=o.ignorePlayer==true})
 b=n.behavior
 if o.ignorePlayer and b.mainTask and b.mainTask.type=='Following' then b.mainTask=nil end
 if o.guard and (not b.mainTask or b.mainTask.type~='Guarding') then
  Tasks.setMain(n,Tasks.create(n,'Guarding',{issuer='hint',priority=2}))
 end
 if n.interaction and (not observation.count or observation.count==0)
     and not observation.playerHostile then
  States.set(n,'Idle',hour,'conversation')
  States.setActivity(n,'Conversation')
  n.nearbyState='Conversation'; n.nearbyReason='initiated talk'
  return 'Conversation','initiated talk'
 end
 -- Brain (§2.10): weighted needs, day form and the day plan choose the autonomous intention.
 -- It also runs during player orders (for the panel and dialogue) but only takes over free time.
 if (observation.count or 0)==0 and not observation.playerHostile then
  local intent=Brain.decide(n,o)
  local activity=intent.activity
  -- Nobody sleeps while still wary (Careful); they rest where they are instead.
  if activity=='Sleeping' and not Activities.allowed(b.state,activity) then activity='Resting'; n.restMode='rest' end
  local main=b.mainTask
  if not o.busy and not o.guard and (not main or Tasks.isAutonomous(main))
      and (not main or main.intention~=intent.id or main.type~=activity) then
   if main then main.status='Cancelled'; b.mainTask=nil end
   local task=Tasks.create(n,activity,{issuer='self',priority=intent.urgent and 3 or 1})
   task.intention=intent.id
   Tasks.setMain(n,task)
  end
  -- Starving or parched while following: grab supplies near the player instead of walking on empty.
  n.brain.override=(o.follow and intent.urgent and intent.focus) and 'follow-loot' or nil
 end
 local behavior,action=Real.evaluate(n,observation,hour)
 -- Guards chase only up to a maximum distance, then return to their area (§2.2.5).
 if o.guard and o.guardOutside and not observation.playerHostile and behavior.state~='Fleeing'
     and (observation.nearest or 99)>2 then
  States.set(n,'Careful',hour,'return to guard area')
  States.setActivity(n,'Guarding')
  n.nearbyState='Guard'; n.nearbyReason='return to guard area'
  return 'Guard','return to guard area'
 end
 -- Unalerted threats: Observe / protect / hide — avoid starting fights.
 if (observation.count or 0)>0 and not observation.triggered and not observation.playerHostile
     and behavior.state~='Fleeing' and behavior.state~='Danger' then
  local hide=Danger.hideReason(n,observation)
  if hide then
   States.set(n,'Careful',hour,'hiding: '..hide)
   States.setActivity(n,'Hiding')
   n.nearbyState='Hide'; n.nearbyReason='hiding: '..hide
   n.sneak=true
   return 'Hide',n.nearbyReason
  end
  if o.playerClose then
   if o.selfArmed then
    -- Protect nearby player by creating distance / intercept only if very close.
    if (observation.nearest or 99)<=2.5 then
     States.set(n,'Danger',hour,'protect nearby player')
     States.setActivity(n,'Fighting')
     n.nearbyState='Kite'; n.nearbyReason='protect nearby player'
     return 'Kite','protect nearby player'
    end
    States.set(n,'Careful',hour,'threat near player')
    States.setActivity(n,'Investigating')
    n.nearbyState='Observe'; n.nearbyReason='threat near player'
    n.sneak=true
    return 'Observe','threat near player'
   end
   States.set(n,'Careful',hour,'unarmed near threat')
   States.setActivity(n,'Investigating')
   n.nearbyState='Observe'; n.nearbyReason='unarmed near threat'
   n.sneak=true
   return 'Observe','unarmed near threat'
  end
  if o.guard and o.selfArmed and (n.emotions.safety or 0)<-10 then
   States.set(n,'Danger',hour,'guard intercept')
   States.setActivity(n,'Fighting')
   n.nearbyState='Kite'; n.nearbyReason='guard intercept'
   return 'Kite','guard intercept'
  end
  States.set(n,'Careful',hour,'unalerted threat')
  States.setActivity(n,'Investigating')
  n.nearbyState='Observe'; n.nearbyReason='unalerted threat'
  n.sneak=true
  return 'Observe','unalerted threat'
 end
 -- Triggered combat refinements — prefer escape over standing fights.
 if (observation.count or 0)>0 and observation.triggered and not observation.playerHostile then
  local tier=o.groupTier or observation.groupTier
  local groupSize=o.groupSize or observation.groupSize or observation.count or 0
  if not tier then tier=require('HN/Behavior/Perception').groupTier(groupSize) end
  if tier=='large' or groupSize>=(require('HN/BehaviorConfig').behavior.zombieGroupLarge or 4) then
   return flee(n,hour,'zombie group',observation)
  end
  if o.targetFirearm and not o.selfFirearm then return flee(n,hour,'armed survivor',observation) end
  if not o.selfArmed then return flee(n,hour,'unarmed',observation) end
  if (n.emotions.fear or 0)>=25 and not o.guard then return flee(n,hour,'afraid',observation) end
  if Danger.hideReason(n,observation) then return flee(n,hour,'cornered',observation) end
  -- Medium packs or any 2+ zombies: keep distance instead of charging in.
  if tier=='medium' or groupSize>=2 or (observation.count or 0)>=2
      or (o.score or behavior.dangerScore or 0)>=28 then
   States.set(n,'Danger',hour,'avoid melee pile')
   States.setActivity(n,'Fighting')
   n.nearbyState='Kite'; n.nearbyReason='avoid melee pile'
   return 'Kite','avoid melee pile'
  end
  -- Single provoked zombie: still kite briefly if an escape exists.
  if o.escape~=false and (observation.nearest or 99)<2.5 then
   States.set(n,'Danger',hour,'create space')
   States.setActivity(n,'Fighting')
   n.nearbyState='Kite'; n.nearbyReason='create space'
   return 'Kite','create space'
  end
  States.set(n,'Danger',hour,'immediate threat')
  States.setActivity(n,'Fighting')
  n.nearbyState='Neutralize'; n.nearbyReason='immediate threat'
  return 'Neutralize','immediate threat'
 end
 -- Untriggered but large visible group still flees / stays careful.
 if (observation.count or 0)>0 and not observation.triggered and not observation.playerHostile then
  local tier=o.groupTier or observation.groupTier
  local groupSize=o.groupSize or observation.groupSize or 0
  if not tier then tier=require('HN/Behavior/Perception').groupTier(groupSize) end
  if tier=='large' then return flee(n,hour,'zombie group nearby',observation) end
 end
 -- Sounds without a visible threat (§2.3.7 / §2.2.14): dangerous ones are avoided, others may be investigated.
 if sound and (observation.count or 0)==0 and not observation.playerHostile and behavior.state~='Fleeing' then
  local avoid=cfg.soundAvoidDanger or 6
  local careful=cfg.soundCarefulDanger or 3
  if sound.danger>=avoid and not o.busy then
   States.set(n,'Careful',hour,'dangerous noise')
   States.setActivity(n,b.mainTask and b.mainTask.type=='Looting' and 'Waiting' or 'Hiding')
   n.investigateTarget=nil
   n.nearbyState='Observe'; n.nearbyReason='dangerous noise'
   n.sneak=true
   return 'Observe','dangerous noise'
  end
  local mayInvestigate=(not o.busy or (o.guard and o.soundInGuardArea)) and not o.investigatedRecently
  if sound.danger>=careful and mayInvestigate then
   States.set(n,'Careful',hour,'investigate noise')
   States.setActivity(n,'Investigating')
   n.investigateTarget={x=sound.x,y=sound.y,z=sound.z,kind=sound.kind,hour=sound.hour}
   n.nearbyState='Investigate'; n.nearbyReason='investigate '..tostring(sound.kind)
   n.sneak=true
   return 'Investigate',n.nearbyReason
  end
 end
 -- Busy player order while safe → Task action (Runtime H.step handles follow/wait/fetch).
 local urgentAction=action=='Neutralize' or action=='Kite' or action=='Hide' or action=='Flee'
 if o.busy and not urgentAction then
  n.nearbyState='Task'; n.nearbyReason='assigned order'
  return 'Task','assigned order'
 end
 if o.guard and not urgentAction then
  n.nearbyState='Guard'; n.nearbyReason='assigned area'
  return 'Guard','assigned area'
 end
 -- Armed distrusted player.
 if not o.ignorePlayer and o.playerClose and o.playerArmed and (not o.playerFirearm or o.selfFirearm)
     and (o.trust or 0)<=-30 and (n.moral or 50)<=15 and (n.emotions.anger or 0)>=20 then
  n.nearbyState='Neutralize'; n.nearbyReason='armed distrusted player'
  States.set(n,'Danger',hour,'armed distrusted player')
  States.setActivity(n,'Fighting')
  return 'Neutralize','armed distrusted player'
 end
 if o.playerNear and (o.trust or 0)<0 and not o.ignorePlayer and o.observeReady
     and (action=='Idle' or action=='Wander') then
  States.set(n,'Careful',hour,'uncertain about player')
  States.setActivity(n,'Investigating')
  n.nearbyState='Observe'; n.nearbyReason='uncertain about player'
  return 'Observe','uncertain about player'
 end
 if o.peerNear and (o.peerTrust or 0)<=0 and o.observeReady and (action=='Idle' or action=='Wander') then
  States.set(n,'Careful',hour,'watching another survivor')
  States.setActivity(n,'Investigating')
  n.nearbyState='Observe'; n.nearbyReason='watching another survivor'
  return 'Observe','watching another survivor'
 end
 return action,n.nearbyReason or (behavior.state..'/'..behavior.activity)
end
local COMBAT_MODE={Neutralize='fight',Kite='fight',Flee='flee',Hide='flee'}
-- Fight/flee commitment: switching towards flight is always allowed, but backing out of flight
-- (or out of a fight into watching) waits combatCommitSeconds so flickering inputs cannot flip it.
function Real.choose(n,o)
 o=o or {}
 local action,reason=decide(n,o)
 local hour=o.hour or 0
 local mode=COMBAT_MODE[action]
 local commit=n.combatCommit
 local threat=(o.count or 0)>0
 if commit and threat and mode~=commit.mode and mode~='flee' and not (n.playerAggressor or n.hostilePlayer)
     and hour-commit.hour<((require('HN/BehaviorConfig').behavior.combatCommitSeconds or 180)/3600) then
  States.set(n,commit.state,hour,commit.reason)
  States.setActivity(n,commit.activity)
  n.nearbyState=commit.action; n.nearbyReason=commit.reason
  n.sneak=commit.action=='Hide' or (commit.action=='Flee' and not o.triggered)
  return commit.action,commit.reason
 end
 if mode then
  local since=commit and commit.mode==mode and commit.hour or hour
  n.combatCommit={mode=mode,hour=since,action=action,reason=reason,
   state=n.behavior.state,activity=n.behavior.activity}
 else
  n.combatCommit=nil
 end
 return action,reason
end
function Real.tickNeeds(n,dt,ctx)
 return Needs.tick(n,dt,ctx)
end
Real.danger=Danger
Real.states=States
Real.tasks=Tasks
Real.activities=Activities
Real.perception=Perception
Real.needs=Needs
return Real
