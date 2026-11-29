#!/usr/bin/env bash
# SuperAI connector for Claude Code (macOS / Linux)
# Usage:  curl -fsSL https://superai.day/connect-files/claude.sh | bash
# Re-running is safe: every config file it edits is backed up first.
set -euo pipefail

BASE_URL="https://superai.day"
REGISTRY="https://registry.npmmirror.com"
NODE_VERSION="v22.22.0"
NODE_DIR="$HOME/.local/share/superai/node"

step() { printf '\n==> %s\n' "$*"; }
ok()   { printf '  [ok] %s\n' "$*"; }
warn() { printf '  [!]  %s\n' "$*"; }

# The shell rc file to append to, honouring fish (which does not read .profile).
rc_file() {
  case "$(basename "${SHELL:-bash}")" in
    zsh)  printf '%s\n' "$HOME/.zshrc" ;;
    bash) printf '%s\n' "$HOME/.bashrc" ;;
    fish) printf '%s\n' "$HOME/.config/fish/config.fish" ;;
    *)    printf '%s\n' "$HOME/.profile" ;;
  esac
}
is_fish() { [ "$(basename "${SHELL:-bash}")" = "fish" ]; }

printf '\nSuperAI connector - Claude Code (macOS / Linux)\n'
printf -- '----------------------------------------------\n'

# ---------------------------------------------------------------- 1. API key
KEY="${SUPERAI_KEY:-}"
step "Step 1/3: your SuperAI API key"
if [ -z "$KEY" ]; then
  # Under `curl ... | bash` stdin is the script itself, so a plain `read`
  # would swallow the next line of source. Read from the terminal instead.
  if [ -r /dev/tty ]; then
    printf '  Create one here: SuperAI console -> API Keys (starts with sk-)\n'
    printf '  Paste your API key: '
    stty -echo < /dev/tty 2>/dev/null || true
    IFS= read -r KEY < /dev/tty || true
    stty echo < /dev/tty 2>/dev/null || true
    printf '\n'
  else
    printf 'No terminal available to read the API key.\n' >&2
    printf 'Run this script from an interactive terminal, or set SUPERAI_KEY first.\n' >&2
    exit 1
  fi
else
  ok 'Using the API key from the SUPERAI_KEY environment variable.'
fi
KEY="$(printf '%s' "$KEY" | tr -d '[:space:]')"
if [ -z "$KEY" ]; then
  printf 'No API key provided. Aborted.\n' >&2
  exit 1
fi
case "$KEY" in
  sk-*) ;;
  *) warn 'The key does not start with "sk-" - continuing anyway.' ;;
esac

# ---------------------------------------------------------------- 2. Node.js
step "Step 2/3: checking Node.js (>= 22)"
find_node() {
  if command -v node >/dev/null 2>&1; then
    command -v node
    return 0
  fi
  if [ -x "$NODE_DIR/bin/node" ]; then
    printf '%s\n' "$NODE_DIR/bin/node"
    return 0
  fi
  return 1
}

node_ok=false
NODE_BIN=""
if NODE_BIN="$(find_node)"; then
  NODE_VER="$("$NODE_BIN" -v 2>/dev/null | tr -d '[:space:]' || true)"
  MAJOR="$(printf '%s' "$NODE_VER" | sed -n 's/^v\([0-9][0-9]*\)\..*/\1/p')"
  if [ -n "$MAJOR" ] && [ "$MAJOR" -ge 22 ]; then
    node_ok=true
    ok "Node $NODE_VER found: $NODE_BIN"
  else
    warn "Node $NODE_VER is too old (need >= 22); installing a portable copy."
  fi
fi

if [ "$node_ok" != true ]; then
  warn 'No usable Node.js - downloading a portable build (no sudo needed).'
  os="$(uname -s)"
  arch="$(uname -m)"
  case "$os" in
    Darwin)
      case "$arch" in
        arm64) plat="darwin-arm64" ;;
        *)     plat="darwin-x64" ;;
      esac
      ;;
    Linux)
      case "$arch" in
        aarch64|arm64) plat="linux-arm64" ;;
        *)             plat="linux-x64" ;;
      esac
      ;;
    *)
      printf 'Unsupported OS: %s. Aborted.\n' "$os" >&2
      exit 1
      ;;
  esac

  url="$REGISTRY/-/binary/node/$NODE_VERSION/node-$NODE_VERSION-$plat.tar.gz"
  tmp="$(mktemp -d)"
  printf '  downloading %s\n' "$url"
  curl -fsSL "$url" -o "$tmp/node.tar.gz"
  mkdir -p "$NODE_DIR"
  tar -xzf "$tmp/node.tar.gz" -C "$NODE_DIR" --strip-components=1
  rm -rf "$tmp"
  if [ "$os" = "Darwin" ]; then
    xattr -dr com.apple.quarantine "$NODE_DIR" 2>/dev/null || true
  fi
  NODE_BIN="$NODE_DIR/bin/node"
  if [ ! -x "$NODE_BIN" ]; then
    printf 'Failed to unpack Node.js. Aborted.\n' >&2
    exit 1
  fi
  ok "Portable Node.js installed: $NODE_BIN"
fi

export PATH="$(dirname "$NODE_BIN"):$PATH"

# make the portable Node survive new shells
case "$NODE_BIN" in
  "$NODE_DIR"/*)
    rc="$(rc_file)"
    mkdir -p "$(dirname "$rc")"
    if ! grep -q 'SuperAI portable node' "$rc" 2>/dev/null; then
      {
        printf '\n# SuperAI portable node\n'
        if is_fish; then
          printf 'fish_add_path "%s/bin"\n' "$NODE_DIR"
        else
          printf 'export PATH="%s/bin:$PATH"\n' "$NODE_DIR"
        fi
      } >> "$rc"
      ok "Added the portable Node to PATH in $rc (takes effect in new terminals)."
    fi
    ;;
esac

NPM_BIN="$(command -v npm || true)"
if [ -z "$NPM_BIN" ]; then
  NPM_BIN="$(dirname "$NODE_BIN")/npm"
fi
if [ ! -x "$NPM_BIN" ] && ! command -v npm >/dev/null 2>&1; then
  printf 'npm not found. Aborted.\n' >&2
  exit 1
fi

# ------------------------------------------------------- 3. install Claude Code
step 'Step 3/3: Claude Code + settings'
if command -v claude >/dev/null 2>&1; then
  ok "Claude Code already installed: $(command -v claude)"
else
  printf '  installing @anthropic-ai/claude-code from the mirror ...\n'
  if ! npm install -g @anthropic-ai/claude-code --registry="$REGISTRY"; then
    printf 'npm install failed.\n' >&2
    printf 'If it was a permission error (EACCES), re-run with sudo:\n' >&2
    printf '  sudo npm install -g @anthropic-ai/claude-code --registry=%s\n' "$REGISTRY" >&2
    exit 1
  fi
  ok 'Claude Code installed.'
fi

# npm may place the binary in a prefix that is not on PATH; wire it up.
if ! command -v claude >/dev/null 2>&1; then
  NPM_PREFIX="$(npm prefix -g 2>/dev/null || true)"
  if [ -n "$NPM_PREFIX" ] && [ -x "$NPM_PREFIX/bin/claude" ]; then
    export PATH="$NPM_PREFIX/bin:$PATH"
    rc="$(rc_file)"
    mkdir -p "$(dirname "$rc")"
    if ! grep -q 'SuperAI npm global bin' "$rc" 2>/dev/null; then
      {
        printf '\n# SuperAI npm global bin\n'
        if is_fish; then
          printf 'fish_add_path "%s/bin"\n' "$NPM_PREFIX"
        else
          printf 'export PATH="%s/bin:$PATH"\n' "$NPM_PREFIX"
        fi
      } >> "$rc"
      ok "Added $NPM_PREFIX/bin to PATH in $rc (takes effect in new terminals)."
    fi
  fi
fi

settings_dir="$HOME/.claude"
settings_path="$settings_dir/settings.json"
mkdir -p "$settings_dir"
if [ -f "$settings_path" ]; then
  bak="$settings_path.bak-$(date +%Y%m%d%H%M%S)"
  cp "$settings_path" "$bak"
  ok "Backup: $bak"
fi

SUPERAI_SETTINGS="$settings_path" SUPERAI_KEY="$KEY" SUPERAI_BASE="$BASE_URL" "$NODE_BIN" <<'NODE'
const fs = require('fs')
const path = require('path')
const p = process.env.SUPERAI_SETTINGS
let j = {}
if (fs.existsSync(p)) {
  try {
    j = JSON.parse(fs.readFileSync(p, 'utf8')) || {}
  } catch (e) {
    console.error('  [!]  Existing settings.json is not valid JSON; writing a fresh one (backup kept).')
    j = {}
  }
}
if (typeof j.env !== 'object' || j.env === null || Array.isArray(j.env)) j.env = {}
Object.assign(j.env, {
  ANTHROPIC_BASE_URL: process.env.SUPERAI_BASE,
  ANTHROPIC_AUTH_TOKEN: process.env.SUPERAI_KEY,
  ANTHROPIC_DEFAULT_OPUS_MODEL: 'claude-opus-5-5',
  ANTHROPIC_DEFAULT_SONNET_MODEL: 'claude-sonnet-5-5',
  ANTHROPIC_DEFAULT_HAIKU_MODEL: 'claude-haiku-5-5',
})
// Stale Anthropic vars would silently win over the values above:
// ANTHROPIC_API_KEY is sent as x-api-key (SuperAI prefers it over the Bearer
// token), ANTHROPIC_MODEL overrides the /model seats, and the Bedrock/Vertex
// switches bypass the base URL entirely. The backup keeps the originals.
const stale = [
  'ANTHROPIC_API_KEY',
  'ANTHROPIC_MODEL',
  'ANTHROPIC_SMALL_FAST_MODEL',
  'CLAUDE_CODE_USE_BEDROCK',
  'CLAUDE_CODE_USE_VERTEX',
]
const removed = stale.filter((k) => k in j.env)
for (const k of removed) delete j.env[k]
fs.mkdirSync(path.dirname(p), { recursive: true })
fs.writeFileSync(p, JSON.stringify(j, null, 2) + '\n')
fs.chmodSync(p, 0o600)
if (removed.length) {
  console.log('  [ok] Removed stale settings: ' + removed.join(', ') + ' (originals in the backup)')
}
NODE
ok "Saved $settings_path"

if command -v claude >/dev/null 2>&1; then
  ver="$(claude --version 2>/dev/null || true)"
  if [ -n "$ver" ]; then ok "claude --version: $ver"; fi
else
  warn 'Open a new terminal so the updated PATH takes effect, then run: claude'
fi

printf '\nDone.\n'
printf '  Start a NEW terminal window, then run: claude\n'
printf '  Switch models inside Claude Code: /model opus | /model sonnet | /model haiku\n'
printf '  Any other model: claude --model claude-fable-5-1\n'
printf '  If your shell profile exports ANTHROPIC_API_KEY or ANTHROPIC_MODEL, remove those lines.\n\n'
