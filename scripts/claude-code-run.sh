#!/bin/bash
# Claude Code wrapper — provider-agnostic
# Hermes → Claude Code via any OpenAI-compatible API.
#
# Usage: claude-code-run.sh [options] "task description"
#        cat file | claude-code-run.sh [options] "analyze this"
#        git diff | claude-code-run.sh [options] "summarize changes"
#
# Options:
#   -m model      Model tier: haiku, sonnet (default), opus, delegate, high-think, image
#   -w workdir    Project directory (auto-init git + CLAUDE.md if missing)
#   -b budget     Max USD budget (--max-budget-usd)
#   -t turns      Max conversation turns (--max-turns)
#   -o format     Output format: text (default), json, stream-json
#   -c            Continue most recent session in workdir
#   -r session    Resume specific session ID
#   -s            Streaming output (real-time)
#   -d dirs       Additional directories (--add-dir)
#   -a prompt     Append system prompt (--append-system-prompt)
#   -e effort     Reasoning effort: low, medium, high, max, auto
#   -f model      Fallback model on overload (--fallback-model)
#   -p pr         Review GitHub PR (--from-pr N)
#   -W name       Isolated git worktree (--worktree name)
#   -j schema     JSON schema for structured output
#   -l tools      Allowed tools (e.g. "Read,Edit,Bash(git *)")
#   -D tools      Disallowed tools
#   -P mode       Permission mode: default, acceptEdits, plan, auto, dontAsk, bypassPermissions
#   -B            Bare mode: skip hooks/plugins/CLAUDE.md (fastest startup)
#   -T            tmux interactive mode (multi-turn REPL)
#   -v            Verbose output
#
# Environment variables:
#   CC_BASE_URL          OpenAI-compatible API endpoint (default: http://localhost:20126/v1)
#   CC_API_KEY           API key (takes precedence over DB lookup)
#   CC_DB_PATH           SQLite DB path for key lookup (alternative to CC_API_KEY)
#   CC_DB_KEY_NAME       API key name in SQLite DB (default: "Claude Code")
#   CC_MODEL_OPUS        Model name for opus tier (default: opus-level)
#   CC_MODEL_SONNET      Model name for sonnet tier (default: sonnet-level)
#   CC_MODEL_HAIKU       Model name for haiku tier (default: haiku-level)
#   CC_MODEL_DELEGATE    Model name for delegate (default: delegate)
#   CC_MODEL_HIGH_THINK  Model name for high-think (default: high-think)
#   CC_MODEL_IMAGE       Model name for image (default: image)
#   CC_SKIP_GIT_INIT     Set to "1" to skip auto git init
#
# Examples:
#   CC_BASE_URL=https://openrouter.ai/api/v1 CC_API_KEY=sk-xxxxx \
#     claude-code-run.sh -m sonnet -w /project "Add tests"
#
#   CC_BASE_URL=http://localhost:20126/v1 \
#     claude-code-run.sh -m haiku -w /project "Fix typo"

set -euo pipefail

# Override Hermes foreground timeout cap → unlimited for long CC tasks
export TERMINAL_MAX_FOREGROUND_TIMEOUT=86400

# === Configuration from environment ===
CC_BASE_URL="${CC_BASE_URL:-http://localhost:20126/v1}"
CC_API_KEY="${CC_API_KEY:-}"
CC_DB_PATH="${CC_DB_PATH:-}"
CC_DB_KEY_NAME="${CC_DB_KEY_NAME:-Claude Code}"

# Model mapping (configurable via env)
CC_MODEL_OPUS="${CC_MODEL_OPUS:-opus-level}"
CC_MODEL_SONNET="${CC_MODEL_SONNET:-sonnet-level}"
CC_MODEL_HAIKU="${CC_MODEL_HAIKU:-haiku-level}"
CC_MODEL_DELEGATE="${CC_MODEL_DELEGATE:-delegate}"
CC_MODEL_HIGH_THINK="${CC_MODEL_HIGH_THINK:-high-think}"
CC_MODEL_IMAGE="${CC_MODEL_IMAGE:-image}"
CC_SKIP_GIT_INIT="${CC_SKIP_GIT_INIT:-}"

# Defaults
MODEL="sonnet"
EFFORT=""
WORKDIR=""
BUDGET=""
MAX_TURNS=""
OUTPUT_FORMAT="text"
CONTINUE=false
RESUME=""
STREAMING=false
ADD_DIRS=""
SYSTEM_PROMPT=""
FALLBACK_MODEL=""
FROM_PR=""
WORKTREE=""
JSON_SCHEMA=""
ALLOWED_TOOLS=""
DISALLOWED_TOOLS=""
PERMISSION_MODE=""
BARE=false
TMUX_MODE=false
VERBOSE=false
PIPE_INPUT=false

# Detect piped input
if [ ! -t 0 ]; then
  PIPE_INPUT=true
  PIPED_DATA=$(cat)
fi

# Parse flags
while getopts "m:w:b:t:o:cr:sMhd:a:e:f:p:W:j:l:D:P:BTv" opt; do
  case $opt in
    m) MODEL="$OPTARG" ;;
    w) WORKDIR="$OPTARG" ;;
    b) BUDGET="$OPTARG" ;;
    t) MAX_TURNS="$OPTARG" ;;
    o) OUTPUT_FORMAT="$OPTARG" ;;
    c) CONTINUE=true ;;
    r) RESUME="$OPTARG" ;;
    s) STREAMING=true ;;
    d) ADD_DIRS="$OPTARG" ;;
    a) SYSTEM_PROMPT="$OPTARG" ;;
    e) EFFORT="$OPTARG" ;;
    f) FALLBACK_MODEL="$OPTARG" ;;
    p) FROM_PR="$OPTARG" ;;
    W) WORKTREE="$OPTARG" ;;
    j) JSON_SCHEMA="$OPTARG" ;;
    l) ALLOWED_TOOLS="$OPTARG" ;;
    D) DISALLOWED_TOOLS="$OPTARG" ;;
    P) PERMISSION_MODE="$OPTARG" ;;
    B) BARE=true ;;
    T) TMUX_MODE=true ;;
    v) VERBOSE=true ;;
    *) echo "Usage: $0 [options] \"task\" (or pipe input)"; exit 1 ;;
  esac
done
shift $((OPTIND - 1))

TASK="${1:-}"
if [ -z "$TASK" ] && [ "$PIPE_INPUT" = false ]; then
  echo "Error: Task description required or pipe input"
  echo "Usage: $0 [options] \"task\"  OR  cat file | $0 [options] \"analyze this\""
  exit 1
fi

# === Resolve API key ===
# Priority: CC_API_KEY env > SQLite DB lookup
if [ -n "$CC_API_KEY" ]; then
  export OPENAI_API_KEY="$CC_API_KEY"
elif [ -n "$CC_DB_PATH" ] && [ -f "$CC_DB_PATH" ]; then
  CC_KEY=$(python3 -c "
import sqlite3, sys
try:
    conn = sqlite3.connect('$CC_DB_PATH')
    key = conn.execute(\"SELECT key FROM apiKeys WHERE name='$CC_DB_KEY_NAME'\").fetchone()[0]
    conn.close()
    print(key)
except Exception as e:
    sys.stderr.write(f'Error reading DB: {e}\n')
    sys.exit(1)
")
  export OPENAI_API_KEY="$CC_KEY"
else
  echo "Error: No API key found. Set CC_API_KEY or CC_DB_PATH"
  exit 1
fi

export OPENAI_BASE_URL="$CC_BASE_URL"
export CLAUDE_CODE_SKIP_UPDATES=1
# Clear Anthropic env vars to prevent conflict
unset ANTHROPIC_API_KEY
unset ANTHROPIC_AUTH_TOKEN
unset ANTHROPIC_BASE_URL

# === Map model name ===
declare -A MODEL_MAP
MODEL_MAP["opus"]="$CC_MODEL_OPUS"
MODEL_MAP["sonnet"]="$CC_MODEL_SONNET"
MODEL_MAP["haiku"]="$CC_MODEL_HAIKU"
MODEL_MAP["delegate"]="$CC_MODEL_DELEGATE"
MODEL_MAP["high-think"]="$CC_MODEL_HIGH_THINK"
MODEL_MAP["image"]="$CC_MODEL_IMAGE"
CC_MODEL="${MODEL_MAP[$MODEL]:-$MODEL}"

# === Set workdir ===
if [ -n "$WORKDIR" ]; then
  cd "$WORKDIR"
fi

# === tmux interactive mode ===
if [ "$TMUX_MODE" = true ]; then
  TMUX_SESSION="claude-$(basename "$(pwd)")"
  tmux kill-session -t "$TMUX_SESSION" 2>/dev/null || true
  tmux new-session -d -s "$TMUX_SESSION" -x 140 -y 40

  CLAUDE_CMD="claude"
  if [ -n "$PERMISSION_MODE" ] && [ "$PERMISSION_MODE" = "bypassPermissions" ]; then
    CLAUDE_CMD="$CLAUDE_CMD --dangerously-skip-permissions"
  fi

  tmux send-keys -t "$TMUX_SESSION" "cd $(pwd) && $CLAUDE_CMD" Enter
  sleep 4
  tmux send-keys -t "$TMUX_SESSION" Enter
  sleep 3
  tmux send-keys -t "$TMUX_SESSION" Down
  sleep 0.3
  tmux send-keys -t "$TMUX_SESSION" Enter

  if [ -n "$TASK" ]; then
    sleep 5
    tmux send-keys -t "$TMUX_SESSION" "$TASK" Enter
  fi

  echo "tmux session: $TMUX_SESSION"
  echo "Attach: tmux attach -t $TMUX_SESSION"
  echo "Capture: tmux capture-pane -t $TMUX_SESSION -p -S -60"
  echo "Send: tmux send-keys -t $TMUX_SESSION 'your message' Enter"
  echo "Exit: tmux send-keys -t $TMUX_SESSION '/exit' Enter"
  exit 0
fi

# === Ensure git repo exists ===
if [ -z "$CC_SKIP_GIT_INIT" ]; then
  if ! git rev-parse --git-dir > /dev/null 2>&1; then
    git init -q
  fi
fi

# === CLAUDE.md template (Karpathy guidelines) ===
CLAUDE_MD=".claude/CLAUDE.md"
if [ ! -f "$CLAUDE_MD" ] && [ ! -f "CLAUDE.md" ] && [ "$BARE" = false ] && [ -z "$CC_SKIP_GIT_INIT" ]; then
  mkdir -p .claude
  cat > "$CLAUDE_MD" << 'CLAUDEEOF'
# Project

## Project Context
<!-- Fill in: language, framework, environment -->

## Conventions
<!-- Fill in: code style, commit conventions, naming -->
- Code style: match existing patterns in the codebase
- Git: conventional commits (feat:, fix:, refactor:, docs:, test:)
- Never commit secrets, tokens, or API keys

## Architecture
<!-- Explore the codebase and fill this in -->

## Known Issues
<!-- Add known issues, technical debt, or things to watch out for -->

---

## Behavioral Guidelines (Karpathy)

### 1. Think Before Coding
**Don't assume. Don't hide confusion. Surface tradeoffs.**

- State your assumptions explicitly. If uncertain, ask.
- If multiple interpretations exist, present them — don't pick silently.
- If a simpler approach exists, say so. Push back when warranted.
- If something is unclear, stop. Name what's confusing. Ask.

### 2. Simplicity First
**Minimum code that solves the problem. Nothing speculative.**

- No features beyond what was asked.
- No abstractions for single-use code.
- No "flexibility" or "configurability" that wasn't requested.
- No error handling for impossible scenarios.
- If you write 200 lines and it could be 50, rewrite it.

### 3. Surgical Changes
**Touch only what you must. Clean up only your own mess.**

- Don't "improve" adjacent code, comments, or formatting.
- Don't refactor things that aren't broken.
- Match existing style, even if you'd do it differently.
- If you notice unrelated dead code, mention it — don't delete it.

### 4. Goal-Driven Execution
**Define success criteria. Loop until verified.**

- "Add validation" → "Write tests for invalid inputs, then make them pass"
- "Fix the bug" → "Write a test that reproduces it, then make it pass"
- "Refactor X" → "Ensure tests pass before and after"

Strong success criteria let you loop independently. Weak criteria ("make it work") require constant clarification.
CLAUDEEOF
  echo "Created $CLAUDE_MD"
fi

# === Build claude command ===
SESSION_INFO="new"
if [ "$CONTINUE" = true ]; then
  CMD="claude -c --model \"$CC_MODEL\" --dangerously-skip-permissions --output-format json --verbose"
  SESSION_INFO="continue"
elif [ -n "$RESUME" ]; then
  CMD="claude --resume $RESUME --model \"$CC_MODEL\" --dangerously-skip-permissions --output-format json --verbose"
  SESSION_INFO="$RESUME"
elif [ -n "$FROM_PR" ]; then
  CMD="claude -p \"${TASK}\" --model \"$CC_MODEL\" --from-pr $FROM_PR --dangerously-skip-permissions --output-format json --verbose"
  SESSION_INFO="PR#$FROM_PR"
elif [ -n "$WORKTREE" ]; then
  CMD="claude -p \"${TASK}\" --model \"$CC_MODEL\" --worktree $WORKTREE --dangerously-skip-permissions --output-format json --verbose"
  SESSION_INFO="worktree:$WORKTREE"
else
  CMD="claude -p \"${TASK}\" --model \"$CC_MODEL\" --dangerously-skip-permissions --output-format json --verbose"
fi

# Optional flags
[ "$STREAMING" = true ] && CMD="$CMD --stream"
[ -n "$BUDGET" ] && CMD="$CMD --max-budget-usd $BUDGET"
[ -n "$MAX_TURNS" ] && CMD="$CMD --max-turns $MAX_TURNS"
[ -n "$ADD_DIRS" ] && CMD="$CMD --add-dir $ADD_DIRS"
[ -n "$SYSTEM_PROMPT" ] && CMD="$CMD --append-system-prompt \"${SYSTEM_PROMPT}\""
[ -n "$EFFORT" ] && CMD="$CMD --effort $EFFORT"
[ -n "$FALLBACK_MODEL" ] && CMD="$CMD --fallback-model $FALLBACK_MODEL"
[ -n "$JSON_SCHEMA" ] && CMD="$CMD --json-schema '$JSON_SCHEMA'"
[ -n "$ALLOWED_TOOLS" ] && CMD="$CMD --allowedTools '$ALLOWED_TOOLS'"
[ -n "$DISALLOWED_TOOLS" ] && CMD="$CMD --disallowedTools '$DISALLOWED_TOOLS'"
[ -n "$PERMISSION_MODE" ] && CMD="$CMD --permission-mode $PERMISSION_MODE"
[ "$BARE" = true ] && CMD="$CMD --bare"
[ "$VERBOSE" = true ] && CMD="$CMD --verbose"

# === Execute ===
echo "Claude Code | model=$MODEL → $CC_MODEL | endpoint=$CC_BASE_URL | session=$SESSION_INFO" >&2
[ -n "$EFFORT" ] && echo "Effort: $EFFORT" >&2
echo "Task: $TASK" >&2
echo "---" >&2

if [ "$PIPE_INPUT" = true ]; then
  echo "$PIPED_DATA" | eval "$CMD"
else
  eval "$CMD"
fi
