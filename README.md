# Claude Code Runners

Run the **same Claude Code CLI** against either:

- **Anthropic** — your Claude subscription login or an Anthropic API key.
- **DeepSeek** — DeepSeek's Anthropic-compatible API (`https://api.deepseek.com/anthropic`).

The runner only sets environment variables for the child process, so switching providers never edits your global `~/.claude/settings.json` and never breaks the other provider's configuration. One terminal (or one command) can use Anthropic while another uses DeepSeek.

## How it works

Claude Code reads its provider configuration from environment variables. To use DeepSeek, it is enough to point `ANTHROPIC_BASE_URL` at DeepSeek's Anthropic-compatible endpoint and authenticate with a DeepSeek API key:

| Variable | Anthropic mode | DeepSeek mode |
| --- | --- | --- |
| `ANTHROPIC_BASE_URL` | unset (defaults to Anthropic) | `https://api.deepseek.com/anthropic` |
| `ANTHROPIC_AUTH_TOKEN` | unset | your DeepSeek API key |
| `ANTHROPIC_API_KEY` | kept if you set it | removed |
| `ANTHROPIC_MODEL` | unset (Claude Code default) | `claude-sonnet-5` |
| `ANTHROPIC_DEFAULT_OPUS_MODEL` | unset | `claude-opus-5-5` |
| `ANTHROPIC_DEFAULT_SONNET_MODEL` | unset | `claude-sonnet-5` |
| `ANTHROPIC_DEFAULT_HAIKU_MODEL` | unset | `claude-haiku-5-5` |
| `CLAUDE_CODE_SUBAGENT_MODEL` | unset | `claude-sonnet-5` |
| `CLAUDE_CODE_EFFORT_LEVEL` | unset | `max` |
| `CLAUDE_CODE_AUTO_COMPACT_WINDOW` | unset | `786432` |

The model names come from DeepSeek's model mapping, which is applied server-side on its Anthropic-compatible endpoint:

- `claude-opus*` -> `deepseek-v4-pro` (billed at V4 Pro prices)
- `claude-sonnet*` and `claude-haiku*` -> `deepseek-flash`

So the default session (`claude-sonnet-5`) runs on **DeepSeek Flash**, and selecting the Opus alias (`/model opus` or `--model claude-opus-5-5`) runs on **DeepSeek V4 Pro**.

Why not write `deepseek-flash[1m]` directly, as in DeepSeek's quick-start snippet? Newer Claude Code builds (tested with 2.1.345) reject `deepseek-flash[1m]` as an unrecognized model and print a warning for unknown raw IDs. Passing Claude model IDs through the gateway mapping keeps the CLI quiet and fully supported. If you prefer raw IDs, the runner still accepts Claude Code's own `--model deepseek-flash` flag.

DeepSeek references: <https://api-docs.deepseek.com/quick_start/agent_integrations/claude_code> and <https://api-docs.deepseek.com/guides/anthropic_api>.

In **Anthropic mode** the runner clears the redirect/model overrides for its child process, so a DeepSeek block left in your shell profile cannot leak in. In **DeepSeek mode** it also removes `ANTHROPIC_API_KEY`, OAuth tokens and Bedrock/Vertex switches so only the DeepSeek credential is sent.

> Claude Code still shows "Claude" in its UI; only the model backend changes. Usage is billed by DeepSeek at DeepSeek's prices.

## Repository layout

```text
scripts/
  setup.ps1                 Windows one-time setup (key storage, verification, launchers)
  setup.sh                  Linux / macOS one-time setup
  run-claude.ps1            Main Windows runner: -Provider anthropic|deepseek
  run-claude-anthropic.ps1  Windows shortcut wrapper
  run-claude-deepseek.ps1   Windows shortcut wrapper
  run-claude.sh             Main Linux / macOS runner
  run-claude-anthropic.sh   Linux / macOS shortcut wrapper
  run-claude-deepseek.sh    Linux / macOS shortcut wrapper
  claude-common.ps1         Shared PowerShell helpers (locates the Claude Code binary)
```

## Prerequisites

- **Claude Code CLI** — installed with `npm install -g @anthropic-ai/claude-code`, or auto-detected if you only have the copy bundled with Claude Desktop on Windows. You can also point `CLAUDE_BIN` at a `claude` executable.
- **Node.js 18+** only if Claude Code is not installed yet.
- **Git for Windows** recommended for Claude Code on Windows.
- For Anthropic mode: sign in once with `claude` (`/login`), or set `ANTHROPIC_API_KEY`.
- For DeepSeek mode: an API key from <https://platform.deepseek.com/api_keys>.

## Quick start (Windows)

```powershell
git clone https://github.com/soufianetahiri/claude-code-runners.git
cd claude-code-runners

# Option A: let the setup script prompt for your key (hidden input)
powershell -ExecutionPolicy Bypass -File .\scripts\setup.ps1 -AddToPath

# Option B: pass the key through the environment for this session only
$env:DEEPSEEK_API_KEY = "sk-..."
powershell -ExecutionPolicy Bypass -File .\scripts\setup.ps1 -AddToPath
Remove-Item Env:DEEPSEEK_API_KEY
```

Open a new terminal, then run `claude-deepseek` or `claude-anthropic` from any project directory.

### Windows without running setup

```powershell
# DeepSeek
$env:DEEPSEEK_API_KEY = "sk-..."
.\scripts\run-claude-deepseek.ps1

# Anthropic
.\scripts\run-claude-anthropic.ps1

# Or the main runner
.\scripts\run-claude.ps1 deepseek -- -p "Summarize this repository"
```

## Quick start (Linux / macOS)

```bash
git clone https://github.com/soufianetahiri/claude-code-runners.git
cd claude-code-runners

# Prompts for the key with hidden input, verifies it, creates launchers
./scripts/setup.sh --add-to-path

# Or non-interactive
DEEPSEEK_API_KEY="sk-..." ./scripts/setup.sh --add-to-path
```

Open a new shell, then run `claude-deepseek` or `claude-anthropic` from any project directory.

## Usage

```bash
# Interactive session in the current directory
claude-deepseek
claude-anthropic

# One-shot prompt
claude-deepseek -p "Explain the authentication flow in this repo"
claude-anthropic -p "Review the last commit"

# Everything after the provider is passed straight to Claude Code
claude-deepseek --continue
claude-anthropic --resume
claude-deepseek --model claude-opus-5-5      # DeepSeek V4 Pro (DeepSeek maps claude-opus* -> deepseek-v4-pro)
```

Direct script calls are equivalent:

```powershell
.\scripts\run-claude.ps1 anthropic -- --continue
.\scripts\run-claude.ps1 deepseek -- -p "Fix the failing test"
```

```bash
./scripts/run-claude.sh anthropic -- --continue
./scripts/run-claude.sh deepseek -- -p "Fix the failing test"
```

### Passing arguments safely

Use `--` before Claude Code flags when calling the main runner so the runner does not treat them as its own arguments:

```bash
./scripts/run-claude.sh deepseek -- -p "hello"
```

The shortcut wrappers (`run-claude-deepseek.ps1`, `run-claude-anthropic.ps1`, and the `.sh` equivalents) forward all arguments directly.

## Where the DeepSeek key lives

The setup script stores the key **outside this repository**:

| Platform | Location | Protection |
| --- | --- | --- |
| Windows | `%USERPROFILE%\.claude-runners\deepseek.key` | ACL restricted to the current user with `icacls` |
| Linux / macOS | `~/.claude-runners/deepseek.key` | directory and file mode `600` |

The runners resolve the key in this order:

1. `DEEPSEEK_API_KEY` environment variable (never written to disk).
2. `~/.claude-runners/deepseek.key` written by setup.

Nothing containing the key is committed: `.env`, `*.key` and `.claude-runners/` are in `.gitignore`. Setup reads the key from a hidden prompt or environment variable and writes it only to the protected file; the runner passes it to Claude Code through the child process environment, never through command-line arguments.

To rotate the key, rerun setup with the new value in `DEEPSEEK_API_KEY` (it overwrites the file).

## How the runner finds Claude Code

The runner scripts locate Claude Code in this order:

1. `CLAUDE_BIN` environment variable.
2. `claude` on `PATH` (npm global install, Homebrew, etc.).
3. Common npm/user locations (`%APPDATA%\npm\claude.cmd`, `~/.local/bin/claude`, `~/.npm-global/bin/claude`, ...).
4. Windows only: the newest `claude.exe` bundled with Claude Desktop under `%APPDATA%\Claude\claude-code\<version>\<hash>\claude.exe`.

If none is found, the runner exits with an install hint. Setup can install Claude Code for you with `-InstallClaude` (Windows) or `--install-claude` (Unix).

## Uninstall / revert

- Remove the launchers and stored key: delete `~/.claude-runners/`.
- Remove the PATH entry if you added it: delete the `claude-code-runners` line from your shell rc file, or remove `%USERPROFILE%\.claude-runners\bin` from the Windows user `Path`.
- No global Claude Code settings were modified, so there is nothing else to undo.

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| `Claude Code executable not found` | `npm install -g @anthropic-ai/claude-code`, or set `CLAUDE_BIN` to the binary path. |
| `DeepSeek API key not found` | Set `DEEPSEEK_API_KEY` or run setup; the file should be at `~/.claude-runners/deepseek.key`. |
| `DeepSeek key verification failed` | Check the key at <https://platform.deepseek.com/api_keys>, or rerun setup with `-SkipVerify` / `--skip-verify` when offline. |
| `401` / authentication errors in DeepSeek mode | Make sure no stale `ANTHROPIC_API_KEY` or OAuth token is exported in a wrapper *above* the runner; the runner clears them for its child, but check `CLAUDE_BIN` points at real Claude Code. |
| Windows says scripts are blocked | Use `powershell -ExecutionPolicy Bypass -File .\scripts\run-claude.ps1 ...`, or `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`. |
| Anthropic mode unexpectedly talks to DeepSeek | You bypassed the runner (`claude` directly) while DeepSeek variables were exported in that shell. Use `claude-anthropic` / the Anthropic runner, or open a fresh shell. |
| `unrecognized_model` / "doesn't recognize the model" warning | Use the runner defaults (`claude-sonnet-5` etc., mapped by DeepSeek). Raw IDs like `deepseek-flash[1m]` are rejected or warned on newer Claude Code versions. |

## Notes

- This repository is not affiliated with Anthropic or DeepSeek.
- Claude Desktop is a different application with its own third-party inference configuration; these scripts target the `claude` **Claude Code CLI**.
- Licensed under the MIT License.
