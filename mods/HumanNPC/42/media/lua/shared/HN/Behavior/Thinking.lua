-- Compact LLM decision tick (NPC Behavior §2.2.17 Thinking).
-- Minimal token use: short system prompt, tiny JSON, long cooldowns.
local Config=require 'HN/Config'
local Tasks=require 'HN/Behavior/Tasks'
local States=require 'HN/Behavior/States'
local Activities=require 'HN/Behavior/Activities'
local Needs=require 'HN/Behavior/Needs'
local Thinking={}
Thinking.OPTIONS={'Wandering','Looting','Resting','Guarding','Traveling','Investigating',
 'Eating','Drinking','Healing','Sleeping','Patrolling','Waiting','Hiding'}
Thinking.COOLDOWN_HOURS=0.35
Thinking.SESSION_BUDGET=8
Thinking.MIN_IDLE_HOURS=0.08
function Thinking.ensure(n)
 n.thinking=n.thinking or {lastHour=-100,budgetUsed=0,pending=false,lastDecision=nil}
 return n.thinking
end
function Thinking.should(n,hour,ctx)
 local t=Thinking.ensure(n)
 -- A request lost on save/load or a cleared slot must not block thinking forever.
 if t.pending and hour-(t.started or -100)<0.2 then return false,'pending' end
 if Config.ignoreMode then return false,'ignore' end
 if n.danger or n.playerAggressor or n.hostilePlayer then return false,'danger' end
 if n.interaction then return false,'busy' end
 if t.budgetUsed>=Thinking.SESSION_BUDGET then return false,'budget' end
 if hour-(t.lastHour or -100)<Thinking.COOLDOWN_HOURS then return false,'cooldown' end
 local b=n.behavior
 if b and b.mainTask and b.mainTask.issuer=='player' and b.mainTask.status=='Active' then
  return false,'player-task'
 end
 local Core=require 'HN/Core'
 local q=Core.next(n)
 if q and q.player_id then return false,'player-queue' end
 local idleFor=hour-(n.lastDecisionHour or n.createdHour or 0)
 if idleFor<Thinking.MIN_IDLE_HOURS and not (ctx and ctx.force) then return false,'too-soon' end
 if Needs.urgent(n) then return false,'urgent-need' end
 -- The brain decides on its own; the LLM only breaks genuine ties between its top motives.
 local brain=n.brain
 if brain and brain.intention and not brain.closeCall and not (ctx and ctx.force) then return false,'clear-choice' end
 return true
end
function Thinking.snapshot(n,counts,opts)
 opts=opts or {}
 counts=counts or {}
 local b=n.behavior or {}
 local state=b.state or 'Idle'
 local options={}
 for _,opt in ipairs(Thinking.OPTIONS) do
  if Activities.allowed(state,opt) then options[#options+1]=opt end
 end
 return {
  state=state,
  activity=b.activity or 'Wandering',
  needs={
   food=math.floor(n.needs.food or 0),hydration=math.floor(n.needs.hydration or 0),
   energy=math.floor(n.needs.energy or 0),pain=math.floor(n.needs.pain or 0),
  },
  emotions={fear=math.floor(n.emotions.fear or 0),anger=math.floor(n.emotions.anger or 0)},
  inventory={
   food=math.floor((counts.food or 0)*10)/10,water=math.floor((counts.water or 0)*10)/10,
   bandages=counts.bandages or 0,melee=(counts.melee or 0)>0,firearm=(counts.firearms or 0)>0,
  },
  threat=n.threatGroup and n.threatGroup.tier or 'none',
  options=options,
  lootedNearby=opts.lootedNearby==true,
  -- Brain motives (intention id + weight) and day form, so the tie-break stays in character.
  close=n.brain and n.brain.scores and {n.brain.scores[1],n.brain.scores[2],n.brain.scores[3]} or nil,
  form=n.brain and n.brain.formLabel or nil,
 }
end
function Thinking.begin(n,hour)
 local t=Thinking.ensure(n)
 t.pending=true
 t.lastHour=hour
 t.started=hour
 States.setActivity(n,'Thinking')
 n.nearbyState='Idle'
 n.status='Thinking about what to do next'
 return t
end
function Thinking.apply(n,decision,hour)
 local t=Thinking.ensure(n)
 t.pending=false
 t.budgetUsed=(t.budgetUsed or 0)+1
 t.lastDecision=decision
 n.lastDecisionHour=hour
 local activity=decision and decision.activity
 if type(activity)~='string' or not Activities[activity] or activity=='Thinking' or activity=='Fighting'
     or activity=='Conversation' or activity=='Following' or activity=='Trading' or activity=='Hiding' then
  activity='Wandering'
 end
 local state=(n.behavior and n.behavior.state) or 'Idle'
 if not Activities.allowed(state,activity) then activity='Wandering' end
 Tasks.setMain(n,Tasks.create(n,activity,{issuer='thinking',priority=1}))
 States.setActivity(n,activity)
 -- The brain keeps this choice for a while through its LLM bonus (Brain.LLM_BONUS).
 n.brain=n.brain or {}
 n.brain.llm={activity=activity,hour=hour}
 n.nearbyState=({
  Looting='Looting',Resting='Rest',Sleeping='Rest',Wandering='Wander',
  Guarding='Guard',Patrolling='Guard',Investigating='Observe',Hiding='Hide',
  Waiting='Idle',Traveling='Wander',Eating='Idle',Drinking='Idle',Healing='Idle',
 })[activity] or 'Wander'
 n.status='Decided to '..activity:lower()
 return activity
end
function Thinking.fail(n,hour,reason)
 Thinking.ensure(n).pending=false
 Thinking.apply(n,{activity='Wandering',reason=reason or 'fallback'},hour)
 -- A fallback is no LLM opinion; the brain gets no bonus for it.
 if n.brain then n.brain.llm=nil end
end
return Thinking
