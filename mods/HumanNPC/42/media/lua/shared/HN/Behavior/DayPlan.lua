-- Day plan (NPC Behavior §2.10.3): every morning the NPC sets itself a few goals for the day.
-- The day form sets an effort budget; survival goals are mandatory and ignore it.
local DayPlan={}
DayPlan.GOALS={'food','water','medicine','weapon','rest','explore','company'}
DayPlan.INTENTION={food='ForageFood',water='ForageWater',medicine='ForageMedical',weapon='ForageWeapon',
 rest='Rest',explore='Explore',company='Socialize'}
DayPlan.COST={food=2,water=1,medicine=1,weapon=2,rest=0,explore=2,company=1}
DayPlan.BUDGET={good=6,okay=4,poor=2,bad=1}
DayPlan.PHRASE={food='find food',water='find water',medicine='find bandages',weapon='find a weapon',
 rest='rest up',explore='scout the area',company='find some company'}
DayPlan.START_HOUR=5
DayPlan.MAX_GOALS=5
DayPlan.MAX_REPLANS=2
-- Hours spent on a supply goal without success before it fails for today.
DayPlan.TRY_HOURS=3
-- Hours of the matching intention that complete rest / explore / company goals.
DayPlan.NEEDED={rest=1.5,explore=1,company=0.25}
function DayPlan.day(hour,hourOfDay) return math.floor(((hour or 0)-(hourOfDay or 12))/24+0.5) end
function DayPlan.goal(plan,id)
 for _,g in ipairs(plan and plan.goals or {}) do if g.id==id then return g end end
end
local function goalOf(intention)
 for id,i in pairs(DayPlan.INTENTION) do if i==intention then return id end end
end
local function days(v) return math.floor(v*10+0.5)/10 end
-- Candidate goals sorted by priority (mandatory first); why is a short reason, also sent to the LLM.
function DayPlan.candidates(n,c)
 local list={}
 local function add(id,priority,mandatory,why)
  list[#list+1]={id=id,priority=priority,mandatory=mandatory or nil,why=why}
 end
 if c.foodDays<c.target then
  add('food',0.4+0.5*c.foodStock+0.3*c.hunger,c.foodDays<0.25 or (c.hunger>=0.5 and c.foodDays<0.5),
   'food for '..days(c.foodDays)..' days')
 end
 if c.waterDays<c.target then
  add('water',0.45+0.5*c.waterStock+0.3*c.thirst,c.waterDays<0.25,'water for '..days(c.waterDays)..' days')
 end
 local hurt=math.max(c.injury,c.bleeding)
 if c.bandages<2 then
  add('medicine',0.25+0.25*c.medStock+0.5*hurt,hurt>=0.5 and c.bandages<1,c.bandages..' bandages')
 end
 if not c.armed then add('weapon',0.45,false,'no weapon') end
 if c.form<0.55 then add('rest',0.6+(0.55-c.form),c.form<0.35,'feeling '..c.formLabel) end
 add('explore',0.25+0.1*((n.traits or {}).risk or 0)/50,false,'curious')
 if c.loneliness>=0.3 then add('company',0.2+0.5*c.loneliness,false,'lonely') end
 table.sort(list,function(a,b)
  if (a.mandatory or false)~=(b.mandatory or false) then return a.mandatory==true end
  return a.priority>b.priority
 end)
 return list
end
-- Goals within the effort budget stay pending, the rest is skipped today. Mandatory and advised
-- goals ignore the budget; goals the LLM dropped stay skipped.
local function budgetize(plan)
 local spent=0
 for _,g in ipairs(plan.goals) do
  if g.status=='done' then spent=spent+DayPlan.COST[g.id]
  elseif g.dropped then g.status='skipped'
  elseif g.status=='pending' or g.status=='skipped' then
   local cost=DayPlan.COST[g.id]
   if g.mandatory or g.advised or spent+cost<=plan.budget then g.status='pending'; spent=spent+cost
   else g.status='skipped' end
  end
 end
 plan.spent=spent
end
function DayPlan.describe(plan)
 local parts={}
 for _,g in ipairs(plan.goals) do
  if g.status=='pending' then parts[#parts+1]=DayPlan.PHRASE[g.id] end
 end
 if #parts==0 then return 'Nothing planned today. I will take it as it comes.' end
 local head=(plan.form=='bad' or plan.form=='poor') and 'I feel rough today, so only: ' or 'Plan for today: '
 return head..table.concat(parts,', ')..'.'
end
function DayPlan.build(n,c,hour,old)
 local plan={day=DayPlan.day(hour,c.hourOfDay),created=hour,form=c.formLabel,
  budget=DayPlan.BUDGET[c.formLabel] or 4,goals={},source='local',replans=old and (old.replans or 0)+1 or 0}
 local done={}
 if old and old.day==plan.day then
  for _,g in ipairs(old.goals) do if g.status=='done' then done[g.id]=g end end
 end
 for _,cand in ipairs(DayPlan.candidates(n,c)) do
  if #plan.goals<DayPlan.MAX_GOALS then
   plan.goals[#plan.goals+1]=done[cand.id]
    or {id=cand.id,status='pending',mandatory=cand.mandatory,why=cand.why,tried=0,progress=0}
  end
 end
 budgetize(plan)
 plan.thought=DayPlan.describe(plan)
 n.dayPlan=plan
 return plan
end
function DayPlan.satisfied(g,c)
 local id=g.id
 if id=='food' then return c.foodDays>=1.5 end
 if id=='water' then return c.waterDays>=1.5 end
 if id=='medicine' then return c.bandages>=2 end
 if id=='weapon' then return c.armed end
 if id=='rest' then return c.form>=0.75 or (g.progress or 0)>=DayPlan.NEEDED.rest end
 if id=='explore' then return (g.progress or 0)>=DayPlan.NEEDED.explore end
 if id=='company' then return c.loneliness<0.1 or (g.progress or 0)>=DayPlan.NEEDED.company end
 return false
end
-- New plan from START_HOUR each day; replans (at most MAX_REPLANS a day) when the day form drops
-- two levels or a survival goal is missing; marks goals done from the condition c (Brain.condition).
function DayPlan.update(n,c,hour)
 local plan=n.dayPlan
 local day=DayPlan.day(hour,c.hourOfDay)
 if type(plan)~='table' or type(plan.goals)~='table' or (plan.day~=day and c.hourOfDay>=DayPlan.START_HOUR)
     or hour-(plan.created or hour)>30 then
  return DayPlan.build(n,c,hour)
 end
 local rank={bad=0,poor=1,okay=2,good=3}
 local replan=(rank[plan.form] or 2)-(rank[c.formLabel] or 2)>=2
 for _,cand in ipairs(DayPlan.candidates(n,c)) do
  local g=cand.mandatory and DayPlan.goal(plan,cand.id)
  if cand.mandatory and (not g or g.status=='skipped') then replan=true end
 end
 if replan and (plan.replans or 0)<DayPlan.MAX_REPLANS then return DayPlan.build(n,c,hour,plan) end
 for _,g in ipairs(plan.goals) do
  if g.status=='pending' and DayPlan.satisfied(g,c) then g.status='done'; g.doneHour=hour end
 end
 return plan
end
-- The goal to work on now: the first pending one whose intention is possible at the moment
-- (u = Brain.score utilities). Supply goals wait while the search is cooling down.
function DayPlan.focus(plan,u,cooling)
 for _,g in ipairs(plan and plan.goals or {}) do
  local intention=DayPlan.INTENTION[g.id]
  if g.status=='pending' and (u[intention] or 0)>0.02 and not (cooling and intention:find('Forage',1,true)) then
   return g
  end
 end
end
-- Progress for the goal behind the chosen intention; time on the focused supply goal counts as trying.
function DayPlan.track(n,intention,focus,dt,hour)
 local plan=n.dayPlan
 if not plan then return end
 local id=goalOf(intention)
 local g=id and DayPlan.goal(plan,id)
 if g and g.status=='pending' then g.progress=(g.progress or 0)+dt end
 if focus and focus.id==id and not DayPlan.NEEDED[id] then
  focus.tried=(focus.tried or 0)+dt
  if focus.tried>DayPlan.TRY_HOURS then focus.status='failed'; focus.failedHour=hour end
 end
 plan.focus=focus and focus.id or nil
end
-- LLM ordering (§2.2.17): known goal ids only, no duplicates. Mandatory goals stay first and the
-- budget is enforced here, not by the model; goals the model leaves out are skipped today.
function DayPlan.applyLLM(n,result,hour)
 local plan=n.dayPlan
 if type(plan)~='table' or type(result)~='table' or type(result.order)~='table' then return false end
 local seen,order={},{}
 for i=1,#result.order do
  local id=result.order[i]
  local g=type(id)=='string' and DayPlan.goal(plan,id)
  if not g or seen[id] then return false end
  seen[id]=true; order[#order+1]=g
 end
 if #order==0 or (result.thought~=nil and type(result.thought)~='string') then return false end
 local goals={}
 local function first(g) return g.mandatory and g.status=='pending' end
 for _,g in ipairs(plan.goals) do if first(g) then goals[#goals+1]=g end end
 for _,g in ipairs(order) do if not first(g) then goals[#goals+1]=g end end
 for _,g in ipairs(plan.goals) do
  if not seen[g.id] and not first(g) then goals[#goals+1]=g end
 end
 for _,g in ipairs(goals) do g.dropped=(not seen[g.id] and not g.mandatory) or nil end
 plan.goals=goals
 budgetize(plan)
 plan.source='llm'; plan.llmHour=hour
 local thought=result.thought and result.thought:gsub('[%c]',' ')
 plan.thought=(thought and #thought>0) and thought:sub(1,120) or DayPlan.describe(plan)
 return true
end
-- Advice from the player in conversation (dialogue plan_advice). Trust plus adaptability and
-- loyalty decide whether the NPC listens; the goal then moves behind the survival goals.
DayPlan.ADVICE_WILLINGNESS=5
function DayPlan.willing(n,trust)
 local traits=n.traits or {}
 return (trust or 0)+(traits.adaptability or 0)/5+(traits.loyalty or 0)/5>=DayPlan.ADVICE_WILLINGNESS
end
function DayPlan.advise(n,goalID,trust,hour)
 local plan=n.dayPlan
 if type(plan)~='table' or not DayPlan.INTENTION[goalID] then return false,'unknown' end
 if not DayPlan.willing(n,trust) then return false,'distrust' end
 local g=DayPlan.goal(plan,goalID)
 if g and g.status=='done' then return false,'done' end
 local goals,at={},1
 for _,other in ipairs(plan.goals) do
  if other~=g then
   goals[#goals+1]=other
   if other.mandatory and other.status=='pending' then at=#goals+1 end
  end
 end
 g=g or {id=goalID,why='advised',tried=0,progress=0}
 g.status='pending'; g.dropped=nil; g.advised=true; g.tried=0
 table.insert(goals,at,g)
 plan.goals=goals
 budgetize(plan)
 plan.advice={goal=goalID,hour=hour}
 plan.thought='Good advice. I will '..DayPlan.PHRASE[goalID]..' first.'
 return true
end
return DayPlan
