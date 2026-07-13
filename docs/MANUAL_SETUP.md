# Manual Setup (without install.sh)

If you can't run `setup/install.sh` or prefer manual control:

## 1. Symlink scripts

```bash
mkdir -p ~/.hermes/scripts
ln -sf $(pwd)/scripts/*.sh $(pwd)/scripts/*.py ~/.hermes/scripts/
chmod +x ~/.hermes/scripts/*.sh
```

## 2. Register MCP server

Edit Hermes config:

```bash
hermes config edit
```

Add:

```yaml
mcp:
  claude-code:
    command: /usr/bin/python3
    args:
      - /home/user/.hermes/scripts/cc-mcp-server.py
```

Replace `/home/user` with your actual home path.

## 3. Set environment

Copy `.env` template and fill in:

```bash
cp .env .env.local
# Edit with your API key + base URL
```

## 4. Restart

```bash
hermes gateway restart
hermes mcp list  # Should show 'claude-code' with tools
```

## 5. Test

```bash
claude-code-run.sh -m haiku -w /tmp "print('hello')"

# Or via MCP (if running in Hermes):
# cc_haiku(task="test", workdir="/tmp")
```
