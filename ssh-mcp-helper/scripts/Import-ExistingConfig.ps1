[CmdletBinding()]
param(
    [string]$FromPath,

    [string]$ToPath,

    [string]$Apps = 'codex,opencode',

    [switch]$FixMissingPrivateKeys,

    [switch]$OpenLink,

    [switch]$Force
)

. (Join-Path (Join-Path $PSScriptRoot 'lib') 'Common.ps1')

if ([string]::IsNullOrWhiteSpace($FromPath)) {
    $FromPath = Join-Path (Join-Path (Get-UserHome) '.cc-switch') 'ssh-mcp-config.json'
}
$FromPath = Resolve-UserPath $FromPath

if ([string]::IsNullOrWhiteSpace($ToPath)) {
    $ToPath = Get-DefaultConfigPath
}
$ToPath = Resolve-UserPath $ToPath

if (-not (Test-Path -LiteralPath $FromPath)) {
    throw "Source config not found: $FromPath"
}
if ((Test-Path -LiteralPath $ToPath) -and -not $Force) {
    throw "Target already exists: $ToPath. Re-run with -Force to overwrite it."
}

$source = Read-JsonFile $FromPath
if ($source -isnot [System.Management.Automation.PSCustomObject]) {
    throw "Source config must be a JSON object keyed by connection name: $FromPath"
}

$servers = @($source.PSObject.Properties)
if ($servers.Count -eq 0) {
    throw "Source config contains no connections: $FromPath"
}

$fixed = @()
foreach ($entry in $servers) {
    $server = $entry.Value
    if (-not $server.privateKey) { continue }

    $current = Resolve-UserPath $server.privateKey
    if (Test-Path -LiteralPath $current) { continue }

    if ($FixMissingPrivateKeys) {
        $candidate = Join-Path (Join-Path (Get-UserHome) '.ssh') (Split-Path -Leaf $current)
        if (Test-Path -LiteralPath $candidate) {
            $server.privateKey = $candidate
            $fixed += "$($entry.Name): $current -> $candidate"
        }
        else {
            Write-Warning "[$($entry.Name)] Private key not found and no fallback in ~/.ssh: $current"
        }
    }
    else {
        Write-Warning "[$($entry.Name)] Private key not found: $current (use -FixMissingPrivateKeys to retry ~/.ssh)"
    }
}

Write-JsonFile -Path $ToPath -Object $source

Write-Host ''
Write-Host "[ok] Migrated $($servers.Count) connection(s)" -ForegroundColor Green
Write-Host "     From: $FromPath"
Write-Host "     To  : $ToPath"
foreach ($line in $fixed) {
    Write-Host "     Fixed private key: $line"
}

$link = New-DeepLink -ConfigPath $ToPath -Apps $Apps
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
    }
}
