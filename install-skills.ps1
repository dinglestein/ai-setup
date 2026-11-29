<#
.SYNOPSIS
  Installs the third-party skills listed in skills.sources.json from their own repos.

.DESCRIPTION
  Uses the `skills` CLI (vercel-labs/skills) to install each skill globally and link it into
  your agents. Skills under "manual" in skills.sources.json can't be installed this way
  (course content or no recorded source); the script lists them at the end.

.EXAMPLE
  .\install-skills.ps1                          # install everything, link to detected agents
  .\install-skills.ps1 -Agent claude-code,codex # link only to these agents
  .\install-skills.ps1 -DryRun                  # print the commands, run nothing
#>
[CmdletBinding()]
param(
    [string[]]$Agent,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$sources = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'skills.sources.json') -Raw | ConvertFrom-Json

foreach ($entry in $sources.github) {
    foreach ($skill in $entry.skills) {
        $cmdArgs = @('-y', 'skills', 'add', $entry.repo, '--skill', $skill, '--global', '--yes')
        if ($Agent) { $cmdArgs += @('--agent', ($Agent -join ',')) }
        Write-Host "npx $($cmdArgs -join ' ')" -ForegroundColor Cyan
        if (-not $DryRun) {
            & npx @cmdArgs
            if ($LASTEXITCODE -ne 0) { Write-Warning "failed: $skill from $($entry.repo)" }
        }
    }
    if ($entry.note) { Write-Host "  note: $($entry.note)" -ForegroundColor DarkGray }
}

Write-Host "`nInstall these yourself:" -ForegroundColor Yellow
foreach ($m in $sources.manual) {
    $where = if ($m.source) { $m.source } else { 'its authors' }
    Write-Host ("  {0}  <- {1}" -f ($m.skills -join ', '), $where)
}
