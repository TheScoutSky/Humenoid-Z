-- Group behaviour (NPC Behavior §2.8): shared perception, simple roles, leader choice.
local B=require 'HN/BehaviorConfig'
local Group={}
Group.ROLES={'Leader','Guard','Looter','Medic','Scout'}
-- Alert kinds that change behaviour of the receivers.
Group.ALERTS={zombieGroup=true,hostile=true,injured=true,safeBuilding=true,food=true,escape=true}
function Group.ensure(n)
 n.groupAlerts=n.groupAlerts or {}
 return n.groupAlerts
end
local function skills(n)
 return (n.profile and n.profile.skills) or {}
end
-- Leader choice (§3.7): leadership/respect proxy via combat, courage and experience.
function Group.leaderScore(n)
 local s=skills(n)
 local t=n.traits or {}
 return (s.leadership or 0)*3+(s.combat or 0)+(s.social or 0)/2+(t.courage or 0)/5
  +math.min(10,#(n.memories or {})/10)-(n.emotions and (n.emotions.fear or 0)/10 or 0)
end
function Group.pickLeader(members)
 local best,bestScore
 for _,m in ipairs(members or {}) do
  if not m.dead then
   local score=Group.leaderScore(m)
   if not bestScore or score>bestScore or (score==bestScore and tostring(m.uuid or m.id)<tostring(best.uuid or best.id)) then
    best,bestScore=m,score
   end
  end
 end
 return best
end
-- Assign roles by best matching skill; leader first, every member gets exactly one role.
function Group.assignRoles(members)
 local roles={}
 local living={}
 for _,m in ipairs(members or {}) do if not m.dead then living[#living+1]=m end end
 table.sort(living,function(a,b) return tostring(a.uuid or a.id)<tostring(b.uuid or b.id) end)
 local leader=Group.pickLeader(living)
 if leader then roles[leader.uuid or leader.id]='Leader' end
 local want={
  {role='Medic',skill='medical'},{role='Guard',skill='combat'},
  {role='Scout',skill='scouting'},{role='Looter',skill='looting'},
 }
 for _,w in ipairs(want) do
  local best,bestValue
  for _,m in ipairs(living) do
   local id=m.uuid or m.id
   if not roles[id] then
    local v=skills(m)[w.skill] or 0
    if not bestValue or v>bestValue then best,bestValue=m,v end
   end
  end
  if best then roles[best.uuid or best.id]=w.role end
 end
 for _,m in ipairs(living) do
  local id=m.uuid or m.id
  roles[id]=roles[id] or 'Looter'
  m.groupRole=roles[id]
 end
 return roles,leader
end
-- Broadcast one perception to group members in range (§2.8). Returns receivers.
function Group.share(from,members,alert,hour,distanceFn)
 if not from.groupID or not Group.ALERTS[alert.kind] then return 0 end
 local range=B.behavior.groupShareRange or 25
 local count=0
 for _,m in ipairs(members or {}) do
  if m~=from and not m.dead and m.groupID==from.groupID
      and (not distanceFn or distanceFn(from,m)<=range) then
   local alerts=Group.ensure(m)
   local key=alert.kind..':'..tostring(from.uuid or from.id)
   alerts[key]={kind=alert.kind,from=from.uuid or from.id,x=alert.x,y=alert.y,z=alert.z,
    size=alert.size,tier=alert.tier,hour=hour}
   count=count+1
  end
 end
 return count
end
function Group.prune(n,hour)
 local alerts=Group.ensure(n)
 local keep=(B.behavior.groupAlertSeconds or 90)/3600
 for key,a in pairs(alerts) do
  if (hour or 0)-(a.hour or 0)>keep then alerts[key]=nil end
 end
end
-- Summary for Behavior observation: alert=true when an ally reports a threat.
function Group.summary(n,hour)
 Group.prune(n,hour)
 local out={alert=false}
 for _,a in pairs(Group.ensure(n)) do
  if a.kind=='zombieGroup' or a.kind=='hostile' then
   out.alert=true
   if a.tier=='large' then out.largeGroup=a end
  elseif a.kind=='injured' then out.injured=a
  elseif a.kind=='safeBuilding' then out.safe=a
  elseif a.kind=='escape' then out.escape=a end
 end
 return out
end
-- During a flight the group tries to stay together; very panicked NPCs may split off (§2.8).
function Group.fleesAlone(n)
 return (n.emotions and n.emotions.fear or 0)>=40
end
return Group
