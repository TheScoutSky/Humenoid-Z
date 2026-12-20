param(
    [switch]$Offline,
    [switch]$Check,
    [string]$LuaDirectory = (Join-Path $env:USERPROFILE 'Zomboid\Lua')
)
$ErrorActionPreference = 'Stop'
$bridgeScript = Join-Path $PSScriptRoot '..\bridge\service.py'
$previousKey = $env:GEMINI_API_KEY
$previousModel = $env:GEMINI_MODEL
. (Join-Path $PSScriptRoot 'Import-BridgeEnv.ps1')
try {
    if (-not $Offline) {
        Import-BridgeEnv -Path ([IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\.env')))
        if (-not $env:GEMINI_MODEL) {
            $env:GEMINI_MODEL = Read-Host 'Gemini model ID available in your Google AI Studio account'
        }
        if (-not $env:GEMINI_API_KEY) {
            $secretInput = Read-Host 'Gemini API key (hidden; used only by this process)' -AsSecureString
            $secretPointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secretInput)
            try { $env:GEMINI_API_KEY = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($secretPointer) }
            finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($secretPointer) }
        }
        if ($Check) {
            & python (Join-Path $PSScriptRoot '..\bridge\check_connection.py')
        } else {
            & python $bridgeScript --lua-dir $LuaDirectory
        }
    } else {
        & python $bridgeScript --lua-dir $LuaDirectory --offline
    }
} finally {
    $env:GEMINI_API_KEY = $previousKey
    $env:GEMINI_MODEL = $previousModel
}
