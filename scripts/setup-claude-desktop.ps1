#requires -Version 5.1
# Configure Claude Desktop (Windows) for DeepSeek's Anthropic-compatible gateway,
# enable the built-in browser and installed desktop extensions, and create desktop launchers.
# Stores the key in %USERPROFILE%\.claude-runners\deepseek.key so Claude Code runners share it.

param(
    [string]$DeepSeekApiKey = '',
    [switch]$SkipVerify,
    [switch]$NoLaunch,
    [switch]$AddToPath
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'claude-common.ps1')

function Write-Step([string]$Message) {
    Write-Host ""
    Write-Host "==> $Message" -ForegroundColor Cyan
}

function Read-Secret([string]$Prompt) {
    $secure = Read-Host $Prompt -AsSecureString
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
    try {
        return [Runtime.InteropServices.Marshal]::PointerToStringUni($bstr).Trim()
    } finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
    }
}

function Protect-KeyFile([string]$Path) {
    $icacls = Get-Command icacls -ErrorAction SilentlyContinue
    if (-not $icacls) { return }
    $user = if ($env:USERDOMAIN) { "$($env:USERDOMAIN)\$($env:USERNAME)" } else { $env:USERNAME }
    & icacls $Path /inheritance:r /grant:r "${user}:(F)" | Out-Null
    if ($LASTEXITCODE -ne 0) { Write-Warning "Could not tighten permissions on $Path with icacls." }
}

function Set-JsonProperty($Object, [string]$Name, $Value) {
    $Object | Add-Member -NotePropertyName $Name -NotePropertyValue $Value -Force
}

Write-Step "Checking Claude Desktop"
$installed = $false
if (Test-Path -LiteralPath (Join-Path $env:LOCALAPPDATA 'Claude-3p')) { $installed = $true }
if (-not $installed) {
    $startApp = Get-StartApps -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq 'Claude' } | Select-Object -First 1
    if ($startApp) { $installed = $true }
}
if (-not $installed) {
    throw "Claude Desktop was not found. Install it from https://claude.com/download first."
}
Write-Host "Claude Desktop found."

Write-Step "Configuring DeepSeek API key"
$keyPath = Get-DeepSeekKeyPath
$explicitKey = $false
$key = $null
if (-not [string]::IsNullOrWhiteSpace($DeepSeekApiKey)) {
    $key = $DeepSeekApiKey.Trim(); $explicitKey = $true
} elseif (-not [string]::IsNullOrWhiteSpace($env:DEEPSEEK_API_KEY)) {
    $key = $env:DEEPSEEK_API_KEY.Trim(); $explicitKey = $true
} elseif (Test-Path -LiteralPath $keyPath) {
    $key = Get-DeepSeekKeyFromFile
    Write-Host "Using existing key from $keyPath"
} else {
    $key = Read-Secret "Enter your DeepSeek API key (input hidden)"
}
if ([string]::IsNullOrWhiteSpace($key) -and -not $explicitKey) {
    # Existing sealed key in configLibrary may be reused without knowing its value.
    $key = ''
}
if ([string]::IsNullOrWhiteSpace($key) -and $explicitKey) {
    throw "No DeepSeek API key provided. Get one at https://platform.deepseek.com/api_keys"
}

if ($explicitKey -and -not $SkipVerify) {
    Write-Host "Verifying the key against https://api.deepseek.com/models ..."
    try {
        $response = Invoke-RestMethod -Uri 'https://api.deepseek.com/models' -Headers @{ Authorization = "Bearer $key" } -TimeoutSec 30
        $models = @($response.data | ForEach-Object { $_.id })
        if ($models.Count -gt 0) { Write-Host "Key verified. Available models: $($models -join ', ')" }
    } catch {
        throw "DeepSeek key verification failed. Check the key and your network connection, or rerun with -SkipVerify."
    }
}

if (-not [string]::IsNullOrWhiteSpace($key)) {
    $configDir = Split-Path -Parent $keyPath
    if (-not (Test-Path -LiteralPath $configDir)) { New-Item -ItemType Directory -Path $configDir -Force | Out-Null }
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($keyPath, $key, $utf8NoBom)
    Protect-KeyFile $keyPath
    Write-Host "Saved DeepSeek key to $keyPath"
}

Write-Step "Writing Claude Desktop DeepSeek configuration"
$lib = Join-Path $env:LOCALAPPDATA 'Claude-3p\configLibrary'
if (-not (Test-Path -LiteralPath $lib)) { New-Item -ItemType Directory -Path $lib -Force | Out-Null }
$metaPath = Join-Path $lib '_meta.json'
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

$meta = $null
$entry = $null
$entryId = $null
if (Test-Path -LiteralPath $metaPath) {
    try {
        $meta = [System.IO.File]::ReadAllText($metaPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
        if ($null -ne $meta.entries) {
            foreach ($e in @($meta.entries)) {
                if ($e.name -eq 'DeepSeek' -and [string]$e.id -match '^[a-f0-9-]{36}$') { $entryId = [string]$e.id; break }
            }
        }
        if (-not $entryId) {
            # Legacy single-entry config: adopt the applied entry only if it is actually DeepSeek.
            $candidate = [string]$meta.appliedId
            if ($candidate -match '^[a-f0-9-]{36}$') {
                $candidatePath = Join-Path $lib "$candidate.json"
                if (Test-Path -LiteralPath $candidatePath) {
                    $candidateEntry = [System.IO.File]::ReadAllText($candidatePath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
                    if ([string]$candidateEntry.inferenceGatewayBaseUrl -match 'api\.deepseek\.com') { $entryId = $candidate }
                }
            }
        }
        if ($entryId) {
            $candidatePath = Join-Path $lib "$entryId.json"
            if (Test-Path -LiteralPath $candidatePath) {
                $entry = [System.IO.File]::ReadAllText($candidatePath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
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
            entries = @([pscustomobject]@{ id = $entryId; name = 'DeepSeek' })
        }
    }
}
# Ensure meta has valid entries array and a DeepSeek entry, and make DeepSeek the applied one.
if ($null -eq $meta.entries) { $meta | Add-Member -NotePropertyName 'entries' -NotePropertyValue @() -Force }
$entries = @($meta.entries)
if (-not ($entries | Where-Object { $_.name -eq 'DeepSeek' -or $_.id -eq $entryId })) {
    $entries += [pscustomobject]@{ id = $entryId; name = 'DeepSeek' }
} else {
    $entries = @($entries | ForEach-Object {
        if ($_.name -eq 'DeepSeek' -or $_.id -eq $entryId) { [pscustomobject]@{ id = $entryId; name = 'DeepSeek' } } else { $_ }
    })
}
$meta | Add-Member -NotePropertyName 'entries' -NotePropertyValue $entries -Force
$meta | Add-Member -NotePropertyName 'appliedId' -NotePropertyValue $entryId -Force

$existingKey = $null
if ($entry.PSObject.Properties.Name -contains 'inferenceGatewayApiKey') {
    $existingKey = [string]$entry.inferenceGatewayApiKey
}
if ($explicitKey) {
    $apiKeyValue = $key
} elseif (-not [string]::IsNullOrWhiteSpace($existingKey)) {
    $apiKeyValue = $existingKey
    Write-Host "Keeping the existing saved key in Claude Desktop's config."
} elseif (-not [string]::IsNullOrWhiteSpace($key)) {
    $apiKeyValue = $key
} else {
    throw "No DeepSeek API key available. Set DEEPSEEK_API_KEY or pass -DeepSeekApiKey."
}

Set-JsonProperty $entry 'inferenceProvider' 'gateway'
Set-JsonProperty $entry 'inferenceCredentialKind' 'static'
Set-JsonProperty $entry 'inferenceGatewayBaseUrl' 'https://api.deepseek.com/anthropic'
Set-JsonProperty $entry 'inferenceGatewayApiKey' $apiKeyValue
Set-JsonProperty $entry 'inferenceGatewayAuthScheme' 'bearer'
Set-JsonProperty $entry 'modelDiscoveryEnabled' $false
Set-JsonProperty $entry 'modelPrefer1mContext' $true
Set-JsonProperty $entry 'inferenceModels' @(
    [pscustomobject]@{ name = 'claude-opus-5-5'; labelOverride = 'DeepSeek V4 Pro'; supports1m = $true; prefer1m = $false },
    [pscustomobject]@{ name = 'claude-sonnet-5'; labelOverride = 'DeepSeek V4.1 Flash'; supports1m = $true; prefer1m = $false }
)
Set-JsonProperty $entry 'inferenceModelPricingEnabled' $false
Set-JsonProperty $entry 'deploymentMode' '3p'
Set-JsonProperty $entry 'disableDeploymentModeChooser' $true
Set-JsonProperty $entry 'builtinBrowserEnabled' $true
Set-JsonProperty $entry 'isDesktopExtensionEnabled' $true

$entryPath = Join-Path $lib "$entryId.json"
[System.IO.File]::WriteAllText($entryPath, (($entry | ConvertTo-Json -Depth 20) + "`n"), $utf8NoBom)
[System.IO.File]::WriteAllText($metaPath, (($meta | ConvertTo-Json -Depth 20) + "`n"), $utf8NoBom)
Write-Host "Wrote $entryPath"

Write-Step "Creating Claude Desktop launchers"
$binDir = Join-Path (Split-Path -Parent $keyPath) 'bin'
if (-not (Test-Path -LiteralPath $binDir)) { New-Item -ItemType Directory -Path $binDir -Force | Out-Null }
$runner = Join-Path $PSScriptRoot 'run-claude-desktop.ps1'
$launchers = @{
    'claude-desktop-deepseek.cmd' = 'deepseek'
    'claude-desktop-anthropic.cmd' = 'anthropic'
}
foreach ($entryLauncher in $launchers.GetEnumerator()) {
    $content = "@echo off`r`npowershell -NoProfile -ExecutionPolicy Bypass -File `"$runner`" $($entryLauncher.Value) %*`r`n"
    $target = Join-Path $binDir $entryLauncher.Key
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
}

Write-Step "Done"
Write-Host "Claude Desktop launchers:"
Write-Host "  claude-desktop-deepseek     start Claude Desktop with DeepSeek"
Write-Host "  claude-desktop-anthropic    start Claude Desktop with Claude.ai sign-in"
Write-Host ""
Write-Host "Direct scripts:"
Write-Host "  & '$PSScriptRoot\run-claude-desktop-deepseek.ps1'"
Write-Host "  & '$PSScriptRoot\run-claude-desktop-anthropic.ps1'"

if (-not $NoLaunch) {
    Write-Step "Launching Claude Desktop in DeepSeek mode"
    & $runner deepseek
}
