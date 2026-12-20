import unittest
import test_singleplayer as fixtures


class WorldTests(unittest.TestCase):
    setUp = fixtures.CoreTests.setUp

    def test_encounter_relationship_and_player_group_survive_save(self):
        self.lua.execute('''
            local W=require 'HN/World'; local world=W.new('group-seed',0)
            local other=Core.new('other','Robin',0)
            local relation=Core.meet(n,other,1,3)
            assert(relation.affinity==3 and relation.familiarity==1)
            Core.meet(n,other,1.1,0); assert(relation.familiarity==1)
            Core.meet(n,other,2.1,0); assert(relation.familiarity==2)
            assert(n.knownFacts.other.name=='Robin')
            local ok,group=W.joinPlayerGroup(world,n,'p1',3)
            assert(ok and n.groupID==group.id and group.members[n.uuid])
            local saved=Json.decode(Json.encode(world)); W.verify(saved)
            local restored=Core.restore(Core.serialize(n))
            assert(saved.groups[restored.groupID].members[restored.uuid])
            assert(restored.relationProfiles.other.affinity==3)
            assert(not W.joinPlayerGroup(world,n,'p2',4))
            assert(W.leaveGroup(world,n) and not group.members[n.uuid])
            assert(not n.groupID)
        ''')

    def test_uuid_profiles_and_world_seed_persist(self):
        self.lua.execute('''
            local P=require 'HN/Profile'; local W=require 'HN/World'; local I=require 'HN/Identity'
            local unique={}
            for i=1,250 do
                local id=I.uuid('world-27:'..i)
                assert(#id==36 and id:sub(15,15)=='4' and not unique[id]); unique[id]=true
                assert(I.uuid('world-27:'..i)==id)
            end
            local a=Core.new('world-27:1',nil,12); local b=Core.restore(Core.serialize(a))
            assert(a.uuid==b.uuid and a.profile.age==b.profile.age and a.profile.job==b.profile.job)
            assert(a.name==a.profile.firstName..' '..a.profile.lastName)
            assert(a.version==3 and a.needs.hydration==85 and a.traits.courage>=-50)
            local world=W.new('seed',12)
            assert(W.id(W.coordinates(-1,-1))=='-1:-1')
            local tile=W.ensure(world,-1,0,nil,12)
            local restored=Json.decode(Json.encode(world))
            assert(restored.seed=='seed' and restored.tiles[tile.id].kind==tile.kind)
        ''')

    def test_initial_population_rolls_each_tile_once_even_after_reload(self):
        self.lua.execute('''
            local W=require 'HN/World'
            local world=W.new('population-seed',0); local npcs={}; local counter=0
            local function allocate() counter=counter+1; return 'npc-'..counter end
            local first=W.populate(world,npcs,0,0,3,0,allocate)
            assert(first>0 and first<=64 and counter==first)
            assert(W.populate(world,npcs,0,0,3,0,allocate)==0 and counter==first)
            local savedWorld=Json.decode(Json.encode(world))
            local savedNPCs={}
            for id,npc in pairs(npcs) do savedNPCs[id]=Core.restore(Core.serialize(npc)) end
            assert(W.populate(savedWorld,savedNPCs,0,0,3,0,allocate)==0 and counter==first)
            for _,npc in pairs(savedNPCs) do
                assert(npc.mode=='abstract' and savedWorld.tiles[npc.tileID].npcs[npc.uuid])
            end
        ''')

    def test_tile_loot_consumes_resources_and_abstract_clock_is_monotonic(self):
        self.lua.execute('''
            local W=require 'HN/World'
            local world=W.new('resources',0); local tile=W.ensure(world,0,0,'residential',0)
            n.mode='abstract'; n.abstract={food=0,water=0,travelProgress=0}; W.place(world,n,tile)
            local start=tile.resources.food
            assert(W.loot(world,n,tile,'food',2)==2 and tile.resources.food==start-2)
            n.needs.food=80
            local changed=W.step(world,{[n.id]=n},1)
            assert(changed==1 and n.lastSimHour==1 and n.needs.food<80)
            local count=tile.resources.food
            assert(W.step(world,{[n.id]=n},1)==0 and tile.resources.food==count)
            assert(W.step(world,{[n.id]=n},0)==0 and n.lastSimHour==1)
            assert(tile.resources.food>=0)
        ''')

    def test_one_corrupt_abstract_npc_does_not_stop_others(self):
        self.lua.execute('''
            local W=require 'HN/World'; local world=W.new('isolated',0)
            local tile=W.ensure(world,0,0,'farm',0)
            local bad=Core.new('bad','Bad',0); bad.mode='abstract'; bad.abstract={food=0,water=0}
            bad.needs=nil; W.place(world,bad,tile)
            local good=Core.new('good','Good',0); good.mode='abstract'; good.abstract={food=0,water=0}
            W.place(world,good,tile)
            assert(W.step(world,{bad=bad,good=good},1)==1)
            assert(bad.mode=='suspended' and bad.abstractError and good.lastSimHour==1)
        ''')

    def test_no_materialization_without_offscreen_clear_square(self):
        fixtures.AdapterTests.setUp(self)
        self.lua.execute('''
            local W=require 'HN/World'
            HN.data.world=W.new('spawn',1); HN.data.nextID=1
            p.getPlayerNum=function() return 0 end
            targetSquare.isCanSee=function() return true end
            HN.data.npcs={}; HN.actors={}
            local n=Core.new('-9000001',nil,1); n.mode='abstract'; n.abstract={food=1,water=1}
            HN.data.npcs[n.id]=n
            local tile=W.ensure(HN.data.world,0,0,'residential',1); W.place(HN.data.world,n,tile)
            BanditCustom={ClanGetAll=function() return {clan={}} end,GetFromClan=function() return {one={}} end}
            local calls=0
            BanditServer={Spawner={Clan=function() calls=calls+1; return 1 end}}
            HN.simulateWorld()
            assert(calls==0 and n.mode=='abstract')
        ''')

    def test_materialization_is_requested_once_for_one_abstract_npc(self):
        fixtures.AdapterTests.setUp(self)
        self.lua.execute('''
            local W=require 'HN/World'; local C=require 'HN/Config'
            C.populationRadiusTiles=0
            p.x=64; p.y=64; p.getPlayerNum=function() return 0 end
            HN.data.world=W.new('arrival',1); HN.data.nextID=1; HN.data.npcs={}; HN.actors={}
            local survivor=Core.new('-9000001',nil,1); survivor.mode='abstract'
            survivor.abstract={food=1,water=1,travelProgress=0}
            HN.data.npcs[survivor.id]=survivor
            local tile=W.ensure(HN.data.world,0,0,'residential',1); tile.populationRolled=true
            W.place(HN.data.world,survivor,tile)
            local clear=square(82,64)
            clear.isCanSee=function() return false end
            clear.isCouldSee=function() return false end
            clear.getRoom=function() return nil end
            function getCell() return {getGridSquare=function() return clear end} end
            BanditCustom={ClanGetAll=function() return {clan={}} end,GetFromClan=function() return {one={}} end}
            local calls=0
            BanditServer={Spawner={Clan=function(_,args)
                calls=calls+1; assert(args.key==-9000001 and args.fullname==survivor.name)
                return 1
            end}}
            HN.simulateWorld(); assert(calls==1 and survivor.mode=='materializing')
            HN.nextMaterialize=0; HN.simulateWorld()
            assert(calls==1 and survivor.mode=='materializing')
        ''')

    def test_semantic_events_are_validated_and_scaled_by_personality(self):
        self.lua.execute('''
            local proposal={dialogue='I understand.',emotion_events={{type='felt_threatened',evidence='Thank you'}},
                relationship={delta=0,evidence=''},tasks={},replace=false}
            n.traits.courage=50
            local accepted=assert(Core.validate(n,proposal,ctx))
            local old=n.emotions.fear; Core.apply(n,accepted,ctx,1)
            assert(n.emotions.fear==old+2)
            proposal.emotion_events[1].type='teleport'
            assert(Core.validate(n,proposal,ctx)==nil)
            proposal.emotion_events[1].type='felt_supported'; proposal.emotion_events[1].evidence='fabricated'
            assert(Core.validate(n,proposal,ctx)==nil)
            local related=Core.relation(n,'p1')
            assert(related.familiarity==1 and related.affinity==0 and related.trust==Core.getTrust(n,'p1'))
        ''')

    def test_threat_response_uses_fear_courage_and_escape(self):
        self.lua.execute('''
            local T=require 'HN/Threat'
            n.traits.courage=50; n.emotions.fear=0
            local strong=T.assess(n,{count=2,nearest=2,health=0.5,endurance=30,escape=true})
            assert(strong.action=='flee')
            n.traits.courage=-50; n.emotions.fear=30
            local scared=T.assess(n,{count=1,nearest=5,health=1,endurance=85,escape=true})
            assert(scared.score>T.assess({traits={courage=50},emotions={fear=0}},
                {count=1,nearest=5,health=1,endurance=85,escape=true}).score)
            assert(T.assess(n,{count=0}).action=='ignore')
            n.emotions.safety=-30
            local unsafe=T.assess(n,{count=1,nearest=5,health=1,endurance=85,escape=true}).score
            n.emotions.safety=30
            assert(unsafe>T.assess(n,{count=1,nearest=5,health=1,endurance=85,escape=true}).score)
        ''')

    def test_abstract_encounters_record_meeting_or_real_loss(self):
        self.lua.execute('''
            local W=require 'HN/World'; local world=W.new('encounters',0)
            local tile=W.ensure(world,0,0,'residential',0)
            local a=Core.new('a','Ada',0); local b=Core.new('b','Ben',0)
            a.mode='abstract'; b.mode='abstract'; a.abstract={food=3}; b.abstract={food=1}
            W.place(world,a,tile); W.place(world,b,tile)
            assert(W.encounter(world,a,b,tile,1,0.8)=='meeting')
            assert(a.abstract.food==2 and b.abstract.food==2)
            assert(a.npcRelationships.b==1 and b.npcRelationships.a==1)
            a.traits.aggression=50; b.traits.aggression=50
            local before=a.abstract.food+b.abstract.food
            assert(W.encounter(world,a,b,tile,7,0.1)=='conflict')
            assert(a.abstract.food+b.abstract.food==before)
            assert((a.health or 1)<1 or (b.health or 1)<1)
            assert(#a.memories>0 and #b.memories>0)
        ''')
