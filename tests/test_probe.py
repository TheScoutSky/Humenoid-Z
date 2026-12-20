"""Protocol tests with a Lua runtime; these do not emulate the game engine."""
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'artifacts' / 'testdeps'))
from lupa import LuaRuntime


class ProbeTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime()
        self.lua.execute('''
            sent = {}; now = 20000; attempts = 0; cleaned = 0; allowed = true
            function isServer() return true end
            function getTimestampMs() return now end
            function print() end
            function getCell() return {} end
            function getCore() return {getVersionNumber=function() return "42.20.4" end} end
            Capability = {AddItem=1}
            Events = {OnClientCommand={Add=function(fn) handler=fn end}}
            function sendServerCommand(...) table.insert(sent, {...}) end
            player = {
                getRole=function() return {hasCapability=function() return allowed end} end,
                getSquare=function() return {
                    getX=function() return 1 end, getY=function() return 2 end,
                    getZ=function() return 0 end} end
            }
            SurvivorFactory = {CreateSurvivor=function() return {} end}
            IsoSurvivor = {new=function()
                attempts = attempts + 1
                return {
                    getVisual=function() error("subclasses must implement this") end,
                    removeFromWorld=function() cleaned=cleaned+1 end,
                    removeFromSquare=function() cleaned=cleaned+1 end,
                    Despawn=function() cleaned=cleaned+1 end
                }
            end}
        ''')
        self.lua.execute((ROOT / 'mods/HumanNPCProbe/42/media/lua/server/HNP_Server.lua').read_text())

    def test_failed_visual_reports_and_cleans_up(self):
        self.lua.execute('handler("HumanNPCProbe", "probe", player, {})')
        self.assertEqual(self.lua.eval('cleaned'), 3)
        self.assertFalse(self.lua.eval('sent[1][3].visualPassed'))
        self.assertFalse(self.lua.eval('sent[1][3].replicatedActor'))

    def test_client_cannot_grant_itself_permission(self):
        self.lua.execute('allowed=false; handler("HumanNPCProbe", "probe", player, {admin=true})')
        self.assertEqual(self.lua.eval('attempts'), 0)

    def test_global_cooldown_limits_spawn_attempts(self):
        self.lua.execute('for i=1,100 do handler("HumanNPCProbe", "probe", player, {}) end')
        self.assertEqual(self.lua.eval('attempts'), 1)

    def test_status_returns_same_revision_without_spawning(self):
        self.lua.execute('handler("HumanNPCProbe", "probe", player, {}); '
                         'allowed=false; handler("HumanNPCProbe", "status", player, {})')
        self.assertEqual(self.lua.eval('sent[1][3].serial'), self.lua.eval('sent[2][4].serial'))
        self.assertEqual(self.lua.eval('attempts'), 1)

    def test_client_script_compiles(self):
        self.lua.compile((ROOT / 'mods/HumanNPCProbe/42/media/lua/client/HNP_Client.lua').read_text())


if __name__ == '__main__':
    unittest.main()
