-- Public Behavior facade.
local Real=require 'HN/Behavior/Real'
local TileSim=require 'HN/Behavior/TileSim'
local States=require 'HN/Behavior/States'
local Tasks=require 'HN/Behavior/Tasks'
local Danger=require 'HN/Behavior/Danger'
local Perception=require 'HN/Behavior/Perception'
local Needs=require 'HN/Behavior/Needs'
local Activities=require 'HN/Behavior/Activities'
require 'HN/BehaviorConfig'
local Behavior={
 Real=Real,TileSim=TileSim,States=States,Tasks=Tasks,Danger=Danger,
 Perception=Perception,Needs=Needs,Activities=Activities,
 LootMemory=require 'HN/Behavior/LootMemory',
 Thinking=require 'HN/Behavior/Thinking',
 Group=require 'HN/Behavior/Group',
 Brain=require 'HN/Behavior/Brain',
 DayPlan=require 'HN/Behavior/DayPlan',
 Places=require 'HN/Behavior/Places',
}
function Behavior.boot(n) return Real.ensure(n) end
function Behavior.choose(n,o) return Real.choose(n,o) end
function Behavior.evaluate(n,observation,hour) return Real.evaluate(n,observation,hour) end
return Behavior
