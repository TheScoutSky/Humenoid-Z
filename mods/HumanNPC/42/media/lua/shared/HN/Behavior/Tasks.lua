-- Main / side / memory tasks (NPC Behavior §2.6).
local Tasks={}
local function copy(t)
 if type(t)~='table' then return t end
 local r={}; for k,v in pairs(t) do r[k]=copy(v) end; return r
end
Tasks.statuses={'Queued','Active','Paused','Completed','Failed','Rejected','Cancelled'}
function Tasks.ensure(n)
 n.behavior=n.behavior or {}
 n.behavior.mainTask=n.behavior.mainTask or nil
 n.behavior.sideTask=n.behavior.sideTask or nil
 n.behavior.memoryTask=n.behavior.memoryTask or nil
 n.behavior.nextTaskId=n.behavior.nextTaskId or 1
 return n.behavior
end
function Tasks.create(n,kind,fields)
 local b=Tasks.ensure(n)
 local t={
  id=b.nextTaskId,type=kind,slot=fields and fields.slot or 'main',
  issuer=fields and fields.issuer or 'self',
  target=fields and fields.target,
  targetPerson=fields and fields.targetPerson,
  position=fields and fields.position,
  tileID=fields and fields.tileID,
  priority=fields and fields.priority or 1,
  status='Queued',progress=fields and fields.progress or 0,
  started=fields and fields.started,timeout=fields and fields.timeout,
  cancelReason=nil,items=fields and fields.items,
  sideActivity=fields and fields.sideActivity,
 }
 b.nextTaskId=b.nextTaskId+1
 return t
end
function Tasks.setMain(n,task)
 local b=Tasks.ensure(n)
 if b.mainTask and b.mainTask.status=='Active' then
  Tasks.pauseToMemory(n,'replaced')
 end
 b.mainTask=task
 if task then task.status='Active'; task.slot='main' end
 return task
end
function Tasks.setSide(n,task)
 local b=Tasks.ensure(n)
 b.sideTask=task
 if task then task.status='Active'; task.slot='side' end
 return task
end
function Tasks.pauseToMemory(n,reason,hour)
 local b=Tasks.ensure(n)
 local main=b.mainTask
 if not main or main.status=='Completed' or main.status=='Failed' or main.status=='Cancelled' then return nil end
 local memory=copy(main)
 memory.status='Paused'
 memory.cancelReason=reason
 memory.pausedHour=hour
 memory.progress=main.progress or 0
 b.memoryTask=memory
 main.status='Paused'
 return memory
end
-- Self-issued memories older than this are no longer worth resuming.
Tasks.SELF_MEMORY_HOURS=2
-- ctx (all optional): targetExists(task), issuerValid(task), completed(task), hasResources(task).
function Tasks.validateMemory(n,memory,hour,ctx)
 ctx=ctx or {}
 if not memory then return false,'none' end
 local age=(hour and memory.pausedHour) and hour-memory.pausedHour or 0
 if memory.timeout and age>memory.timeout then return false,'expired','Failed' end
 if (memory.issuer=='self' or memory.issuer=='hint' or memory.issuer=='thinking')
     and age>Tasks.SELF_MEMORY_HOURS then return false,'stale','Cancelled' end
 if ctx.completed and ctx.completed(memory) then return false,'done elsewhere','Completed' end
 if ctx.targetExists and (memory.target or memory.targetPerson) and not ctx.targetExists(memory) then
  return false,'target gone','Failed'
 end
 if ctx.issuerValid and memory.issuer~='self' and not ctx.issuerValid(memory) then
  return false,'issuer gone','Cancelled'
 end
 if ctx.hasResources and memory.items and not ctx.hasResources(memory) then
  return false,'missing items','Rejected'
 end
 return true
end
function Tasks.restoreMemory(n,hour,ctx)
 local b=Tasks.ensure(n)
 local memory=b.memoryTask
 if not memory then return nil end
 local ok,reason,status=Tasks.validateMemory(n,memory,hour,ctx)
 if not ok then
  memory.status=status or 'Failed'; memory.cancelReason=reason
  b.lastDroppedMemory=memory; b.memoryTask=nil
  return nil,reason
 end
 memory.status='Active'
 memory.resumedHour=hour
 b.mainTask=memory
 b.memoryTask=nil
 return memory
end
function Tasks.finish(n,ok,reason)
 local b=Tasks.ensure(n)
 local main=b.mainTask
 if not main then return end
 main.status=ok and 'Completed' or 'Failed'
 main.cancelReason=reason
 b.mainTask=nil
end
function Tasks.cancel(n,reason)
 local b=Tasks.ensure(n)
 if b.mainTask then b.mainTask.status='Cancelled'; b.mainTask.cancelReason=reason; b.mainTask=nil end
 if b.sideTask then b.sideTask.status='Cancelled'; b.sideTask=nil end
end
-- Self-chosen work (brain, hints, LLM thinking) that a player order may replace.
function Tasks.isAutonomous(task)
 return task~=nil and (task.issuer=='self' or task.issuer=='hint' or task.issuer=='thinking')
end
function Tasks.fromLegacyQueue(n,opts)
 -- Bridge old Core.queue follow/wait/guard into behavior main tasks once.
 opts=opts or {}
 local b=Tasks.ensure(n)
 -- An order that left the queue (done, failed, cancelled) no longer holds the main slot.
 local main=b.mainTask
 if main and main.legacyId then
  local queued=false
  for _,entry in ipairs(n.queue or {}) do if entry.id==main.legacyId then queued=true end end
  if not queued then main.status='Completed'; b.mainTask=nil end
 end
 local q=n.queue and n.queue[1]
 if b.mainTask and not (q and Tasks.isAutonomous(b.mainTask)) then return b.mainTask end
 if not q then return nil end
 if opts.skipFollow and q.type=='follow' then return b.mainTask end
 local map={follow='Following',wait='Waiting',guard='Guarding',patrol='Patrolling',
  fetch='Looting',move='Traveling',rest='Resting',pickup='Looting',deliver='Traveling'}
 local kind=map[q.type]
 if not kind then return b.mainTask end
 local task=Tasks.create(n,kind,{
  issuer=q.player_id or 'player',priority=q.priority or 1,
  position=q.target and {x=q.target.x,y=q.target.y,z=q.target.z},
  target=q.target,sideActivity=q.sideActivity,started=q.started,
 })
 task.legacyId=q.id
 -- A player order replaces self-chosen work outright; it is not kept as a memory task.
 if b.mainTask then b.mainTask.status='Cancelled'; b.mainTask=nil end
 return Tasks.setMain(n,task)
end
return Tasks
