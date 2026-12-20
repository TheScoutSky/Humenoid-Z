function Import-BridgeEnv {
    param([Parameter(Mandatory = $true)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return }
    # Read values as plain text. Never execute or expand content from this file.
    foreach ($line in [IO.File]::ReadAllLines($Path)) {
        if ($line -notmatch '^\s*(GEMINI_API_KEY|GEMINI_MODEL)\s*=(.*)$') { continue }
        $variableName = $Matches[1]
        $variableValue = $Matches[2].Trim()
        if ($variableValue.Length -ge 2) {
            $firstCharacter = $variableValue.Substring(0, 1)
            if (($firstCharacter -eq '"' -or $firstCharacter -eq "'") -and $variableValue.EndsWith($firstCharacter)) {
                $variableValue = $variableValue.Substring(1, $variableValue.Length - 2)
            }
        }
        # Explicit process environment settings take precedence over the file.
        if ($variableValue -and -not [Environment]::GetEnvironmentVariable($variableName, 'Process')) {
            [Environment]::SetEnvironmentVariable($variableName, $variableValue, 'Process')
        }
    }
}
