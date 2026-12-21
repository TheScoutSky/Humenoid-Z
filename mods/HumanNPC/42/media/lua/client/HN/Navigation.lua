local Adapter=require 'HN/Adapter'
local LootMemory=require 'HN/Behavior/LootMemory'
local Places=require 'HN/Behavior/Places'
local Nav={}
Nav.SCAN_RADIUS=12
Nav.EXIT_RADIUS=16
Nav.MAX_NODES=1200
Nav.MAX_FLOORS=2
Nav.STUCK_SECONDS=4
Nav.PLAN_SECONDS=75
Nav.BLOCK_SECONDS=60
Nav.BAD_EDGE_SECONDS=180
Nav.VISIT_SECONDS=300
Nav.VISIT_CELL=3
Nav.MAX_REPATHS=2
Nav.BUSH_COST=4
Nav.TREE_COST=5
-- Long-range routes (§2.11): A* over the same edges, bounded by radius and node budget.
-- ponytail: weighted A* with a node budget; a room/cell graph if longer trips are ever needed.
Nav.ROUTE_RADIUS=48
Nav.ROUTE_NODES=3000
Nav.HEURISTIC=1.2
Nav.TRAVEL_LEGS=6
local COST={walk=1,door=2.5,climb=4,stairs=6}
local function now() return getTimestampMs()/1000 end
local function try(fn) local ok,value=pcall(fn); if ok then return value end end
local function key(x,y,z) return x..':'..y..':'..z end
Nav.key=key
local function edgeKey(ax,ay,bx,by,z)
 if ax<bx or (ax==bx and ay<by) then return ax..':'..ay..'>'..bx..':'..by..':'..z end
 return bx..':'..by..'>'..ax..':'..ay..':'..z
end
Nav.edgeKey=edgeKey
local function linkKey(a,b)
 local ka,kb=key(a.x,a.y,a.z),key(b.x,b.y,b.z)
 return ka<kb and 'S:'..ka..'>'..kb or 'S:'..kb..'>'..ka
end
local directions={{1,0},{0,1},{-1,0},{0,-1}}
local function square(x,y,z)
 local sq=getCell():getGridSquare(x,y,z)
 if sq and sq:getX()==x and sq:getY()==y and sq:getZ()==z then return sq end
end
Nav.square=square
local function hasType(sq,name)
 local kind=sq and IsoObjectType and IsoObjectType[name]
 return kind~=nil and sq.has~=nil and try(function() return sq:has(kind) end)==true
end
-- Vanilla stair geometry: stairsTN at (x,y,z) runs to stairsBN at (x,y+2,z); its landing is (x,y-1,z+1).
-- stairsTW at (x,y,z) runs to stairsBW at (x+2,y,z); its landing is (x-1,y,z+1).
local function stairFoot(x,y,z,dx,dy)
 local foot=square(x+dx*3,y+dy*3,z)
 if foot and try(function() return foot:isFree(false) end) then return {x=x+dx*3,y=y+dy*3,z=z} end
 return {x=x+dx*2,y=y+dy*2,z=z}
end
function Nav.stairLinks(x,y,z)
 local links={}
 if hasType(square(x,y+1,z-1),'stairsTN') then links[#links+1]=stairFoot(x,y+1,z-1,0,1) end
 if hasType(square(x+1,y,z-1),'stairsTW') then links[#links+1]=stairFoot(x+1,y,z-1,1,0) end
 if hasType(square(x,y-1,z),'stairsBN') and hasType(square(x,y-3,z),'stairsTN') then links[#links+1]={x=x,y=y-4,z=z+1} end
 if hasType(square(x-1,y,z),'stairsBW') and hasType(square(x-3,y,z),'stairsTW') then links[#links+1]={x=x-4,y=y,z=z+1} end
 return links
end
-- Bushes and trees slow walkers down; routes pay extra to go around them.
function Nav.vegetationCost(sq)
 if not sq then return 0 end
 if sq.HasTree and try(function() return sq:HasTree() end) then return Nav.TREE_COST end
 local objects=sq.getObjects and try(function() return sq:getObjects() end)
 if not objects or not objects.size then return 0 end
 for i=0,objects:size()-1 do
  local object=objects:get(i)
  local sprite=object and object.getSprite and try(function() return object:getSprite() end)
  local props=sprite and sprite.getProperties and try(function() return sprite:getProperties() end)
  if props and props.has and IsoFlagType and try(function() return props:has(IsoFlagType.canBeCut) end) then
   return Nav.BUSH_COST
  end
  local name=sprite and sprite.getName and try(function() return sprite:getName() end)
  if type(name)=='string' and (name:find('f_bushes',1,true) or name:find('vegetation_foliage',1,true)) then
   return Nav.BUSH_COST
  end
 end
 return 0
end
-- PZ stores walls, doors and fences on the north or west edge of a square.
local function edgeOwner(a,b)
 if b:getX()>a:getX() then return b,false end
 if b:getX()<a:getX() then return a,false end
 if b:getY()>a:getY() then return b,true end
 return a,true
end
-- B42 removed getDoor(boolean north); the square finds the door on the shared edge itself.
local function doorBetween(a,b)
 return try(function() return a:getDoorTo(b) end)
end
Nav.doorBetween=doorBetween
local function canOpen(door)
 if not door then return false end
 return try(function()
  return not door:IsOpen() and not door:isLocked() and not door:isLockedByKey()
   and not door:isBarricaded() and not door:isObstructed()
   and not (door:getModData() or {}).CustomLock
 end)==true
end
local function isLowFence(object)
 if not object then return false end
 if try(function() return object.isTallHoppable and object:isTallHoppable() end) then return false end
 local props=object.getProperties and try(function() return object:getProperties() end)
 if props and props.get and try(function() return props:get('FenceTypeHigh') end) then return false end
 if try(function() return object.isHoppable and object:isHoppable() end) then return true end
 return props and props.get and try(function() return props:get('FenceTypeLow') end) and true or false
end
-- true = north edge, false = west edge, nil = unknown orientation.
local function fenceNorth(object)
 local north=try(function() if object.isNorthHoppable then return object:isNorthHoppable() end end)
 if north~=nil then return north end
 local props=object.getProperties and try(function() return object:getProperties() end)
 if not props or not props.has then return nil end
 if try(function() return props:has('HoppableN') end) then return true end
 if try(function() return props:has('HoppableW') end) then return false end
 return nil
end
-- Low fence on the exact edge between two orthogonal neighbours (tall fences are not climbed).
function Nav.fenceBetween(a,b)
 if not a or not b then return nil end
 if try(function() return a:isWindowTo(b) end) then return nil end
 -- Edge lookups by neighbour (B42 has no getHoppableThumpable(boolean north) any more).
 local object=try(function() return a:getHoppableThumpableTo(b) end)
 if isLowFence(object) then return object end
 object=try(function() return a:getHoppableTo(b) end)
 if isLowFence(object) then return object end
 local owner,north=edgeOwner(a,b)
 local objects=owner.getObjects and try(function() return owner:getObjects() end)
 if objects and objects.size then
  for i=0,objects:size()-1 do
   local object=objects:get(i)
   if isLowFence(object) then
    local side=fenceNorth(object)
    if side==nil or side==north then return object end
   end
  end
 end
 return nil
end
local function standable(sq)
 if not sq or not try(function() return sq:isFree(false) end) then return false end
 if sq.TreatAsSolidFloor and not try(function() return sq:TreatAsSolidFloor() end) then return false end
 return true
end
function Nav.badEdge(n,ax,ay,bx,by,z)
 local expires=n and n.navBadEdges and n.navBadEdges[edgeKey(ax,ay,bx,by,z)]
 return expires~=nil and expires>now()
end
local function remember(n,id)
 n.navBadEdges=n.navBadEdges or {}
 local t=now(); local count=0
 for other,expires in pairs(n.navBadEdges) do
  if expires<=t then n.navBadEdges[other]=nil else count=count+1 end
 end
 if count<250 then n.navBadEdges[id]=t+Nav.BAD_EDGE_SECONDS end
end
function Nav.markBadEdge(n,ax,ay,bx,by,z)
 remember(n,edgeKey(ax,ay,bx,by,z))
end
function Nav.badLink(n,a,b)
 local expires=n and n.navBadEdges and n.navBadEdges[linkKey(a,b)]
 return expires~=nil and expires>now()
end
function Nav.markBadLink(n,a,b)
 remember(n,linkKey(a,b))
end
-- Edge kind between orthogonal neighbours: 'walk', 'door' (closed, openable), 'climb' or nil.
function Nav.edge(a,b,n)
 if not a or not b or not standable(b) then return nil end
 if n and Nav.badEdge(n,a:getX(),a:getY(),b:getX(),b:getY(),b:getZ()) then return nil end
 if try(function() return a:isWindowTo(b) end) then return nil end
 if not a:isBlockedTo(b) then return 'walk',COST.walk end
 local door=doorBetween(a,b)
 if door then
  if canOpen(door) then return 'door',COST.door end
  return nil
 end
 if Nav.fenceBetween(a,b) then return 'climb',COST.climb end
 return nil
end
local function push(heap,node)
 heap[#heap+1]=node; local i=#heap
 while i>1 do
  local parent=math.floor(i/2)
  if heap[parent].rank<=heap[i].rank then break end
  heap[parent],heap[i]=heap[i],heap[parent]; i=parent
 end
end
local function pop(heap)
 local top=heap[1]; local last=table.remove(heap)
 if #heap>0 then
  heap[1]=last; local i=1
  while true do
   local l,r,s=i*2,i*2+1,i
   if l<=#heap and heap[l].rank<heap[s].rank then s=l end
   if r<=#heap and heap[r].rank<heap[s].rank then s=r end
   if s==i then break end
   heap[s],heap[i]=heap[i],heap[s]; i=s
  end
 end
 return top
end
-- Cost-ordered search on walk/door/climb/stairs edges. Without opts.goal it is a Dijkstra flood fill
-- (Nav.scan); with opts.goal it is A* that stops at the first tile within opts.stop of the goal and
-- also reports the settled tile closest to it. opts.extra(x,y,z) adds cost per entered tile.
local function search(start,n,opts)
 local radius=opts.radius or Nav.SCAN_RADIUS
 local goal,stop,extra=opts.goal,opts.stop or 0,opts.extra
 local function h(x,y,z)
  if not goal then return 0 end
  return (math.abs(x-goal.x)+math.abs(y-goal.y))*Nav.HEURISTIC+math.abs(z-goal.z)*COST.stairs
 end
 local nodes,order,doors={},{},{}
 local root={x=start:getX(),y=start:getY(),z=start:getZ(),distance=0,steps=0,square=start}
 root.rank=h(root.x,root.y,root.z)
 nodes[key(root.x,root.y,root.z)]=root
 local heap={root}; local closed={}
 local vegetation={}
 local closest=root
 local function consider(node,x,y,z,sq,kind,cost)
  local nid=key(x,y,z)
  if closed[nid] or not kind then return end
  if vegetation[nid]==nil then vegetation[nid]=Nav.vegetationCost(sq)+(extra and extra(x,y,z) or 0) end
  local total=node.distance+cost+vegetation[nid]
  local old=nodes[nid]
  if not old or total<old.distance then
   nodes[nid]={x=x,y=y,z=z,square=sq,parent=node,distance=total,rank=total+h(x,y,z),steps=node.steps+1,
    climb=kind=='climb' or nil,door=kind=='door' or nil,stairs=kind=='stairs' or nil,
    hard=node.hard or kind~='walk' or nil}
   doors[nid]=kind=='door' and {node=node,x=x,y=y,z=z} or nil
   push(heap,nodes[nid])
  end
 end
 while #heap>0 and #order<(opts.maxNodes or Nav.MAX_NODES) do
  local node=pop(heap)
  local id=key(node.x,node.y,node.z)
  if not closed[id] and nodes[id]==node then
   closed[id]=true; order[#order+1]=node
   if goal then
    if node.z==goal.z and math.abs(node.x-goal.x)+math.abs(node.y-goal.y)<=stop then return nodes,order,doors,node,node end
    if node.rank-node.distance<closest.rank-closest.distance then closest=node end
   end
   for _,d in ipairs(directions) do
    local x,y=node.x+d[1],node.y+d[2]
    if math.abs(x-root.x)<=radius and math.abs(y-root.y)<=radius then
     local sq=square(x,y,node.z)
     consider(node,x,y,node.z,sq,Nav.edge(node.square,sq,n))
    end
   end
   if IsoObjectType then
    for _,link in ipairs(Nav.stairLinks(node.x,node.y,node.z)) do
     if math.abs(link.z-root.z)<=Nav.MAX_FLOORS and math.abs(link.x-root.x)<=radius+4
         and math.abs(link.y-root.y)<=radius+4 and not Nav.badLink(n,node,link) then
      local sq=square(link.x,link.y,link.z)
      if standable(sq) then consider(node,link.x,link.y,link.z,sq,'stairs',COST.stairs) end
     end
    end
   end
  end
 end
 return nodes,order,doors,nil,closest
end
-- Cost-ordered flood fill around the actor. Returns nodes by key, nodes in cost order, door frontiers.
function Nav.scan(actor,radius,n)
 local start=actor:getSquare()
 if not start then return {},{},{} end
 local nodes,order,doors=search(start,n,{radius=radius})
 return nodes,order,doors
end
-- Long-range route (§2.11): A* towards a target beyond the local scan that detours around remembered
-- danger zones. Plans the full route, or a partial one to the reachable tile closest to the target.
function Nav.route(actor,n,target,id,opts)
 opts=opts or {}
 local start=actor:getSquare()
 if not start then return nil end
 local zones=Places.dangers(n,LootMemory.hour())
 local reach=math.max(math.abs(target.x-start:getX()),math.abs(target.y-start:getY()))+8
 local _,_,_,found,closest=search(start,n,{goal=target,stop=opts.stop or (opts.approach and 1 or 0),
  radius=math.min(Nav.ROUTE_RADIUS,reach),maxNodes=Nav.ROUTE_NODES,
  extra=#zones>0 and function(x,y,z) return Places.dangerCost(zones,x,y,z) end or nil})
 local goal=found
 if not goal and opts.nearest and closest then
  local function gap(x,y) return math.abs(x-target.x)+math.abs(y-target.y) end
  -- Only walk a partial route that gets meaningfully closer.
  if gap(closest.x,closest.y)<=gap(start:getX(),start:getY())-3 then goal=closest end
 end
 if not goal or not goal.parent then return nil end
 return Nav.plan(n,goal,id,nil,{purpose=opts.purpose,target={x=target.x,y=target.y,z=target.z},
  approach=opts.approach,nearest=opts.nearest,repaths=opts.repaths,started=opts.started,
  walkType=opts.walkType,route=true,stop=opts.stop,partial=found==nil})
end
-- Best reachable node from which a (usually non-walkable) container square can be touched.
function Nav.approach(nodes,sq)
 local best=nodes[key(sq:getX(),sq:getY(),sq:getZ())]
 for _,d in ipairs(directions) do
  local node=nodes[key(sq:getX()+d[1],sq:getY()+d[2],sq:getZ())]
  if node and not node.square:isBlockedTo(sq) and not try(function() return node.square:isWindowTo(sq) end)
      and (not best or node.distance<best.distance) then best=node end
 end
 return best
end
function Nav.blocked(n,id)
 n.navBlocked=n.navBlocked or {}
 local t=now()
 for k,untilTime in pairs(n.navBlocked) do if untilTime<=t then n.navBlocked[k]=nil end end
 return (n.navBlocked[id] or 0)>t
end
local function visitKey(x,y,z)
 return math.floor(x/Nav.VISIT_CELL)..':'..math.floor(y/Nav.VISIT_CELL)..':'..z
end
function Nav.markVisited(n,x,y,z)
 n.navVisited=n.navVisited or {}
 n.navVisited[visitKey(x,y,z)]=now()+Nav.VISIT_SECONDS
end
function Nav.visited(n,x,y,z)
 local expires=n.navVisited and n.navVisited[visitKey(x,y,z)]
 return expires~=nil and expires>now()
end
function Nav.plan(n,node,id,door,opts)
 opts=opts or {}
 local path={}; local at=node
 while at and at.parent do
  table.insert(path,1,{x=at.x,y=at.y,z=at.z,climb=at.climb==true,door=at.door==true,stairs=at.stairs==true})
  at=at.parent
 end
 local t=now()
 n.navPlan={id=id,path=path,index=1,goal={x=node.x,y=node.y,z=node.z},door=door,
  origin=at and {x=at.x,y=at.y,z=at.z} or nil,purpose=opts.purpose,target=opts.target,
  approach=opts.approach,nearest=opts.nearest,radius=opts.radius,repaths=opts.repaths or 0,
  walkType=opts.walkType,progress=t,started=opts.started or t,lastStep=t,
  route=opts.route,stop=opts.stop,partial=opts.partial}
 return n.navPlan
end
-- Plan to a tile, to a container approach tile, or (nearest=true) as close as possible to it.
function Nav.planTo(actor,n,target,id,opts)
 opts=opts or {}
 local start=actor:getSquare()
 -- Targets beyond the local scan (or other floors far away) use the long-range A* route.
 if opts.route or (start and (math.abs(target.x-start:getX())>Nav.SCAN_RADIUS
     or math.abs(target.y-start:getY())>Nav.SCAN_RADIUS or math.abs(target.z-start:getZ())>Nav.MAX_FLOORS)) then
  return Nav.route(actor,n,target,id,opts)
 end
 local nodes,order=Nav.scan(actor,opts.radius,n)
 local goal
 if opts.approach then
  local sq=square(target.x,target.y,target.z)
  goal=sq and Nav.approach(nodes,sq)
 else
  goal=nodes[key(target.x,target.y,target.z)]
 end
 if not goal and opts.nearest then
  local bestScore
  for _,node in ipairs(order) do
   local score=math.sqrt((node.x-target.x)^2+(node.y-target.y)^2)+node.distance*0.15
   if not bestScore or score<bestScore then goal,bestScore=node,score end
  end
  if goal and not goal.parent then goal=nil end
 end
 if not goal then return nil end
 return Nav.plan(n,goal,id,nil,{purpose=opts.purpose,target={x=target.x,y=target.y,z=target.z},
  approach=opts.approach,nearest=opts.nearest,radius=opts.radius,repaths=opts.repaths,started=opts.started,
  walkType=opts.walkType})
end
function Nav.repath(actor,n)
 local plan=n.navPlan
 if not plan or (plan.repaths or 0)>=Nav.MAX_REPATHS then return false end
 local target=plan.target or plan.goal
 local door=plan.door
 local fresh=Nav.planTo(actor,n,target,plan.id,{purpose=plan.purpose,approach=plan.approach,
  nearest=plan.nearest,radius=plan.radius,repaths=(plan.repaths or 0)+1,started=plan.started,walkType=plan.walkType,
  route=plan.route,stop=plan.stop})
 if not fresh then n.navPlan=plan; return false end
 fresh.door=door
 n.status='Finding another way around'
 return true
end
function Nav.fail(actor,n)
 local plan=n.navPlan
 if plan and plan.id then n.navBlocked=n.navBlocked or {}; n.navBlocked[plan.id]=now()+Nav.BLOCK_SECONDS end
 n.navPlan=nil
 if not plan or plan.purpose~='regroup' then n.nearbyTarget=nil; n.lootSession=nil end
 -- Repeated failures on an upper or basement floor: head for the remembered exits.
 local sq=actor:getSquare()
 local info=sq and sq:getZ()~=0 and LootMemory.info(sq)
 if info and not info.outdoors and info.buildingID then
  n.navFloorFails=(n.navFloorFails or 0)+1
  if n.navFloorFails>=2 and not n.navLeaving then
   n.navLeaving={building=info.buildingID,since=now()}; n.navFloorFails=0
  end
 end
 Adapter.clearMovement(actor)
 n.status='Trying another route or supply source'
end
function Nav.takeRecovery(n)
 local task=n.navRecovery; n.navRecovery=nil
 return task and {task} or {}
end
local function manhattan(sq,p) return math.abs(sq:getX()-p.x)+math.abs(sq:getY()-p.y) end
local function samePoint(sq,p) return sq:getX()==p.x and sq:getY()==p.y and sq:getZ()==p.z end
-- The edge the walker is failing to cross: from the current tile to the next planned tile.
local function blockingEdge(plan,from)
 local path=plan.path
 local point=path[plan.index]
 if point and point.stairs then return point,path[plan.index-1] or plan.origin end
 for i=1,#path do
  if samePoint(from,path[i]) then return path[i+1],path[i] end
 end
 for i=math.min(#path,plan.index),1,-1 do
  if manhattan(from,path[i])==1 and from:getZ()==path[i].z then return path[i],nil end
 end
 return nil
end
local function climbing(actor)
 local state=actor.getActionStateName and try(function() return actor:getActionStateName() end)
 return type(state)=='string' and state:lower():find('climb',1,true)~=nil
end
function Nav.stuck(actor,n)
 local plan=n.navPlan; if not plan then return end
 local from=actor:getSquare()
 -- Only learn bad edges while the plan is actively driven (not a stale plan from another state).
 if from and now()-(plan.lastStep or 0)<3 then
  local target,source=blockingEdge(plan,from)
  if target and target.stairs and source then Nav.markBadLink(n,source,target)
  elseif target and target.z==from:getZ() then
   Nav.markBadEdge(n,from:getX(),from:getY(),target.x,target.y,target.z)
  end
 end
 Adapter.clearMovement(actor)
 if Nav.repath(actor,n) then return end
 local point=plan.path[plan.index] or plan.goal
 local recovery=Nav.tryClimbStuck(actor,n,point.x+0.5,point.y+0.5)
  or Nav.trySideStep(actor,n,point.x+0.5,point.y+0.5)
 Nav.fail(actor,n)
 n.navRecovery=recovery
end
-- Progress = getting closer to the current waypoint. Moving back and forth does not count.
function Nav.monitor(actor,n)
 local plan=n.navPlan; if not plan then return end
 local t=now()
 Nav.markVisited(n,actor:getX(),actor:getY(),actor:getZ())
 local watch=math.max(plan.index,plan.moveIndex or 0)
 local point=plan.path[watch] or plan.path[plan.index] or plan.goal
 local d=math.sqrt((actor:getX()-point.x-0.5)^2+(actor:getY()-point.y-0.5)^2)
 local watchKey=plan.index..':'..watch
 if plan.watchKey~=watchKey or climbing(actor) then
  plan.watchKey=watchKey; plan.best=d; plan.progress=t
 elseif not plan.best or d<plan.best-0.25 then
  plan.best=d; plan.progress=t
 end
 local idle=t-plan.progress
 -- Long routes get time in proportion to their length.
 if idle>Nav.STUCK_SECONDS*2 or t-plan.started>math.max(Nav.PLAN_SECONDS,#plan.path*2.5) then Nav.fail(actor,n); return end
 if idle>Nav.STUCK_SECONDS then Nav.stuck(actor,n) end
end
local function reroute(actor,n,from,point)
 Nav.markBadEdge(n,from:getX(),from:getY(),point.x,point.y,point.z)
 Adapter.clearMovement(actor)
 if Nav.repath(actor,n) then return Nav.step(actor,n) end
 Nav.fail(actor,n)
 return Nav.takeRecovery(n),false
end
local function near(actor,p,radius)
 return actor:getZ()==p.z and (actor:getX()-p.x-0.5)^2+(actor:getY()-p.y-0.5)^2<radius*radius
end
local function arrive(actor,n,plan)
 if plan.door then
  local from=square(plan.goal.x,plan.goal.y,plan.goal.z)
  local to=square(plan.door.x,plan.door.y,plan.door.z)
  local door=from and to and doorBetween(from,to)
  if canOpen(door) then Adapter.toggleDoor(actor,door) end
 end
 Nav.markVisited(n,plan.goal.x,plan.goal.y,plan.goal.z)
 if plan.origin then
  local dx,dy=plan.goal.x-plan.origin.x,plan.goal.y-plan.origin.y
  local length=math.sqrt(dx*dx+dy*dy)
  if length>0 then n.navHeading={x=dx/length,y=dy/length} end
 end
 n.navPlan=nil
 return {},true
end
function Nav.step(actor,n)
 if not n.navPlan then return Nav.takeRecovery(n),false end
 n.navPlan.lastStep=now()
 Nav.monitor(actor,n)
 local plan=n.navPlan
 if not plan then return Nav.takeRecovery(n),false end
 plan.lastStep=now()
 local path=plan.path
 while path[plan.index] and near(actor,path[plan.index],0.65) do plan.index=plan.index+1 end
 local from=actor:getSquare()
 if from then
  -- The walker may cut ahead; standing on a later walk tile counts as reaching it.
  for i=math.min(#path,plan.index+6),plan.index,-1 do
   local nextPoint=path[i+1]
   if samePoint(from,path[i]) and not (nextPoint and (nextPoint.climb or nextPoint.door or nextPoint.stairs)) then
    plan.index=i+1; break
   end
  end
 end
 local point=path[plan.index]
 if not point then return arrive(actor,n,plan) end
 if not from then Nav.fail(actor,n); return {},false end
 local to=square(point.x,point.y,point.z)
 if not to then Nav.fail(actor,n); return {},false end
 if point.stairs and from:getZ()~=point.z then
  -- The vanilla walker climbs the staircase; start from the tile in front of it.
  local prev=path[plan.index-1] or plan.origin
  if prev and prev.z==from:getZ() and manhattan(from,prev)>1 then
   local task=Adapter.move(actor,prev.x+0.5,prev.y+0.5,prev.z,'Walk')
   task.time=160; task.hnAutonomy=true
   plan.moveIndex=plan.index
   return {task},false
  end
  n.status='Taking the stairs'
  plan.moveIndex=plan.index
  local task=Adapter.move(actor,point.x+0.5,point.y+0.5,point.z,'Walk')
  task.time=260; task.hnAutonomy=true
  return {task},false
 end
 local adjacent=from:getZ()==point.z and manhattan(from,point)==1
 if adjacent then
  local kind=Nav.edge(from,to)
  if not kind then return reroute(actor,n,from,point) end
  if kind=='door' then
   plan.doorTries=(plan.doorTries or 0)+1
   if plan.doorTries>3 then return reroute(actor,n,from,point) end
   if actor.faceLocationF then actor:faceLocationF(point.x+0.5,point.y+0.5) end
   local door=doorBetween(from,to)
   if door then Adapter.toggleDoor(actor,door) end
   n.status='Opening a door'
   plan.progress=now()
   return {},false
  end
  if kind=='climb' then
   n.status='Climbing over a fence'
   local task=Adapter.climbFence(actor,from,to)
   plan.index=plan.index+1
   plan.progress=now()
   return {task},false
  end
 elseif point.climb or point.door then
  -- Doors and fences are crossed from the planned tile in front of them.
  local prev=path[plan.index-1] or plan.origin
  if prev and not samePoint(from,prev) then
   local task=Adapter.move(actor,prev.x+0.5,prev.y+0.5,prev.z,plan.walkType or 'Walk')
   task.time=160; task.hnAutonomy=true
   return {task},false
  end
  return reroute(actor,n,from,point)
 end
 -- Coalesce only a straight run that continues the actor's own heading; plan.index stays on
 -- the first unreached tile so a failed move never skips route tiles.
 local stop=plan.index
 if adjacent then
  local dx,dy=point.x-from:getX(),point.y-from:getY()
  while path[stop+1] and not path[stop+1].climb and not path[stop+1].door and not path[stop+1].stairs
      and stop-plan.index<4
      and path[stop+1].x-path[stop].x==dx and path[stop+1].y-path[stop].y==dy do stop=stop+1 end
 end
 local goal=path[stop]
 if not standable(square(goal.x,goal.y,goal.z)) then
  if stop==plan.index then return reroute(actor,n,from,point) end
  stop=plan.index; goal=point
 end
 plan.moveIndex=stop
 local task=Adapter.move(actor,goal.x+0.5,goal.y+0.5,goal.z,plan.walkType or 'Walk')
 task.time=160; task.hnAutonomy=true
 return {task},false
end
local function pos(sq) return {x=sq:getX(),y=sq:getY(),z=sq:getZ()} end
local function insideInfo(sq)
 local info=sq and LootMemory.info(sq)
 if info and not info.outdoors and info.buildingID then return info end
end
-- Landing tile on floor z (the tile above a staircase top) closest to x,y.
local function landingNear(x,y,z)
 local best,bestD
 for dx=-3,3 do for dy=-3,3 do
  for _,link in ipairs(Nav.stairLinks(x+dx,y+dy,z)) do
   if link.z<z and (not bestD or dx*dx+dy*dy<bestD) then best,bestD={x=x+dx,y=y+dy,z=z},dx*dx+dy*dy end
  end
 end end
 return best
end
-- Exit point of one floor: where to stand ('at') and where that exit leads ('next').
function Nav.rememberExit(n,buildingID,z,exit)
 if not buildingID or not exit or not exit.at then return end
 n.navExits=n.navExits or {}
 local floors=n.navExits[buildingID]
 if not floors then
  local count,oldestID,oldest=0
  for id,entry in pairs(n.navExits) do
   count=count+1
   if not oldest or (entry.stamp or 0)<oldest then oldestID,oldest=id,entry.stamp or 0 end
  end
  if count>=40 and oldestID then n.navExits[oldestID]=nil end
  floors={}; n.navExits[buildingID]=floors
 end
 floors.stamp=now()
 floors[tostring(z)]=exit
end
function Nav.exitFor(n,buildingID,z)
 local floors=buildingID and n.navExits and n.navExits[buildingID]
 return floors and floors[tostring(z)]
end
-- Called once per second: remembers how the NPC entered each building and floor.
function Nav.track(actor,n)
 local sq=actor:getSquare(); if not sq then return end
 local here=pos(sq)
 local info=insideInfo(sq)
 local building=info and info.buildingID or nil
 local last=n.navLast
 if info then LootMemory.noteEntered(n,info,LootMemory.hour()) end
 if last and math.abs(here.x-last.x)+math.abs(here.y-last.y)<=8 then
  if here.z>last.z then
   local at=landingNear(here.x,here.y,here.z) or here
   Nav.rememberExit(n,building or last.building,here.z,{kind='stairs',at=at,next={x=last.x,y=last.y,z=last.z}})
  elseif here.z<last.z then
   local at=landingNear(last.x,last.y,last.z) or {x=last.x,y=last.y,z=last.z}
   Nav.rememberExit(n,last.building or building,last.z,{kind='stairs',at=at,next=here})
  elseif building and last.building~=building then
   Nav.rememberExit(n,building,here.z,{kind='door',at=here,next={x=last.x,y=last.y,z=last.z}})
  elseif last.building and not building then
   Nav.rememberExit(n,last.building,last.z,{kind='door',at={x=last.x,y=last.y,z=last.z},next=here})
   if n.navLeaving and n.navLeaving.building==last.building then n.navLeaving=nil end
  end
 end
 n.navLast={x=here.x,y=here.y,z=here.z,building=building}
end
-- Plans one floor at a time: upper floor -> stairs down, ground floor -> door outside.
function Nav.planExit(actor,n)
 local sq=actor:getSquare()
 local info=insideInfo(sq)
 if not info then return nil end
 local z=sq:getZ()
 local nodes,order=Nav.scan(actor,Nav.EXIT_RADIUS,n)
 local goal
 local exit=Nav.exitFor(n,info.buildingID,z)
 if exit then
  if exit.kind=='stairs' then
   for _,link in ipairs(Nav.stairLinks(exit.at.x,exit.at.y,exit.at.z)) do
    if link.z<z then goal=nodes[key(link.x,link.y,link.z)] or goal end
   end
  end
  goal=goal or nodes[key(exit.next.x,exit.next.y,exit.next.z)]
  if not goal then n.navExits[info.buildingID][tostring(z)]=nil end
 end
 if not goal then
  for _,node in ipairs(order) do
   if z>0 and node.z<z then goal=node; break end
   if z<0 and node.z>z then goal=node; break end
   if z==0 and node.z==z and not insideInfo(node.square) then goal=node; break end
  end
 end
 if not goal or not goal.parent then return nil end
 local plan=Nav.plan(n,goal,'exit:'..key(goal.x,goal.y,goal.z),nil,
  {purpose='exit',target={x=goal.x,y=goal.y,z=goal.z},radius=Nav.EXIT_RADIUS})
 n.status=goal.z~=z and 'Taking the stairs out of this floor' or 'Leaving the building'
 return plan
end
function Nav.leave(actor,n)
 local info=insideInfo(actor:getSquare())
 if not info then n.navLeaving=nil; return false end
 n.navLeaving={building=info.buildingID,since=now()}
 return true
end
-- opts.purpose: 'loot' (avoid looted rooms/buildings), 'shelter', 'bed' or 'wander'.
function Nav.explore(actor,n,opts)
 opts=opts or {}
 if n.navPlan then return Nav.step(actor,n) end
 if n.navRecovery then return Nav.takeRecovery(n),false end
 if now()<(n.navRetryAt or 0) then return {},false end
 local stay=opts.purpose=='shelter' or opts.purpose=='bed'
 if n.navLeaving and not stay then
  local info=insideInfo(actor:getSquare())
  if not info or info.buildingID~=n.navLeaving.building or now()-n.navLeaving.since>180 then
   n.navLeaving=nil
  elseif Nav.planExit(actor,n) then
   return Nav.step(actor,n)
  else
   n.navLeaving=nil
  end
 end
 local hour=LootMemory.hour()
 if opts.purpose=='loot' then
  LootMemory.prune(n,hour)
  local here=insideInfo(actor:getSquare())
  local looted,scope=LootMemory.isLootedInfo(n,here,hour)
  if looted and scope=='building' and Nav.leave(actor,n) and Nav.planExit(actor,n) then
   return Nav.step(actor,n)
  end
 end
 local t=now()
 for id,expires in pairs(n.navVisited or {}) do if expires<=t then n.navVisited[id]=nil end end
 Nav.blocked(n,'')
 local nodes,order=Nav.scan(actor,Nav.SCAN_RADIUS,n)
 local root=order[1]
 local heading=n.navHeading
 local zones=Places.dangers(n,hour)
 local best,bestID,bestScore
 for _,node in ipairs(order) do
  local id=key(node.x,node.y,node.z)
  if node.steps>=3 and not ((n.navBlocked or {})[id]) then
   local score=math.min(node.distance,12)*0.5
   if Nav.visited(n,node.x,node.y,node.z) then score=score-25 end
   local room=node.square.getRoom and try(function() return node.square:getRoom() end)
   if opts.purpose=='loot' then
    local looted,scope=LootMemory.isLooted(n,node.square,hour,true)
    if looted then score=score-(scope=='building' and 30 or scope=='floor' and 22 or 18)
    elseif room then score=score+10 end
   elseif room then
    score=score+(stay and 10 or 4)
   end
   if node.door then score=score+5 end
   if #zones>0 and Places.dangerCost(zones,node.x,node.y,node.z)>0 then score=score-30 end
   if heading and root then
    local dx,dy=node.x-root.x,node.y-root.y
    local length=math.sqrt(dx*dx+dy*dy)
    if length>0 then score=score+(dx*heading.x+dy*heading.y)/length*3 end
   end
   score=score+((node.x*13+node.y*7+(tonumber(n.id) or 0))%11)/10
   if not bestScore or score>bestScore then best,bestID,bestScore=node,id,score end
  end
 end
 -- Nothing new left in this building: walk out the way we came instead of circling inside.
 if not stay and (not bestScore or bestScore<0) and Nav.leave(actor,n) and Nav.planExit(actor,n) then
  return Nav.step(actor,n)
 end
 if not best then n.status='No safe route nearby'; n.navRetryAt=now()+3; return {},false end
 Nav.plan(n,best,bestID,nil,{purpose=opts.purpose or 'wander'})
 return Nav.step(actor,n)
end
-- Walk to a far target leg by leg: each leg is an A* route (often partial); finishing a partial leg
-- plans the next one from there. Returns tasks and 'moving' | 'arrived' | 'failed'.
function Nav.travel(actor,n,target,id,opts)
 opts=opts or {}
 local sq=actor:getSquare()
 if not sq then return {},'failed' end
 local stop=opts.stop or 1
 local function giveUp()
  n.navBlocked=n.navBlocked or {}; n.navBlocked[id]=now()+Nav.BLOCK_SECONDS*3
  n.navTravel=nil
  return {},'failed'
 end
 if sq:getZ()==target.z and math.abs(sq:getX()-target.x)+math.abs(sq:getY()-target.y)<=stop then
  if n.navPlan and n.navPlan.id==id then n.navPlan=nil end
  n.navTravel=nil
  return {},'arrived'
 end
 if n.navPlan and n.navPlan.id==id then
  local steps,done=Nav.step(actor,n)
  if not done then return steps,'moving' end
 end
 if Nav.blocked(n,id) then return {},'failed' end
 local trip=n.navTravel
 if not trip or trip.id~=id then trip={id=id,legs=0}; n.navTravel=trip end
 local gap=math.abs(sq:getX()-target.x)+math.abs(sq:getY()-target.y)+math.abs(sq:getZ()-target.z)*4
 -- A leg that brought us no closer, or too many legs: this target is out of reach for now.
 if trip.legs>=Nav.TRAVEL_LEGS or (trip.gap and gap>=trip.gap-1) then return giveUp() end
 trip.legs=trip.legs+1; trip.gap=gap
 if not Nav.planTo(actor,n,target,id,{nearest=true,route=true,stop=stop,purpose=opts.purpose or 'travel',
     walkType=opts.walkType}) then
  return giveUp()
 end
 return Nav.step(actor,n),'moving'
end
-- When movement is stalled against a low fence, climb it instead of repathing forever.
function Nav.tryClimbStuck(actor,n,towardX,towardY)
 local from=actor:getSquare(); if not from then return nil end
 local best,bestDist
 for _,d in ipairs(directions) do
  local sq=square(from:getX()+d[1],from:getY()+d[2],from:getZ())
  if sq and standable(sq) and from:isBlockedTo(sq) and Nav.fenceBetween(from,sq)
      and not Nav.badEdge(n,from:getX(),from:getY(),sq:getX(),sq:getY(),sq:getZ()) then
   local dx=(towardX or actor:getX())-(sq:getX()+0.5)
   local dy=(towardY or actor:getY())-(sq:getY()+0.5)
   local score=dx*dx+dy*dy
   if not bestDist or score<bestDist then best,bestDist=sq,score end
  end
 end
 if not best then return nil end
 n.status='Climbing over a fence'
 return Adapter.climbFence(actor,from,best)
end
-- Step to a nearby reachable open tile (walk edges only), preferring distance from the stuck spot.
function Nav.trySideStep(actor,n,towardX,towardY)
 if not actor:getSquare() then return nil end
 local _,order=Nav.scan(actor,3,n)
 local ax,ay=actor:getX(),actor:getY()
 local nudge=(n and n.stuckNudge or 0)+(tonumber(n and n.id) or 0)
 local best,bestScore
 for _,node in ipairs(order) do
  if node.steps>=2 and not node.hard then
   local cx,cy=node.x+0.5,node.y+0.5
   local score=math.sqrt((cx-ax)^2+(cy-ay)^2)-node.distance*0.3
   if towardX and towardY then score=score-math.sqrt((cx-towardX)^2+(cy-towardY)^2)*0.25 end
   score=score+((node.x*7+node.y*13+nudge)%5)/10
   if not bestScore or score>bestScore then best,bestScore=node,score end
  end
 end
 if not best then return nil end
 n.stuckNudge=(n.stuckNudge or 0)+1
 return Adapter.move(actor,best.x+0.5,best.y+0.5,best.z,'Walk')
end
-- Combined unstick: climb fence, else side-step to open floor; drops a stale plan.
function Nav.unstick(actor,n,towardX,towardY)
 local climb=Nav.tryClimbStuck(actor,n,towardX,towardY)
 if climb then return climb,'climb' end
 local side=Nav.trySideStep(actor,n,towardX,towardY)
 if n.navPlan and n.navPlan.purpose~='regroup' then Nav.fail(actor,n) end
 if side then return side,'sidestep' end
 return nil
end
return Nav
