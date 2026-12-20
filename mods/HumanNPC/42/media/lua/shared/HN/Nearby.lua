-- Nearby decision facade → Behavior Real (NPC Behavior §2).
-- Returns legacy action labels consumed by NearbyActions / Runtime.
local Behavior=require 'HN/Behavior'
local N={}
function N.weaponQuality(item)
 if not instanceof(item,'HandWeapon') then return 0 end
 local condition=item:getCondition()/math.max(1,item:getConditionMax())
 return condition*20+(item:getMaxDamage() or 0)*10+(item:getMaxRange() or 0)*2
end
function N.inventory(actor,brain)
 local result={food=0,water=0,bandages=0,melee=0,firearms=0,magazines=0,
  meleeQuality=0,firearmQuality=0,magTypes={},ammoTypes={}}
 local items=actor:getInventory():getItems()
 for i=0,items:size()-1 do
  local item=items:get(i)
  local kind=item:getFullType()
  if kind=='Base.Bandage' or kind=='Base.RippedSheets' then result.bandages=result.bandages+1 end
  if instanceof(item,'Food') and item:getHungerChange()<0 and not item:isRotten() then
   result.food=result.food+(item:getActualWeight() or 0.2)
  end
  local fluid=item.getFluidContainer and item:getFluidContainer()
  if fluid and fluid:getAmount()>0 and fluid:contains(Fluid.Water) then result.water=result.water+fluid:getAmount() end
  if instanceof(item,'HandWeapon') then
   if item:isRanged() then
    result.firearms=result.firearms+1; result.firearmQuality=math.max(result.firearmQuality,N.weaponQuality(item))
    if item.getMagazineType and item:getMagazineType() then result.magTypes[tostring(item:getMagazineType())]=true end
    if item.getAmmoType and item:getAmmoType() then result.ammoTypes[tostring(item:getAmmoType())]=true end
   else
    result.melee=result.melee+1; result.meleeQuality=math.max(result.meleeQuality,N.weaponQuality(item))
   end
  end
  if kind:find('Clip',1,true) or kind:find('Magazine',1,true) then result.magazines=result.magazines+1 end
 end
 if brain and brain.weapons then
  if brain.weapons.melee and brain.weapons.melee~='Base.BareHands' then
   result.melee=math.max(1,result.melee); result.meleeQuality=math.max(20,result.meleeQuality)
  end
  for _,slot in ipairs({'primary','secondary'}) do
   local weapon=brain.weapons[slot]
   if weapon and weapon.name then
    result.firearms=math.max(1,result.firearms)
    result.firearmQuality=math.max(25,result.firearmQuality)
    result.magazines=result.magazines+(weapon.magCount or 0)
    if weapon.magName then result.magTypes[weapon.magName]=true end
    if weapon.ammoName then result.ammoTypes[weapon.ammoName]=true end
   end
  end
 end
 return result
end
function N.choose(n,o)
 return Behavior.choose(n,o)
end
return N
