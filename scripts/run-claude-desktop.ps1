#requires -Version 5.1
# Launch the Claude Desktop app in Anthropic (Claude.ai), DeepSeek or local Qwen (text/vision) mode.
# Switches the applied configLibrary entry and deploymentMode, then restarts the app if needed.
# Usage: run-claude-desktop.ps1 <anthropic|deepseek|qwen|qwen-vision>

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'claude-common.ps1')

function Show-Usage {
    Write-Host @"
Usage: run-claude-desktop.ps1 <anthropic|deepseek|qwen|qwen-vision>

Modes:
  deepseek     Claude Desktop uses the DeepSeek Anthropic-compatible gateway (deploymentMode=3p)
  qwen         Claude Desktop uses the local Qwen4 engine gateway (default http://127.0.0.1:8092)
  qwen-vision  Starts/uses the separate Qwen4 vision engine arm (CPU image reader) and launches Claude Desktop
  anthropic    Claude Desktop uses Claude.ai sign-in (deploymentMode=1p)

The script updates the applied entry in %LOCALAPPDATA%\Claude-3p\configLibrary and restarts
Claude Desktop if the provider or deployment mode changed.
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
    # Launching an already-running Store app through shell:AppsFolder can block; instead bring its window forward.
    $existing = @(Get-ClaudeDesktopProcesses)
    if ($existing.Count -gt 0) {
        $windowProc = $existing | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
        if ($windowProc) {
            try {
                if (-not ('Win32.ClaudeFocus' -as [type])) {
                    Add-Type -Name 'ClaudeFocus' -Namespace 'Win32' -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
[DllImport("user32.dll")] public static extern bool ShowWindowAsync(IntPtr hWnd, int nCmdShow);
'@
                }
                [void][Win32.ClaudeFocus]::ShowWindowAsync($windowProc.MainWindowHandle, 9)
                [void][Win32.ClaudeFocus]::SetForegroundWindow($windowProc.MainWindowHandle)
            } catch { }
        }
        return
    }
    $appId = Get-ClaudeDesktopAppId
    if (-not $appId) {
        throw "Claude Desktop app was not found. Install it from https://claude.com/download, then retry."
    }
    Start-Process "shell:AppsFolder\$appId"
}

function Read-JsonFile([string]$Path) {
    return ([System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8) | ConvertFrom-Json)
}

function Write-JsonFile([string]$Path, $Object) {
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $json = $Object | ConvertTo-Json -Depth 20
    [System.IO.File]::WriteAllText($Path, $json + "`n", $utf8NoBom)
}

function Find-EntryByName($Entries, [string]$Name) {
    foreach ($entry in @($Entries)) {
        if ($null -ne $entry -and [string]$entry.name -eq $Name) { return [string]$entry.id }
    }
    return $null
}

function New-QwenDesktopEntry($QwenConfig) {
    $entry = [pscustomobject]@{}
    Set-JsonProperty $entry 'inferenceProvider' 'gateway'
    Set-JsonProperty $entry 'inferenceCredentialKind' 'static'
    Set-JsonProperty $entry 'inferenceGatewayBaseUrl' $QwenConfig.baseUrl.TrimEnd('/')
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
    return $entry
}

$all = @($args)
if ($all.Count -eq 0 -or $all[0] -in @('-h', '--help', 'help')) {
    Show-Usage
    exit 0
}
$mode = ([string]$all[0]).ToLowerInvariant()
if ($mode -notin @('anthropic', 'deepseek', 'qwen', 'qwen-vision')) {
    [Console]::Error.WriteLine("Unknown mode '$mode'. Use 'anthropic', 'deepseek', 'qwen' or 'qwen-vision'.")
    Show-Usage
    exit 2
}

$lib = Join-Path $env:LOCALAPPDATA 'Claude-3p\configLibrary'
$metaPath = Join-Path $lib '_meta.json'

if (-not (Test-Path -LiteralPath $metaPath)) {
    if ($mode -in @('deepseek', 'qwen', 'qwen-vision')) {
        $setupScript = if ($mode -eq 'deepseek') { 'setup-claude-desktop.ps1' } else { 'setup-claude-qwen.ps1' }
        [Console]::Error.WriteLine("Claude Desktop is not configured for $mode yet. Run scripts/$setupScript first.")
        exit 2
    }
    Write-Host "Launching Claude Desktop in Anthropic mode..."
    Start-ClaudeDesktop
    exit 0
}

if ($mode -eq 'qwen-vision') {
    try {
        $qwenEngine = Get-QwenConfig
        Start-QwenEngine $qwenEngine -Vision | Out-Null
    } catch {
        [Console]::Error.WriteLine($_.Exception.Message)
        exit 1
    }
}

$meta = Read-JsonFile $metaPath
$entries = @()
if ($meta.PSObject.Properties.Name -contains 'entries' -and $null -ne $meta.entries) {
    $entries = @($meta.entries)
}

$targetId = $null
$targetEntry = $null
$desiredDeployment = '3p'
$desiredChooser = $true
$metaChanged = $false
$entryChanged = $false

if ($mode -eq 'deepseek') {
    $targetId = Find-EntryByName $entries 'DeepSeek'
    if (-not $targetId) {
        $applied = [string]$meta.appliedId
        if ($applied -match '^[a-f0-9-]{36}$') {
            $appliedPath = Join-Path $lib "$applied.json"
            if (Test-Path -LiteralPath $appliedPath) {
                $candidate = Read-JsonFile $appliedPath
                if ([string]$candidate.inferenceGatewayBaseUrl -match 'api\.deepseek\.com') {
                    $targetId = $applied
                    $entries += [pscustomobject]@{ id = $applied; name = 'DeepSeek' }
                    Set-JsonProperty $meta 'entries' $entries
                    $metaChanged = $true
                }
            }
        }
    }
    if (-not $targetId) {
        [Console]::Error.WriteLine("Claude Desktop has no DeepSeek configuration entry. Run scripts/setup-claude-desktop.ps1 first.")
        exit 2
    }
    $targetPath = Join-Path $lib "$targetId.json"
    if (-not (Test-Path -LiteralPath $targetPath)) {
        [Console]::Error.WriteLine("Claude Desktop config entry $targetId.json was not found. Run scripts/setup-claude-desktop.ps1.")
        exit 1
    }
    $targetEntry = Read-JsonFile $targetPath
} elseif ($mode -in @('qwen', 'qwen-vision')) {
    $targetId = Find-EntryByName $entries 'Qwen (local)'
    if (-not $targetId -or -not (Test-Path -LiteralPath (Join-Path $lib "$targetId.json"))) {
        $qwen = Get-QwenConfig
        $targetId = [guid]::NewGuid().ToString()
        $targetEntry = New-QwenDesktopEntry $qwen
        Write-JsonFile (Join-Path $lib "$targetId.json") $targetEntry
        $entries = @($entries | Where-Object { $_.name -ne 'Qwen (local)' })
        $entries += [pscustomobject]@{ id = $targetId; name = 'Qwen (local)' }
        Set-JsonProperty $meta 'entries' $entries
        $metaChanged = $true
        $entryChanged = $true
        Write-Host "Created Claude Desktop Qwen (local) configuration entry."
    } else {
        $targetPath = Join-Path $lib "$targetId.json"
        $targetEntry = Read-JsonFile $targetPath
    }
} else {
    # Anthropic (Claude.ai) mode: use the currently applied entry and flip its deploymentMode.
    $targetId = [string]$meta.appliedId
    if ($targetId -notmatch '^[a-f0-9-]{36}$' -or -not (Test-Path -LiteralPath (Join-Path $lib "$targetId.json"))) {
        [Console]::Error.WriteLine("Claude Desktop configLibrary metadata has no valid applied entry. Run scripts/setup-claude-desktop.ps1.")
        exit 1
    }
    $targetEntry = Read-JsonFile (Join-Path $lib "$targetId.json")
    $desiredDeployment = '1p'
    $desiredChooser = $false
}

$currentDeployment = [string]$targetEntry.deploymentMode
$currentChooser = [bool]$targetEntry.disableDeploymentModeChooser
if ($currentDeployment -ne $desiredDeployment -or $currentChooser -ne $desiredChooser) {
    Set-JsonProperty $targetEntry 'deploymentMode' $desiredDeployment
    Set-JsonProperty $targetEntry 'disableDeploymentModeChooser' $desiredChooser
    $entryChanged = $true
}

$currentApplied = [string]$meta.appliedId
if ($currentApplied -ne $targetId) {
    Set-JsonProperty $meta 'appliedId' $targetId
    $metaChanged = $true
}

if ($entryChanged -or $metaChanged) {
    if (@(Get-ClaudeDesktopProcesses).Count -gt 0) {
        Write-Host "Closing Claude Desktop to switch configuration..."
        Stop-ClaudeDesktop
    }
    if ($entryChanged) {
        Write-JsonFile (Join-Path $lib "$targetId.json") $targetEntry
    }
    if ($metaChanged) {
        Write-JsonFile $metaPath $meta
    }
    Write-Host "Updated Claude Desktop configuration (provider=$mode, deploymentMode=$desiredDeployment)."
}

switch ($mode) {
    'deepseek' { Write-Host "Launching Claude Desktop in DeepSeek mode..." }
    'qwen' { Write-Host "Launching Claude Desktop in local Qwen mode..." }
    'qwen-vision' { Write-Host "Launching Claude Desktop in local Qwen Vision mode..." }
    default { Write-Host "Launching Claude Desktop in Anthropic (Claude.ai) mode..." }
}
Start-ClaudeDesktop
exit 0
