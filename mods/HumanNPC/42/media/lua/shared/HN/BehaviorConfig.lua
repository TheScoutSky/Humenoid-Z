-- Behavior config aligned with docs/behavior-system/NPC-Behavior.md
local C=require 'HN/Config'
C.behavior={
 states={'Idle','Careful','Danger','Fleeing'},
 activities={'Wandering','Looting','Fighting','Conversation','Guarding','Resting','Hiding',
  'Traveling','Following','Waiting','Eating','Drinking','Healing','Sleeping','Investigating',
  'Patrolling','Trading','Thinking','Socializing','Relaxing'},
 carefulZombieRange=20,
 carefulClearSeconds=45,
 fleeClearSeconds=30,
 dangerFightThreshold=22,
 dangerFleeThreshold=38,
 -- Anti-flicker: a fleeing NPC keeps fleeing until the score drops this far below the flee thresholds,
 -- and a fight/flee decision is only backed out of after combatCommitSeconds (game seconds).
 fleeHysteresis=10,
 combatCommitSeconds=180,
 -- Sounds (§2.3.7): danger 0..10; >= soundCarefulDanger keeps Careful, >= soundAvoidDanger is never approached.
 soundCarefulDanger=3,
 soundAvoidDanger=6,
 soundMemorySeconds=120,
 investigateSeconds=60,
 -- Sight quality (§2.3): multiplies sightRange.
 nightSight=0.55,
 fogSight=0.7,
 rainSight=0.85,
 sneakTargetSight=0.6,
 panicSight=0.8,
 -- Guard area (§2.2.5).
 guardRadius=6,
 guardChase=8,
 guardWanderSeconds=25,
 -- Group sharing (§2.8).
 groupShareRange=25,
 groupAlertSeconds=90,
 -- Zombie groups (§2.7.2): medium keeps distance, large flees.
 zombieDetectRange=18,
 -- Unseen zombies behind walls only count this close (§2.3).
 zombieHearRange=4,
 -- Rising danger edges add fear at most this often, so flickering contacts cannot stack panic.
 threatenedEventHours=0.25,
 -- Hiding (§2.2.7): stay hidden until nothing was seen or heard for this long (doubled while afraid).
 hideCalmSeconds=900,
 hideSearchRadius=12,
 -- Hiding is a last resort: health ratio at or below hideHealth, or fear (-50..50) >= hideFear
 -- with at least hideMinThreats enemies and no way out (threats on 3+ sides within hideSurroundRange).
 hideHealth=0.35,
 hideFear=30,
 hideMinThreats=2,
 hideSurroundRange=10,
 zombieGroupMerge=4.5,
 zombieGroupSmall=2,
 zombieGroupMedium=3,
 zombieGroupLarge=4,
 followDistance=3.2,
 followResume=5.5,
 sightRange=18,
 sightAngle=70,
 hearRange=28,
 lastKnownFadeSeconds=90,
 stuckSeconds=12,
 tileKinds={
  downtown={chance=0.75,max=5,food=32,water=22,medical=10,buildings=18,vehicles=8,zombies=55},
  residential={chance=0.55,max=4,food=22,water=18,medical=5,buildings=12,vehicles=4,zombies=35},
  industrial={chance=0.4,max=3,food=8,water=10,medical=4,buildings=10,vehicles=6,zombies=40},
  commercial={chance=0.45,max=3,food=18,water=14,medical=6,buildings=11,vehicles=5,zombies=42},
  farm={chance=0.2,max=2,food=26,water=14,medical=2,buildings=3,vehicles=2,zombies=18},
  rural={chance=0.12,max=2,food=10,water=10,medical=1,buildings=1,vehicles=1,zombies=12},
  forest={chance=0.05,max=1,food=6,water=6,medical=1,buildings=0,vehicles=0,zombies=8},
  road={chance=0.04,max=1,food=2,water=2,medical=1,buildings=0,vehicles=3,zombies=20},
  highway={chance=0.03,max=1,food=1,water=1,medical=0,buildings=0,vehicles=4,zombies=25},
  special={chance=0.15,max=2,food=12,water=12,medical=8,buildings=4,vehicles=2,zombies=30},
  inaccessible={chance=0,max=0,food=0,water=0,medical=0,buildings=0,vehicles=0,zombies=0},
 },
}
return C
