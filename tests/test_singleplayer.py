import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'artifacts/testdeps'))
from lupa.lua51 import LuaRuntime


class CoreTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        shared = (ROOT / 'mods/HumanNPC/42/media/lua/shared').as_posix()
        client = (ROOT / 'mods/HumanNPC/42/media/lua/client').as_posix()
        self.lua.execute(f'package.path = "{shared}/?.lua;{client}/?.lua;" .. package.path')
        self.lua.execute('''
            Core=require 'HN/Core'; Json=require 'HN/Json'
            n=Core.new('npc-1','Alex',0)
            ctx={player_id='p1',text='Thank you for helping. Fetch the bandage then wait here.',targets={
                p1={kind='player'},here={kind='location',x=0,y=0,z=0},bandage={kind='item',itemID='123'}}}
            r={dialogue='I can help.',replace=false,emotions={{emotion='happiness',delta=3,evidence='Thank you'}},
                relationship={delta=1,evidence='Thank you'},tasks={}}
            function task(kind,target,dependency,priority)
                return {type=kind,target_id=target,npc_id=n.id,player_id='p1',depends_on=dependency or 0,priority=priority or 1}
            end
        ''')

    def test_stat_bounds_and_fractional_decay(self):
        self.lua.execute('''
            Core.change(n,{happiness=999,sadness=-999}); assert(n.emotions.happiness==50 and n.emotions.sadness==-50)
            Core.decay(n,0.5); assert(n.emotions.happiness==50)
            Core.decay(n,1); assert(n.emotions.happiness==49 and n.emotions.sadness==-49)
            Core.decay(n,100); assert(n.emotions.happiness==0 and n.emotions.sadness==0)
            Core.decay(n,99); assert(n.emotions.happiness==0)
        ''')

    def test_individual_baseline(self):
        self.lua.execute('''
            n.baseline.fear=-12; n.emotions.fear=20; Core.decay(n,300); assert(n.emotions.fear==-12)
        ''')

    def test_untrusted_schema_and_ids(self):
        self.lua.execute('''
            r.code='execute()'; assert(Core.validate(n,r,ctx)==nil); r.code=nil
            r.tasks={task('teleport','here')}; assert(Core.validate(n,r,ctx)==nil)
            r.tasks={task('fetch','missing')}; assert(Core.validate(n,r,ctx)==nil)
            r.tasks={task('follow','p1')}; r.tasks[1].player_id='other'; assert(Core.validate(n,r,ctx)==nil)
            r.tasks={task('wait','here',1)}; assert(Core.validate(n,r,ctx)==nil)
            r.tasks={task('wait','here',0,4)}; assert(Core.validate(n,r,ctx)==nil)
            r.tasks={malicious=task('wait','here')}; assert(Core.validate(n,r,ctx)==nil)
        ''')

    def test_zero_emotion_change_needs_no_quote_but_nonzero_does(self):
        self.lua.execute('''
            ctx.text='Hi'; r.emotions[1].delta=0; r.emotions[1].evidence=''
            r.relationship.delta=0; r.relationship.evidence=''
            assert(Core.validate(n,r,ctx))
            r.emotions[1].delta=1; assert(Core.validate(n,r,ctx)==nil)
        ''')

    def test_evidence_caps_and_duplicate_rewards(self):
        self.lua.execute('''
            r.emotions[1].evidence='invented'; assert(Core.validate(n,r,ctx)==nil)
            r.emotions[1].evidence='Thank you'; r.emotions[1].delta=5; assert(Core.validate(n,r,ctx)==nil)
            r.emotions[1].delta=3
            local p=assert(Core.validate(n,r,ctx)); Core.apply(n,p,ctx,1)
            local happy=n.emotions.happiness; local rel=n.relationships.p1; local lone=n.emotions.loneliness
            Core.apply(n,p,ctx,2); assert(n.emotions.happiness==happy and n.relationships.p1==rel and n.emotions.loneliness==lone)
        ''')

    def test_priority_preserves_dependency_and_failure_cascades(self):
        self.lua.execute('''
            r.tasks={task('fetch','bandage',0,1),task('wait','here',1,3),task('follow','p1',0,2)}
            Core.apply(n,assert(Core.validate(n,r,ctx)),ctx,0)
            assert(Core.next(n).id==3)
            Core.finish(n,Core.next(n),true,'arrived',1); assert(Core.next(n).id==1)
            Core.finish(n,Core.next(n),false,'missing',2); assert(#n.queue==0 and Core.next(n)==nil)
        ''')

    def test_persistence_roundtrip_with_out_of_order_completion(self):
        self.lua.execute('''
            r.tasks={task('fetch','bandage',0,1),task('wait','here',1,3),task('follow','p1',0,2)}
            Core.apply(n,assert(Core.validate(n,r,ctx)),ctx,0)
            Core.finish(n,Core.next(n),true,'arrived',1)
            local restored=Core.restore(Core.serialize(n))
            assert(restored.id==n.id and restored.relationships.p1==1 and #restored.queue==2)
            assert(Core.next(restored).id==1)
            restored.emotions.happiness=50; assert(n.emotions.happiness~=50)
        ''')

    def test_social_interactions_and_cooldown(self):
        self.lua.execute('''
            local b=Core.new('npc-2','Morgan',0); assert(Core.social(n,b,0))
            assert(n.npcRelationships[b.id]==1 and b.npcRelationships[n.id]==1)
            assert(Core.social(n,b,0.5)==nil)
            n.emotions.anger=30; assert(Core.social(n,b,2)); assert(n.emotions.anger==32)
        ''')

    def test_json_no_code_and_unicode_roundtrip(self):
        self.lua.execute('''
            local text='Hello ☺'
            assert(Json.decode(Json.encode({text=text})).text==text)
            local bad={'{"a":1,"a":2}', 'os.execute("bad")', '{"a":NaN}', '[1,]', '01', '1e', '1.', '1.e2'}
            for _,s in ipairs(bad) do assert(not pcall(Json.decode,s),s) end
        ''')

    def test_all_lua_compiles(self):
        for path in (ROOT / 'mods/HumanNPC').rglob('*.lua'):
            with self.subTest(file=path.name):
                self.lua.compile(path.read_text(encoding='utf-8'))


class AdapterTests(unittest.TestCase):
    def setUp(self):
        CoreTests.setUp(self)
        self.lua.execute('''
            function isClient() return false end; function isServer() return false end
            Events={OnGameStart={Add=function() end},OnTick={Add=function() end}}
            now=100000
            function getTimestampMs() return now end
            function getGameTime() return {getWorldAgeHours=function() return 1 end} end
            function list(t) return {size=function() return #t end,get=function(_,i) return t[i+1] end} end
            function inventory()
                local inv={items={}}
                function inv:getItems() return list(self.items) end
                function inv:contains(item) for _,v in ipairs(self.items) do if v==item then return true end end; return false end
                function inv:Remove(item) for i,v in ipairs(self.items) do if v==item then table.remove(self.items,i); return end end end
                function inv:AddItem(item) if self.fail then error('full') end; self.items[#self.items+1]=item; return item end
                function inv:setDrawDirty() end
                function inv:hasRoomFor(character,item)
                    assert(character and character.getInventory and character:getInventory()==self and item and item.getFullType,
                        'PZ capacity check requires the recipient character and the item')
                    return not self.full
                end
                return inv
            end
            function square(x,y)
                return {getX=function() return x end,getY=function() return y end,getZ=function() return 0 end,
                    isBlockedTo=function() return false end,isWindowTo=function() return false end,isFree=function() return true end}
            end
            function character(x,y)
                local c={x=x,y=y,inv=inventory(),md={HumanNPCPlayerID='p1'}}
                function c:getX() return self.x end; function c:getY() return self.y end; function c:getZ() return 0 end
                function c:getSquare() return square(math.floor(self.x),math.floor(self.y)) end
                function c:getModData() return self.md end; function c:getInventory() return self.inv end
                function c:isDead() return false end; function c:CanSee() return true end
                function c:addLineChatElement() end; function c:Say() end
                function c:getPathFindBehavior2() return {cancel=function() end,reset=function() end} end
                function c:setPath2() end
                return c
            end
            p=character(0,0); actor=character(0,0)
            function getSpecificPlayer() return p end
            BanditBrain={Get=function(c) return c.md.brain end}
            Bandit={ClearTasks=function() end,AddTask=function(who,task) who.md.brain.tasks=who.md.brain.tasks or {}; table.insert(who.md.brain.tasks,task) end,
                ForceStationary=function() end,ForceSyncPart=function() end}
            BanditUtils={GetMoveTask=function(e,x,y,z,walk,distance,slow) return {action='Move',x=x,y=y,z=z,walkType=walk,closeSlow=slow} end,
                GetCharacterID=function(c) return c==p and 1 or 88 end}
            function instanceof(obj,kind)
                if kind=='IsoPlayer' then return obj==p end
                if kind=='Food' then return obj and obj.food==true end
                if kind=='HandWeapon' then return obj and obj.weapon==true end
                return false
            end
            function getWorld() return {getGameMode=function() return 'Singleplayer' end} end
            PZAPI=nil
            Events.OnFillWorldObjectContextMenu={Add=function() end}
            Events.OnHitZombie={Add=function() end}
            Events.OnZombieDead={Add=function() end}
            Events.OnWeaponHitCharacter={Add=function() end}
            source=inventory(); item={getID=function() return 123 end,getFullType=function() return 'Base.Bandage' end,
                getDisplayName=function() return 'Bandage' end}
            source:AddItem(item)
            targetSquare=square(5,0); targetSquare.getObjects=function() return list({{getContainerByIndex=function() return source end}}) end
            function getCell() return {getGridSquare=function() return targetSquare end} end
            AdjacentFreeTileFinder={Find=function() return square(4,0) end}
            HN=require 'HN/Runtime'; HN.data={npcs={[n.id]=n},permissions={}}
            actor.md.brain={key=n.id}; HN.actors[n.id]=actor
            ctx.targets.bandage={kind='item',x=5,y=0,z=0,objectIndex=0,containerIndex=0,itemID='123',itemType='Base.Bandage',owner='p1'}
            HN.data.permissions.bandage=Core.copy(ctx.targets.bandage)
        ''')

    def test_adapter_applies_saved_skin_hair_and_gender_once_per_call(self):
        self.lua.execute('''
            local A=require 'HN/Adapter'
            local visual={}
            function visual:setHairModel(value) self.model=value end
            function visual:setHairColor(value) self.color=value end
            function visual:setBeardModel(value) self.beard=value end
            function actor:getHumanVisual() return visual end
            function actor:setFemaleEtc(value) self.female=value end
            function actor:resetModel() self.resets=(self.resets or 0)+1 end
            Bandit.ApplyBody=function(_,brain) visual.skin=brain.skin; visual.gender=brain.female end
            Bandit.ApplyClothing=function(_,brain) visual.clothing=brain.clothing end
            ImmutableColor={new=function(r,g,b) return {r=r,g=g,b=b} end}
            n.appearance={gender='female',skinTone='dark',hairColor='bald'}
            n.appearance.outfit={Tshirt='Base.Tshirt_Scrubs'}
            assert(A.appearance(actor,n.appearance,{{category='vest',item='Base.Vest_BulletPolice'},
                {category='bag',item='Base.Bag_Schoolbag'}}))
            assert(actor.female and visual.gender and visual.skin==4 and visual.model=='')
            assert(visual.clothing.Tshirt=='Base.Tshirt_Scrubs')
            assert(visual.clothing.TorsoExtraVestBullet=='Base.Vest_BulletPolice')
            assert(actor.md.brain.bag.name=='Base.Bag_Schoolbag')
            n.appearance.hairColor='blond'
            assert(A.appearance(actor,n.appearance) and visual.color.r>0.7)
        ''')

    def test_spawn_without_global_next_in_kahlua(self):
        self.lua.execute('''
            next=nil -- PZ's Kahlua exposes pairs, but not standard Lua's global next.
            HN.data={npcs={},permissions={},nextID=0}
            BanditCustom={ClanGetAll=function() return {clan={}} end,
                GetFromClan=function() return {survivor={}} end}
            local calls=0
            BanditServer={Spawner={Clan=function(who,args)
                calls=calls+1; assert(who==p and args.cid=='clan')
                assert(args.program=='HumanNPC' and args.hostile==false and args.hostileP==false)
                assert(args.key==-9000001 and #args.spawnPoints==1)
                return 1
            end}}
            require('HN/Settings').set('debugMode',true)
            HN.spawn()
            local survivor=HN.data.npcs['-9000001']
            assert(calls==1 and survivor.name==survivor.profile.firstName..' '..survivor.profile.lastName)
        ''')

    def test_spawn_with_empty_definitions_does_not_create_state(self):
        self.lua.execute('''
            next=nil
            HN.data={npcs={},permissions={},nextID=0}
            BanditCustom={ClanGetAll=function() return {empty={}} end,
                GetFromClan=function() return {} end}
            BanditServer={Spawner={Clan=function() error('must not spawn') end}}
            require('HN/Settings').set('debugMode',true)
            HN.spawn()
            assert(HN.data.nextID==0 and HN.notice=='No Bandits character definitions are loaded.')
        ''')

    def test_zero_actor_spawn_rolls_back_without_ghost(self):
        self.lua.execute('''
            HN.data={npcs={},permissions={},nextID=0}
            BanditCustom={ClanGetAll=function() return {clan={}} end,
                GetFromClan=function() return {survivor={}} end}
            BanditServer={Spawner={Clan=function() return 0 end}}
            require('HN/Settings').set('debugMode',true)
            HN.spawn()
            assert(HN.data.npcs['-9000001']==nil and HN.notice=='Spawn failed. Check Bandits compatibility.')
        ''')

    def test_fetch_walk_transfer_delivery_uses_same_item(self):
        self.lua.execute('''
            r.tasks={task('fetch','bandage'),task('wait','here',1)}
            Core.apply(n,assert(Core.validate(n,r,ctx)),ctx,1)
            local move=HN.step(actor); assert(move[1].action=='Move' and source:contains(item))
            actor.x=4.5; actor.y=0.5; HN.step(actor)
            assert(not source:contains(item) and actor.inv:contains(item) and not p.inv:contains(item))
            assert(n.queue[1].phase=='deliver')
            assert(Core.restore(Core.serialize(n)).queue[1].phase=='deliver')
            assert(HN.step(actor)[1].action=='Move')
            actor.x=0; actor.y=0; HN.step(actor)
            assert(p.inv:contains(item) and not actor.inv:contains(item) and not source:contains(item))
            assert(#p.inv.items==1 and Core.next(n).type=='wait')
            HN.step(actor); assert(#p.inv.items==1)
        ''')

    def test_transfer_rolls_back_on_add_failure(self):
        self.lua.execute('''
            actor.inv.fail=true; assert(not HN.transfer(source,actor.inv,item,actor))
            assert(source:contains(item) and not actor.inv:contains(item) and #source.items==1)
        ''')

    def test_full_inventory_does_not_remove_item(self):
        self.lua.execute('''
            actor.inv.full=true; assert(not HN.transfer(source,actor.inv,item,actor))
            assert(source:contains(item) and not actor.inv:contains(item))
        ''')

    def test_item_removed_by_player_fails_without_creation(self):
        self.lua.execute('''
            r.tasks={task('fetch','bandage')}; Core.apply(n,assert(Core.validate(n,r,ctx)),ctx,1)
            source:Remove(item); HN.step(actor); assert(#n.queue==0 and #actor.inv.items==0 and #p.inv.items==0)
        ''')

    def test_cancel_invalidates_pending_response(self):
        self.lua.execute('''
            HN.pending={npc=n.id}; HN.cancel(n); assert(HN.pending==nil and #n.queue==0)
        ''')

    def test_danger_does_not_execute_fetch(self):
        self.lua.execute('''
            r.tasks={task('fetch','bandage')}; Core.apply(n,assert(Core.validate(n,r,ctx)),ctx,1)
            n.danger=true; assert(#HN.step(actor)==0 and source:contains(item))
        ''')


if __name__ == '__main__':
    unittest.main()
