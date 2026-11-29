Set-Alias -Name cc -Value claude -Option AllScope

# Tab accepts the grey inline prediction when one is showing (like fish / zsh-autosuggestions);
# with no prediction it does PowerShell's normal Tab completion. Right arrow still accepts too.
if (Get-Module PSReadLine) {
    Set-PSReadLineKeyHandler -Key Tab -BriefDescription AcceptPredictionOrComplete -ScriptBlock {
        param($key, $arg)
        $before = $null; $cursor = $null
        [Microsoft.PowerShell.PSConsoleReadLine]::GetBufferState([ref]$before, [ref]$cursor)
        if ($cursor -eq $before.Length -and $before.Length -gt 0) {
            [Microsoft.PowerShell.PSConsoleReadLine]::AcceptSuggestion($key, $arg)
            $after = $null
            [Microsoft.PowerShell.PSConsoleReadLine]::GetBufferState([ref]$after, [ref]$cursor)
            if ($after -ne $before) { return }
        }
        [Microsoft.PowerShell.PSConsoleReadLine]::TabCompleteNext($key, $arg)
    }
}

# pnpm's own Tab completion: commands, flags and this folder's package.json scripts (pnpm run h<Tab> -> hmr).
# Regenerate after a pnpm upgrade: pnpm completion pwsh > "$HOME\Documents\PowerShell\pnpm-completion.ps1"
$pnpmCompletion = Join-Path $PSScriptRoot 'pnpm-completion.ps1'
if (Test-Path $pnpmCompletion) { . $pnpmCompletion }
