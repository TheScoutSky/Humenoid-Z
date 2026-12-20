-- Brain (NPC Behavior §2.10): weighted needs, day form, supplies and the day plan pick one
-- autonomous intention. Pure Lua; Real.decide calls it only while nothing hostile is perceived.
local DayPlan=require 'HN/Behavior/DayPlan'
local Brain={}
-- Food is counted in kg (Nearby.inventory), water in litres; Life.updateLife drains ~0.45 l a day.
Brain.FOOD_PER_DAY=1.2
Brain.WATER_PER_DAY=0.45
Brain.COMMIT=0.08
Brain.COMMIT_HOURS=2
Brain.PLAN_BONUS=0.15
Brain.LLM_BONUS=0.15
Brain.LLM_HOURS=1
Brain.CLOSE_CALL=0.05
Brain.INTENTIONS={
 ForageFood={activity='Looting',focus='food'},
 ForageWater={activity='Looting',focus='water'},
 ForageMedical={activity='Looting',focus='medical'},
 ForageWeapon={activity='Looting',focus='weapon'},
 Rest={activity='Resting',rest='rest'},
 Sleep={activity='Sleeping',rest='sleep'},
 Explore={activity='Wandering'},
 Socialize={activity='Socializing'},
 Relax={activity='Relaxing'},
}
-- Evaluation order breaks ties: water before food (§2.9).
Brain.ORDER={'ForageWater','ForageFood','ForageMedical','ForageWeapon','Sleep','Rest','Explore','Socialize','Relax'}
local function clamp(v) return math.max(0,math.min(1,v)) end
local function curve(v,lo,span,exp) return clamp((v-lo)/span)^exp end
local function trait(n,key) return ((n.traits or {})[key] or 0)/50 end
local function round(v) return math.floor(v*100+0.5)/100 end
function Brain.ensure(n) n.brain=n.brain or {}; return n.brain end
function Brain.formLabel(form)
 if form>=0.75 then return 'good' elseif form>=0.55 then return 'okay' elseif form>=0.35 then return 'poor' end
 return 'bad'
end
-- Everything the brain weighs: needs as 0..1 pressures (curves rise late and steep), supply days and
-- the day form. o.supplies are Nearby.inventory counts; older callers only pass hasFood/hasWater flags.
function Brain.condition(n,o)
 o=o or {}
 local needs=n.needs or {}
 local emo=n.emotions or {}
 local c={}
 c.hunger=curve(needs.food or 0,20,80,1.6)
 c.thirst=curve(100-(needs.hydration or 100),15,75,1.5)
 c.fatigue=curve(100-(needs.energy or 100),30,70,1.4)
 c.exhaustion=curve(100-(needs.endurance or 100),40,60,1.3)
 c.pain=curve(needs.pain or 0,10,90,1.2)
 c.bleeding=clamp((needs.bleeding or 0)/70)
 -- Health loss already arrives as needs.pain (Life.updateLife), so no o.health here.
 c.injury=math.max((needs.bandage or 0)>0 and 0.5 or 0,clamp((needs.injury or 0)/100))
 c.fear=clamp((emo.fear or 0)/50)
 c.loneliness=clamp(((emo.loneliness or 0)-5)/45)
 c.sadness=clamp(((emo.sadness or 0)+((n.longTerm or {}).grief or 0)/2)/50)
 c.stress=clamp((needs.stress or 0)/100)
 local s=o.supplies
 if s then
  c.foodDays=(s.food or 0)/Brain.FOOD_PER_DAY
  c.waterDays=(s.water or 0)/Brain.WATER_PER_DAY
  c.bandages=s.bandages or 0
  c.armed=(s.melee or 0)+(s.firearms or 0)>0
 else
  local low=o.suppliesLow and 0.4 or 2
  c.foodDays=o.hasFood==false and 0 or low
  c.waterDays=o.hasWater==false and 0 or low
  c.bandages=o.hasMedical==false and 0 or (o.suppliesLow and 0 or 2)
  c.armed=o.selfArmed~=false
 end
 -- Disciplined or greedy survivors want a bigger reserve (2..4 days).
 c.target=2+math.max(0,trait(n,'discipline'))+math.max(0,trait(n,'greed'))
 c.foodStock=clamp(1-c.foodDays/c.target)
 c.waterStock=clamp(1-c.waterDays/c.target)
 c.medStock=clamp(1-c.bandages/3)
 local load=0.30*c.injury+0.20*c.pain+0.20*c.fatigue+0.10*c.exhaustion+0.10*c.sadness+0.05*c.fear+0.05*c.stress
 c.form=clamp(1-load*1.6+0.05*(emo.happiness or 0)/50)
 c.formLabel=Brain.formLabel(c.form)
 c.hourOfDay=o.hourOfDay or 12
 c.night=c.hourOfDay>=22 or c.hourOfDay<6
 return c
end
-- Utility 0..1 per intention plus the urgent ones: survival needs that ignore the day form and win
-- over every optional intention ("I feel bad, but I'm starving, so I go anyway").
function Brain.score(n,c,o)
 o=o or {}
 local u,urgent={},{}
 local form=0.45+0.55*c.form
 local night=c.night and 0.6 or 1
 local function forage(id,need,stock,isUrgent,urgentValue)
  local v=math.max(need,stock)*form*night
  if isUrgent then v=urgentValue; urgent[id]=true end
  -- A search that just failed here is not repeated soon unless the need is urgent.
  if o.searchCooling then v=v*(isUrgent and 0.7 or 0.15) end
  u[id]=v
 end
 local lackFood=clamp(1-c.foodDays/0.5)
 local lackWater=clamp(1-c.waterDays/0.5)
 local drive=0.6+0.1*trait(n,'discipline')
 forage('ForageWater',lackWater*(0.25+0.75*c.thirst),c.waterStock*drive,
  lackWater>=0.8 and c.thirst>=0.55,0.68+0.3*c.thirst)
 forage('ForageFood',lackFood*(0.25+0.75*c.hunger),c.foodStock*drive,
  lackFood>=0.8 and c.hunger>=0.6,0.62+0.3*c.hunger)
 local hurt=math.max(c.injury,c.bleeding)
 local noBandage=c.bandages<1
 forage('ForageMedical',noBandage and 0.2+0.7*hurt or 0,c.medStock*0.35,
  noBandage and (c.bleeding>=0.5 or c.injury>=0.7),0.75+0.2*hurt)
 forage('ForageWeapon',c.armed and 0 or math.max(0,0.3+0.08*trait(n,'courage')+0.05*trait(n,'aggression')),0,false)
 local calm=1-0.6*c.fear
 u.Rest=math.max(c.exhaustion*0.9,c.pain*0.8,c.injury*0.75,(1-c.form)*0.55,c.night and 0 or c.fatigue*0.8)
 if c.pain>=0.8 or c.injury>=0.8 then urgent.Rest=true end
 u.Sleep=(c.night and 0.35+0.65*c.fatigue or (c.fatigue>=0.7 and c.fatigue or c.fatigue*0.3))*calm
 if c.fatigue>=0.93 then u.Sleep=0.88+0.1*c.fatigue; urgent.Sleep=true end
 local brave=1-0.5*math.max(0,trait(n,'courage'))
 u.Explore=math.max(0,(o.wanderReady and 0.34 or 0.12)+0.05*trait(n,'risk')+0.03*trait(n,'adaptability'))
  *(1-0.7*c.fear*brave)*(c.night and 0.35 or 1)*form
 local someone=(not o.ignorePlayer and (o.playerNear or o.playerClose) and (o.trust or 0)>=0)
  or (o.peerNear and (o.peerTrust or 0)>0)
 u.Socialize=someone and math.max(0,0.08+0.55*c.loneliness+0.08*trait(n,'sociability'))*form*(c.night and 0.5 or 1) or 0
 u.Relax=math.max(0,0.14+0.3*c.stress+0.15*c.sadness-0.04*trait(n,'discipline'))*(c.night and 0.5 or 1)*calm
 return u,urgent
end
function Brain.thought(c,id,urgent,focus)
 local rough=c.form<0.55
 if id=='ForageFood' then
  if urgent then
   return rough and "I feel awful, but I'm starving. I have to find food anyway."
    or "I'm starving and have nothing to eat. Food comes first."
  end
  return 'Running low on food. Better stock up while I can.'
 elseif id=='ForageWater' then
  if urgent then
   return rough and 'I feel terrible, but I need water. I have to go anyway.' or "I'm parched. I need water now."
  end
  return "My water won't last long. Time to find more."
 elseif id=='ForageMedical' then
  return urgent and 'This wound needs a bandage, fast.' or 'I want a few bandages on hand.'
 elseif id=='ForageWeapon' then return "I don't feel safe without a weapon."
 elseif id=='Sleep' then return c.night and "It's late. Time to sleep somewhere safe." or 'I can barely keep my eyes open.'
 elseif id=='Rest' then
  if c.pain>=0.5 or c.injury>=0.5 then return "I'm hurt. I need to rest for a while." end
  if rough then return "I feel awful today. I'll take it easy." end
  return "I'm worn out. A short rest will do me good."
 elseif id=='Explore' then
  return focus and focus.id=='explore' and 'Today I want to scout new places.' or "Nothing pressing. I'll have a look around."
 elseif id=='Socialize' then return 'I could use some company.'
 end
 return 'Taking a breather.'
end
-- One decision tick. o is the Real.decide observation (hour, hourOfDay, supplies or flags,
-- searchCooling, wanderReady, playerNear/trust, peerNear, busy/guard). Bonuses: the running
-- intention (anti-flicker), the day plan's current goal and a recent LLM tie-break.
function Brain.decide(n,o)
 o=o or {}
 local hour=o.hour or 0
 local b=Brain.ensure(n)
 local c=Brain.condition(n,o)
 local plan=DayPlan.update(n,c,hour)
 local u,urgent=Brain.score(n,c,o)
 local focus=DayPlan.focus(plan,u,o.searchCooling)
 local current=b.intention and b.intention.id
 local llm=b.llm and hour-(b.llm.hour or -99)<Brain.LLM_HOURS and b.llm.activity
 local bestID,best,second
 local ranked={}
 for _,id in ipairs(Brain.ORDER) do
  local v=u[id] or 0
  if focus and DayPlan.INTENTION[focus.id]==id then v=v+Brain.PLAN_BONUS end
  if id==current and hour-(b.intention.since or hour)<Brain.COMMIT_HOURS then v=v+Brain.COMMIT end
  if llm and Brain.INTENTIONS[id].activity==llm then v=v+Brain.LLM_BONUS end
  if urgent[id] then v=v+1 end
  ranked[#ranked+1]={id=id,u=round(v)}
  if not best or v>best then bestID,second,best=id,best,v
  elseif not second or v>second then second=v end
 end
 table.sort(ranked,function(x,y) return x.u>y.u end)
 while #ranked>4 do table.remove(ranked) end
 local spec=Brain.INTENTIONS[bestID]
 local dt=math.max(0,math.min(0.05,hour-(b.lastHour or hour)))
 b.lastHour=hour
 -- Only time actually spent on autonomous work counts for the plan.
 if not o.busy and not o.guard then DayPlan.track(n,bestID,focus,dt,hour) end
 b.changed=bestID~=current or nil
 if b.changed then b.intention={id=bestID,since=hour} end
 local intention=b.intention
 intention.utility=round(u[bestID] or 0)
 intention.urgent=urgent[bestID] or nil
 intention.thought=Brain.thought(c,bestID,urgent[bestID],focus)
 b.form=round(c.form); b.formLabel=c.formLabel; b.hourOfDay=c.hourOfDay; b.target=round(c.target)
 b.stock={foodDays=round(c.foodDays),waterDays=round(c.waterDays),bandages=c.bandages,armed=c.armed}
 b.scores=ranked
 b.closeCall=(not urgent[bestID] and best<0.6 and second~=nil and best-second<Brain.CLOSE_CALL) or nil
 n.lootFocus=spec.focus
 n.restMode=spec.rest
 return {id=bestID,activity=spec.activity,focus=spec.focus,urgent=urgent[bestID]==true,
  utility=u[bestID] or 0,thought=intention.thought}
end
-- Eat later while rationing a small stock, at regular meal times when well supplied.
local MEALS={[7]=true,[8]=true,[12]=true,[13]=true,[18]=true,[19]=true}
function Brain.eatThreshold(n)
 local b=n.brain
 local days=b and b.stock and b.stock.foodDays
 if not days then return 50 end
 if days<1 then return 65 end
 if days>=2 and MEALS[b.hourOfDay or 12] then return 35 end
 return 50
end
-- Hydration level at or below which the NPC drinks.
function Brain.drinkThreshold(n)
 local b=n.brain
 local days=b and b.stock and b.stock.waterDays
 if not days then return 50 end
 if days<1 then return 40 end
 if days>=2 and MEALS[b.hourOfDay or 12] then return 60 end
 return 50
end
-- Compact view for the dialogue LLM (context.mind) and the debug panel.
function Brain.describe(n)
 local b=n.brain
 if not b or not b.intention then return nil end
 local plan=n.dayPlan
 local goals={}
 for _,g in ipairs(plan and plan.goals or {}) do goals[#goals+1]={goal=g.id,status=g.status} end
 return {form=b.formLabel,doing=b.intention.id,thought=b.intention.thought,
  plan=plan and {goals=goals,thought=plan.thought} or nil}
end
return Brain
