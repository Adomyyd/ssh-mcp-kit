[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string]$TargetDir,

    [string]$ConfigPath,

    [switch]$RemoveConfig,

    [switch]$Permanent,

    [switch]$Force
)

. (Join-Path (Join-Path $PSScriptRoot 'lib') 'Common.ps1')

if ([string]::IsNullOrWhiteSpace($TargetDir)) {
    $TargetDir = Get-SkillInstallDir
}
$TargetDir = Resolve-UserPath $TargetDir

if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
    $ConfigPath = Get-DefaultConfigPath
}
$ConfigPath = Resolve-UserPath $ConfigPath

Write-Host ''
Write-Host '=== ssh-mcp-kit uninstaller ===' -ForegroundColor Cyan

if (Test-Path -LiteralPath $TargetDir) {
    if ($PSCmdlet.ShouldProcess($TargetDir, 'Remove installed skill')) {
        if ($Permanent -and $Force) {
            Remove-Item -LiteralPath $TargetDir -Recurse -Force
            Write-Host "[ok] Skill deleted: $TargetDir"
        }
        else {
            $removedRoot = Join-Path (Join-Path (Get-UserHome) '.ssh-mcp') 'removed'
            if (-not (Test-Path -LiteralPath $removedRoot)) {
                New-Item -ItemType Directory -Path $removedRoot -Force | Out-Null
            }
            $destination = Join-Path $removedRoot ('ssh-mcp-helper-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
            Move-Item -LiteralPath $TargetDir -Destination $destination
            Write-Host "[ok] Skill moved to: $destination"
            Write-Host '     Re-run with -Permanent -Force to delete it instead.'
        }
    }
}
else {
    Write-Host "[ok] Skill is not installed at $TargetDir"
}

if ($RemoveConfig -and (Test-Path -LiteralPath $ConfigPath)) {
    if ($PSCmdlet.ShouldProcess($ConfigPath, 'Archive connection config')) {
        $backup = "$ConfigPath.bak-" + (Get-Date -Format 'yyyyMMdd-HHmmss')
        Move-Item -LiteralPath $ConfigPath -Destination $backup
        Write-Host "[ok] Config archived: $backup"
    }
}

Write-Host ''
Write-Host 'Manual cleanup in cc-switch:' -ForegroundColor Yellow
Write-Host '  1. MCP page: remove ssh-mcp-server (or disable its Codex/OpenCode switches).'
Write-Host '  2. Skills page: disable or remove ssh-mcp-helper.'
Write-Host '  3. Restart OpenCode / Codex.'
Write-Host ''
