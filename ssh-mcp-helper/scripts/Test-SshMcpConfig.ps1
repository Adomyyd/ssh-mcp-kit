[CmdletBinding()]
param(
    [string]$ConfigPath,

    [string]$Apps = 'codex,opencode',

    [switch]$SkipNetwork
)

. (Join-Path (Join-Path $PSScriptRoot 'lib') 'Common.ps1')

if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
    $ConfigPath = Get-DefaultConfigPath
}
$ConfigPath = Resolve-UserPath $ConfigPath

$results = New-Object System.Collections.Generic.List[object]

function Add-Result {
    param([string]$Level, [string]$Message)
    $results.Add([pscustomobject]@{ Level = $Level; Message = $Message })
}

function Test-TcpPort {
    param([string]$TargetHost, [int]$TargetPort, [int]$TimeoutMs = 3000)
    $client = New-Object Net.Sockets.TcpClient
    try {
        $task = $client.ConnectAsync($TargetHost, $TargetPort)
        if (-not $task.Wait($TimeoutMs)) { return $false }
        return $client.Connected
    }
    catch {
        return $false
    }
    finally {
        $client.Dispose()
    }
}

# 1. Node.js
try {
    $nodeVersion = Get-NodeVersion
    $nodeMajor = [int]($nodeVersion.Split('.')[0])
    if ($nodeMajor -lt 18) {
        Add-Result 'Fail' "Node.js $nodeVersion is too old; version 18+ is required."
    }
    else {
        Add-Result 'Pass' "Node.js $nodeVersion"
    }
}
catch {
    Add-Result 'Fail' $_.Exception.Message
}

# 2. Config file
$config = $null
if (-not (Test-Path -LiteralPath $ConfigPath)) {
    Add-Result 'Fail' "Config file not found: $ConfigPath"
}
else {
    try {
        $config = Read-JsonFile $ConfigPath
        Add-Result 'Pass' "Config parsed: $ConfigPath"
    }
    catch {
        Add-Result 'Fail' "Config is not valid JSON: $($_.Exception.Message)"
    }
}

if ($config) {
    if ($config -isnot [System.Management.Automation.PSCustomObject]) {
        Add-Result 'Fail' 'Config root must be a JSON object keyed by connection name.'
        $config = $null
    }
}

if ($config) {
    $servers = @($config.PSObject.Properties)
    if ($servers.Count -eq 0) {
        Add-Result 'Fail' 'Config contains no connections.'
    }

    foreach ($entry in $servers) {
        $serverName = $entry.Name
        $server = $entry.Value
        $prefix = "[$serverName] "

        if (-not $server.host) { Add-Result 'Fail' ($prefix + 'host is missing.') }
        elseif (-not $SkipNetwork) {
            $targetPort = if ($server.port) { [int]$server.port } else { 22 }
            if (Test-TcpPort -TargetHost $server.host -TargetPort $targetPort) {
                Add-Result 'Pass' ($prefix + "TCP $($server.host):$targetPort reachable.")
            }
            else {
                Add-Result 'Warn' ($prefix + "TCP $($server.host):$targetPort not reachable (VPN/firewall/alias?).")
            }
        }

        if (-not $server.username) { Add-Result 'Fail' ($prefix + 'username is missing.') }

        $hasAuth = $false
        if ($server.password) { $hasAuth = $true }
        if ($server.agent) { $hasAuth = $true }
        if ($server.privateKey) {
            $hasAuth = $true
            $keyPath = Resolve-UserPath $server.privateKey
            if (Test-Path -LiteralPath $keyPath) {
                Add-Result 'Pass' ($prefix + "Private key found: $keyPath")
            }
            else {
                Add-Result 'Warn' ($prefix + "Private key not found: $keyPath")
            }
        }
        if (-not $hasAuth) {
            Add-Result 'Fail' ($prefix + 'No authentication configured (password/privateKey/agent).')
        }

        if ($server.port -and ([int]$server.port -lt 1 -or [int]$server.port -gt 65535)) {
            Add-Result 'Fail' ($prefix + "port is out of range: $($server.port)")
        }

        if ($server.commandWhitelist) {
            $errors = Test-RegexList -Patterns @($server.commandWhitelist) -Label ($prefix + 'whitelist')
            if ($errors.Count -gt 0) { $errors | ForEach-Object { Add-Result 'Fail' $_ } }
            else { Add-Result 'Pass' ($prefix + "whitelist regexes compile ($(@($server.commandWhitelist).Count) rules).") }
        }
        else {
            Add-Result 'Warn' ($prefix + 'No commandWhitelist: any command can run on this host.')
        }

        if ($server.commandBlacklist) {
            $errors = Test-RegexList -Patterns @($server.commandBlacklist) -Label ($prefix + 'blacklist')
            if ($errors.Count -gt 0) { $errors | ForEach-Object { Add-Result 'Fail' $_ } }
            else { Add-Result 'Pass' ($prefix + 'blacklist regexes compile.') }
        }

        if ($server.allowedRemotePaths) {
            foreach ($allowedPath in @($server.allowedRemotePaths)) {
                if (-not $allowedPath.StartsWith('/')) {
                    Add-Result 'Fail' ($prefix + "allowedRemotePaths must be POSIX absolute: $allowedPath")
                }
            }
        }
        else {
            Add-Result 'Warn' ($prefix + 'No allowedRemotePaths: SFTP upload/download may reach any remote path.')
        }

        if ($server.transportMode -eq 'shell') {
            Add-Result 'Warn' ($prefix + "transportMode=shell: upload/download are unavailable in this mode.")
        }
    }
}

# 3. Skill installation
$skillDir = Get-SkillInstallDir
$skillFile = Join-Path $skillDir 'SKILL.md'
if (Test-Path -LiteralPath $skillFile) {
    Add-Result 'Pass' "Skill installed: $skillDir"
}
else {
    Add-Result 'Warn' "Skill not installed yet: $skillDir (run Install-SshMcp.ps1)"
}

# 4. Deep link
try {
    $link = New-DeepLink -ConfigPath $ConfigPath -Apps $Apps
    if ($link.StartsWith('ccswitch://v1/import?resource=mcp&') -and $link.Length -lt 8000) {
        Add-Result 'Pass' "cc-switch import link generated ($($link.Length) chars)."
    }
    else {
        Add-Result 'Fail' 'Generated cc-switch link looks invalid.'
    }
}
catch {
    Add-Result 'Fail' "Could not generate cc-switch link: $($_.Exception.Message)"
}

$pass = @($results | Where-Object { $_.Level -eq 'Pass' }).Count
$warn = @($results | Where-Object { $_.Level -eq 'Warn' }).Count
$fail = @($results | Where-Object { $_.Level -eq 'Fail' }).Count

Write-Host ''
foreach ($result in $results) {
    switch ($result.Level) {
        'Pass' { Write-Host ("  [PASS] " + $result.Message) -ForegroundColor Green }
        'Warn' { Write-Host ("  [WARN] " + $result.Message) -ForegroundColor Yellow }
        'Fail' { Write-Host ("  [FAIL] " + $result.Message) -ForegroundColor Red }
    }
}
Write-Host ''
Write-Host "Summary: $pass passed, $warn warnings, $fail failed." -ForegroundColor Cyan

if ($fail -gt 0) { exit 1 }
exit 0
