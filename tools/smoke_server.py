"""Start a disposable localhost-only server, then stop it. No players are connected."""
from pathlib import Path
import secrets
import shutil
import subprocess
import time

ROOT = Path(__file__).resolve().parents[1]
GAME = Path(r'D:\SteamLibrary\steamapps\common\ProjectZomboid')
CACHE = ROOT / 'artifacts/server-smoke'
LOG = ROOT / 'artifacts/server-smoke.log'


def main():
    (CACHE / 'Server').mkdir(parents=True, exist_ok=True)
    shutil.copytree(ROOT / 'mods/HumanNPCProbe', CACHE / 'mods/HumanNPCProbe', dirs_exist_ok=True)
    (CACHE / 'Server/hnp_probe.ini').write_text(
        'Public=false\nOpen=false\nMods=HumanNPCProbe\nDefaultPort=17661\n'
        'UDPPort=17662\nMaxPlayers=2\nPauseEmpty=true\nUPnP=false\n')
    args = [str(GAME / 'jre64/bin/java.exe'), '--enable-native-access=ALL-UNNAMED',
            '--add-exports=java.base/jdk.internal.misc=ALL-UNNAMED', '-Xmx2048m',
            '-Djava.library.path=./', '-cp', 'projectzomboid.jar', 'zombie.network.GameServer',
            '-nosteam', '-ip', '127.0.0.1', '-cachedir=' + str(CACHE),
            '-servername', 'hnp_probe', '-adminusername', 'probe_admin',
            '-adminpassword', secrets.token_urlsafe(24)]
    with LOG.open('w', encoding='utf-8') as output:
        process = subprocess.Popen(args, cwd=GAME, stdin=subprocess.PIPE, stdout=output,
                                   stderr=subprocess.STDOUT, text=True,
                                   creationflags=subprocess.CREATE_NO_WINDOW)
        try:
            deadline = time.monotonic() + 60
            while process.poll() is None and time.monotonic() < deadline:
                if '*** SERVER STARTED ****' in LOG.read_text(encoding='utf-8', errors='replace'):
                    break
                time.sleep(0.5)
        finally:
            if process.poll() is None:
                try:
                    process.communicate('quit\n', timeout=15)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait()
    log = LOG.read_text(encoding='utf-8', errors='replace')
    started = '*** SERVER STARTED ****' in log
    registered = '[HumanNPCProbe] Dedicated-server command handler registered' in log
    print(f'Server started: {started}; probe handler registered: {registered}; exit: {process.returncode}')
    print(f'Log: {LOG}')
    return 0 if started and registered and process.returncode == 0 else 1


if __name__ == '__main__':
    raise SystemExit(main())
