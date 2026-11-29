<#
.SYNOPSIS
  Snapshots this machine's AI tooling config into this repo (secrets stripped out).

.DESCRIPTION
  Run on the machine whose setup is the source of truth (your laptop).
  - Copies Claude Code, Codex, Zed, VS Code, skills, AGENTS.md/CLAUDE.md and
    PowerShell profiles into this folder.
  - Replaces every API key/token with a __SECRET:name__ placeholder and moves the real
    values into secrets.local.json (gitignored - move it by USB or a password manager).
  - Replaces absolute home paths (C:\Users\<you>) with tokens, so the desktop's different
    username is handled automatically.
  - Refuses to commit if anything that looks like a credential is still in the repo.

.EXAMPLE
  .\capture.ps1                 # snapshot only
  .\capture.ps1 -Commit         # snapshot + git commit (+ push if a remote exists)
  .\capture.ps1 -Publish        # first run: also creates a PRIVATE GitHub repo via gh and pushes
  .\capture.ps1 -Skip vscode    # leave a tool out entirely (nothing captured, no secrets taken)
#>
[CmdletBinding()]
param(
    [switch]$Commit,
    [switch]$Publish,
    [string]$RepoName = 'ai-dotfiles',
    [ValidateSet('instructions', 'claude', 'codex', 'zed', 'vscode', 'skills', 'powershell', 'userenv')]
    [string[]]$Skip
)

. (Join-Path $PSScriptRoot 'lib/common.ps1')

$Repo        = $PSScriptRoot
$L           = Get-Locations
$H           = $L.Home
$SecretsFile = Join-Path $Repo 'secrets.local.json'
# secrets.local.json is rebuilt from scratch each run, so it only ever holds values that are
# live in the configs being captured (nothing lingers from skipped or removed tools)

function Test-Want([string]$part) { return -not ($Skip -contains $part) }

Write-Host "Capturing from $env:COMPUTERNAME (home: $H)" -ForegroundColor White

# Fresh snapshot of every managed folder (git keeps the history)
foreach ($d in 'agents', 'claude', 'codex', 'zed', 'vscode', 'skills', 'agents-home', 'powershell') {
    $p = Join-Path $Repo $d
    if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Recurse -Force }
}

function Save-Portable([string]$relPath, [string]$text) {
    Write-Text (Join-Path $Repo $relPath) (ConvertTo-Portable $text $H)
    Write-Ok $relPath
}

# JSON config: parse + redact by key; falls back to text redaction for JSONC/JSON5.
function Save-JsonConfig([string]$src, [string]$relPath, [string]$prefix) {
    if (-not (Test-Path -LiteralPath $src)) { return }
    $raw = Read-Text $src
    $out = $null
    try {
        $obj = $raw | ConvertFrom-Json
        $obj = Protect-JsonNode $obj $prefix $false $H
        $out = ($obj | ConvertTo-Json -Depth 100)
        $out = Protect-Text $out $prefix 'none' $H      # token safety net
    } catch {
        $out = Protect-Text $raw $prefix 'json' $H
    }
    Save-Portable $relPath $out
}

function Save-TextConfig([string]$src, [string]$relPath, [string]$prefix, [string]$kind) {
    if (-not (Test-Path -LiteralPath $src)) { return }
    Save-Portable $relPath (Protect-Text (Read-Text $src) $prefix $kind $H)
}

function Save-Dir([string]$src, [string]$relPath) {
    if (-not (Test-Path -LiteralPath $src)) { return }
    Copy-DirContents $src (Join-Path $Repo $relPath)
    Write-Ok "$relPath/"
}

# ------------------------------------------------------------ AGENTS.md / CLAUDE.md
if (Test-Want 'instructions') {
Write-Step 'Global instructions (AGENTS.md / CLAUDE.md)'
foreach ($name in 'AGENTS.md', 'CLAUDE.md') {
    $candidates = @((Join-Path $L.Docs $name), (Join-Path (Join-Path $H 'Documents') $name))
    if ($name -eq 'CLAUDE.md') { $candidates += (Join-Path $L.Claude 'CLAUDE.md') }
    if ($name -eq 'AGENTS.md') { $candidates += (Join-Path $L.Codex 'AGENTS.md') }
    $src = $candidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if ($src) {
        Write-Text (Join-Path (Join-Path $Repo 'agents') $name) (Read-Text $src)
        Write-Ok "agents/$name  (from $src)"
    } else { Write-Note "$name not found" }
}
} else { Write-Step 'instructions'; Write-Info 'skipped (-Skip)' }

# ------------------------------------------------------------ Claude Code
if (Test-Want 'claude') {
Write-Step 'Claude Code'
Save-JsonConfig (Join-Path $L.Claude 'settings.json') 'claude/settings.json' 'claude'
Save-JsonConfig (Join-Path $L.Claude 'keybindings.json') 'claude/keybindings.json' 'claude'
foreach ($d in 'agents', 'commands', 'output-styles', 'hooks') {
    Save-Dir (Join-Path $L.Claude $d) "claude/$d"
}
if (Test-Path -LiteralPath $L.Claude) {
    Get-ChildItem -LiteralPath $L.Claude -File -Force |
        Where-Object { $_.Extension -in '.ps1', '.sh', '.js', '.mjs', '.py' } |
        ForEach-Object { Save-TextConfig $_.FullName "claude/files/$($_.Name)" 'claude.files' 'ps1' }
}
# User-scoped MCP servers live inside ~/.claude.json (which also holds session state - not synced)
if (Test-Path -LiteralPath $L.ClaudeJson) {
    try {
        $cj = Read-Text $L.ClaudeJson | ConvertFrom-Json
        if ($cj.PSObject.Properties['mcpServers'] -and $cj.mcpServers) {
            $mcp = Protect-JsonNode $cj.mcpServers 'claude.mcp' $false $H
            Save-Portable 'claude/mcp-servers.json' (Protect-Text ($mcp | ConvertTo-Json -Depth 50) 'claude.mcp' 'none' $H)
        } else { Write-Info 'no user-scoped MCP servers in ~/.claude.json' }
    } catch { Write-Note "Could not parse ~/.claude.json for MCP servers: $($_.Exception.Message)" }
}
} else { Write-Step 'claude'; Write-Info 'skipped (-Skip)' }

# ------------------------------------------------------------ Codex
if (Test-Want 'codex') {
Write-Step 'Codex'
$codexCfg = Join-Path $L.Codex 'config.toml'
if (Test-Path -LiteralPath $codexCfg) {
    # Keep only portable settings; the Codex app regenerates runtime paths, marketplaces,
    # its node_repl MCP server and per-project trust on each machine.
    $t = Split-Toml (Read-Text $codexCfg)
    $entries = Get-TomlEntries $t.Pre
    foreach ($k in @($entries.Keys)) { if ($k -in @('notify')) { $entries.Remove($k) } }
    $keep = [ordered]@{}
    foreach ($s in $t.Sections.Keys) {
        if ($s -match '^(marketplaces|projects)\.' -or $s -match '^mcp_servers\.node_repl') { continue }
        $keep[$s] = $t.Sections[$s]
    }
    Save-Portable 'codex/config.portable.toml' (Protect-Text (Join-Toml $entries $keep) 'codex' 'toml' $H)
}
foreach ($d in 'prompts', 'rules') { Save-Dir (Join-Path $L.Codex $d) "codex/$d" }
} else { Write-Step 'codex'; Write-Info 'skipped (-Skip)' }

# ------------------------------------------------------------ Zed
if (Test-Want 'zed') {
Write-Step 'Zed'
Save-TextConfig (Join-Path $L.Zed 'settings.json') 'zed/settings.json' 'zed' 'json'
Save-TextConfig (Join-Path $L.Zed 'keymap.json') 'zed/keymap.json' 'zed' 'json'
Save-TextConfig (Join-Path $L.Zed 'tasks.json') 'zed/tasks.json' 'zed' 'json'
Save-Dir (Join-Path $L.Zed 'themes') 'zed/themes'
} else { Write-Step 'zed'; Write-Info 'skipped (-Skip)' }

# ------------------------------------------------------------ VS Code (+ Cline / Kilo Code)
if (Test-Want 'vscode') {
Write-Step 'VS Code'
foreach ($f in 'settings.json', 'keybindings.json', 'mcp.json', 'chatLanguageModels.json', 'tasks.json') {
    Save-TextConfig (Join-Path $L.VSCode $f) "vscode/$f" 'vscode' 'json'
}
Save-Dir (Join-Path $L.VSCode 'snippets') 'vscode/snippets'
Save-Dir (Join-Path $L.VSCode 'prompts') 'vscode/prompts'
foreach ($ext in 'saoudrizwan.claude-dev', 'kilocode.kilo-code') {
    $sd = Join-Path (Join-Path (Join-Path $L.VSCode 'globalStorage') $ext) 'settings'
    if (Test-Path -LiteralPath $sd) {
        Get-ChildItem -LiteralPath $sd -File | Where-Object { $_.Extension -in '.json', '.yaml', '.yml' } | ForEach-Object {
            Save-TextConfig $_.FullName "vscode/globalStorage/$ext/settings/$($_.Name)" "vscode.$ext" 'json'
        }
    }
}
} else { Write-Step 'vscode'; Write-Info 'skipped (-Skip)' }

# ------------------------------------------------------------ Skills
if (Test-Want 'skills') {
Write-Step 'Skills'
$skillRoots = [ordered]@{
    agents   = Join-Path $L.AgentsHome 'skills'
    claude   = Join-Path $L.Claude 'skills'
    codex    = Join-Path $L.Codex 'skills'
}
# Skills listed in skills.exclude.txt (one name per line, # for comments) are never copied:
# personal skills, and third-party skills that are installed from their own repos instead.
$excludeFile = Join-Path $Repo 'skills.exclude.txt'
$excluded = @(if (Test-Path -LiteralPath $excludeFile) { Get-Content -LiteralPath $excludeFile | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith('#') } })
$manifest = [ordered]@{}
$captured = @{}
foreach ($tool in $skillRoots.Keys) {
    $root = $skillRoots[$tool]
    $names = New-Object System.Collections.Generic.List[string]
    if (Test-Path -LiteralPath $root) {
        foreach ($item in Get-ChildItem -LiteralPath $root -Force) {
            if ($item.Name.StartsWith('.')) { continue }                       # e.g. Codex .system
            if (-not (Test-Path -LiteralPath $item.FullName -PathType Container)) { continue }
            if ($excluded -contains $item.Name) { continue }
            $names.Add($item.Name)
            if ($captured.ContainsKey($item.Name)) { continue }
            Copy-DirContents $item.FullName (Join-Path (Join-Path $Repo 'skills') $item.Name)   # follows junctions
            $captured[$item.Name] = $tool
            Write-Ok ("skills/{0}  (from {1}{2})" -f $item.Name, $tool, $(if (Test-IsLink $item) { ', linked' } else { '' }))
        }
    }
    $manifest[$tool] = @($names | Sort-Object)
}
Write-Text (Join-Path $Repo 'skills.manifest.json') ((New-Object PSObject -Property $manifest) | ConvertTo-Json -Depth 5)
Write-Ok 'skills.manifest.json'
$lock = Join-Path $L.AgentsHome '.skill-lock.json'
if (Test-Path -LiteralPath $lock) {
    New-Item -ItemType Directory -Force -Path (Join-Path $Repo 'agents-home') | Out-Null
    Copy-Item -LiteralPath $lock -Destination (Join-Path $Repo 'agents-home/.skill-lock.json') -Force
    Write-Ok 'agents-home/.skill-lock.json'
}
} else { Write-Step 'skills'; Write-Info 'skipped (-Skip)' }

# ------------------------------------------------------------ PowerShell profiles
if (Test-Want 'powershell') {
Write-Step 'PowerShell profiles'
foreach ($rel in 'PowerShell/Microsoft.PowerShell_profile.ps1', 'PowerShell/profile.ps1',
                 'PowerShell/Microsoft.VSCode_profile.ps1',
                 'WindowsPowerShell/Microsoft.PowerShell_profile.ps1', 'WindowsPowerShell/profile.ps1') {
    Save-TextConfig (Join-Path $L.Docs $rel) "powershell/$rel" 'powershell' 'ps1'
}
} else { Write-Step 'powershell'; Write-Info 'skipped (-Skip)' }

# ------------------------------------------------------------ User environment variables (secrets file only)
if (Test-Want 'userenv') {
Write-Step 'User environment variables'
if ($script:OnWindows) {
    $envRx = '(?i)(KEY|TOKEN|SECRET|ANTHROPIC|OPENAI|ZAI|Z_AI|GLM|GEMINI|GOOGLE_|OPENROUTER|CONTEXT7|LITELLM|CLAUDE|CODEX|ELEVENLABS|DEEPSEEK|MOONSHOT|GROQ|MISTRAL|HF_|HUGGING|SENTRY|NOTION|FIGMA)'
    $userEnv = [Environment]::GetEnvironmentVariables('User')
    $n = 0
    foreach ($k in $userEnv.Keys) {
        if ($k -match $envRx -and $k -notin 'Path', 'TEMP', 'TMP', 'OneDrive') {
            $script:Secrets["userenv.$k"] = ConvertTo-Portable ([string]$userEnv[$k]) $H
            Write-Ok "userenv.$k"; $n++
        }
    }
    if ($n -eq 0) { Write-Info 'none matched' }
} else { Write-Info 'skipped (not Windows)' }
} else { Write-Step 'userenv'; Write-Info 'skipped (-Skip)' }

# ------------------------------------------------------------ Secrets + leak check
Export-Secrets $SecretsFile
Write-Step 'Leak check'
$leaks = New-Object System.Collections.Generic.List[string]
$values = @($script:Secrets.Values | Where-Object { $_ -and $_.Length -ge 12 })
Get-ChildItem -LiteralPath $Repo -Recurse -File -Force |
    Where-Object { $_.FullName -notmatch '[\\/]\.git[\\/]' -and $_.Name -ne 'secrets.local.json' -and
                   $_.Extension -in '.json', '.toml', '.md', '.ps1', '.yaml', '.yml', '.txt', '.js', '.sh', '.py', '' } |
    ForEach-Object {
        $file = $_
        $rel = $file.FullName.Substring($Repo.Length).TrimStart('\', '/')
        $txt = Read-Text $file.FullName
        foreach ($v in $values) { if ($txt.Contains($v)) { $leaks.Add("$rel  (contains a captured secret value)"); break } }
        if ($rel -notmatch '^skills[\\/]') {
            foreach ($tp in $script:TokenPatterns) { if ($txt -match $tp) { $leaks.Add("$rel  (matches $tp)"); break } }
        }
    }
if ($leaks.Count -gt 0) {
    Write-Host '  Possible credentials still in the repo - NOT committing:' -ForegroundColor Red
    $leaks | Select-Object -Unique | ForEach-Object { Write-Host "    $_" -ForegroundColor Red }
    exit 1
}
Write-Ok "clean - $($script:Secrets.Count) secret(s) kept in secrets.local.json only"

Write-Text (Join-Path $Repo 'CAPTURED.md') ("Last captured from **{0}** on {1:yyyy-MM-dd HH:mm}.`n" -f $env:COMPUTERNAME, (Get-Date))

# ------------------------------------------------------------ Git
if ($Commit -or $Publish) {
    Write-Step 'Git'
    Push-Location $Repo
    try {
        if (-not (Test-Path -LiteralPath (Join-Path $Repo '.git'))) { git init -b main | Out-Null }
        git add -A
        $pending = git status --porcelain
        if ($pending) { git commit -m ("Capture AI config from {0} ({1:yyyy-MM-dd})" -f $env:COMPUTERNAME, (Get-Date)) | Out-Null; Write-Ok 'committed' }
        else { Write-Info 'nothing changed' }
        $remote = git remote
        if (-not $remote -and $Publish) {
            if (-not (Get-Command gh -ErrorAction SilentlyContinue)) { throw 'GitHub CLI (gh) not found - install with: winget install GitHub.cli' }
            gh repo create $RepoName --private --source . --remote origin --push
            Write-Ok "created private repo $RepoName and pushed"
        } elseif ($remote) {
            git push -u origin HEAD; Write-Ok 'pushed'
        } else { Write-Info 'no remote yet - run again with -Publish to create a private GitHub repo' }
    } finally { Pop-Location }
}

Write-Host ''
if ($script:Warnings.Count) { Write-Host "Done with $($script:Warnings.Count) note(s) above." -ForegroundColor Yellow }
else { Write-Host 'Done.' -ForegroundColor Green }
Write-Host 'Next: move secrets.local.json to the other machine privately (USB / password manager), never via git.' -ForegroundColor White
