#requires -Version 5.1
# Claude Code runner: official Anthropic or DeepSeek in the same terminal.
# Usage: run-claude.ps1 <anthropic|deepseek> [--] [claude args...]

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'claude-common.ps1')

function Show-Usage {
    Write-Host @"
Usage: run-claude.ps1 <anthropic|deepseek> [--] [claude args...]

Providers:
  anthropic   Claude Code against Anthropic (Claude subscription login or ANTHROPIC_API_KEY)
  deepseek    Claude Code against DeepSeek's Anthropic-compatible endpoint

Environment:
  CLAUDE_BIN          Explicit path to the Claude Code executable
  DEEPSEEK_API_KEY    DeepSeek API key (otherwise read from ~/.claude-runners/deepseek.key)

Examples:
  .\run-claude.ps1 deepseek
  .\run-claude.ps1 deepseek -- -p "Explain this repo"
  .\run-claude.ps1 anthropic -- --continue
"@
}

$all = @($args)
if ($all.Count -eq 0 -or $all[0] -in @('-h', '--help', 'help')) {
    Show-Usage
    exit 0
}

$provider = ([string]$all[0]).ToLowerInvariant()
if ($provider -notin @('anthropic', 'deepseek')) {
    [Console]::Error.WriteLine("Unknown provider '$provider'. Use 'anthropic' or 'deepseek'.")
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
} else {
    # Anthropic mode: only clears the redirects above; uses saved Claude login or ANTHROPIC_API_KEY.
}

& $claude @claudeArgs
exit $LASTEXITCODE
