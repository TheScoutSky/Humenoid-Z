local C = {
    initial = {happiness=5, sadness=0, loneliness=5, anger=0, fear=0, safety=0},
    baseline = {happiness=0, sadness=0, loneliness=0, anger=0, fear=0, safety=0},
    decayHours = 1, conversationSeconds = 2, timeoutSeconds = 25,
    maxNPCs = 8, maxQueue = 12, maxTasksPerTurn = 6,
    lonelinessHours = 2, initiationHours = 3, socialHours = 1,
    movementTimeoutSeconds = 28, maxRetries = 2,
    -- Concept default population profile (18+ only for Version 1).
    ageBands={{18,25,25},{26,35,30},{36,45,22},{46,55,15},{56,75,8}},
    tileSize=128, simulationRadius=80, tileTickHours=1/12,
    populationRadiusTiles=3, maximumAbstractNPCs=64,
    memoryLimit=64,
    maxDialogueChars=180,
    followStopDistance=3.2,
    followResumeDistance=5.5,
    lootScanRadius=7,
    wanderHours=0.1,
    -- Runtime toggles (overridden by Mod Options / ingame settings).
    debugMode=false,
    ignoreMode=false,
}
return C
