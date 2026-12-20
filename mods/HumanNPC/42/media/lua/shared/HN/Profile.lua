local C=require 'HN/Config'
local P={ageBands=C.ageBands}
P.firstNames={'Alex','Morgan','Sam','Jordan','Casey','Robin','Taylor','Jamie','Avery','Reese','Drew','Cameron'}
P.lastNames={'Morgan','Baker','Reed','Turner','Hayes','Parker','Price','Brooks','Miller','Taylor'}
-- Occupation determines expertise; experience changes starting moral only slightly.
P.jobs={
 {id='student',name='student',min=18,max=30,weight=4,skills={social=5,technical=3},line='I was studying when classes stopped.'},
 {id='apprentice',name='apprentice',min=18,max=28,weight=3,skills={technical=5,crafting=4},line='I learned from someone who knew the trade.'},
 {id='office',name='office worker',min=20,weight=5,skills={social=5,leadership=3},line='I worked in an office and kept other people organized.'},
 {id='realtor',name='real estate agent',min=20,weight=2,skills={social=7,scouting=6},line='I knew many homes and neighborhoods.'},
 {id='doctor',name='doctor',min=27,weight=1,skills={medical=10,social=6},line='I practiced medicine before the hospitals failed.'},
 {id='nurse',name='nurse',min=21,weight=3,skills={medical=9,social=6},line='I worked long hospital shifts.'},
 {id='paramedic',name='paramedic',min=21,weight=2,skills={medical=8,fitness=6},line='I treated patients wherever I found them.'},
 {id='medic',name='army medic',min=22,weight=1,skills={medical=8,firearms=6},line='I learned to treat injuries under pressure.'},
 {id='soldier',name='soldier',min=20,weight=2,skills={melee=7,firearms=8,fitness=7},line='I served in the army.'},
 {id='police',name='police officer',min=21,weight=2,skills={firearms=7,leadership=6},line='I used to keep the peace.'},
 {id='firefighter',name='firefighter',min=21,weight=2,skills={strength=8,fitness=8,medical=4},line='I trained to carry people out of danger.'},
 {id='teacher',name='teacher',min=22,weight=3,skills={social=9,leadership=6},line='I used to teach.'},
 {id='caretaker',name='caretaker',min=18,weight=3,skills={mechanics=5,electrical=4},line='I maintained buildings and fixed small things.'},
 {id='mechanic',name='mechanic',min=20,weight=3,skills={mechanics=9,strength=6},line='I repaired vehicles.'},
 {id='electrician',name='electrician',min=20,weight=2,skills={electrical=9,crafting=5},line='I installed and repaired electrical systems.'},
 {id='farmer',name='farm worker',min=18,weight=3,skills={strength=7,fitness=7,scouting=6},line='I worked outdoors growing food.'},
 {id='cook',name='cook',min=18,weight=3,skills={cooking=9,social=5},line='I worked in a busy kitchen.'},
 {id='carpenter',name='carpenter',min=20,weight=2,skills={crafting=9,strength=7},line='I built furniture and repaired homes.'},
 {id='builder',name='construction worker',min=18,weight=3,skills={crafting=6,strength=8},line='I worked on construction sites.'},
 {id='security',name='security guard',min=18,weight=3,skills={melee=6,scouting=7},line='My work was watching for trouble.'},
 {id='cashier',name='shop assistant',min=18,weight=4,skills={social=7,looting=5},line='I knew the regular customers.'},
 {id='driver',name='driver',min=18,weight=3,skills={mechanics=4,scouting=7},line='I knew the roads better than most.'},
 {id='unemployed',name='job seeker',min=18,weight=4,skills={social=5,looting=5},line='I was figuring out my next move.'},
}
P.skillNames={'strength','fitness','agility','melee','firearms','medical','stealth','looting','cooking','mechanics','electrical','crafting','leadership','endurance','scouting','technical','combat','social'}
P.traitNames={'courage','empathy','sociability','aggression','discipline','loyalty','honesty','greed','risk','adaptability'}
P.outfits={
 school={Tshirt='Base.Tshirt_DefaultTEXTURE',Pants='Base.Trousers_Denim',Shoes='Base.Shoes_TrainerTINT'},
 casual={Tshirt='Base.Tshirt_DefaultTEXTURE',Pants='Base.Trousers_Denim',Shoes='Base.Shoes_Random'},
 formal={Shirt='Base.Shirt_FormalWhite',Pants='Base.Trousers_Suit',Shoes='Base.Shoes_Black'},
 medical={Tshirt='Base.Tshirt_Scrubs',Pants='Base.Trousers_Scrubs',Shoes='Base.Shoes_Random'},
 police={Tshirt='Base.Tshirt_PoliceBlue',Pants='Base.Trousers_Police',Jacket='Base.Jacket_Police',Shoes='Base.Shoes_BlackBoots'},
 soldier={Tshirt='Base.Tshirt_DefaultTEXTURE',Pants='Base.Trousers_ArmyService',Jacket='Base.Jacket_ArmyCamoGreen',Shoes='Base.Shoes_ArmyBoots'},
 firefighter={Tshirt='Base.Tshirt_DefaultTEXTURE',Pants='Base.Trousers_Fireman',Jacket='Base.Jacket_Fireman',Shoes='Base.Shoes_BlackBoots'},
 worker={Shirt='Base.Shirt_Workman',Pants='Base.Trousers_Denim',Shoes='Base.Shoes_BlackBoots'},
}
function P.outfit(job,gender,random)
 local kind=({student='school',apprentice='worker',office='formal',realtor='formal',
  doctor='medical',nurse='medical',paramedic='medical',medic='medical',soldier='soldier',
  police='police',firefighter='firefighter',teacher='formal',caretaker='worker',mechanic='worker',
  electrician='worker',farmer='worker',cook='worker',carpenter='worker',builder='worker',
  security='police',cashier='casual',driver='casual'})[job] or 'casual'
 local result={}; for slot,item in pairs(P.outfits[kind]) do result[slot]=item end
 if gender=='female' and kind=='formal' and random()<0.25 then
  result.Pants=nil; result.Skirt='Base.Skirt_Knees'
 end
 return result
end
function P.rng(seed)
 local state=1
 for i=1,#tostring(seed) do state=(state*31+tostring(seed):byte(i))%2147483647 end
 return function() state=(state*48271)%2147483647; return state/2147483647 end
end
local function choice(list,random) return list[1+math.floor(random()*#list)] end
function P.age(random)
 local total=0; for _,band in ipairs(P.ageBands) do total=total+band[3] end
 local roll=random()*total
 for _,band in ipairs(P.ageBands) do
  if roll<band[3] then return band[1]+math.floor(random()*(band[2]-band[1]+1)) end
  roll=roll-band[3]
 end
 return P.ageBands[#P.ageBands][2]
end
function P.generate(seed,random)
 random=random or P.rng(seed)
 local age=P.age(random); local eligible={}; local total=0
 local studyRoll=age>=18 and age<=24 and random() or nil
 local forced=studyRoll and (studyRoll<0.30 and 'student' or studyRoll<0.80 and 'apprentice') or nil
 for _,job in ipairs(P.jobs) do
  if age>=job.min and (not job.max or age<=job.max)
      and (not forced or job.id==forced)
      and (age<18 or age>24 or forced or (job.id~='student' and job.id~='apprentice')) then
   eligible[#eligible+1]=job; total=total+job.weight
  end
 end
 local roll=random()*total; local job=eligible[#eligible]
 for _,candidate in ipairs(eligible) do if roll<candidate.weight then job=candidate; break end; roll=roll-candidate.weight end
 local firstName=choice(P.firstNames,random); local lastName=choice(P.lastNames,random)
 local family=choice({'single','dating','married','separated','widowed'},random)
 local children=(age>=22 and (family=='married' or family=='widowed') and random()<0.55) and (1+math.floor(random()*3)) or 0
 local skills={}; for _,key in ipairs(P.skillNames) do skills[key]=3 end
 skills.medical=1; skills.firearms=1; skills.electrical=1; skills.combat=1
 for key,value in pairs(job.skills) do skills[key]=value end
 skills.endurance=skills.fitness; skills.combat=math.max(skills.melee,skills.firearms)
 skills.technical=math.max(skills.mechanics,skills.electrical,skills.crafting)
 skills.social=math.max(skills.social,skills.leadership)
 if age>55 then skills.endurance=math.max(1,skills.endurance-2) end
 local traits={}; for _,key in ipairs(P.traitNames) do traits[key]=math.floor(random()*101)-50 end
 local moralExperience=({doctor=3,nurse=3,paramedic=3,medic=3,firefighter=2,teacher=1,
  police=1,soldier=-1,security=-1})[job.id] or 0
 local moral=math.max(0,math.min(100,50+math.floor((traits.empathy+traits.honesty-traits.greed)/6)
  +moralExperience+math.floor((age-30)/15)))
 local gender=random()<0.5 and 'female' or 'male'
 local skin=random()<0.8 and 'light' or 'dark'
 local baldChance=gender=='female' and 0.002 or (skin=='light' and 0.01 or 0.05)
 local hair
 if random()<baldChance then hair='bald'
 elseif skin=='light' then
  local hairRoll=random(); hair=hairRoll<40/99 and 'brown' or hairRoll<65/99 and 'blond'
   or hairRoll<85/99 and 'grey' or 'black'
 else hair=random()<60/95 and 'black' or 'brown' end
 local hairStyle=hair=='bald' and '' or choice(gender=='female'
  and {'Bob','Bun','Long','PonyTail','ShortCurly'}
  or {'Short','CrewCut','Messy','FlatTop','LongBraids'},random)
 local beardChance=age<18 and 0.03 or age<22 and 0.18 or 0.45
 local beardStyle=gender=='male' and random()<beardChance
  and choice({'Full','Goatee','Moustache','LongScruffy'},random) or ''
 local familyLine=({single='I lived on my own.',dating='I was seeing someone; we lost contact.',
  married='I am married, but I do not know where my partner is now.',separated='My partner and I separated before the outbreak.',
  widowed='I lost my partner before the outbreak. That grief did not disappear.'})[family]
 local background=string.format('I am %d. I used to be a %s. %s %s',age,job.name,job.line,familyLine)
 if children>0 then background=background..' I have '..children..' children; I have had no recent news.' end
 local scenario=({police='on_duty',medic='medical',doctor='medical',nurse='medical',paramedic='medical',
  soldier='prepared',farmer='worker',builder='worker',carpenter='worker',driver='traveler'})[job.id] or 'fleeing'
 return {firstName=firstName,lastName=lastName,age=age,job=job.id,jobName=job.name,family=family,
  children=children,skills=skills,traits=traits,moral=moral,scenario=scenario,
  appearance={outfitScenario=scenario,gender=gender,skinTone=skin,hairColor=hair,
   hairStyle=hairStyle,beardStyle=beardStyle,outfit=P.outfit(job.id,gender,random)},background=background,
  initialTrust=-10+math.floor(random()*11),initialGrief=family=='widowed' and 8 or 0}
end
return P
