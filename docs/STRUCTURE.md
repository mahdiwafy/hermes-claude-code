# Repository Structure

```
hermes-claude-code/
├── README.md                          # Main documentation + AI prompt template
├── LICENSE                            # MIT
├── .gitignore
├── scripts/
│   ├── claude-code-run.sh             # Main CLI wrapper (provider-agnostic)
│   ├── cc-mcp-server.py               # MCP stdio server for Hermes Agent
│   ├── cc-daemon-manager.py           # Background task dispatcher
│   └── cc-daemon-start.sh             # Daemon starter template
├── setup/
│   └── install.sh                     # Symlinks + MCP registration
└── docs/
    ├── MANUAL_SETUP.md                # Manual Hermes MCP configuration
    ├── MODEL_TIERS.md                 # Model tier mapping reference
    └── TROUBLESHOOTING.md             # Common issues & solutions
```
