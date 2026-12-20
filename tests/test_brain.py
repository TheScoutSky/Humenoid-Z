"""Brain, day plan, cognitive map and long routes (docs/behavior-system/NPC-Behavior.md §2.10, §2.11)."""
import json
import unittest
import test_navigation
import test_singleplayer as fixtures
from bridge.service import (PLAN_GOALS, discard_unverified_social_changes, generation_json,
                            validate_plan_response, validate_request, validate_response)
from test_bridge import request


class BrainTests(unittest.TestCase):
    def setUp(self):
        fixtures.CoreTests.setUp(self)
        self.lua.execute('''
            Brain=require 'HN/Behavior/Brain'; DayPlan=require 'HN/Behavior/DayPlan'
            n.traits={courage=0,discipline=0,greed=0,risk=0,adaptability=0,sociability=0,aggression=0,loyalty=0}
            stocked={food=6,water=3,bandages=3,melee=1}
            function fresh(food,pain,energy,sadness)
                n.brain=nil; n.dayPlan=nil
                n.needs.food=food; n.needs.pain=pain; n.needs.energy=energy; n.emotions.sadness=sadness
            end
        ''')

    def test_needs_and_day_form_weigh_the_intention(self):
        self.lua.execute('''
            -- Rough day, but starving with nothing to eat: food wins anyway.
            fresh(90,70,30,50)
            local i=Brain.decide(n,{hour=10,hourOfDay=10,supplies={food=0,water=3,bandages=3,melee=1},wanderReady=true})
            assert(i.id=='ForageFood' and i.urgent and i.thought:find('anyway'),i.id)
            assert(n.dayPlan.goals[1].id=='food' and n.dayPlan.goals[1].mandatory)
            -- Fed but the stock is low: not urgent, the day plan focuses on stocking up.
            fresh(10,0,100,0)
            i=Brain.decide(n,{hour=30,hourOfDay=9,supplies={food=0.5,water=3,bandages=3,melee=1},wanderReady=true})
            assert(i.id=='ForageFood' and not i.urgent and n.dayPlan.focus=='food',i.id)
            assert(Brain.eatThreshold(n)==65,'a small stock is rationed')
            -- Needs met but hurting and sad: a quiet day with a small budget.
            fresh(10,70,30,50)
            i=Brain.decide(n,{hour=55,hourOfDay=10,supplies=stocked,wanderReady=true})
            assert(i.id=='Rest' and n.brain.form<0.55 and n.dayPlan.budget<=2,i.id)
            assert(DayPlan.goal(n.dayPlan,'rest').status=='pending')
            -- Late and tired: sleep.
            fresh(10,0,50,0)
            i=Brain.decide(n,{hour=80,hourOfDay=23,supplies=stocked,wanderReady=true})
            assert(i.id=='Sleep' and n.restMode=='sleep',i.id)
        ''')

    def test_day_plan_llm_order_budget_and_player_advice(self):
        self.lua.execute('''
            local c={foodDays=0.1,waterDays=3,target=2,foodStock=1,waterStock=0,hunger=0.2,thirst=0,
                injury=0,bleeding=0,bandages=3,medStock=0,armed=false,form=0.8,formLabel='good',
                loneliness=0.5,hourOfDay=8}
            local plan=DayPlan.build(n,c,8)
            assert(plan.goals[1].id=='food' and plan.goals[1].mandatory and plan.budget==6)
            assert(not DayPlan.applyLLM(n,{order={'explore','explore'}},9),'duplicates')
            assert(not DayPlan.applyLLM(n,{order={'medicine'}},9),'not a candidate')
            assert(not DayPlan.applyLLM(n,{order={}},9),'empty')
            assert(DayPlan.applyLLM(n,{order={'company'},thought='Need people\\ntoday.'},9))
            -- Survival stays first; goals the model left out are skipped even within budget.
            assert(plan.goals[1].id=='food' and plan.goals[2].id=='company' and plan.source=='llm')
            assert(DayPlan.goal(plan,'explore').status=='skipped' and DayPlan.goal(plan,'weapon').status=='skipped')
            assert(plan.thought=='Need people today.')
            assert(select(2,DayPlan.advise(n,'explore',0,10))=='distrust')
            assert(DayPlan.advise(n,'explore',20,10))
            assert(plan.goals[2].id=='explore' and plan.goals[2].status=='pending' and plan.goals[2].advised)
        ''')

    def test_finished_player_order_frees_the_main_slot(self):
        self.lua.execute('''
            local B=require 'HN/Behavior'
            B.boot(n)
            n.queue={{id=7,type='wait',status='running',player_id='p1',target={x=1,y=1,z=0}}}
            assert(B.Tasks.fromLegacyQueue(n).type=='Waiting')
            n.queue={}
            assert(B.Tasks.fromLegacyQueue(n)==nil and n.behavior.mainTask==nil)
        ''')

    def test_plan_advice_needs_a_verbatim_quote(self):
        self.lua.execute('''
            ctx.text='Find water first, the tap is dry.'
            local s={dialogue='Okay.',replace=false,emotion_events={},relationship={delta=0,evidence=''},tasks={}}
            assert(Core.validate(n,s,ctx).planAdvice==nil,'older responses stay valid')
            s.plan_advice={goal='water',evidence='Find water first'}
            assert(Core.validate(n,s,ctx).planAdvice=='water')
            s.plan_advice={goal='water',evidence='invented'}
            assert(Core.validate(n,s,ctx).planAdvice==nil)
            s.plan_advice={goal='water'}
            assert(Core.validate(n,s,ctx)==nil)
        ''')

    def test_plan_goals_and_plan_mode_match_the_bridge(self):
        goals = self.lua.eval("require('HN/Behavior/DayPlan').GOALS")
        self.assertEqual(tuple(goals[i] for i in range(1, len(goals) + 1)), PLAN_GOALS)
        plan = {'candidates': [{'id': 'water', 'why': 'water for 0.2 days', 'mandatory': True},
                               {'id': 'explore', 'why': 'curious', 'mandatory': False}], 'form': 'poor'}
        req = {'version': 1, 'request_id': 'r_plan_1', 'created': 1000, 'npc_id': 'npc-1',
               'player_id': 'p1', 'mode': 'plan', 'plan': plan}
        validate_request(req, 1000)
        with self.assertRaises(ValueError):
            validate_request(dict(req, plan={'form': 'poor'}), 1000)
        with self.assertRaises(ValueError):
            validate_request(dict(req, plan=dict(plan, why='x' * 2600)), 1000)
        envelope = {'candidates': [{'finishReason': 'STOP', 'content': {'parts': [
            {'text': json.dumps({'order': ['explore'], 'thought': 'Just  a look\naround.'})}]}}]}
        self.assertEqual(validate_plan_response(generation_json(envelope), req),
                         {'order': ['explore'], 'thought': 'Just a look around.'})
        for order in (['explore', 'explore'], ['food'], [], [['x']]):
            with self.assertRaises(ValueError):
                validate_plan_response({'order': order, 'thought': ''}, req)
        dialogue = request()
        dialogue['text'] = 'Find water first, please.'
        data = {'dialogue': 'Alright.', 'replace': False, 'emotion_events': [],
                'relationship': {'delta': 0, 'evidence': ''}, 'tasks': [],
                'plan_advice': {'goal': 'water', 'evidence': 'Find water first'}}
        self.assertEqual(validate_response(data, dialogue), data)
        invented = dict(data, plan_advice={'goal': 'water', 'evidence': 'invented words'})
        self.assertEqual(discard_unverified_social_changes(invented, dialogue)['plan_advice'],
                         {'goal': 'none', 'evidence': ''})
        with self.assertRaises(ValueError):
            validate_response(dict(data, plan_advice={'goal': 'build', 'evidence': 'Find water first'}), dialogue)


class RouteTests(unittest.TestCase):
    def setUp(self):
        test_navigation.NavigationTests.setUp(self)
        self.lua.execute('''
            Places=require 'HN/Behavior/Places'
            function getScriptManager() return {FindItem=function() return nil end} end
            for x=-30,30 do for y=-30,30 do
                if not grid[cellKey(x,y)] then
                    local sq=square(x,y); sq.objects={}; sq.free=true
                    function sq:isFree() return self.free end
                    function sq:getObjects() return list(self.objects) end
                    function sq:isBlockedTo(other) return walls[edgeKey(self,other)]==true end
                    function sq:getRoom() return nil end
                    function sq:getDoor(north) return nil end
                    grid[cellKey(x,y)]=sq
                end
            end end
            function now() return getGameTime():getWorldAgeHours() end
        ''')

    def test_long_route_detours_around_danger_and_falls_back_to_partial(self):
        self.lua.execute('''
            local plan=assert(Nav.planTo(actor,n,{x=25,y=0,z=0},'far',{}))
            local last=plan.path[#plan.path]
            assert(plan.route and not plan.partial and last.x==25 and last.y==0)
            Places.note(n,'danger',12,0,0,now(),8)
            plan=assert(Nav.planTo(actor,n,{x=25,y=0,z=0},'far',{}))
            local closest=99
            for _,p in ipairs(plan.path) do closest=math.min(closest,math.sqrt((p.x-12)^2+p.y^2)) end
            assert(closest>=5,'route keeps away from the pack: '..closest)
            for _,d in ipairs({{1,0},{-1,0},{0,1},{0,-1}}) do grid[cellKey(25+d[1],d[2])].free=false end
            plan=assert(Nav.planTo(actor,n,{x=25,y=0,z=0},'walled',{nearest=true}))
            last=plan.path[#plan.path]
            assert(plan.partial and math.abs(last.x-25)+math.abs(last.y)<=4)
        ''')

    def test_travel_and_looting_head_for_a_remembered_place(self):
        self.lua.execute('''
            local status,steps
            for i=1,200 do
                steps,status=Nav.travel(actor,n,{x=20,y=5,z=0},'trip',{stop=1})
                if status~='moving' then break end
                if steps[1] then actor.x=steps[1].x; actor.y=steps[1].y end
            end
            assert(status=='arrived',status)
            actor.x=0.5; actor.y=0.5; n.navPlan=nil
            Places.note(n,'food',22,0,0,now())
            n.nearbyState='Looting'; n.lootFocus='food'; n.needs.food=60
            HN.nearbyStep(actor,n)
            assert(n.navPlan and n.navPlan.id=='place:22:0:0' and n.navPlan.route,n.navPlan and n.navPlan.id)
        ''')
