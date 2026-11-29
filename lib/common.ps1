# lib/common.ps1 - shared helpers for capture.ps1 and apply.ps1
# Works on Windows PowerShell 5.1 and PowerShell 7+.

Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'

$script:OnWindows   = ($env:OS -eq 'Windows_NT')
$script:Warnings    = New-Object System.Collections.Generic.List[string]
$script:Secrets     = [ordered]@{}   # name -> value (already encoded for the file it lives in)
$script:SecretByVal = @{}            # value -> name (reuse one name per distinct value)
$script:Utf8NoBom   = New-Object System.Text.UTF8Encoding($false)

# Keys whose string values are treated as secrets
$script:SecretKeyPattern = '(?i)(token|secret|password|passwd|api[_-]?key|apikey|authorization|cookie|credential|private[_-]?key|client[_-]?id)'

# Safety net: well-known credential formats, caught wherever they appear in config text
$script:TokenPatterns = @(
    'sk-ant-[A-Za-z0-9_\-]{20,}',
    'sk-(?:proj-)?[A-Za-z0-9_\-]{32,}',
    'gh[pousr]_[A-Za-z0-9]{30,}',
    'github_pat_[A-Za-z0-9_]{30,}',
    'AIza[0-9A-Za-z_\-]{30,}',
    'xox[abpr]-[A-Za-z0-9\-]{10,}',
    'hf_[A-Za-z0-9]{30,}',
    '[MN][A-Za-z0-9_\-]{23,26}\.[A-Za-z0-9_\-]{6}\.[A-Za-z0-9_\-]{27,}'
)

# ---------------------------------------------------------------- output
function Write-Step([string]$m) { Write-Host ''; Write-Host "=== $m ===" -ForegroundColor Cyan }
function Write-Ok([string]$m)   { Write-Host "  $m" -ForegroundColor Green }
function Write-Info([string]$m) { Write-Host "  $m" -ForegroundColor DarkGray }
function Write-Note([string]$m) { Write-Host "  ! $m" -ForegroundColor Yellow; $script:Warnings.Add($m) }

# ---------------------------------------------------------------- locations
function Get-HomeDir {
    if ($env:DOTFILES_HOME) { return $env:DOTFILES_HOME }   # test override
    if ($env:USERPROFILE)   { return $env:USERPROFILE }
    return $HOME
}

function Get-DocsDir {
    if ($env:DOTFILES_DOCS) { return $env:DOTFILES_DOCS }
    $d = [Environment]::GetFolderPath('MyDocuments')      # follows OneDrive redirection
    if ($d) { return $d }
    return (Join-Path (Get-HomeDir) 'Documents')
}

function Get-Locations {
    $h = Get-HomeDir
    $appdata = if ($env:DOTFILES_APPDATA) { $env:DOTFILES_APPDATA }
               elseif ($env:APPDATA -and -not $env:DOTFILES_HOME) { $env:APPDATA }
               else { Join-Path (Join-Path $h 'AppData') 'Roaming' }
    [ordered]@{
        Home       = $h
        Docs       = Get-DocsDir
        Claude     = Join-Path $h '.claude'
        ClaudeJson = Join-Path $h '.claude.json'
        Codex      = Join-Path $h '.codex'
        AgentsHome = Join-Path $h '.agents'
        Zed        = Join-Path $appdata 'Zed'
        VSCode     = Join-Path (Join-Path $appdata 'Code') 'User'
    }
}

# ---------------------------------------------------------------- file io
function Read-Text([string]$p) { [IO.File]::ReadAllText($p) }   # strips UTF-8 BOM

function Write-Text([string]$p, [string]$content) {
    $dir = Split-Path -Parent $p
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    [IO.File]::WriteAllText($p, $content, $script:Utf8NoBom)
}

function Test-IsLink($item) {
    return [bool]($item.Attributes -band [IO.FileAttributes]::ReparsePoint)
}

# Deletes a junction/symlink without touching its target; deletes real items recursively.
function Remove-PathSafe([string]$p) {
    $item = Get-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue
    if (-not $item) { return }
    if (Test-IsLink $item) {
        if ($item.PSIsContainer) { [IO.Directory]::Delete($item.FullName, $false) }
        else { [IO.File]::Delete($item.FullName) }
    } elseif ($item.PSIsContainer) {
        Remove-Item -LiteralPath $p -Recurse -Force
    } else {
        Remove-Item -LiteralPath $p -Force
    }
}

# Copies a directory's contents (following links) into dest, creating dest.
function Copy-DirContents([string]$src, [string]$dest) {
    if (-not (Test-Path -LiteralPath $dest)) { New-Item -ItemType Directory -Force -Path $dest | Out-Null }
    Get-ChildItem -LiteralPath $src -Force | ForEach-Object {
        Copy-Item -LiteralPath $_.FullName -Destination $dest -Recurse -Force
    }
}

# True when every file under $src exists under $dest with identical content.
function Test-DirContained([string]$src, [string]$dest) {
    if (-not (Test-Path -LiteralPath $dest -PathType Container)) { return $false }
    foreach ($f in Get-ChildItem -LiteralPath $src -Recurse -File -Force) {
        $rel = $f.FullName.Substring($src.Length).TrimStart('\', '/')
        $other = Join-Path $dest $rel
        if (-not (Test-Path -LiteralPath $other -PathType Leaf)) { return $false }
        if ((Get-Item -LiteralPath $other).Length -ne $f.Length) { return $false }
        if ((Get-FileHash -LiteralPath $other).Hash -ne (Get-FileHash -LiteralPath $f.FullName).Hash) { return $false }
    }
    return $true
}

# ---------------------------------------------------------------- home path portability
# Machines can have different user names (C:\Users\alice vs C:\Users\bob), so absolute
# home paths are stored as tokens and rewritten for whichever machine applies them.
function Get-HomeForms([string]$homeDir) {
    [ordered]@{
        '__HOME_JSON__' = $homeDir.Replace('\', '\\')
        '__HOME__'      = $homeDir
        '__HOME_FWD__'  = $homeDir.Replace('\', '/')
    }
}

function ConvertTo-Portable([string]$text, [string]$homeDir) {
    if (-not $text) { return $text }
    foreach ($kv in (Get-HomeForms $homeDir).GetEnumerator()) {
        $pattern = [regex]::Escape($kv.Value) + '(?![A-Za-z0-9_.\-])'
        $token = $kv.Key
        $text = [regex]::Replace($text, $pattern, { param($m) $token }.GetNewClosure(), 'IgnoreCase')
    }
    return $text
}

function ConvertFrom-Portable([string]$text, [string]$homeDir) {
    if (-not $text) { return $text }
    foreach ($kv in (Get-HomeForms $homeDir).GetEnumerator()) {
        $text = $text.Replace($kv.Key, $kv.Value)
    }
    return $text
}

# ---------------------------------------------------------------- secrets
function Test-Redactable([string]$v) {
    if (-not $v -or $v.Length -lt 6) { return $false }
    if ($v -match '^__SECRET:') { return $false }
    if ($v -match '\$\{[^}]+\}') { return $false }       # ${input:X} / ${env:X} / ${VAR} references
    if ($v -cmatch '^[A-Z][A-Z0-9_]+$') { return $false } # env-var-name placeholders like GITHUB_PERSONAL_ACCESS_TOKEN
    if ($v -match '^(true|false|none|null|token|api_key|oauth|bearer)$') { return $false }
    return $true
}

function ConvertTo-SecretName([string]$n) { ($n -replace '[^A-Za-z0-9_.\-]', '-').Trim('-') }

# Stores a value and returns its placeholder. $value must already be encoded for its file
# (JSON-escaped for JSON, raw for PowerShell/TOML/env).
function Add-Secret([string]$name, [string]$value, [string]$homeDir) {
    $value = ConvertTo-Portable $value $homeDir
    if ($script:SecretByVal.ContainsKey($value)) { return "__SECRET:$($script:SecretByVal[$value])__" }
    $base = ConvertTo-SecretName $name
    $n = $base; $i = 2
    while ($script:Secrets.Contains($n) -and $script:Secrets[$n] -ne $value) { $n = "$base.$i"; $i++ }
    $script:Secrets[$n] = $value
    $script:SecretByVal[$value] = $n
    return "__SECRET:${n}__"
}

function ConvertTo-JsonStringBody([string]$s) {
    $j = ConvertTo-Json $s -Compress
    return $j.Substring(1, $j.Length - 2)
}

# Recursively redacts secret-looking string values in a ConvertFrom-Json object graph.
function Protect-JsonNode($node, [string]$path, [bool]$underEnv, [string]$homeDir) {
    if ($null -eq $node) { return $node }
    if ($node -is [System.Management.Automation.PSCustomObject]) {
        foreach ($p in @($node.PSObject.Properties)) {
            $childPath = if ($path) { "$path.$($p.Name)" } else { $p.Name }
            $isEnv = $underEnv -or ($p.Name -in @('env', 'headers'))
            $v = $p.Value
            if ($v -is [string]) {
                if (($isEnv -or $p.Name -match $script:SecretKeyPattern) -and (Test-Redactable $v)) {
                    $p.Value = Add-Secret $childPath (ConvertTo-JsonStringBody $v) $homeDir
                }
            } elseif ($null -ne $v -and -not ($v -is [ValueType])) {
                $p.Value = Protect-JsonNode $v $childPath $isEnv $homeDir
            }
        }
        return $node
    }
    if ($node -is [System.Collections.IList]) {
        for ($i = 0; $i -lt $node.Count; $i++) {
            if ($null -ne $node[$i] -and -not ($node[$i] -is [string]) -and -not ($node[$i] -is [ValueType])) {
                $node[$i] = Protect-JsonNode $node[$i] "$path[$i]" $underEnv $homeDir
            }
        }
    }
    return ,$node
}

# Text-level redaction for JSONC (Zed, VS Code), TOML and PowerShell. Used when a file
# can't be round-tripped through ConvertFrom-Json, plus a known-token safety net.
function Protect-Text([string]$text, [string]$prefix, [string]$kind, [string]$homeDir) {
    if (-not $text) { return $text }
    $h = $homeDir
    $pfx = $prefix

    switch ($kind) {
        'json' {
            $rx = '(?<pre>"(?<k>[^"\\\r\n]*)"\s*:\s*)"(?<v>(?:[^"\\\r\n]|\\.)*)"'
            $text = [regex]::Replace($text, $rx, {
                param($m)
                $k = $m.Groups['k'].Value; $v = $m.Groups['v'].Value
                if ($k -match $script:SecretKeyPattern -and (Test-Redactable $v)) {
                    return $m.Groups['pre'].Value + '"' + (Add-Secret "$pfx.$k" $v $h) + '"'
                }
                return $m.Value
            })
        }
        'toml' {
            $rx = '(?m)^(?<pre>[ \t]*(?<k>[A-Za-z0-9_\-]+)[ \t]*=[ \t]*)(?<q>["''])(?<v>[^"''\r\n]*)\k<q>'
            $text = [regex]::Replace($text, $rx, {
                param($m)
                $k = $m.Groups['k'].Value; $v = $m.Groups['v'].Value; $q = $m.Groups['q'].Value
                if ($k -match $script:SecretKeyPattern -and (Test-Redactable $v)) {
                    return $m.Groups['pre'].Value + $q + (Add-Secret "$pfx.$k" $v $h) + $q
                }
                return $m.Value
            })
        }
        'ps1' {
            $rx = '(?im)^(?<pre>[ \t]*\$env:(?<k>[A-Za-z0-9_]+)[ \t]*=[ \t]*)(?<q>["''])(?<v>[^"''\r\n]*)\k<q>'
            $text = [regex]::Replace($text, $rx, {
                param($m)
                $k = $m.Groups['k'].Value; $v = $m.Groups['v'].Value; $q = $m.Groups['q'].Value
                if (($k -match $script:SecretKeyPattern -or $k -match '(?i)(KEY|TOKEN|SECRET)') -and (Test-Redactable $v)) {
                    return $m.Groups['pre'].Value + $q + (Add-Secret "$pfx.env.$k" $v $h) + $q
                }
                return $m.Value
            })
        }
    }

    foreach ($tp in $script:TokenPatterns) {
        $text = [regex]::Replace($text, $tp, { param($m) Add-Secret "$pfx.token" $m.Value $h })
    }
    return $text
}

function Import-Secrets([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return $false }
    $obj = Read-Text $path | ConvertFrom-Json
    foreach ($p in $obj.PSObject.Properties) {
        $script:Secrets[$p.Name] = [string]$p.Value
        $script:SecretByVal[[string]$p.Value] = $p.Name
    }
    return $true
}

function Export-Secrets([string]$path) {
    $sorted = [ordered]@{}
    foreach ($k in ($script:Secrets.Keys | Sort-Object)) { $sorted[$k] = $script:Secrets[$k] }
    Write-Text $path ((New-Object PSObject -Property $sorted) | ConvertTo-Json -Depth 5)
}

# Fills __SECRET:name__ placeholders, then rewrites home tokens for this machine.
function Resolve-Text([string]$text, [string]$homeDir, [string]$label) {
    if (-not $text) { return $text }
    $missing = New-Object System.Collections.Generic.List[string]
    $text = [regex]::Replace($text, '__SECRET:([A-Za-z0-9_.\-]+?)__', {
        param($m)
        $n = $m.Groups[1].Value
        if ($script:Secrets.Contains($n)) { return $script:Secrets[$n] }
        $missing.Add($n); return $m.Value
    })
    if ($missing.Count -gt 0) {
        Write-Note ("{0}: {1} secret(s) not filled ({2})" -f $label, $missing.Count, (($missing | Select-Object -Unique) -join ', '))
    }
    return (ConvertFrom-Portable $text $homeDir)
}

# ---------------------------------------------------------------- toml (codex)
function Split-Toml([string]$text) {
    $pre = New-Object System.Collections.Generic.List[string]
    $sections = [ordered]@{}
    $cur = $null
    foreach ($line in ($text -split "\r?\n")) {
        if ($line -match '^\s*\[\[?\s*(.+?)\s*\]\]?\s*(#.*)?$') {
            $cur = $Matches[1]
            if (-not $sections.Contains($cur)) { $sections[$cur] = New-Object System.Collections.Generic.List[string] }
            $sections[$cur].Add($line)
            continue
        }
        if ($null -eq $cur) { $pre.Add($line) } else { $sections[$cur].Add($line) }
    }
    [pscustomobject]@{ Pre = $pre; Sections = $sections }
}

# Groups top-level lines into key -> lines (handles multi-line arrays as continuation lines).
function Get-TomlEntries($lines) {
    $entries = [ordered]@{}
    $curKey = $null
    foreach ($l in $lines) {
        if ($l -match '^\s*$' -or $l -match '^\s*#') { continue }
        if ($l -match '^\s*([^=\s#\[][^=]*?)\s*=') {
            $curKey = $Matches[1]
            $entries[$curKey] = New-Object System.Collections.Generic.List[string]
            $entries[$curKey].Add($l)
        } elseif ($null -ne $curKey) {
            $entries[$curKey].Add($l)
        }
    }
    return $entries
}

function Join-Toml($entries, $sections) {
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($k in $entries.Keys) { foreach ($l in $entries[$k]) { $out.Add($l) } }
    foreach ($s in $sections.Keys) {
        $out.Add('')
        $body = @($sections[$s])
        while ($body.Count -gt 1 -and $body[-1] -match '^\s*$') { $body = $body[0..($body.Count - 2)] }
        foreach ($l in $body) { $out.Add($l) }
    }
    return (($out -join "`n").Trim() + "`n")
}
