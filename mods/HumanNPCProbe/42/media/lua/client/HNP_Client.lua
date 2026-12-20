if not isClient() then return end

local function request(player, command)
    sendClientCommand(player, "HumanNPCProbe", command, {})
end
local function context(playerIndex, menu, objects, test)
    if test then return end
    local player = getSpecificPlayer(playerIndex)
    if not player then return end
    menu:addOption("NPC probe: show latest server result", player, request, "status")
    local role = player:getRole()
    if role and role:hasCapability(Capability.AddItem) then
        menu:addOption("NPC probe: test native survivor (no persistent spawn)", player, request, "probe")
    end
end
local function result(module, command, args)
    if module ~= "HumanNPCProbe" or command ~= "result" then return end
    local message = "NPC probe #" .. tostring(args.serial) .. ": " .. tostring(args.detail)
        .. " Command sync only; replicated NPC: NO."
    print("[HumanNPCProbe] " .. message)
    local player = getPlayer()
    if player then player:Say(message) end
end
Events.OnFillWorldObjectContextMenu.Add(context)
Events.OnServerCommand.Add(result)
