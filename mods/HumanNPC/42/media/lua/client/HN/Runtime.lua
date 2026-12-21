if isClient() or isServer() then return end
local Core=require 'HN/Core'
local Config=require 'HN/Config'
local Json=require 'HN/Json'
local Life=require 'HN/Life'
local World=require 'HN/World'
local Adapter=require 'HN/Adapter'
local Fallback=require 'HN/Fallback'
local Threat=require 'HN/Threat'
local Behavior=require 'HN/Behavior'
local Gear=require 'HN/Gear'
local NearbyActions=require 'HN/NearbyActions'
local Identity=require 'HN/Identity'
local Log=require 'HN/Log'
local Settings=require 'HN/Settings'
local Nav=require 'HN/Navigation'
HN = HN or {actors={}, pending=nil, cooldowns={}}
local H=HN
Settings.apply()
local function hour() return getGameTime():getWorldAgeHours() end
local function seconds() return getTimestampMs()/1000 end
local function player() return getSpecificPlayer(0) end
local function dist(a,b)
    if not a or not b or a:getZ()~=b:getZ() then return 99999 end
    return math.sqrt((a:getX()-b:getX())^2+(a:getY()-b:getY())^2)
end
H.distance=dist
H.settings=Settings
function H.debugMode() return Settings.debug() end
function H.ignoreMode() return Settings.ignore() end
-- Ignore mode suspends player-facing activity without erasing orders or hostility memories.
function H.syncIgnore(n,actor)
    local ignore=Settings.ignore()
    if n.ignoreActive==nil and not ignore then n.ignoreActive=false; return false end
    if n.ignoreActive==ignore then
        if ignore then
            local brain=Adapter.brain(actor)
            if brain then brain.hostileP=false; brain.hostile=false end
            if actor.setTarget then actor:setTarget(nil) end
            Adapter.ensureProgram(actor)
        end
        return false
    end
    n.ignoreActive=ignore
    local brain=Adapter.brain(actor)
    if ignore then
        n.interaction=nil; n.followLootTarget=nil; n.navPlan=nil
        if H.pending and H.pending.npc==n.id then H.pending=nil end
        n.ignoredHostileP=brain and brain.hostileP or false
        n.ignoredHostile=brain and brain.hostile or false
        if brain then brain.hostileP=false; brain.hostile=false end
        Adapter.clear(actor)
        if actor.setTarget then actor:setTarget(nil) end
        Adapter.ensureProgram(actor)
    else
        if brain then brain.hostileP=n.ignoredHostileP==true; brain.hostile=n.ignoredHostile==true end
        n.ignoredHostileP=nil; n.ignoredHostile=nil
        if n.playerAggressor or n.hostilePlayer then Adapter.defendAgainstPlayer(actor) end
    end
    n.nearbyState=nil
    return true
end
function H.refreshIgnore()
    for id,actor in pairs(H.actors or {}) do
        local n=H.data and H.data.npcs[id]
        if n and H.syncIgnore(n,actor) then H.updateNearbyState(n,actor) end
    end
end
function H.playerID()
    local md=player():getModData()
    if not md.HumanNPCPlayerID then md.HumanNPCPlayerID='player-'..tostring(getTimestampMs()) end
    return md.HumanNPCPlayerID
end
function H.notify(text)
    H.notice=text
    local p=player()
    if p and p.Say then p:Say(text) end
end
function H.say(n,text)
    local limit=Config.maxDialogueChars or 180
    text=tostring(text or '')
    if #text>limit then text=text:sub(1,limit-3)..'...' end
    n.lastDialogue=text
    local actor=H.actors[n.id]
    if actor then actor:addLineChatElement(text,0.8,0.95,1) end
end
function H.state(actor)
    if not H.data or not actor or not BanditBrain then return nil end
    local brain=Adapter.brain(actor)
    if not brain or not brain.key then return nil end
    return H.data.npcs[tostring(brain.key)]
end
function H.closeEnough(actor, other)
    return actor and other and not actor:isDead() and not other:isDead() and dist(actor,other)<=4
        and actor:CanSee(other)
end
function H.canTouch(actor,sq)
    local current=actor:getSquare()
    return current and sq and current:getZ()==sq:getZ()
        and math.abs(current:getX()-sq:getX())<=1 and math.abs(current:getY()-sq:getY())<=1
        and not current:isBlockedTo(sq) and not current:isWindowTo(sq)
end
function H.resolve(spec)
    if not spec or spec.kind~='item' then return nil end
    local sq=getCell():getGridSquare(spec.x,spec.y,spec.z)
    if not sq then return nil end
    local objects=sq:getObjects()
    if spec.objectIndex<0 or spec.objectIndex>=objects:size() then return nil end
    local object=objects:get(spec.objectIndex)
    local container=object:getContainerByIndex(spec.containerIndex)
    if not container then return nil end
    local items=container:getItems()
    for i=0,items:size()-1 do
        local item=items:get(i)
        if tostring(item:getID())==spec.itemID and item:getFullType()==spec.itemType then return container,item,sq end
    end
end
-- Transfer the SAME object, with rollback if adding fails. No type-based item creation.
function H.transfer(source,destination,item,recipient)
    if not source or not destination or source==destination or not source:contains(item) then return false end
    if not recipient or not destination:hasRoomFor(recipient,item) then return false end
    source:Remove(item)
    local ok=pcall(function() destination:AddItem(item) end)
    if not ok or not destination:contains(item) then
        if destination:contains(item) then destination:Remove(item) end
        if not source:contains(item) then source:AddItem(item) end
        return false
    end
    source:setDrawDirty(true); destination:setDrawDirty(true)
    local npc=H.state(recipient)
    if npc then Adapter.syncInventory(recipient) end
    for _,actor in pairs(H.actors or {}) do
        if actor:getInventory()==source then Adapter.syncInventory(actor); break end
    end
    return true
end
function H.permit(object,ci,item)
    if not H.data or not player() then return end
    local sq=object:getSquare()
    if not H.canTouch(player(),sq) then return H.notify('Stand next to that container first.') end
    local token='item-'..tostring(item:getID())
    local spec={kind='item',x=sq:getX(),y=sq:getY(),z=sq:getZ(),objectIndex=object:getObjectIndex(),
        containerIndex=ci,itemID=tostring(item:getID()),itemType=item:getFullType(),label=item:getDisplayName(),owner=H.playerID()}
    local count=0; for _ in pairs(H.data.permissions) do count=count+1 end
    if count>=8 and not H.data.permissions[token] then return H.notify('Clear old fetch permissions first (maximum eight).') end
    H.data.permissions[token]=spec; H.notify('Fetch permitted: '..spec.label..' ['..token..']. Tell a nearby survivor what you need.')
end
function H.context(n,actor,text)
    local p=player(); local pid=H.playerID()
    local targets={}
    targets[pid]={kind='player',label='the speaker',player_id=pid}
    targets.here={kind='location',label='where the speaker is standing now',x=math.floor(p:getX()),y=math.floor(p:getY()),z=p:getZ()}
    for token,spec in pairs(H.data.permissions) do
        if spec.owner==pid and spec.z==p:getZ() and math.abs(spec.x-p:getX())<=12 and math.abs(spec.y-p:getY())<=12 and H.resolve(spec) then
            targets[token]=Core.copy(spec)
        end
    end
    if H.extendedTargets then H.extendedTargets(n,actor,targets) end
    local capabilities={}
    for kind,entry in pairs(H.taskRegistry or {}) do capabilities[#capabilities+1]={type=kind,description=entry.description} end
    return {player_id=pid,npc_id=n.id,text=text,targets=targets,
        context={name=n.name,personality=n.personality,traits=Core.copy(n.traits or n.profile.traits),
            conversationStage=not n.hasGreetedPlayer and (n.dialogueTurns or #n.history)==0 and 'first_meeting' or ((n.dialogueTurns or #n.history)<4 and 'getting_acquainted' or 'familiar'),
            dialogueTurns=n.dialogueTurns or #n.history,emotions=Core.copy(n.emotions),
            profile=Core.copy(n.profile),moral=n.moral,longTerm=Core.copy(n.longTerm),trust=Core.getTrust(n,pid),
            needs=Core.copy(n.needs),openQuestion=Core.copy(n.openQuestion),capabilities=capabilities,
            relationship=n.relationships[pid] or 0,memories=H.memoryContext(n,hour(),pid),history=Core.copy(n.history),
            lastAttack=Core.copy(n.lastAttack),lastThreat=Core.copy(n.lastThreat),
            nearby={danger=n.danger or false,health=actor:getHealth(),task=n.status,
                note='Container item targets are permitted by the speaker; ground targets are nearby observations; cargo is already carried.'},
            mind=H.mind(n,pid)}}
end
-- §2.10: today's form, intention and plan for the LLM; takesAdvice mirrors DayPlan.advise.
function H.mind(n,pid)
    local mind=Behavior.Brain.describe(n)
    if mind then mind.takesAdvice=Behavior.DayPlan.willing(n,Core.getTrust(n,pid)) end
    return mind
end
function H.revalidate(n,ctx,p)
    if not H.closeEnough(H.actors[n.id],player()) or H.playerID()~=ctx.player_id then return false,'Come closer so we can finish talking.' end
    if (n.playerAggressor or n.hostilePlayer) and (p.replace or #p.tasks>0) then return false,'I consider you a threat. I will not take orders from you.' end
    for _,t in ipairs(p.tasks) do
        local target=ctx.targets[t.target_id]
        if t.type=='fetch' then
            local permission=H.data.permissions[t.target_id]
            if not permission or permission.owner~=ctx.player_id or not H.resolve(target) then return false,'That item is no longer available or permitted.' end
            if n.emotions.fear>35 and n.danger then return false,'It is too dangerous right now. Let us get safe first.' end
        elseif t.type=='wait' then
            local sq=getCell():getGridSquare(target.x,target.y,target.z)
            if not sq or not sq:isFree(false) then return false,'That waiting spot is not clear.' end
        end
    end
    return H.extendedValidate(n,ctx,p)
end
function H.cancel(n)
    Core.cancel(n)
    Behavior.Tasks.cancel(n,'cancelled')
    n.interaction=nil
    n.followLootTarget=nil
    n.navPlan=nil; n.navRecovery=nil
    local actor=H.actors[n.id]
    if actor then
        Adapter.clear(actor)
    end
    if H.pending and H.pending.npc==n.id then H.pending=nil end
end
function H.isFollowLootRequest(text)
    -- Lua's byte-oriented lower() can corrupt UTF-8 umlauts under some locales.
    local lower=tostring(text or ''):gsub('[A-Z]',string.lower)
    local follow=lower:find('follow me',1,true) or lower:find('come with me',1,true)
        or lower:find('folg mir',1,true) or lower:find('folge mir',1,true)
        or lower:find('komm mit',1,true)
    local loot=lower:find('loot',1,true) or lower:find('scaveng',1,true)
        or lower:find('plünder',1,true) or lower:find('durchsuch',1,true)
        or lower:find('vorräte sammeln',1,true)
    return not not (follow and loot)
end
function H.enableFollowLoot(n,firstTask)
    for _,t in ipairs(n.queue) do
        if t.type=='follow' and (not firstTask or t.id>=firstTask) then
            t.sideActivity='loot'
            Behavior.boot(n)
            local main=Behavior.Tasks.fromLegacyQueue(n)
            if main then
                Behavior.Tasks.setSide(n,Behavior.Tasks.create(n,'Looting',{
                    issuer=t.player_id or 'player',slot='side',sideActivity='loot',priority=1,
                }))
            end
            return true
        end
    end
    return false
end
function H.direct(n,kind,target_id)
    local actor=H.actors[n.id]
    if not H.closeEnough(actor,player()) then return H.notify('Stand near the survivor.') end
    if n.playerAggressor or n.hostilePlayer then return H.say(n,'I consider you a threat. I will not take orders from you.') end
    if kind=='cancel' then H.cancel(n); H.say(n,'I will stop. Any carried items stay with me.'); return end
    local ctx=H.context(n,actor,'[manual '..kind..']')
    local proposal={dialogue='Understood.',deltas={},relationship=0,replace=true,
        tasks={{type=kind,player_id=ctx.player_id,npc_id=n.id,target_id=target_id or
            (kind=='follow' and ctx.player_id or kind=='rest' and 'self' or kind=='patrol' and 'patrolRoute' or 'here'),priority=1,depends_on=0}}}
    if not ctx.targets[proposal.tasks[1].target_id] then return H.notify('Mark the required target first.') end
    local ok,why=H.revalidate(n,ctx,proposal)
    if not ok then return H.say(n,why) end
    H.cancel(n); Core.apply(n,proposal,ctx,hour()); H.say(n,proposal.dialogue)
end
function H.sendDialogue(n,text,interaction)
    if H.pending then return false end
    local actor=H.actors[n.id]
    if not actor or n.dead then return false end
    local ctx=H.context(n,actor,text)
    if interaction then
        ctx.context.conversationMode='npc_initiated'
        ctx.context.conversationIntent={kind=interaction.kind,need=interaction.need,
            topic=interaction.text}
    end
    H.sequence=(H.sequence or 0)+1
    local rid=tostring(getTimestampMs())..'_'..tostring(H.sequence)
    local request={version=1,request_id=rid,created=getTimestamp(),npc_id=n.id,player_id=ctx.player_id,
        text=text,context=ctx.context,targets=ctx.targets,mode='dialogue'}
    local ok=pcall(function()
        local writer=assert(getFileWriter('HumanNPC_Request.json',true,false))
        writer:write(Json.encode(request)); writer:close()
    end)
    if not ok then
        if interaction then n.interaction=nil; H.notice='Could not request an NPC conversation.'
        else H.say(n,Fallback.reply(n,text)) end
        return false
    end
    H.pending={id=rid,npc=n.id,ctx=ctx,start=seconds(),interaction=interaction,mode='dialogue'}
    n.status='Considering what to say'
    return true
end
function H.sendThinking(n,actor)
    if H.pending or Config.ignoreMode then return false end
    local Thinking=Behavior.Thinking
    local h=hour()
    if not Thinking.should(n,h) then return false end
    local counts=require('HN/Nearby').inventory(actor,Adapter.brain(actor))
    local looted=false
    pcall(function() looted=Behavior.LootMemory.isLooted(n,actor:getSquare(),h)==true end)
    local snapshot=Thinking.snapshot(n,counts,{lootedNearby=looted})
    Thinking.begin(n,h)
    H.sequence=(H.sequence or 0)+1
    local rid=tostring(getTimestampMs())..'_think_'..tostring(H.sequence)
    local request={version=1,request_id=rid,created=getTimestamp(),npc_id=n.id,
        player_id=H.playerID(),mode='thinking',thinking=snapshot}
    local ok=pcall(function()
        local writer=assert(getFileWriter('HumanNPC_Request.json',true,false))
        writer:write(Json.encode(request)); writer:close()
    end)
    if not ok then Thinking.fail(n,h,'write'); return false end
    H.pending={id=rid,npc=n.id,start=seconds(),mode='thinking'}
    return true
end
-- §2.2.17: the LLM may reorder today's goals once per plan; survival goals and budget stay local.
function H.sendPlanning(n,actor)
    local plan=n.dayPlan
    if H.pending or Config.ignoreMode or n.danger or n.interaction or not n.brain or type(plan)~='table'
        or plan.source~='local' or plan.asked then return false end
    local candidates={}
    for _,g in ipairs(plan.goals) do
        if g.status~='done' then candidates[#candidates+1]={id=g.id,why=g.why or '',mandatory=g.mandatory==true} end
    end
    if #candidates<2 then return false end
    plan.asked=true
    local t=n.traits or n.profile.traits or {}
    H.sequence=(H.sequence or 0)+1
    local rid=tostring(getTimestampMs())..'_plan_'..tostring(H.sequence)
    local request={version=1,request_id=rid,created=getTimestamp(),npc_id=n.id,player_id=H.playerID(),mode='plan',
        plan={candidates=candidates,form=plan.form,budget=plan.budget,hourOfDay=n.brain.hourOfDay,
            stock=Core.copy(n.brain.stock),personality=type(n.personality)=='string' and n.personality:sub(1,300) or nil,
            traits={courage=t.courage,discipline=t.discipline,risk=t.risk,sociability=t.sociability,greed=t.greed}}}
    local ok=pcall(function()
        local writer=assert(getFileWriter('HumanNPC_Request.json',true,false))
        writer:write(Json.encode(request)); writer:close()
    end)
    if not ok then return false end
    H.pending={id=rid,npc=n.id,start=seconds(),mode='plan',plan=plan}
    return true
end
function H.initiate(n,interaction)
    if Config.ignoreMode or H.pending or n.danger or n.playerAggressor or n.hostilePlayer then return false end
    if seconds()<(H.nextInitiation or 0) then return false end
    H.nextInitiation=seconds()+12
    return H.sendDialogue(n,'[NPC initiates a conversation]',interaction)
end
function H.converse(n,text)
    if Config.ignoreMode then return H.notify('Disable Ignore Mode to talk to NPCs.') end
    local actor=H.actors[n.id]
    if type(text)~='string' or #text<1 or #text>1000 then return H.notify('Please enter 1 to 1000 characters.') end
    if not H.closeEnough(actor,player()) then return H.notify('Stand near the survivor.') end
    -- NPC-initiated openings and background requests (thinking, day plan) yield to the player.
    local pending=H.pending
    if pending and (pending.interaction or pending.mode=='thinking' or pending.mode=='plan') then
        local speaker=H.data.npcs[pending.npc]
        if speaker and pending.interaction then speaker.interaction=nil end
        if speaker and pending.mode=='thinking' then Behavior.Thinking.fail(speaker,hour(),'interrupted') end
        if pending.plan then pending.plan.asked=nil end
        H.pending=nil
    end
    n.interaction=nil
    local lower=text:gsub('[A-Z]',string.lower):gsub('[%p]',' '):gsub('%s+',' ')
    local explicitThreat=lower:find('i will kill you',1,true) or lower:find('i am going to kill you',1,true)
        or lower:find('i ll shoot you',1,true) or lower:find('i will shoot you',1,true)
        or lower:find('ich werde dich töten',1,true) or lower:find('ich bringe dich um',1,true)
        or lower:find('ich erschieße dich',1,true) or lower:find('ich werde dich erschießen',1,true)
    if explicitThreat then
        local pid=H.playerID()
        n.lastThreat={by='player',hour=hour(),text=text,player=pid}
        n.playerAggressor=true; n.interaction=nil
        Core.event(n,'threatened',hour(),pid); Core.adjustTrust(n,pid,-15)
        local relation=Core.relation(n,pid); relation.fear=Core.bound(relation.fear+10)
        Core.remember(n,'The player threatened to kill or shoot me: '..text,hour(),9,'threat',
            'The player threatened me.',pid)
        H.cancel(n); n.status='Defending against a player threat'
        Adapter.defendAgainstPlayer(actor)
        H.say(n,'I heard your threat. Stay back!')
        return
    end
    if H.isFollowLootRequest(text) then
        local firstTask=n.nextTask
        H.direct(n,'follow')
        if H.enableFollowLoot(n,firstTask) then
            H.say(n,'I will stay close and pick up useful supplies when we pass containers.')
        end
        return
    end
    if H.pending then return H.notify('A survivor is still considering the last message.') end
    local now=seconds()
    if now-(H.cooldowns[n.id] or -100)<Config.conversationSeconds then return H.notify('Give me a moment before asking again.') end
    H.cooldowns[n.id]=now
    H.sendDialogue(n,text)
end
local function poll()
    local pending=H.pending; if not pending then return end
    local n=H.data.npcs[pending.npc]
    if not n then H.pending=nil; return end
    if pending.mode=='thinking' or pending.mode=='plan' then
        local thinking=pending.mode=='thinking'
        local function fail(code) if thinking then Behavior.Thinking.fail(n,hour(),code) end end
        if n.dead or n.danger then fail('interrupted'); H.pending=nil; return end
        if seconds()-pending.start>math.min(Config.timeoutSeconds or 25,12) then fail('timeout'); H.pending=nil; return end
        local ok,response=pcall(function()
            local reader=getFileReader('HumanNPC_Response.json',false)
            if not reader then return nil end
            local line=reader:readLine(); reader:close()
            if not line then return nil end
            return Json.decode(line)
        end)
        if not ok or type(response)~='table' or response.request_id~=pending.id or response.npc_id~=n.id then return end
        H.pending=nil
        if response.status~='ok' or type(response.result)~='table' then fail(response.error_code or 'error')
        elseif thinking then Behavior.Thinking.apply(n,response.result,hour())
        elseif n.dayPlan==pending.plan and Behavior.DayPlan.applyLLM(n,response.result,hour()) then
            local actor=H.actors[n.id]
            if actor and not Config.ignoreMode and dist(actor,player())<=8 and Core.getTrust(n,H.playerID())>=0 then
                H.say(n,n.dayPlan.thought)
            end
        end
        return
    end
    if pending.interaction and (n.dead or n.danger or n.interaction~=pending.interaction
        or dist(H.actors[n.id],player())>6) then
        H.pending=nil; n.interaction=nil; return
    end
    if seconds()-pending.start>Config.timeoutSeconds then
        H.notice='Dialogue timed out. Check that one bridge is running for this game cache.'
        H.pending=nil
        if pending.interaction then n.interaction=nil; return end
        return H.say(n,Fallback.reply(n,pending.ctx.text))
    end
    local ok,response=pcall(function()
        local reader=getFileReader('HumanNPC_Response.json',false)
        if not reader then return nil end
        local line=reader:readLine(); reader:close()
        if not line then return nil end
        return Json.decode(line)
    end)
    if not ok or type(response)~='table' or response.request_id~=pending.id or response.npc_id~=n.id or response.version~=1 then return end
    H.pending=nil
    if response.status~='ok' then
        local reasons={
            offline='Bridge is in offline mode.', missing_key='Bridge has no Gemini API key.',
            missing_model='Bridge has no Gemini model ID.', local_limit='Local request budget exhausted.',
            session_limit='Configured session budget exhausted. Increase max_requests_per_run or use 0 for no session cap.',
            http_400='Gemini rejected the request (400). Check key, model and API compatibility.',
            http_401='Gemini rejected authentication (401). Check the API key.',
            http_403='Gemini denied access (403). Check key permissions and account availability.',
            http_404='Gemini model or endpoint not found (404). Check the model ID.',
            http_429='Gemini quota or rate limit reached (429).',
            timeout='Gemini request timed out.', network='Bridge cannot reach Gemini.',
            invalid_response='Gemini returned an unusable or invalid proposal.',
            http_error='Gemini returned an HTTP error.', internal_error='Bridge encountered an internal error.',
        }
        H.notice=reasons[response.error_code] or 'Bridge unavailable. Restart the updated bridge to get a specific error.'
        if response.error_code=='local_limit' and Core.int(response.retry_after,1,3600) then
            H.notice='Local request budget: try again in '..response.retry_after..' seconds.'
            H.cooldowns[n.id]=seconds()+response.retry_after-Config.conversationSeconds
        end
        if Core.int(response.http_status,100,599) then
            H.notice=H.notice..' HTTP '..response.http_status..'.'
            if response.http_status==503 then H.notice='Gemini is temporarily unavailable (HTTP 503). Please try again later.'
            elseif response.http_status==500 or response.http_status==502 or response.http_status==504 then
                H.notice='Gemini or its gateway failed (HTTP '..response.http_status..'). Please try again later.'
            end
        end
        print('[HumanNPC] '..H.notice)
        if pending.interaction then n.interaction=nil; return end
        if response.error_code=='local_limit' or response.error_code=='session_limit' then
            n.status='Waiting for dialogue budget'; return
        end
        return H.say(n,Fallback.reply(n,pending.ctx.text))
    end
    H.notice='Dialogue service connected.'
    local valid,p,reason=pcall(Core.validate,n,response.result,pending.ctx)
    if pending.interaction then
        if valid and p then pending.interaction.generated=p.dialogue
        else n.interaction=nil; H.notice='NPC conversation response was invalid.' end
        return
    end
    if not valid or not p then return H.say(n,valid and reason or 'I could not make sense of that. Please clarify the item or place. No new orders accepted.') end
    local checked,why=H.revalidate(n,pending.ctx,p)
    if not checked then return H.say(n,why) end
    n.dialogueTurns=(n.dialogueTurns or #n.history)+1
    if p.replace or (#p.tasks==1 and p.tasks[1].type=='cancel') then H.cancel(n) end
    local firstTask=n.nextTask
    Core.apply(n,p,pending.ctx,hour())
    if p.planAdvice then Behavior.DayPlan.advise(n,p.planAdvice,Core.getTrust(n,pending.ctx.player_id),hour()) end
    if H.isFollowLootRequest(pending.ctx.text) then H.enableFollowLoot(n,firstTask) end
    H.say(n,p.dialogue)
end
H.pollDialogue=poll
local function movement(actor,n,t,x,y,z,stop)
    if actor:getZ()==z and math.sqrt((actor:getX()-x)^2+(actor:getY()-y)^2)<=stop then
        Adapter.clearMovement(actor)
        return nil,true
    end
    t.walking=true
    return Adapter.move(actor,x,y,z,n.sneak and 'SneakWalk' or 'Walk'),false
end
local function dependent(n,t)
    for _,q in ipairs(n.queue) do if q.prerequisite==t.id then return true end end
    return false
end
H.moveTo=movement
H.hasDependent=dependent
function H.step(actor)
    local n=H.state(actor); if not n then return {} end
    H.actors[n.id]=actor
    H.syncIgnore(n,actor)
    if actor.setUseless then actor:setUseless(true) end
    if n.nearbyState~='Neutralize' and n.nearbyState~='Kite' and n.nearbyState~='Hide' and n.nearbyState~='Flee'
        and H.selfCare(actor,n) then return {} end
    local handled,nearby=H.nearbyStep(actor,n)
    if handled then return nearby end
    if n.danger and n.nearbyState~='Observe' then
        local current=Core.next(n); if current then current.lastRestHour=nil; current.sleepStarted=nil end
        if n.threat and n.threat.action=='flee' and n.escapeTo then
            local sq=getCell():getGridSquare(n.escapeTo.x,n.escapeTo.y,n.escapeTo.z)
            if sq and sq:isFree(false) then
                n.status='Fleeing danger'
                local move=Adapter.move(actor,n.escapeTo.x+0.5,n.escapeTo.y+0.5,n.escapeTo.z)
                return {move}
            end
        end
        n.status='Paused for immediate danger'; return {}
    end
    if n.interaction and (not Core.next(n) or dist(actor,player())<=4) then return H.autonomyStep(actor,n) end
    if n.supplyRequest then
        local supplyTasks=H.autonomyStep(actor,n)
        if #supplyTasks>0 then return supplyTasks end
    end
    local t=Core.next(n)
    if not t then return H.autonomyStep(actor,n) end
    if Config.ignoreMode and t.type=='follow' then return {} end
    if t.player_id~=H.playerID() then Core.finish(n,t,false,'Requester is no longer here.',hour()); return {} end
    if t.status=='queued' and n.emotions.sadness+n.emotions.loneliness>40 then
        t.initiative=t.initiative or seconds()+math.max(1,4-n.profile.skills.endurance*0.25)
        if seconds()<t.initiative then n.status='Taking a moment before starting'; return {} end
    end
    t.status='running'; n.status=t.type..' / '..(t.phase or 'walking'); t.walking=false
    local handled,extended=H.extendedStep(actor,n,t)
    if handled then return extended end
    local move,arrived
    if t.type=='follow' then
        local p=player()
        if t.sideActivity=='loot' or (n.brain and n.brain.override=='follow-loot') then
            local looting,lootTasks=H.followLootStep(actor,n,t)
            if looting then return lootTasks end
        end
        local d=dist(actor,p)
        local stop=Config.followStopDistance or 3.2
        local resume=Config.followResumeDistance or 5.5
        if n.navPlan and n.navPlan.purpose=='regroup' then
            if d>resume and actor:getZ()==p:getZ() then
                local steps=Nav.step(actor,n)
                if n.navPlan then n.status='Finding a way back to you'; return steps end
            else
                n.navPlan=nil
            end
        end
        if t.parked and d<=resume then
            n.status='Following you'
            Adapter.clearMovement(actor)
            return {}
        end
        t.parked=false
        move,arrived=movement(actor,n,t,p:getX(),p:getY(),p:getZ(),stop)
        if arrived then
            t.parked=true
            n.status='Following you'
            Adapter.clearMovement(actor)
            return {}
        end
        if move and not n.sneak and d>6 then
            move.walkType=d>10 and 'Run' or 'Walk'
            move.closeSlow=d<=8
        elseif move and n.sneak then
            move.walkType='SneakWalk'
            move.closeSlow=true
        elseif move then
            move.walkType='Walk'
            move.closeSlow=true
        end
    elseif t.type=='wait' then
        move,arrived=movement(actor,n,t,t.target.x+0.5,t.target.y+0.5,t.target.z,0.8)
    elseif t.type=='fetch' then
        if t.phase=='deliver' then
            local items=actor:getInventory():getItems(); local carried
            for i=0,items:size()-1 do
                local item=items:get(i)
                if tostring(item:getID())==t.target.itemID
                    or (t.target.itemType and item:getFullType()==t.target.itemType and not carried) then
                    carried=item; break
                end
            end
            if not carried then Core.finish(n,t,false,'The carried item is missing; nothing was recreated.',hour()); return {} end
            t.target.itemID=tostring(carried:getID())
            move,arrived=movement(actor,n,t,player():getX(),player():getY(),player():getZ(),1.3)
            if arrived then
                if not H.canTouch(actor,player():getSquare()) then Core.finish(n,t,false,'Cannot hand over through a wall or window.',hour()); return {} end
                local ok=H.transfer(actor:getInventory(),player():getInventory(),carried,player())
                Core.finish(n,t,ok,ok and 'Delivered the requested item.' or 'Could not transfer the item.',hour())
                H.say(n,n.status); return {}
            end
        else
            local permission=H.data.permissions[t.target_id]
            local container,item,sq=H.resolve(t.target)
            if not permission or permission.owner~=t.player_id or not container then Core.finish(n,t,false,'Item missing or permission revoked.',hour()); H.say(n,n.status); return {} end
            local approach,ready,anim=Adapter.lootApproach(actor,sq)
            if not ready then
                move=approach
                if not move then Core.finish(n,t,false,'No accessible tile beside the container.',hour()); return {} end
                n.status='Walking to the container'
            elseif H.canTouch(actor,sq) then
                if not H.transfer(container,actor:getInventory(),item,actor) then Core.finish(n,t,false,'Item transfer failed.',hour()); return {} end
                t.phase='deliver'; t.stalled=0; H.data.permissions[t.target_id]=nil
                n.status='Took '..item:getDisplayName()
                if actor.faceLocationF then actor:faceLocationF(sq:getX(),sq:getY()) end
                return {}
            else
                local task=Adapter.takeFromContainer(item:getFullType(),sq:getX(),sq:getY(),sq:getZ(),1)
                task.anim=anim or 'Loot'
                t.phase='deliver'; t.stalled=0; H.data.permissions[t.target_id]=nil
                t.target.itemType=item:getFullType()
                n.status='Looting the container'
                return {task}
            end
        end
    end
    if arrived and t.type~='fetch' then
        if dependent(n,t) then Core.finish(n,t,true,'Reached the requested position.',hour())
        else n.status=t.type=='follow' and 'Following you' or 'Staying here' end
    end
    return move and {move} or {}
end
ZombiePrograms=ZombiePrograms or {}
ZombiePrograms.HumanNPC={
    Prepare=function(actor) Adapter.prepare(actor); return {status=true,next='Main',tasks={}} end,
    Main=function(actor)
        local ok,tasks=pcall(H.step,actor)
        if not ok then
            local n=H.state(actor); if n then n.status='Actor adapter error; orders paused.' end
            if not H.adapterError then print('[HumanNPC] Actor adapter failed: '..tostring(tasks)); H.adapterError=true end
            tasks={}
        end
        return {status=true,next='Main',tasks=tasks}
    end
}
function H.debugDirect(n,kind,target)
    if not Settings.debug() then return end
    return H.direct(n,kind,target)
end
function H.remove(n)
    if not Settings.debug() or not H.data or H.data.npcs[n.id]~=n then return false end
    local actor=H.actors[n.id]
    if not actor or not Adapter.remove(actor) then
        H.notify('Could not remove this NPC: Bandits actor unavailable.')
        return false
    end
    if H.pending and H.pending.npc==n.id then H.pending=nil end
    if H.panel and H.panel.npc==n then H.panel:removeFromUIManager(); H.panel=nil end
    World.leaveGroup(H.data.world,n)
    if H.data.world and n.tileID and H.data.world.tiles[n.tileID] then
        H.data.world.tiles[n.tileID].npcs[n.uuid]=nil
    end
    H.actors[n.id]=nil; H.data.npcs[n.id]=nil
    if H.nearbyThreat then H.nearbyThreat[n.id]=nil end
    if H.nearbyObservers then H.nearbyObservers[n.id]=nil end
    H.notify(n.name..' removed.')
    return true
end
function H.spawn()
    if not Settings.debug() then return H.notify('Enable Debug Mode to spawn NPCs.') end
    if not H.data or not BanditServer or not BanditServer.Spawner or not BanditCustom then return H.notify('Bandits V2 is not ready.') end
    local chosen=Adapter.clan()
    if not chosen then return H.notify('No Bandits character definitions are loaded.') end
    local p=player(); local sq
    for _,offset in ipairs({{2,0},{-2,0},{0,2},{0,-2}}) do
        local candidate=getCell():getGridSquare(math.floor(p:getX())+offset[1],math.floor(p:getY())+offset[2],p:getZ())
        if candidate and candidate:isFree(false) then sq=candidate; break end
    end
    if not sq then return H.notify('No clear nearby spawn tile.') end
    H.data.nextID=H.data.nextID+1
    local key=-9000000-H.data.nextID; local id=tostring(key)
    local n=Core.new(id,nil,hour(),nil,require('HN/Profile').rng(tostring(getTimestampMs())..id))
    n.appearance.clanID=chosen
    local name=n.name
    if H.data.world then
        n.uuid=Identity.uuid(H.data.world.seed..':'..id)
        local tx,ty=World.coordinates(sq:getX(),sq:getY())
        World.place(H.data.world,n,World.ensure(H.data.world,tx,ty,nil,hour()))
    end
    H.data.npcs[id]=n
    local ok,created=Adapter.spawn(p,{cid=chosen,size=1,program='HumanNPC',stage='Prepare',
        hostile=false,hostileP=false,loyal=true,permanent=true,key=key,fullname=name,
        spawnPoints={{x=sq:getX(),y=sq:getY(),z=sq:getZ()}}})
    if ok and created==0 then
        if H.data.world and n.tileID then H.data.world.tiles[n.tileID].npcs[n.uuid]=nil end
        H.data.npcs[id]=nil; return H.notify('Spawn failed. Check Bandits compatibility.')
    end
    if not ok then
        n.mode='materializing'; n.status='Spawn result uncertain; no automatic retry.'
        return H.notify('Spawn result is uncertain. Check the game log before trying again.')
    end
    Log.emit('spawn',n.uuid,'requested',hour())
    H.notify('Requested '..name..'. Right-click nearby to talk once the survivor appears.')
end
-- §4.1: indoor activities appear inside buildings, everything else outdoors; never visible or next to the player.
local INDOOR_ACTIVITY={Looting=true,Resting=true,Sleeping=true,Hiding=true}
local function spawnSquare(n,p)
    if not n.tileID then return nil end
    local indoor=INDOOR_ACTIVITY[n.abstract and n.abstract.state or '']==true
    local fallback
    for _,radius in ipairs({18,24,30}) do
        for _,offset in ipairs({{radius,0},{-radius,0},{0,radius},{0,-radius},
            {radius,radius},{-radius,radius},{radius,-radius},{-radius,-radius}}) do
            local x=math.floor(p:getX())+offset[1]; local y=math.floor(p:getY())+offset[2]
            if World.id(World.coordinates(x,y))==n.tileID then
                local sq=getCell():getGridSquare(x,y,p:getZ())
                if sq and sq:isFree(false) and not sq:isCanSee(p:getPlayerNum())
                    and not sq:isCouldSee(p:getPlayerNum()) then
                    local inRoom=sq:getRoom()~=nil
                    if inRoom==indoor then return sq end
                    if not inRoom then fallback=fallback or sq end
                end
            end
        end
    end
    return fallback
end
local function materializeInventory(n,actor)
    local a=n.abstract; if not a then return end
    local inv=actor:getInventory()
    for _,pair in ipairs({{'food','Base.Crisps'},{'water','Base.WaterBottle'},{'medical','Base.Bandage'}}) do
        local category,fullType=pair[1],pair[2]
        if getScriptManager():FindItem(fullType) then
            local count=math.min(20,math.floor(a[category] or 0))
            for _=1,count do
                local ok,item=pcall(function() return inv:AddItem(fullType) end)
                if not ok or not item then break end
                a[category]=a[category]-1
            end
        end
    end
    inv:setDrawDirty(true)
end
-- §3.13: once the death tile is simulated for real, part of the lost inventory lies where the NPC died.
function H.placeRemains(world,p)
    for _,n in pairs(H.data.npcs) do
        local death=n.dead and n.death
        if death and not death.remainsPlaced and death.tileID==n.tileID then
            local tx,ty=World.coordinates(p:getX(),p:getY())
            local tile=world.tiles[death.tileID]
            if tile and math.max(math.abs(tile.x-tx),math.abs(tile.y-ty))<=1 then
                local sq=spawnSquare(n,p)
                if sq then
                    death.remainsPlaced=true
                    for category,fullType in pairs({food='Base.Crisps',water='Base.WaterBottle'}) do
                        local count=math.min(3,math.floor(((death.lost or {})[category] or 0)/2))
                        for _=1,count do pcall(function() sq:AddWorldInventoryItem(fullType,0.5,0.5,0) end) end
                    end
                    Log.emit('tile',n.uuid,'remains_placed',hour())
                end
            end
        end
    end
end
function H.simulateWorld()
    if not H.data or not H.data.world or not player() then return end
    local p=player(); local h=hour(); local world=H.data.world
    local tx,ty=World.coordinates(p:getX(),p:getY())
    local tileID=World.id(tx,ty)
    if H.lastPopulationTile~=tileID then
        World.populate(world,H.data.npcs,tx,ty,Config.populationRadiusTiles,h,function()
            H.data.nextID=H.data.nextID+1; return tostring(-9000000-H.data.nextID)
        end)
        H.lastPopulationTile=tileID
    end
    world.playerTileID=tileID
    World.step(world,H.data.npcs,h)
    H.placeRemains(world,p)
    if not BanditServer or not BanditServer.Spawner then return end
    if seconds()<(H.nextMaterialize or 0) then return end
    H.nextMaterialize=seconds()+5
    local visible=0; for _ in pairs(H.actors) do visible=visible+1 end
    if visible>=Config.maxNPCs then return end
    local selectedClan=Adapter.clan(); if not selectedClan then return end
    local best,bestDistance,bestSquare
    for _,n in pairs(H.data.npcs) do
        if n.mode=='abstract' and not n.dead and n.tileID and world.tiles[n.tileID] then
            local tile=world.tiles[n.tileID]
            local x0=tile.x*Config.tileSize; local y0=tile.y*Config.tileSize
            local dx=math.max(x0-p:getX(),0,p:getX()-(x0+Config.tileSize))
            local dy=math.max(y0-p:getY(),0,p:getY()-(y0+Config.tileSize))
            local distance=math.sqrt(dx*dx+dy*dy)
            if distance<=Config.simulationRadius and (not bestDistance or distance<bestDistance) then
                local sq=spawnSquare(n,p)
                if sq then best=n; bestDistance=distance; bestSquare=sq end
            end
        end
    end
    if not best then return end
    best.appearance.clanID=best.appearance.clanID or selectedClan
    selectedClan=best.appearance.clanID
    best.mode='materializing'; best.position={x=bestSquare:getX(),y=bestSquare:getY(),z=bestSquare:getZ()}
    local ok,count=Adapter.spawn(p,{cid=selectedClan,size=1,program='HumanNPC',stage='Prepare',
        hostile=false,hostileP=false,loyal=true,permanent=true,key=tonumber(best.id),fullname=best.name,
        spawnPoints={{x=best.position.x,y=best.position.y,z=best.position.z}}})
    if ok and count==0 then best.mode='abstract'; best.position=nil end
    -- An exception after an actor was created is ambiguous: never auto-retry that ID.
    if not ok then best.status='Materialization uncertain; no automatic duplicate spawn.' end
    Log.emit('materialization',best.uuid,ok and 'requested' or 'uncertain',h)
end
function H.give(n)
    local actor=H.actors[n.id]
    if not H.closeEnough(actor,player()) or not H.canTouch(actor,player():getSquare()) then return end
    local items=player():getInventory():getItems(); local item
    for i=0,items:size()-1 do if items:get(i):getFullType()=='Base.Bandage' then item=items:get(i); break end end
    if not item then return H.notify('You need a clean Bandage in your main inventory.') end
    if H.transfer(player():getInventory(),actor:getInventory(),item,actor) then
        H.receiveSupply(n,actor,item,H.playerID())
    end
end
function H.inviteGroup(n)
    if not H.data or not H.data.world then return H.notify('The world record is unavailable.') end
    local actor=H.actors[n.id]
    if not actor or not H.closeEnough(actor,player()) then return H.notify('Come closer to invite this survivor.') end
    local pid=H.playerID()
    if Core.getTrust(n,pid)<5 then
        return H.notify(n.name..' does not trust you enough to join yet.')
    end
    local ok,group=World.joinPlayerGroup(H.data.world,n,pid,hour())
    if not ok then return H.notify(group) end
    Core.remember(n,'I joined '..group.name..' with the player.',hour(),7,'group',
        'I joined the player group.',pid)
    H.say(n,'I will join your group. We should look out for each other.')
    H.notify(n.name..' joined '..group.name..'.')
end
-- §2.6.3 checks before a paused task becomes the main task again.
function H.taskMemoryContext(n,actor)
    return {
        targetExists=function(task)
            local target=task.target
            if type(target)=='table' and target.itemID and H.resolve then
                local _,item=H.resolve(target)
                return item~=nil
            end
            return true
        end,
        issuerValid=function(task)
            if task.issuer=='player' or task.issuer==H.playerID() then
                return player()~=nil and not Config.ignoreMode
            end
            return true
        end,
        completed=function(task)
            if not task.legacyId then return false end
            for _,q in ipairs(n.queue) do if q.id==task.legacyId then return false end end
            return true
        end,
    }
end
-- Environment for Perception.sightRange: time of day, weather, own panic/injuries.
local function sightEnv(n,actor)
    local env={panic=n.needs and n.needs.panic or 0,
        injured=n.maxHealth and 1-actor:getHealth()/n.maxHealth or 0,
        perception=n.profile and n.profile.skills and n.profile.skills.scouting}
    pcall(function()
        local hourOfDay=getGameTime():getHour()
        env.night=hourOfDay>=21 or hourOfDay<5
        local climate=getClimateManager and getClimateManager()
        if climate then
            env.fog=(climate:getFogIntensity() or 0)>0.4
            env.rain=(climate:getRainIntensity() or 0)>0.3
        end
    end)
    return env
end
local function facing(actor)
    local ok,angle=pcall(function() return actor:getDirectionAngle() end)
    return ok and type(angle)=='number' and angle or 0
end
local function updateNPC(id,actor,list)
        local n=H.data.npcs[id]; H.syncIgnore(n,actor)
        local h=hour(); Core.decay(n,h)
        local env=sightEnv(n,actor)
        local sightRange=Behavior.Perception.sightRange(env)
        local danger=false; local enemies=0; local nearest=99; local closest; local enemyArmed=false; local enemyFirearm=false
        local triggered=false; local enemyKind='zombie'; local observedPeer; local peerDistance=99; local closestSeen=false
        local zombiePositions={}
        local detectRange=(Config.behavior and Config.behavior.zombieDetectRange) or 18
        for i=0,list:size()-1 do
            local other=list:get(i)
            if other~=actor and not other:isDead() and dist(actor,other)<detectRange then
                local canSee=actor:CanSee(other)
                local brain=Adapter.brain(other)
                if brain and canSee then
                    local peer=H.state(other)
                    local characterID=Adapter.characterID(other)
                    local peerID=peer and peer.id or (characterID and 'bandit-'..tostring(characterID))
                    if peerID then Core.meet(n,{id=peerID,name=peer and peer.name or brain.fullname or 'Survivor'},h,0) end
                    local distance=dist(actor,other)
                    if not brain.hostile and not brain.hostileP and distance<peerDistance then
                        observedPeer=other; peerDistance=distance
                    end
                end
                local isEnemy=(not brain and not H.state(other)) or (brain and (brain.hostile or brain.hostileP))
                local distance=dist(actor,other)
                local perceived,contactTriggered=false,false
                if isEnemy then
                    local target=other.getTarget and other:getTarget()
                    -- Engine line of sight plus §2.3 range limits (night, weather, panic); very close ones are heard.
                    perceived,contactTriggered=Behavior.Perception.enemyContact({distance=distance,canSee=canSee,
                        sightRange=sightRange,targetsSelf=target==actor,targetsPlayer=target==player(),survivor=brain~=nil})
                end
                if perceived then
                    danger=true; enemies=enemies+1
                    if not brain then
                        zombiePositions[#zombiePositions+1]={
                            id=tostring(Adapter.characterID(other) or other),
                            x=other:getX(),y=other:getY(),z=other:getZ(),d=distance,
                        }
                    end
                    if other:getPrimaryHandItem() then
                        enemyArmed=true
                        if instanceof(other:getPrimaryHandItem(),'HandWeapon')
                            and other:getPrimaryHandItem():isRanged() then enemyFirearm=true end
                    end
                    if brain then enemyKind='survivor' end
                    if contactTriggered then triggered=true end
                    if distance<nearest then nearest=distance; closest=other; closestSeen=canSee==true end
                end
            end
        end
        local groupSize,groupMembers=Behavior.Perception.largestGroup(zombiePositions,
            Config.behavior and Config.behavior.zombieGroupMerge)
        local groupTier=Behavior.Perception.groupTier(groupSize)
        -- A clustered pack counts as a group even if only some are in melee.
        if groupSize>=(Config.behavior and Config.behavior.zombieGroupMedium or 3) and nearest<12 then
            triggered=true
        end
        if not Config.ignoreMode and (n.playerAggressor or n.hostilePlayer) and player() and dist(actor,player())<12 then
            danger=true; enemies=enemies+1; triggered=true; enemyKind='player'
            if player():getPrimaryHandItem() then
                enemyArmed=true
                if instanceof(player():getPrimaryHandItem(),'HandWeapon')
                    and player():getPrimaryHandItem():isRanged() then enemyFirearm=true end
            end
            if dist(actor,player())<nearest then nearest=dist(actor,player()); closest=player() end
        end
        if Config.ignoreMode and not n.playerAggressor and not n.hostilePlayer then
            if enemyKind=='player' then
                danger=false; enemies=0; closest=nil; nearest=99; triggered=false; enemyKind='zombie'
                groupSize,groupTier=0,'single'
            end
        end
        H.nearbyThreat=H.nearbyThreat or {}
        H.nearbyObservers=H.nearbyObservers or {}
        H.nearbyObservers[id]=observedPeer
        H.nearbyThreat[id]={count=enemies,triggered=triggered,armed=enemyArmed,
            firearm=enemyFirearm,kind=enemyKind,target=closest,nearest=nearest<99 and nearest or nil,
            groupSize=groupSize,groupTier=groupTier,seen=closestSeen}
        Behavior.boot(n)
        Behavior.Perception.clearTransient(n)
        Behavior.Perception.fadeLastKnown(n,h)
        local observer={x=actor:getX(),y=actor:getY(),facing=facing(actor)}
        for _,z in ipairs(zombiePositions) do
            Behavior.Perception.observeEntity(n,z,'zombie',h,{env=env,observer=observer,range=math.min(detectRange,sightRange)})
        end
        if closest and enemyKind~='zombie' then
            Behavior.Perception.observeEntity(n,{
                id=tostring(closest),x=closest:getX(),y=closest:getY(),z=closest:getZ(),
            },enemyKind,h,{env=env,observer=observer,range=math.min(detectRange,sightRange)})
        end
        local pack=Behavior.Perception.describeGroup(groupMembers,observer)
        local bigPack=pack and (pack.tier=='medium' or pack.tier=='large')
        -- §2.11: packs become danger zones that routes and exploring avoid for a while.
        if bigPack then Behavior.Places.note(n,'danger',pack.x,pack.y,actor:getZ(),h,8+pack.count) end
        -- §2.8: tell nearby group members about packs, hostile people and own injuries.
        if n.groupID then
            local members={}
            for peerID in pairs(H.actors) do
                local other=H.data.npcs[peerID]
                if other and other.groupID==n.groupID then members[#members+1]=other end
            end
            local function between(a,b)
                local aa,bb=H.actors[a.id],H.actors[b.id]
                return aa and bb and dist(aa,bb) or 999
            end
            if bigPack then
                Behavior.Group.share(n,members,{kind='zombieGroup',x=pack.x,y=pack.y,z=actor:getZ(),
                    size=pack.count,tier=pack.tier},h,between)
            end
            if enemyKind~='zombie' and closest then
                Behavior.Group.share(n,members,{kind='hostile',x=closest:getX(),y=closest:getY(),z=closest:getZ()},h,between)
            end
            if n.maxHealth and actor:getHealth()<n.maxHealth*0.4 then
                Behavior.Group.share(n,members,{kind='injured',x=actor:getX(),y=actor:getY(),z=actor:getZ()},h,between)
            end
        end
        if danger and not n.danger
            and h-(n.lastThreatenedHour or -100)>=((Config.behavior and Config.behavior.threatenedEventHours) or 0.25) then
            Core.event(n,'threatened',h); n.lastThreatenedHour=h
        end
        local wasDanger=n.danger
        n.danger=danger
        n.threatGroup={size=groupSize,tier=groupTier}
        if wasDanger and not danger and not n.playerAggressor and not n.hostilePlayer then
            Adapter.clear(actor)
            Adapter.resumeProgram(actor)
            -- Fleeing NPCs first cool down through Careful; States restores the memory task then.
            if n.behavior and n.behavior.state~='Fleeing' and n.behavior.state~='Danger' then
                Behavior.Tasks.restoreMemory(n,h,H.taskMemoryContext(n,actor))
            end
            local interrupted=Core.next(n)
            if interrupted then
                interrupted.walking=false; interrupted.stalled=0
                interrupted.lastX=nil; interrupted.lastY=nil; interrupted.anchorDist=nil; interrupted.lastRestHour=nil
                n.status='Resuming '..interrupted.type
            elseif n.behavior and n.behavior.mainTask then
                n.status='Resuming '..tostring(n.behavior.mainTask.type)
            end
        end
        local escape
        if closest then
            local vx=actor:getX()-closest:getX(); local vy=actor:getY()-closest:getY()
            local length=math.max(0.1,math.sqrt(vx*vx+vy*vy))
            vx,vy=vx/length,vy/length
            local function nearZombie(x,y)
                for _,z in ipairs(zombiePositions) do
                    if (z.x-x)^2+(z.y-y)^2<9 then return true end
                end
                return false
            end
            for _,turn in ipairs({0,0.6,-0.6,1.2,-1.2}) do
                local c,s=math.cos(turn),math.sin(turn)
                local dx,dy=vx*c-vy*s,vx*s+vy*c
                for _,reach in ipairs({8,5}) do
                    local x=math.floor(actor:getX()+dx*reach); local y=math.floor(actor:getY()+dy*reach)
                    local sq=getCell():getGridSquare(x,y,actor:getZ())
                    if sq and sq:isFree(false) and not nearZombie(x+0.5,y+0.5) then
                        escape={x=x,y=y,z=actor:getZ()}; break
                    end
                end
                if escape then break end
            end
        end
        n.escapeTo=escape
        -- No free square away from the threat, or threats on three sides: running is no longer an option.
        n.cornered=closest~=nil and (escape==nil or Behavior.Danger.surrounded({x=actor:getX(),y=actor:getY()},
            zombiePositions,(Config.behavior and Config.behavior.hideSurroundRange) or 10))
        local allies=0
        for peerID,peer in pairs(H.actors) do
            if peerID~=id and dist(actor,peer)<=6 then
                local other=H.data.npcs[peerID]
                if other and n.groupID and n.groupID==other.groupID then allies=allies+1 end
            end
        end
        n.threat=Threat.assess(n,{count=enemies,nearest=nearest<99 and nearest or nil,
            health=math.max(0,math.min(1,actor:getHealth()/(n.maxHealth or 4))),
            endurance=n.needs.endurance,allies=allies,escape=not n.cornered,
            armed=enemyArmed,firearm=enemyFirearm,
            selfArmed=actor:getPrimaryHandItem()~=nil,
            playerHostile=n.playerAggressor or n.hostilePlayer,
            triggered=triggered,groupSize=groupSize,groupTier=groupTier})
        if n.threat.action=='warn' and h-(n.lastWarning or -100)>=1 then
            H.say(n,'Something dangerous is nearby. Stay alert.'); n.lastWarning=h
        elseif groupTier=='large' and h-(n.lastGroupWarning or -100)>=2 then
            H.say(n,'Too many zombies. We need to get out of here!'); n.lastGroupWarning=h
        end
        local health=actor:getHealth()
        if n.health and health<n.health-0.01 then Core.event(n,'injured',h) end
        if n.health and health>n.health+0.05 then Core.event(n,'helped',h) end
        n.health=health
        if not Config.ignoreMode and H.closeEnough(actor,player()) then
            n.lastContact=h
            if actor:CanSee(player()) then
                Core.meet(n,{id=H.playerID(),name='Player'},h,0)
            end
        end
        if h-n.lastContact>=Config.lonelinessHours and h-n.lastAbandoned>=Config.lonelinessHours then
            Core.event(n,'abandoned',h); n.lastAbandoned=h
        end
        local previousState=n.nearbyState
        H.updateLife(n,actor)
        H.updateNearbyState(n,actor)
        if danger then
            local contact=enemyKind..' '..(closestSeen and 'seen' or 'heard')..' '..math.floor(nearest+0.5)..' tiles away'
            if n.nearbyState=='Observe' then
                n.status='Careful: '..contact
            elseif n.nearbyState~='Hide' and n.nearbyState~='Flee' and n.nearbyState~='Kite' and n.nearbyState~='Neutralize' then
                n.status='Paused for immediate danger ('..contact..')'
            end
        end
        if not n.danger and not Config.ignoreMode and not H.pending then
            local ok,sent=pcall(H.sendPlanning,n,actor)
            if not (ok and sent) then pcall(H.sendThinking,n,actor) end
        end
        Nav.track(actor,n)
        Nav.monitor(actor,n)
        local fighting=n.nearbyState=='Neutralize' or n.nearbyState=='Kite' or n.nearbyState=='Hide'
            or n.nearbyState=='Flee'
        if fighting then
            n.followLootTarget=nil
            if H.pending and H.pending.npc==id and H.pending.interaction then H.pending=nil end
            n.interaction=nil
            local brain=Adapter.brain(actor)
            if not Config.ignoreMode and (n.playerAggressor or n.hostilePlayer) then
                Adapter.defendAgainstPlayer(actor)
            elseif brain and (not brain.program or brain.program.name~='HumanNPC') then
                Adapter.ensureProgram(actor)
            end
            local target=not Config.ignoreMode and (n.playerAggressor or n.hostilePlayer) and player() or closest
            if previousState~=n.nearbyState and not Adapter.hasCombatTask(actor) then
                Adapter.clearMovement(actor)
            end
            Adapter.trackCombat(actor,target)
        elseif previousState~=n.nearbyState then
            Adapter.clearMovement(actor)
            n.combatRetreat=nil
            if not n.playerAggressor and not n.hostilePlayer then Adapter.restoreHumanNPC(actor) end
        end
        local t=Core.next(n)
        if t and t.type=='follow' and n.followLootTarget
            and dist(actor,player())>6 then
            n.followLootTarget=nil
            n.lastFollowLootScan=nil
            Adapter.clear(actor)
            t.walking=false; t.stalled=0; t.lastX=nil; t.lastY=nil; t.anchorDist=nil
        end
        if t and t.walking and not danger then
            local towardX,towardY=actor:getX(),actor:getY()
            if (t.type=='follow' or t.phase=='deliver') and player() then towardX,towardY=player():getX(),player():getY()
            elseif t.target then towardX,towardY=t.target.x or towardX,t.target.y or towardY end
            local targetDist=math.sqrt((actor:getX()-towardX)^2+(actor:getY()-towardY)^2)
            -- Progress means leaving the anchor area or closing in; sliding along a wall is a stall.
            local moved=t.lastX and math.sqrt((actor:getX()-t.lastX)^2+(actor:getY()-t.lastY)^2) or 99
            if moved>1.2 or targetDist<(t.anchorDist or 99999)-0.75 then
                t.lastX=actor:getX(); t.lastY=actor:getY(); t.anchorDist=targetDist; t.stalled=0
            else
                t.stalled=(t.stalled or 0)+1
            end
            if t.stalled>=math.max(8,math.floor(Config.movementTimeoutSeconds*0.45)) then
                t.retries=(t.retries or 0)+1; t.stalled=0; t.lastX=nil; t.lastY=nil; t.anchorDist=nil
                Adapter.clear(actor)
                local unstick,kind=Nav.unstick(actor,n,towardX,towardY)
                if unstick then
                    Bandit.AddTask(actor,unstick)
                    n.status=kind=='climb' and 'Climbing a fence to keep moving' or 'Stepping away from a wall'
                end
                if t.type=='follow' and not n.followLootTarget and player() then
                    Nav.planTo(actor,n,{x=math.floor(towardX),y=math.floor(towardY),z=player():getZ()},'regroup',
                        {nearest=true,purpose='regroup'})
                end
                if n.followLootTarget then
                    n.followLootBlocked=n.followLootBlocked or {}
                    n.followLootBlocked[n.followLootTarget.itemID]=seconds()+30
                    n.followLootTarget=nil; n.lastFollowLootScan=nil; t.retries=0
                    n.status='Leaving unreachable loot and following again'
                elseif t.type=='follow' then
                    t.retries=0; t.parked=false
                    if not unstick then n.status='Regrouping to keep following' end
                elseif t.retries>Config.maxRetries then
                    Core.finish(n,t,false,'Could not reach the target after three attempts.',h); H.say(n,n.status)
                end
            end
        end
end
function H.tick()
    if not H.data or not player() then return end
    local now=seconds(); if now<(H.nextPoll or 0) then return end; H.nextPoll=now+1
    local list=getCell():getZombieList(); H.actors={}
    H.appearanceActors=H.appearanceActors or setmetatable({},{__mode='k'})
    for i=0,list:size()-1 do local actor=list:get(i); local n=H.state(actor)
        if not H.hits[actor] then H.dispositions[actor]=H.observeDisposition(actor) end
        if n and not actor:isDead() then
            H.actors[n.id]=actor
            if not n.startGearApplied then n.startGearPlan=n.startGearPlan or Gear.plan(n) end
            local appeared=false
            if not H.appearanceActors[actor] and Adapter.appearance(actor,n.appearance,n.startGearPlan) then
                H.appearanceActors[actor]=true
                appeared=true
            end
            if n.mode=='materializing' then
                n.abstractHealthPending=n.health or 1
                n.mode='full'; materializeInventory(n,actor); n.status='Arrived from the area.'
                Log.emit('materialization',n.uuid,'arrived',hour())
            end
            n.position={x=actor:getX(),y=actor:getY(),z=actor:getZ()}
            if not n.startGearApplied and n.mode=='full' then Gear.apply(n,actor) end
            if appeared then Gear.wearExisting(n,actor) end
        end
    end
    H.simulateWorld()
    for id,actor in pairs(H.actors) do
        local ok,reason=pcall(updateNPC,id,actor,list)
        if not ok then
            local n=H.data.npcs[id]; n.status='NPC update paused after error.'
            if not n.updateErrorLogged then
                n.updateErrorLogged=true
                Log.emit('error',n.uuid,'npc_update_failed',hour())
            end
        end
    end
    for aid,a in pairs(H.actors) do for bid,b in pairs(H.actors) do
        if aid<bid and dist(a,b)<3 and a:CanSee(b) and not H.data.npcs[aid].danger and not H.data.npcs[bid].danger then
            local line=Core.social(H.data.npcs[aid],H.data.npcs[bid],hour())
            if line then H.say(H.data.npcs[aid],line) end
        end
    end end
    poll()
end
Life.attach(H,Core)
NearbyActions.attach(H,Core)
-- §2.3.7: NPCs hear world sounds; they only learn direction, rough distance and loudness.
function H.onWorldSound(x,y,z,radius,volume,source)
    if not H.data or not H.actors then return end
    local fromZombie=source and instanceof(source,'IsoZombie') and not Adapter.brain(source)
    local kind=Behavior.Perception.classifySound(radius,volume,fromZombie)
    local h=hour()
    for id,actor in pairs(H.actors) do
        local n=H.data.npcs[id]
        if n and actor~=source and not n.dead then
            Behavior.Perception.hearSound(n,{x=x,y=y,z=z,radius=radius,kind=kind},h,{x=actor:getX(),y=actor:getY()})
        end
    end
end
if Events.OnWorldSound then
    Events.OnWorldSound.Add(function(...) pcall(H.onWorldSound,...) end)
end
Events.OnGameStart.Add(function()
    H.data=ModData.getOrCreate('HumanNPC_SP')
    if H.data.version and H.data.version~=1 and H.data.version~=2 and H.data.version~=3 then H.data=nil; H.notify('Unsupported Human NPC save version. Mod disabled.'); return end
    H.data.version=3; H.data.npcs=H.data.npcs or {}; H.data.permissions=H.data.permissions or {}; H.data.nextID=H.data.nextID or 0
    H.data.world=H.data.world or World.new(tostring(getTimestampMs())..':'..H.playerID(),hour())
    if not pcall(World.verify,H.data.world) then
        H.data.quarantinedWorld=H.data.world; H.data.world=nil
        Log.emit('persistence','world','invalid_record',hour())
    end
    H.data.locations=H.data.locations or {}
    H.pending=nil; H.actors={}
    H.data.quarantinedNPCs=H.data.quarantinedNPCs or {}
    for id,n in pairs(H.data.quarantinedNPCs) do
        if not H.data.npcs[id] and pcall(function() Core.upgrade(n); Core.verify(n) end) then
            H.data.npcs[id]=n; H.data.quarantinedNPCs[id]=nil
            Log.emit('persistence',id,'npc_restored',hour())
        end
    end
    for id,n in pairs(H.data.npcs) do
        local oldVersion=n.version
        local ok=pcall(function() Core.upgrade(n); Core.verify(n) end)
        if not ok then
            H.data.quarantinedNPCs[id]=n; H.data.npcs[id]=nil
            Log.emit('persistence',id,'npc_quarantined',hour())
        else
            if oldVersion==1 or oldVersion==2 then n.physicalProfileApplied=true; n.startGearApplied=true end
            n.interaction=nil; n.navPlan=nil; n.navBlocked=nil; n.navVisited=nil; n.navRetryAt=nil; n.lootSession=nil
            n.navBadEdges=nil; n.navRecovery=nil; n.navHeading=nil; n.navLast=nil; n.navLeaving=nil; n.navFloorFails=nil
            Behavior.boot(n)
            for _,t in ipairs(n.queue) do t.initiative=nil; t.lastX=nil; t.lastY=nil; t.anchorDist=nil; t.stalled=0; t.lastRestHour=nil end
        end
    end
    print('[HumanNPC] Singleplayer runtime ready (behavior v1)')
end)
Events.OnTick.Add(function()
    local ok,why=pcall(H.tick)
    if not ok and not H.tickError then H.tickError=true; H.notify('Human NPC update failed. Check the game log and dependency version.'); print('[HumanNPC] Update adapter error: '..tostring(why)) end
end)
return H
