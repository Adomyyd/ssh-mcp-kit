[CmdletBinding()]
param(
    [string]$OutputDir,

    [string]$Version,

    [switch]$SkillOnly
)

. (Join-Path (Join-Path $PSScriptRoot 'lib') 'Common.ps1')

$skillRoot = $script:SkillRoot
$kitRoot = Split-Path -Parent $skillRoot

if ([string]::IsNullOrWhiteSpace($OutputDir)) {
    $OutputDir = Join-Path (Join-Path (Get-UserHome) '.ssh-mcp') 'dist'
}
if (-not (Test-Path -LiteralPath $OutputDir)) {
    New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
}

if ([string]::IsNullOrWhiteSpace($Version)) {
    $manifestPath = Join-Path $kitRoot 'kit.json'
    if (Test-Path -LiteralPath $manifestPath) {
        $Version = (Read-JsonFile $manifestPath).version
    }
    if ([string]::IsNullOrWhiteSpace($Version)) {
        $Version = '0.0.0'
    }
}

$stamp = Get-Date -Format 'yyyyMMdd'
$stageRoot = Join-Path ([IO.Path]::GetTempPath()) ('ssh-mcp-kit-' + [guid]::NewGuid().ToString('N'))

New-Item -ItemType Directory -Path $stageRoot -Force | Out-Null

try {
    if ($SkillOnly) {
        $zipPath = Join-Path $OutputDir "ssh-mcp-helper-v$Version-$stamp.zip"
        Copy-Item -Path $skillRoot -Destination $stageRoot -Recurse -Force
    }
    else {
        $zipPath = Join-Path $OutputDir "ssh-mcp-kit-v$Version-$stamp.zip"
        $stageDir = Join-Path $stageRoot 'ssh-mcp-kit'
        New-Item -ItemType Directory -Path $stageDir -Force | Out-Null

        Copy-Item -Path $skillRoot -Destination $stageDir -Recurse -Force

        foreach ($fileName in @('README.md', 'install.ps1', 'kit.json', '.gitignore')) {
            $source = Join-Path $kitRoot $fileName
            if (Test-Path -LiteralPath $source) {
                Copy-Item -LiteralPath $source -Destination $stageDir -Force
            }
        }
    }

    if (Test-Path -LiteralPath $zipPath) {
        Remove-Item -LiteralPath $zipPath -Force
    }
    Compress-Archive -Path (Join-Path $stageRoot '*') -DestinationPath $zipPath -CompressionLevel Optimal
    Write-Host "[ok] Package: $zipPath" -ForegroundColor Green
    return $zipPath
}
finally {
    if (Test-Path -LiteralPath $stageRoot) {
        Remove-Item -LiteralPath $stageRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
