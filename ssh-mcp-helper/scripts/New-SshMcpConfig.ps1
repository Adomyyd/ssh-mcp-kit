[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^[A-Za-z0-9._-]+$')]
    [string]$Name,

    [Parameter(Mandatory = $true)]
    [Alias('Host')]
    [string]$HostName,

    [int]$Port = 22,

    [Parameter(Mandatory = $true)]
    [string]$Username,

    [string]$PrivateKey,

    [string]$Password,

    [string]$Workspace,

    [ValidateSet('minimal', 'readonly', 'workspace')]
    [string]$Preset = 'workspace',

    [string]$ConfigPath,

    [int]$TimeoutMs = 120000,

    [string]$Apps = 'codex,opencode',

    [switch]$Force,

    [switch]$NoImportArtifacts
)

. (Join-Path (Join-Path $PSScriptRoot 'lib') 'Common.ps1')

if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
    $ConfigPath = Get-DefaultConfigPath
}

function Assert-PosixAbsolutePath {
    param([string]$Path, [string]$Label)
    if ([string]::IsNullOrWhiteSpace($Path)) {
        throw "$Label is required for preset '$Preset'."
    }
    if (-not $Path.StartsWith('/')) {
        throw "$Label must be an absolute POSIX path such as /home/user/project. Got: $Path"
    }
    if ($Path -match '\.\.') {
        throw "$Label must not contain '..': $Path"
    }
    if ($Path.Length -gt 1 -and $Path.EndsWith('/')) {
        $Path = $Path.TrimEnd('/')
    }
    return $Path
}

if ($Port -lt 1 -or $Port -gt 65535) { throw "Port must be between 1 and 65535. Got: $Port" }
if ($TimeoutMs -lt 1000) { throw "TimeoutMs must be at least 1000. Got: $TimeoutMs" }
if ([string]::IsNullOrWhiteSpace($PrivateKey) -and [string]::IsNullOrWhiteSpace($Password)) {
    throw 'Provide either -PrivateKey or -Password.'
}

if ($Workspace) {
    $Workspace = Assert-PosixAbsolutePath -Path $Workspace -Label 'Workspace'
}
elseif ($Preset -eq 'workspace') {
    throw "Preset 'workspace' requires -Workspace, for example: -Workspace /home/ubuntu/project"
}

$ConfigPath = Resolve-UserPath $ConfigPath

$presetObject = Read-JsonFile (Get-PresetPath $Preset)

$wsEscaped = ''
$wsNoSlash = ''
if ($Workspace) {
    $wsEscaped = [regex]::Escape($Workspace)
    $wsNoSlash = $wsEscaped.TrimStart('/')
}

$whitelist = @()
foreach ($pattern in @($presetObject.whitelist)) {
    if ($pattern.Contains('{{WS}}') -or $pattern.Contains('{{WS_NOSLASH}}')) {
        if (-not $Workspace) { continue }
        $pattern = $pattern.Replace('{{WS}}', $wsEscaped).Replace('{{WS_NOSLASH}}', $wsNoSlash)
    }
    $whitelist += $pattern
}

$regexErrors = @()
$regexErrors += Test-RegexList -Patterns $whitelist -Label 'whitelist'
$regexErrors += Test-RegexList -Patterns @($presetObject.blacklist) -Label 'blacklist'
if ($regexErrors.Count -gt 0) {
    throw ($regexErrors -join [Environment]::NewLine)
}

$server = [ordered]@{
    host             = $HostName
    port             = $Port
    username         = $Username
    commandTimeoutMs = $TimeoutMs
}

if ($PrivateKey) {
    $resolvedKey = Resolve-UserPath $PrivateKey
    $server.privateKey = $resolvedKey
    if (-not (Test-Path -LiteralPath $resolvedKey)) {
        Write-Warning "Private key not found on this machine: $resolvedKey"
    }
}
if ($Password) {
    $server.password = $Password
    Write-Warning 'The password is stored as plaintext in the config file. Prefer -PrivateKey when possible.'
}

if ($Workspace) {
    $server.allowedRemotePaths = @($Workspace)
}
else {
    Write-Warning 'No -Workspace given: allowedRemotePaths is omitted, so SFTP upload/download may reach any remote path.'
}

$server.commandWhitelist = $whitelist
$server.commandBlacklist = @($presetObject.blacklist)

$existing = [ordered]@{}
if (Test-Path -LiteralPath $ConfigPath) {
    $existingObject = Read-JsonFile $ConfigPath
    if ($existingObject -isnot [System.Management.Automation.PSCustomObject]) {
        throw "Existing config is not a JSON object: $ConfigPath"
    }
    foreach ($property in $existingObject.PSObject.Properties) {
        $existing[$property.Name] = $property.Value
    }
}

if ($existing.Contains($Name) -and -not $Force) {
    throw "Server '$Name' already exists in $ConfigPath. Re-run with -Force to overwrite it."
}

$existing[$Name] = $server
Write-JsonFile -Path $ConfigPath -Object $existing

Write-Host ''
Write-Host "Config written : $ConfigPath" -ForegroundColor Green
Write-Host "Server         : $Name ($Username@$HostName`:$Port)"
Write-Host "Preset         : $Preset"
Write-Host "Whitelist rules: $($whitelist.Count)"
Write-Host "Blacklist rules: $(@($presetObject.blacklist).Count)"

$link = New-DeepLink -ConfigPath $ConfigPath -Apps $Apps
Write-Host ''
Write-Host 'cc-switch import link:' -ForegroundColor Cyan
Write-Host $link -ForegroundColor DarkCyan

if (-not $NoImportArtifacts) {
    $artifacts = Save-ImportArtifacts -Link $link
    Write-Host ''
    Write-Host "Link saved to  : $($artifacts.TextPath)"
    Write-Host "Shortcut saved : $($artifacts.ShortcutPath)"
}

Write-Host ''
Write-Host 'Next: open the link (or the .url shortcut) and confirm the import in cc-switch.' -ForegroundColor Yellow
