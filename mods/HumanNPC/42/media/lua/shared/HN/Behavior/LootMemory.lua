-- Remember searched containers, looted rooms and buildings so NPCs do not re-scavenge them.
local LootMemory={}
LootMemory.CONTAINER_HOURS=24
LootMemory.ROOM_HOURS=12
LootMemory.AREA_HOURS=6
LootMemory.BUILDING_HOURS=24
LootMemory.BUILDING_ROOM_SHARE=0.8
LootMemory.UNKNOWN_BUILDING_ROOMS=4
local function try(fn) local ok,value=pcall(fn); if ok then return value end end
function LootMemory.hour()
 if getGameTime then return getGameTime():getWorldAgeHours() end
 return 0
end
function LootMemory.ensure(n)
 n.lootedRooms=n.lootedRooms or {}
 n.lootedBuildings=n.lootedBuildings or {}
 n.lootedContainers=n.lootedContainers or {}
 n.lootedFloors=n.lootedFloors or {}
 n.lootBuildingRooms=n.lootBuildingRooms or {}
 n.lootEnteredRooms=n.lootEnteredRooms or {}
 n.lootBuildingHits=nil
 return n
end
local function prune(map,hour)
 for id,untilHour in pairs(map) do
  if untilHour<=hour then map[id]=nil end
 end
end
function LootMemory.prune(n,hour)
 LootMemory.ensure(n)
 hour=hour or LootMemory.hour()
 prune(n.lootedRooms,hour); prune(n.lootedBuildings,hour); prune(n.lootedContainers,hour)
 prune(n.lootedFloors,hour); prune(n.lootEnteredRooms,hour)
 for buildingID,rooms in pairs(n.lootBuildingRooms) do
  local kept=false
  for roomID in pairs(rooms) do
   if n.lootedRooms[roomID] then kept=true else rooms[roomID]=nil end
  end
  -- Kahlua has no global next(); track emptiness while iterating.
  if not kept then n.lootBuildingRooms[buildingID]=nil end
 end
end
-- Stable identities: RoomDef ID string and BuildingDef origin survive reloads.
function LootMemory.info(sq)
 if not sq then return nil end
 local room=sq.getRoom and try(function() return sq:getRoom() end)
 local def=room and room.getRoomDef and try(function() return room:getRoomDef() end)
 local building=sq.getBuilding and try(function() return sq:getBuilding() end)
 if not building and room and room.getBuilding then building=try(function() return room:getBuilding() end) end
 local buildingDef=building and building.getDef and try(function() return building:getDef() end)
 local buildingID
 if buildingDef and buildingDef.getX then
  local x,y=try(function() return buildingDef:getX() end),try(function() return buildingDef:getY() end)
  if x and y then buildingID='b:'..x..':'..y end
 end
 if not buildingID and building and building.getID then
  local id=try(function() return building:getID() end)
  if id~=nil then buildingID='b:'..tostring(id) end
 end
 local roomID
 if def then
  local text=def.getIDString and try(function() return def:getIDString() end)
  if text then roomID='r:'..tostring(text)
  elseif def.getX then
   local x,y=try(function() return def:getX() end),try(function() return def:getY() end)
   if x and y then roomID='r:'..x..':'..y..':'..sq:getZ() end
  end
 end
 if not roomID and room then
  local rid=sq.getRoomID and try(function() return sq:getRoomID() end)
  if rid and rid~=-1 then roomID='r:'..tostring(rid)
  else
   local name=room.getName and try(function() return room:getName() end) or 'room'
   roomID='r:'..tostring(name)..':'..(buildingID or (math.floor(sq:getX()/8)..':'..math.floor(sq:getY()/8)))..':'..sq:getZ()
  end
 end
 local outdoors=roomID==nil
 if outdoors then roomID='a:'..math.floor(sq:getX()/8)..':'..math.floor(sq:getY()/8)..':'..sq:getZ() end
 return {roomID=roomID,buildingID=buildingID,roomDef=def,buildingDef=buildingDef,outdoors=outdoors,z=sq:getZ(),
  floorID=buildingID and (buildingID..':'..sq:getZ()) or nil}
end
function LootMemory.idsFromSquare(sq)
 local info=LootMemory.info(sq)
 if not info then return nil,nil end
 return info.roomID,info.buildingID
end
function LootMemory.isLootedInfo(n,info,hour)
 if not info then return false end
 LootMemory.ensure(n)
 if info.buildingID and not info.outdoors then
  if (n.lootedBuildings[info.buildingID] or 0)>hour then return true,'building' end
  if (n.lootedFloors[info.floorID] or 0)>hour then return true,'floor' end
 end
 if (n.lootedRooms[info.roomID] or 0)>hour then return true,info.outdoors and 'area' or 'room' end
 return false
end
-- Rooms the NPC physically stood in; a scan there is conclusive even if the room exceeds the scan.
function LootMemory.noteEntered(n,info,hour)
 if not info or info.outdoors then return end
 LootMemory.ensure(n)
 n.lootEnteredRooms[info.roomID]=(hour or LootMemory.hour())+1
end
function LootMemory.entered(n,roomID,hour)
 return roomID~=nil and n.lootEnteredRooms~=nil and (n.lootEnteredRooms[roomID] or 0)>(hour or LootMemory.hour())
end
function LootMemory.isLooted(n,sq,hour,skipPrune)
 hour=hour or LootMemory.hour()
 if not skipPrune then LootMemory.prune(n,hour) end
 return LootMemory.isLootedInfo(n,LootMemory.info(sq),hour)
end
-- Rooms of a building on floor z (z=nil: all floors).
function LootMemory.roomCount(buildingDef,z)
 local rooms=buildingDef and buildingDef.getRooms and try(function() return buildingDef:getRooms() end)
 if not rooms or not rooms.size then return nil end
 local count=0
 for i=0,rooms:size()-1 do
  local room=rooms:get(i)
  local rz=room and room.getZ and try(function() return room:getZ() end)
  if z==nil or rz==nil or rz==z then count=count+1 end
 end
 return count>0 and count or nil
end
function LootMemory.roomBounds(info)
 local def=info and info.roomDef
 if not def or not def.getX then return nil end
 local x,y=try(function() return def:getX() end),try(function() return def:getY() end)
 local x2=def.getX2 and try(function() return def:getX2() end)
 local y2=def.getY2 and try(function() return def:getY2() end)
 if not x2 and def.getW then x2=x and try(function() return x+def:getW() end) end
 if not y2 and def.getH then y2=y and try(function() return y+def:getH() end) end
 if not (x and y and x2 and y2) then return nil end
 return x,y,x2-1,y2-1
end
-- A room scan is conclusive only when the whole room lies inside the scanned square.
function LootMemory.roomCovered(info,cx,cy,radius)
 local x1,y1,x2,y2=LootMemory.roomBounds(info)
 if not x1 then return false end
 return x1>=cx-radius and y1>=cy-radius and x2<=cx+radius and y2<=cy+radius
end
function LootMemory.markBuildingInfo(n,info,hour)
 if not info or not info.buildingID or info.outdoors then return end
 LootMemory.ensure(n)
 n.lootedBuildings[info.buildingID]=(hour or LootMemory.hour())+LootMemory.BUILDING_HOURS
 n.lootBuildingRooms[info.buildingID]=nil
end
function LootMemory.markInfo(n,info,hour)
 if not info then return end
 LootMemory.ensure(n)
 hour=hour or LootMemory.hour()
 n.lootedRooms[info.roomID]=hour+(info.outdoors and LootMemory.AREA_HOURS or LootMemory.ROOM_HOURS)
 if info.outdoors or not info.buildingID then return end
 local rooms=n.lootBuildingRooms[info.buildingID] or {}
 rooms[info.roomID]=info.z
 n.lootBuildingRooms[info.buildingID]=rooms
 local done,onFloor=0,0
 for _,z in pairs(rooms) do
  done=done+1
  if z==true or z==info.z then onFloor=onFloor+1 end
 end
 local function needed(total) return math.max(1,math.ceil(total*LootMemory.BUILDING_ROOM_SHARE)) end
 local floorTotal=LootMemory.roomCount(info.buildingDef,info.z)
 if floorTotal and onFloor>=needed(floorTotal) then
  n.lootedFloors[info.floorID]=hour+LootMemory.ROOM_HOURS
 end
 local total=LootMemory.roomCount(info.buildingDef,nil)
 if done>=(total and needed(total) or LootMemory.UNKNOWN_BUILDING_ROOMS) then
  LootMemory.markBuildingInfo(n,info,hour)
 end
end
function LootMemory.markSquare(n,sq,hour,scope)
 local info=LootMemory.info(sq)
 if scope=='building' then LootMemory.markBuildingInfo(n,info,hour) end
 LootMemory.markInfo(n,info,hour)
end
function LootMemory.markBuilding(n,sq,hour)
 LootMemory.markSquare(n,sq,hour,'building')
end
local function containerKey(sq,objectIndex,containerIndex)
 return 'c:'..sq:getX()..':'..sq:getY()..':'..sq:getZ()..':'..tostring(objectIndex)..':'..tostring(containerIndex or 0)
end
function LootMemory.markContainer(n,sq,objectIndex,containerIndex,hour)
 if not sq then return end
 LootMemory.ensure(n)
 n.lootedContainers[containerKey(sq,objectIndex,containerIndex)]=(hour or LootMemory.hour())+LootMemory.CONTAINER_HOURS
end
function LootMemory.isContainerSearched(n,sq,objectIndex,containerIndex,hour)
 if not sq then return false end
 LootMemory.ensure(n)
 return (n.lootedContainers[containerKey(sq,objectIndex,containerIndex)] or 0)>(hour or LootMemory.hour())
end
return LootMemory
