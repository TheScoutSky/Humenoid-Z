-- Perception: sight cone, hearing, sounds, lastKnown (NPC Behavior §2.3).
local B=require 'HN/BehaviorConfig'
local Perception={}
local function dist(ax,ay,bx,by)
 local dx=(ax or 0)-(bx or 0); local dy=(ay or 0)-(by or 0)
 return math.sqrt(dx*dx+dy*dy)
end
local function angleDiff(a,b)
 local d=((a-b+180)%360)-180
 return math.abs(d)
end
function Perception.ensure(n)
 n.perception=n.perception or {}
 local p=n.perception
 p.sight=p.sight or {}; p.hear=p.hear or {}; p.lastKnown=p.lastKnown or {}
 p.sounds=p.sounds or {}; p.alertUntil=p.alertUntil or 0
 return p
end
function Perception.clearTransient(n)
 local p=Perception.ensure(n)
 p.sight={}; p.hear={}
end
-- Effective sight range (§2.3): time of day, weather, target stealth/motion, own panic and injuries.
-- env={night=,fog=,rain=,targetSneaking=,targetMoving=,panic=0..100,injured=0..1,perception=0..10,cover=}
function Perception.sightRange(env)
 local cfg=B.behavior
 env=env or {}
 local range=cfg.sightRange or 18
 if env.night then range=range*(cfg.nightSight or 0.55) end
 if env.fog then range=range*(cfg.fogSight or 0.7)
 elseif env.rain then range=range*(cfg.rainSight or 0.85) end
 if env.targetSneaking then range=range*(cfg.sneakTargetSight or 0.6) end
 if env.targetMoving then range=range*1.15 end
 if (env.panic or 0)>=50 then range=range*(cfg.panicSight or 0.8) end
 if (env.injured or 0)>0.5 then range=range*0.9 end
 if env.cover then range=range*0.6 end
 if env.perception then range=range*(0.85+math.max(0,math.min(10,env.perception))*0.03) end
 return range
end
function Perception.canSee(observer,target,opts)
 opts=opts or {}
 local cfg=B.behavior
 local range=opts.range or (opts.env and Perception.sightRange(opts.env)) or cfg.sightRange
 local cone=opts.angle or cfg.sightAngle
 local d=dist(observer.x,observer.y,target.x,target.y)
 if d>range then return false,d end
 -- Anything within arm's reach is noticed regardless of facing.
 if d>1.5 then
  local facing=observer.facing or observer.dir or 0
  local toward=math.deg(math.atan2((target.y or 0)-(observer.y or 0),(target.x or 0)-(observer.x or 0)))
  if angleDiff(facing,toward)>cone then return false,d end
 end
 if opts.blocked then return false,d end
 return true,d
end
function Perception.canHear(observer,target,opts)
 opts=opts or {}
 local range=opts.range or B.behavior.hearRange
 local d=dist(observer.x,observer.y,target.x,target.y)
 local loud=opts.loudness or target.loudness or 1
 return d<=range*loud,d
end
function Perception.observeEntity(n,entity,kind,hour,opts)
 local p=Perception.ensure(n)
 local obs={x=n.x or (n.pos and n.pos.x) or (n.position and n.position.x),
  y=n.y or (n.pos and n.pos.y) or (n.position and n.position.y),facing=n.facing or n.dir or 0}
 if opts and opts.observer then obs=opts.observer end
 local seen,d=Perception.canSee(obs,entity,opts)
 local heard=false
 if not seen then heard=Perception.canHear(obs,entity,opts) end
 if seen then
  p.sight[#p.sight+1]={id=entity.id,kind=kind,x=entity.x,y=entity.y,z=entity.z,d=d,hour=hour}
  p.lastKnown[entity.id]={x=entity.x,y=entity.y,z=entity.z,kind=kind,hour=hour,source='sight',
   vx=entity.vx,vy=entity.vy}
  p.focus=entity.id
  return 'sight',d
 end
 if heard then
  p.hear[#p.hear+1]={id=entity.id,kind=kind,x=entity.x,y=entity.y,d=d,hour=hour}
  p.lastKnown[entity.id]=p.lastKnown[entity.id] or {x=entity.x,y=entity.y,z=entity.z,kind=kind,hour=hour,source='hear'}
  return 'hear',d
 end
 return nil,d
end
function Perception.fadeLastKnown(n,hour)
 local p=Perception.ensure(n)
 local fade=B.behavior.lastKnownFadeSeconds/3600
 for id,lk in pairs(p.lastKnown) do
  if hour and lk.hour and hour-lk.hour>fade then p.lastKnown[id]=nil end
 end
 local keep=(B.behavior.soundMemorySeconds or 120)/3600
 for i=#p.sounds,1,-1 do
  if hour and hour-(p.sounds[i].hour or 0)>keep then table.remove(p.sounds,i) end
 end
end
-- §2.3.8: position estimate grows less precise over time; heading extrapolated when known.
function Perception.estimate(n,id,hour)
 local p=Perception.ensure(n)
 local lk=p.lastKnown[id]
 if not lk then return nil end
 local seconds=math.max(0,((hour or lk.hour or 0)-(lk.hour or 0))*3600)
 local x,y=lk.x,lk.y
 if lk.vx and lk.vy then
  local t=math.min(seconds,20)
  x=x+lk.vx*t; y=y+lk.vy*t
 end
 return {x=x,y=y,z=lk.z,radius=1+seconds*0.12,kind=lk.kind,age=seconds}
end
-- Sound types (§2.3.7) → base danger 0..10 and default loudness (hear range multiplier).
Perception.SOUNDS={
 footsteps={danger=2,loud=0.4},running={danger=3,loud=0.6},door={danger=2,loud=0.5},
 window={danger=5,loud=1},scream={danger=6,loud=1.2},zombie={danger=4,loud=0.7},
 engine={danger=4,loud=1.2},horn={danger=6,loud=1.8},gunshot={danger=8,loud=2.5},
 alarm={danger=7,loud=2.5},noise={danger=2,loud=0.6},
}
-- Classify an engine world sound; the NPC only knows its rough nature, never its exact source.
function Perception.classifySound(radius,volume,fromZombie)
 radius=radius or 0
 if fromZombie then return 'zombie' end
 if radius>=60 then return 'alarm' end
 if radius>=35 then return 'gunshot' end
 if radius>=20 then return 'window' end
 if radius>=10 then return 'noise' end
 return 'footsteps'
end
-- Record a sound: only direction, approximate distance and loudness are stored (§2.3.7).
function Perception.hearSound(n,sound,hour,listener)
 local p=Perception.ensure(n)
 local info=Perception.SOUNDS[sound.kind or 'noise'] or Perception.SOUNDS.noise
 local lx,ly=listener and listener.x or (n.position and n.position.x) or 0,listener and listener.y or (n.position and n.position.y) or 0
 local d=dist(lx,ly,sound.x,sound.y)
 local range=(B.behavior.hearRange or 28)*(sound.loudness or info.loud)
 if sound.radius then range=math.max(range,sound.radius) end
 if d>range then return nil end
 local heading=math.deg(math.atan2((sound.y or 0)-ly,(sound.x or 0)-lx))
 -- Approximate position: true direction, distance rounded to a few tiles.
 local approx=math.max(1,math.floor(d/4+0.5)*4)
 local rad=math.rad(heading)
 local entry={kind=sound.kind or 'noise',hour=hour,loudness=sound.loudness or info.loud,
  heading=heading,distance=approx,x=lx+math.cos(rad)*approx,y=ly+math.sin(rad)*approx,z=sound.z,
  danger=math.min(10,info.danger+(d<8 and 1 or 0))}
 p.sounds[#p.sounds+1]=entry
 while #p.sounds>8 do table.remove(p.sounds,1) end
 return entry
end
-- Most relevant recent sound (highest danger, then newest).
function Perception.soundSummary(n,hour)
 local p=Perception.ensure(n)
 local keep=(B.behavior.soundMemorySeconds or 120)/3600
 local best
 for _,s in ipairs(p.sounds) do
  if not hour or hour-(s.hour or 0)<=keep then
   if not best or s.danger>best.danger or (s.danger==best.danger and (s.hour or 0)>(best.hour or 0)) then best=s end
  end
 end
 return best
end
function Perception.threatSummary(n)
 local p=Perception.ensure(n)
 local count,nearest=0,999
 for _,e in ipairs(p.sight) do
  if e.kind=='zombie' or e.kind=='hostile' then
   count=count+1; if e.d and e.d<nearest then nearest=e.d end
  end
 end
 for _,e in ipairs(p.hear) do
  if e.kind=='zombie' or e.kind=='hostile' then
   count=count+1; if e.d and e.d<nearest then nearest=e.d end
  end
 end
 if nearest==999 then nearest=nil end
 return {count=count,nearest=nearest,focus=p.focus,lastKnown=p.lastKnown}
end
-- Largest cluster among threat positions (NPC Behavior §2.3.2 zombie groups).
function Perception.largestGroup(entities,mergeRange)
 mergeRange=mergeRange or (B.behavior.zombieGroupMerge or 4.5)
 if not entities or #entities==0 then return 0,{} end
 local n=#entities
 local parent={}
 for i=1,n do parent[i]=i end
 local function find(i)
  while parent[i]~=i do parent[i]=parent[parent[i]]; i=parent[i] end
  return i
 end
 local function unite(a,b)
  a,b=find(a),find(b); if a~=b then parent[b]=a end
 end
 for i=1,n do for j=i+1,n do
  if dist(entities[i].x,entities[i].y,entities[j].x,entities[j].y)<=mergeRange then
   unite(i,j)
  end
 end end
 local sizes={}
 for i=1,n do
  local r=find(i); sizes[r]=(sizes[r] or 0)+1
 end
 local best,bestRoot=0,nil
 for root,size in pairs(sizes) do
  if size>best then best,bestRoot=size,root end
 end
 local members={}
 if bestRoot then
  for i=1,n do if find(i)==bestRoot then members[#members+1]=entities[i] end end
 end
 return best,members
end
-- Group summary (§2.3.2): count, center, heading, distance, triggered members, danger tier.
function Perception.describeGroup(members,observer)
 if not members or #members==0 then return nil end
 local sx,sy,vx,vy,triggered=0,0,0,0,0
 for _,m in ipairs(members) do
  sx=sx+(m.x or 0); sy=sy+(m.y or 0)
  vx=vx+(m.vx or 0); vy=vy+(m.vy or 0)
  if m.triggered then triggered=triggered+1 end
 end
 local count=#members
 local cx,cy=sx/count,sy/count
 local group={count=count,x=cx,y=cy,vx=vx/count,vy=vy/count,triggered=triggered,
  tier=Perception.groupTier(count)}
 if observer then group.distance=dist(observer.x,observer.y,cx,cy) end
 return group
end
-- Enemy contact (§2.3): seen within sight range or heard through walls only when very close.
-- A zombie chasing the player only alarms the NPC when the NPC can actually see it.
-- o={distance=,canSee=,sightRange=,targetsSelf=,targetsPlayer=,survivor=} -> perceived, triggered
function Perception.enemyContact(o)
 local cfg=B.behavior
 local d=o.distance or 99
 local seen=o.canSee==true and d<=(o.sightRange or cfg.sightRange or 18)
 local heard=d<=(cfg.zombieHearRange or 4)
 if not seen and not heard then return false,false end
 local triggered=d<1.8 or o.targetsSelf==true or (seen and o.targetsPlayer==true) or o.survivor==true
 return true,triggered
end
function Perception.groupTier(size)
 local cfg=B.behavior
 size=size or 0
 if size>=(cfg.zombieGroupLarge or 4) then return 'large' end
 if size>=(cfg.zombieGroupMedium or 3) then return 'medium' end
 if size>=(cfg.zombieGroupSmall or 2) then return 'small' end
 return 'single'
end
return Perception
