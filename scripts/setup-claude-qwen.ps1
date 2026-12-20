#requires -Version 5.1
# Configure the local Qwen4 engine provider for Claude Code and Claude Desktop (Windows).
# Saves engine settings to %USERPROFILE%\.claude-runners\qwen.json, adds launchers
# (claude-qwen, claude-desktop-qwen, claude-multi) and adds a "Qwen (local)" entry to
# Claude Desktop's third-party configLibrary without touching the DeepSeek entry.

param(
    [string]$StartScript = '',
    [string]$VisionStartScript = '',
    [string]$StopScript = '',
    [string]$BaseUrl = 'http://127.0.0.1:8092',
    [string]$Model = 'qwen4-35b-a3b-unsloth-ud-q4_k_m',
    [switch]$AddToPath
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'claude-common.ps1')

function Write-Step([string]$Message) {
    Write-Host ""
    Write-Host "==> $Message" -ForegroundColor Cyan
}

Write-Step "Saving local Qwen engine configuration"
$existing = Get-QwenConfig
if ([string]::IsNullOrWhiteSpace($StartScript) -and -not [string]::IsNullOrWhiteSpace($existing.startScript)) { $StartScript = $existing.startScript }
if ([string]::IsNullOrWhiteSpace($VisionStartScript) -and -not [string]::IsNullOrWhiteSpace($existing.visionStartScript)) { $VisionStartScript = $existing.visionStartScript }
if ([string]::IsNullOrWhiteSpace($StopScript) -and -not [string]::IsNullOrWhiteSpace($existing.stopScript)) { $StopScript = $existing.stopScript }

if (-not [string]::IsNullOrWhiteSpace($StartScript) -and -not (Test-Path -LiteralPath $StartScript)) {
    Write-Warning "Start script not found: $StartScript (Claude Code will require the engine to be started manually)."
}
if (-not [string]::IsNullOrWhiteSpace($VisionStartScript) -and -not (Test-Path -LiteralPath $VisionStartScript)) {
    Write-Warning "Vision start script not found: $VisionStartScript (the vision launcher will require the engine to be started manually)."
}
$qwenConfig = [pscustomobject]@{
    baseUrl           = $BaseUrl.TrimEnd('/')
    model             = $Model
    startScript       = $StartScript
    visionStartScript = $VisionStartScript
    stopScript        = $StopScript
}
$configDir = Join-Path $env:USERPROFILE '.claude-runners'
if (-not (Test-Path -LiteralPath $configDir)) { New-Item -ItemType Directory -Path $configDir -Force | Out-Null }
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$qwenConfigPath = Get-QwenConfigPath
[System.IO.File]::WriteAllText($qwenConfigPath, (($qwenConfig | ConvertTo-Json -Depth 6) + "`n"), $utf8NoBom)
Write-Host "Wrote $qwenConfigPath"
Write-Host "Base URL : $($qwenConfig.baseUrl)"
Write-Host "Model    : $($qwenConfig.model)"
if ($qwenConfig.startScript) { Write-Host "Start    : $($qwenConfig.startScript)" }
if ($qwenConfig.visionStartScript) { Write-Host "Vision   : $($qwenConfig.visionStartScript)" }
if ($qwenConfig.stopScript) { Write-Host "Stop     : $($qwenConfig.stopScript)" }

Write-Step "Creating launchers"
$binDir = Join-Path $configDir 'bin'
if (-not (Test-Path -LiteralPath $binDir)) { New-Item -ItemType Directory -Path $binDir -Force | Out-Null }
$launchers = @{
    'claude-qwen.cmd' = "`"$PSScriptRoot\run-claude.ps1`" qwen %*"
    'claude-qwen-vision.cmd' = "`"$PSScriptRoot\run-claude.ps1`" qwen-vision %*"
    'claude-desktop-qwen.cmd' = "`"$PSScriptRoot\run-claude-desktop.ps1`" qwen %*"
    'claude-desktop-qwen-vision.cmd' = "`"$PSScriptRoot\run-claude-desktop.ps1`" qwen-vision %*"
    'claude-multi.cmd' = "`"$PSScriptRoot\run-claude-multi.ps1`" %*"
}
foreach ($entry in $launchers.GetEnumerator()) {
    $content = "@echo off`r`npowershell -NoProfile -ExecutionPolicy Bypass -File $($entry.Value)`r`n"
    $target = Join-Path $binDir $entry.Key
    [System.IO.File]::WriteAllText($target, $content, $utf8NoBom)
    Write-Host "Created $target"
}

if ($AddToPath) {
    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    if ($null -eq $userPath) { $userPath = '' }
    if (($userPath -split ';') -notcontains $binDir) {
        $newPath = (@(($userPath -split ';') | Where-Object { $_ -ne '' }) + $binDir) -join ';'
        [Environment]::SetEnvironmentVariable('Path', $newPath, 'User')
        Write-Host "Added $binDir to the user PATH."
    }
    if (($env:Path -split ';') -notcontains $binDir) { $env:Path = "$env:Path;$binDir" }
}

Write-Step "Configuring Claude Desktop for local Qwen"
$desktopAvailable = (Test-Path -LiteralPath (Join-Path $env:LOCALAPPDATA 'Claude-3p')) -or [bool](Get-StartApps -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq 'Claude' } | Select-Object -First 1)
if ($desktopAvailable) {
    $lib = Join-Path $env:LOCALAPPDATA 'Claude-3p\configLibrary'
    if (-not (Test-Path -LiteralPath $lib)) { New-Item -ItemType Directory -Path $lib -Force | Out-Null }
    $metaPath = Join-Path $lib '_meta.json'
    $meta = $null
    $entry = $null
    $entryId = $null
    if (Test-Path -LiteralPath $metaPath) {
        try {
            $meta = [System.IO.File]::ReadAllText($metaPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
            if ($null -ne $meta.entries) {
                foreach ($e in @($meta.entries)) {
                    if ($e.name -eq 'Qwen (local)' -and [string]$e.id -match '^[a-f0-9-]{36}$') { $entryId = [string]$e.id; break }
                }
            }
            if ($entryId) {
                $p = Join-Path $lib "$entryId.json"
                if (Test-Path -LiteralPath $p) {
                    $entry = [System.IO.File]::ReadAllText($p, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
                }
            }
        } catch {
            $meta = $null
        }
    }
    if (-not $entry) {
        $entry = [pscustomobject]@{}
        if (-not $entryId) { $entryId = [guid]::NewGuid().ToString() }
        if ($null -eq $meta) {
            $meta = [pscustomobject]@{
                appliedId = $entryId
                entries = @([pscustomobject]@{ id = $entryId; name = 'Qwen (local)' })
            }
        }
    }
    if ($null -eq $meta.entries) { $meta | Add-Member -NotePropertyName 'entries' -NotePropertyValue @() -Force }
    $entries = @($meta.entries)
    if (-not ($entries | Where-Object { $_.name -eq 'Qwen (local)' -or $_.id -eq $entryId })) {
        $entries += [pscustomobject]@{ id = $entryId; name = 'Qwen (local)' }
    } else {
        $entries = @($entries | ForEach-Object {
            if ($_.name -eq 'Qwen (local)' -or $_.id -eq $entryId) { [pscustomobject]@{ id = $entryId; name = 'Qwen (local)' } } else { $_ }
        })
    }
    $meta | Add-Member -NotePropertyName 'entries' -NotePropertyValue $entries -Force
    if ([string]::IsNullOrWhiteSpace([string]$meta.appliedId)) {
        $meta | Add-Member -NotePropertyName 'appliedId' -NotePropertyValue $entryId -Force
    }

    Set-JsonProperty $entry 'inferenceProvider' 'gateway'
    Set-JsonProperty $entry 'inferenceCredentialKind' 'static'
    Set-JsonProperty $entry 'inferenceGatewayBaseUrl' $qwenConfig.baseUrl
    Set-JsonProperty $entry 'inferenceGatewayApiKey' 'strata-local'
    Set-JsonProperty $entry 'inferenceGatewayAuthScheme' 'bearer'
    Set-JsonProperty $entry 'modelDiscoveryEnabled' $false
    Set-JsonProperty $entry 'modelPrefer1mContext' $false
    Set-JsonProperty $entry 'inferenceModels' @(
        [pscustomobject]@{ name = 'claude-sonnet-5'; labelOverride = 'Qwen4 35B A3B (local)'; supports1m = $false; prefer1m = $false }
    )
    Set-JsonProperty $entry 'inferenceModelPricingEnabled' $false
    Set-JsonProperty $entry 'deploymentMode' '3p'
    Set-JsonProperty $entry 'disableDeploymentModeChooser' $true
    Set-JsonProperty $entry 'builtinBrowserEnabled' $true
    Set-JsonProperty $entry 'isDesktopExtensionEnabled' $true

    $entryPath = Join-Path $lib "$entryId.json"
    [System.IO.File]::WriteAllText($entryPath, (($entry | ConvertTo-Json -Depth 20) + "`n"), $utf8NoBom)
    [System.IO.File]::WriteAllText($metaPath, (($meta | ConvertTo-Json -Depth 20) + "`n"), $utf8NoBom)
    Write-Host "Wrote Qwen (local) entry: $entryPath"
} else {
    Write-Host "Claude Desktop was not found; skipped desktop configuration."
}

Write-Step "Done"
Write-Host "Run Claude Code with local Qwen:"
Write-Host "  claude-qwen"
Write-Host "  claude-qwen-vision           (separate engine arm with CPU vision reader; supports images)"
Write-Host "Run Claude Desktop with local Qwen:"
Write-Host "  claude-desktop-qwen"
Write-Host "  claude-desktop-qwen-vision   (starts/switches to the vision engine arm)"
Write-Host "Run Anthropic + DeepSeek + local Qwen Claude Code windows together:"
Write-Host "  claude-multi"
Write-Host ""
Write-Host "If the engine is stopped, claude-qwen / claude-qwen-vision start it with the configured start script (1-3 min)."
Write-Host "The vision launcher stops a text-only Qwen engine first, then starts the vision config."
