"""One synthetic Gemini call; no game files or dialogue are read or changed."""
import tempfile
import time
import json
from pathlib import Path
from service import Bridge, strict_loads


def main():
    config = strict_loads(Path(__file__).with_name('config.example.json').read_text(encoding='utf-8'))
    with tempfile.TemporaryDirectory(prefix='human-npc-check-') as directory:
        bridge = Bridge(directory, config)
        request = {'version': 1, 'request_id': 'connection-check', 'created': time.time(),
                   'npc_id': 'test-npc', 'player_id': 'test-player', 'text': 'Hello.',
                   'context': {'name': 'Connection test'}, 'targets': {}}
        root = Path(directory)
        (root / 'HumanNPC_Request.json').write_text(json.dumps(request), encoding='utf-8')
        bridge.step()
        response = strict_loads((root / 'HumanNPC_Response.json').read_text(encoding='utf-8'))
        print('Connection check: ' + ('OK (valid Gemini response)' if response['status'] == 'ok' else 'FAILED'))
        return 0 if response['status'] == 'ok' else 1


if __name__ == '__main__':
    raise SystemExit(main())
