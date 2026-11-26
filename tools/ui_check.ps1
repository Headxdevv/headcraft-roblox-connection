# Installiert den aktuellen Stand, startet einen Playtest, öffnet das Admin-Panel (F2) und klickt
# jede Seite an. Pro Seite meldet tests/ui_probe.luau sichtbare Fehlertexte.
param([string[]] $Pages = @('Overview','Players','Moderation','AntiCheat','Commands','Permissions','Logs','Settings'))
$ErrorActionPreference = 'Stop'
Set-Location (Resolve-Path (Join-Path $PSScriptRoot '..'))

function Invoke-Studio([string] $Tool, [hashtable] $ToolArgs) {
    $json = $ToolArgs | ConvertTo-Json -Depth 6 -Compress
    python -I tools\studio_push.py --tool $Tool --args $json
}

Invoke-Studio start_stop_play @{ is_start = $false } | Out-Null
python -I tools\build_installer.py --force
python -I tools\studio_push.py (Get-ChildItem dist\chunks\*.luau | Sort-Object Name | ForEach-Object FullName) | Select-Object -Last 1 | ForEach-Object { $_.Substring(0, [Math]::Min(90, $_.Length)) }
Invoke-Studio start_stop_play @{ is_start = $true }
Invoke-Studio user_keyboard_input @{ datamodel_type = 'Client'; actions = @(
    @{ action = 'wait'; wait_time_ms = 6000 }, @{ action = 'keyPress'; key_code = 'F2' }, @{ action = 'wait'; wait_time_ms = 1000 }) } | Out-Null

$base = 'LocalPlayer.PlayerGui.HeadcraftAdminUI.Window.Panel.Sidebar.Nav'
foreach ($page in $Pages) {
    Invoke-Studio user_mouse_input @{ datamodel_type = 'Client'; actions = @(
        @{ action = 'moveTo'; instance_path = "$base$page" }, @{ action = 'mouseButtonClick'; mouse_button = 'left' }) } | Out-Null
    "===== $page"
    python -I tools\studio_push.py --datamodel Client tests\ui_probe.luau | Select-Object -Skip 1
}
"===== Konsole (ohne Installer-Bericht)"
Invoke-Studio get_console_output @{} | Select-String -NotMatch 'ISpooferMotion|Installer|Integrität|Place:|Update:|Konfiguration|Backup:|Installierte|HttpEnabled|offline\.|API-Key|Monitor-Modus|Fertig\.'
