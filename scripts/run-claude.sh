#!/usr/bin/env bash
# Claude Code runner: official Anthropic, DeepSeek or local Qwen in the same terminal.
# Usage: run-claude.sh <anthropic|deepseek|qwen> [--] [claude args...]
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: run-claude.sh <anthropic|deepseek|qwen> [--] [claude args...]

Providers:
  anthropic   Claude Code against Anthropic (Claude subscription login or ANTHROPIC_API_KEY)
  deepseek    Claude Code against DeepSeek's Anthropic-compatible endpoint
  qwen        Claude Code against the local Qwen4 engine (default http://127.0.0.1:8092)

Environment:
  CLAUDE_BIN            Explicit path to the Claude Code executable
  DEEPSEEK_API_KEY      DeepSeek API key (otherwise read from ~/.claude-runners/deepseek.key)
  CLAUDE_QWEN_BASE_URL  Override the local Qwen engine base URL
  CLAUDE_QWEN_MODEL     Override the local Qwen model name

Examples:
  ./run-claude.sh deepseek
  ./run-claude.sh qwen -- -p "Explain this repo"
  ./run-claude.sh anthropic -- --continue
EOF
}

find_claude() {
  local candidate
  if [[ -n "${CLAUDE_BIN:-}" && -x "${CLAUDE_BIN}" ]]; then
    printf '%s\n' "${CLAUDE_BIN}"
    return 0
  fi
  if command -v claude >/dev/null 2>&1; then
    command -v claude
    return 0
  fi
  for candidate in \
    "${HOME}/.local/bin/claude" \
    "${HOME}/.npm-global/bin/claude" \
    "/usr/local/bin/claude" \
    "/opt/homebrew/bin/claude"; do
    if [[ -x "${candidate}" ]]; then
      printf '%s\n' "${candidate}"
      return 0
    fi
  done
  # Claude Desktop's bundled Claude Code on macOS.
  local bundled
  bundled="$(find "${HOME}/Library/Application Support/Claude/claude-code" -type f -name claude 2>/dev/null | sort | tail -n 1 || true)"
  if [[ -n "${bundled}" && -x "${bundled}" ]]; then
    printf '%s\n' "${bundled}"
    return 0
  fi
  return 1
}

if [[ $# -eq 0 || "${1:-}" == "-h" || "${1:-}" == "--help" || "${1:-}" == "help" ]]; then
  usage
  exit 0
fi

provider="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"
shift
case "${provider}" in
  anthropic|deepseek|qwen) ;;
  *)
    echo "Unknown provider '${provider}'. Use 'anthropic', 'deepseek' or 'qwen'." >&2
    usage >&2
    exit 2
    ;;
esac

if [[ $# -gt 0 && "${1:-}" == "--" ]]; then
  shift
fi

if ! claude_bin="$(find_claude)"; then
  echo "Claude Code executable not found. Install it with 'npm install -g @anthropic-ai/claude-code', or set CLAUDE_BIN." >&2
  exit 127
fi

# Variables that can redirect Claude Code away from the selected provider.
unset_args=(
  -u ANTHROPIC_BASE_URL
  -u ANTHROPIC_AUTH_TOKEN
  -u ANTHROPIC_MODEL
  -u ANTHROPIC_DEFAULT_OPUS_MODEL
  -u ANTHROPIC_DEFAULT_SONNET_MODEL
  -u ANTHROPIC_DEFAULT_HAIKU_MODEL
  -u CLAUDE_CODE_SUBAGENT_MODEL
  -u CLAUDE_CODE_EFFORT_LEVEL
  -u CLAUDE_CODE_AUTO_COMPACT_WINDOW
  -u CLAUDE_CODE_MAX_CONTEXT_TOKENS
  -u CLAUDE_CODE_DISABLE_1M_CONTEXT
  -u CLAUDE_CODE_OAUTH_TOKEN
  -u CLAUDE_CODE_USE_BEDROCK
  -u CLAUDE_CODE_USE_VERTEX
  -u CLAUDE_CODE_USE_FOUNDRY
)

if [[ "${provider}" == "deepseek" ]]; then
  key="${DEEPSEEK_API_KEY:-}"
  if [[ -z "${key}" && -f "${HOME}/.claude-runners/deepseek.key" ]]; then
    key="$(tr -d '\r\n' < "${HOME}/.claude-runners/deepseek.key")"
  fi
  if [[ -z "${key}" ]]; then
    echo "DeepSeek API key not found. Set DEEPSEEK_API_KEY or run scripts/setup.sh (stores ~/.claude-runners/deepseek.key)." >&2
    exit 2
  fi
  # DeepSeek maps claude-opus* -> deepseek-v4-pro and claude-sonnet*/claude-haiku*
  # -> deepseek-flash. Using Claude IDs keeps Claude Code's model registry happy
  # (raw DeepSeek IDs trigger "unrecognized model" warnings, and the "[1m]" suffix
  # is rejected on newer Claude Code builds).
  exec env "${unset_args[@]}" -u ANTHROPIC_API_KEY \
    ANTHROPIC_BASE_URL="https://api.deepseek.com/anthropic" \
    ANTHROPIC_AUTH_TOKEN="${key}" \
    ANTHROPIC_MODEL="claude-sonnet-5" \
    ANTHROPIC_DEFAULT_OPUS_MODEL="claude-opus-5-5" \
    ANTHROPIC_DEFAULT_SONNET_MODEL="claude-sonnet-5" \
    ANTHROPIC_DEFAULT_HAIKU_MODEL="claude-haiku-5-5" \
    CLAUDE_CODE_SUBAGENT_MODEL="claude-sonnet-5" \
    CLAUDE_CODE_EFFORT_LEVEL="max" \
    CLAUDE_CODE_AUTO_COMPACT_WINDOW="786432" \
    "${claude_bin}" "$@"
elif [[ "${provider}" == "qwen" ]]; then
  qwen_base_url="${CLAUDE_QWEN_BASE_URL:-http://127.0.0.1:8092}"
  qwen_model="${CLAUDE_QWEN_MODEL:-qwen4-35b-a3b-unsloth-ud-q4_k_m}"
  if [[ -f "${HOME}/.claude-runners/qwen.json" ]] && command -v python3 >/dev/null 2>&1; then
    eval "$(python3 - "${HOME}/.claude-runners/qwen.json" <<'PY'
import json, shlex, sys
try:
    c = json.load(open(sys.argv[1], encoding="utf-8"))
    if c.get("baseUrl"): print("qwen_base_url=" + shlex.quote(str(c["baseUrl"])))
    if c.get("model"): print("qwen_model=" + shlex.quote(str(c["model"])))
except Exception:
    pass
PY
)"
  fi
  qwen_base_url="${qwen_base_url%/}"
  health="$(curl -fsS --max-time 3 "${qwen_base_url}/health" 2>/dev/null || true)"
  if [[ "${health}" != *'"status":"ok"'* && "${health}" != *'"status": "ok"'* ]]; then
    echo "Local Qwen engine is not responding at ${qwen_base_url}/health. Start it first (see finetunning docs/SERVE.md)." >&2
    exit 2
  fi
  qwen_wire_model="${qwen_model}"
  if [[ "${qwen_wire_model}" != claude-* ]]; then qwen_wire_model="claude-sonnet-5"; fi
  exec env "${unset_args[@]}" -u ANTHROPIC_API_KEY \
    ANTHROPIC_BASE_URL="${qwen_base_url}" \
    ANTHROPIC_AUTH_TOKEN="strata-local" \
    ANTHROPIC_MODEL="${qwen_wire_model}" \
    ANTHROPIC_DEFAULT_OPUS_MODEL="${qwen_wire_model}" \
    ANTHROPIC_DEFAULT_SONNET_MODEL="${qwen_wire_model}" \
    ANTHROPIC_DEFAULT_HAIKU_MODEL="${qwen_wire_model}" \
    CLAUDE_CODE_SUBAGENT_MODEL="${qwen_wire_model}" \
    CLAUDE_CODE_AUTO_COMPACT_WINDOW="220000" \
    "${claude_bin}" "$@"
else
  exec env "${unset_args[@]}" "${claude_bin}" "$@"
fi
