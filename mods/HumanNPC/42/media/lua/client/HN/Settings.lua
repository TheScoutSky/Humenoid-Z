-- Persisted settings + Mod Options. File-backed so toggles work even before ModData exists.
if isClient() or isServer() then return end
-- Load the built-in API explicitly; alphabetical mod loading is not a dependency.
pcall(require,'PZAPI/ModOptions')
local Config=require 'HN/Config'
local S={id='HumanNPC',file='HumanNPC_Settings.ini'}

local function truthy(value)
    if value==true or value=='true' or value=='1' then return true end
    return false
end

function S.loadFile()
    local reader=getFileReader and getFileReader(S.file,true)
    if not reader then return end
    while true do
        local line=reader:readLine()
        if not line then break end
        local key,value=line:match('^([%w_]+)%s*=%s*(%S+)')
        if key=='debugMode' then Config.debugMode=truthy(value)
        elseif key=='ignoreMode' then Config.ignoreMode=truthy(value) end
    end
    reader:close()
end

function S.saveFile()
    if not getFileWriter then return end
    local writer=getFileWriter(S.file,true,false)
    if not writer then return end
    writer:write('debugMode='..tostring(Config.debugMode==true)..'\r\n')
    writer:write('ignoreMode='..tostring(Config.ignoreMode==true)..'\r\n')
    writer:close()
end

local function syncModOption(id,value)
    local options=PZAPI and PZAPI.ModOptions and PZAPI.ModOptions:getOptions(S.id)
    if not options then return end
    local opt=options:getOption(id)
    if opt and opt.setValue then opt:setValue(value==true) end
end

local function changed()
    if HN and HN.refreshIgnore then HN.refreshIgnore() end
    if HN and HN.panel and HN.panel:isVisible() and HN.panel.debug~=S.debug() then
        local panel=HN.panel; local text=panel.entry:getText()
        HN.open(panel.npc); HN.panel.entry:setText(text)
    end
end

function S.apply(options)
    options=options or (PZAPI and PZAPI.ModOptions and PZAPI.ModOptions:getOptions(S.id))
    if options then
        local debugOpt=options:getOption('debugMode')
        local ignoreOpt=options:getOption('ignoreMode')
        if debugOpt and debugOpt.getValue then Config.debugMode=debugOpt:getValue() and true or false end
        if ignoreOpt and ignoreOpt.getValue then Config.ignoreMode=ignoreOpt:getValue() and true or false end
    end
    S.saveFile()
    changed()
end

function S.debug()
    return Config.debugMode==true
end

function S.ignore()
    return Config.ignoreMode==true
end

function S.set(id,value)
    if id~='debugMode' and id~='ignoreMode' then return end
    Config[id]=value and true or false
    syncModOption(id,Config[id])
    changed()
    S.saveFile()
    if PZAPI and PZAPI.ModOptions and PZAPI.ModOptions.save then pcall(function() PZAPI.ModOptions:save() end) end
end

function S.toggle(id)
    if id~='debugMode' and id~='ignoreMode' then return Config[id]==true end
    S.set(id,not Config[id])
    return Config[id]==true
end

S.loadFile()

if PZAPI and PZAPI.ModOptions and PZAPI.ModOptions.create then
    local options=PZAPI.ModOptions:create(S.id,'Human Survivors')
    options:addDescription('Human Survivors NPC settings. Also available via right-click → Human NPC: Settings.')
    options:addTickBox('debugMode','Debug Mode',Config.debugMode==true,
        'Show NPC stats, direct command buttons, spawn helpers and debug context actions.')
    options:addTickBox('ignoreMode','Ignore Mode',Config.ignoreMode==true,
        'NPCs treat you as invisible for proximity and social reactions.')
    function options:apply()
        S.apply(self)
    end
end

return S
