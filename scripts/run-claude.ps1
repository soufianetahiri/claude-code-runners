#requires -Version 5.1
# Claude Code runner: official Anthropic, DeepSeek or local Qwen in the same terminal.
# Usage: run-claude.ps1 <anthropic|deepseek|qwen> [--] [claude args...]

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'claude-common.ps1')

function Show-Usage {
    Write-Host @"
Usage: run-claude.ps1 <anthropic|deepseek|qwen> [--] [claude args...]

Providers:
  anthropic   Claude Code against Anthropic (Claude subscription login or ANTHROPIC_API_KEY)
  deepseek    Claude Code against DeepSeek's Anthropic-compatible endpoint
  qwen        Claude Code against the local Qwen4 engine (default http://127.0.0.1:8092)

Environment:
  CLAUDE_BIN          Explicit path to the Claude Code executable
  DEEPSEEK_API_KEY    DeepSeek API key (otherwise read from ~/.claude-runners/deepseek.key)
  CLAUDE_QWEN_BASE_URL / CLAUDE_QWEN_MODEL / CLAUDE_QWEN_START_SCRIPT

Qwen settings are read from ~/.claude-runners/qwen.json (written by setup-claude-qwen.ps1).
If the local engine is down and a start script is configured, the runner starts it (-Detached).

Examples:
  .\run-claude.ps1 deepseek
  .\run-claude.ps1 qwen -- -p "Explain this repo"
  .\run-claude.ps1 anthropic -- --continue
"@
}

$all = @($args)
if ($all.Count -eq 0 -or $all[0] -in @('-h', '--help', 'help')) {
    Show-Usage
    exit 0
}

$provider = ([string]$all[0]).ToLowerInvariant()
if ($provider -notin @('anthropic', 'deepseek', 'qwen')) {
    [Console]::Error.WriteLine("Unknown provider '$provider'. Use 'anthropic', 'deepseek' or 'qwen'.")
    Show-Usage
    exit 2
}

$claudeArgs = @($all | Select-Object -Skip 1)
if ($claudeArgs.Count -gt 0 -and $claudeArgs[0] -eq '--') {
    $claudeArgs = @($claudeArgs | Select-Object -Skip 1)
}

$claude = Get-ClaudeExecutable -ErrorIfMissing

# Variables that can redirect Claude Code away from the selected provider.
$overrideVars = @(
    'ANTHROPIC_BASE_URL',
    'ANTHROPIC_AUTH_TOKEN',
    'ANTHROPIC_MODEL',
    'ANTHROPIC_DEFAULT_OPUS_MODEL',
    'ANTHROPIC_DEFAULT_SONNET_MODEL',
    'ANTHROPIC_DEFAULT_HAIKU_MODEL',
    'CLAUDE_CODE_SUBAGENT_MODEL',
    'CLAUDE_CODE_EFFORT_LEVEL',
    'CLAUDE_CODE_AUTO_COMPACT_WINDOW',
    'CLAUDE_CODE_MAX_CONTEXT_TOKENS',
    'CLAUDE_CODE_DISABLE_1M_CONTEXT',
    'CLAUDE_CODE_OAUTH_TOKEN',
    'CLAUDE_CODE_USE_BEDROCK',
    'CLAUDE_CODE_USE_VERTEX',
    'CLAUDE_CODE_USE_FOUNDRY'
)

foreach ($name in $overrideVars) {
    Remove-Item -Path "Env:$name" -ErrorAction SilentlyContinue
}

if ($provider -eq 'deepseek') {
    # A leftover Anthropic key would compete with the DeepSeek token.
    Remove-Item -Path 'Env:ANTHROPIC_API_KEY' -ErrorAction SilentlyContinue

    $key = $env:DEEPSEEK_API_KEY
    if ([string]::IsNullOrWhiteSpace($key)) {
        $key = Get-DeepSeekKeyFromFile
    }
    if ([string]::IsNullOrWhiteSpace($key)) {
        [Console]::Error.WriteLine("DeepSeek API key not found. Set DEEPSEEK_API_KEY or run scripts/setup.ps1 (stores ~/.claude-runners/deepseek.key).")
        exit 2
    }
    $key = $key.Trim()

    # DeepSeek maps claude-opus* -> deepseek-v4-pro and claude-sonnet*/claude-haiku*
    # -> deepseek-flash. Using Claude IDs keeps Claude Code's model registry happy
    # (raw DeepSeek IDs trigger "unrecognized model" warnings, and the "[1m]" suffix
    # is rejected on newer Claude Code builds).
    $env:ANTHROPIC_BASE_URL = 'https://api.deepseek.com/anthropic'
    $env:ANTHROPIC_AUTH_TOKEN = $key
    $env:ANTHROPIC_MODEL = 'claude-sonnet-5'
    $env:ANTHROPIC_DEFAULT_OPUS_MODEL = 'claude-opus-5-5'
    $env:ANTHROPIC_DEFAULT_SONNET_MODEL = 'claude-sonnet-5'
    $env:ANTHROPIC_DEFAULT_HAIKU_MODEL = 'claude-haiku-5-5'
    $env:CLAUDE_CODE_SUBAGENT_MODEL = 'claude-sonnet-5'
    $env:CLAUDE_CODE_EFFORT_LEVEL = 'max'
    $env:CLAUDE_CODE_AUTO_COMPACT_WINDOW = '786432'
} elseif ($provider -eq 'qwen') {
    Remove-Item -Path 'Env:ANTHROPIC_API_KEY' -ErrorAction SilentlyContinue
    $qwen = Get-QwenConfig
    $baseUrl = $qwen.baseUrl.TrimEnd('/')
    $healthUrl = "$baseUrl/health"

    $health = $null
    try { $health = Invoke-RestMethod -Uri $healthUrl -TimeoutSec 2 } catch { $health = $null }
    if (-not $health -or [string]$health.status -ne 'ok' -or -not $health.loaded) {
        if (-not [string]::IsNullOrWhiteSpace($qwen.startScript) -and (Test-Path -LiteralPath $qwen.startScript)) {
            Write-Host "Local Qwen engine is not running. Starting it (can take 1-3 min)..."
            & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $qwen.startScript -Detached
            if ($LASTEXITCODE -ne 0) {
                [Console]::Error.WriteLine("Failed to start the local Qwen engine (exit $LASTEXITCODE). Check $($qwen.startScript) and its logs.")
                exit 1
            }
            try { $health = Invoke-RestMethod -Uri $healthUrl -TimeoutSec 5 } catch { $health = $null }
        }
        if (-not $health -or [string]$health.status -ne 'ok' -or -not $health.loaded) {
            [Console]::Error.WriteLine("Local Qwen engine is not responding at $healthUrl. Start it, or configure startScript in ~/.claude-runners/qwen.json (run setup-claude-qwen.ps1).")
            exit 2
        }
    }

    # Strata serves its loaded model for generic (non-Strata) model IDs. Claude Code
    # logs unrecognized_model for raw IDs like qwen4-...; use a Claude placeholder ID
    # and keep auto-compaction inside Qwen's 262,144-token context.
    $model = $qwen.model
    if (-not $model.StartsWith('claude-')) { $model = 'claude-sonnet-5' }
    $env:ANTHROPIC_BASE_URL = $baseUrl
    $env:ANTHROPIC_AUTH_TOKEN = 'strata-local'
    $env:ANTHROPIC_MODEL = $model
    $env:ANTHROPIC_DEFAULT_OPUS_MODEL = $model
    $env:ANTHROPIC_DEFAULT_SONNET_MODEL = $model
    $env:ANTHROPIC_DEFAULT_HAIKU_MODEL = $model
    $env:CLAUDE_CODE_SUBAGENT_MODEL = $model
    $env:CLAUDE_CODE_AUTO_COMPACT_WINDOW = '220000'
} else {
    # Anthropic mode: only clears the redirects above; uses saved Claude login or ANTHROPIC_API_KEY.
}

& $claude @claudeArgs
exit $LASTEXITCODE
