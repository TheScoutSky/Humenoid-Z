-- State machine: Idle / Careful / Danger / Fleeing (NPC Behavior §2.4).
local B=require 'HN/BehaviorConfig'
local Danger=require 'HN/Behavior/Danger'
local Activities=require 'HN/Behavior/Activities'
local Tasks=require 'HN/Behavior/Tasks'
local Needs=require 'HN/Behavior/Needs'
local States={}
function States.ensure(n)
 n.behavior=n.behavior or {}
 n.behavior.state=n.behavior.state or 'Idle'
 n.behavior.activity=n.behavior.activity or 'Wandering'
 n.behavior.stateSince=n.behavior.stateSince or 0
 n.behavior.clearSince=n.behavior.clearSince
 n.behavior.prevState=n.behavior.prevState
 Tasks.ensure(n)
 Needs.ensure(n)
 return n.behavior
end
-- opts: clear=true when nothing hostile is perceived, memoryCtx=validation callbacks (Tasks.validateMemory).
function States.set(n,state,hour,reason,opts)
 local b=States.ensure(n)
 opts=opts or {}
 -- Fleeing always cools down through Careful first (§2.1.4).
 if b.state=='Fleeing' and state=='Idle' then state='Careful' end
 if b.state==state then
  if state=='Careful' and opts.clear and b.memoryTask and (not b.mainTask or b.mainTask.status~='Active') then
   Tasks.restoreMemory(n,hour,opts.memoryCtx)
  end
  return b
 end
 b.prevState=b.state
 b.state=state
 b.stateSince=hour or 0
 b.clearSince=nil
 b.stateReason=reason
 -- Danger/Flee interrupts main into memory.
 if (state=='Danger' or state=='Fleeing') and b.mainTask and b.mainTask.status=='Active' then
  Tasks.pauseToMemory(n,'threat:'..state,hour)
 end
 -- Leaving threat restores the memory task once the area is safe (Careful + clear, or Idle).
 if b.memoryTask and (b.prevState=='Danger' or b.prevState=='Fleeing' or b.prevState=='Careful')
     and (state=='Idle' or (state=='Careful' and opts.clear)) then
  Tasks.restoreMemory(n,hour,opts.memoryCtx)
 end
 return b
end
function States.setActivity(n,activity)
 local b=States.ensure(n)
 if not Activities.allowed(b.state,activity) then
  activity=Activities.pickForState(n,b.state,{})
 end
 b.activity=activity
 b.activitySince=b.activitySince or 0
 return activity
end
function States.evaluate(n,observation,hour)
 local b=States.ensure(n)
 observation=observation or {}
 local score,wanted=Danger.response(n,observation)
 local cfg=B.behavior
 local noisy=observation.alert or (observation.soundDanger or 0)>=(cfg.soundCarefulDanger or 3)
 local clear=(not observation.count or observation.count<=0) and not noisy
 if clear and not observation.playerHostile then
  if not b.clearSince then b.clearSince=hour or 0 end
  local clearFor=(hour or 0)-(b.clearSince or 0)
  if b.state=='Fleeing' and clearFor<(cfg.fleeClearSeconds/3600) then
   wanted='Fleeing'
  elseif b.state=='Careful' and clearFor<(cfg.carefulClearSeconds/3600) then
   wanted='Careful'
  elseif b.state=='Danger' and clearFor<(cfg.fleeClearSeconds/3600) then
   wanted=score>=cfg.dangerFightThreshold and 'Danger' or 'Careful'
  end
 else
  b.clearSince=nil
 end
 -- Zombies in careful range force at least Careful.
 if (observation.nearest or 99)<=cfg.carefulZombieRange and (observation.count or 0)>0 and wanted=='Idle' then
  wanted='Careful'
 end
 -- Dangerous sounds or shared group alerts keep the NPC careful without a visible threat.
 if wanted=='Idle' and noisy then wanted='Careful' end
 States.set(n,wanted,hour,observation.reason or ('score='..tostring(score)),
  {clear=clear and not observation.playerHostile,memoryCtx=observation.memoryCtx})
 b.dangerScore=score
 local ctx={
  have=observation.have,current=b.activity,
  canFight=wanted=='Danger' and score<cfg.dangerFleeThreshold,
  escape=observation.escape~=false,
  hide=Danger.hideReason(n,observation)~=nil,
  follow=b.mainTask and b.mainTask.type=='Following',
  guard=b.mainTask and b.mainTask.type=='Guarding',
  loot=b.mainTask and b.mainTask.type=='Looting',
  travel=b.mainTask and b.mainTask.type=='Traveling',
  patrol=b.mainTask and b.mainTask.type=='Patrolling',
  investigate=((observation.count or 0)>0 or observation.investigate) and wanted=='Careful',
  conversation=observation.conversation,
 }
 -- Main task drives activity when compatible.
 local act
 if b.mainTask and b.mainTask.status=='Active' and Activities.allowed(b.state,b.mainTask.type) then
  act=b.mainTask.type
 else
  act=Activities.pickForState(n,b.state,ctx)
 end
 -- Critical needs interrupt self-chosen work; player orders keep priority (§2.9).
 if b.state=='Idle' or b.state=='Careful' then
  local urgent,priority=Needs.urgent(n,observation.have)
  local playerTask=b.mainTask and b.mainTask.issuer~='self' and b.mainTask.issuer~='hint'
   and b.mainTask.issuer~='thinking'
  -- Brain tasks already weigh the same needs (Brain.score); only older self tasks are overridden.
  local brainTask=b.mainTask and b.mainTask.intention~=nil
  if urgent and priority>=2 and act~=urgent and not playerTask and not brainTask and Activities.allowed(b.state,urgent) then
   act=urgent
  end
 end
 -- Side activity while following (concept §2.5.9).
 if act=='Following' and b.sideTask and b.sideTask.sideActivity then
  b.sideActivity=b.sideTask.sideActivity
 elseif act=='Following' and observation.sideActivity then
  b.sideActivity=observation.sideActivity
 else
  b.sideActivity=nil
 end
 States.setActivity(n,act)
 return b
end
-- Map legacy Nearby mode strings onto concept states (compat).
function States.fromLegacyMode(mode)
 if mode=='combat' or mode=='panic' then return 'Danger' end
 if mode=='alert' or mode=='cautious' then return 'Careful' end
 if mode=='flee' then return 'Fleeing' end
 if mode=='follow' then return 'Idle' end
 return 'Idle'
end
function States.toLegacyMode(state,activity)
 if state=='Fleeing' then return 'flee' end
 if state=='Danger' then return activity=='Fighting' and 'combat' or 'panic' end
 if state=='Careful' then return 'alert' end
 if activity=='Following' then return 'follow' end
 if activity=='Guarding' or activity=='Patrolling' then return 'guard' end
 if activity=='Looting' then return 'loot' end
 if activity=='Resting' or activity=='Sleeping' then return 'rest' end
 if activity=='Conversation' then return 'talk' end
 return 'idle'
end
return States
