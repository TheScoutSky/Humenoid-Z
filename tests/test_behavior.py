"""Behavior system tests (docs/behavior-system/NPC-Behavior.md)."""
import unittest
import test_singleplayer as fixtures


class BehaviorTests(unittest.TestCase):
    setUp = fixtures.CoreTests.setUp

    def test_states_activities_and_memory_task(self):
        self.lua.execute('''
            local B=require 'HN/Behavior'
            B.boot(n)
            local task=B.Tasks.create(n,'Looting',{issuer='player',priority=2,position={x=1,y=2,z=0}})
            B.Tasks.setMain(n,task)
            assert(n.behavior.mainTask.type=='Looting' and n.behavior.mainTask.status=='Active')
            B.States.set(n,'Fleeing',1,'horde')
            assert(n.behavior.state=='Fleeing')
            assert(n.behavior.memoryTask and n.behavior.memoryTask.type=='Looting')
            assert(n.behavior.memoryTask.status=='Paused')
            B.States.set(n,'Idle',2,'clear')
            assert(n.behavior.state=='Careful','Fleeing cools down through Careful')
            assert(n.behavior.memoryTask,'memory waits until the area is clear')
            B.States.set(n,'Careful',2.1,'clear',{clear=true})
            assert(n.behavior.mainTask and n.behavior.mainTask.type=='Looting')
            assert(not n.behavior.memoryTask)
            local act=B.Activities.pickForState(n,'Careful',{investigate=true})
            assert(act=='Investigating')
            assert(B.Activities.allowed('Fleeing','Fighting')==false)
            assert(B.Activities.allowed('Danger','Fighting')==true)
        ''')

    def test_danger_score_and_perception(self):
        self.lua.execute('''
            local B=require 'HN/Behavior'
            n.traits.courage=0; n.emotions.fear=10; n.emotions.safety=0
            local score,state=B.Danger.response(n,{count=4,nearest=2,health=0.4,endurance=20,escape=true})
            assert(state=='Fleeing' and score>=35)
            B.Perception.ensure(n)
            local how=B.Perception.observeEntity(n,{id='z1',x=n.pos and n.pos.x or 0,y=(n.pos and n.pos.y or 0)+2,z=0},
                'zombie',1,{range=20,angle=180})
            assert(how=='sight')
            local sum=B.Perception.threatSummary(n)
            assert(sum.count>=1)
        ''')

    def test_world_tile_kinds_include_concept_set(self):
        self.lua.execute('''
            local W=require 'HN/World'
            for _,kind in ipairs({'downtown','residential','industrial','commercial','farm',
                'rural','forest','road','highway','special','inaccessible'}) do
                assert(W.kinds[kind],kind)
            end
            assert(W.kinds.urban==W.kinds.downtown)
            local world=W.new('kinds',0)
            local tile=W.ensure(world,0,0,'downtown',0)
            assert(tile.kind=='downtown' and #tile.neighbors==8)
            assert(tile.buildings and tile.vehicles)
        ''')

    def test_loot_memory_marks_rooms(self):
        self.lua.execute('''
            local L=require 'HN/Behavior/LootMemory'
            local sq={getX=function() return 10 end,getY=function() return 20 end,getZ=function() return 0 end,
                getRoom=function() return {getName=function() return 'kitchen' end,
                    getBuilding=function() return {getID=function() return 77 end} end} end}
            assert(not L.isLooted(n,sq,1))
            L.markSquare(n,sq,1)
            assert(L.isLooted(n,sq,2))
            assert(not L.isLooted(n,sq,1+L.ROOM_HOURS+1))
        ''')

    def test_loot_memory_uses_stable_room_and_building_ids(self):
        self.lua.execute('''
            local L=require 'HN/Behavior/LootMemory'
            local function roomDef(id,x,y) return {getIDString=function() return id end,getZ=function() return 0 end,
                getX=function() return x end,getY=function() return y end,getX2=function() return x+4 end,getY2=function() return y+4 end} end
            local kitchen,bath=roomDef('k1',0,0),roomDef('b1',4,0)
            local bdef={getX=function() return 100 end,getY=function() return 200 end,
                getRooms=function() return {size=function() return 2 end,get=function(_,i) return i==0 and kitchen or bath end} end}
            local building={getDef=function() return bdef end}
            local function sq(x,y,def)
                return {getX=function() return x end,getY=function() return y end,getZ=function() return 0 end,
                    getBuilding=function() return building end,
                    getRoom=function() return {getRoomDef=function() return def end} end}
            end
            L.markSquare(n,sq(0,0,kitchen),1)
            assert(L.isLooted(n,sq(3,3,kitchen),1.5),'Whole room shares one ID')
            assert(not L.isLooted(n,sq(5,1,bath),1.5))
            L.markSquare(n,sq(5,1,bath),1)
            local looted,scope=L.isLooted(n,sq(5,1,bath),2)
            assert(looted and scope=='building' and n.lootedBuildings['b:100:200'])
            assert(L.roomCovered(L.info(sq(0,0,kitchen)),2,2,3) and not L.roomCovered(L.info(sq(0,0,kitchen)),20,2,3))
            -- Floors: two rooms per floor; finishing floor 0 marks the floor, both floors the building.
            local defs={roomDef('a0',0,0),roomDef('b0',4,0),roomDef('a1',0,0),roomDef('b1',4,0)}
            defs[3].getZ=function() return 1 end; defs[4].getZ=function() return 1 end
            local tall={getX=function() return 300 end,getY=function() return 0 end,
                getRooms=function() return {size=function() return 4 end,get=function(_,i) return defs[i+1] end} end}
            local house={getDef=function() return tall end}
            local function at(x,z,def)
                return {getX=function() return x end,getY=function() return 0 end,getZ=function() return z end,
                    getBuilding=function() return house end,getRoom=function() return {getRoomDef=function() return def end} end}
            end
            L.markSquare(n,at(0,0,defs[1]),1); L.markSquare(n,at(4,0,defs[2]),1)
            local looted,scope=L.isLooted(n,at(8,0,defs[2]),1.5)
            assert(looted and scope=='floor')
            assert(not L.isLooted(n,at(0,1,defs[3]),1.5),'upper floor still unlooted')
            L.markSquare(n,at(0,1,defs[3]),1); L.markSquare(n,at(4,1,defs[4]),1)
            looted,scope=L.isLooted(n,at(0,1,defs[3]),1.5)
            assert(looted and scope=='building')
            L.noteEntered(n,L.info(at(0,1,defs[3])),1)
            assert(L.entered(n,'r:a1',1.5) and not L.entered(n,'r:a1',3))
            L.markContainer(n,sq(1,1,kitchen),2,0,1)
            assert(L.isContainerSearched(n,sq(1,1,kitchen),2,0,5) and not L.isContainerSearched(n,sq(1,1,kitchen),3,0,5))
            assert(not L.isContainerSearched(n,sq(1,1,kitchen),2,0,1+L.CONTAINER_HOURS+1))
        ''')

    def test_thinking_applies_allowed_activity(self):
        self.lua.execute('''
            local T=require 'HN/Behavior/Thinking'
            local B=require 'HN/Behavior'
            B.boot(n)
            assert(T.should(n,10,{force=true}))
            T.begin(n,10)
            assert(n.behavior.activity=='Thinking')
            T.apply(n,{activity='Looting',reason='need food'},10.1)
            assert(n.behavior.mainTask.type=='Looting')
            assert(n.nearbyState=='Looting')
            T.apply(n,{activity='Fighting',reason='no'},11)
            assert(n.behavior.mainTask.type=='Wandering')
        ''')

    def test_firearm_only_in_worst_case(self):
        fixtures.AdapterTests.setUp(self)
        self.lua.execute('''
            local A=require 'HN/Adapter'
            actor.md.brain.weapons={melee='Base.KitchenKnife',primary={name='Base.Pistol',bulletsLeft=5,racked=true}}
            assert(not A.firearmAllowed(actor,p,{count=1,groupTier='single'}))
            assert(A.firearmAllowed(actor,p,{count=5,groupTier='large'}))
            assert(A.firearmAllowed(actor,p,{count=2,escape=false}))
            function actor:getHealth() return 0.5 end
            assert(A.firearmAllowed(actor,p,{count=2,maxHealth=4}))
        ''')
        self.lua.execute('''
            local N=require 'HN/Nearby'
            local o={count=0,hasFood=true,hasWater=true,trust=0}
            n.needs.energy=10; n.emotions.fear=0
            assert(N.choose(n,o)=='Rest')
            n.needs.energy=90; n.needs.food=50; o.hasFood=false
            assert(N.choose(n,o)=='Looting')
            o.hasFood=true; o.count=1; o.triggered=true; o.selfArmed=true
            assert(N.choose(n,o)=='Neutralize')
            assert(n.behavior.state=='Danger' and n.behavior.activity=='Fighting')
            o.count=4; o.groupSize=4; o.groupTier='large'
            assert(N.choose(n,o)=='Flee')
            assert(n.behavior.state=='Fleeing' and n.behavior.activity=='Traveling')
        ''')

    def test_hiding_is_a_last_resort(self):
        self.lua.execute('''
            local B=require 'HN/Behavior'
            local D=require 'HN/Behavior/Danger'
            B.boot(n); n.traits.courage=0; n.emotions.safety=0
            local clock=0
            local function pick(o)
                n.hideLatch=nil; clock=clock+1
                o.hour=clock; o.hasFood=true; o.hasWater=true
                return B.choose(n,o)
            end
            n.emotions.fear=10
            local a=pick({count=3,triggered=true,nearest=3,selfArmed=false,escape=false})
            assert(a=='Flee','low fear never hides, even when cornered')
            n.emotions.fear=40
            a=pick({count=1,triggered=true,nearest=3,selfArmed=false,escape=false})
            assert(a=='Flee','a single zombie is not a reason to hide')
            a=pick({count=4,groupSize=4,groupTier='large',triggered=true,nearest=4,selfArmed=true,escape=true})
            assert(a=='Flee','an open escape route means running, not hiding')
            local r
            a,r=pick({count=4,groupSize=4,groupTier='large',triggered=true,nearest=4,selfArmed=true,escape=false})
            assert(a=='Hide' and r:find('no way out'),'afraid, several zombies and cornered hides')
            n.emotions.fear=0
            a,r=pick({count=1,triggered=true,nearest=3,selfArmed=true,escape=true,health=0.3})
            assert(a=='Hide' and r:find('badly hurt'),'badly hurt hides')
            a=pick({count=1,triggered=false,nearest=9,selfArmed=true,health=0.9})
            assert(a=='Observe','a calm NPC only watches an unalerted zombie')
            a=pick({count=1,triggered=false,nearest=6,selfArmed=true,health=0.2})
            assert(a=='Hide','badly hurt hides from an unalerted zombie instead of fighting')
            assert(D.surrounded({x=0,y=0},{{x=5,y=0},{x=-5,y=1},{x=0,y=6}},10))
            assert(not D.surrounded({x=0,y=0},{{x=5,y=0},{x=6,y=1},{x=0,y=6}},10))
            assert(not D.surrounded({x=0,y=0},{{x=5,y=0},{x=-5,y=1},{x=0,y=30}},10))
        ''')

    def test_fight_flee_decision_does_not_flicker(self):
        self.lua.execute('''
            local B=require 'HN/Behavior'
            local cfg=require('HN/BehaviorConfig').behavior
            B.boot(n); n.traits.courage=0; n.emotions.safety=0; n.emotions.fear=0
            local hold=cfg.combatCommitSeconds/3600
            local function at(h,o)
                o.hour=h; o.hasFood=true; o.hasWater=true; o.selfArmed=true; o.triggered=true
                o.escape=true; o.health=1
                return B.choose(n,o)
            end
            local a=at(1,{count=3,groupSize=3,groupTier='medium',nearest=3})
            assert(a=='Kite','medium pack keeps distance')
            a=at(1.001,{count=4,groupSize=4,groupTier='large',nearest=3})
            assert(a=='Flee' and n.behavior.state=='Fleeing','escalating to flight is immediate')
            a=at(1.002,{count=3,groupSize=3,groupTier='medium',nearest=3})
            assert(a=='Flee' and n.behavior.state=='Fleeing','one zombie dropping out of the pack does not flip back to fighting')
            a=at(1.001+hold*1.01,{count=3,groupSize=3,groupTier='medium',nearest=3})
            assert(a=='Kite','after the commit window the NPC may fight again')
            a=at(1.001+hold*1.02,{count=0})
            assert(a~='Kite' and a~='Flee' and n.combatCommit==nil,'no threat releases the commitment')
            local obs
            for d=10,0,-0.25 do
                local o={count=1,nearest=d,escape=false,health=1,selfArmed=true}
                local s=B.Danger.score(n,o)
                if s<cfg.dangerFleeThreshold and s>=cfg.dangerFleeThreshold-cfg.fleeHysteresis then obs=o; break end
            end
            assert(obs,'an observation inside the hysteresis band exists')
            n.behavior.state='Fleeing'
            local _,state=B.Danger.response(n,obs)
            n.behavior.state='Danger'
            local _,fresh=B.Danger.response(n,obs)
            assert(state=='Fleeing' and fresh~='Fleeing','fleeing NPCs keep fleeing inside the hysteresis band')
        ''')

    def test_door_toggle_survives_engine_npe(self):
        fixtures.AdapterTests.setUp(self)
        self.lua.execute('''
            local A=require 'HN/Adapter'
            local door={silent=0}
            function door:ToggleDoor(chr) error('NullPointerException: player is null') end
            function door:ToggleDoorSilent() self.silent=self.silent+1 end
            assert(A.toggleDoor(actor,door) and door.silent==1,'falls back to the silent toggle')
            local fine={n=0}
            function fine:ToggleDoor(chr) self.n=self.n+1 end
            assert(A.toggleDoor(actor,fine) and fine.n==1)
            assert(not A.toggleDoor(actor,nil))
        ''')

    def test_zombie_group_clustering(self):
        self.lua.execute('''
            local P=require 'HN/Behavior/Perception'
            local size=P.largestGroup({
                {x=0,y=0},{x=1,y=0},{x=2,y=1},{x=20,y=20},
            },4.5)
            assert(size==3)
            assert(P.groupTier(1)=='single')
            assert(P.groupTier(3)=='medium')
            assert(P.groupTier(4)=='large')
            local D=require 'HN/Behavior/Danger'
            local score,state=D.response(n,{count=4,groupSize=4,groupTier='large',nearest=5,escape=true})
            assert(state=='Fleeing')
        ''')

    def test_nav_scan_allows_climbable_fence_edges(self):
        fixtures.AdapterTests.setUp(self)
        self.lua.execute('''
            local Nav=require 'HN/Navigation'
            grid={}; walls={}; fences={}
            function cellKey(x,y) return x..':'..y end
            function edgeKey(a,b)
                local aa=cellKey(a:getX(),a:getY()); local bb=cellKey(b:getX(),b:getY())
                return aa<bb and aa..'/'..bb or bb..'/'..aa
            end
            for x=-3,3 do for y=-3,3 do
                local sq=square(x,y); sq.objects={}; sq.free=true
                function sq:isFree() return self.free end
                function sq:getObjects() return list(self.objects) end
                function sq:isBlockedTo(other) return walls[edgeKey(self,other)]==true end
                function sq:isWindowTo() return false end
                function sq:getDoorTo() return nil end
                grid[cellKey(x,y)]=sq
            end end
            function getCell() return {getGridSquare=function(_,x,y,z) return grid[cellKey(x,y)] end} end
            function actor:getSquare() return grid[cellKey(math.floor(self.x),math.floor(self.y))] end
            actor.x=0.5; actor.y=0.5
            local function fence(north,tall)
                return {isHoppable=function() return not tall end,isTallHoppable=function() return tall==true end,
                    isNorthHoppable=function() return north end,
                    getProperties=function() return {get=function(_,k)
                        if k=='FenceTypeLow' and not tall then return 'Wood' end
                        if k=='FenceTypeHigh' and tall then return 'Wood' end
                    end} end}
            end
            for y=-3,3 do walls[edgeKey(grid['0:'..y],grid['1:'..y])]=true end
            -- West-edge fence of 1:0 sits between 0:0 and 1:0.
            grid['1:0'].objects={fence(false)}
            local nodes=Nav.scan(actor,3)
            assert(nodes[Nav.key(1,0,0)] and nodes[Nav.key(1,0,0)].climb)
            assert(Nav.fenceBetween(grid['0:0'],grid['1:0']))
            -- A fence on another edge must not turn a wall into a climbable edge.
            grid['1:0'].objects={}; grid['0:0'].objects={fence(false)}
            assert(not Nav.fenceBetween(grid['0:0'],grid['1:0']))
            grid['0:0'].objects={}; grid['1:0'].objects={fence(true)}
            assert(not Nav.fenceBetween(grid['0:0'],grid['1:0']),'north fence is not on the west edge')
            grid['1:0'].objects={fence(false,true)}
            assert(not Nav.fenceBetween(grid['0:0'],grid['1:0']),'tall fences are not climbed')
            nodes=Nav.scan(actor,3)
            assert(not nodes[Nav.key(1,0,0)] or not nodes[Nav.key(1,0,0)].climb)
        ''')

    def test_needs_follow_spec_priority_and_inventory(self):
        self.lua.execute('''
            local Needs=require 'HN/Behavior/Needs'
            n.needs.hydration=10; n.needs.food=95
            assert(Needs.urgent(n)=='Drinking','thirst before hunger')
            assert(Needs.urgent(n,{water=false})=='Looting','no water means scavenging')
            n.needs.bleeding=80
            assert(Needs.urgent(n)=='Healing','bleeding first')
            n.needs.bleeding=0; n.needs.hydration=90
            assert(Needs.urgent(n,{food=true})=='Eating')
            n.needs.food=10; n.needs.endurance=10
            assert(Needs.urgent(n)=='Resting')
            local opened=Needs.foodPriority({opened=true,nourishment=20},50)
            local perishable=Needs.foodPriority({perishable=true,freshness=0.2,nourishment=20},50)
            local canned=Needs.foodPriority({rare=true,nourishment=20},50)
            assert(opened>canned and perishable>canned)
        ''')

    def test_memory_task_is_validated_before_resuming(self):
        self.lua.execute('''
            local B=require 'HN/Behavior'
            B.boot(n)
            B.Tasks.setMain(n,B.Tasks.create(n,'Looting',{issuer='player',target={itemID='x'}}))
            B.States.set(n,'Danger',1,'zombie')
            local ok,reason=B.Tasks.validateMemory(n,n.behavior.memoryTask,1.1,{targetExists=function() return false end})
            assert(not ok and reason=='target gone')
            B.States.set(n,'Idle',1.2,'clear',{memoryCtx={targetExists=function() return false end}})
            assert(not n.behavior.memoryTask and n.behavior.lastDroppedMemory.status=='Failed')
            -- Self-chosen memories go stale.
            B.Tasks.setMain(n,B.Tasks.create(n,'Wandering',{issuer='self'}))
            B.States.set(n,'Fleeing',2,'horde')
            B.States.set(n,'Careful',2+B.Tasks.SELF_MEMORY_HOURS+1,'clear',{clear=true})
            assert(not n.behavior.memoryTask and n.behavior.lastDroppedMemory.cancelReason=='stale')
        ''')

    def test_careful_keeps_activity_and_only_hides_for_close_threats(self):
        self.lua.execute('''
            local B=require 'HN/Behavior'
            B.boot(n); n.traits.courage=0; n.emotions.fear=0; n.emotions.safety=0
            n.behavior.activity='Wandering'
            B.States.evaluate(n,{count=0,soundDanger=4},1)
            assert(n.behavior.state=='Careful' and n.behavior.activity=='Wandering')
            B.States.evaluate(n,{count=1,nearest=15,selfArmed=true,escape=true},1.001)
            assert(n.behavior.state=='Careful' and n.behavior.activity~='Hiding')
        ''')

    def test_unseen_zombies_behind_walls_do_not_trigger_flight(self):
        self.lua.execute('''
            local P=require 'HN/Behavior/Perception'
            local seen,trig=P.enemyContact({distance=7,canSee=false,targetsPlayer=true})
            assert(not seen and not trig,'unseen zombie chasing the player through walls is ignored')
            seen,trig=P.enemyContact({distance=3,canSee=false})
            assert(seen and not trig,'very close zombies are heard but not alerted')
            seen,trig=P.enemyContact({distance=10,canSee=true,sightRange=18,targetsPlayer=true})
            assert(seen and trig,'a seen zombie hunting the player counts as triggered')
            seen,trig=P.enemyContact({distance=6,canSee=false,targetsSelf=true})
            assert(not seen,'out of hearing range stays unknown')
        ''')

    def test_mod_lua_avoids_globals_missing_in_kahlua(self):
        import pathlib, re
        root = pathlib.Path(__file__).resolve().parents[1] / 'mods' / 'HumanNPC'
        bad = re.compile(r'(?<![\w.:])next\s*\(|\bpackage\s*\.')
        hits = []
        for path in root.rglob('*.lua'):
            for number, line in enumerate(path.read_text(encoding='utf-8').splitlines(), 1):
                code = line.split('--', 1)[0]
                if bad.search(code):
                    hits.append(f'{path.name}:{number}: {line.strip()}')
        self.assertEqual(hits, [], 'Kahlua has no next()/package')

    def test_tile_fear_stays_valid_and_thinking_runs_without_package(self):
        self.lua.execute('''
            local B=require 'HN/Behavior'
            local Core=require 'HN/Core'
            n.emotions.fear=0
            for _=1,40 do B.Needs.tick(n,1,{danger=true}) end
            assert(n.emotions.fear==math.floor(n.emotions.fear) and n.emotions.fear>=3,'fear stays whole')
            for _=1,900 do B.Needs.tick(n,1,{danger=true}) end
            assert(n.emotions.fear==50)
            Core.verify(n)
            n.emotions.fear=61.7; n.baseline.fear=0.4
            Core.upgrade(n); Core.verify(n)
            assert(n.emotions.fear==50 and n.baseline.fear==0,'old broken saves are repaired')
            require 'HN/Behavior/Thinking'
            local saved=package; package=nil
            local ok,err=pcall(B.Thinking.should,n,100,{force=true})
            package=saved
            assert(ok,tostring(err))
        ''')

    def test_hide_latch_waits_for_calm_time_not_only_fear(self):
        self.lua.execute('''
            local B=require 'HN/Behavior'
            local cfg=require('HN/BehaviorConfig').behavior
            B.boot(n); n.traits.courage=0; n.emotions.fear=40; n.emotions.safety=0
            local o={count=0,hour=1,hasFood=true,hasWater=true,wanderReady=false}
            local action=B.choose(n,o)
            assert(action~='Hide' and n.behavior.state~='Fleeing','a fresh NPC without threats does not flee')
            n.hideLatch=true
            action=B.choose(n,o)
            assert(action~='Hide' and not n.hideLatch,'latch without any perceived threat releases even when afraid')
            n.hideLatch=true
            B.choose(n,{count=1,nearest=9,triggered=false,hour=1,hasFood=true,hasWater=true})
            n.hideLatch=true
            local hold=cfg.hideCalmSeconds/3600
            action,reason=B.choose(n,{count=0,hour=1+hold,hasFood=true,hasWater=true})
            assert(action=='Hide' and reason=='staying hidden' and n.behavior.state=='Careful','fear doubles the calm time')
            n.emotions.fear=0
            action=B.choose(n,{count=0,hour=1+hold*1.01,hasFood=true,hasWater=true})
            assert(action~='Hide' and not n.hideLatch,'calm long enough leaves the hideout')
            n.hideLatch=true; n.emotions.fear=40
            B.choose(n,{count=1,nearest=1,triggered=true,hour=2,hasFood=true,hasWater=true})
            assert(n.nearbyReason~='staying hidden','being discovered hands over to flee/fight rules')
        ''')

    def test_perception_sight_factors_sounds_and_estimates(self):
        self.lua.execute('''
            local P=require 'HN/Behavior/Perception'
            local day=P.sightRange({})
            assert(P.sightRange({night=true})<day and P.sightRange({fog=true})<day)
            assert(P.sightRange({targetSneaking=true,panic=80})<P.sightRange({targetSneaking=true}))
            local obs={x=0,y=0,facing=0}
            assert(P.canSee(obs,{x=5,y=0},{}))
            assert(not P.canSee(obs,{x=-5,y=0},{}),'behind the NPC')
            assert(P.canSee(obs,{x=-1,y=0},{}),'within arm reach')
            assert(not P.canSee(obs,{x=15,y=0},{env={night=true,targetSneaking=true}}))
            local s=P.hearSound(n,{x=10,y=0,z=0,kind='gunshot'},1,{x=0,y=0})
            assert(s and s.kind=='gunshot' and s.danger>=8 and s.distance%4==0)
            assert(P.hearSound(n,{x=200,y=0,z=0,kind='footsteps'},1,{x=0,y=0})==nil)
            assert(P.soundSummary(n,1.01).kind=='gunshot')
            P.fadeLastKnown(n,5); assert(P.soundSummary(n,5)==nil)
            P.observeEntity(n,{id='z',x=3,y=0,z=0,vx=1,vy=0},'zombie',1,{observer=obs})
            local e1=P.estimate(n,'z',1); local e2=P.estimate(n,'z',1+10/3600)
            assert(e2.radius>e1.radius and e2.x>e1.x)
            assert(P.classifySound(40)=='gunshot' and P.classifySound(5,1,true)=='zombie')
            local g=P.describeGroup({{x=0,y=0,triggered=true},{x=2,y=0},{x=1,y=2},{x=1,y=1}},{x=10,y=0})
            assert(g.count==4 and g.tier=='large' and g.triggered==1 and g.distance>8)
        ''')

    def test_sounds_investigate_or_avoid_and_guard_returns(self):
        self.lua.execute('''
            local N=require 'HN/Nearby'
            n.emotions.fear=0; n.emotions.safety=0; n.traits.courage=0; n.traits.aggression=0
            local o={count=0,hasFood=true,hasWater=true,trust=0,hour=1,
                sound={danger=4,x=6,y=0,z=0,kind='door',hour=1}}
            assert(N.choose(n,o)=='Investigate' and n.investigateTarget.kind=='door')
            assert(n.behavior.state=='Careful' and n.behavior.activity=='Investigating')
            o.investigatedRecently=true; o.hour=1.001
            assert(N.choose(n,o)~='Investigate')
            o.investigatedRecently=false; o.sound={danger=8,x=6,y=0,z=0,kind='gunshot',hour=1.01}; o.hour=1.01
            assert(N.choose(n,o)=='Observe' and n.nearbyReason=='dangerous noise')
            o.sound={danger=4,x=6,y=0,z=0,kind='door',hour=1.02}; o.busy=true; o.hour=1.02
            assert(N.choose(n,o)=='Task','player orders are not abandoned for noises')
            local g={count=1,triggered=true,nearest=6,selfArmed=true,hasFood=true,hasWater=true,trust=0,
                guard=true,guardOutside=true,hour=2}
            assert(N.choose(n,g)=='Guard' and n.nearbyReason=='return to guard area')
        ''')

    def test_group_roles_leader_and_shared_alerts(self):
        self.lua.execute('''
            local G=require 'HN/Behavior/Group'
            local a=Core.new('ga','Ada',0); local b=Core.new('gb','Ben',0); local c=Core.new('gc','Cy',0)
            for _,m in ipairs({a,b,c}) do
                m.groupID='g1'; m.traits.courage=0; m.emotions.fear=0
                for _,k in ipairs({'leadership','combat','social','medical','scouting','looting'}) do m.profile.skills[k]=1 end
            end
            a.profile.skills.leadership=9; b.profile.skills.medical=10; c.profile.skills.scouting=9
            local roles,leader=G.assignRoles({a,b,c})
            assert(leader==a and roles[a.uuid]=='Leader' and roles[b.uuid]=='Medic' and b.groupRole=='Medic')
            local far=function(x,y) return (y==c) and 100 or 3 end
            assert(G.share(a,{a,b,c},{kind='zombieGroup',x=1,y=1,tier='large',size=6},1,far)==1)
            local s=G.summary(b,1.01); assert(s.alert and s.largeGroup.size==6)
            assert(not G.summary(c,1.01).alert)
            assert(not G.summary(b,2).alert,'alerts expire')
            assert(G.share(a,{a,b},{kind='teleport'},1)==0)
        ''')

    def test_tile_fight_outcomes_death_and_following(self):
        self.lua.execute('''
            local W=require 'HN/World'; local T=require 'HN/Behavior/TileSim'
            local world=W.new('fight',0); local tile=W.ensure(world,0,0,'downtown',0)
            n.mode='abstract'; n.abstract={food=2,water=1,medical=0,travelProgress=0}; W.place(world,n,tile)
            n.profile.skills.combat=1; n.emotions.fear=0; n.traits.courage=0
            tile.zombieDanger=0
            assert(T.resolveFight(world,n,tile,1,1,W.place,1)=='won')
            tile.zombieDanger=100; n.health=0.2
            local r=T.resolveFight(world,n,tile,2,0,W.place,2)
            assert(r:find('overrun') and n.dead and n.death.cause=='zombies' and n.death.tileID==tile.id)
            -- Following travels toward the player tile.
            local f=Core.new('f','Fay',0); f.mode='abstract'; f.abstract={food=0,water=0,travelProgress=0}
            local home=W.ensure(world,5,5,'forest',0); W.place(world,f,home)
            for dx=-1,1 do for dy=-1,1 do local t=W.ensure(world,5+dx,5+dy,'forest',0); t.zombieDanger=0 end end
            require('HN/Behavior').boot(f)
            local B=require 'HN/Behavior'
            B.Tasks.setMain(f,B.Tasks.create(f,'Following',{issuer='player'}))
            world.playerTileID='6:5'
            assert(T.pickDestination(world,home,f,1).id=='6:5')
        ''')

    def test_tile_debug_view_model_and_event_log(self):
        self.lua.execute('''
            local W=require 'HN/World'; local D=require 'HN/TileDebug'; local T=require 'HN/Behavior/TileSim'
            T.events={}
            local world=W.new('debug',0); local home=W.ensure(world,0,0,'downtown',0)
            world.playerTileID='0:0'
            n.mode='abstract'; n.abstract={food=3,water=3,medical=0,travelProgress=0}; W.place(world,n,home)
            local grid=D.grid(world,{[n.id]=n},0,0,2,world.playerTileID)
            assert(#grid==5 and #grid[1]==5)
            local centre=grid[3][3]
            assert(centre.isPlayer and centre.realSim and centre.npcs==1 and centre.short=='DT')
            assert(grid[2][2].realSim and not grid[1][1].realSim and not grid[1][1].known)
            assert(#D.tileLines(world,{},'0:0')==4 and D.tileLines(world,{},'9:9')[1]:find('not generated'))
            assert(D.npcLine(n):find('abstract',1,true) and #D.npcDetail(n)>=5)
            local r,g=D.dangerColor(0); local r2,g2=D.dangerColor(100); assert(r<r2 and g>g2)
            D.fastForward(world,{[n.id]=n},2,1)
            assert(math.abs(n.lastSimHour-1)<1e-6)
            assert(#D.eventLines({},50,1)>=1)
            T.note(n,1,'fight','won','0:0'); T.note(n,1,'move','x','5:5')
            assert(D.eventLines({tileID='0:0'},10,1)[1]:find('%[fight%]'))
            assert(#D.eventLines({tileID='7:7'},10,1)==0)
            for i=1,T.MAX_EVENTS+10 do T.note(n,1,'debug','spam') end
            assert(#T.events==T.MAX_EVENTS)
            local s=D.summary(world,{[n.id]=n}); assert(s.abstract==1 and s.tiles>=1)
        ''')

    def test_tile_catch_up_is_summarized_and_groups_form(self):
        self.lua.execute('''
            local W=require 'HN/World'
            local world=W.new('catchup',0); local tile=W.ensure(world,0,0,'residential',0)
            n.mode='abstract'; n.abstract={food=50,water=50,medical=0,travelProgress=0}; W.place(world,n,tile)
            assert(W.step(world,{[n.id]=n},100)==1 and math.abs(n.lastSimHour-100)<1e-6)
            local a=Core.new('a','Ada',0); local b=Core.new('b','Ben',0)
            a.mode='abstract'; b.mode='abstract'; a.abstract={food=1}; b.abstract={food=1}
            W.place(world,a,tile); W.place(world,b,tile)
            assert(W.encounter(world,a,b,tile,1,0.5)=='meeting','strangers do not group up')
            Core.relation(a,'b').familiarity=3; Core.relation(b,'a').familiarity=3
            assert(W.encounter(world,a,b,tile,7,0.5)=='group')
            assert(a.groupID and a.groupID==b.groupID and world.groups[a.groupID].leader)
            assert(a.groupRole and b.groupRole and a.groupRole~=b.groupRole)
            W.verify(world)
        ''')


if __name__ == '__main__':
    unittest.main()
