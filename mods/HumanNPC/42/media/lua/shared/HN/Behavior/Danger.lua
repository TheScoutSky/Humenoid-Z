-- Danger score and response (NPC Behavior §2.4.2 / §2.7).
local B=require 'HN/BehaviorConfig'
local Danger={}
function Danger.score(n,o)
 o=o or {}
 local count=o.count or 0
 if count<=0 and not o.playerHostile then return 0 end
 local close=math.max(0,10-(o.nearest or 10))*3.5
 local health=math.max(0,1-(o.health or 1))*28
 local endurance=math.max(0,55-(o.endurance or 85))/3.5
 local pain=(o.pain or (n.needs and n.needs.pain) or 0)/6
 local bleeding=(o.bleeding or (n.needs and n.needs.bleeding) or 0)/4
 local fear=(n.emotions.fear or 0)/3.5
 local insecurity=-(n.emotions.safety or 0)/5
 local courage=(n.traits and n.traits.courage or 0)/4.5
 local aggression=(n.traits and n.traits.aggression or 0)/8
 local armed=o.armed and 12 or 0
 local firearm=o.firearm and 10 or 0
 local selfArmed=o.selfArmed and 8 or 0
 local selfFirearm=o.selfFirearm and 5 or 0
 local allies=math.min(4,o.allies or 0)*5
 local escape=o.escape and 6 or -8
 local protect=o.protecting and -4 or 0
 local ammo=(o.ammoEmpty and 10) or 0
 local score=count*7+close+health+endurance+pain+bleeding+armed+firearm+fear+insecurity+ammo
  -courage-aggression-allies-selfArmed-selfFirearm-escape-protect
 if o.playerHostile then score=score+18 end
 -- Clustered zombie groups are much more dangerous than the same count spread out.
 local tier=o.groupTier or (o.groupSize and require('HN/Behavior/Perception').groupTier(o.groupSize))
 if tier=='large' then score=score+28
 elseif tier=='medium' then score=score+14
 elseif tier=='small' then score=score+5 end
 return math.max(0,math.floor(score+0.5))
end
function Danger.response(n,o)
 local score=Danger.score(n,o)
 local cfg=B.behavior
 local tier=o.groupTier or (o.groupSize and require('HN/Behavior/Perception').groupTier(o.groupSize))
 -- Large zombie groups flee; medium groups prefer distance (handled in Real as Kite).
 if tier=='large' then return score,'Fleeing' end
 if (o.groupSize or 0)>=(cfg.zombieGroupLarge or 4) then return score,'Fleeing' end
 -- Match prior Threat thresholds so flee/defend/observe stay recognizable.
 local keep=(n.behavior and n.behavior.state=='Fleeing') and (cfg.fleeHysteresis or 10) or 0
 if score>=35-keep and o.escape then return score,'Fleeing' end
 if score>=cfg.dangerFleeThreshold-keep then return score,'Fleeing' end
 if score>=cfg.dangerFightThreshold or o.triggered or o.playerHostile then return score,'Danger' end
 if score>=8 or (o.count or 0)>0 then return score,'Careful' end
 return score,'Idle'
end
-- Hiding (§2.2.7) only when running is no option: badly hurt, or very afraid of several threats with no way out.
function Danger.hideReason(n,o)
 o=o or {}
 local cfg=B.behavior
 local count=math.max(o.count or 0,o.groupSize or 0)
 if count<=0 then return nil end
 if o.health and o.health<=(cfg.hideHealth or 0.35) then return 'badly hurt' end
 if o.escape==false and count>=(cfg.hideMinThreats or 2)
     and ((n.emotions and n.emotions.fear) or 0)>=(cfg.hideFear or 30) then
  return 'no way out'
 end
 return nil
end
-- Threats on three or more sides within range leave no sensible escape route.
function Danger.surrounded(origin,positions,range)
 local sides,count={},0
 for _,p in ipairs(positions or {}) do
  local dx,dy=p.x-origin.x,p.y-origin.y
  if dx*dx+dy*dy<=range*range then
   local side=math.abs(dx)>=math.abs(dy) and (dx>=0 and 'e' or 'w') or (dy>=0 and 's' or 'n')
   if not sides[side] then sides[side]=true; count=count+1 end
  end
 end
 return count>=3
end
-- Compatibility wrapper used by older Runtime Threat calls.
function Danger.assess(n,observation)
 local score,state=Danger.response(n,observation)
 local action='ignore'
 if state=='Fleeing' then action='flee'
 elseif state=='Danger' then action='defend'
 elseif state=='Careful' then action=score<12 and 'observe' or 'warn' end
 return {score=score,action=action,state=state}
end
return Danger
