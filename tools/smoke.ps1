# Bauen → in Studio installieren → Playtest starten → Server-/Client-Prüfung → Playtest stoppen.
$ErrorActionPreference = 'Stop'
$root = Resolve-Path (Join-Path $PSScriptRoot '..')
Set-Location $root
$push = { python -I tools\studio_push.py @args }

& $push --tool start_stop_play --args '{"is_start": false}' | Out-Null
python -I tools\build_installer.py --force
& $push (Get-ChildItem dist\chunks\*.luau | Sort-Object Name | ForEach-Object FullName) | Select-Object -Last 1
& $push --tool start_stop_play --args '{"is_start": true}'
& $push --datamodel Server tests\smoke_server.luau
if (Test-Path tests\smoke_client.luau) { & $push --datamodel Client tests\smoke_client.luau }
"== Konsole"
& $push --tool get_console_output | Select-String -NotMatch 'ISpooferMotion'
& $push --tool start_stop_play --args '{"is_start": false}' | Out-Null
