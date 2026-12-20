"""Debug settings, UI callback contract and targeted NPC removal regressions."""
import unittest
import test_life


class DebugTests(unittest.TestCase):
    setUp = test_life.LifeAdapterTests.setUp

    def load_ui(self):
        self.lua.execute('''
            local Widget={}
            function Widget:derive() local c={}; c.__index=c; setmetatable(c,{__index=self}); return c end
            function Widget:new(x,y,w,h,label,target,callback)
                local o={width=w,height=h,title=label,text=label,children={},selected={},target=target,callback=callback}
                setmetatable(o,{__index=self}); return o
            end
            function Widget:initialise() end
            function Widget:instantiate() end
            function Widget:addChild(c) table.insert(self.children,c) end
            function Widget:addToUIManager() self.visible=true end
            function Widget:removeFromUIManager() self.visible=false end
            function Widget:isVisible() return self.visible end
            function Widget:setMultipleLine() end
            function Widget:setMaxLines() end
            function Widget:getText() return self.text end
            function Widget:setText(t) self.text=t end
            function Widget:addOption() end
            function Widget:setSelected(i,value) self.selected[i]=value end
            function Widget:isSelected(i) return self.selected[i] end
            ISPanel=Widget; ISButton=Widget; ISTextEntryBox=Widget; ISTickBox=Widget
            for _,name in ipairs({'ISPanel','ISButton','ISTextEntryBox','ISTickBox'}) do
                package.loaded['ISUI/'..name]=true
            end
            Events.OnFillWorldObjectContextMenu.Add=function(fn) fillMenu=fn end
            require 'HN/UI'
            function menuLabels()
                local menu={labels={}}
                function menu:addOption(label) self.labels[label]=true end
                fillMenu(0,menu,{},false)
                return menu.labels
            end
            function hasButton(label)
                for _,child in ipairs(HN.panel.children) do if child.title==label then return true end end
                return false
            end
        ''')

    def test_real_tickbox_arguments_switch_open_chat_and_preserve_draft(self):
        self.load_ui()
        self.lua.execute('''
            HN.open(n); HN.panel.entry:setText('unfinished message')
            assert(not HN.panel.debug and not hasButton('Follow'))
            local labels=menuLabels()
            assert(labels['Human NPC: Settings'] and not labels['Human NPC: spawn survivor (test)'])
            HN.openSettings()
            local ticks=HN.settingsPanel.ticks
            -- ISTickBox calls target, option index, selected boolean.
            ticks.callback(ticks.target,1,true)
            assert(HN.settings.debug() and HN.panel.debug and hasButton('Follow'))
            assert(HN.panel.entry:getText()=='unfinished message')
            labels=menuLabels()
            assert(labels['Human NPC: spawn survivor (test)'] and labels[n.name..': delete NPC (debug)'])
            ticks.callback(ticks.target,1,false)
            assert(not HN.settings.debug() and not HN.panel.debug and not hasButton('Follow'))
            assert(HN.panel.entry:getText()=='unfinished message')
            ticks.callback(ticks.target,2,true)
            assert(HN.settings.ignore() and not HN.settings.debug())
        ''')

    def test_tile_simulation_viewer_renders_and_selects(self):
        self.load_ui()
        self.lua.execute('''
            local W=require 'HN/World'
            drawn={}; UIFont=UIFont or {Small=1,Medium=2}
            for _,name in ipairs({'drawRect','drawRectBorder','drawText','drawTextCentre'}) do
                ISPanel[name]=function(self,text) if name=='drawText' then drawn[#drawn+1]=text end end
            end
            ISPanel.prerender=function() end
            ISPanel.onMouseDown=function() return false end
            assert(not menuLabels()['Human NPC: tile simulation viewer'])
            HN.openTileSim(); assert(not HN.tilePanel,'debug only')
            HN.settings.set('debugMode',true)
            assert(menuLabels()['Human NPC: tile simulation viewer'])
            local world=W.new('viewer',0); HN.data.world=world
            local cx,cy=W.coordinates(p:getX(),p:getY())
            local tile=W.ensure(world,cx,cy,'residential',0); world.playerTileID=tile.id
            local ghost=Core.new('ghost','Gus',0); ghost.mode='abstract'; ghost.abstract={food=1,water=0}
            HN.data.npcs.ghost=ghost; W.place(world,ghost,tile)
            HN.openTileSim()
            local panel=HN.tilePanel
            assert(panel and panel.selected==tile.id)
            panel:prerender()
            local found=false
            for _,t in ipairs(drawn) do if tostring(t):find('Gus',1,true) then found=true end end
            assert(found,'NPC listed for the selected tile')
            assert(#panel.npcRows==1)
            assert(panel:onMouseDown(450,panel.npcRows[1].y+2) and panel.selectedNPC==ghost.uuid)
            panel:prerender()
            -- Clicking the top-left grid cell selects that tile.
            assert(panel:onMouseDown(20,70) and panel.selected==W.id(cx-4,cy-4) and not panel.selectedNPC)
            panel:cycleScope(); assert(panel.eventScope=='all')
        ''')

    def test_file_persistence_and_disabled_debug_entry_points(self):
        self.lua.execute('''
            local S=HN.settings
            local lines={}; function getFileWriter()
                lines={}; return {write=function(_,s) table.insert(lines,s) end,close=function() end}
            end
            S.set('debugMode',true); S.set('ignoreMode',false)
            local i=0; function getFileReader() return {readLine=function()
                i=i+1; return lines[i]
            end,close=function() end} end
            require('HN/Config').debugMode=false; S.loadFile(); assert(S.debug())
            S.set('debugMode',false)
            local called=false; HN.direct=function() called=true end
            HN.debugDirect(n,'follow'); assert(not called)
            HN.spawn(); assert(HN.notice=='Enable Debug Mode to spawn NPCs.')
            assert(not HN.remove(n) and HN.data.npcs[n.id]==n)
        ''')

    def test_remove_cleans_only_selected_actor_and_persisted_membership(self):
        self.lua.execute('''
            HN.settings.set('debugMode',true)
            local other=Core.new('other','Other',0); HN.data.npcs.other=other
            n.tileID='tile'; n.groupID='group'
            HN.data.world={tiles={tile={npcs={[n.uuid]=true}}},
                groups={group={members={[n.uuid]=true,[other.uuid]=true},leader=n.uuid}}}
            actor.md.brain.id=314
            BanditServer={Commands={BanditRemove=function(_,args) assert(args.id==314); removed=true end}}
            BanditBrain.Remove=function(who) who.md.brain=nil end
            function actor:removeFromWorld() self.removedWorld=true end
            function actor:removeFromSquare() self.removedSquare=true end
            HN.pending={npc=n.id}; HN.nearbyThreat={[n.id]={}}; HN.nearbyObservers={[n.id]=p}
            assert(HN.remove(n))
            assert(removed and actor.removedWorld and actor.removedSquare and not actor.md.brain)
            assert(not HN.data.npcs[n.id] and not HN.actors[n.id] and not HN.pending)
            assert(not HN.data.world.tiles.tile.npcs[n.uuid])
            assert(not HN.data.world.groups.group.members[n.uuid])
            assert(HN.data.world.groups.group.leader==other.uuid and HN.data.npcs.other==other)
            assert(not HN.remove(n))
        ''')


if __name__ == '__main__':
    unittest.main()
