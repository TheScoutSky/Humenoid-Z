-- Threat assessment delegates to Behavior Danger (§2.4 / §2.7).
local Danger=require 'HN/Behavior/Danger'
local T={}
function T.assess(n,observation)
 return Danger.assess(n,observation)
end
return T
