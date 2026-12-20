"""Read local Java class metadata/bytecode without loading or redistributing game code."""
import argparse
import hashlib
import io
import json
from pathlib import Path
import struct
import zipfile


def inspect_class(data):
    stream = io.BytesIO(data)
    def u(n):
        raw = stream.read(n)
        if len(raw) != n:
            raise ValueError("Truncated class")
        return int.from_bytes(raw, 'big')
    if u(4) != 0xCAFEBABE:
        raise ValueError("Not a class file")
    u(2); u(2)
    pool = [None] * u(2)
    i = 1
    while i < len(pool):
        tag = u(1)
        if tag == 1:
            pool[i] = stream.read(u(2)).decode('utf-8', errors='replace')
        elif tag in (3, 4):
            u(4)
        elif tag in (5, 6):
            u(8); i += 1
        elif tag in (7, 8, 16, 19, 20):
            pool[i] = u(2)
        elif tag in (9, 10, 11, 12, 17, 18):
            pool[i] = (u(2), u(2))
        elif tag == 15:
            u(1); u(2)
        else:
            raise ValueError(f"Unknown constant pool tag {tag}")
        i += 1
    access, this, parent = u(2), u(2), u(2)
    interfaces = [pool[pool[u(2)]] for _ in range(u(2))]
    def attributes():
        result = {}
        for _ in range(u(2)):
            name = pool[u(2)]
            result[name] = stream.read(u(4))
        return result
    for _ in range(u(2)):
        u(2); u(2); u(2); attributes()
    methods = {}
    for _ in range(u(2)):
        u(2)
        name, descriptor = pool[u(2)], pool[u(2)]
        attrs = attributes()
        code = attrs.get('Code', b'')
        if code:
            size = struct.unpack('>I', code[4:8])[0]
            code = code[8:8 + size]
        methods[name + descriptor] = code
    return {'name': pool[pool[this]], 'parent': pool[pool[parent]] if parent else None,
            'interfaces': interfaces, 'final': bool(access & 0x10), 'methods': methods}


def inspect_game(game):
    jar = game / 'projectzomboid.jar'
    with zipfile.ZipFile(jar) as archive:
        classes = {name: inspect_class(archive.read('zombie/characters/' + name + '.class'))
                   for name in ('IsoSurvivor', 'IsoLivingCharacter', 'IsoGameCharacter')}
        method = 'getVisual()Lzombie/core/skinnedmodel/visual/BaseVisual;'
        base_code = classes['IsoGameCharacter']['methods'][method]
        # new, dup, ldc, invokespecial, athrow: unconditional exception stub.
        constant_size = 2 if base_code[4:5] == b'\x12' else 3 if base_code[4:5] == b'\x13' else 0
        constructor = 4 + constant_size
        throwing_stub = (constant_size > 0 and len(base_code) == constructor + 4
                         and base_code[0] == 0xbb and base_code[3] == 0x59
                         and base_code[constructor] == 0xb7 and base_code[-1] == 0xbf)
        return {
            'jar_sha256': hashlib.sha256(jar.read_bytes()).hexdigest(),
            'native_survivor_final': classes['IsoSurvivor']['final'],
            'survivor_overrides_getVisual': method in classes['IsoSurvivor']['methods'],
            'living_character_overrides_getVisual': method in classes['IsoLivingCharacter']['methods'],
            'base_getVisual_unconditionally_throws': throwing_stub,
            'survivor_named_packets': [n for n in archive.namelist()
                                      if n.startswith('zombie/network/packets/') and 'Survivor' in n],
            'scope': 'Static inspection; no claim of a two-client runtime test',
        }


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--game', type=Path, default=Path(r'D:\SteamLibrary\steamapps\common\ProjectZomboid'))
    args = parser.parse_args()
    print(json.dumps(inspect_game(args.game), indent=2))
