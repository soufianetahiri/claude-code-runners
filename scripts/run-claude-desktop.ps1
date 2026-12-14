#requires -Version 5.1
# Launch the Claude Desktop app in either DeepSeek (gateway) or Anthropic (Claude.ai) mode.
# Switches deploymentMode in the Claude Desktop local third-party config and restarts the app if needed.
# Usage: run-claude-desktop.ps1 <anthropic|deepseek>

$ErrorActionPreference = 'Stop'

function Show-Usage {
    Write-Host @"
Usage: run-claude-desktop.ps1 <anthropic|deepseek>

Modes:
  deepseek    Claude Desktop uses the DeepSeek Anthropic-compatible gateway (deploymentMode=3p)
  anthropic   Claude Desktop uses Claude.ai sign-in (deploymentMode=1p)

The script updates the applied entry in %LOCALAPPDATA%\Claude-3p\configLibrary and restarts
Claude Desktop if the deployment mode changed.
"@
}

function Get-ClaudeDesktopProcesses {
    $result = @()
    foreach ($proc in @(Get-Process -Name 'claude' -ErrorAction SilentlyContinue)) {
        $path = $null
        try { $path = $proc.Path } catch { }
        if (($path -and $path -like '*\WindowsApps\Claude_*') -or $proc.MainWindowTitle -eq 'Claude') {
            $result += $proc
        }
    }
    return $result
}

function Stop-ClaudeDesktop {
    $procs = @(Get-ClaudeDesktopProcesses)
    if ($procs.Count -eq 0) { return }
    foreach ($proc in $procs) {
        if ($proc.MainWindowHandle -ne 0) {
            try { $proc.CloseMainWindow() | Out-Null } catch { }
        }
    }
    Start-Sleep -Seconds 4
    foreach ($proc in @(Get-ClaudeDesktopProcesses)) {
        try { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue } catch { }
    }
    Start-Sleep -Seconds 2
}

function Get-ClaudeDesktopAppId {
    if ($env:CLAUDE_DESKTOP_APP_ID) { return $env:CLAUDE_DESKTOP_APP_ID }
    $startApp = Get-StartApps -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq 'Claude' } | Select-Object -First 1
    if ($startApp -and $startApp.AppID) { return $startApp.AppID }
    $pkg = Get-AppxPackage -Name 'Claude*' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($pkg) { return "$($pkg.PackageFamilyName)!Claude" }
    return $null
}

function Start-ClaudeDesktop {
    $appId = Get-ClaudeDesktopAppId
    if (-not $appId) {
        throw "Claude Desktop app was not found. Install it from https://claude.com/download, then retry."
    }
    Start-Process "shell:AppsFolder\$appId"
}

$all = @($args)
if ($all.Count -eq 0 -or $all[0] -in @('-h', '--help', 'help')) {
    Show-Usage
    exit 0
}
$mode = ([string]$all[0]).ToLowerInvariant()
if ($mode -notin @('anthropic', 'deepseek')) {
    [Console]::Error.WriteLine("Unknown mode '$mode'. Use 'anthropic' or 'deepseek'.")
    Show-Usage
    exit 2
}

$lib = Join-Path $env:LOCALAPPDATA 'Claude-3p\configLibrary'
$metaPath = Join-Path $lib '_meta.json'

if (-not (Test-Path -LiteralPath $metaPath)) {
    if ($mode -eq 'deepseek') {
        [Console]::Error.WriteLine("Claude Desktop is not configured for DeepSeek yet. Run scripts/setup-claude-desktop.ps1 first.")
        exit 2
    }
    Write-Host "Launching Claude Desktop in Anthropic mode..."
    Start-ClaudeDesktop
    exit 0
}

$meta = [System.IO.File]::ReadAllText($metaPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
$entryId = [string]$meta.appliedId
if ($entryId -notmatch '^[a-f0-9-]{36}$') {
    [Console]::Error.WriteLine("Claude Desktop configLibrary metadata has no valid appliedId. Run scripts/setup-claude-desktop.ps1.")
    exit 1
}
$entryPath = Join-Path $lib "$entryId.json"
if (-not (Test-Path -LiteralPath $entryPath)) {
    [Console]::Error.WriteLine("Claude Desktop configLibrary entry $entryId.json was not found. Run scripts/setup-claude-desktop.ps1.")
    exit 1
}

$entry = [System.IO.File]::ReadAllText($entryPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
$desiredDeployment = if ($mode -eq 'deepseek') { '3p' } else { '1p' }
$desiredChooser = if ($mode -eq 'deepseek') { $true } else { $false }
$currentDeployment = [string]$entry.deploymentMode
$currentChooser = [bool]$entry.disableDeploymentModeChooser

$changed = ($currentDeployment -ne $desiredDeployment) -or ($currentChooser -ne $desiredChooser)
if ($changed) {
    if (@(Get-ClaudeDesktopProcesses).Count -gt 0) {
        Write-Host "Closing Claude Desktop to switch deployment mode..."
        Stop-ClaudeDesktop
    }
    $entry | Add-Member -NotePropertyName 'deploymentMode' -NotePropertyValue $desiredDeployment -Force
    $entry | Add-Member -NotePropertyName 'disableDeploymentModeChooser' -NotePropertyValue $desiredChooser -Force
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $json = $entry | ConvertTo-Json -Depth 20
    [System.IO.File]::WriteAllText($entryPath, $json + "`n", $utf8NoBom)
    Write-Host "Updated Claude Desktop deployment mode to $desiredDeployment."
}

if ($mode -eq 'deepseek') {
    Write-Host "Launching Claude Desktop in DeepSeek mode..."
} else {
    Write-Host "Launching Claude Desktop in Anthropic (Claude.ai) mode..."
}
Start-ClaudeDesktop
exit 0
