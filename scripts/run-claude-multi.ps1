#requires -Version 5.1
# Open three Claude Code windows in the same directory, one per provider:
# Anthropic (Claude login), DeepSeek and the local Qwen4 engine.
# All windows share the same ~/.claude session store, so --resume / --continue work across providers.
# Usage: run-claude-multi.ps1 [directory]

$ErrorActionPreference = 'Stop'

$dir = (Get-Location).Path
if ($args.Count -gt 0 -and -not ([string]$args[0]).StartsWith('-')) {
    $dir = [System.IO.Path]::GetFullPath([string]$args[0])
}
if (-not (Test-Path -LiteralPath $dir -PathType Container)) {
    [Console]::Error.WriteLine("Directory not found: $dir")
    exit 2
}

$runner = Join-Path $PSScriptRoot 'run-claude.ps1'
if (-not (Test-Path -LiteralPath $runner)) {
    [Console]::Error.WriteLine("Runner not found: $runner")
    exit 1
}

foreach ($provider in @('anthropic', 'deepseek', 'qwen')) {
    $argLine = "-NoExit -NoProfile -ExecutionPolicy Bypass -File `"$runner`" $provider"
    Start-Process -FilePath 'powershell.exe' -ArgumentList $argLine -WorkingDirectory $dir | Out-Null
}

Write-Host "Opened Claude Code windows for Anthropic, DeepSeek and local Qwen in:"
Write-Host "  $dir"
Write-Host "Each window has an isolated provider environment and shares ~/.claude sessions."
Write-Host "Use /resume, --continue or --resume <session-id> in any window to reuse a session from another provider."
