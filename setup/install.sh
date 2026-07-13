#!/bin/bash
# Installer: hermes-claude-code
# Symlinks scripts, registers MCP with Hermes, creates .env template.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPTS_DIR="$REPO_DIR/scripts"
HERMES_SCRIPTS="${HOME}/.hermes/scripts"
HERMES_CONFIG="${HOME}/.hermes/config.yaml"

echo "=== Hermes + Claude Code Installer ==="

# 1. Symlink scripts
echo "[1/3] Symlinking scripts..."
mkdir -p "$HERMES_SCRIPTS"
for f in claude-code-run.sh cc-mcp-server.py cc-daemon-manager.py; do
    src="$SCRIPTS_DIR/$f"
    dst="$HERMES_SCRIPTS/$f"
    if [ -f "$src" ]; then
        ln -sf "$src" "$dst"
        chmod +x "$src"
        echo "  → $dst"
    fi
done

# 2. Create .env template
echo "[2/3] Creating .env template..."
ENV_FILE="$REPO_DIR/.env"
if [ ! -f "$ENV_FILE" ]; then
    cat > "$ENV_FILE" << 'EOF'
# Claude Code API configuration
# Set ONE of the following:

# Option A: Direct API key
# CC_API_KEY=sk-your-api-key

# Option B: SQLite DB path (VansRouter/9Router)
# CC_DB_PATH=${HOME}/.vansrouter/db/data.sqlite
# CC_DB_KEY_NAME="Claude Code"

# API endpoint (OpenAI-compatible)
# CC_BASE_URL=http://localhost:20126/v1

# Model mapping (optional — defaults below)
# CC_MODEL_OPUS=opus-level
# CC_MODEL_SONNET=sonnet-level
# CC_MODEL_HAIKU=haiku-level
EOF
    echo "  → $ENV_FILE (edit with your API config)"
else
    echo "  → $ENV_FILE (already exists)"
fi

# 3. Register MCP with Hermes
echo "[3/3] Registering MCP in Hermes config..."
if command -v hermes &>/dev/null; then
    if ! hermes mcp list 2>/dev/null | grep -q "claude-code"; then
        PYTHON=$(command -v python3)
        cat >> "$HERMES_CONFIG" << HERMESEOF

mcp:
  claude-code:
    command: ${PYTHON}
    args:
      - ${HERMES_SCRIPTS}/cc-mcp-server.py
HERMESEOF
        echo "  → Added claude-code MCP server to ${HERMES_CONFIG}"
        echo "  → Run: hermes gateway restart"
    else
        echo "  → claude-code MCP already registered"
    fi
else
    echo "  ! hermes CLI not found. Add MCP manually (see docs/MANUAL_SETUP.md)"
fi

echo ""
echo "=== Done! ==="
echo ""
echo "Next steps:"
echo "  1. Edit ${REPO_DIR}/.env with your API details"
echo "  2. Source it: source ${REPO_DIR}/.env"
echo "  3. Restart Hermes: hermes gateway restart"
echo ""
echo "  4. Test: cd /tmp && \${HERMES_SCRIPTS}/claude-code-run.sh -m haiku 'print(\"hello\")'"
