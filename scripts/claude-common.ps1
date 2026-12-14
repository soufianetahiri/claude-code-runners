# Shared helpers for the Claude Code runner scripts (Windows PowerShell 5.1+).

function Get-DeepSeekKeyPath {
    return (Join-Path $env:USERPROFILE '.claude-runners\deepseek.key')
}

function Get-DeepSeekKeyFromFile {
    $path = Get-DeepSeekKeyPath
    if (Test-Path -LiteralPath $path) {
        $value = [System.IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8)
        if ($null -ne $value) { return $value.Trim() }
    }
    return $null
}

function Get-DesktopBundledClaude {
    $root = Join-Path $env:APPDATA 'Claude\claude-code'
    if (-not (Test-Path -LiteralPath $root)) { return $null }

    $exes = @(Get-ChildItem -LiteralPath $root -Recurse -Filter 'claude.exe' -ErrorAction SilentlyContinue)
    if ($exes.Count -eq 0) { return $null }

    # Path shape: <root>\<version>\<hash>\claude.exe - sort by parsed version descending.
    $best = $null
    $bestVersion = [version]'0.0'
    foreach ($exe in $exes) {
        $versionDir = Split-Path -Leaf (Split-Path -Parent (Split-Path -Parent $exe.FullName))
        $parsed = $null
        if ([version]::TryParse($versionDir, [ref]$parsed)) {
            if ($parsed -gt $bestVersion) {
                $bestVersion = $parsed
                $best = $exe.FullName
            }
        } elseif ($null -eq $best) {
            $best = $exe.FullName
        }
    }
    return $best
}

function Get-ClaudeExecutable {
    param([switch]$ErrorIfMissing)

    $candidates = New-Object System.Collections.Generic.List[string]

    if ($env:CLAUDE_BIN) { $candidates.Add($env:CLAUDE_BIN) }

    $cmd = Get-Command claude -ErrorAction SilentlyContinue
    if ($cmd) { $candidates.Add($cmd.Source) }

    $isWindows = ($env:OS -eq 'Windows_NT')
    if ($isWindows) {
        if ($env:APPDATA) {
            $candidates.Add((Join-Path $env:APPDATA 'npm\claude.cmd'))
            $candidates.Add((Join-Path $env:APPDATA 'npm\claude.exe'))
        }
        $candidates.Add((Join-Path $env:USERPROFILE '.local\bin\claude.exe'))
        $candidates.Add((Join-Path $env:USERPROFILE '.local\bin\claude.cmd'))
        $bundled = Get-DesktopBundledClaude
        if ($bundled) { $candidates.Add($bundled) }
    } else {
        $candidates.Add((Join-Path $env:HOME '.local/bin/claude'))
        $candidates.Add((Join-Path $env:HOME '.npm-global/bin/claude'))
    }

    foreach ($candidate in $candidates) {
        if ([string]::IsNullOrWhiteSpace($candidate)) { continue }
        if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
    }

    if ($ErrorIfMissing) {
        throw "Claude Code executable not found. Install it with 'npm install -g @anthropic-ai/claude-code', or set CLAUDE_BIN to the claude executable path."
    }
    return $null
}
