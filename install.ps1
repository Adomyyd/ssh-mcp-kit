[CmdletBinding()]
param(
    [string]$Name = 'default',

    [string]$TargetDir,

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

$installer = Join-Path (Join-Path (Join-Path $PSScriptRoot 'ssh-mcp-helper') 'scripts') 'Install-SshMcp.ps1'
if (-not (Test-Path -LiteralPath $installer)) {
    throw "Installer not found: $installer"
}

$forward = @{}
foreach ($key in $PSBoundParameters.Keys) {
    $forward[$key] = $PSBoundParameters[$key]
}
$forward['SourceDir'] = Join-Path $PSScriptRoot 'ssh-mcp-helper'

& $installer @forward
