local Profile=require 'HN/Profile'
local Adapter=require 'HN/Adapter'
local G={}
local function roll(n,category) return Profile.rng(n.uuid..':gear:'..category)() end
function G.plan(n)
 local job=n.profile.job
 local armedService=job=='police' or job=='soldier'
 local medic=job=='doctor' or job=='nurse' or job=='paramedic' or job=='medic'
 local entries={}
 local function add(category,item,count,fill)
  entries[#entries+1]={category=category,item=item,count=count or 1,fill=fill or false}
 end
 if roll(n,'bag')<0.30 then add('bag','Base.Bag_Schoolbag') end
 if roll(n,'melee')<(job=='doctor' and 0.40 or 0.30) then
  add('melee',medic and 'Base.KitchenKnife' or 'Base.BaseballBat')
 end
 if armedService or roll(n,'firearm')<0.05 then
  add('firearm','Base.Pistol')
  add('magazines','Base.9mmClip',roll(n,'magazine_count')<0.5 and 1 or 2,true)
 end
 if roll(n,'food')<0.40 then add('food','Base.Crisps') end
 if roll(n,'water')<0.60 then add('water','Base.WaterBottle') end
 if medic or roll(n,'medical')<0.30 then add('medical','Base.Bandage',2) end
 if armedService then add('vest',job=='police' and 'Base.Vest_BulletPolice' or 'Base.Vest_BulletArmy') end
 local outfit=n.appearance and n.appearance.outfit or {}
 for _,slot in ipairs({'Tshirt','Shirt','Pants','Skirt','Jacket','Shoes'}) do
  if outfit[slot] then add('outfit',outfit[slot]) end
 end
 return entries
end
function G.wearExisting(n,actor)
 local wanted={}
 for _,entry in ipairs(n.startGearPlan or {}) do
  if entry.category=='outfit' or entry.category=='vest' or entry.category=='bag' then
   wanted[entry.item]=true
  end
 end
 local items=actor:getInventory():getItems()
 for i=0,items:size()-1 do
  local item=items:get(i)
  if item and item.getFullType and wanted[item:getFullType()] and actor.setWornItem and item.getBodyLocation then
   local slot=item:getBodyLocation()
   local worn=actor.getWornItems and actor:getWornItems()
   local group=worn and worn:getBodyLocationGroup()
   -- Build 42 throws a Java NPE for nil or unknown body locations, even inside pcall.
   if slot and slot~='' and group and group.getLocation and group:getLocation(slot) then
    pcall(function() actor:setWornItem(slot,item) end)
   end
  end
 end
end
function G.apply(n,actor)
 if n.startGearApplied then return true end
 n.startGearPlan=n.startGearPlan or G.plan(n)
 local inventory=actor:getInventory()
 n.startGearProgress=n.startGearProgress or {}
 for index,entry in ipairs(n.startGearPlan) do
  if entry.category=='melee' or entry.category=='firearm' or entry.category=='magazines' then
   n.startGearProgress[index]=entry.count
  elseif not getScriptManager():FindItem(entry.item) then
   n.startGearProgress[index]=entry.count
  else
   for number=(n.startGearProgress[index] or 0)+1,entry.count do
    -- Claim before AddItem: a partial engine failure must not duplicate an item.
    n.startGearProgress[index]=number
    local ok,item=pcall(function() return inventory:AddItem(entry.item) end)
    if not ok or not item then return false end
   end
  end
 end
 if not Adapter.configureCombat(actor,n.startGearPlan) then return false end
 G.wearExisting(n,actor)
 n.startGearApplied=true; n.startGearProgress=nil; inventory:setDrawDirty(true); return true
end
return G
