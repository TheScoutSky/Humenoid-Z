import unittest
from pathlib import Path
from tools.inspect_foundation import inspect_class, inspect_game


class FoundationTests(unittest.TestCase):
    def test_rejects_non_class(self):
        with self.assertRaises(ValueError):
            inspect_class(b'not a class')

    def test_installed_native_survivor_visual_blocker(self):
        game = Path(r'D:\SteamLibrary\steamapps\common\ProjectZomboid')
        if not game.exists():
            self.skipTest('Requires locally installed game')
        result = inspect_game(game)
        self.assertTrue(result['native_survivor_final'])
        self.assertFalse(result['survivor_overrides_getVisual'])
        self.assertFalse(result['living_character_overrides_getVisual'])
        self.assertTrue(result['base_getVisual_unconditionally_throws'])


if __name__ == '__main__':
    unittest.main()
