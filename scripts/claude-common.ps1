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

function Get-QwenConfigPath {
    return (Join-Path $env:USERPROFILE '.claude-runners\qwen.json')
}

function Set-JsonProperty {
    param($Object, [string]$Name, $Value)
    $Object | Add-Member -NotePropertyName $Name -NotePropertyValue $Value -Force
}

function Get-QwenConfig {
    # Local Qwen engine settings. Defaults match the finetunning Strata Qwen4 DFlash2 recipe.
    $config = [pscustomobject]@{
        baseUrl     = 'http://127.0.0.1:8092'
        model       = 'qwen4-35b-a3b-unsloth-ud-q4_k_m'
        startScript = ''
        stopScript  = ''
    }
    $path = Get-QwenConfigPath
    if (Test-Path -LiteralPath $path) {
        try {
            $file = [System.IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
            foreach ($name in @('baseUrl', 'model', 'startScript', 'stopScript')) {
                if ($file.PSObject.Properties.Name -contains $name) {
                    $value = [string]$file.$name
                    if (-not [string]::IsNullOrWhiteSpace($value)) { $config.$name = $value.Trim() }
                }
            }
        } catch {
            Write-Warning "Could not read $path : $($_.Exception.Message)"
        }
    }
    if (-not [string]::IsNullOrWhiteSpace($env:CLAUDE_QWEN_BASE_URL)) { $config.baseUrl = $env:CLAUDE_QWEN_BASE_URL.Trim() }
    if (-not [string]::IsNullOrWhiteSpace($env:CLAUDE_QWEN_MODEL)) { $config.model = $env:CLAUDE_QWEN_MODEL.Trim() }
    if (-not [string]::IsNullOrWhiteSpace($env:CLAUDE_QWEN_START_SCRIPT)) { $config.startScript = $env:CLAUDE_QWEN_START_SCRIPT.Trim() }
    if (-not [string]::IsNullOrWhiteSpace($env:CLAUDE_QWEN_STOP_SCRIPT)) { $config.stopScript = $env:CLAUDE_QWEN_STOP_SCRIPT.Trim() }
    return $config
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
