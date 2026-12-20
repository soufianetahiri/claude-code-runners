#requires -Version 5.1
# One-time setup for the Claude Code runners on Windows.
# Stores the DeepSeek API key under %USERPROFILE%\.claude-runners\deepseek.key
# and creates claude-anthropic / claude-deepseek launchers in .claude-runners\bin.

param(
    [string]$DeepSeekApiKey = '',
    [switch]$InstallClaude,
    [switch]$AddToPath,
    [switch]$SkipVerify
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'claude-common.ps1')

function Write-Step([string]$Message) {
    Write-Host ""
    Write-Host "==> $Message" -ForegroundColor Cyan
}

function Install-ClaudeCode {
    $npm = Get-Command npm -ErrorAction SilentlyContinue
    if (-not $npm) {
        throw "npm was not found. Install Node.js 18+ (https://nodejs.org) and run 'npm install -g @anthropic-ai/claude-code'."
    }
    Write-Host "Installing @anthropic-ai/claude-code globally with npm..."
    & npm install -g @anthropic-ai/claude-code
    if ($LASTEXITCODE -ne 0) { throw "npm install failed with exit code $LASTEXITCODE." }
}

function Read-Secret([string]$Prompt) {
    $secure = Read-Host $Prompt -AsSecureString
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
    try {
        return [Runtime.InteropServices.Marshal]::PtrToStringUni($bstr).Trim()
    } finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
    }
}

function Protect-KeyFile([string]$Path) {
    $icacls = Get-Command icacls -ErrorAction SilentlyContinue
    if (-not $icacls) { return }
    $user = if ($env:USERDOMAIN) { "$($env:USERDOMAIN)\$($env:USERNAME)" } else { $env:USERNAME }
    & icacls $Path /inheritance:r /grant:r "${user}:(F)" | Out-Null
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "Could not tighten permissions on $Path with icacls."
    }
}

Write-Step "Checking Claude Code"
$claude = Get-ClaudeExecutable
if (-not $claude) {
    $shouldInstall = $InstallClaude.IsPresent
    if (-not $shouldInstall) {
        $answer = Read-Host "Claude Code was not found. Install it now with npm (global)? [y/N]"
        $shouldInstall = ($answer -match '^(y|yes)$')
    }
    if ($shouldInstall) {
        Install-ClaudeCode
        $claude = Get-ClaudeExecutable
    }
}
if (-not $claude) {
    throw "Claude Code was not found. Install it with 'npm install -g @anthropic-ai/claude-code' or set CLAUDE_BIN, then rerun setup."
}
$version = (& $claude --version 2>&1 | Select-Object -First 1)
Write-Host "Claude Code: $claude"
if ($version) { Write-Host "Version: $version" }

Write-Step "Configuring DeepSeek API key"
$keyPath = Get-DeepSeekKeyPath
$key = $null
if (-not [string]::IsNullOrWhiteSpace($DeepSeekApiKey)) {
    $key = $DeepSeekApiKey.Trim()
} elseif (-not [string]::IsNullOrWhiteSpace($env:DEEPSEEK_API_KEY)) {
    $key = $env:DEEPSEEK_API_KEY.Trim()
} elseif (Test-Path -LiteralPath $keyPath) {
    $key = Get-DeepSeekKeyFromFile
    Write-Host "Using existing key from $keyPath"
} else {
    $key = Read-Secret "Enter your DeepSeek API key (input hidden)"
}

if ([string]::IsNullOrWhiteSpace($key)) {
    throw "No DeepSeek API key provided. Get one at https://platform.deepseek.com/api_keys"
}

if (-not $SkipVerify) {
    Write-Host "Verifying the key against https://api.deepseek.com/models ..."
    try {
        $response = Invoke-RestMethod -Uri 'https://api.deepseek.com/models' `
            -Headers @{ Authorization = "Bearer $key" } -TimeoutSec 30
        $models = @($response.data | ForEach-Object { $_.id })
        if ($models.Count -gt 0) {
            Write-Host "Key verified. Available models: $($models -join ', ')"
        } else {
            Write-Host "Key verified."
        }
    } catch {
        throw "DeepSeek key verification failed. Check the key and your network connection, or rerun with -SkipVerify."
    }
}

$configDir = Split-Path -Parent $keyPath
if (-not (Test-Path -LiteralPath $configDir)) {
    New-Item -ItemType Directory -Path $configDir -Force | Out-Null
}
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($keyPath, $key, $utf8NoBom)
Protect-KeyFile $keyPath
Write-Host "Saved DeepSeek key to $keyPath"

Write-Step "Creating launchers"
$binDir = Join-Path $configDir 'bin'
if (-not (Test-Path -LiteralPath $binDir)) {
    New-Item -ItemType Directory -Path $binDir -Force | Out-Null
}
$repoScripts = $PSScriptRoot

$launchers = @{
    'claude-anthropic.cmd' = 'anthropic'
    'claude-deepseek.cmd' = 'deepseek'
    'claude-qwen.cmd' = 'qwen'
}
foreach ($entry in $launchers.GetEnumerator()) {
    $runner = Join-Path $repoScripts 'run-claude.ps1'
    $content = "@echo off`r`npowershell -NoProfile -ExecutionPolicy Bypass -File `"$runner`" $($entry.Value) %*`r`n"
    $target = Join-Path $binDir $entry.Key
    [System.IO.File]::WriteAllText($target, $content, $utf8NoBom)
    Write-Host "Created $target"
}
$multiRunner = Join-Path $repoScripts 'run-claude-multi.ps1'
$multiContent = "@echo off`r`npowershell -NoProfile -ExecutionPolicy Bypass -File `"$multiRunner`" %*`r`n"
[System.IO.File]::WriteAllText((Join-Path $binDir 'claude-multi.cmd'), $multiContent, $utf8NoBom)
Write-Host "Created $(Join-Path $binDir 'claude-multi.cmd')"

if ($AddToPath) {
    Write-Step "Adding $binDir to the user PATH"
    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    if ($null -eq $userPath) { $userPath = '' }
    $parts = @($userPath -split ';' | Where-Object { $_ -ne '' })
    if ($parts -notcontains $binDir) {
        $newPath = (@($parts) + $binDir) -join ';'
        [Environment]::SetEnvironmentVariable('Path', $newPath, 'User')
        Write-Host "Added to user PATH. Open a new terminal to use it."
    } else {
        Write-Host "Already on the user PATH."
    }
    if (($env:Path -split ';') -notcontains $binDir) {
        $env:Path = "$env:Path;$binDir"
    }
}

Write-Step "Done"
Write-Host "Run Claude Code with:"
Write-Host "  claude-deepseek                (DeepSeek, interactive)"
Write-Host "  claude-anthropic               (Anthropic, interactive)"
Write-Host "  claude-qwen                    (local Qwen4 engine; configure with setup-claude-qwen.ps1)"
Write-Host "  claude-multi [dir]             (Anthropic + DeepSeek + local Qwen windows side by side)"
if (-not $AddToPath) {
    Write-Host ""
    Write-Host "The launchers are in $binDir (not added to PATH)."
    Write-Host "Rerun setup with -AddToPath, or call the scripts in $repoScripts directly."
}
Write-Host ""
Write-Host "Examples (direct scripts):"
Write-Host "  & '$repoScripts\run-claude-deepseek.ps1'"
Write-Host "  & '$repoScripts\run-claude-deepseek.ps1' -p 'Explain this repo'"
Write-Host "  & '$repoScripts\run-claude-anthropic.ps1' --continue"
Write-Host "  & '$repoScripts\run-claude-qwen.ps1' -p 'Explain this repo'"
