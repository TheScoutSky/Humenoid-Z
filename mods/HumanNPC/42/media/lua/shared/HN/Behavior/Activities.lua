-- Activity catalog + selection helpers (NPC Behavior §2.5).
local Needs=require 'HN/Behavior/Needs'
local Activities={
 Wandering={id='Wandering',interruptible=true,needsClear=false},
 Looting={id='Looting',interruptible=true,needsClear=false},
 Fighting={id='Fighting',interruptible=false,needsClear=true},
 Conversation={id='Conversation',interruptible=true,needsClear=true},
 Guarding={id='Guarding',interruptible=true,needsClear=false},
 Resting={id='Resting',interruptible=true,needsClear=true},
 Hiding={id='Hiding',interruptible=false,needsClear=true},
 Traveling={id='Traveling',interruptible=true,needsClear=false},
 Following={id='Following',interruptible=true,needsClear=false},
 Waiting={id='Waiting',interruptible=true,needsClear=false},
 Eating={id='Eating',interruptible=true,needsClear=true},
 Drinking={id='Drinking',interruptible=true,needsClear=true},
 Healing={id='Healing',interruptible=true,needsClear=true},
 Sleeping={id='Sleeping',interruptible=false,needsClear=true},
 Investigating={id='Investigating',interruptible=true,needsClear=false},
 Patrolling={id='Patrolling',interruptible=true,needsClear=false},
 Trading={id='Trading',interruptible=true,needsClear=true},
 Thinking={id='Thinking',interruptible=true,needsClear=true},
 -- Brain free-time activities (§2.10): keeping someone company, taking a breather.
 Socializing={id='Socializing',interruptible=true,needsClear=true},
 Relaxing={id='Relaxing',interruptible=true,needsClear=true},
}
local STATE_ALLOWED={
 Idle={'Wandering','Looting','Conversation','Guarding','Resting','Traveling','Following',
  'Waiting','Eating','Drinking','Healing','Sleeping','Investigating','Patrolling','Trading','Thinking',
  'Socializing','Relaxing'},
 Careful={'Wandering','Looting','Guarding','Resting','Hiding','Traveling','Following','Waiting',
  'Eating','Drinking','Healing','Investigating','Patrolling','Thinking'},
 Danger={'Fighting','Hiding','Traveling','Following','Healing'},
 Fleeing={'Hiding','Traveling','Healing'},
}
function Activities.allowed(state,activity)
 local list=STATE_ALLOWED[state or 'Idle'] or STATE_ALLOWED.Idle
 for _,a in ipairs(list) do if a==activity then return true end end
 return false
end
function Activities.get(id) return Activities[id] end
function Activities.fromTask(task)
 if not task then return 'Wandering' end
 return task.type or 'Wandering'
end
function Activities.pickIdle(n,ctx)
 local urgent=Needs.urgent(n,ctx and ctx.have)
 if urgent and Activities.allowed('Idle',urgent) then return urgent end
 if ctx and ctx.conversation then return 'Conversation' end
 if ctx and ctx.follow then return 'Following' end
 if ctx and ctx.guard then return 'Guarding' end
 if ctx and ctx.loot then return 'Looting' end
 if Needs.shouldRest(n) then return 'Resting' end
 if ctx and ctx.travel then return 'Traveling' end
 if ctx and ctx.patrol then return 'Patrolling' end
 if ctx and ctx.think then return 'Thinking' end
 return 'Wandering'
end
-- Reactions that end on their own and must not be carried over as "current work".
local TRANSIENT={Thinking=true,Investigating=true,Hiding=true,Waiting=true,Fighting=true,
 Eating=true,Drinking=true,Healing=true}
-- Careful keeps the running activity and only executes it more cautiously (§2.1.2).
function Activities.pickCareful(n,ctx)
 local urgent=Needs.urgent(n,ctx and ctx.have)
 if urgent and Activities.allowed('Careful',urgent) then return urgent end
 if ctx and ctx.hide then return 'Hiding' end
 if ctx and ctx.follow then return 'Following' end
 if ctx and ctx.investigate then return 'Investigating' end
 if ctx and ctx.loot then return 'Looting' end
 if ctx and ctx.guard then return 'Guarding' end
 if ctx and ctx.patrol then return 'Patrolling' end
 if ctx and ctx.travel then return 'Traveling' end
 local current=ctx and ctx.current
 if current and not TRANSIENT[current] and Activities.allowed('Careful',current) then return current end
 return 'Waiting'
end
function Activities.pickDanger(n,ctx)
 if ctx and ctx.hide then return 'Hiding' end
 if ctx and ctx.canFight then return 'Fighting' end
 if Needs.urgent(n,ctx and ctx.have)=='Healing' then return 'Healing' end
 if ctx and ctx.escape then return 'Traveling' end
 return 'Fighting'
end
function Activities.pickFleeing(n,ctx)
 if ctx and ctx.hide then return 'Hiding' end
 if not (ctx and ctx.escape) and Needs.urgent(n,ctx and ctx.have)=='Healing' then return 'Healing' end
 return 'Traveling'
end
function Activities.pickForState(n,state,ctx)
 if state=='Careful' then return Activities.pickCareful(n,ctx) end
 if state=='Danger' then return Activities.pickDanger(n,ctx) end
 if state=='Fleeing' then return Activities.pickFleeing(n,ctx) end
 return Activities.pickIdle(n,ctx)
end
return Activities
