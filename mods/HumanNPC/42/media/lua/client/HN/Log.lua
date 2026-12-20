local L={recent={},categories={spawn=true,state=true,task=true,tile=true,materialization=true,
 persistence=true,dialogue=true,llm=true,error=true}}
function L.emit(category,id,code,hour)
 if not L.categories[category] then return end
 local safeCode=tostring(code or 'event'):match('^[%w_%-]+$') and tostring(code) or 'event'
 local key=category..':'..tostring(id or 'world')..':'..safeCode
 local now=hour or (getGameTime() and getGameTime():getWorldAgeHours()) or 0
 if L.recent[key] and now-L.recent[key]<1 then return end
 L.recent[key]=now
 print('[HumanNPC]['..category..']['..tostring(id or 'world')..'] '..safeCode)
end
return L
