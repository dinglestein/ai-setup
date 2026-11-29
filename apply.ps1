<#
.SYNOPSIS
  Applies the captured AI tooling config from this repo to this machine.

.DESCRIPTION
  Run on the machine you want to bring in line (your desktop), after `git pull` and after
  placing secrets.local.json next to this script. Safe to re-run any time.
  - Everything it overwrites is backed up first to ~\.ai-dotfiles-backup\<timestamp>\
  - Fills __SECRET:name__ placeholders from secrets.local.json
  - Rewrites home-path tokens for this machine's username
  - Merges Codex config.toml instead of replacing it (keeps this machine's runtime paths)
  - Puts skills in ~\.agents\skills and links them into each tool with directory junctions
    (no admin rights or Developer Mode needed)

.EXAMPLE
  .\apply.ps1 -DryRun     # show what would change, touch nothing
  .\apply.ps1             # apply everything
  .\apply.ps1 -Only claude,skills
  .\apply.ps1 -Skip vscode         # e.g. if VS Code Settings Sync already handles it
#>
[CmdletBinding()]
param(
    [switch]$DryRun,
    [ValidateSet('instructions', 'claude', 'codex', 'zed', 'vscode', 'skills', 'powershell', 'userenv')]
    [string[]]$Only,
    [ValidateSet('instructions', 'claude', 'codex', 'zed', 'vscode', 'skills', 'powershell', 'userenv')]
    [string[]]$Skip,
    [switch]$NoUserEnv
)

. (Join-Path $PSScriptRoot 'lib/common.ps1')

$Repo       = $PSScriptRoot
$L          = Get-Locations
$H          = $L.Home
$Stamp      = Get-Date -Format 'yyyyMMdd-HHmmss'
$BackupRoot = Join-Path (Join-Path $H '.ai-dotfiles-backup') $Stamp
$script:Changed = 0

if (-not (Import-Secrets (Join-Path $Repo 'secrets.local.json'))) {
    Write-Note 'secrets.local.json not found next to apply.ps1 - configs will keep __SECRET:...__ placeholders until you add it and re-run'
}
Write-Host ("Applying to {0} (home: {1}){2}" -f $env:COMPUTERNAME, $H, $(if ($DryRun) { '  [DRY RUN]' } else { '' })) -ForegroundColor White

function Test-Want([string]$part) { return ((-not $Only) -or ($Only -contains $part)) -and -not ($Skip -contains $part) }
function Get-RepoPath([string]$rel) { Join-Path $Repo $rel }

function Backup-Path([string]$p) {
    $item = Get-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue
    if (-not $item -or (Test-IsLink $item)) { return }
    $rel = if ($p.StartsWith($H, [StringComparison]::OrdinalIgnoreCase)) { $p.Substring($H.Length).TrimStart('\', '/') }
           else { ($p -replace '[:\\/]+', '_') }
    $dest = Join-Path $BackupRoot $rel
    New-Item -ItemType Directory -Force -Path (Split-Path $dest) | Out-Null
    Copy-Item -LiteralPath $p -Destination $dest -Recurse -Force
}

# Writes a text config after resolving secrets + home paths. Skips identical files.
function Set-ConfigFile([string]$rel, [string]$dest, [switch]$Raw) {
    $src = Get-RepoPath $rel
    if (-not (Test-Path -LiteralPath $src)) { return }
    $content = if ($Raw) { Read-Text $src } else { Resolve-Text (Read-Text $src) $H $rel }
    if ((Test-Path -LiteralPath $dest) -and ((Read-Text $dest) -ceq $content)) { Write-Info "unchanged  $dest"; return }
    if ($DryRun) { Write-Ok "would write $dest"; return }
    Backup-Path $dest
    Write-Text $dest $content
    $script:Changed++
    Write-Ok "wrote      $dest"
}

function Set-BinaryFile([string]$rel, [string]$dest) {
    $src = Get-RepoPath $rel
    if (-not (Test-Path -LiteralPath $src)) { return }
    if ((Test-Path -LiteralPath $dest -PathType Leaf) -and
        (Get-FileHash -LiteralPath $dest).Hash -eq (Get-FileHash -LiteralPath $src).Hash) { Write-Info "unchanged  $dest"; return }
    if ($DryRun) { Write-Ok "would copy $dest"; return }
    Backup-Path $dest
    New-Item -ItemType Directory -Force -Path (Split-Path $dest) | Out-Null
    Copy-Item -LiteralPath $src -Destination $dest -Force
    $script:Changed++
    Write-Ok "copied     $dest"
}

# Merges a repo folder into a destination folder (adds/overwrites, never deletes extras).
function Set-ConfigDir([string]$rel, [string]$dest) {
    $src = Get-RepoPath $rel
    if (-not (Test-Path -LiteralPath $src)) { return }
    if (Test-DirContained $src $dest) { Write-Info "unchanged  $dest"; return }
    if ($DryRun) { Write-Ok "would merge $dest"; return }
    Backup-Path $dest
    Copy-DirContents $src $dest
    $script:Changed++
    Write-Ok "merged     $dest"
}

# ------------------------------------------------------------ AGENTS.md / CLAUDE.md
if (Test-Want 'instructions') {
    Write-Step 'Global instructions (AGENTS.md / CLAUDE.md)'
    Set-ConfigFile 'agents/AGENTS.md' (Join-Path $L.Docs 'AGENTS.md') -Raw
    Set-ConfigFile 'agents/CLAUDE.md' (Join-Path $L.Docs 'CLAUDE.md') -Raw
    Set-ConfigFile 'agents/CLAUDE.md' (Join-Path $L.Claude 'CLAUDE.md') -Raw
    # Same fan-out list as the old install-agents-md.ps1
    foreach ($d in '.codex', '.cline', '.kilocode', '.continue', '.aider', '.amp') {
        Set-ConfigFile 'agents/AGENTS.md' (Join-Path (Join-Path $H $d) 'AGENTS.md') -Raw
    }
    Set-ConfigFile 'agents/AGENTS.md' (Join-Path $H 'AGENTS.md') -Raw

    # VS Code / Copilot: a user-level instructions file instead of injecting into settings.json
    $agentsSrc = Get-RepoPath 'agents/AGENTS.md'
    if (Test-Path -LiteralPath $agentsSrc) {
        $tmpRel = '.global.instructions.tmp.md'
        Write-Text (Get-RepoPath $tmpRel) ("---`napplyTo: '**'`n---`n`n" + (Read-Text $agentsSrc))
        Set-ConfigFile $tmpRel (Join-Path (Join-Path $L.VSCode 'prompts') 'global.instructions.md') -Raw
        Remove-Item -LiteralPath (Get-RepoPath $tmpRel) -Force
    }
}

# ------------------------------------------------------------ Claude Code
if (Test-Want 'claude') {
    Write-Step 'Claude Code'
    Set-ConfigFile 'claude/settings.json' (Join-Path $L.Claude 'settings.json')
    Set-ConfigFile 'claude/keybindings.json' (Join-Path $L.Claude 'keybindings.json')
    foreach ($d in 'agents', 'commands', 'output-styles', 'hooks') { Set-ConfigDir "claude/$d" (Join-Path $L.Claude $d) }
    $files = Get-RepoPath 'claude/files'
    if (Test-Path -LiteralPath $files) {
        Get-ChildItem -LiteralPath $files -File | ForEach-Object { Set-ConfigFile "claude/files/$($_.Name)" (Join-Path $L.Claude $_.Name) }
    }

    # Merge user-scoped MCP servers into ~/.claude.json (keeps everything else in that file)
    $mcpSrc = Get-RepoPath 'claude/mcp-servers.json'
    if (Test-Path -LiteralPath $mcpSrc) {
        $cli = Get-Process -Name 'claude' -ErrorAction SilentlyContinue |
               Where-Object { $_.Path -and $_.Path -match '[\\/]\.local[\\/]bin[\\/]claude' }   # the CLI, not the desktop app
        if ($cli) { Write-Note 'Claude Code is running - quit it before applying, or it may overwrite ~/.claude.json' }
        $servers = Resolve-Text (Read-Text $mcpSrc) $H 'claude/mcp-servers.json' | ConvertFrom-Json
        $cj = if (Test-Path -LiteralPath $L.ClaudeJson) { Read-Text $L.ClaudeJson | ConvertFrom-Json } else { New-Object PSObject }
        if (-not $cj.PSObject.Properties['mcpServers'] -or $null -eq $cj.mcpServers) {
            $cj | Add-Member -NotePropertyName mcpServers -NotePropertyValue (New-Object PSObject) -Force
        }
        $names = @()
        foreach ($p in $servers.PSObject.Properties) {
            $cj.mcpServers | Add-Member -NotePropertyName $p.Name -NotePropertyValue $p.Value -Force
            $names += $p.Name
        }
        $newJson = $cj | ConvertTo-Json -Depth 100
        if ((Test-Path -LiteralPath $L.ClaudeJson) -and ((Read-Text $L.ClaudeJson) -ceq $newJson)) { Write-Info "unchanged  $($L.ClaudeJson)" }
        elseif ($DryRun) { Write-Ok ("would merge MCP servers into {0}: {1}" -f $L.ClaudeJson, ($names -join ', ')) }
        else {
            Backup-Path $L.ClaudeJson
            Write-Text $L.ClaudeJson $newJson
            $script:Changed++
            Write-Ok ("merged MCP servers into {0}: {1}" -f $L.ClaudeJson, ($names -join ', '))
        }
    }
}

# ------------------------------------------------------------ Codex (merge, don't replace)
if (Test-Want 'codex') {
    Write-Step 'Codex'
    $portable = Get-RepoPath 'codex/config.portable.toml'
    if (Test-Path -LiteralPath $portable) {
        $dest = Join-Path $L.Codex 'config.toml'
        $mine   = Split-Toml (Resolve-Text (Read-Text $portable) $H 'codex/config.portable.toml')
        $theirs = Split-Toml $(if (Test-Path -LiteralPath $dest) { Read-Text $dest } else { '' })
        $mineE = Get-TomlEntries $mine.Pre
        $entries = [ordered]@{}
        foreach ($k in $mineE.Keys) { $entries[$k] = $mineE[$k] }
        $theirsE = Get-TomlEntries $theirs.Pre
        foreach ($k in $theirsE.Keys) { if (-not $entries.Contains($k)) { $entries[$k] = $theirsE[$k] } }
        $sections = [ordered]@{}
        foreach ($s in $theirs.Sections.Keys) { if (-not $mine.Sections.Contains($s)) { $sections[$s] = $theirs.Sections[$s] } }
        foreach ($s in $mine.Sections.Keys) { $sections[$s] = $mine.Sections[$s] }
        $merged = Join-Toml $entries $sections
        if ((Test-Path -LiteralPath $dest) -and ((Read-Text $dest) -ceq $merged)) { Write-Info "unchanged  $dest" }
        elseif ($DryRun) { Write-Ok "would merge $dest" }
        else { Backup-Path $dest; Write-Text $dest $merged; $script:Changed++; Write-Ok "merged     $dest" }
    }
    foreach ($d in 'prompts', 'rules') { Set-ConfigDir "codex/$d" (Join-Path $L.Codex $d) }
}

# ------------------------------------------------------------ Zed
if (Test-Want 'zed') {
    Write-Step 'Zed'
    foreach ($f in 'settings.json', 'keymap.json', 'tasks.json') { Set-ConfigFile "zed/$f" (Join-Path $L.Zed $f) }
    Set-ConfigDir 'zed/themes' (Join-Path $L.Zed 'themes')
}

# ------------------------------------------------------------ VS Code
if (Test-Want 'vscode') {
    Write-Step 'VS Code'
    foreach ($f in 'settings.json', 'keybindings.json', 'mcp.json', 'chatLanguageModels.json', 'tasks.json') {
        Set-ConfigFile "vscode/$f" (Join-Path $L.VSCode $f)
    }
    Set-ConfigDir 'vscode/snippets' (Join-Path $L.VSCode 'snippets')
    Set-ConfigDir 'vscode/prompts' (Join-Path $L.VSCode 'prompts')
    $gs = Get-RepoPath 'vscode/globalStorage'
    if (Test-Path -LiteralPath $gs) {
        Get-ChildItem -LiteralPath $gs -Recurse -File | ForEach-Object {
            $rel = $_.FullName.Substring($gs.Length).TrimStart('\', '/')
            Set-ConfigFile ("vscode/globalStorage/" + ($rel -replace '\\', '/')) (Join-Path (Join-Path $L.VSCode 'globalStorage') $rel)
        }
    }
}

# ------------------------------------------------------------ Skills
if (Test-Want 'skills') {
    Write-Step 'Skills'
    $skillsSrc = Get-RepoPath 'skills'
    $manifestPath = Get-RepoPath 'skills.manifest.json'
    if ((Test-Path -LiteralPath $skillsSrc) -and (Test-Path -LiteralPath $manifestPath)) {
        $manifest = Read-Text $manifestPath | ConvertFrom-Json
        $canon = Join-Path $L.AgentsHome 'skills'
        $linkRoots = [ordered]@{
            claude   = Join-Path $L.Claude 'skills'
            codex    = Join-Path $L.Codex 'skills'
        }
        foreach ($skill in Get-ChildItem -LiteralPath $skillsSrc -Directory) {
            $target = Join-Path $canon $skill.Name
            $cur = Get-Item -LiteralPath $target -Force -ErrorAction SilentlyContinue
            if ($cur -and -not (Test-IsLink $cur) -and (Test-DirContained $skill.FullName $target) -and (Test-DirContained $target $skill.FullName)) {
                Write-Info "unchanged  $target"; continue
            }
            if ($DryRun) { Write-Ok "would install $target" }
            else {
                Backup-Path $target
                Remove-PathSafe $target
                Copy-DirContents $skill.FullName $target
                $script:Changed++
                Write-Ok "installed  $target"
            }
        }
        foreach ($tool in $linkRoots.Keys) {
            if (-not $manifest.PSObject.Properties[$tool]) { continue }
            foreach ($name in @($manifest.$tool)) {
                if (-not $name) { continue }
                $link = Join-Path $linkRoots[$tool] $name
                $target = Join-Path $canon $name
                $existing = Get-Item -LiteralPath $link -Force -ErrorAction SilentlyContinue
                if ($existing -and (Test-IsLink $existing) -and ([string]$existing.Target -eq $target -or @($existing.Target) -contains $target)) {
                    Write-Info "linked     $link"; continue
                }
                if ($DryRun) { Write-Ok "would link $link -> $target"; continue }
                Backup-Path $link
                Remove-PathSafe $link
                New-Item -ItemType Directory -Force -Path $linkRoots[$tool] | Out-Null
                if ($script:OnWindows) { New-Item -ItemType Junction -Path $link -Target $target | Out-Null }
                else { New-Item -ItemType SymbolicLink -Path $link -Target $target | Out-Null }
                $script:Changed++
                Write-Ok "linked     $link -> $target"
            }
        }
    }
    Set-BinaryFile 'agents-home/.skill-lock.json' (Join-Path $L.AgentsHome '.skill-lock.json')
}

# ------------------------------------------------------------ PowerShell profiles
if (Test-Want 'powershell') {
    Write-Step 'PowerShell profiles'
    $ps = Get-RepoPath 'powershell'
    if (Test-Path -LiteralPath $ps) {
        Get-ChildItem -LiteralPath $ps -Recurse -File | ForEach-Object {
            $rel = $_.FullName.Substring($ps.Length).TrimStart('\', '/')
            Set-ConfigFile ("powershell/" + ($rel -replace '\\', '/')) (Join-Path $L.Docs $rel)
        }
    }
}

# ------------------------------------------------------------ User environment variables
if ((Test-Want 'userenv') -and -not $NoUserEnv) {
    Write-Step 'User environment variables'
    $keys = @($script:Secrets.Keys | Where-Object { $_ -like 'userenv.*' })
    if (-not $keys.Count) { Write-Info 'none in secrets.local.json' }
    elseif (-not $script:OnWindows) { Write-Info 'skipped (not Windows)' }
    foreach ($k in $keys) {
        if (-not $script:OnWindows) { break }
        $name = $k.Substring(8)
        $val = ConvertFrom-Portable $script:Secrets[$k] $H
        if ([Environment]::GetEnvironmentVariable($name, 'User') -ceq $val) { Write-Info "unchanged  $name"; continue }
        if ($DryRun) { Write-Ok "would set  $name"; continue }
        [Environment]::SetEnvironmentVariable($name, $val, 'User')
        $script:Changed++
        Write-Ok "set        $name"
    }
}

Write-Host ''
if ($DryRun) { Write-Host 'Dry run complete - nothing was changed.' -ForegroundColor White }
else {
    Write-Host "Applied $($script:Changed) change(s)." -ForegroundColor Green
    if (Test-Path -LiteralPath $BackupRoot) { Write-Host "Backups of anything replaced: $BackupRoot" -ForegroundColor White }
}
if ($script:Warnings.Count) { Write-Host "$($script:Warnings.Count) note(s) - see yellow lines above." -ForegroundColor Yellow }
Write-Host 'Restart Claude Code, Codex, Zed and VS Code (and anything else you synced) to pick up changes.' -ForegroundColor White
