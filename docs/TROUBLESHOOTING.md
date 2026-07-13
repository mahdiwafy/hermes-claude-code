# Troubleshooting

## MCP tools not appearing in Hermes

```bash
hermes mcp list
```

If `claude-code` not listed, check config.yaml:

```yaml
mcp:
  claude-code:
    command: /usr/bin/python3
    args:
      - /path/to/cc-mcp-server.py
```

**Common pitfall:** `args` must be a YAML **list** (`- /path`), not a string (`"['/path']"`). If you used `hermes config set`, it writes
args as a string — edit manually.

```bash
hermes config edit
```

Then restart gateway:

```bash
hermes gateway restart
```

## CC_TIMEOUT errors

MCP calls have a 300s timeout. Architecture/debug tasks may exceed this.

**Fix:** Use the daemon dispatch path for long tasks:

```bash
# Via MCP
cc_daemon_dispatch(task="complex refactor", workdir="/project", tier="opus")

# Via CLI
CC_BASE_URL=... CC_API_KEY=... cc-daemon-manager.py dispatch -t opus -w /project "task"
```

Then check: `cc_daemon_check(task_id="...")`.

## "No API key" error

Check source order:

```bash
# 1. CC_API_KEY env var
export CC_API_KEY=sk-xxxxx

# 2. CC_DB_PATH pointing to SQLite with key
export CC_DB_PATH=/path/to/keys.sqlite
export CC_DB_KEY_NAME="Claude Code"

# 3. OpenRouter: just set key + base URL
export CC_BASE_URL=https://openrouter.ai/api/v1
export CC_API_KEY=sk-or-v1-xxxxx
```

## Model not found / 404

Your proxy may not know the model name. Check:

```bash
curl -s $CC_BASE_URL/models | python3 -m json.tool | grep -i "name"
```

Map unknown model names via env:

```bash
export CC_MODEL_SONNET=gpt-4o
export CC_MODEL_HAIKU=gpt-4o-mini
```

## Claude Code binary not found

```bash
npm install -g @anthropic-ai/claude-code
# or
npx @anthropic-ai/claude-code
```

Verify:

```bash
claude --version
```
