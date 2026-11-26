param(
    [Parameter(Mandatory)] [string] $Package,          # z. B. A_core_backend
    [ValidateSet('codex', 'opencode')] [string] $Cli = 'codex',
    [string] $Model = '',
    [string] $Extra = '',                               # zusätzlicher Prompt-Text (z. B. Review-Feedback)
    [string] $Tag = ''                                  # Name für die Logdatei (Standard: Paketname)
)
$ErrorActionPreference = 'Stop'
$root = Resolve-Path (Join-Path $PSScriptRoot '..\..')
$agents = Join-Path $root 'tools\agents'
$logs = Join-Path $agents 'logs'
New-Item -ItemType Directory -Force $logs | Out-Null

$prompt = (Get-Content (Join-Path $agents '_common.md') -Raw -Encoding UTF8) + "`n`n" +
          (Get-Content (Join-Path $agents "$Package.md") -Raw -Encoding UTF8)
if ($Extra) { $prompt += "`n`nZUSATZAUFTRAG:`n$Extra" }
$log = Join-Path $logs ("{0}_{1:yyyyMMdd_HHmmss}.log" -f ($(if ($Tag) { $Tag } else { $Package })), (Get-Date))

Set-Location $root
if ($Cli -eq 'codex') {
    if (-not $Model) { $Model = 'gpt-5.6-terra' }
    $prompt | codex exec -m $Model -c model_reasoning_effort=high -c mcp_servers.Roblox_Studio.enabled=false `
        --skip-git-repo-check --sandbox workspace-write - *> $log
} else {
    if (-not $Model) { $Model = 'opencode/deepseek-v4.1-flash-free' }
    opencode run -m $Model $prompt *> $log
}
"EXIT $LASTEXITCODE  log=$log"
Get-Content $log -Tail 15
