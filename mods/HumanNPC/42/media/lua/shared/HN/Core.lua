local C = require 'HN/Config'
local Json = require 'HN/Json'
local Profile = require 'HN/Profile'
local Memory = require 'HN/Memory'
local Tasks = require 'HN/TaskRegistry'
local Identity = require 'HN/Identity'
local M = {names={'happiness','sadness','loneliness','anger','fear','safety'}}
function M.int(n, lo, hi) return type(n)=='number' and n==math.floor(n) and n>=lo and n<=hi end
function M.bound(n) return math.max(-50, math.min(50, math.floor(n))) end
function M.copy(t)
    if type(t)~='table' then return t end
    local r={}; for k,v in pairs(t) do r[k]=M.copy(v) end; return r
end
function M.new(id, name, hour, baseline, random)
    local n={version=3,id=id,uuid=Identity.uuid('npc:'..id),name=name,emotions={},baseline={},relationships={},npcRelationships={},relationProfiles={},
        lastHour=hour,decayRemainder=0,memories={},history={},recentLines={},queue={},completed={},nextTask=1,
        lastSocial=-100,lastInitiated=-100,lastContact=hour,lastAbandoned=hour,status='Idle',
        personality='Practical, cautious and willing to help people who treat me well.'}
    for _,k in ipairs(M.names) do n.emotions[k]=M.bound(C.initial[k]); n.baseline[k]=M.bound((baseline or C.baseline)[k]) end
    n.profile=Profile.generate(id..':'..tostring(hour),random)
    n.name=name or (n.profile.firstName..' '..n.profile.lastName)
    n.firstName=n.profile.firstName; n.lastName=n.profile.lastName; n.createdHour=hour
    n.appearance=M.copy(n.profile.appearance)
    n.traits=M.copy(n.profile.traits); n.groupID=nil; n.faction='independent'
    n.mode='full'; n.tileID=nil; n.lastSimHour=hour; n.inventorySnapshot={}
    n.moral=n.profile.moral; n.trust={}; n.longTerm={wellbeing=0,grief=n.profile.initialGrief,remainder=0}
    n.needs={food=15,bandage=0,hydration=85,energy=85,endurance=85,pain=0,panic=0,bleeding=0,infectionSuspected=0}
    n.lastNeedHour=hour; n.questions={}; n.deathEvents={}; n.workingMemory={}; n.knownFacts={}
    n.personality=n.personality..' '..n.profile.background
    n.emotions.fear=M.bound(n.emotions.fear-math.floor(n.profile.skills.combat/2))
    n.emotions.loneliness=M.bound(n.emotions.loneliness+(n.profile.children>0 and 5 or 0))
    n.emotions.sadness=M.bound(n.emotions.sadness+n.profile.initialGrief)
    return n
end
function M.upgrade(n)
    assert(n.version==1 or n.version==2 or n.version==3,'NPC save version')
    n.profile=n.profile or Profile.generate(n.id)
    n.moral=n.moral or n.profile.moral; n.trust=n.trust or {}
    n.longTerm=n.longTerm or {wellbeing=0,grief=0,remainder=0}
    n.needs=n.needs or {food=15,bandage=0}; n.lastNeedHour=n.lastNeedHour or n.lastHour
    n.emotions.safety=n.emotions.safety or 0; n.baseline.safety=n.baseline.safety or 0
    -- Older tile simulation wrote fractional / out-of-range fear; repair instead of quarantining.
    for _,k in ipairs(M.names) do
        if type(n.emotions[k])=='number' then n.emotions[k]=M.bound(n.emotions[k]) end
        if type(n.baseline[k])=='number' then n.baseline[k]=M.bound(n.baseline[k]) end
    end
    n.questions=n.questions or {}; n.deathEvents=n.deathEvents or {}
    n.uuid=n.uuid or Identity.uuid('npc:'..n.id)
    n.firstName=n.firstName or n.profile.firstName or n.name
    n.lastName=n.lastName or n.profile.lastName or ''
    n.appearance=n.appearance or M.copy(n.profile.appearance or {outfitScenario=n.profile.scenario or 'fleeing'})
    local visualDefaults=Profile.generate(n.id..':appearance').appearance
    for _,key in ipairs({'gender','skinTone','hairColor','hairStyle','beardStyle'}) do
        if n.appearance[key]==nil then n.appearance[key]=visualDefaults[key] end
    end
    if not n.appearance.outfit then
        n.appearance.outfit=Profile.outfit(n.profile.job,n.appearance.gender,Profile.rng(n.uuid..':outfit'))
    end
    n.createdHour=n.createdHour or n.lastHour
    n.traits=n.traits or M.copy(n.profile.traits or {})
    n.groupID=n.groupID or false; n.faction=n.faction or 'independent'
    n.mode=n.mode or 'full'; n.lastSimHour=n.lastSimHour or n.lastHour
    n.inventorySnapshot=n.inventorySnapshot or {}; n.relationProfiles=n.relationProfiles or {}
    n.workingMemory=n.workingMemory or {}; n.knownFacts=n.knownFacts or {}
    for key,value in pairs({hydration=85,energy=85,endurance=85,pain=0,panic=0,bleeding=0,infectionSuspected=0}) do
        if n.needs[key]==nil then n.needs[key]=value end
    end
    for subject,score in pairs(n.npcRelationships or {}) do
        if not n.relationProfiles[subject] then
            n.relationProfiles[subject]={trust=n.trust[subject] or 0,affinity=score,
                respect=0,fear=0,debt=0,familiarity=1,lastMetHour=n.lastHour}
        end
    end
    n.version=3; Memory.prune(n,n.lastHour); return n
end
function M.remember(n, text, hour, weight, kind, summary, subject, eventID)
    return Memory.add(n,text,hour,weight,kind,summary,subject,eventID)
end
function M.getTrust(n,player)
    return n.trust[player] or n.profile.initialTrust
end
function M.relation(n,subject)
    n.relationProfiles=n.relationProfiles or {}
    if not n.relationProfiles[subject] then
        n.relationProfiles[subject]={trust=M.getTrust(n,subject),affinity=n.relationships[subject] or 0,
            respect=0,fear=0,debt=0,familiarity=0}
    end
    return n.relationProfiles[subject]
end
function M.meet(n,other,hour,delta)
    local subject=other.id
    local relation=M.relation(n,subject)
    if not relation.lastMetHour or hour-relation.lastMetHour>=1 then
        relation.familiarity=math.min(100,relation.familiarity+1)
        relation.lastMetHour=hour
    end
    relation.affinity=M.bound(relation.affinity+(delta or 0))
    n.npcRelationships[subject]=relation.affinity
    n.knownFacts[subject]={kind='person',id=subject,name=other.name,
        source='direct encounter',reliability=100,lastSeenHour=hour}
    return relation
end
function M.adjustTrust(n,player,delta)
    n.trust[player]=M.bound(M.getTrust(n,player)+delta)
    M.relation(n,player).trust=n.trust[player]
end
function M.change(n, deltas)
    for _,k in ipairs(M.names) do if deltas[k] then n.emotions[k]=M.bound(n.emotions[k]+deltas[k]) end end
end
local events={helped={happiness=3,sadness=-2,safety=1},abandoned={loneliness=4,sadness=2,safety=-2},
    threatened={fear=4,anger=3,safety=-5},injured={fear=4,happiness=-3,safety=-4},supplies={happiness=3,loneliness=-2,safety=1},
    conversation={loneliness=-2},success={happiness=2,sadness=-1},failure={sadness=2,anger=1}}
local semantic={felt_supported={happiness=2,loneliness=-2},felt_threatened={fear=4,anger=2},
    felt_insulted={anger=3,happiness=-2},heard_promise={happiness=1},
    shared_information={loneliness=-1},felt_reassured={fear=-2,happiness=1}}
M.semanticTypes=semantic
function M.semanticEvent(n,event,hour,player)
    local changes=semantic[event]; assert(changes,'Unknown semantic event')
    local actual=M.copy(changes)
    if event=='felt_threatened' then
        actual.fear=math.max(1,actual.fear-math.floor((n.traits.courage or 0)/25))
    elseif event=='felt_insulted' then
        actual.anger=math.max(1,actual.anger+math.floor((n.traits.aggression or 0)/25))
    elseif event=='felt_supported' then
        actual.happiness=math.max(1,actual.happiness+math.floor((n.traits.empathy or 0)/25))
    end
    M.change(n,actual)
    M.remember(n,'I '..event:gsub('_',' ')..' during our conversation.',hour,
        event=='heard_promise' and 9 or 2,event=='heard_promise' and 'promise' or 'conversation',event,player)
end
function M.event(n, event, hour, player)
    assert(events[event], 'Unknown event'); M.change(n,events[event])
    M.remember(n,event,hour,(event=='injured' or event=='threatened') and 6 or 2,'event',event,player)
    if player and (event=='helped' or event=='supplies') then
        n.relationships[player]=M.bound((n.relationships[player] or 0)+1); M.adjustTrust(n,player,3)
        local relation=M.relation(n,player)
        relation.affinity=n.relationships[player]
        relation.debt=M.bound(relation.debt+2)
        relation.familiarity=math.min(100,relation.familiarity+5)
        n.longTerm.wellbeing=M.bound(n.longTerm.wellbeing+1)
    end
end
function M.decay(n, hour)
    local dt=math.max(0,hour-n.lastHour); n.lastHour=hour
    local slow=(n.longTerm.remainder or 0)+dt/72
    local slowSteps=math.floor(slow); n.longTerm.remainder=slow-slowSteps
    n.longTerm.grief=math.max(0,n.longTerm.grief-slowSteps)
    local w=n.longTerm.wellbeing
    n.longTerm.wellbeing=w>0 and math.max(0,w-slowSteps) or math.min(0,w+slowSteps)
    local elapsed=n.decayRemainder+dt/C.decayHours
    local steps=math.floor(elapsed); n.decayRemainder=elapsed-steps
    for _,k in ipairs(M.names) do
        local v,b=n.emotions[k],n.baseline[k]
        if k=='sadness' then b=M.bound(b+n.longTerm.grief)
        elseif k=='happiness' then b=M.bound(b+math.floor(n.longTerm.wellbeing/2)) end
        if v>b then v=math.max(b,v-steps) elseif v<b then v=math.min(b,v+steps) end
        n.emotions[k]=v
    end
    Memory.prune(n,hour)
end
function M.witnessDeath(n,event,hour)
    if n.deathEvents[event.id] then return false end
    n.deathEvents[event.id]=true
    local hostile=event.disposition=='hostile'
    local bond=n.npcRelationships[event.victimID] or 0
    local grief=hostile and 0 or (event.disposition=='friendly' and 12 or 6)+math.floor(math.max(0,bond)/5)
    n.longTerm.grief=math.min(50,n.longTerm.grief+grief)
    n.longTerm.wellbeing=M.bound(n.longTerm.wellbeing-math.floor(grief/2))
    M.change(n,{sadness=grief*2,fear=hostile and 1 or 6,happiness=-grief,safety=hostile and 0 or -5})
    local description=event.name..' died nearby ('..event.disposition..').'
    if event.killerPlayer then
        if not hostile then
            local penalty=(event.disposition=='friendly' and 10 or 6)+math.floor(n.moral/5)
            n.relationships[event.killerPlayer]=M.bound((n.relationships[event.killerPlayer] or 0)-penalty)
            M.adjustTrust(n,event.killerPlayer,-penalty)
            local relation=M.relation(n,event.killerPlayer)
            relation.affinity=n.relationships[event.killerPlayer]
            relation.respect=M.bound(relation.respect-math.floor(penalty/2))
            relation.fear=M.bound(relation.fear+math.floor(penalty/3))
            M.change(n,{anger=math.floor(penalty/2)})
        end
        description=description..' I witnessed the player kill them.'
    end
    M.remember(n,description,hour,hostile and 5 or 10,'death',description,event.killerPlayer,event.id)
    return true
end
function M.question(n,player,hour)
    if hour-n.lastInitiated<C.initiationHours then return nil end
    local trust=M.getTrust(n,player)
    if trust>=15 and n.emotions.loneliness<=20 then return nil end
    local topics={'safety','conflict','promises'}
    local chosen
    for _,topic in ipairs(topics) do if not n.questions[topic] or hour-n.questions[topic]>24 then chosen=topic; break end end
    if not chosen then return nil end
    local questions={safety=trust<0 and 'I do not know if I can trust you yet. What would you do if one of us got hurt?'
        or 'What would make this group feel safe for you?',
        conflict='How do you handle survivors who are not hostile but disagree with you?',
        promises='What can we realistically promise each other? I would rather hear an honest limit.'}
    n.questions[chosen]=hour; n.lastInitiated=hour
    n.openQuestion={topic=chosen,text=questions[chosen],hour=hour,player=player}
    M.remember(n,'I asked: '..questions[chosen],hour,3,'question','I asked about '..chosen..'.',player)
    return questions[chosen]
end
function M.mood(n)
    if n.longTerm.grief>0 and n.emotions.happiness>15 then return 'Briefly cheerful, still grieving.' end
    if n.emotions.fear>20 then return 'Looks frightened.' end
    if n.emotions.safety<-20 then return 'Feels unsafe here.' end
    if n.emotions.anger>20 then return 'Seems irritated.' end
    if n.emotions.loneliness>20 then return 'Seems eager for company.' end
    if n.emotions.sadness>20 then return 'Looks discouraged.' end
    if n.emotions.happiness>15 then return 'Seems cheerful.' end
    return 'Appears composed.'
end
function M.next(n)
    local best
    for _,t in ipairs(n.queue) do
        if t.status=='running' then return t end
        if t.status=='queued' and (not t.prerequisite or n.completed[tostring(t.prerequisite)]=='done') then
            if not best or t.priority>best.priority or (t.priority==best.priority and t.id<best.id) then best=t end
        end
    end
    return best
end
function M.finish(n,t,ok,reason,hour)
    n.completed[tostring(t.id)]=ok and 'done' or 'failed'
    t.status=ok and 'done' or 'failed'; n.status=reason
    M.event(n,ok and 'success' or 'failure',hour)
    local changed=true
    while changed do
        changed=false
        for _,q in ipairs(n.queue) do
            if q.prerequisite and n.completed[tostring(q.prerequisite)]=='failed' and not n.completed[tostring(q.id)] then
                n.completed[tostring(q.id)]='failed'; q.status='failed'; changed=true
            end
        end
    end
    local pending={}; for _,q in ipairs(n.queue) do if not n.completed[tostring(q.id)] then pending[#pending+1]=q end end
    n.queue=pending
    if #pending==0 then n.completed={} end
end
function M.cancel(n)
    n.queue={}; n.completed={}; n.status='Task cancelled. Carried items remain in my inventory.'
end
local function shape(t, keys)
    if type(t)~='table' then return false end
    for k in pairs(t) do if not keys[k] then return false end end
    for k in pairs(keys) do if t[k]==nil then return false end end
    return true
end
local function evidence(text, quote)
    return type(quote)=='string' and #quote>=4 and #quote<=200 and text:find(quote,1,true)~=nil
end
local function array(t,max)
    if type(t)~='table' or #t>max then return false end
    local count=0
    for k in pairs(t) do if not M.int(k,1,#t) then return false end; count=count+1 end
    return count==#t
end
-- All proposals are validated without mutation. Caller additionally re-resolves actual objects.
function M.validate(n, r, ctx)
    local semanticProposal=type(r)=='table' and r.emotion_events~=nil
    local keys=semanticProposal and {dialogue=true,emotion_events=true,relationship=true,tasks=true,replace=true}
        or {dialogue=true,emotions=true,relationship=true,tasks=true,replace=true}
    if semanticProposal and r.plan_advice~=nil then keys.plan_advice=true end
    if not shape(r,keys) then return nil,'Invalid response schema.' end
    -- Optional advice for today's plan (§2.10.3); unknown goals or unquoted advice are ignored.
    local advice=r.plan_advice
    if advice~=nil and (not shape(advice,{goal=true,evidence=true}) or type(advice.goal)~='string'
        or type(advice.evidence)~='string') then return nil,'Invalid plan advice.' end
    local planAdvice=advice and advice.goal~='none' and require('HN/Behavior/DayPlan').INTENTION[advice.goal]
        and evidence(ctx.text,advice.evidence) and advice.goal or nil
    if type(r.dialogue)~='string' or #r.dialogue<1 or #r.dialogue>(C.maxDialogueChars or 180) or type(r.replace)~='boolean' then return nil,'Invalid dialogue.' end
    if not array(semanticProposal and r.emotion_events or r.emotions,semanticProposal and 3 or 5)
        or not array(r.tasks,C.maxTasksPerTurn) then return nil,'Invalid proposal arrays.' end
    local deltas, total={},0
    local semanticEvents={}
    if semanticProposal then
        local seen={}
        for _,p in ipairs(r.emotion_events) do
            if not shape(p,{type=true,evidence=true}) or not semantic[p.type] or seen[p.type]
                or not evidence(ctx.text,p.evidence) then return nil,'Invalid emotional evidence.' end
            semanticEvents[#semanticEvents+1]=p.type; seen[p.type]=true
        end
    else for _,p in ipairs(r.emotions) do
        if not shape(p,{emotion=true,delta=true,evidence=true}) or n.emotions[p.emotion]==nil or deltas[p.emotion]
            or not M.int(p.delta,-4,4) or type(p.evidence)~='string'
            or (p.delta~=0 and not evidence(ctx.text,p.evidence)) then return nil,'Invalid emotional evidence.' end
        deltas[p.emotion]=p.delta; total=total+math.abs(p.delta)
    end end
    if total>12 then return nil,'Emotion cap exceeded.' end
    local rel=r.relationship
    if not shape(rel,{delta=true,evidence=true}) or not M.int(rel.delta,-2,2) or type(rel.evidence)~='string'
        or (rel.delta~=0 and not evidence(ctx.text,rel.evidence)) then return nil,'Invalid relationship evidence.' end
    local tasks={}
    for i,t in ipairs(r.tasks) do
        local keys={type=true,target_id=true,player_id=true,npc_id=true,priority=true,depends_on=true}
        if type(t)=='table' and t.side_activity~=nil then keys.side_activity=true end
        if not shape(t,keys)
            or t.player_id~=ctx.player_id or t.npc_id~=n.id or not M.int(t.priority,0,3)
            or not M.int(t.depends_on,0,i-1) then return nil,'Invalid task identity or dependency.' end
        if t.side_activity~=nil and t.side_activity~='none' and t.side_activity~='loot'
            or t.side_activity=='loot' and t.type~='follow' then return nil,'Invalid side activity.' end
        if t.type=='cancel' then
            if #r.tasks~=1 or t.target_id~='none' then return nil,'Cancel must be the only task.' end
        else
            local target=ctx.targets[t.target_id]
            local kind=Tasks[t.type] and Tasks[t.type].kind
            if not kind then return nil,'I cannot perform that kind of task yet.' end
            if not target or target.kind~=kind then return nil,'Please identify the target first.' end
        end
        tasks[i]=M.copy(t)
    end
    if #tasks+(r.replace and 0 or #n.queue)>C.maxQueue then return nil,'My task queue is full.' end
    return {dialogue=r.dialogue,deltas=deltas,semanticEvents=semanticEvents,
        relationship=rel.delta,tasks=tasks,replace=r.replace,planAdvice=planAdvice}
end
function M.apply(n,p,ctx,hour)
    local normalized=ctx.text:lower():gsub('%s+',' '):match('^%s*(.-)%s*$')
    local duplicate=false
    for _,line in ipairs(n.recentLines) do if line==normalized then duplicate=true end end
    if not duplicate then
        M.change(n,p.deltas)
        for _,event in ipairs(p.semanticEvents or {}) do M.semanticEvent(n,event,hour,ctx.player_id) end
        n.relationships[ctx.player_id]=M.bound((n.relationships[ctx.player_id] or 0)+p.relationship)
        M.adjustTrust(n,ctx.player_id,p.relationship)
        local relation=M.relation(n,ctx.player_id)
        relation.affinity=n.relationships[ctx.player_id]
        relation.familiarity=math.min(100,relation.familiarity+1)
        -- A modest relationship effect changes how a reassuring sentence lands.
        if (p.deltas.fear or 0)<0 and n.relationships[ctx.player_id]>15 then M.change(n,{fear=-1}) end
        M.event(n,'conversation',hour)
        table.insert(n.recentLines,normalized); while #n.recentLines>30 do table.remove(n.recentLines,1) end
    end
    if p.replace then M.cancel(n) end
    local ids={}
    for i,t in ipairs(p.tasks) do
        if t.type=='cancel' then M.cancel(n); break end
        local q=M.copy(t); q.id=n.nextTask; n.nextTask=n.nextTask+1; ids[i]=q.id
        q.sideActivity=t.side_activity=='loot' and 'loot' or nil
        q.prerequisite=ids[t.depends_on]; q.target=M.copy(ctx.targets[t.target_id]); q.status='queued'; q.retries=0
        n.queue[#n.queue+1]=q
    end
    table.insert(n.history,{player=ctx.text,npc=p.dialogue}); while #n.history>4 do table.remove(n.history,1) end
    n.lastContact=hour
    n.knownFacts[ctx.player_id]={kind='person',id=ctx.player_id,source='direct conversation',
        reliability=100,lastSeenHour=hour}
    for token,target in pairs(ctx.targets or {}) do
        if target.kind=='location' and token~='here' then
            n.knownFacts['place:'..token]={kind='location',label=target.label or token,
                tileID=n.tileID,source='player marked',reliability=75,lastSeenHour=hour}
        end
    end
    local impact=0; for _,delta in pairs(p.deltas) do impact=impact+math.abs(delta) end
    local weight=math.min(8,2+math.abs(p.relationship)+math.floor(impact/3)+(n.openQuestion and 2 or 0))
    if duplicate then weight=1 end
    M.remember(n,'Player: '..ctx.text..' | My reply: '..p.dialogue,hour,weight,'conversation',
        n.openQuestion and 'We discussed '..n.openQuestion.topic..'.' or 'We spoke about our situation.',ctx.player_id)
    n.openQuestion=nil
end
function M.social(a,b,hour)
    if hour-a.lastSocial<C.socialHours or hour-b.lastSocial<C.socialHours then return nil end
    a.lastSocial=hour; b.lastSocial=hour
    local argue=a.emotions.anger>25 or b.emotions.anger>25
    for _,pair in ipairs({{a,b},{b,a}}) do
        local n,other=pair[1],pair[2]
        M.change(n,argue and {loneliness=-1,anger=2,happiness=-1} or {loneliness=-4,happiness=2,anger=-1})
        M.meet(n,other,hour,argue and -1 or 1)
        M.remember(n,argue and 'An argument with '..other.name or 'Shared company with '..other.name,hour)
    end
    return argue and 'Let us give each other some space.' or 'Good to have someone watching my back.'
end
function M.verify(n)
    assert(type(n)=='table' and n.version==3 and type(n.id)=='string' and type(n.name)=='string','NPC identity')
    assert(type(n.uuid)=='string' and #n.uuid==36 and n.uuid:match('^[%x%-]+$'),'NPC UUID')
    for _,key in ipairs({'emotions','baseline','relationships','npcRelationships','relationProfiles',
        'queue','completed','history','memories','recentLines','profile','appearance','traits','needs','longTerm','workingMemory','knownFacts'}) do
        assert(type(n[key])=='table','NPC field '..key)
    end
    for _,key in ipairs(M.names) do
        assert(M.int(n.emotions[key],-50,50) and M.int(n.baseline[key],-50,50),'NPC emotion')
    end
    for _,key in ipairs({'hydration','energy','endurance','pain','panic','bleeding','infectionSuspected'}) do
        assert(type(n.needs[key])=='number' and n.needs[key]>=0 and n.needs[key]<=100,'NPC need '..key)
    end
    assert(type(n.needs.food)=='number' and n.needs.food>=0 and n.needs.food<=100,'NPC food')
    assert(M.int(n.moral,0,100) and M.int(n.nextTask,1,100000000),'NPC moral or task sequence')
    assert(type(n.lastHour)=='number' and n.lastHour>=0,'NPC time')
    assert(n.mode=='full' or n.mode=='abstract' or n.mode=='materializing' or n.mode=='suspended','NPC mode')
    assert(#n.queue<=C.maxQueue and #n.memories<=C.memoryLimit,'NPC size')
    for _,value in pairs(n.relationships) do assert(M.int(value,-50,50),'NPC relationship') end
    return n
end
function M.serialize(n) return Json.encode(n) end
function M.restore(text)
    local n=Json.decode(text)
    assert(type(n)=='table' and (n.version==1 or n.version==2 or n.version==3) and type(n.id)=='string' and type(n.name)=='string','NPC save version')
    M.upgrade(n)
    for _,key in ipairs({'emotions','baseline','relationships','npcRelationships','queue','completed','history','memories','recentLines'}) do
        assert(type(n[key])=='table','NPC save field '..key)
    end
    for _,k in ipairs(M.names) do assert(M.int(n.emotions[k],-50,50) and M.int(n.baseline[k],-50,50),'NPC save stats') end
    assert(type(n.lastHour)=='number' and n.lastHour>=0 and type(n.decayRemainder)=='number' and n.decayRemainder>=0 and n.decayRemainder<1,'NPC save clock')
    assert(M.int(n.nextTask,1,100000000),'NPC save task sequence')
    for _,v in pairs(n.relationships) do assert(M.int(v,-50,50),'NPC save relationship') end
    return M.verify(n)
end
return M
