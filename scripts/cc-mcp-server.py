#!/usr/bin/env python3
"""
Claude Code MCP Server — Hermes ke CC bidirectional bridge.
 
Hermes connect sebagai MCP client. Setiap tool invocation di Hermes
dispatch task ke Claude Code via subprocess.

Tier mapping (sub-agents inherit parent model):
  - opus   → opus-level   (architecture, complex reasoning, deep debugging)
  - sonnet → sonnet-level  (core development, refactoring, PR review)
  - haiku  → haiku-level   (quick fixes, typos, simple one-shots)
  - image  → image         (vision/OCR)

Tools:
  - cc_opus: Opus-tier (architecture, deep reasoning)
  - cc_sonnet: Sonnet-tier (feature dev, refactoring, PR review)
  - cc_haiku: Haiku-tier (quick fixes, one-liners)
  - cc_image: Image analysis / OCR
  - cc_continue: Resume existing session
  - cc_save_session: Save result as Hermes artifact
"""

import sys
import json
import subprocess
import os
import shlex
from pathlib import Path
from datetime import datetime

WRAPPER = str(Path.home() / ".hermes/scripts/claude-code-run.sh")
SESSIONS_DIR = str(Path.home() / ".hermes/claude-code-sessions")
LAST_SESSION_FILE = "/tmp/cc-last-session"



# MCP protocol
def send_response(id, result):
    print(json.dumps({"jsonrpc": "2.0", "id": id, "result": result}), flush=True)

def send_error(id, code, message):
    print(json.dumps({"jsonrpc": "2.0", "id": id, "error": {"code": code, "message": message}}), flush=True)

def run_cc(cmd_parts):
    """Run CC and return stdout result."""
    start = datetime.now()
    result = subprocess.run(
        cmd_parts, capture_output=True, text=True, timeout=86400,
        stdin=subprocess.DEVNULL  # Prevent wrapper cat from blocking on MCP pipe
    )
    elapsed = (datetime.now() - start).total_seconds()
    
    stdout = result.stdout[:50000] if result.stdout else ""
    stderr = result.stderr[:5000] if result.stderr else ""
    
    # Extract session_id from output
    session_id = None
    for line in stdout.split('\n'):
        if '"session_id"' in line:
            try:
                import re
                m = re.search(r'"session_id"\s*:\s*"([^"]+)"', line)
                if m:
                    session_id = m.group(1)
            except:
                pass
    
    return {
        "output": stdout,
        "stderr": stderr,
        "exit_code": result.returncode,
        "elapsed_seconds": round(elapsed, 1),
        "session_id": session_id or _read_last_session()
    }

def _read_last_session():
    if os.path.exists(LAST_SESSION_FILE):
        with open(LAST_SESSION_FILE) as f:
            return f.read().strip()
    return None

# === Tools ===

def tool_opus(task, workdir=None):
    """Opus-tier task (architecture, complex reasoning, deep debugging)."""
    cmd = [WRAPPER, "-m", "opus", "-e", "max"]
    if workdir:
        cmd += ["-w", workdir]
    cmd.append(task)
    return run_cc(cmd)

def tool_sonnet(task, workdir=None):
    """Sonnet-tier task (core dev, refactoring, PR review)."""
    cmd = [WRAPPER, "-m", "sonnet"]
    if workdir:
        cmd += ["-w", workdir]
    cmd.append(task)
    return run_cc(cmd)

def tool_haiku(task, workdir=None):
    """Haiku-tier task (quick fixes, typos, simple one-shots)."""
    cmd = [WRAPPER, "-m", "haiku", "-B"]
    if workdir:
        cmd += ["-w", workdir]
    cmd.append(task)
    return run_cc(cmd)

def tool_image_analysis(task, image_path):
    """Analyze an image via CC (image model)."""
    # Piped — read image and pass as context
    cmd = f"cat {shlex.quote(image_path)} | {WRAPPER} -m image \"{task}\""
    return run_cc(cmd)

def tool_continue_session(task, workdir=None):
    """Continue existing CC session."""
    session_id = _read_last_session()
    cmd = [WRAPPER, "-m", "delegate"]
    if workdir:
        cmd += ["-w", workdir]
    if session_id:
        cmd += ["-r", session_id]
    else:
        cmd += ["-c"]
    cmd.append(task)
    return run_cc(cmd)

def tool_save_session_artifact(task, summary, files_changed=None, decisions=None, model="delegate"):
    """Save CC session result to Hermes-readable artifact."""
    os.makedirs(SESSIONS_DIR, exist_ok=True)
    now = datetime.now()
    import hashlib
    sid = hashlib.md5(f"{task}{now}".encode()).hexdigest()[:12]
    fname = f"{now.strftime('%Y%m%d_%H%M%S')}_{sid}.json"
    fpath = os.path.join(SESSIONS_DIR, fname)
    
    artifact = {
        "session_id": sid,
        "task": task,
        "summary": summary,
        "files_changed": files_changed or [],
        "decisions": decisions or [],
        "timestamp": now.isoformat(),
        "model": model
    }
    with open(fpath, 'w') as f:
        json.dump(artifact, f, indent=2)
    
    return {"saved": True, "path": fpath, "session_id": sid}

DAEMON_MANAGER = str(Path.home() / ".hermes/scripts/cc-daemon-manager.py")
def run_daemon_cmd(args):
    result = subprocess.run(
        ["python3", DAEMON_MANAGER] + args,
        capture_output=True, text=True, timeout=30,
        stdin=subprocess.DEVNULL
    )
    return json.loads(result.stdout) if result.stdout else {"error": result.stderr}

# Tool definitions (MCP schema)
TOOLS = {
    "cc_opus": {
        "name": "cc_opus",
        "description": "**CLAUDE CODE OPUS** — Arsitektur, complex reasoning, deep debugging. Gunakan untuk: design decisions, refactor besar, problem solving berat, security audit.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "task": {"type": "string", "description": "Complex architecture/reasoning task"},
                "workdir": {"type": "string", "description": "Project directory"}
            },
            "required": ["task"]
        }
    },
    "cc_sonnet": {
        "name": "cc_sonnet",
        "description": "**CLAUDE CODE SONNET** — Core development, refactoring, PR review. Gunakan untuk: feature implementation, test writing, code review, medium refactor.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "task": {"type": "string", "description": "Development task"},
                "workdir": {"type": "string", "description": "Project directory"}
            },
            "required": ["task"]
        }
    },
    "cc_haiku": {
        "name": "cc_haiku",
        "description": "**CLAUDE CODE HAIKU** — Quick fixes, typos, one-liners. Gunakan untuk: fix typo, edit kecil, script sederhana, formatting.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "task": {"type": "string", "description": "Quick/simple task"},
                "workdir": {"type": "string", "description": "Project directory"}
            },
            "required": ["task"]
        }
    },
    "cc_image": {
        "name": "cc_image",
        "description": "**CLAUDE CODE IMAGE** — Analisis gambar / OCR pakai model image (gemini-3-flash). Untuk: receipt extraction, baca teks dari gambar.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "task": {"type": "string", "description": "Task analisis gambar"},
                "image_path": {"type": "string", "description": "Path ke file gambar"}
            },
            "required": ["task", "image_path"]
        }
    },
    "cc_continue": {
        "name": "cc_continue",
        "description": "**CLAUDE CODE CONTINUE** — Lanjutkan session CC yang sudah ada (resume). Pakai ketika ada follow-up dari task sebelumnya.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "task": {"type": "string", "description": "Follow-up task"},
                "workdir": {"type": "string"}
            },
            "required": ["task"]
        }
    },
    "cc_save_session": {
        "name": "cc_save_session",
        "description": "Simpan hasil session CC sebagai artifact yang bisa dibaca Hermes. Panggil setelah task selesai.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "task": {"type": "string"},
                "summary": {"type": "string"},
                "files_changed": {"type": "array", "items": {"type": "string"}},
                "decisions": {"type": "array", "items": {"type": "string"}}
            },
            "required": ["task", "summary"]
        }
    },
    "cc_daemon_dispatch": {
        "name": "cc_daemon_dispatch",
        "description": "**CC DAEMON DISPATCH** — Kirim task CC berat di background (fire-and-forget). Langsung balik task_id, ga blocking Hermes. Hasil disimpan ke file, bisa dicek kapan aja dengan cc_daemon_check.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "task": {"type": "string", "description": "Task description untuk CC"},
                "workdir": {"type": "string", "description": "Project directory"},
                "tier": {"type": "string", "description": "Model tier: haiku, sonnet (default), opus", "default": "sonnet"},
                "effort": {"type": "string", "description": "Reasoning effort: low, medium, high, max"},
                "max_turns": {"type": "number", "description": "Max conversation turns"}
            },
            "required": ["task"]
        }
    },
    "cc_daemon_check": {
        "name": "cc_daemon_check",
        "description": "**CC DAEMON CHECK** — Cek status task background. Balikin status (running/completed/error) + output sejauh ini.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "task_id": {"type": "string", "description": "Task ID dari cc_daemon_dispatch"}
            },
            "required": ["task_id"]
        }
    },
    "cc_daemon_list": {
        "name": "cc_daemon_list",
        "description": "**CC DAEMON LIST** — List semua task background, diurut dari terbaru.",
        "inputSchema": {
            "type": "object",
            "properties": {}
        }
    }
}

HANDLERS = {
    "cc_opus": lambda a: tool_opus(a["task"], a.get("workdir")),
    "cc_sonnet": lambda a: tool_sonnet(a["task"], a.get("workdir")),
    "cc_haiku": lambda a: tool_haiku(a["task"], a.get("workdir")),
    "cc_image": lambda a: tool_image_analysis(a["task"], a["image_path"]),
    "cc_continue": lambda a: tool_continue_session(a["task"], a.get("workdir")),
    "cc_save_session": lambda a: tool_save_session_artifact(a["task"], a["summary"], a.get("files_changed"), a.get("decisions")),
    "cc_daemon_dispatch": lambda a: run_daemon_cmd(["dispatch", a["task"], a.get("workdir", os.getcwd()), a.get("tier", "sonnet")]),
    "cc_daemon_check": lambda a: run_daemon_cmd(["check", a["task_id"]]),
    "cc_daemon_list": lambda a: run_daemon_cmd(["list"]),
}

# === MCP Server Loop ===
def handle(msg):
    method = msg.get("method", "")
    mid = msg.get("id")
    params = msg.get("params", {})
    
    if method == "initialize":
        send_response(mid, {
            "protocolVersion": "2024-11-05",
            "capabilities": {"tools": {}},
            "serverInfo": {"name": "hermes-cc-mcp", "version": "1.0.0"}
        })
    elif method == "notifications/initialized":
        pass
    elif method == "tools/list":
        send_response(mid, {"tools": list(TOOLS.values())})
    elif method == "tools/call":
        name = params.get("name", "")
        args = params.get("arguments", {})
        if name in HANDLERS:
            try:
                result = HANDLERS[name](args)
                send_response(mid, {
                    "content": [{"type": "text", "text": json.dumps(result, indent=2)}],
                    "isError": False
                })
            except subprocess.TimeoutExpired:
                send_response(mid, {
                    "content": [{"type": "text", "text": "{\"error\": \"Claude Code timed out after 24h\"}"}],
                    "isError": True
                })
            except Exception as e:
                send_response(mid, {
                    "content": [{"type": "text", "text": json.dumps({"error": str(e)})}],
                    "isError": True
                })
        else:
            send_error(mid, -32601, f"Unknown tool: {name}")
    elif method == "ping":
        send_response(mid, {})
    elif mid:
        send_error(mid, -32601, f"Unknown method: {method}")

def main():
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            handle(json.loads(line))
        except json.JSONDecodeError:
            pass

if __name__ == "__main__":
    main()
