"""Regression coverage for attack execution, task isolation and generated openings."""
import unittest
import test_life
from bridge.service import validate_response
from test_bridge import request, response


class StateReworkTests(unittest.TestCase):
    setUp = test_life.LifeAdapterTests.setUp

    def test_llm_follow_loot_contract_and_save_roundtrip(self):
        req=request(); res=response()
        res['tasks']=[dict(type='follow',target_id='p1',player_id='p1',npc_id='npc-1',
                           priority=1,depends_on=0,side_activity='loot')]
        validate_response(res,req)
        res['tasks'][0]['side_activity']='build'
        with self.assertRaises(ValueError):
            validate_response(res,req)
        self.lua.execute('''
            r.emotions={}; r.relationship={delta=0,evidence=''}
            r.tasks={task('follow','p1')}; r.tasks[1].side_activity='loot'
            Core.apply(n,assert(Core.validate(n,r,ctx)),ctx,1)
            assert(Core.next(n).sideActivity=='loot')
            assert(Core.next(Core.restore(Core.serialize(n))).sideActivity=='loot')
            r.tasks={task('wait','here')}; r.tasks[1].side_activity='loot'
            assert(not Core.validate(n,r,ctx))
        ''')

    def test_melee_closes_short_weapon_gap_then_attacks_player(self):
        self.lua.execute('''
            local A=require 'HN/Adapter'
            BanditBrain.Update=function(c,b) c.md.brain=b end
            BanditUtils.GetCharacterID=function(c) return c==p and 77 or 88 end
            BanditCompatibility={InstanceItem=function() return {getMaxRange=function() return 0.8 end} end}
            actor.md.brain.weapons={melee='Base.KitchenKnife'}
            n.playerAggressor=true; n.nearbyState='Neutralize'; p.x=1.3
            A.defendAgainstPlayer(actor)
            assert(actor.md.brain.hostileP and actor.md.brain.program.name=='HumanNPC')
            assert(actor.md.brain.loyal==false)
            local steps=HN.step(actor)
            assert(steps[1].action=='Move' and steps[1].x==p.x)
            p.x=0.6
            steps=HN.step(actor)
            assert(steps[1].action=='Smack' and steps[1].eid==77)
            function p:isGhostMode() return true end
            assert(#HN.step(actor)==0)
        ''')

    def test_kiting_alternates_strike_retreat_and_reapproach(self):
        self.lua.execute('''
            local A=require 'HN/Adapter'
            local enemy=character(0.9,0)
            BanditUtils.GetCharacterID=function() return 89 end
            BanditCompatibility={InstanceItem=function() return {getMaxRange=function() return 1.3 end} end}
            local escape={x=-5,y=0,z=0}
            local tasks,retreat=A.combat(actor,enemy,true,escape,false)
            assert(tasks[1].action=='Smack' and retreat)
            tasks,retreat=A.combat(actor,enemy,true,escape,retreat)
            assert(tasks[1].action=='Move' and tasks[1].x<0 and retreat)
            enemy.x=4
            tasks,retreat=A.combat(actor,enemy,true,escape,retreat)
            assert(tasks[1].action=='Move' and tasks[1].x==4 and not retreat)
        ''')

    def test_movement_interrupt_preserves_attack_and_reload(self):
        self.lua.execute('''
            local A=require 'HN/Adapter'; local clears=0
            Bandit.ClearTasks=function() clears=clears+1 end
            for _,kind in ipairs({'Smack','Shoot','Load','Equip'}) do
                actor.md.brain.tasks={{action=kind}}
                assert(not A.clearMovement(actor))
            end
            assert(clears==0)
            actor.md.brain.tasks={{action='Move'}}
            assert(A.clearMovement(actor) and clears==1)
        ''')

    def test_ranged_attack_uses_native_aim_and_shoot(self):
        self.lua.execute('''
            local A=require 'HN/Adapter'
            local enemy=character(7,0)
            BanditBrain.Update=function(c,b) c.md.brain=b end
            actor.md.brain.weapons={melee='Base.BareHands',primary={name='Base.Pistol',bulletsLeft=3,racked=true}}
            BanditCompatibility={InstanceItem=function() return {getMaxRange=function() return 12 end} end}
            function actor:isPrimaryEquipped() return true end
            Bandit.IsAim=function() return aimed==true end
            BanditPrograms={Weapon={
                Aim=function(who,target,slot) assert(who==actor and target==enemy and slot=='primary'); return {{action='Aim'}} end,
                Shoot=function(who,target,slot) assert(target==enemy and slot=='primary'); return {{action='Shoot'}} end}}
            local worst={count=5,groupTier='large',maxHealth=4}
            local actions=A.combat(actor,enemy,false,nil,false,worst)
            assert(actions[1].action=='Aim')
            aimed=true; actions=A.combat(actor,enemy,false,nil,false,worst)
            assert(actions[1].action=='Shoot')
            assert(actor.md.brain.weapons.primary.bulletsLeft==3,'Only native shooting may spend ammunition')
            enemy=p; p.x=7; aimed=false
            local vsPlayer={playerHostile=true,enemyFirearm=true,count=1}
            actions=A.combat(actor,p,false,nil,false,vsPlayer)
            assert(actions[1].action=='Aim' and actor.md.brain.hostileP)
            aimed=true; actions=A.combat(actor,p,false,nil,false,vsPlayer)
            assert(actions[1].action=='Shoot' and actor.md.brain.program.name=='HumanNPC')
            -- Without worst-case pressure, keep the gun holstered (close distance instead).
            aimed=false; enemy=character(7,0)
            BanditUtils.GetCharacterID=function() return 99 end
            actions=A.combat(actor,enemy,false,nil,false,{count=1,groupTier='single'})
            assert(actions[1].action=='Move' or actions[1].action=='Smack')
            assert(actions[1].action~='Aim' and actions[1].action~='Shoot')
        ''')

    def test_player_combat_recovers_program_without_restarting_attacks(self):
        self.lua.execute('''
            local A=require 'HN/Adapter'; local clears=0
            BanditBrain.Update=function(c,b) c.md.brain=b end
            Bandit.ClearTasks=function(c) clears=clears+1; c.md.brain.tasks={} end
            actor.md.brain.hostileP=true
            actor.md.brain.program={name='Bandit',stage='Prepare'}
            actor.md.brain.tasks={{action='Time'}}
            A.defendAgainstPlayer(actor)
            assert(clears==1 and actor.md.brain.program.name=='HumanNPC')
            actor.md.brain.tasks={{action='Smack',eid=77}}
            A.defendAgainstPlayer(actor); A.defendAgainstPlayer(actor)
            assert(clears==1 and actor.md.brain.tasks[1].eid==77)
            actor.md.brain.program={name='Bandit',stage='Prepare'}
            A.defendAgainstPlayer(actor)
            assert(clears==1 and actor.md.brain.program.name=='HumanNPC')
        ''')

    def test_combat_paths_around_obstacles_and_rejects_dead_targets(self):
        self.lua.execute('''
            local A=require 'HN/Adapter'
            BanditBrain.Update=function(c,b) c.md.brain=b end
            function actor:CanSee() return false end
            p.x=0.5
            local tasks=A.combat(actor,p,false,nil,false)
            assert(tasks[1].action=='Move','No strike through an unseen obstacle')
            function p:isDead() return true end
            assert(#A.combat(actor,p,false,nil,false)==0)
        ''')

    def test_pursuit_retargets_without_cancelling_path_or_turning_every_tick(self):
        self.lua.execute('''
            local A=require 'HN/Adapter'; local cancels,repaths,faces=0,0,0
            BanditBrain.Update=function(c,b) c.md.brain=b end
            function actor:faceThisObject() faces=faces+1 end
            function actor:getPathFindBehavior2() return {
                cancel=function() cancels=cancels+1 end, reset=function() end,
                pathToLocation=function(_,x,y,z) repaths=repaths+1; assert(x==p.x) end} end
            p.x=8
            local tasks=A.combat(actor,p,false,nil,false)
            assert(tasks[1].hnPursuit and tasks[1].time>=115)
            actor.md.brain.tasks=tasks
            local before=cancels; local beforeFaces=faces
            p.x=11; actor.x=1; A.defendAgainstPlayer(actor); A.trackCombat(actor,p)
            assert(repaths==1 and cancels==before and faces==beforeFaces)
            tasks[1].time=10; actor.x=2; A.trackCombat(actor,p)
            assert(tasks[1].time==120 and repaths==1 and cancels==before)
            tasks[1].time=10; A.trackCombat(actor,p)
            assert(tasks[1].time==10,'A stuck path must still expire')
            actor.md.brain.tasks={{action='Smack'}}; p.x=15; A.trackCombat(actor,p)
            assert(repaths==1 and cancels==before)
        ''')

    def test_ignore_releases_interaction_and_follow_into_autonomous_movement(self):
        self.lua.execute('''
            function p:getPrimaryHandItem() return nil end
            local C=require 'HN/Config'
            BanditBrain.Update=function(c,b) c.md.brain=b end
            n.interaction={kind='greeting',started=0}; HN.pending={npc=n.id}
            n.playerAggressor=true; actor.md.brain.hostileP=true
            actor.md.brain.program={name='Bandit',stage='Prepare'}
            n.queue={{id=1,type='follow',status='running',player_id='p1'}}
            n.lastScavengeHour=gameHour; n.lastWander=gameHour-1; n.searchAgainHour=gameHour+1
            function getCell() return {getGridSquare=function(_,x,y,z)
                local sq=square(x,y); sq.getObjects=function() return list({}) end; return sq
            end} end
            n.needs.food=0; n.needs.hydration=100; n.needs.energy=100
            -- Inventory counts would otherwise select supply gathering, also valid autonomy.
            n.queue[1].testMarker=true
            HN.settings.set('ignoreMode',true)
            assert(not n.interaction and not HN.pending and not actor.md.brain.hostileP)
            assert(n.nearbyState~='Neutralize' and n.nearbyState~='Conversation' and n.nearbyState~='Task')
            local actions=HN.step(actor)
            assert(#actions>0 and actions[1].action=='Move')
            assert(n.queue[1].testMarker and n.playerAggressor)
            actor.md.brain.hostileP=true; actor.md.brain.program={name='Bandit',stage='Prepare'}
            HN.syncIgnore(n,actor)
            assert(not actor.md.brain.hostileP and actor.md.brain.program.name=='HumanNPC')
            HN.settings.set('ignoreMode',false)
            assert(actor.md.brain.hostileP and n.nearbyState=='Neutralize')
        ''')

    def test_first_meeting_does_not_start_trust_interview(self):
        self.lua.execute('''
            function p:getPrimaryHandItem() return nil end
            n.trust.p1=-20; n.needs.bandage=0; n.needs.food=15
            HN.updateLife(n,actor)
            assert(not n.interaction)
            HN.updateNearbyState(n,actor)
            assert(n.interaction and n.interaction.kind=='greeting')
            HN.data.permissions={}; HN.extendedTargets=function() end
            local context=HN.context(n,actor,'Hallo').context
            assert(context.conversationStage=='first_meeting' and context.traits.sociability~=nil)
            n.dialogueTurns=2
            assert(HN.context(n,actor,'Wie heißt du?').context.conversationStage=='getting_acquainted')
            n.dialogueTurns=5
            assert(HN.context(n,actor,'Hey').context.conversationStage=='familiar')
        ''')

    def prepare_dialogue(self):
        self.lua.execute('''
            function getTimestamp() return getTimestampMs()/1000 end
            HN.context=function(_,_,text)
                return {player_id='p1',npc_id=n.id,text=text,targets={p1={kind='player'}},context={}}
            end
            function getFileWriter() return {write=function(_,text) outgoing=Json.decode(text) end,close=function() end} end
            function getFileReader() return {readLine=function() return Json.encode(incoming) end,close=function() end} end
            n.interaction={kind='greeting',text='A private intent, never spoken.',started=getTimestampMs()/1000}
        ''')

    def test_llm_opening_is_delivered_without_applying_generated_orders(self):
        self.prepare_dialogue()
        self.lua.execute('''
            local interaction=n.interaction; local before=n.lastDialogue
            HN.autonomyStep(actor,n)
            assert(HN.pending and outgoing.context.conversationMode=='npc_initiated')
            assert(n.lastDialogue==before and not n.supplyRequest)
            incoming={version=1,request_id=HN.pending.id,npc_id=n.id,status='ok',result={
                dialogue='Have you found a safe place to sleep around here?',replace=true,
                emotions={},relationship={delta=0,evidence=''},tasks={task('follow','p1')}}}
            HN.pollDialogue()
            assert(n.interaction==interaction and #n.queue==0)
            HN.autonomyStep(actor,n)
            assert(n.lastDialogue==incoming.result.dialogue and not n.interaction)
        ''')

    def test_failed_or_interrupted_opening_never_speaks_template(self):
        self.prepare_dialogue()
        self.lua.execute('''
            local before=n.lastDialogue
            HN.autonomyStep(actor,n)
            incoming={version=1,request_id=HN.pending.id,npc_id=n.id,status='error',error_code='offline'}
            HN.pollDialogue()
            assert(not n.interaction and n.lastDialogue==before)
            HN.nextInitiation=0
            n.interaction={kind='greeting',text='Do not say me',started=getTimestampMs()/1000}
            HN.autonomyStep(actor,n); n.danger=true
            HN.pollDialogue()
            assert(not HN.pending and not n.interaction and n.lastDialogue==before)
        ''')


if __name__ == '__main__':
    unittest.main()
