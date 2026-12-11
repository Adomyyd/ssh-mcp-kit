# Common helpers for ssh-mcp-kit.
# Intentionally ASCII-only so Windows PowerShell 5.1 parses it correctly
# regardless of the active code page.

$ErrorActionPreference = 'Stop'

$script:SkillRoot   = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$script:SkillName   = 'ssh-mcp-helper'
$script:ServerId    = 'ssh-mcp-server'
$script:NpmPackage  = '@fangjunjie/ssh-mcp-server'

function Get-UserHome {
    if ($env:USERPROFILE) { return $env:USERPROFILE }
    if ($HOME) { return $HOME }
    return [Environment]::GetFolderPath('UserProfile')
}

function Resolve-UserPath {
    param([Parameter(Mandatory = $true)][string]$Path)

    $p = [Environment]::ExpandEnvironmentVariables($Path.Trim())
    if ($p -eq '~') { return (Get-UserHome) }
    if ($p.StartsWith('~/') -or $p.StartsWith('~\')) {
        $p = Join-Path (Get-UserHome) $p.Substring(2)
    }
    if (-not [IO.Path]::IsPathRooted($p)) {
        $p = Join-Path (Get-Location).Path $p
    }
    return [IO.Path]::GetFullPath($p)
}

function Get-DefaultConfigPath {
    return (Join-Path (Join-Path (Get-UserHome) '.ssh-mcp') 'ssh-mcp-config.json')
}

function Get-DefaultImportDir {
    return (Join-Path (Join-Path (Get-UserHome) '.ssh-mcp') 'import')
}

function Get-SkillInstallDir {
    return (Join-Path (Join-Path (Join-Path (Get-UserHome) '.agents') 'skills') $script:SkillName)
}

function Read-JsonFile {
    param([Parameter(Mandatory = $true)][string]$Path)
    $raw = [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8)
    return ($raw | ConvertFrom-Json)
}

function Write-JsonFile {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][object]$Object
    )
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    $json = $Object | ConvertTo-Json -Depth 30
    [IO.File]::WriteAllText($Path, $json + [Environment]::NewLine, [Text.UTF8Encoding]::new($false))
}

function Get-PresetPath {
    param([Parameter(Mandatory = $true)][string]$Name)
    $path = Join-Path (Join-Path (Join-Path $script:SkillRoot 'assets') 'profiles') ($Name + '.json')
    if (-not (Test-Path -LiteralPath $path)) {
        throw "Unknown preset '$Name'. Available presets: minimal, readonly, workspace."
    }
    return $path
}

function New-DeepLink {
    param(
        [Parameter(Mandatory = $true)][string]$ConfigPath,
        [string]$Apps = 'codex,opencode',
        [string]$ServerId = $script:ServerId
    )

    $mcp = [ordered]@{
        mcpServers = [ordered]@{
            $ServerId = [ordered]@{
                command = 'npx'
                args    = @('-y', $script:NpmPackage, '--config-file', $ConfigPath)
            }
        }
    }

    $json = $mcp | ConvertTo-Json -Depth 10 -Compress
    $b64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($json))
    $encoded = [uri]::EscapeDataString($b64)
    return "ccswitch://v1/import?resource=mcp&apps=$Apps&config=$encoded"
}

function Save-ImportArtifacts {
    param(
        [Parameter(Mandatory = $true)][string]$Link,
        [string]$Directory = (Get-DefaultImportDir)
    )

    if (-not (Test-Path -LiteralPath $Directory)) {
        New-Item -ItemType Directory -Path $Directory -Force | Out-Null
    }

    $txtPath = Join-Path $Directory 'deep-link.txt'
    [IO.File]::WriteAllText($txtPath, $Link, [Text.UTF8Encoding]::new($false))

    $urlPath = Join-Path $Directory 'ssh-mcp-import.url'
    $urlBody = "[InternetShortcut]$([Environment]::NewLine)URL=$Link$([Environment]::NewLine)"
    [IO.File]::WriteAllText($urlPath, $urlBody, [Text.Encoding]::ASCII)

    return [pscustomobject]@{
        TextPath     = $txtPath
        ShortcutPath = $urlPath
    }
}

function Open-DeepLink {
    param([Parameter(Mandatory = $true)][string]$Link)

    if ($env:OS -eq 'Windows_NT') {
        Start-Process -FilePath $Link
        return
    }
    if ($PSVersionTable.PSVersion.Major -ge 6 -and $IsMacOS) {
        & open $Link
        return
    }
    & xdg-open $Link
}

function Get-NodeVersion {
    $cmd = Get-Command node -ErrorAction SilentlyContinue
    if (-not $cmd) {
        throw 'Node.js was not found in PATH. Install Node.js 18+ first: https://nodejs.org/'
    }
    $version = (& node -v).Trim()
    return $version.TrimStart('v')
}

function Test-RegexList {
    param(
        [string[]]$Patterns,
        [string]$Label = 'pattern'
    )
    $errors = @()
    foreach ($pattern in $Patterns) {
        try {
            $null = [regex]$pattern
        }
        catch {
            $errors += "Invalid $Label regex: $pattern"
        }
    }
    return $errors
}

function Get-PlatformName {
    if ($env:OS -eq 'Windows_NT') { return 'Windows' }
    if ($PSVersionTable.PSVersion.Major -ge 6 -and $IsMacOS) { return 'macOS' }
    return 'Linux'
}
