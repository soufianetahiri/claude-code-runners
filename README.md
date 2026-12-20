# Claude Code Runners

Run the **same Claude Code CLI** against any of three backends, side by side:

- **Anthropic** — your Claude subscription login or an Anthropic API key.
- **DeepSeek** — DeepSeek's Anthropic-compatible API (`https://api.deepseek.com/anthropic`).
- **Local Qwen** — the local Qwen4 `qwen4-35b-a3b-unsloth-ud-q4_k_m` engine (Strata / DFlash2) on `http://127.0.0.1:8092`.

The runner only sets environment variables for the child process, so switching providers never edits your global `~/.claude/settings.json` and never breaks the other provider's configuration. You can run Anthropic, DeepSeek and local Qwen sessions **at the same time** in three terminals, and each instance can resume sessions started by the others because they all share `~/.claude`.

## How it works

Claude Code reads its provider configuration from environment variables. The runner sets an isolated provider block per process:

| Variable | Anthropic mode | DeepSeek mode | Local Qwen mode |
| --- | --- | --- | --- |
| `ANTHROPIC_BASE_URL` | unset (defaults to Anthropic) | `https://api.deepseek.com/anthropic` | `http://127.0.0.1:8092` |
| `ANTHROPIC_AUTH_TOKEN` | unset | your DeepSeek API key | `strata-local` (ignored when the local server has no API key) |
| `ANTHROPIC_API_KEY` | kept if you set it | removed | removed |
| `ANTHROPIC_MODEL` | unset (Claude Code default) | `claude-sonnet-5` | `claude-sonnet-5` (placeholder; Strata serves its loaded Qwen model) |
| `ANTHROPIC_DEFAULT_OPUS_MODEL` | unset | `claude-opus-5-5` | `claude-sonnet-5` |
| `ANTHROPIC_DEFAULT_SONNET_MODEL` | unset | `claude-sonnet-5` | `claude-sonnet-5` |
| `ANTHROPIC_DEFAULT_HAIKU_MODEL` | unset | `claude-haiku-5-5` | `claude-sonnet-5` |
| `CLAUDE_CODE_SUBAGENT_MODEL` | unset | `claude-sonnet-5` | `claude-sonnet-5` |
| `CLAUDE_CODE_EFFORT_LEVEL` | unset | `max` | unset (engine default `reasoning_effort: low`) |
| `CLAUDE_CODE_AUTO_COMPACT_WINDOW` | unset | `786432` | `220000` |

### DeepSeek model mapping

DeepSeek applies this mapping server-side on its Anthropic-compatible endpoint:

- `claude-opus*` -> `deepseek-v4-pro` (billed at V4 Pro prices)
- `claude-sonnet*` and `claude-haiku*` -> `deepseek-flash`

So the default session (`claude-sonnet-5`) runs on **DeepSeek Flash**, and selecting the Opus alias (`/model opus` or `--model claude-opus-5-5`) runs on **DeepSeek V4 Pro**.

Why not write `deepseek-flash[1m]` directly, as in DeepSeek's quick-start snippet? Newer Claude Code builds (tested with 2.1.345) reject `deepseek-flash[1m]` as an unrecognized model and print a warning for unknown raw IDs. Passing Claude model IDs through the gateway mapping keeps the CLI quiet and fully supported. If you prefer raw IDs, the runner still accepts Claude Code's own `--model deepseek-flash` flag.

DeepSeek references: <https://api-docs.deepseek.com/quick_start/agent_integrations/claude_code> and <https://api-docs.deepseek.com/guides/anthropic_api>.

### Local Qwen

The local runner targets the Strata Qwen4 serving recipe (`finetunning/docs/SERVE.md` on the author's box):

- Anthropic Messages endpoint: `http://127.0.0.1:8092/v1/messages` (Strata `serve.server` implements `/v1/messages`, `/v1/models`, `/health`).
- Served model: `qwen4-35b-a3b-unsloth-ud-q4_k_m`, 262,144-token context, DFlash2 drafter.
- The local server accepts generic non-Strata model IDs (such as `claude-sonnet-5`) and ignores `model` on `/v1/messages`; both Claude Code and Claude Desktop therefore send the placeholder ID `claude-sonnet-5` (avoiding Claude Code's `unrecognized_model` log for raw `qwen4-...` IDs and Claude Desktop's Anthropic-ID validation) while the prompt is answered by the loaded local Qwen model.
- `CLAUDE_CODE_AUTO_COMPACT_WINDOW=220000` keeps auto-compaction inside Qwen's 262,144-token context. Set `CLAUDE_QWEN_MODEL` to another `claude-*` ID if you want a different wire alias; raw Qwen IDs are mapped back to `claude-sonnet-5` to keep the CLI quiet.
- If `/health` is down and a start script is configured in `~/.claude-runners/qwen.json`, `claude-qwen` starts the engine with `-Detached` and waits for readiness (can take 1-3 minutes: ~23 GB experts to RAM, 10.7 GB PLE).

In **Anthropic mode** the runner clears the redirect/model overrides for its child process, so a DeepSeek or Qwen block left in your shell profile cannot leak in. In **DeepSeek/Qwen mode** it also removes `ANTHROPIC_API_KEY`, OAuth tokens and Bedrock/Vertex switches so only the selected backend is used.

> Claude Code still shows "Claude" in its UI; only the model backend changes. Anthropic mode uses your Claude plan/API key, DeepSeek mode is billed by DeepSeek, local Qwen runs on this PC.

## Repository layout

```text
scripts/
  setup.ps1                      Windows one-time setup for Claude Code (DeepSeek key, launchers)
  setup.sh                       Linux / macOS one-time setup
  setup-claude-qwen.ps1          Windows: configure local Qwen engine + launchers + Claude Desktop entry
  setup-claude-desktop.ps1       Windows: configure Claude Desktop app for DeepSeek + browser/extensions
  run-claude.ps1                 Main Windows runner: <anthropic|deepseek|qwen> [--] [claude args...]
  run-claude-anthropic.ps1       Windows shortcut wrapper
  run-claude-deepseek.ps1        Windows shortcut wrapper
  run-claude-qwen.ps1            Windows shortcut wrapper
  run-claude-qwen-vision.ps1     Windows shortcut wrapper for the Qwen vision engine arm
  run-claude-multi.ps1           Windows: open Anthropic + DeepSeek + Qwen Claude Code windows together
  run-claude.sh                  Main Linux / macOS runner
  run-claude-anthropic.sh        Linux / macOS shortcut wrapper
  run-claude-deepseek.sh         Linux / macOS shortcut wrapper
  run-claude-qwen.sh             Linux / macOS shortcut wrapper
  claude-common.ps1              Shared PowerShell helpers (Claude Code binary, DeepSeek key, Qwen config)
  run-claude-desktop.ps1         Windows: launch Claude Desktop in anthropic|deepseek|qwen mode
  run-claude-desktop-anthropic.ps1
  run-claude-desktop-deepseek.ps1
  run-claude-desktop-qwen.ps1
  run-claude-desktop-qwen-vision.ps1
```

## Prerequisites

- **Claude Code CLI** — installed with `npm install -g @anthropic-ai/claude-code`, or auto-detected if you only have the copy bundled with Claude Desktop on Windows. You can also point `CLAUDE_BIN` at a `claude` executable.
- **Node.js 18+** only if Claude Code is not installed yet.
- **Git for Windows** recommended for Claude Code on Windows.
- For Anthropic mode: sign in once with `claude` (`/login`), or set `ANTHROPIC_API_KEY`.
- For DeepSeek mode: an API key from <https://platform.deepseek.com/api_keys>.
- For local Qwen mode on Windows: the Qwen4 Strata workspace (launcher script path, e.g. `D:\ai\OffensiveLab\finetunning\scripts\start-engine-qwen4-dflash2.ps1`).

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

Configure the local Qwen engine (one time; point `-StartScript` at your Strata Qwen launcher):

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\setup-claude-qwen.ps1 `
  -StartScript "D:\ai\OffensiveLab\finetunning\scripts\start-engine-qwen4-dflash2.ps1" `
  -VisionStartScript "D:\ai\OffensiveLab\finetunning\scripts\start-engine-qwen4-dflash2-vision.ps1" `
  -StopScript  "D:\ai\OffensiveLab\finetunning\scripts\stop-engine.ps1" `
  -AddToPath
```

Open a new terminal, then run `claude-deepseek`, `claude-anthropic` or `claude-qwen` from any project directory.

### Windows without running setup

```powershell
# DeepSeek
$env:DEEPSEEK_API_KEY = "sk-..."
.\scripts\run-claude-deepseek.ps1

# Anthropic
.\scripts\run-claude-anthropic.ps1

# Local Qwen (requires ~/.claude-runners/qwen.json or CLAUDE_QWEN_START_SCRIPT)
.\scripts\run-claude-qwen.ps1
.\scripts\run-claude-qwen-vision.ps1    # vision arm (images)

# Or the main runner
.\scripts\run-claude.ps1 deepseek -- -p "Summarize this repository"
.\scripts\run-claude.ps1 qwen -- -p "Summarize this repository"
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

Open a new shell, then run `claude-deepseek` or `claude-anthropic` (and `claude-qwen` when a local Qwen server is running) from any project directory.

## Usage

```bash
# Interactive session in the current directory
claude-deepseek
claude-anthropic
claude-qwen
claude-qwen-vision

# One-shot prompt
claude-deepseek -p "Explain the authentication flow in this repo"
claude-anthropic -p "Review the last commit"
claude-qwen -p "Explain this repo"
claude-qwen-vision -p "Describe the attached screenshot"

# Everything after the provider is passed straight to Claude Code
claude-deepseek --continue
claude-anthropic --resume
claude-qwen --resume <session-id>
claude-deepseek --model claude-opus-5-5      # DeepSeek V4 Pro (DeepSeek maps claude-opus* -> deepseek-v4-pro)
```

Direct script calls are equivalent:

```powershell
.\scripts\run-claude.ps1 anthropic -- --continue
.\scripts\run-claude.ps1 deepseek -- -p "Fix the failing test"
.\scripts\run-claude.ps1 qwen -- -p "Fix the failing test"
```

```bash
./scripts/run-claude.sh anthropic -- --continue
./scripts/run-claude.sh deepseek -- -p "Fix the failing test"
./scripts/run-claude.sh qwen -- -p "Fix the failing test"
```

### Passing arguments safely

Use `--` before Claude Code flags when calling the main runner so the runner does not treat them as its own arguments:

```bash
./scripts/run-claude.sh deepseek -- -p "hello"
./scripts/run-claude.sh qwen -- -p "hello"
```

The shortcut wrappers (`run-claude-deepseek.ps1`, `run-claude-anthropic.ps1`, `run-claude-qwen.ps1`, and the `.sh` equivalents) forward all arguments directly.

## Multiple instances and shared sessions

Each launcher spawns a separate Claude Code process whose provider variables exist only in that process. That means:

- **Simultaneous providers work:** run `claude-anthropic` in one terminal, `claude-deepseek` in a second, and `claude-qwen` in a third. Anthropic, DeepSeek and the local Qwen server are completely independent endpoints; they do not share a rate limit or engine (Qwen is one engine, so only one Qwen process queues behind the local server, which serves requests FIFO).
- **Shared session history:** every runner leaves Claude Code's normal `~/.claude` and `~/.claude.json` in place. All three providers therefore see the same project transcripts under `~/.claude/projects/<escaped-project-path>/`. A session started with DeepSeek can be listed and resumed by `claude-anthropic` or `claude-qwen`, and vice versa.
- Resume a session created by another provider by id:

  ```powershell
  claude-deepseek -p "Start the task" --output-format json   # capture session_id from the result / /status
  claude-anthropic --resume <session-id>
  claude-qwen --resume <session-id>
  ```

  In an interactive session `/resume` lists sessions for the current project regardless of which provider created them. `--continue` resumes the most recent session for the current project.
- **One instance per session id at a time:** two windows can resume different sessions concurrently; avoid having two providers write to the *same* `<session-id>.jsonl` at the same moment (Claude Code does not merge concurrent writes to one transcript). Running three separate sessions side by side is safe.
- Convenience launcher for all three side by side:

  ```powershell
  claude-multi                 # opens 3 PowerShell windows in the current directory
  claude-multi D:\path\to\proj # opens 3 PowerShell windows in that directory
  ```

  Each window runs `run-claude.ps1` with Anthropic, DeepSeek and Qwen respectively and prints its provider prompt. For Qwen the engine is auto-started if needed.

- Unix: `./scripts/run-claude.sh <provider>` can be run in multiple terminals with the same shared `~/.claude` behavior.

## Local Qwen engine configuration

`setup-claude-qwen.ps1` writes `~/.claude-runners/qwen.json`:

```json
{
  "baseUrl": "http://127.0.0.1:8092",
  "model": "qwen4-35b-a3b-unsloth-ud-q4_k_m",
  "startScript": "D:\\ai\\OffensiveLab\\finetunning\\scripts\\start-engine-qwen4-dflash2.ps1",
  "stopScript": "D:\\ai\\OffensiveLab\\finetunning\\scripts\\stop-engine.ps1"
}
```

Environment overrides: `CLAUDE_QWEN_BASE_URL`, `CLAUDE_QWEN_MODEL`, `CLAUDE_QWEN_START_SCRIPT`, `CLAUDE_QWEN_STOP_SCRIPT`.

When `claude-qwen` starts:
1. It checks `GET <baseUrl>/health` (2 s timeout).
2. If not `status=ok, loaded=true` and `startScript` exists, it runs `startScript -Detached` and waits for `/health` (Strata launcher allows up to 300 s).
3. Then it launches Claude Code with the Anthropic endpoint pointed at the local server.

### Local Qwen Vision (separate engine arm)

The default Qwen engine is started without `--vision`, so image uploads return
`400 this server was started without the vision encoder`. Vision is a **separate engine arm** because
it needs an extra CPU picture reader and a different config; it shares port `8092` (one engine on the
GPU at a time):

- `finetunning\configs\asteroid-engine-qwen4-dflash2-vision.json` — copy of the DFlash2 config with
  `--vision` and a `vision` section (`gpu: false`, CPU reader, 16 threads).
- `finetunning\scripts\start-engine-qwen4-dflash2-vision.ps1` — starts it and waits for
  `/health` with `images: true`.
- `finetunning\engines\strata-0231\build-vision\bin\Release\strata-vision.exe` — the 0.2.31 own-tower
  picture reader built from `terminal\tools\vision`.
- `finetunning\models\qwen4-vision\mmproj-BF16.gguf` — the 0.9 GB Qwen4 vision projector.

Add `visionStartScript` to `qwen.json` (done by `setup-claude-qwen.ps1 -VisionStartScript ...`). Then:

```powershell
claude-qwen-vision            # CLI: uses the vision arm (starts it if stopped)
claude-desktop-qwen-vision    # Claude Desktop: ensures vision arm is running, then launches the Qwen entry
```

When a text-only Qwen engine is already running, the vision launchers stop it with `stopScript`
and start the vision config instead; the reverse (`claude-qwen`) can reuse a running vision engine
because vision also serves text. The Claude Desktop Qwen entry (`Qwen (local)`, `http://127.0.0.1:8092`)
is reused — no separate configLibrary entry is needed because the engine now reports `images: true`.

Start/stop the engine manually from the Qwen workspace when needed:

```powershell
cd D:\ai\OffensiveLab\finetunning
.\scripts\start-engine-qwen4-dflash2.ps1 -Detached
.\scripts\stop-engine.ps1
```

Only one Strata engine can hold the GPU at a time; stop the `asteroid-llm` arm before starting the `finetunning` arm. The two arms bind the same port `8092`.

## Claude Desktop app (Windows, optional)

The Claude Code CLI launchers above do **not** launch the Claude Desktop app. Claude Desktop has its own third-party inference configuration under `%LOCALAPPDATA%\Claude-3p\configLibrary\`, and it can be configured with multiple provider entries (Claude.ai, DeepSeek, Qwen local) and launched in any mode:

```powershell
# Configure Claude Desktop for DeepSeek (one-time):
powershell -ExecutionPolicy Bypass -File .\scripts\setup-claude-desktop.ps1 -AddToPath

# Configure the local Qwen entry (one-time; needs the Qwen engine recipe):
powershell -ExecutionPolicy Bypass -File .\scripts\setup-claude-qwen.ps1 `
  -StartScript "D:\ai\OffensiveLab\finetunning\scripts\start-engine-qwen4-dflash2.ps1" `
  -VisionStartScript "D:\ai\OffensiveLab\finetunning\scripts\start-engine-qwen4-dflash2-vision.ps1" `
  -StopScript "D:\ai\OffensiveLab\finetunning\scripts\stop-engine.ps1" -AddToPath

# Launch / switch modes (updates applied config entry / deploymentMode and restarts Claude Desktop if needed):
claude-desktop-deepseek      # deploymentMode=3p, applied entry "DeepSeek" -> https://api.deepseek.com/anthropic
claude-desktop-qwen          # deploymentMode=3p, applied entry "Qwen (local)" -> http://127.0.0.1:8092
claude-desktop-qwen-vision   # separate launcher: switches/starts the Qwen vision arm (images) then launches Desktop
claude-desktop-anthropic     # deploymentMode=1p, standard Claude.ai sign-in
```

Direct scripts work too:

```powershell
.\scripts\run-claude-desktop-deepseek.ps1
.\scripts\run-claude-desktop-qwen.ps1
.\scripts\run-claude-desktop-qwen-vision.ps1
.\scripts\run-claude-desktop-anthropic.ps1
```

What the setup scripts write into `configLibrary`:

- **DeepSeek entry ("DeepSeek"):**
  - Gateway provider `https://api.deepseek.com/anthropic`, Bearer auth, static API key (the app encrypts it with Windows DPAPI on launch).
  - Model list: `claude-opus-5-5` labeled **DeepSeek V4 Pro**, `claude-sonnet-5` labeled **DeepSeek V4.1 Flash** (DeepSeek maps `claude-opus*` to `deepseek-v4-pro` and the others to `deepseek-flash`).
  - `modelDiscoveryEnabled: false`, because DeepSeek has no `/anthropic/v1/models` endpoint.
- **Local Qwen entry ("Qwen (local)"):**
  - Gateway provider `http://127.0.0.1:8092`, Bearer auth with placeholder key `strata-local` (the local Strata server has no API key configured).
  - Model list entry uses the required Anthropic ID `claude-sonnet-5` labeled **Qwen4 35B A3B (local)**; Strata accepts generic model IDs and answers with its loaded Qwen model.
  - `modelDiscoveryEnabled: false`, `modelPrefer1mContext: false` (model context is 262,144).
  - `builtinBrowserEnabled: true` and `isDesktopExtensionEnabled: true` (same browser/computer tooling as the DeepSeek entry).
  - `deploymentMode: "3p"`.
- Both entries live in the same `configLibrary`; the launcher switches `_meta.json`'s `appliedId`, so the DeepSeek entry and its sealed key are never overwritten by the Qwen setup.
- `deploymentMode: "3p"` for gateway entries, `"1p"` for Anthropic (Claude.ai) mode via the launcher.
- `builtinBrowserEnabled: true` — in third-party mode Claude Desktop's built-in browser is **off by default**; enabling it gives Claude/you a browser in Cowork and Code.
- `isDesktopExtensionEnabled: true` — in third-party mode installed desktop extensions (`.mcpb`/`.dxt`, such as Windows-MCP for computer use) are **off by default**; enabling it loads the ones already installed. Users cannot install new extensions while in third-party mode.

The `claude-desktop-*` launchers only restart Claude Desktop when the applied entry or deployment mode has to change; if it is already running in the requested mode, they just activate it. Closing/restarting kills only the Claude Desktop app processes under `WindowsApps\Claude_*`, not Claude Code CLI sessions. There is one Claude Desktop app instance at a time; use the CLI runners when you need Anthropic + DeepSeek + Qwen simultaneously.

> When you use the built-in browser or desktop extensions, the selected inference provider (DeepSeek or local Qwen) processes the pages/tool calls it receives. Public-site safety checks still go to `releases.claude.com`; private/localhost addresses are not sent there.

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

- Remove the launchers and stored keys: delete `~/.claude-runners/`.
- Remove the PATH entry if you added it: delete the `claude-code-runners` line from your shell rc file, or remove `%USERPROFILE%\.claude-runners\bin` from the Windows user `Path`.
- No global Claude Code settings were modified, so there is nothing else to undo.
- Claude Desktop: delete the DeepSeek / Qwen entries from `%LOCALAPPDATA%\Claude-3p\configLibrary\` (or run `claude-desktop-anthropic` to switch back to Claude.ai sign-in).
- Local Qwen engine state is in the Qwen workspace; use its `stop-engine.ps1` to free the GPU.

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| `Claude Code executable not found` | `npm install -g @anthropic-ai/claude-code`, or set `CLAUDE_BIN` to the binary path. |
| `DeepSeek API key not found` | Set `DEEPSEEK_API_KEY` or run setup; the file should be at `~/.claude-runners/deepseek.key`. |
| `DeepSeek key verification failed` | Check the key at <https://platform.deepseek.com/api_keys>, or rerun setup with `-SkipVerify` / `--skip-verify` when offline. |
| `Local Qwen engine is not responding at http://127.0.0.1:8092/health` | Start the engine (`start-engine-qwen4-dflash2.ps1 -Detached`), or set `startScript` in `~/.claude-runners/qwen.json` via `setup-claude-qwen.ps1`. Wait 1-3 min for model load. |
| `400 this server was started without the vision encoder ... cannot read images` | The text-only Qwen arm is running. Use the separate vision launcher (`claude-desktop-qwen-vision` or `claude-qwen-vision`) which stops it and starts the vision config (`start-engine-qwen4-dflash2-vision.ps1`, requires `strata-vision.exe` and `mmproj-BF16.gguf`). |
| `401` / authentication errors in DeepSeek mode | Make sure no stale `ANTHROPIC_API_KEY` or OAuth token is exported in a wrapper *above* the runner; the runner clears them for its child, but check `CLAUDE_BIN` points at real Claude Code. |
| `Port 8092 already in use` / two engines | Stop the other arm: `D:\ai\OffensiveLab\asteroid-llm\scripts\stop-engine.ps1` and `D:\ai\OffensiveLab\finetunning\scripts\stop-engine.ps1`. |
| Windows says scripts are blocked | Use `powershell -ExecutionPolicy Bypass -File .\scripts\run-claude.ps1 ...`, or `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`. |
| Anthropic mode unexpectedly talks to DeepSeek/Qwen | You bypassed the runner (`claude` directly) while provider variables were exported in that shell. Use `claude-anthropic` / the Anthropic runner, or open a fresh shell. |
| `unrecognized_model` / "doesn't recognize the model" warning | Use the runner defaults (`claude-sonnet-5` placeholder for DeepSeek and local Qwen). Raw IDs like `deepseek-flash[1m]` or `qwen4-...` are rejected/warned on newer Claude Code versions. |
| Two Claude Code windows do not see each other's sessions | Run both through the runners (they share `~/.claude`); `/resume` is per project directory, so start both in the same directory. Avoid resuming the *same* session id in two windows at once. |
| Claude Desktop: "no browser tool" / "can't use computer" in DeepSeek/Qwen mode | Third-party mode disables the built-in browser and desktop extensions by default. Rerun `setup-claude-desktop.ps1` / `setup-claude-qwen.ps1` (sets `builtinBrowserEnabled: true` and `isDesktopExtensionEnabled: true`), then fully restart Claude Desktop with `claude-desktop-deepseek` or `claude-desktop-qwen`. Only extensions already installed before entering third-party mode are loaded. |
| Claude Desktop launcher does nothing / wrong provider | The `claude-deepseek` / `claude-anthropic` / `claude-qwen` commands are for the CLI only. Use the `claude-desktop-*` launchers for the app. |
| Claude Desktop Qwen fails to connect | Make sure the local engine is running (`curl http://127.0.0.1:8092/health` returns `loaded:true`) and that port 8092 is not held by the other Strata arm. |

## Notes

- This repository is not affiliated with Anthropic or DeepSeek.
- It covers both **Claude Code CLI** (`claude-anthropic` / `claude-deepseek` / `claude-qwen` / `claude-qwen-vision`, plus `claude-multi`) and the **Claude Desktop app on Windows** (`claude-desktop-anthropic` / `claude-desktop-deepseek` / `claude-desktop-qwen` / `claude-desktop-qwen-vision`, configured through Claude Desktop's third-party inference settings under `%LOCALAPPDATA%\Claude-3p\configLibrary\`).
- Licensed under the MIT License.
