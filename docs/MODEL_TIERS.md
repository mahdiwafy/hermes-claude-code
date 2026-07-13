# Model Tiers

Hermes → Claude Code supports 6 model tiers. Each maps to a backend model via env var.

| Tier | Env Var | Default | Use Case |
|------|---------|---------|----------|
| opus | `CC_MODEL_OPUS` | `opus-level` | Architecture, deep debug, heavy reasoning |
| sonnet | `CC_MODEL_SONNET` | `sonnet-level` | Features, refactoring, tests, PR reviews |
| haiku | `CC_MODEL_HAIKU` | `haiku-level` | Quick fixes, typo edits, one-liners |
| delegate | `CC_MODEL_DELEGATE` | `delegate` | Multi-agent orchestration (CC daemon) |
| high-think | `CC_MODEL_HIGH_THINK` | `high-think` | Hard problems needing extra reasoning |
| image | `CC_MODEL_IMAGE` | `image` | Screenshot OCR, receipt extraction |

## Configuration

```bash
# Use with any OpenAI-compatible backend
export CC_BASE_URL=http://localhost:20126/v1
export CC_API_KEY=sk-xxxxx

# Override model names
export CC_MODEL_SONNET=anthropic/claude-sonnet-4-20250514
export CC_MODEL_HAIKU=deepseek/deepseek-chat

# Run
./scripts/claude-code-run.sh -m sonnet -w /project "Add tests"
```

## Backend Examples

| Backend | Base URL |
|---------|----------|
| VansRouter (local) | `http://localhost:20126/v1` |
| 9Router (local) | `http://localhost:20127/v1` |
| OpenRouter | `https://openrouter.ai/api/v1` |
| LiteLLM | `http://localhost:4000/v1` |
| Anthropic Direct | `https://api.anthropic.com/v1` (via xstatic adapter) |
| OpenAI Direct | `https://api.openai.com/v1` |
