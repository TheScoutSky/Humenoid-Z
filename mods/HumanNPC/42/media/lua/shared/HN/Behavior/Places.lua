-- Cognitive map (NPC Behavior §2.11): places the NPC has seen and may return to later.
-- Supplies, water sources and beds are destinations; danger zones make routes and exploring detour.
local Places={}
Places.MAX=48
Places.HOURS={food=72,water=72,medical=72,weapon=72,waterSource=240,bed=240,danger=2}
Places.DANGER_RADIUS=10
function Places.ensure(n) n.places=n.places or {}; return n.places end
local function near(p,kind,x,y,z,r)
 return p.kind==kind and p.z==z and math.abs(p.x-x)<=r and math.abs(p.y-y)<=r
end
function Places.prune(n,hour)
 local list=Places.ensure(n)
 for i=#list,1,-1 do if (list[i].expires or 0)<=hour then table.remove(list,i) end end
 return list
end
-- Remember (or refresh) a place; nearby entries of the same kind merge.
function Places.note(n,kind,x,y,z,hour,radius)
 local list=Places.prune(n,hour)
 x,y,z=math.floor(x),math.floor(y),z or 0
 local expires=hour+(Places.HOURS[kind] or 24)
 for _,p in ipairs(list) do
  if near(p,kind,x,y,z,kind=='danger' and 6 or 2) then
   p.expires=expires; p.hour=hour; p.radius=radius or p.radius
   if kind=='danger' then p.x,p.y=x,y end
   return p
  end
 end
 local p={kind=kind,x=x,y=y,z=z,hour=hour,expires=expires,radius=radius}
 list[#list+1]=p
 if #list>Places.MAX then table.remove(list,1) end
 return p
end
function Places.forget(n,place)
 local list=Places.ensure(n)
 for i=#list,1,-1 do
  if place and near(list[i],place.kind,place.x,place.y,place.z,2) then table.remove(list,i) end
 end
end
-- Nearest remembered place of one of the kinds (a set) within maxDistance tiles; other floors cost extra.
function Places.best(n,kinds,x,y,z,hour,maxDistance)
 local best,bestD
 for _,p in ipairs(Places.prune(n,hour)) do
  if kinds[p.kind] then
   local d=math.sqrt((p.x-x)^2+(p.y-y)^2)+math.abs(p.z-(z or 0))*8
   if d<=(maxDistance or 60) and (not bestD or d<bestD) then best,bestD=p,d end
  end
 end
 return best,bestD
end
function Places.dangers(n,hour)
 local zones={}
 for _,p in ipairs(Places.prune(n,hour)) do if p.kind=='danger' then zones[#zones+1]=p end end
 return zones
end
-- Extra path cost per tile inside remembered danger zones (0 outside).
function Places.dangerCost(zones,x,y,z)
 local cost=0
 for _,p in ipairs(zones) do
  if p.z==z then
   local r=p.radius or Places.DANGER_RADIUS
   local d=math.sqrt((p.x-x)^2+(p.y-y)^2)
   if d<r then cost=cost+(r-d)*2 end
  end
 end
 return cost
end
-- Where the NPC last slept in a closed room with a bed; the brain goes back there at night.
function Places.setHome(n,x,y,z,hour)
 n.home={x=math.floor(x),y=math.floor(y),z=z or 0,hour=hour}
 return Places.note(n,'bed',x,y,z,hour)
end
return Places
