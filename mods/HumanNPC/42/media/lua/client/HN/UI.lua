if isClient() or isServer() then return end
require 'ISUI/ISPanel'
require 'ISUI/ISButton'
require 'ISUI/ISTextEntryBox'
require 'ISUI/ISTickBox'
require 'HN/Runtime'
local Core=require 'HN/Core'
local Memory=require 'HN/Memory'
local Config=require 'HN/Config'
local Settings=require 'HN/Settings'
local TileDebug=require 'HN/TileDebug'
local World=require 'HN/World'
local Panel=ISPanel:derive('HumanNPCConversation')
local SettingsPanel=ISPanel:derive('HumanNPCSettings')
local TilePanel=ISPanel:derive('HumanNPCTileSim')
local function short(s,n) s=tostring(s or ''):gsub('[\r\n\t]',' '); return #s>n and s:sub(1,n-3)..'...' or s end
local function debugOn() return Settings.debug() end

function SettingsPanel:initialise()
    ISPanel.initialise(self)
    self.moveWithMouse=true
    self.ticks=ISTickBox:new(20,70,self.width-40,60,'',self,SettingsPanel.onTick)
    self.ticks:initialise(); self.ticks:instantiate()
    self.ticks:addOption('Debug Mode')
    self.ticks:addOption('Ignore Mode')
    self.ticks:setSelected(1,Settings.debug())
    self.ticks:setSelected(2,Settings.ignore())
    self:addChild(self.ticks)
    local close=ISButton:new(20,self.height-46,100,28,'Close',self,function() self:removeFromUIManager() end)
    close:initialise(); close:instantiate(); self:addChild(close)
end
function SettingsPanel:onTick(index,selected)
    if index==1 then Settings.set('debugMode',selected)
    elseif index==2 then Settings.set('ignoreMode',selected) end
    if HN and HN.notify then
        HN.notify('Debug '..(Settings.debug() and 'ON' or 'OFF')..' | Ignore '..(Settings.ignore() and 'ON' or 'OFF'))
    end
end
function SettingsPanel:prerender()
    ISPanel.prerender(self)
    self.ticks:setSelected(1,Settings.debug())
    self.ticks:setSelected(2,Settings.ignore())
    self:drawText('Human Survivors — Settings',16,12,1,1,1,1,UIFont.Medium)
    self:drawText('Debug: spawn / delete, stats and commands. Off: text chat only.',16,40,0.75,0.8,0.85,1,UIFont.Small)
end
function HN.openSettings()
    if HN.settingsPanel then HN.settingsPanel:removeFromUIManager() end
    local panel=SettingsPanel:new(80,80,560,210)
    panel:initialise(); panel:addToUIManager(); HN.settingsPanel=panel
end

function Panel:initialise()
    ISPanel.initialise(self)
    self.moveWithMouse=true
    self.debug=debugOn()
    self.entry=ISTextEntryBox:new('',16,self.debug and 490 or 220,self.width-32,self.debug and 60 or 70)
    self.entry:initialise(); self.entry:instantiate(); self.entry:setMultipleLine(true); self.entry:setMaxLines(3)
    self:addChild(self.entry)
    local y=self.debug and 564 or 300
    local function button(label,x,width,fn)
        local b=ISButton:new(x,y,width,26,label,self,fn); b:initialise(); b:instantiate(); self:addChild(b)
    end
    button('Send',16,72,function() HN.converse(self.npc,self.entry:getText()); self.entry:setText('') end)
    button('Close',94,80,function() self:removeFromUIManager() end)
    button('Settings',180,90,function() HN.openSettings() end)
    if self.debug then
        button('Follow',276,72,function() HN.debugDirect(self.npc,'follow') end)
        button('Stay here',354,85,function() HN.debugDirect(self.npc,'wait') end)
        button('Cancel task',445,100,function() HN.debugDirect(self.npc,'cancel') end)
        button('Give bandage',551,106,function() if debugOn() then HN.give(self.npc) end end)
        button('Profile',663,74,function() self.profileView=not self.profileView end)
        local function action(label,x,kind)
            local b=ISButton:new(x,600,116,26,label,self,function() HN.debugDirect(self.npc,kind) end)
            b:initialise(); b:instantiate(); self:addChild(b)
        end
        action('Guard here',16,'guard'); action('Rest (1 hour)',138,'rest'); action('Patrol A / B',260,'patrol')
        local b=ISButton:new(382,600,140,26,'Memories',self,function() self.memoryView=not self.memoryView end)
        b:initialise(); b:instantiate(); self:addChild(b)
        local group=ISButton:new(530,600,116,26,'Invite group',self,function() if debugOn() then HN.inviteGroup(self.npc) end end)
        group:initialise(); group:instantiate(); self:addChild(group)
        local relations=ISButton:new(650,600,112,26,'Relations',self,function() self.relationshipView=not self.relationshipView end)
        relations:initialise(); relations:instantiate(); self:addChild(relations)
        local inv=ISButton:new(650,454,112,26,'Inventory',self,function() self.inventoryView=not self.inventoryView end)
        inv:initialise(); inv:instantiate(); self:addChild(inv)
    end
end
function Panel:prerender()
    ISPanel.prerender(self)
    local n=self.npc
    local mood=Core.mood(n)
    self:drawText(n.name..' — '..mood,16,12,1,1,1,1,UIFont.Medium)
    local y=42
    if self.debug then
        local b=n.behavior
        local stateLine=b and (tostring(b.state or '?')..' / '..tostring(b.activity or '?'))
            or tostring(n.nearbyState or 'Idle')
        self:drawText('State: '..stateLine..' | Task: '..short(n.status,48)
            ..' | Queue: '..#n.queue..' | Mode: '..(n.mode or 'full'),16,y,0.8,0.9,1,1,UIFont.Small); y=y+22
        local pid=HN.playerID()
        self:drawText(n.profile.age..' years | Former '..n.profile.jobName..' | '..n.profile.family,16,y,0.8,0.9,1,1,UIFont.Small); y=y+22
        self:drawText('Moral '..n.moral..'/100 | Trust '..Core.getTrust(n,pid)..' | Relationship '..(n.relationships[pid] or 0),16,y,1,0.8,0.3,1,UIFont.Small); y=y+22
        self:drawText('Long-term: wellbeing '..n.longTerm.wellbeing..' | Grief '..n.longTerm.grief..' | Hunger '..math.floor(n.needs.food)..'/100',16,y,1,0.8,0.3,1,UIFont.Small); y=y+22
        self:drawText('Hydration '..math.floor(n.needs.hydration)..' | Energy '..math.floor(n.needs.energy)..' | Group '..tostring(n.groupID or 'none'),16,y,0.8,0.9,1,1,UIFont.Small); y=y+22
        local brain=n.brain
        if brain and brain.intention then
            local goals={}
            for _,g in ipairs(n.dayPlan and n.dayPlan.goals or {}) do
                goals[#goals+1]=g.id..(g.status=='done' and '+' or g.status=='pending' and '' or '-')
            end
            self:drawText(short('Mind: '..tostring(brain.formLabel)..' | '..brain.intention.id..(brain.intention.urgent and '!' or '')
                ..' | Plan: '..table.concat(goals,' '),100),16,y,0.6,1,0.6,1,UIFont.Small); y=y+22
        end
        if self.profileView then
            self:drawText('Appearance: '..tostring(n.appearance.gender or '?')..' | Skin '..tostring(n.appearance.skinTone or '?')
                ..' | Hair '..tostring(n.appearance.hairColor or '?')..' / '..tostring(n.appearance.hairStyle or '?'),
                16,y,0.8,0.9,1,1,UIFont.Small); y=y+20
            local parts={}; for _,k in ipairs(Core.names) do parts[#parts+1]=k..'='..n.emotions[k] end
            self:drawText(table.concat(parts,'  '),16,y,1,0.8,0.3,1,UIFont.Small); y=y+20
            local skills={}; for _,k in ipairs({'strength','endurance','medical','scouting','technical','combat','social'}) do skills[#skills+1]=k..' '..n.profile.skills[k] end
            self:drawText(table.concat(skills,' | '),16,y,0.8,0.9,1,1,UIFont.Small); y=y+22
            self:drawText('UUID '..n.uuid..' | State '..(n.abstract and n.abstract.state or n.status),16,y,0.8,0.9,1,1,UIFont.Small); y=y+22
        end
    else
        self:drawText(tostring(n.profile.age)..' · '..tostring(n.profile.jobName),16,y,0.75,0.8,0.85,1,UIFont.Small); y=y+22
    end
    local latest=n.history[#n.history]
    if latest then self:drawText('You: '..short(latest.player,self.debug and 91 or 70),16,y,0.75,0.8,0.85,1,UIFont.Small); y=y+22 end
    local text=(self.profileView and self.debug and n.profile.background or n.lastDialogue or 'Say something.')
    if self.debug and self.memoryView then
        local lines={}; for _,m in ipairs(Memory.context(n,getGameTime():getWorldAgeHours(),HN.playerID())) do
            lines[#lines+1]='['..m.importance..'/10] '..short(m.text,170)
        end
        text=#lines>0 and table.concat(lines,' / ') or 'No lasting memories yet.'
    end
    if self.debug and self.relationshipView then
        local lines={}; local pid=HN.playerID()
        for id,relation in pairs(n.relationProfiles or {}) do
            local fact=n.knownFacts and n.knownFacts[id]
            local label=(fact and fact.name) or (id==pid and 'Player') or tostring(id)
            lines[#lines+1]=label..': trust '..tostring(relation.trust or 0)
                ..', affinity '..tostring(relation.affinity or 0)..', respect '..tostring(relation.respect or 0)
                ..', fear '..tostring(relation.fear or 0)..', debt '..tostring(relation.debt or 0)
                ..', familiarity '..tostring(relation.familiarity or 0)
        end
        table.sort(lines)
        text=#lines>0 and table.concat(lines,' / ') or 'No one encountered yet.'
    end
    if self.debug and self.inventoryView then
        local lines={}
        local actor=HN.actors[n.id]
        if actor then
            local items=actor:getInventory():getItems()
            for i=0,items:size()-1 do
                local item=items:get(i)
                lines[#lines+1]=item:getDisplayName()..(actor:isEquipped(item) and ' (equipped)' or '')
            end
        end
        table.sort(lines)
        text=#lines>0 and table.concat(lines,' / ') or 'No carried items.'
    end
    text=text:gsub('[\r\n\t]',' ')
    local maxY=self.debug and 380 or 200
    while #text>0 and y<maxY do
        local count=math.min(98,#text)
        while count>1 and getTextManager():MeasureStringX(UIFont.Small,text:sub(1,count))>self.width-36 do count=count-1 end
        local line=text:sub(1,count); text=text:sub(count+1)
        self:drawText(line,16,y,1,1,1,1,UIFont.Small); y=y+20
    end
    if self.debug then
        self:drawText('Tasks: follow, wait, fetch, move, guard, patrol, pickup, deliver, rest, cancel.',16,394,0.7,0.8,0.85,1,UIFont.Small)
        local labels={}
        if HN.data then for token,spec in pairs(HN.data.permissions) do labels[#labels+1]=spec.label..' ['..token..']' end end
        self:drawText('Marked: '..short(table.concat(labels,', '),98),16,416,0.7,0.8,0.85,1,UIFont.Small)
        self:drawText('Right-click: mark pointA / pointB. Supplies: drop food or a clean bandage nearby.',16,438,0.7,0.8,0.85,1,UIFont.Small)
        self:drawText(short(HN.notice or 'Debug Mode on. Direct buttons available.',100),16,462,1,0.8,0.5,1,UIFont.Small)
    else
        self:drawText(short(HN.notice or 'Type naturally. Keep it short.',90),16,maxY+8,1,0.8,0.5,1,UIFont.Small)
    end
end
function HN.open(n)
    if HN.panel then HN.panel:removeFromUIManager() end
    local debug=debugOn()
    local panel=Panel:new(40,30,debug and 780 or 520,debug and 642 or 360); panel.npc=n
    panel:initialise(); panel:addToUIManager(); HN.panel=panel
end
-- Debug tile simulation viewer: map of tiles around the player, tile/NPC details and the TileSim event log.
TilePanel.CELL=46
TilePanel.RADIUS=4
TilePanel.GRID_X=16
TilePanel.GRID_Y=64
TilePanel.RIGHT_X=448
TilePanel.NPC_Y=160
TilePanel.ROW=18
local function worldNow() return getGameTime():getWorldAgeHours() end
function TilePanel:playerTile()
    local p=getSpecificPlayer(0)
    if not p then return 0,0 end
    return World.coordinates(p:getX(),p:getY())
end
function TilePanel:initialise()
    ISPanel.initialise(self)
    self.moveWithMouse=true
    self.cx,self.cy=self:playerTile()
    self.selected=World.id(self.cx,self.cy)
    self.eventScope='tile'
    self.npcRows={}
    local y=TilePanel.GRID_Y+TilePanel.CELL*(TilePanel.RADIUS*2+1)+8
    local function button(label,x,width,fn)
        local b=ISButton:new(x,y,width,24,label,self,fn); b:initialise(); b:instantiate(); self:addChild(b)
        return b
    end
    button('<',16,28,function() self.cx=self.cx-1 end)
    button('>',48,28,function() self.cx=self.cx+1 end)
    button('^',80,28,function() self.cy=self.cy-1 end)
    button('v',112,28,function() self.cy=self.cy+1 end)
    button('Center',144,64,function() self.cx,self.cy=self:playerTile(); self.selected=World.id(self.cx,self.cy) end)
    button('+1h sim',212,70,function() self:fastForward(1) end)
    button('+6h sim',286,70,function() self:fastForward(6) end)
    self.scopeButton=button('Events: tile',360,94,function() self:cycleScope() end)
    button('Close',self.width-96,80,function() self:removeFromUIManager(); HN.tilePanel=nil end)
end
function TilePanel:fastForward(hours)
    if not debugOn() or not HN.data or not HN.data.world then return end
    local changed=TileDebug.fastForward(HN.data.world,HN.data.npcs,hours,worldNow())
    HN.notify('Tile simulation advanced '..hours..'h ('..changed..' NPCs stepped).')
end
function TilePanel:cycleScope()
    local order={tile='npc',npc='all',all='tile'}
    self.eventScope=order[self.eventScope] or 'tile'
    if self.eventScope=='npc' and not self.selectedNPC then self.eventScope='all' end
    self.scopeButton.title='Events: '..self.eventScope
end
-- Returns true when the click selected a tile or an NPC row.
function TilePanel:select(x,y)
    local cell,span=TilePanel.CELL,TilePanel.RADIUS*2+1
    local gx,gy=x-TilePanel.GRID_X,y-TilePanel.GRID_Y
    if gx>=0 and gy>=0 and gx<cell*span and gy<cell*span then
        local tx=self.cx-TilePanel.RADIUS+math.floor(gx/cell)
        local ty=self.cy-TilePanel.RADIUS+math.floor(gy/cell)
        self.selected=World.id(tx,ty); self.selectedNPC=nil
        return true
    end
    for _,row in ipairs(self.npcRows or {}) do
        if x>=TilePanel.RIGHT_X and y>=row.y and y<row.y+TilePanel.ROW then
            self.selectedNPC=row.uuid
            return true
        end
    end
    return false
end
function TilePanel:onMouseDown(x,y)
    if self:select(x,y) then return true end
    return ISPanel.onMouseDown(self,x,y)
end
function TilePanel:drawGrid(world,npcs)
    local cell=TilePanel.CELL
    local grid=TileDebug.grid(world,npcs,self.cx,self.cy,TilePanel.RADIUS,world.playerTileID)
    for row,cells in ipairs(grid) do
        for col,c in ipairs(cells) do
            local x=TilePanel.GRID_X+(col-1)*cell; local y=TilePanel.GRID_Y+(row-1)*cell
            if c.known then
                local r,g,b=TileDebug.dangerColor(c.danger)
                self:drawRect(x+1,y+1,cell-2,cell-2,0.55,r,g,b)
            else
                self:drawRect(x+1,y+1,cell-2,cell-2,0.25,0.3,0.3,0.3)
            end
            if c.realSim then self:drawRectBorder(x+1,y+1,cell-2,cell-2,0.9,0.3,0.9,1) end
            if c.isPlayer then self:drawRectBorder(x+2,y+2,cell-4,cell-4,1,1,1,0.2) end
            if c.id==self.selected then self:drawRectBorder(x,y,cell,cell,1,1,1,1) end
            self:drawTextCentre(c.short,x+cell/2,y+4,1,1,1,1,UIFont.Small)
            local mark=(c.npcs>0 and tostring(c.npcs) or '')..(c.groups>0 and 'g' or '')..(c.dead>0 and 'x' or '')
            if mark~='' then self:drawTextCentre(mark,x+cell/2,y+24,1,1,0.6,1,UIFont.Small) end
        end
    end
end
function TilePanel:drawDetails(world,npcs)
    local x,y=TilePanel.RIGHT_X,TilePanel.GRID_Y
    local width=math.floor((self.width-x-16)/7)
    for _,line in ipairs(TileDebug.tileLines(world,npcs,self.selected)) do
        self:drawText(short(line,width),x,y,0.85,0.9,1,1,UIFont.Small); y=y+20
    end
    y=TilePanel.NPC_Y
    local list=TileDebug.npcsInTile(world,npcs,self.selected)
    self:drawText('NPCs in tile ('..#list..') - click for details',x,y,1,0.8,0.4,1,UIFont.Small); y=y+20
    self.npcRows={}
    local chosen
    for i,n in ipairs(list) do
        if i>8 then self:drawText('... '..(#list-8)..' more',x,y,0.7,0.7,0.7,1,UIFont.Small); y=y+TilePanel.ROW; break end
        local active=n.uuid==self.selectedNPC
        if active then chosen=n; self:drawRect(x-2,y,self.width-x-14,TilePanel.ROW,0.25,1,1,1) end
        local r,g,b=1,1,1
        if n.dead then r,g,b=0.6,0.6,0.6 elseif n.mode=='full' then r,g,b=0.5,1,0.6 end
        self:drawText(short(TileDebug.npcLine(n),width),x,y,r,g,b,1,UIFont.Small)
        self.npcRows[#self.npcRows+1]={y=y,uuid=n.uuid}
        y=y+TilePanel.ROW
    end
    if chosen then
        y=y+6
        for _,line in ipairs(TileDebug.npcDetail(chosen)) do
            self:drawText(short(line,width),x,y,0.9,0.9,0.7,1,UIFont.Small); y=y+TilePanel.ROW
        end
    end
end
function TilePanel:prerender()
    ISPanel.prerender(self)
    if not debugOn() or not HN.data or not HN.data.world then
        self:drawText('Tile simulation viewer needs Debug Mode and a loaded world.',16,12,1,0.6,0.4,1,UIFont.Small)
        return
    end
    local world,npcs=HN.data.world,HN.data.npcs
    self:drawText('Tile Simulation (debug) - centre '..World.id(self.cx,self.cy)..' | you '..tostring(world.playerTileID),
        16,12,1,1,1,1,UIFont.Medium)
    local _,summary=TileDebug.summary(world,npcs)
    self:drawText(short(summary,150),16,38,0.8,0.9,1,1,UIFont.Small)
    self:drawGrid(world,npcs)
    self:drawDetails(world,npcs)
    local legendY=TilePanel.GRID_Y+TilePanel.CELL*(TilePanel.RADIUS*2+1)+40
    self:drawText('Colour = zombie danger (green..red) | cyan = real simulation | white = your tile | number = NPCs, g = group, x = dead',
        16,legendY,0.7,0.8,0.85,1,UIFont.Small)
    local filter=self.eventScope=='tile' and {tileID=self.selected}
        or (self.eventScope=='npc' and self.selectedNPC and {uuid=self.selectedNPC}) or {}
    local y=legendY+24
    self:drawText('Events ('..self.eventScope..', newest first, session only)',16,y,1,0.8,0.4,1,UIFont.Small); y=y+20
    local lines=TileDebug.eventLines(filter,math.max(1,math.floor((self.height-y-8)/18)),worldNow())
    if #lines==0 then self:drawText('No events yet.',16,y,0.7,0.7,0.7,1,UIFont.Small) end
    for _,line in ipairs(lines) do
        self:drawText(short(line,150),16,y,0.9,0.9,0.9,1,UIFont.Small); y=y+18
    end
end
function HN.openTileSim()
    if not debugOn() then return end
    if HN.tilePanel then HN.tilePanel:removeFromUIManager() end
    local panel=TilePanel:new(60,40,960,760)
    panel:initialise(); panel:addToUIManager(); HN.tilePanel=panel
end
local function menu(index,context,objects,test)
    if test or index~=0 then return end
    -- Settings are always available, even before world NPCs exist.
    context:addOption('Human NPC: Settings',nil,HN.openSettings)
    if not HN.data then return end
    local debug=debugOn()
    if debug then
        context:addOption('Human NPC: spawn survivor (test)',nil,HN.spawn)
        context:addOption('Human NPC: tile simulation viewer',nil,HN.openTileSim)
        context:addOption('Human NPC: mark pointA at my feet',nil,function() if debugOn() then HN.markLocation('pointA') end end)
        context:addOption('Human NPC: mark pointB at my feet',nil,function() if debugOn() then HN.markLocation('pointB') end end)
        context:addOption('Human NPC: clear fetch permissions',nil,function() if not debugOn() then return end; HN.data.permissions={}; HN.notify('Fetch permissions cleared.') end)
    end
    for id,actor in pairs(HN.actors or {}) do
        if HN.distance(actor,getSpecificPlayer(0))<=5 then
            local n=HN.data.npcs[id]
            if n then
                context:addOption('Talk to '..n.name..' — '..Core.mood(n),n,HN.open)
                if debug then
                    context:addOption(n.name..': delete NPC (debug)',n,HN.remove)
                    context:addOption(n.name..': walk to pointA',n,function(state) HN.debugDirect(state,'move','pointA') end)
                    local targets={}; HN.extendedTargets(n,actor,targets)
                    for token,spec in pairs(targets) do
                        local targetID=token
                        if spec.kind=='cargo' then
                            context:addOption(n.name..': hand me '..spec.label,n,function(state) HN.debugDirect(state,'deliver',targetID) end)
                        elseif spec.kind=='ground' then
                            context:addOption(n.name..': pick up '..spec.label,n,function(state) HN.debugDirect(state,'pickup',targetID) end)
                        end
                    end
                    context:addOption(n.name..': loneliness trigger (debug)',n,function(state)
                        if not debugOn() then return end
                        state.emotions.loneliness=35; state.lastInitiated=-100
                        Core.remember(state,'Developer loneliness test',getGameTime():getWorldAgeHours())
                    end)
                end
            end
        end
    end
    if debug then
        local seen={}; local added=0
        for _,object in ipairs(objects) do
            if not seen[object] and object:getSquare() and HN.canTouch(getSpecificPlayer(0),object:getSquare()) then
                seen[object]=true
                for ci=0,object:getContainerCount()-1 do
                    local container=object:getContainerByIndex(ci)
                    local items=container:getItems()
                    for i=0,items:size()-1 do
                        if added>=16 then break end
                        local item=items:get(i); added=added+1
                        context:addOption('Permit NPC fetch: '..item:getDisplayName(),object,function(obj,containerIndex,selectedItem) if debugOn() then HN.permit(obj,containerIndex,selectedItem) end end,ci,item)
                    end
                end
            end
        end
    end
end
Events.OnFillWorldObjectContextMenu.Add(menu)
