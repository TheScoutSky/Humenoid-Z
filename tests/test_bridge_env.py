import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


@unittest.skipUnless(shutil.which('powershell'), 'PowerShell launcher test')
class BridgeEnvTests(unittest.TestCase):
    def run_launcher(self, dotenv, script):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / 'tools').mkdir()
            for name in ('Start-Bridge.ps1', 'Import-BridgeEnv.ps1'):
                shutil.copyfile(ROOT / 'tools' / name, root / 'tools' / name)
            (root / '.env').write_text(dotenv, encoding='utf-8-sig')
            test = root / 'test.ps1'
            test.write_text("$ErrorActionPreference='Stop'\n" + script, encoding='utf-8')
            env = dict(os.environ)
            env.pop('GEMINI_API_KEY', None)
            env.pop('GEMINI_MODEL', None)
            result = subprocess.run(['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass',
                                     '-File', str(test)], cwd=root / 'tools', env=env,
                                    capture_output=True, text=True, timeout=20)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stdout.strip(), '')

    def test_file_values_are_literal_and_restored_on_failure(self):
        self.run_launcher('''# Test credentials only
GEMINI_API_KEY="test-only-$(throw 'must not execute')=x#y"
GEMINI_MODEL='test-model'
UNRELATED_ENV=must-not-load
''', '''
function Read-Host { throw 'Unexpected prompt' }
function python {
    if ($env:GEMINI_API_KEY -cne 'test-only-$(throw ''must not execute'')=x#y') { throw 'Key mismatch' }
    if ($env:GEMINI_MODEL -cne 'test-model') { throw 'Model mismatch' }
    if ($env:UNRELATED_ENV -eq 'must-not-load') { throw 'Unexpected variable import' }
    throw 'Simulated bridge failure'
}
try { & (Join-Path $PSScriptRoot 'tools/Start-Bridge.ps1') }
catch { if ($_.Exception.Message -ne 'Simulated bridge failure') { throw } }
if ($env:GEMINI_API_KEY -or $env:GEMINI_MODEL) { throw 'Environment not restored' }
''')

    def test_process_precedence_and_prompt_for_missing_key(self):
        self.run_launcher('GEMINI_API_KEY=\nGEMINI_MODEL=file-model\n', '''
$env:GEMINI_MODEL='process-model'
function Read-Host {
    param($Prompt, [switch]$AsSecureString)
    if (-not $AsSecureString) { throw 'Unexpected model prompt' }
    $testSecret = [Security.SecureString]::new()
    foreach ($character in 'test-only-key'.ToCharArray()) { $testSecret.AppendChar($character) }
    return $testSecret
}
function python {
    if ($env:GEMINI_MODEL -ne 'process-model' -or $env:GEMINI_API_KEY -ne 'test-only-key') { throw 'Config mismatch' }
}
& (Join-Path $PSScriptRoot 'tools/Start-Bridge.ps1')
if ($env:GEMINI_API_KEY -or $env:GEMINI_MODEL -ne 'process-model') { throw 'Environment not restored' }
''')
