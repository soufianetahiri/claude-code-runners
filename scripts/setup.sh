#!/usr/bin/env bash
# One-time setup for the Claude Code runners on Linux / macOS.
# Stores the DeepSeek API key in ~/.claude-runners/deepseek.key (chmod 600)
# and creates claude-anthropic / claude-deepseek launchers in ~/.claude-runners/bin.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG_DIR="${HOME}/.claude-runners"
KEY_FILE="${CONFIG_DIR}/deepseek.key"
BIN_DIR="${CONFIG_DIR}/bin"

install_claude=0
add_to_path=0
skip_verify=0
deepseek_key="${DEEPSEEK_API_KEY:-}"

usage() {
  cat <<'EOF'
Usage: setup.sh [options]

Options:
  --deepseek-key KEY   DeepSeek API key (prefer DEEPSEEK_API_KEY env var)
  --install-claude     Run 'npm install -g @anthropic-ai/claude-code' if missing
  --add-to-path        Append ~/.claude-runners/bin to PATH in your shell rc files
  --skip-verify        Do not verify the key against api.deepseek.com
  -h, --help           Show this help
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --deepseek-key)
      [[ $# -ge 2 ]] || { echo "--deepseek-key needs a value" >&2; exit 2; }
      deepseek_key="$2"; shift 2 ;;
    --install-claude) install_claude=1; shift ;;
    --add-to-path) add_to_path=1; shift ;;
    --skip-verify) skip_verify=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

find_claude() {
  local candidate
  if [[ -n "${CLAUDE_BIN:-}" && -x "${CLAUDE_BIN}" ]]; then
    printf '%s\n' "${CLAUDE_BIN}"; return 0
  fi
  if command -v claude >/dev/null 2>&1; then
    command -v claude; return 0
  fi
  for candidate in \
    "${HOME}/.local/bin/claude" \
    "${HOME}/.npm-global/bin/claude" \
    "/usr/local/bin/claude" \
    "/opt/homebrew/bin/claude"; do
    if [[ -x "${candidate}" ]]; then
      printf '%s\n' "${candidate}"; return 0
    fi
  done
  return 1
}

echo
echo "==> Checking Claude Code"
if ! claude_bin="$(find_claude)"; then
  should_install="${install_claude}"
  if [[ "${should_install}" -eq 0 ]]; then
    read -r -p "Claude Code was not found. Install it now with npm (global)? [y/N] " answer || true
    if [[ "${answer:-}" =~ ^[Yy]([Ee][Ss])?$ ]]; then should_install=1; fi
  fi
  if [[ "${should_install}" -eq 1 ]]; then
    if ! command -v npm >/dev/null 2>&1; then
      echo "npm was not found. Install Node.js 18+ and run 'npm install -g @anthropic-ai/claude-code'." >&2
      exit 1
    fi
    npm install -g @anthropic-ai/claude-code
    claude_bin="$(find_claude || true)"
  fi
fi
if [[ -z "${claude_bin:-}" ]]; then
  echo "Claude Code was not found. Install it with 'npm install -g @anthropic-ai/claude-code' or set CLAUDE_BIN, then rerun setup." >&2
  exit 1
fi
echo "Claude Code: ${claude_bin}"
"${claude_bin}" --version 2>/dev/null | head -n 1 || true

echo
echo "==> Configuring DeepSeek API key"
if [[ -z "${deepseek_key}" && -f "${KEY_FILE}" ]]; then
  deepseek_key="$(tr -d '\r\n' < "${KEY_FILE}")"
  echo "Using existing key from ${KEY_FILE}"
fi
if [[ -z "${deepseek_key}" ]]; then
  if [[ ! -t 0 ]]; then
    echo "No DeepSeek API key provided. Set DEEPSEEK_API_KEY or pass --deepseek-key." >&2
    exit 1
  fi
  read -r -s -p "Enter your DeepSeek API key (input hidden): " deepseek_key
  echo
fi
deepseek_key="$(printf '%s' "${deepseek_key}" | tr -d '\r\n')"
if [[ -z "${deepseek_key}" ]]; then
  echo "No DeepSeek API key provided. Get one at https://platform.deepseek.com/api_keys" >&2
  exit 1
fi

if [[ "${skip_verify}" -eq 0 ]]; then
  echo "Verifying the key against https://api.deepseek.com/models ..."
  if command -v curl >/dev/null 2>&1; then
    if body="$(curl -fsS --max-time 30 -H "Authorization: Bearer ${deepseek_key}" https://api.deepseek.com/models 2>/dev/null)"; then
      models="$(printf '%s' "${body}" | grep -o '"id"[[:space:]]*:[[:space:]]*"[^"]*"' | sed 's/.*"\([^"]*\)"$/\1/' | paste -sd ', ' - || true)"
      if [[ -n "${models}" ]]; then
        echo "Key verified. Available models: ${models}"
      else
        echo "Key verified."
      fi
    else
      echo "DeepSeek key verification failed. Check the key and your network connection, or rerun with --skip-verify." >&2
      exit 1
    fi
  else
    echo "curl not found; skipping key verification."
  fi
fi

umask 077
mkdir -p "${CONFIG_DIR}" "${BIN_DIR}"
printf '%s' "${deepseek_key}" > "${KEY_FILE}"
chmod 600 "${KEY_FILE}"
echo "Saved DeepSeek key to ${KEY_FILE}"

echo
echo "==> Creating launchers"
cat > "${BIN_DIR}/claude-anthropic" <<EOF
#!/usr/bin/env bash
exec "${REPO_DIR}/scripts/run-claude.sh" anthropic "\$@"
EOF
cat > "${BIN_DIR}/claude-deepseek" <<EOF
#!/usr/bin/env bash
exec "${REPO_DIR}/scripts/run-claude.sh" deepseek "\$@"
EOF
chmod 700 "${BIN_DIR}/claude-anthropic" "${BIN_DIR}/claude-deepseek"
for f in "${REPO_DIR}/scripts/"*.sh; do chmod +x "${f}"; done
echo "Created ${BIN_DIR}/claude-anthropic"
echo "Created ${BIN_DIR}/claude-deepseek"

if [[ "${add_to_path}" -eq 1 ]]; then
  echo
  echo "==> Adding ${BIN_DIR} to PATH"
  line="export PATH=\"${BIN_DIR}:\$PATH\" # claude-code-runners"
  for rc in "${HOME}/.bashrc" "${HOME}/.zshrc" "${HOME}/.profile"; do
    if [[ -f "${rc}" ]] || [[ "${rc}" == "${HOME}/.profile" ]]; then
      if ! grep -Fq "# claude-code-runners" "${rc}" 2>/dev/null; then
        printf '\n%s\n' "${line}" >> "${rc}"
        echo "Updated ${rc}"
      fi
    fi
  done
  echo "Open a new shell (or source your rc file) to use the launchers."
fi

echo
echo "==> Done"
echo "Run Claude Code with:"
echo "  claude-deepseek      (DeepSeek, interactive)"
echo "  claude-anthropic     (Anthropic, interactive)"
if [[ "${add_to_path}" -eq 0 ]]; then
  echo
  echo "The launchers are in ${BIN_DIR} (not added to PATH)."
  echo "Rerun setup with --add-to-path, or call the scripts in ${REPO_DIR}/scripts directly."
fi
echo
echo "Examples (direct scripts):"
echo "  '${REPO_DIR}/scripts/run-claude-deepseek.sh'"
echo "  '${REPO_DIR}/scripts/run-claude-deepseek.sh' -p 'Explain this repo'"
echo "  '${REPO_DIR}/scripts/run-claude-anthropic.sh' --continue"
