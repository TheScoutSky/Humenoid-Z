local Profile=require 'HN/Profile'
local I={}
function I.uuid(seed)
 local random=Profile.rng(seed)
 local chars={}
 for i=1,32 do
  local digit=math.floor(random()*16)
  if i==13 then digit=4 elseif i==17 then digit=8+math.floor(random()*4) end
  chars[i]=string.format('%x',digit)
 end
 return table.concat(chars,'',1,8)..'-'..table.concat(chars,'',9,12)..'-'..
  table.concat(chars,'',13,16)..'-'..table.concat(chars,'',17,20)..'-'..table.concat(chars,'',21,32)
end
return I
