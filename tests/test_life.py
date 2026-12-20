"""Deterministic behavior tests against actual Lua modules; engine surfaces are mocked."""
import unittest
from pathlib import Path
import test_singleplayer as fixtures
from bridge.service import TASK_KINDS, validate_request, validate_response
from test_bridge import request, response


class CharacterTests(unittest.TestCase):
    setUp = fixtures.CoreTests.setUp

    def test_age_distribution_boundaries_and_job_eligibility(self):
        self.lua.execute('''
            local P=require 'HN/Profile'
            local counts={0,0,0,0,0}
            for i=0,999 do
                local calls=0
                local age=P.age(function() calls=calls+1; return calls==1 and (i+0.5)/1000 or 0 end)
                for j,b in ipairs(P.ageBands) do if age>=b[1] and age<=b[2] then counts[j]=counts[j]+1 end end
            end
            local total=0; for _,b in ipairs(P.ageBands) do total=total+b[3] end
            for i,b in ipairs(P.ageBands) do assert(counts[i]==b[3]*(1000/total)) end
            for i=1,1000 do
                local p=P.generate('profile-'..i)
                assert(p.age>=18 and p.age<=75 and p.moral>=0 and p.moral<=100)
                assert(p.background:find(tostring(p.age),1,true))
                assert(p.traits.courage>=-50 and p.traits.courage<=50)
                assert(p.firstName and p.lastName)
                assert(p.appearance.skinTone=='light' or p.appearance.skinTone=='dark')
                assert(p.job~='pupil')
                for _,job in ipairs(P.jobs) do if p.job==job.id then
                    assert(p.age>=job.min and (not job.max or p.age<=job.max))
                end end
                for _,skill in pairs(p.skills) do assert(skill>=0 and skill<=10) end
                assert(Json.encode(p)==Json.encode(P.generate('profile-'..i)))
            end
        ''')

    def test_young_adult_occupation_rolls(self):
        self.lua.execute('''
            local P=require 'HN/Profile'
            local function profile(studyRoll)
                local calls=0
                return P.generate('controlled',function()
                    calls=calls+1
                    if calls==1 then return 0 end -- first age band
                    if calls==2 then return 0.3 end -- age 19
                    if calls==3 then return studyRoll end
                    return 0.1
                end)
            end
            assert(profile(0.1).job=='student')
            assert(profile(0.5).job=='apprentice')
            local randomJob=profile(0.9).job
            assert(randomJob~='student' and randomJob~='apprentice' and randomJob~='pupil')
        ''')

    def test_occupation_outfits_and_gender_choice(self):
        self.lua.execute('''
            local P=require 'HN/Profile'
            local female=P.outfit('office','female',function() return 0 end)
            local male=P.outfit('office','male',function() return 0 end)
            assert(female.Skirt=='Base.Skirt_Knees' and not female.Pants)
            assert(male.Pants=='Base.Trousers_Suit' and not male.Skirt)
            assert(P.outfit('doctor','female',function() return 1 end).Tshirt=='Base.Tshirt_Scrubs')
            assert(P.outfit('police','male',function() return 1 end).Jacket=='Base.Jacket_Police')
            assert(P.outfit('soldier','female',function() return 1 end).Shoes=='Base.Shoes_ArmyBoots')
            local p=P.generate('look-stable')
            assert(p.appearance.gender=='male' or p.appearance.gender=='female')
            assert(p.appearance.hairStyle~=nil and p.appearance.beardStyle~=nil)
            assert(Json.encode(p.appearance)==Json.encode(P.generate('look-stable').appearance))
        ''')

    def test_moral_distinguishes_hostile_neutral_friendly_and_killer(self):
        self.lua.execute('''
            local function penalty(moral,disposition,killer)
                local x=Core.new('witness','Witness',0); x.moral=moral; x.longTerm.grief=0; x.trust.p1=0
                local e={id='death:v',victimID='v',name='Victim',disposition=disposition,killerPlayer=killer}
                assert(Core.witnessDeath(x,e,1)); local rel=x.relationships.p1 or 0
                assert(not Core.witnessDeath(x,e,1) and (x.relationships.p1 or 0)==rel)
                return rel,x
            end
            local hostile,h=penalty(100,'hostile','p1'); assert(hostile==0 and h.longTerm.grief==0 and h.trust.p1==0)
            local neutral=penalty(100,'neutral','p1'); local friendly=penalty(100,'friendly','p1')
            assert(friendly<neutral and neutral<-20 and friendly<penalty(10,'friendly','p1'))
            local unattributed,u=penalty(100,'friendly',nil); assert(unattributed==0 and u.longTerm.grief>0 and u.trust.p1==0)
        ''')

    def test_brief_joy_does_not_erase_grief_next_day(self):
        self.lua.execute('''
            n.longTerm.grief=0; n.emotions.sadness=0
            Core.witnessDeath(n,{id='loss',victimID='friend',name='Friend',disposition='friendly'},0)
            Core.decay(n,24); local grief=n.longTerm.grief
            Core.change(n,{happiness=50,sadness=-10}); assert(Core.mood(n):find('still grieving'))
            Core.decay(n,48); assert(n.longTerm.grief==grief and n.emotions.sadness>0)
            Core.decay(n,72); assert(n.longTerm.grief==grief-1)
        ''')

    def test_memory_detail_fades_and_important_events_outlast_chat(self):
        self.lua.execute('''
            local M=require 'HN/Memory'; n.memories={}
            Core.remember(n,'Exact small talk',0,2,'conversation','Small talk','p1','small')
            Core.remember(n,'Exact major event',0,10,'death','A major loss','p1','large')
            assert(not Core.remember(n,'duplicate',0,10,'death','duplicate','p1','large'))
            M.prune(n,49); assert(n.memories[1].text=='Exact major event' and n.memories[2].text=='Small talk')
            M.prune(n,97); assert(#n.memories==1)
            M.prune(n,241); assert(n.memories[1].text=='A major loss')
            for i=1,100 do Core.remember(n,'chat '..i,242,1,'conversation') end
            assert(#n.memories==64 and n.memories[1].eventID=='large')
            M.prune(n,2401); assert(#n.memories==1 and n.memories[1].eventID=='large')
        ''')

    def test_questions_build_trust_once_and_migrate_old_save(self):
        self.lua.execute('''
            n.trust.p1=-10
            assert(Core.question(n,'p1',1)); assert(not Core.question(n,'p1',2))
            local answer=assert(Core.validate(n,r,ctx)); Core.apply(n,answer,ctx,2)
            assert(n.trust.p1==-9 and not n.openQuestion)
            Core.apply(n,answer,ctx,3); assert(n.trust.p1==-9)
            assert(Core.question(n,'p1',5))
            n.trust.p1=20; n.emotions.loneliness=0; assert(not Core.question(n,'p1',10))
            n.version=1; n.profile=nil; n.moral=nil; n.trust=nil; n.longTerm=nil; n.needs=nil
            n.relationships.p1=-17; n.emotions.anger=19
            local restored=Core.restore(Core.serialize(n))
            assert(restored.version==3 and restored.profile and restored.moral and restored.longTerm and restored.uuid)
            assert(restored.relationships.p1==-17 and restored.emotions.anger==19)
            assert(restored.appearance.gender and restored.appearance.outfit)
            local again=Core.restore(Core.serialize(restored)); assert(again.profile.background==restored.profile.background)
        ''')

    def test_bridge_and_lua_task_contracts_agree(self):
        registry = self.lua.eval("require 'HN/TaskRegistry'")
        self.assertEqual({k: v['kind'] for k, v in registry.items()}, TASK_KINDS)
        req = request()
        for kind, target_kind in TASK_KINDS.items():
            with self.subTest(kind=kind):
                target = 'none' if kind == 'cancel' else 'target'
                req['targets'][target] = {'kind': target_kind}
                res = response()
                res['tasks'] = [dict(type=kind, target_id=target, player_id='p1', npc_id='npc-1', priority=1, depends_on=0)]
                validate_response(res, req)
                self.lua.globals().kind = kind
                self.lua.globals().targetKind = target_kind
                self.lua.execute('''
                    ctx.targets.target={kind=targetKind}; r.tasks={task(kind,kind=='cancel' and 'none' or 'target')}
                    assert(Core.validate(n,r,ctx))
                ''')
        req['targets'] = {str(i): {'kind': 'ground'} for i in range(25)}
        validate_request(req, 1000)
        res['tasks'][0]['type'] = 'build'
        with self.assertRaises(ValueError):
            validate_response(res, req)

    def test_nearby_state_rules_distinguish_threats_and_needs(self):
        self.lua.execute('''
            local N=require 'HN/Nearby'
            local o={count=1,triggered=false,selfArmed=true,selfFirearm=false,hasFood=true,hasWater=true,
                trust=0,playerNear=false,playerClose=false,playerArmed=false}
            assert(N.choose(n,o)=='Observe')
            o.playerClose=true; local close=N.choose(n,o); assert(close=='Observe' or close=='Kite')
            o.playerClose=false
            o.guard=true; n.emotions.safety=-20; assert(N.choose(n,o)=='Kite')
            o.guard=false; n.emotions.safety=0
            o.triggered=true; local one=N.choose(n,o); assert(one=='Neutralize' or one=='Kite')
            o.count=3; assert(N.choose(n,o)=='Kite')
            o.count=4; o.groupSize=4; o.groupTier='large'
            assert(N.choose(n,o)=='Flee','Large zombie groups must flee')
            o.count=1; o.groupSize=nil; o.groupTier=nil; o.armed=true; o.targetFirearm=true; assert(N.choose(n,o)=='Flee')
            o.armed=false; o.targetFirearm=false; o.selfArmed=false; assert(N.choose(n,o)=='Flee')
            n.emotions.fear=35; assert(N.choose(n,o)=='Flee')
            o.selfArmed=true; n.emotions.fear=40; assert(N.choose(n,o)=='Flee')
            n.hideLatch=nil
            n.emotions.fear=0; o.hour=1; local alone=N.choose(n,o); assert(alone=='Neutralize' or alone=='Kite')
            o.count=0; o.guard=true; assert(N.choose(n,o)=='Guard')
            o.guard=false; n.needs.energy=10; n.emotions.fear=0; assert(N.choose(n,o)=='Rest')
            n.needs.energy=85; n.needs.food=50; o.hasFood=false; assert(N.choose(n,o)=='Looting')
            n.needs.food=15; o.hasFood=true; n.moral=10; n.emotions.anger=25
            o.playerClose=true; o.playerArmed=true; o.trust=-35
            assert(N.choose(n,o)=='Neutralize')
            o.playerFirearm=true; assert(N.choose(n,o)~='Neutralize')
            o.playerFirearm=false
            n.moral=80; assert(N.choose(n,o)~='Neutralize')
            o.playerArmed=false; o.playerClose=true; o.trust=-10
            assert(N.choose(n,o)~='Conversation','Proximity alone must not freeze autonomy')
        ''')


class LifeAdapterTests(unittest.TestCase):
    def setUp(self):
        fixtures.AdapterTests.setUp(self)
        self.lua.execute('''
            gameHour=1
            function getGameTime() return {getWorldAgeHours=function() return gameHour end} end
            function instanceof(item,kind)
                if kind=='Food' then return item and item.food==true end
                if kind=='IsoPlayer' then return item==p end
                if kind=='HandWeapon' then return item and item.weapon==true end
                if kind=='IsoZombie' then return item==actor or (item and item.md and item.md.brain) end
                return false
            end
            function actor:getHealth() return self.health or 1 end
            function actor:setHealth(value) self.health=value end
            function actor:isEquipped(item) return false end
            function item:getDisplayName() return 'Bandage' end
            function item:setWorldItem(value) self.world=value end
            targetSquare=square(0,0); worlds={}
            function targetSquare:getWorldObjects()
                local l=list(worlds); l.contains=function(_,obj) for _,v in ipairs(worlds) do if v==obj then return true end end; return false end
                return l
            end
            function targetSquare:removeWorldObject(obj)
                if self.failRemove then error('removal failed') end
                for i,v in ipairs(worlds) do if v==obj then table.remove(worlds,i); return end end
            end
            function targetSquare:transmitRemoveItemFromSquare() end
            world={getItem=function() return item end,removeFromWorld=function() end,removeFromSquare=function() end,setSquare=function() end}
            worlds[1]=world; item.world=world
            source:Remove(item)
            spec={kind='ground',x=0,y=0,z=0,itemID='123',itemType='Base.Bandage'}
            AdjacentFreeTileFinder.Find=function() return targetSquare end
            BanditUtils.GetCharacterID=function(c) return c.md.brain.key end
        ''')

    def test_ground_pickup_identity_capacity_rollback_and_replay(self):
        self.lua.execute('''
            actor.inv.full=true; assert(not HN.pickupGround(actor,spec) and #worlds==1)
            actor.inv.full=false; actor.inv.fail=true; assert(not HN.pickupGround(actor,spec) and #worlds==1)
            actor.inv.fail=false; targetSquare.failRemove=true
            assert(not HN.pickupGround(actor,spec) and #worlds==1 and #actor.inv.items==0 and item.world==world)
            targetSquare.failRemove=false; local ok,taken=HN.pickupGround(actor,spec)
            assert(ok and taken==item and #worlds==0 and actor.inv:contains(item) and item.world==nil)
            assert(not HN.pickupGround(actor,spec) and #actor.inv.items==1)
        ''')

    def test_pickup_updates_bandits_corpse_inventory(self):
        self.lua.execute('''
            local synced=0
            Bandit.UpdateItemsToSpawnAtDeath=function(who,brain)
                assert(who==actor and brain==actor.md.brain and actor.inv:contains(item))
                synced=synced+1
            end
            assert(HN.pickupGround(actor,spec))
            assert(synced==1 and actor.inv:contains(item))
        ''')

    def test_health_upgrade_keeps_existing_injury_ratio(self):
        self.lua.execute('''
            n.physicalProfileApplied=true; n.maxHealth=1.4; actor.health=0.7
            BanditBrain.Update=function(who,brain) assert(who==actor and brain.health==actor.health) end
            HN.updateLife(n,actor)
            assert(n.maxHealth>=4 and math.abs(actor.health/n.maxHealth-0.5)<0.001)
            assert(actor.md.brain.health==actor.health)
            local same=actor.health; HN.updateLife(n,actor); assert(actor.health==same)
        ''')

    def test_player_attack_creates_memory_and_enables_defense(self):
        self.lua.execute('''
            local updates=0
            BanditBrain.Update=function(who,brain) assert(who==actor); updates=updates+1 end
            actor.md.brain.id=314
            Bandit.ForceSyncPart=function(who,data)
                assert(who==actor and data.id==314 and data.hostileP and data.loyal==false
                    and data.program.name=='HumanNPC')
                actor.syncedHostility=true
            end
            function actor:faceThisObject(target) assert(target==p); self.facingPlayer=true end
            HN.recordHit(actor,p)
            assert(n.playerAggressor and n.lastAttack.by=='player')
            assert(actor.md.brain.hostileP and actor.md.brain.program.name=='HumanNPC')
            assert(Core.getTrust(n,'p1')<n.profile.initialTrust)
            assert(n.memories[1].summary=='The player attacked me.' and updates==1)
            assert(actor.syncedHostility and actor.facingPlayer)
            local F=require 'HN/Fallback'
            assert(F.reply(n,'Why did you attack me?'):find('You hit me',1,true))
        ''')

    def test_llm_memory_and_task_memory_contexts_do_not_collide(self):
        self.lua.execute('''
            local Memory=require 'HN/Memory'
            assert(HN.memoryContext==Memory.context)
            local ctx=HN.taskMemoryContext(n,actor)
            assert(type(ctx)=='table' and type(ctx.targetExists)=='function')
            assert(type(HN.memoryContext(n,1,'p1'))=='table')
        ''')

    def test_explicit_player_threat_triggers_defense_without_bridge(self):
        self.lua.execute('''
            BanditBrain.Update=function() end
            HN.converse(n,'I will kill you')
            assert(n.playerAggressor and n.lastThreat and n.lastThreat.by=='player')
            assert(actor.md.brain.hostileP and actor.md.brain.program.name=='HumanNPC')
            assert(HN.pending==nil and n.status=='Defending against a player threat')
            assert(n.memories[1].summary=='The player threatened me.')
        ''')

    def test_zombie_danger_pauses_without_erasing_order(self):
        self.lua.execute('''
            ctx.targets.p1={kind='player',label='player',player_id='p1'}
            r.emotions={}; r.relationship={delta=0,evidence=''}
            r.tasks={task('follow','p1')}
            Core.apply(n,assert(Core.validate(n,r,ctx)),ctx,1)
            n.danger=true
            HN.step(actor)
            assert(#n.queue==1 and n.status=='Paused for immediate danger')
            n.danger=false
            HN.step(actor)
            assert(#n.queue==1 and n.queue[1].status=='running')
            local Adapter=require 'HN/Adapter'
            actor.md.brain.program={name='Bandit',stage='Main'}
            BanditBrain.Update=function() end
            assert(Adapter.resumeProgram(actor))
            assert(actor.md.brain.program.name=='HumanNPC')
        ''')

    def test_unalerted_zombie_allows_sneaking_order(self):
        self.lua.execute('''
            ctx.targets.p1={kind='player',label='player',player_id='p1'}
            r.emotions={}; r.relationship={delta=0,evidence=''}
            r.tasks={task('follow','p1')}
            Core.apply(n,assert(Core.validate(n,r,ctx)),ctx,1)
            actor.x=8; n.danger=true; n.nearbyState='Observe'; n.sneak=true
            BanditUtils.GetMoveTask=function(_,x,y,z,walkType)
                return {action='Move',walkType=walkType,x=x,y=y,z=z}
            end
            local steps=HN.step(actor)
            assert(#steps==1 and steps[1].walkType=='SneakWalk')
            assert(#n.queue==1 and n.queue[1].status=='running')
        ''')

    def test_nearby_looting_moves_real_item_without_creating_a_copy(self):
        self.lua.execute('''
            local food={food=true,getID=function() return 900 end,
                getFullType=function() return 'Base.Crisps' end,
                getDisplayName=function() return 'Chips' end,
                getHungerChange=function() return -0.3 end,
                isRotten=function() return false end,isFresh=function() return true end,
                isbDangerousUncooked=function() return false end,isCooked=function() return true end,
                getPoisonPower=function() return 0 end}
            source=inventory(); source:AddItem(food)
            targetSquare=square(5,0)
            targetSquare.getWorldObjects=function() return list({}) end
            AdjacentFreeTileFinder.Find=function() return square(4,0) end
            targetSquare.getObjects=function() return list({{
                getContainerCount=function() return 1 end,
                getContainerByIndex=function() return source end
            }}) end
            function getCell() return {getGridSquare=function(_,x,y,z)
                if x==5 and y==0 then return targetSquare end
                local sq=square(x,y); sq.getObjects=function() return list({}) end
                return sq
            end} end
            n.nearbyState='Looting'; n.needs.food=60
            HN.nearbyStep(actor,n)
            assert(n.nearbyTarget,'No loot target selected')
            assert(select(2,HN.resolve(n.nearbyTarget))==food,'Target did not resolve')
            actor.x=4.5; actor.y=0.5
            HN.nearbyStep(actor,n)
            assert(n.lootSession,'Loot search should take time')
            n.lootSession.started=getTimestampMs()/1000-100
            HN.nearbyStep(actor,n)
            assert(actor.inv:contains(food) and not source:contains(food))
        ''')

    def test_follow_and_loot_keeps_follow_order_and_breaks_off_at_leash(self):
        self.lua.execute('''
            local food={food=true,getID=function() return 901 end,
                getFullType=function() return 'Base.Crisps' end,
                getDisplayName=function() return 'Chips' end,
                getHungerChange=function() return -0.3 end,
                getActualWeight=function() return 0.2 end,
                isRotten=function() return false end,isFresh=function() return true end,
                isbDangerousUncooked=function() return false end,isCooked=function() return true end,
                getPoisonPower=function() return 0 end}
            source=inventory(); source:AddItem(food)
            targetSquare=square(5,0)
            targetSquare.getWorldObjects=function() return list({}) end
            AdjacentFreeTileFinder.Find=function() return square(4,0) end
            targetSquare.getObjects=function() return list({{
                getContainerCount=function() return 1 end,
                getContainerByIndex=function() return source end
            }}) end
            assert(HN.isFollowLootRequest('Follow me, we are going to loot.'),'English parser')
            assert(HN.isFollowLootRequest('Folge mir, wir plündern.'),'German parser')
            assert(not HN.isFollowLootRequest('Follow me.'),'Follow only')
            HN.converse(n,'Follow me, we are going to loot.')
            local order=Core.next(n)
            assert(order and order.type=='follow' and order.sideActivity=='loot','Order created')
            actor.inv.full=true
            HN.step(actor)
            assert(not n.followLootTarget and Core.next(n)==order,'Full inventory must not trap follow')
            actor.inv.full=false; n.lastFollowLootScan=nil
            local steps=HN.step(actor)
            assert(#steps==1 and steps[1].action=='Move' and n.followLootTarget)
            p.x=8
            steps=HN.step(actor)
            assert(n.followLootTarget==nil and #steps==1 and steps[1].action=='Move')
            assert(Core.next(n)==order and not actor.inv:contains(food))
            p.x=2; actor.x=4
            HN.step(actor)
            assert(n.lootSession,'Follow-loot should search the container first')
            n.lootSession.started=getTimestampMs()/1000-100
            HN.step(actor)
            assert(actor.inv:contains(food) and not source:contains(food))
            assert(Core.next(n)==order)
        ''')

    def test_nearby_combat_moves_toward_zombie_and_kites(self):
        self.lua.execute('''
            local zombie=character(6,0)
            HN.nearbyThreat={[n.id]={target=zombie,count=1,triggered=true}}
            BanditUtils.GetMoveTask=function(_,x,y,z,walkType)
                return {action='Move',walkType=walkType,x=x,y=y,z=z}
            end
            n.nearbyState='Neutralize'; n.nearbyReason='immediate threat'
            local handled,steps=HN.nearbyStep(actor,n)
            assert(handled and #steps==1 and steps[1].action=='Move' and steps[1].walkType=='Run')
            n.nearbyState='Kite'; n.escapeTo={x=-5,y=0,z=0}; zombie.x=0.5
            handled,steps=HN.nearbyStep(actor,n)
            assert(handled and #steps==1 and steps[1].x==-4.5 and steps[1].walkType=='Run')
            zombie.x=7
            handled,steps=HN.nearbyStep(actor,n)
            assert(handled and #steps==1 and steps[1].walkType=='Run')
        ''')

    def test_close_player_prompts_approach_and_greeting(self):
        self.lua.execute('''
            function p:getPrimaryHandItem() return nil end
            n.trust.p1=-5; actor.x=3
            HN.updateNearbyState(n,actor)
            assert(n.nearbyState=='Conversation' and n.interaction and n.interaction.kind=='greeting')
            local steps=HN.step(actor)
            assert(#steps==1 and steps[1].action=='Move')
            actor.x=1
            n.interaction.generated='Can I trust you to watch my back?'
            HN.step(actor)
            assert(not n.interaction and n.lastDialogue:find('trust',1,true))
        ''')

    def test_guard_challenges_low_trust_player_without_abandoning_post(self):
        self.lua.execute('''
            ctx.targets.here={kind='location',x=0,y=0,z=0,label='post'}
            r.emotions={}; r.relationship={delta=0,evidence=''}
            r.tasks={task('guard','here')}
            n.trust.p1=-10
            Core.apply(n,assert(Core.validate(n,r,ctx)),ctx,1)
            HN.step(actor)
            assert(n.interaction and n.interaction.kind=='guard' and #n.queue==1)
            n.interaction.generated='Why are you here at this post?'
            HN.step(actor)
            assert(not n.interaction and n.lastDialogue:find('Why are you here',1,true))
            assert(#n.queue==1 and Core.next(n).type=='guard')
        ''')

    def test_requested_bandage_is_collected_and_used_once(self):
        self.lua.execute('''
            n.needs.bandage=1; actor.health=0.3; n.physicalProfileApplied=true
            worlds={}; p.inv:AddItem(item); HN.updateLife(n,actor)
            assert(n.interaction and n.interaction.kind=='supply')
            n.interaction.generated='Could you spare a clean bandage?'
            HN.autonomyStep(actor,n); assert(n.supplyRequest and n.supplyRequest.ownedIDs['123'])
            p.inv:Remove(item); worlds[1]=world
            local trust=Core.getTrust(n,'p1')
            HN.autonomyStep(actor,n)
            assert(not n.supplyRequest and n.needs.bandage==0 and actor.health>0.3)
            assert(#worlds==0 and #actor.inv.items==0 and #p.inv.items==0 and Core.getTrust(n,'p1')==trust+3)
            HN.autonomyStep(actor,n); assert(Core.getTrust(n,'p1')==trust+3)
        ''')

    def test_materialization_preserves_abstract_injury(self):
        self.lua.execute('''
            n.abstractHealthPending=0.5; n.health=0.5; n.physicalProfileApplied=nil
            HN.updateLife(n,actor)
            assert(actor.health<n.maxHealth and actor.health>0)
            assert(math.abs(actor.health-n.maxHealth*0.5)<0.001)
            assert(n.abstractHealthPending==nil and n.physicalProfileApplied)
            actor.health=actor.health-0.1
            HN.updateLife(n,actor)
            assert(actor.health<n.maxHealth*0.5)
        ''')

    def test_dropped_chips_chat_pickup_uses_character_capacity_signature(self):
        self.lua.execute('''
            item.getFullType=function() return 'Base.Crisps' end
            item.getDisplayName=function() return 'Chips' end
            spec.itemType='Base.Crisps'; ctx.targets.chips=spec
            ctx.text='You can take these chips'
            r.emotions={}; r.relationship={delta=0,evidence=''}
            r.tasks={task('pickup','chips')}
            Core.apply(n,assert(Core.validate(n,r,ctx)),ctx,1)
            HN.step(actor)
            assert(#n.queue==0 and n.status=='Picked up the item.')
            assert(#worlds==0 and actor.inv:contains(item) and #actor.inv.items==1)
            HN.step(actor); assert(#actor.inv.items==1)
        ''')

    def test_food_eligibility_and_consumption(self):
        self.lua.execute('''
            local food={food=true,getFullType=function() return 'Base.Apple' end,getHungerChange=function() return -0.2 end,
             isRotten=function(self) return self.rotten end,isBurnt=function() return false end,
             getScriptItem=function() return {isCantEat=function() return false end} end,
             getPoisonPower=function() return 0 end,isbDangerousUncooked=function() return false end}
            assert(HN.food(food)); food.rotten=true; assert(not HN.food(food)); food.rotten=false
            actor.inv:AddItem(food); n.needs.food=60
            assert(HN.receiveSupply(n,actor,food,'p1') and n.needs.food==40 and not actor.inv:contains(food))
            assert(not HN.receiveSupply(n,actor,food,'p1'))
        ''')

    def test_self_care_consumes_real_food_and_pauses_for_danger(self):
        self.lua.execute('''
            local food={food=true,getFullType=function() return 'Base.Crisps' end,
                getHungerChange=function() return -0.3 end,isRotten=function() return false end,
                isBurnt=function() return false end,getPoisonPower=function() return 0 end,
                isbDangerousUncooked=function() return false end,
                getScriptItem=function() return {isCantEat=function() return false end} end}
            actor.inv:AddItem(food); n.needs.food=90; n.danger=true
            assert(not HN.selfCare(actor,n) and actor.inv:contains(food))
            n.danger=false; assert(HN.selfCare(actor,n))
            assert(not actor.inv:contains(food) and n.needs.food==60)
            n.needs.energy=10; assert(not HN.selfCare(actor,n))
            assert(n.needs.energy==10) -- sleep now requires a safe room with a bed
        ''')

    def test_self_care_uses_owned_clean_bandage_only_when_safe(self):
        self.lua.execute('''
            actor.health=0.4; n.maxHealth=1; n.needs.bandage=1
            actor.inv:AddItem(item); n.danger=true
            assert(not HN.selfCare(actor,n) and actor.inv:contains(item))
            n.danger=false
            assert(HN.selfCare(actor,n))
            assert(not actor.inv:contains(item) and actor.health>0.4 and n.needs.bandage==0)
        ''')

    def test_starting_gear_obeys_role_guarantees_and_is_idempotent(self):
        self.lua.execute('''
            local Gear=require 'HN/Gear'
            function getScriptManager() return {FindItem=function(_,name) return {name=name} end} end
            BanditBrain.Update=function(_,brain) actor.md.brain=brain end
            Bandit.UpdateItemsToSpawnAtDeath=function(_,brain) actor.deathWeapon=brain.weapons.primary.name end
            n.profile.job='police'
            n.appearance.outfit=require('HN/Profile').outfit('police','female',function() return 1 end)
            local oldAdd=actor.inv.AddItem
            function actor.inv:AddItem(fullType)
                local value=type(fullType)=='string' and {fullType=fullType,
                    getFullType=function(self) return self.fullType end,
                    getBodyLocation=function(self)
                        if self.fullType=='Base.Vest_BulletPolice' then return 'TorsoExtraVestBullet' end
                        if self.fullType=='Base.Bag_Schoolbag' then return 'Back' end
                        return 'Clothing'
                    end} or fullType
                return oldAdd(self,value)
            end
            function actor:setWornItem(location,item) self.worn=self.worn or {}; self.worn[location]=item end
            function actor:getWornItems() return {getBodyLocationGroup=function()
                return {getLocation=function(_,slot) return slot and slot~='' and slot~='Unknown' and slot end}
            end} end
            local entries=Gear.plan(n); local categories={}
            for _,entry in ipairs(entries) do categories[entry.category]=entry end
            assert(categories.firearm.item=='Base.Pistol')
            assert(categories.magazines.count>=1 and categories.magazines.count<=2)
            assert(categories.vest.item=='Base.Vest_BulletPolice')
            assert(Gear.apply(n,actor)); local count=#actor.inv.items
            assert(count>=3 and n.startGearApplied and actor.deathWeapon=='Base.Pistol')
            assert(actor.md.brain.weapons.primary.magCount==categories.magazines.count-1)
            assert(actor.worn.TorsoExtraVestBullet:getFullType()=='Base.Vest_BulletPolice')
            assert(Gear.apply(n,actor) and #actor.inv.items==count)
        ''')

    def test_invalid_start_gear_body_location_does_not_break_spawn(self):
        self.lua.execute('''
            local Gear=require 'HN/Gear'
            n.startGearPlan={{category='vest',item='Base.Vest_BulletPolice'}}
            local vest={getFullType=function() return 'Base.Vest_BulletPolice' end,
                getBodyLocation=function() return 'Unknown' end}
            actor.inv:AddItem(vest)
            function actor:getWornItems() return {getBodyLocationGroup=function()
                return {getLocation=function(_,slot) return nil end}
            end} end
            function actor:setWornItem() error('invalid body location reached Java') end
            Gear.wearExisting(n,actor)
            assert(actor.inv:contains(vest))
        ''')

    def test_low_trust_approaches_then_asks_and_rest_pauses_for_danger(self):
        self.lua.execute('''
            local bedSquare=square(0,0)
            function bedSquare:getRoom() return {} end
            function bedSquare:getObjects() return list({{getProperties=function()
                return {has=function(_,name) return name=='BedType' end}
            end}}) end
            function bedSquare:getIsoDoor() return {IsOpen=function() return false end} end
            function getCell() return {getGridSquare=function() return bedSquare end} end
            actor.x=8; n.trust.p1=-20; n.dialogueTurns=2; HN.updateLife(n,actor)
            assert(n.interaction and HN.step(actor)[1].action=='Move')
            n.interaction.generated='What can you tell me so I can trust you?'
            actor.x=0; HN.step(actor); assert(not n.interaction and n.lastDialogue:find('trust'))
            ctx.targets.self={kind='self'}; r.tasks={task('rest','self')}
            Core.apply(n,assert(Core.validate(n,r,ctx)),ctx,gameHour); HN.step(actor)
            gameHour=1.5; HN.step(actor); assert(#n.queue==1)
            n.danger=true; gameHour=2; HN.step(actor)
            n.danger=false; gameHour=3; HN.step(actor); assert(#n.queue==1)
            gameHour=3.5; HN.step(actor); assert(#n.queue==1)
            gameHour=4; HN.step(actor); assert(#n.queue==0)
        ''')

    def test_patrol_dependency_and_exact_cargo_delivery(self):
        self.lua.execute('''
            ctx.targets.route={kind='route',points={{x=0,y=0,z=0},{x=4,y=0,z=0}}}
            ctx.targets.cargo={kind='cargo',itemID='123',itemType='Base.Bandage'}
            actor.inv:AddItem(item); r.tasks={task('patrol','route'),task('deliver','cargo',1)}
            Core.apply(n,assert(Core.validate(n,r,ctx)),ctx,1)
            HN.step(actor); assert(Core.next(n).routeIndex==2)
            assert(HN.step(actor)[1].action=='Move'); actor.x=4.5; actor.y=0.5; HN.step(actor)
            assert(Core.next(n).type=='deliver'); assert(HN.step(actor)[1].action=='Move')
            actor.x=0; actor.y=0; HN.step(actor)
            assert(#n.queue==0 and p.inv:contains(item) and not actor.inv:contains(item))
        ''')

    def test_death_remembers_pre_attack_disposition_only_for_witnesses(self):
        self.lua.execute('''
            local victim=character(1,0); victim.md.brain={key='v',fullname='Other survivor'}
            victim.getAttackedBy=function() return p end
            HN.dispositions[victim]=HN.observeDisposition(victim)
            victim.md.brain.hostile=true; HN.recordHit(victim,p)
            local distant=character(50,0); local other=Core.new('other','Distant',0)
            HN.actors.other=distant; HN.data.npcs.other=other
            HN.onDeath(victim)
            assert(n.relationships.p1<0 and not other.relationships.p1)
            local rel=n.relationships.p1; HN.onDeath(victim); assert(n.relationships.p1==rel)
            assert(n.memories[1].text:find('neutral'))
        ''')

    def test_all_lua_sources_parse_including_ui(self):
        root = Path(__file__).resolve().parents[1] / 'mods/HumanNPC'
        for path in root.rglob('*.lua'):
            with self.subTest(path=path.name):
                self.lua.execute('assert(loadstring(...))', path.read_text(encoding='utf-8'))


if __name__ == '__main__':
    unittest.main()
