param([string]$ModsDirectory = (Join-Path $env:USERPROFILE 'Zomboid\mods'))
$ErrorActionPreference = 'Stop'
$sourceDirectory = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\mods\HumanNPC'))
$targetDirectory = [IO.Path]::GetFullPath((Join-Path $ModsDirectory 'HumanNPC'))
New-Item -ItemType Directory -Force -Path $ModsDirectory | Out-Null
if (Test-Path -LiteralPath $targetDirectory) {
    # Backups must stay outside mods, otherwise PZ may discover the old mod ID too.
    $backupRoot = Join-Path ([IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($ModsDirectory))) 'HumanNPC-mod-backups'
    New-Item -ItemType Directory -Force -Path $backupRoot | Out-Null
    $backupDirectory = Join-Path $backupRoot ('HumanNPC-' + (Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
    Copy-Item -LiteralPath $targetDirectory -Destination $backupDirectory -Recurse
    Write-Host "Existing version backed up to $backupDirectory"
}
New-Item -ItemType Directory -Force -Path $targetDirectory | Out-Null
Get-ChildItem -LiteralPath $sourceDirectory -Force | Copy-Item -Destination $targetDirectory -Recurse -Force
Write-Host "Installed: $targetDirectory"
Write-Host 'Enable Bandits2 and HumanNPC in a NEW single-player world. Disable TrueCompanions for this prototype.'
