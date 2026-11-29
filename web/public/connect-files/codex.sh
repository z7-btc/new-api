#!/usr/bin/env bash
# SuperAI connector for Codex (macOS / Linux)
# Usage:  curl -fsSL https://superai.day/connect-files/codex.sh | bash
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

printf '\nSuperAI connector - Codex (macOS / Linux)\n'
printf -- '----------------------------------------\n'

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

# ------------------------------------------------------------- 3. install Codex
step 'Step 3/3: Codex + config'
if command -v codex >/dev/null 2>&1; then
  ok "Codex already installed: $(command -v codex)"
else
  printf '  installing @openai/codex from the mirror ...\n'
  if ! npm install -g @openai/codex --registry="$REGISTRY"; then
    printf 'npm install failed.\n' >&2
    printf 'If it was a permission error (EACCES), re-run with sudo:\n' >&2
    printf '  sudo npm install -g @openai/codex --registry=%s\n' "$REGISTRY" >&2
    exit 1
  fi
  ok 'Codex installed.'
fi

# npm may place the binary in a prefix that is not on PATH; wire it up.
if ! command -v codex >/dev/null 2>&1; then
  NPM_PREFIX="$(npm prefix -g 2>/dev/null || true)"
  if [ -n "$NPM_PREFIX" ] && [ -x "$NPM_PREFIX/bin/codex" ]; then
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

config_dir="$HOME/.codex"
config_path="$config_dir/config.toml"
mkdir -p "$config_dir"
if [ -f "$config_path" ]; then
  bak="$config_path.bak-$(date +%Y%m%d%H%M%S)"
  cp "$config_path" "$bak"
  ok "Backup: $bak"
fi

filtered="$(mktemp)"
if [ -f "$config_path" ]; then
  awk '
    BEGIN { section = ""; skip = 0 }
    {
      line = $0
      trim = line
      gsub(/^[ \t]+|[ \t]+$/, "", trim)
      if (trim ~ /^\[.*\]$/) {
        sec = trim
        gsub(/^\[|\]$/, "", sec)
        gsub(/^[ \t]+|[ \t]+$/, "", sec)
        section = sec
        if (sec == "model_providers.superai") { skip = 1; next }
        skip = 0
      }
      if (skip) next
      if (section == "" && trim ~ /^(model|model_provider|review_model)[ \t]*=/) next
      print line
    }
  ' "$config_path" > "$filtered"
fi

{
  printf 'model = "gpt-6.2-sol"\n'
  printf 'model_provider = "superai"\n'
  printf 'review_model = "gpt-6.1-terra"\n'
  printf '\n'
  if [ -s "$filtered" ]; then
    cat "$filtered"
    printf '\n'
  fi
  printf '[model_providers.superai]\n'
  printf 'name = "SuperAI"\n'
  printf 'base_url = "%s/v1"\n' "$BASE_URL"
  printf 'env_key = "SUPERAI_API_KEY"\n'
  printf 'wire_api = "responses"\n'
} > "$config_path"
rm -f "$filtered"
ok "Saved $config_path"

# API key as a shell environment variable
rc="$(rc_file)"
mkdir -p "$(dirname "$rc")"
if [ -f "$rc" ]; then
  tmp_rc="$(mktemp)"
  if is_fish; then
    awk '!/^set -gx SUPERAI_API_KEY /' "$rc" > "$tmp_rc"
  else
    awk '!/^export SUPERAI_API_KEY=/' "$rc" > "$tmp_rc"
  fi
  cat "$tmp_rc" > "$rc"
  rm -f "$tmp_rc"
fi
if is_fish; then
  printf 'set -gx SUPERAI_API_KEY "%s"\n' "$KEY" >> "$rc"
else
  printf 'export SUPERAI_API_KEY="%s"\n' "$KEY" >> "$rc"
fi
chmod 600 "$rc" 2>/dev/null || true
export SUPERAI_API_KEY="$KEY"
ok "Stored SUPERAI_API_KEY in $rc (takes effect in new terminals)."

# Current Codex refuses to load a config that still uses the removed chat transport.
if grep -q 'wire_api *= *"chat"' "$config_path" 2>/dev/null; then
  warn 'This config still has provider(s) with wire_api = "chat", which current Codex refuses to load.'
  warn 'Change those entries to "responses" or remove them.'
fi

if command -v codex >/dev/null 2>&1; then
  ver="$(codex --version 2>/dev/null || true)"
  if [ -n "$ver" ]; then ok "codex --version: $ver"; fi
else
  warn 'Open a new terminal so the updated PATH takes effect, then run: codex'
fi

printf '\nDone.\n'
printf '  Start a NEW terminal window, then run: codex\n'
printf '  Default model: gpt-6.2-sol   (code review: gpt-6.1-terra)\n'
printf '  Any other model: codex --model gpt-6.2-astra\n'
printf '  codex --version only proves the binary runs; the first real request proves the config.\n\n'
