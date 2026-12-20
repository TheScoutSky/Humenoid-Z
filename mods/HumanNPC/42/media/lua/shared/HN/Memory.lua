local C=require 'HN/Config'
local Memory={limit=C.memoryLimit}
local function importance(value) return math.max(1,math.min(10,math.floor(value or 2))) end
function Memory.detail(m,hour)
 local age=math.max(0,hour-m.hour)
 if age>(m.importance or 2)*24 then return m.summary or m.kind or 'A past encounter.' end
 return m.text
end
function Memory.prune(n,hour)
 local kept={}
 for _,m in ipairs(n.memories) do
  m.importance=importance(m.importance)
  if not m.permanent then m.expires=m.expires or m.hour+24*m.importance*m.importance end
  m.summary=m.summary or m.text
  if m.permanent or hour<=m.expires then
   if hour-m.hour>m.importance*24 then m.text=m.summary end
   kept[#kept+1]=m
  end
 end
 table.sort(kept,function(a,b)
  local sa=(a.permanent and 100 or 0)+a.importance/(1+math.max(0,hour-a.hour)/168)
  local sb=(b.permanent and 100 or 0)+b.importance/(1+math.max(0,hour-b.hour)/168)
  return sa==sb and a.hour>b.hour or sa>sb
 end)
 while #kept>Memory.limit do table.remove(kept) end
 n.memories=kept
end
function Memory.add(n,text,hour,weight,kind,summary,subject,eventID)
 if eventID then for _,m in ipairs(n.memories) do if m.eventID==eventID then return false end end end
 local score=importance(weight)
 local entry={id=eventID or (n.uuid or n.id)..':memory:'..tostring(hour)..':'..tostring(#n.memories+1),
  text=tostring(text):sub(1,1200),summary=(summary or kind or 'A conversation with someone.'):sub(1,220),
  hour=hour,importance=score,kind=kind or 'conversation',subject=subject,eventID=eventID,
  source=(kind=='conversation' or kind=='promise') and 'heard directly' or 'observed',
  reliability=(kind=='conversation' or kind=='promise') and 70 or 100,
  participants=subject and {subject} or {},
  facts={summary or tostring(text):sub(1,220)},interpretation=summary or '',emotionalImpact=score,
  tileID=n.tileID,permanent=score>=9 and (kind=='death' or kind=='rescue' or kind=='betrayal' or kind=='promise')}
 if not entry.permanent then entry.expires=hour+24*score*score end
 n.memories[#n.memories+1]=entry
 n.workingMemory=n.workingMemory or {}; n.workingMemory[#n.workingMemory+1]=entry.id
 while #n.workingMemory>16 do table.remove(n.workingMemory,1) end
 Memory.prune(n,hour); return true
end
function Memory.context(n,hour,subject)
 Memory.prune(n,hour)
 local candidates={}
 for _,m in ipairs(n.memories) do candidates[#candidates+1]=m end
 table.sort(candidates,function(a,b)
  local sa=a.importance+(a.subject==subject and 3 or 0)-math.min(4,math.max(0,hour-a.hour)/168)
  local sb=b.importance+(b.subject==subject and 3 or 0)-math.min(4,math.max(0,hour-b.hour)/168)
  return sa==sb and a.hour>b.hour or sa>sb
 end)
 local out={}
 for i=1,math.min(8,#candidates) do local m=candidates[i]
  out[i]={text=Memory.detail(m,hour),hour=m.hour,importance=m.importance,source=m.source or 'unknown',
   reliability=m.reliability or 50}
 end
 return out
end
return Memory
