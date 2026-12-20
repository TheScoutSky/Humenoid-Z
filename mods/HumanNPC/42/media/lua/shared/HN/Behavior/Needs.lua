-- Needs + emotions (NPC Behavior §2.9 / §2.2.11).
local Needs={}
local KEYS={'hunger','thirst','fatigue','pain','infection','injury','bleeding','stress'}
function Needs.ensure(n)
 n.needs=n.needs or {}
 for _,k in ipairs(KEYS) do
  if n.needs[k]==nil then n.needs[k]=0 end
 end
 n.emotions=n.emotions or {mood=0,fear=0,anger=0,trust=0}
 return n.needs
end
-- Concept levels (0 good .. 100 critical); legacy keys food/hydration/energy/endurance win when worse.
function Needs.level(n,key)
 local needs=Needs.ensure(n)
 local v=needs[key] or 0
 if key=='hunger' and needs.food then v=math.max(v,needs.food) end
 if key=='thirst' and needs.hydration then v=math.max(v,100-needs.hydration) end
 if key=='fatigue' and needs.energy then v=math.max(v,100-needs.energy) end
 if key=='exhaustion' then v=needs.endurance and (100-needs.endurance) or 0 end
 if key=='injury' and needs.bandage and needs.bandage>0 then v=math.max(v,60) end
 return v
end
function Needs.setFromBody(n,body)
 Needs.ensure(n)
 if not body then return n.needs end
 n.needs.hunger=body.hunger or n.needs.hunger
 n.needs.thirst=body.thirst or n.needs.thirst
 n.needs.fatigue=body.fatigue or n.needs.fatigue
 n.needs.pain=body.pain or n.needs.pain
 n.needs.bleeding=body.bleeding or n.needs.bleeding
 n.needs.injury=body.injury or n.needs.injury
 n.needs.infection=body.infection or n.needs.infection
 n.needs.stress=body.stress or n.needs.stress
 return n.needs
end
function Needs.tick(n,dt,ctx)
 Needs.ensure(n)
 dt=dt or 1
 local rate=ctx and ctx.resting and 0.2 or 1
 n.needs.hunger=math.min(100,n.needs.hunger+0.015*dt*rate)
 n.needs.thirst=math.min(100,n.needs.thirst+0.02*dt*rate)
 n.needs.fatigue=math.min(100,n.needs.fatigue+(ctx and ctx.night and 0.04 or 0.01)*dt*rate)
 -- Core emotions are whole numbers in -50..50 (Core.verify); carry fractions separately.
 local carry=(n.fearCarry or 0)+((ctx and ctx.danger) and 0.08 or -0.03)*dt
 local whole=carry>=0 and math.floor(carry) or math.ceil(carry)
 n.fearCarry=carry-whole
 local fear=math.floor(n.emotions.fear or 0)
 local nextFear=fear+whole
 if whole<0 then nextFear=math.max(math.min(fear,0),nextFear) end
 n.emotions.fear=math.max(-50,math.min(50,nextFear))
 if ctx and ctx.danger then
  n.needs.stress=math.min(100,n.needs.stress+0.05*dt)
 else
  n.needs.stress=math.max(0,n.needs.stress-0.02*dt)
 end
 if ctx and ctx.social then
  n.emotions.mood=math.min(100,(n.emotions.mood or 0)+0.04*dt)
 end
 return n.needs
end
-- Critical needs in spec order: bleeding > (danger, handled by States) > thirst > health > fatigue > hunger > endurance.
-- have={water=,food=,medical=} false means the NPC carries none; the need then turns into Looting.
function Needs.urgent(n,have)
 Needs.ensure(n)
 have=have or {}
 local function supplied(kind) return have[kind]~=false end
 if Needs.level(n,'bleeding')>=70 then return supplied('medical') and 'Healing' or 'Looting',6 end
 if Needs.level(n,'thirst')>=85 then return supplied('water') and 'Drinking' or 'Looting',5 end
 if Needs.level(n,'pain')>=80 or Needs.level(n,'injury')>=80 then return supplied('medical') and 'Healing' or 'Resting',4 end
 if Needs.level(n,'fatigue')>=92 then return 'Sleeping',3 end
 if Needs.level(n,'hunger')>=90 then return supplied('food') and 'Eating' or 'Looting',2 end
 if Needs.level(n,'exhaustion')>=80 then return 'Resting',1 end
 return nil,0
end
function Needs.shouldRest(n)
 Needs.ensure(n)
 return Needs.level(n,'fatigue')>=70 or n.needs.pain>=55 or n.needs.stress>=75
end
-- Food choice (§2.2.11): opened first, then perishable, then worst condition; rare supplies last.
-- info={opened=,perishable=,freshness=0..1,rare=,nourishment=}
function Needs.foodPriority(info,need)
 if not info then return -1 end
 local score=0
 if info.opened then score=score+40 end
 if info.perishable then score=score+25+math.floor((1-(info.freshness or 1))*20) end
 if info.rare then score=score-(need and need>=90 and 10 or 35) end
 -- Prefer portions that roughly match the current hunger instead of wasting big meals.
 local nourishment=info.nourishment or 20
 if need then score=score-math.floor(math.abs(nourishment-need*0.6)/5) end
 return score
end
return Needs
