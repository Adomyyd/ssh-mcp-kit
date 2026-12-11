[CmdletBinding()]
param(
    [string]$SourceDir,

    [string]$TargetDir,

    [string]$Name = 'default',

    [string]$HostName,

    [int]$Port = 22,

    [string]$Username,

    [string]$PrivateKey,

    [string]$Password,

    [string]$Workspace,

    [ValidateSet('minimal', 'readonly', 'workspace')]
    [string]$Preset = 'workspace',

    [string]$ConfigPath,

    [int]$TimeoutMs = 120000,

    [string]$Apps = 'codex,opencode',

    [switch]$SkipSkill,

    [switch]$SkipNodeCheck,

    [switch]$SkipTest,

    [switch]$OpenLink,

    [switch]$Force
)

. (Join-Path (Join-Path $PSScriptRoot 'lib') 'Common.ps1')

if ([string]::IsNullOrWhiteSpace($SourceDir)) {
    $SourceDir = Split-Path -Parent $PSScriptRoot
}
$SourceDir = Resolve-UserPath $SourceDir
if (-not (Test-Path -LiteralPath (Join-Path $SourceDir 'SKILL.md'))) {
    throw "SourceDir does not look like the ssh-mcp-helper skill (SKILL.md missing): $SourceDir"
}

if ([string]::IsNullOrWhiteSpace($TargetDir)) {
    $TargetDir = Get-SkillInstallDir
}
$TargetDir = Resolve-UserPath $TargetDir

if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
    $ConfigPath = Get-DefaultConfigPath
}
$ConfigPath = Resolve-UserPath $ConfigPath

Write-Host ''
Write-Host '=== ssh-mcp-kit installer ===' -ForegroundColor Cyan

# 1. Node.js
if (-not $SkipNodeCheck) {
    try {
        $nodeVersion = Get-NodeVersion
        $nodeMajor = [int]($nodeVersion.Split('.')[0])
        if ($nodeMajor -lt 18) {
            Write-Warning "Node.js $nodeVersion found, but version 18+ is recommended."
        }
        else {
            Write-Host "[ok] Node.js $nodeVersion"
        }
    }
    catch {
        Write-Warning $_.Exception.Message
    }
}

# 2. Skill
if (-not $SkipSkill) {
    $sourceFull = [IO.Path]::GetFullPath($SourceDir).TrimEnd('\', '/')
    $targetFull = [IO.Path]::GetFullPath($TargetDir).TrimEnd('\', '/')
    if ($sourceFull -eq $targetFull) {
        Write-Host "[ok] Skill already lives at $TargetDir"
    }
    else {
        $parent = Split-Path -Parent $TargetDir
        if ($parent -and -not (Test-Path -LiteralPath $parent)) {
            New-Item -ItemType Directory -Path $parent -Force | Out-Null
        }
        if (Test-Path -LiteralPath $TargetDir) {
            $backup = "$TargetDir.backup-" + (Get-Date -Format 'yyyyMMdd-HHmmss')
            try {
                Rename-Item -LiteralPath $TargetDir -NewName (Split-Path -Leaf $backup)
                Write-Host "[ok] Previous skill backed up: $backup"
            }
            catch {
                Write-Warning "Could not back up the previous skill; overwriting in place. $($_.Exception.Message)"
            }
        }
        New-Item -ItemType Directory -Path $TargetDir -Force | Out-Null
        Copy-Item -Path (Join-Path $SourceDir '*') -Destination $TargetDir -Recurse -Force
        Write-Host "[ok] Skill installed: $TargetDir"
    }
}

# 3. Config
if ($HostName -or $Username) {
    if (-not $HostName -or -not $Username) {
        throw 'To create a connection, provide both -HostName and -Username (plus -PrivateKey or -Password).'
    }

    $configScript = Join-Path $PSScriptRoot 'New-SshMcpConfig.ps1'
    $configParams = @{
        Name       = $Name
        HostName   = $HostName
        Port       = $Port
        Username   = $Username
        Preset     = $Preset
        ConfigPath = $ConfigPath
        TimeoutMs  = $TimeoutMs
        Apps       = $Apps
        NoImportArtifacts = $true
    }
    if ($PrivateKey) { $configParams['PrivateKey'] = $PrivateKey }
    if ($Password) { $configParams['Password'] = $Password }
    if ($Workspace) { $configParams['Workspace'] = $Workspace }
    if ($Force) { $configParams['Force'] = $true }

    & $configScript @configParams
}
elseif (Test-Path -LiteralPath $ConfigPath) {
    Write-Host "[ok] Using existing config: $ConfigPath"
}
else {
    Write-Warning "No config file at $ConfigPath yet."
    Write-Host "    Create one with:"
    Write-Host "      .\scripts\New-SshMcpConfig.ps1 -Name gpu1 -HostName 192.0.2.10 -Username ubuntu -PrivateKey ~/.ssh/id_ed25519 -Workspace /home/ubuntu/project -Preset workspace"
}

# 4. Import artifacts
if (Test-Path -LiteralPath $ConfigPath) {
    $link = New-DeepLink -ConfigPath $ConfigPath -Apps $Apps
    $artifacts = Save-ImportArtifacts -Link $link

    Write-Host ''
    Write-Host 'cc-switch import link:' -ForegroundColor Cyan
    Write-Host $link -ForegroundColor DarkCyan
    Write-Host ''
    Write-Host "[ok] Link file    : $($artifacts.TextPath)"
    Write-Host "[ok] URL shortcut : $($artifacts.ShortcutPath)"

    if ($OpenLink) {
        try {
            Open-DeepLink $link
            Write-Host '[ok] Opened the cc-switch import dialog.' -ForegroundColor Green
        }
        catch {
            Write-Warning "Could not open the deep link automatically: $($_.Exception.Message)"
            Write-Host "     Double-click: $($artifacts.ShortcutPath)"
        }
    }
}

# 5. Verification
if (-not $SkipTest -and (Test-Path -LiteralPath $ConfigPath)) {
    Write-Host ''
    Write-Host 'Running checks...' -ForegroundColor Cyan
    $testScript = Join-Path $PSScriptRoot 'Test-SshMcpConfig.ps1'
    & $testScript -ConfigPath $ConfigPath -Apps $Apps -SkipNetwork
}

Write-Host ''
Write-Host 'Next steps:' -ForegroundColor Yellow
Write-Host '  1. cc-switch -> MCP: confirm the ssh-mcp-server import.'
Write-Host '     Keep the Codex and OpenCode sync switches enabled.'
Write-Host '  2. cc-switch -> Skills: refresh if needed, enable Codex/OpenCode for ssh-mcp-helper.'
Write-Host '  3. Restart OpenCode / Codex, then ask the agent to call list-servers.'
Write-Host ''
