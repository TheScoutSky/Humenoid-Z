"""Navigation regressions use a small map with real blocked edges and furniture."""
import unittest
import test_life


class NavigationTests(unittest.TestCase):
    def setUp(self):
        test_life.LifeAdapterTests.setUp(self)
        self.lua.execute('''
            Nav=require 'HN/Navigation'
            clock=100; function getTimestampMs() return clock*1000 end
            grid={}; walls={}
            function cellKey(x,y) return x..':'..y end
            function edgeKey(a,b)
                local aa=cellKey(a:getX(),a:getY()); local bb=cellKey(b:getX(),b:getY())
                return aa<bb and aa..'/'..bb or bb..'/'..aa
            end
            for x=-6,6 do for y=-6,6 do
                local sq=square(x,y); sq.objects={}; sq.free=true
                function sq:isFree() return self.free end
                function sq:getObjects() return list(self.objects) end
                function sq:isBlockedTo(other) return walls[edgeKey(self,other)]==true end
                function sq:getRoom() return nil end
                -- B42 API: the door on the shared edge (doors sit on a square's north or west edge).
                function sq:getDoorTo(other)
                    if other:getX()>self:getX() then return other.westDoor end
                    if other:getX()<self:getX() then return self.westDoor end
                    if other:getY()>self:getY() then return other.northDoor end
                    return self.northDoor
                end
                grid[cellKey(x,y)]=sq
            end end
            function getCell() return {getGridSquare=function(_,x,y,z) return grid[cellKey(x,y)] end} end
            function actor:getSquare() return grid[cellKey(math.floor(self.x),math.floor(self.y))] end
            actor.x=0.5; actor.y=0.5
            function wall(x,y,xx,yy) walls[edgeKey(grid[cellKey(x,y)],grid[cellKey(xx,yy)])]=true end
            function food(id)
                return {food=true,getID=function() return id end,getFullType=function() return 'Base.Crisps' end,
                    getDisplayName=function() return 'Chips' end,getHungerChange=function() return -0.3 end,
                    isRotten=function() return false end,isFresh=function() return true end,
                    isBurnt=function() return false end,getScriptItem=function() return {isCantEat=function() return false end} end,
                    isbDangerousUncooked=function() return false end,isCooked=function() return true end,
                    getPoisonPower=function() return 0 end}
            end
            function containerAt(x,y,item)
                local sq=grid[cellKey(x,y)]; sq.free=false
                local inv=inventory(); inv:AddItem(item)
                sq.objects={{getContainerCount=function() return 1 end,getContainerByIndex=function() return inv end}}
                return inv
            end
        ''')

    def test_route_goes_around_wall_and_furniture_without_diagonal_shortcuts(self):
        self.lua.execute('''
            wall(0,0,1,0); wall(0,1,1,1)
            grid['0:-1'].free=false
            local nodes=Nav.scan(actor,5)
            local goal=assert(nodes[Nav.key(2,0,0)])
            assert(goal.distance>2)
            Nav.plan(n,goal,'destination')
            local last=actor:getSquare()
            for _,point in ipairs(n.navPlan.path) do
                local sq=grid[cellKey(point.x,point.y)]
                assert(sq.free and not last:isBlockedTo(sq))
                assert(math.abs(last:getX()-point.x)+math.abs(last:getY()-point.y)==1)
                last=sq
            end
            local steps=Nav.step(actor,n)
            assert(steps[1].action=='Move' and steps[1].x~=2.5)
        ''')

    def test_unreachable_container_is_skipped_for_accessible_real_item(self):
        self.lua.execute('''
            local unreachable=food(701); local reachable=food(702)
            containerAt(2,0,unreachable); local inv=containerAt(-2,0,reachable)
            for _,d in ipairs({{1,0},{-1,0},{0,1},{0,-1}}) do wall(2,0,2+d[1],d[2]) end
            n.nearbyState='Looting'; n.needs.food=20
            HN.nearbyStep(actor,n)
            assert(n.nearbyTarget.itemID=='702')
            while n.navPlan and n.navPlan.path[n.navPlan.index] do
                local steps=Nav.step(actor,n)
                if steps[1] then actor.x=steps[1].x; actor.y=steps[1].y else break end
            end
            HN.nearbyStep(actor,n)
            assert(n.lootSession)
            clock=clock+20; HN.nearbyStep(actor,n)
            assert(actor.inv:contains(reachable) and not inv:contains(reachable))
            assert(not actor.inv:contains(unreachable))
        ''')

    def test_stalled_route_is_abandoned_and_temporarily_blocked(self):
        self.lua.execute('''
            local nodes=Nav.scan(actor,5); Nav.plan(n,nodes[Nav.key(4,0,0)],'loot:9')
            n.nearbyTarget={itemID='9'}
            Nav.monitor(actor,n); clock=clock+9; Nav.monitor(actor,n)
            assert(not n.navPlan and not n.nearbyTarget and Nav.blocked(n,'loot:9'))
            clock=clock+61; assert(not Nav.blocked(n,'loot:9'))
        ''')

    def test_closed_unlocked_door_is_opened_from_reachable_side(self):
        self.lua.execute('''
            local door={open=false}
            function door:IsOpen() return self.open end
            function door:isLocked() return self.locked==true end
            function door:isLockedByKey() return false end
            function door:isBarricaded() return false end
            function door:isObstructed() return false end
            function door:getModData() return {} end
            function door:ToggleDoor(who) assert(who==actor); self.open=true end
            grid['1:0'].westDoor=door; wall(0,0,1,0)
            local nodes,queue,doors=Nav.scan(actor,2)
            local frontier=assert(doors[Nav.key(1,0,0)])
            Nav.plan(n,frontier.node,'door:test',{x=1,y=0,z=0})
            Nav.step(actor,n); assert(door.open)
            door.open=false; door.locked=true
            nodes,queue,doors=Nav.scan(actor,2)
            assert(not doors[Nav.key(1,0,0)],'Do not repeatedly try locked doors')
        ''')

    def test_full_inventory_does_not_retry_container_forever(self):
        self.lua.execute('''
            local snack=food(810); local inv=containerAt(2,0,snack)
            actor.inv.full=true; n.nearbyState='Looting'
            function getScriptManager() return {FindItem=function() return nil end} end
            HN.nearbyStep(actor,n)
            assert(not n.nearbyTarget and not n.lootSession and inv:contains(snack))
            assert(not n.navPlan or not n.navPlan.id:find('loot:',1,true))
        ''')

    def test_blocked_access_after_search_does_not_fake_success(self):
        self.lua.execute('''
            local snack=food(820); local inv=containerAt(1,0,snack)
            n.nearbyState='Looting'; HN.nearbyStep(actor,n)
            assert(n.lootSession)
            wall(0,0,1,0); clock=clock+20
            local handled,actions=HN.nearbyStep(actor,n)
            assert(#actions==0 and inv:contains(snack) and not actor.inv:contains(snack))
            assert(not n.nearbyTarget and Nav.blocked(n,'loot:820'))
            for _,memory in ipairs(n.memories) do assert(memory.kind~='loot') end
        ''')

    def test_closed_door_inside_route_is_opened_on_the_way(self):
        self.lua.execute('''
            local door={open=false}
            function door:IsOpen() return self.open end
            function door:isLocked() return false end
            function door:isLockedByKey() return false end
            function door:isBarricaded() return false end
            function door:isObstructed() return false end
            function door:getModData() return {} end
            function door:ToggleDoor(who) self.open=true; walls[edgeKey(grid['0:0'],grid['1:0'])]=nil end
            for y=-6,6 do wall(0,y,1,y) end
            grid['1:0'].westDoor=door
            assert(Nav.planTo(actor,n,{x=3,y=0,z=0},'dest'))
            assert(n.navPlan.path[1].door and n.navPlan.path[1].x==1)
            local steps=Nav.step(actor,n)
            assert(door.open and #steps==0)
            steps=Nav.step(actor,n)
            assert(steps[1].action=='Move' and steps[1].x==3.5)
        ''')

    def test_oscillating_walker_marks_bad_edge_and_reroutes(self):
        self.lua.execute('''
            assert(Nav.planTo(actor,n,{x=4,y=0,z=0},'dest'))
            local wobble={0.5,0.8}
            for i=1,12 do
                actor.x=wobble[i%2+1]; Nav.step(actor,n); clock=clock+1
                if n.navBadEdges and next(n.navBadEdges) then break end
            end
            assert(Nav.badEdge(n,0,0,1,0,0),'the edge the walker could not pass is remembered')
            assert(n.navPlan and n.navPlan.repaths==1)
            local first=n.navPlan.path[1]
            assert(not (first.x==1 and first.y==0),'new route avoids the bad edge')
            local nodes=Nav.scan(actor,5,n)
            assert(nodes[Nav.key(1,0,0)].parent.x~=0 or nodes[Nav.key(1,0,0)].parent.y~=0)
        ''')

    def test_repeated_stuck_gives_up_and_side_steps(self):
        self.lua.execute('''
            assert(Nav.planTo(actor,n,{x=4,y=0,z=0},'dest'))
            local steps
            for i=1,40 do
                if not n.navPlan then break end
                steps=Nav.step(actor,n); clock=clock+1
            end
            assert(not n.navPlan and Nav.blocked(n,'dest'))
            assert(steps[1] and steps[1].action=='Move','gives up with a side-step, not by grinding')
            assert(steps[1].x<1,'side-step uses the only edge not marked bad')
        ''')

    def test_hiding_sneaks_into_closed_room_and_shuts_the_door(self):
        self.lua.execute('''
            local function room(id) local def={getIDString=function() return id end}
                return {getRoomDef=function() return def end} end
            local closet,hall=room('closet'),room('hall')
            local function roomAt(x,y)
                if x>=-4 and x<=-3 and y>=-1 and y<=0 then return closet end
                if x>=2 and x<=4 and y>=-1 and y<=1 then return hall end
            end
            for x=-6,6 do for y=-6,6 do
                grid[cellKey(x,y)].getRoom=function() return roomAt(x,y) end
            end end
            local door={open=true}
            function door:IsOpen() return self.open end
            function door:isLocked() return false end
            function door:isLockedByKey() return false end
            function door:isBarricaded() return false end
            function door:isObstructed() return false end
            function door:getModData() return {} end
            function door:ToggleDoor(who) assert(who==actor); self.open=not self.open end
            grid['-2:0'].westDoor=door
            for _,sq in ipairs({{-4,-1},{-3,-1},{-4,0},{-3,0}}) do
                for _,d in ipairs({{1,0},{-1,0},{0,1},{0,-1}}) do
                    local x,y=sq[1]+d[1],sq[2]+d[2]
                    if roomAt(x,y)~=closet and not (sq[1]==-3 and sq[2]==0 and x==-2 and y==0) then wall(sq[1],sq[2],x,y) end
                end
            end
            for _,sq in pairs(grid) do
                local own=sq.isBlockedTo
                sq.isBlockedTo=function(self,other)
                    local a,b=cellKey(self:getX(),self:getY()),cellKey(other:getX(),other:getY())
                    if not door.open and ((a=='-3:0' and b=='-2:0') or (a=='-2:0' and b=='-3:0')) then return true end
                    return own(self,other)
                end
            end
            HN.nearbyThreat={[n.id]={count=1,triggered=false,nearest=9,target=character(6,0)}}
            n.nearbyState='Hide'
            local handled,steps=HN.nearbyStep(actor,n)
            assert(handled and n.hideTarget and n.hideTarget.roomID=='r:closet','closed room beats the open hall')
            assert(n.hideTarget.enclosed and steps[1] and steps[1].walkType=='SneakWalk')
            for _=1,20 do
                if actor:getSquare():getRoom()==closet then break end
                if steps[1] and steps[1].x then actor.x=steps[1].x; actor.y=steps[1].y end
                handled,steps=HN.nearbyStep(actor,n)
            end
            assert(actor:getSquare():getRoom()==closet,'reached the hideout')
            for _=1,6 do
                handled,steps=HN.nearbyStep(actor,n)
                if steps[1] and steps[1].x then actor.x=steps[1].x; actor.y=steps[1].y end
            end
            assert(not door.open,'door closed from inside')
            handled,steps=HN.nearbyStep(actor,n)
            assert(#steps==0 and n.status=='Hiding in a closed room')
        ''')

    def test_loot_explore_avoids_rooms_already_looted(self):
        self.lua.execute('''
            local L=require 'HN/Behavior/LootMemory'
            local function room(id) local def={getIDString=function() return id end}
                return {getRoomDef=function() return def end} end
            local west,east=room('west'),room('east')
            for x=-6,6 do for y=-6,6 do
                local r=x<=-3 and west or x>=3 and east or nil
                grid[cellKey(x,y)].getRoom=function() return r end
            end end
            L.markSquare(n,grid['-5:0'],gameHour)
            Nav.explore(actor,n,{purpose='loot'})
            assert(n.navPlan and n.navPlan.goal.x>0,'looted west room is not revisited')
            n.navPlan=nil; L.markSquare(n,grid['5:0'],gameHour)
            Nav.explore(actor,n,{purpose='loot'})
            local goal=n.navPlan.goal
            local looted=L.isLooted(n,grid[cellKey(goal.x,goal.y)],gameHour)
            assert(not looted,'prefers unlooted open ground over looted rooms')
        ''')

    def test_searched_container_is_remembered_and_useful_extras_taken(self):
        self.lua.execute('''
            local L=require 'HN/Behavior/LootMemory'
            function getScriptManager() return {FindItem=function() return nil end} end
            local a,b=food(901),food(902)
            a.getActualWeight=function() return 0.2 end; b.getActualWeight=function() return 0.2 end
            local inv=containerAt(1,0,a); inv:AddItem(b)
            n.nearbyState='Looting'; n.needs.food=20
            HN.nearbyStep(actor,n); assert(n.lootSession)
            clock=clock+20; HN.nearbyStep(actor,n)
            assert(actor.inv:contains(a) and actor.inv:contains(b),'both useful items taken in one search')
            assert(L.isContainerSearched(n,grid['1:0'],0,0,gameHour))
            local c=food(903); c.getActualWeight=function() return 0.2 end; inv:AddItem(c)
            actor.inv.items={}
            gameHour=gameHour+0.1; HN.nearbyStep(actor,n)
            assert(not n.nearbyTarget or n.nearbyTarget.itemID~='903','searched container is not searched again')
        ''')

    def test_route_pays_extra_to_avoid_bushes(self):
        self.lua.execute('''
            local bush={getSprite=function() return {getName=function() return 'f_bushes_1_8' end} end}
            grid['1:0'].objects={bush}
            assert(Nav.vegetationCost(grid['1:0'])==Nav.BUSH_COST and Nav.vegetationCost(grid['1:1'])==0)
            assert(Nav.planTo(actor,n,{x=2,y=0,z=0},'dest'))
            for _,p in ipairs(n.navPlan.path) do assert(not (p.x==1 and p.y==0),'route goes around the bush') end
        ''')

    def _multi_floor(self):
        self.lua.execute('''
            IsoObjectType={stairsTN='TN',stairsMN='MN',stairsBN='BN',stairsTW='TW',stairsMW='MW',stairsBW='BW'}
            grid={}; walls={}
            function cellKey(x,y,z) return x..':'..y..':'..(z or 0) end
            function edgeKey(a,b)
                local aa=cellKey(a:getX(),a:getY(),a:getZ()); local bb=cellKey(b:getX(),b:getY(),b:getZ())
                return aa<bb and aa..'/'..bb or bb..'/'..aa
            end
            building={getDef=function() return {getX=function() return 0 end,getY=function() return 0 end} end}
            local rooms={}
            function roomAt(z) rooms[z]=rooms[z] or {getRoomDef=function() return {getIDString=function() return 'room'..z end} end}; return rooms[z] end
            for z=0,1 do for x=-6,6 do for y=-6,8 do
                local sq={x=x,y=y,z=z,objects={},free=true}
                function sq:getX() return self.x end; function sq:getY() return self.y end; function sq:getZ() return self.z end
                function sq:isFree() return self.free end
                function sq:getObjects() return list(self.objects) end
                function sq:isBlockedTo(other) return walls[edgeKey(self,other)]==true end
                function sq:isWindowTo() return false end
                function sq:getDoorTo() return nil end
                function sq:has(kind) return self.stair==kind end
                -- House interior: x in -3..3, y in -3..3 on both floors.
                local inside=math.abs(x)<=3 and math.abs(y)<=3
                function sq:getRoom() return inside and roomAt(self.z) or nil end
                function sq:getBuilding() return inside and building or nil end
                grid[cellKey(x,y,z)]=sq
            end end end
            -- Staircase on floor 0 at x=2: top y=0, bottom y=2; landing (2,-1,1); foot (2,3,0).
            grid[cellKey(2,0,0)].stair='TN'; grid[cellKey(2,1,0)].stair='MN'; grid[cellKey(2,2,0)].stair='BN'
            -- Floor 1 is an island: no way down except the stairs.
            for x=-6,6 do for y=-6,8 do if math.abs(x)>3 or math.abs(y)>3 then grid[cellKey(x,y,1)].free=false end end end
            function getCell() return {getGridSquare=function(_,x,y,z) return grid[cellKey(x,y,z)] end} end
            function actor:getZ() return self.z or 0 end
            function actor:getSquare() return grid[cellKey(math.floor(self.x),math.floor(self.y),self.z or 0)] end
        ''')

    def test_stairs_connect_floors_and_route_down(self):
        self._multi_floor()
        self.lua.execute('''
            local links=Nav.stairLinks(2,-1,1)
            assert(#links==1 and links[1].x==2 and links[1].y==3 and links[1].z==0)
            local up=Nav.stairLinks(2,3,0)
            assert(#up==1 and up[1].x==2 and up[1].y==-1 and up[1].z==1)
            actor.x=-1.5; actor.y=-1.5; actor.z=1
            assert(Nav.planTo(actor,n,{x=2,y=5,z=0},'down'))
            local stairs
            for i,p in ipairs(n.navPlan.path) do if p.stairs then stairs=i end end
            assert(stairs and n.navPlan.path[stairs].z==0)
            local landing=n.navPlan.path[stairs-1]
            assert(landing.x==2 and landing.y==-1 and landing.z==1)
            actor.x=2.5; actor.y=-0.5
            n.navPlan.index=stairs
            local steps=Nav.step(actor,n)
            assert(steps[1].action=='Move' and steps[1].z==0 and steps[1].y==3.5,'walker takes the stairs')
        ''')

    def test_exit_points_are_remembered_per_floor_and_used_to_leave(self):
        self._multi_floor()
        self.lua.execute('''
            -- Walk in: outside -> door tile (floor 0) -> stairs -> landing (floor 1).
            actor.x=0.5; actor.y=4.5; actor.z=0; Nav.track(actor,n)
            actor.y=3.5; Nav.track(actor,n)
            local door=Nav.exitFor(n,'b:0:0',0)
            assert(door and door.kind=='door' and door.next.y==4 and door.at.y==3)
            actor.x=2.5; actor.y=2.5; Nav.track(actor,n)
            actor.y=-0.5; actor.z=1; Nav.track(actor,n)
            local stairs=Nav.exitFor(n,'b:0:0',1)
            assert(stairs and stairs.kind=='stairs' and stairs.at.x==2 and stairs.at.y==-1)
            -- Leave: floor 1 first goes down the remembered stairs ...
            actor.x=-2.5; actor.y=-2.5; actor.z=1
            assert(Nav.leave(actor,n) and Nav.planExit(actor,n))
            assert(n.navPlan.purpose=='exit' and n.navPlan.goal.z==0 and n.navPlan.goal.x==2 and n.navPlan.goal.y==3)
            -- ... then floor 0 goes out through the remembered door.
            n.navPlan=nil; actor.x=2.5; actor.y=3.5; actor.z=0
            assert(Nav.planExit(actor,n))
            assert(n.navPlan.goal.x==0 and n.navPlan.goal.y==4 and n.navPlan.goal.z==0)
            actor.x=0.5; actor.y=3.5; Nav.track(actor,n); actor.y=4.5; Nav.track(actor,n)
            assert(not n.navLeaving,'leaving ends once outside')
        ''')

    def test_explore_leaves_building_when_nothing_new_is_left(self):
        self._multi_floor()
        self.lua.execute('''
            local L=require 'HN/Behavior/LootMemory'
            actor.x=-1.5; actor.y=-1.5; actor.z=1
            L.markBuilding(n,grid[cellKey(0,0,1)],gameHour)
            Nav.explore(actor,n,{purpose='loot'})
            assert(n.navLeaving and n.navPlan and n.navPlan.purpose=='exit' and n.navPlan.goal.z==0)
        ''')

    def test_proactive_supplies_and_self_care_do_not_require_orders(self):
        self.lua.execute('''
            local Rules=require 'HN/Nearby'
            n.needs.food=15; n.needs.hydration=90; n.needs.energy=90
            assert(Rules.choose(n,{suppliesLow=true,playerClose=true})=='Looting')
            assert(Rules.choose(n,{suppliesLow=true,searchCooling=true,wanderReady=true})=='Wander')
            n.nearbyState='Looting'; n.needs.food=80
            local snack=food(800); actor.inv:AddItem(snack)
            HN.step(actor)
            assert(not actor.inv:contains(snack) and n.needs.food<80)
        ''')


if __name__ == '__main__':
    unittest.main()
