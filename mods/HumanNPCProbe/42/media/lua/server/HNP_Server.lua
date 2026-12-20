if not isServer() then return end

local serial = 0
local lastRun = 0
local latest = nil
local function command(module, name, player, args)
    if module ~= "HumanNPCProbe" or not player then return end
    if name == "status" then
        if latest then sendServerCommand(player, "HumanNPCProbe", "result", latest) end
        return
    end
    if name ~= "probe" then return end
    local role = player:getRole()
    if not role or not role:hasCapability(Capability.AddItem) then return end
    local now = getTimestampMs()
    if now - lastRun < 10000 then return end
    lastRun = now
    -- Never trust client coordinates, actor IDs, or claimed probe results.
    local square = player:getSquare()
    if not square then return end
    local actor = nil
    local ok, outcome = pcall(function()
        local desc = SurvivorFactory.CreateSurvivor()
        actor = IsoSurvivor.new(desc, getCell(), square:getX(), square:getY(), square:getZ())
        -- Gate world insertion on the engine's required visual API.
        -- This fails in the inspected 42.20.4 jar.
        local visual = actor:getVisual()
        if not visual then error("Native survivor has no visual") end
        return "Visual API passed; replication is still UNVERIFIED."
    end)
    if actor then
        pcall(function() actor:removeFromWorld() end)
        pcall(function() actor:removeFromSquare() end)
        pcall(function() actor:Despawn() end)
    end
    serial = serial + 1
    latest = {
        serial = serial,
        version = getCore():getVersionNumber(),
        visualPassed = ok,
        detail = ok and outcome or "Native survivor construction/visual FAILED; see server log.",
        replicatedActor = false,
    }
    print("[HumanNPCProbe] #" .. serial .. " " .. tostring(outcome))
    sendServerCommand("HumanNPCProbe", "result", latest)
end
Events.OnClientCommand.Add(command)
print("[HumanNPCProbe] Dedicated-server command handler registered")
