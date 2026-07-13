#!/bin/bash
# CC daemon starter — template
# Start a persistent Claude Code background daemon for a project.
# Source your .env first for CC_BASE_URL and CC_API_KEY.
#
# Usage:
#   source ../.env && ./cc-daemon-start.sh
#
# Or set vars directly:
#   CC_BASE_URL=http://localhost:20126/v1 CC_API_KEY=sk-xxxxx \
#     CC_MODEL=delegate CC_WORKDIR=/path/to/project \
#     ./cc-daemon-start.sh

set -euo pipefail

# Configuration (override via environment)
CC_BASE_URL="${CC_BASE_URL:-http://localhost:20126/v1}"
CC_API_KEY="${CC_API_KEY:-}"
CC_MODEL="${CC_MODEL:-delegate}"
CC_WORKDIR="${CC_WORKDIR:-$(pwd)}"
CC_DAEMON_NAME="${CC_DAEMON_NAME:-$(basename "$CC_WORKDIR")-daemon}"

if [ -z "$CC_API_KEY" ]; then
  echo "Error: CC_API_KEY not set. Source your .env file or export it."
  echo "  source path/to/.env"
  exit 1
fi

export OPENAI_API_KEY="$CC_API_KEY"
export OPENAI_BASE_URL="$CC_BASE_URL"
export CLAUDE_CODE_SKIP_UPDATES=1
unset ANTHROPIC_API_KEY ANTHROPIC_BASE_URL

cd "$CC_WORKDIR"

# Accept disclaimer first (idempotent)
claude --dangerously-skip-permissions -p "ok" </dev/null >/dev/null 2>&1 || true

# Start daemon — uses $CC_MODEL, persists idle workers
exec claude --bg --name "$CC_DAEMON_NAME" --dangerously-skip-permissions 2>&1
