#!/usr/bin/env python3
"""
CC Daemon Manager — Hermes → CC background dispatch.

Handles heavy tasks that exceed MCP timeout:
  - Spawns CC in background via terminal (fire-and-forget)
  - Results saved to file for later retrieval
  - Hermes gets notified on completion (via terminal notify_on_complete)
  - Mid-task status checkable anytime

Flow:
  1. dispatch(task, workdir, tier) → task_id (immediate)
  2. check(task_id) → {status, output} (anytime)
  3. list → all tasks with status
"""

import json
import os
import sys
import subprocess
import uuid
import time
from pathlib import Path
from datetime import datetime

TASKS_DIR = str(Path.home() / ".hermes/cc-daemon-tasks")
WRAPPER = str(Path.home() / ".hermes/scripts/claude-code-run.sh")
os.makedirs(TASKS_DIR, exist_ok=True)

def _task_path(task_id):
    return os.path.join(TASKS_DIR, f"{task_id}.json")

def dispatch(task, workdir, tier="sonnet", effort="", max_turns="", bare=False):
    """Dispatch CC task in background. Returns task_id immediately."""
    task_id = str(uuid.uuid4())[:12]
    started_at = datetime.now().isoformat()

    # Build wrapper args
    wrapper_args = [WRAPPER, "-m", tier, "-w", workdir or os.getcwd()]
    if tier == "opus":
        wrapper_args += ["-e", effort or "max"]
    if bare:
        wrapper_args += ["-B"]
    if max_turns:
        wrapper_args += ["-t", str(max_turns)]

    # Record task
    task_record = {
        "task_id": task_id,
        "task": task,
        "workdir": workdir or os.getcwd(),
        "tier": tier,
        "started_at": started_at,
        "status": "running",
        "exit_code": None,
        "finished_at": None,
        "output_path": os.path.join(TASKS_DIR, f"{task_id}_output.txt"),
        "pid": None
    }

    # Wrapper appends task as arg — but need to handle piped input
    # Build shell command with output redirect
    cmd_parts = wrapper_args + [task]
    cmd_str = subprocess.list2cmdline(cmd_parts)
    full_cmd = f"{cmd_str} > {task_record['output_path']} 2>&1"

    # Write pending record
    with open(_task_path(task_id), 'w') as f:
        json.dump(task_record, f, indent=2)

    # Spawn
    try:
        proc = subprocess.Popen(
            full_cmd,
            shell=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            stdin=subprocess.DEVNULL,
            preexec_fn=os.setsid
        )
        task_record["pid"] = proc.pid
        with open(_task_path(task_id), 'w') as f:
            json.dump(task_record, f, indent=2)
    except Exception as e:
        task_record["status"] = "error"
        task_record["error"] = str(e)
        with open(_task_path(task_id), 'w') as f:
            json.dump(task_record, f, indent=2)
        return {"task_id": task_id, "status": "error", "error": str(e)}

    return {
        "task_id": task_id,
        "status": "running",
        "pid": proc.pid,
        "started_at": started_at,
        "message": f"Task {task_id} started. Check status with cc_daemon_check(task_id='{task_id}')"
    }

def check(task_id):
    """Check status of a background task."""
    path = _task_path(task_id)
    if not os.path.exists(path):
        return {"task_id": task_id, "status": "not_found"}

    with open(path) as f:
        task = json.load(f)

    # Check if still running
    pid = task.get("pid")
    if task["status"] == "running" and pid:
        try:
            os.kill(pid, 0)  # check alive
        except (OSError, ProcessLookupError):
            # Process died — read output, determine exit
            task["status"] = "completed"
            task["finished_at"] = datetime.now().isoformat()
            # Check output file for clues
            out_path = task.get("output_path", "")
            if os.path.exists(out_path):
                with open(out_path) as f_out:
                    content = f_out.read()
                if "error" in content.lower()[:500] or "traceback" in content.lower()[:500]:
                    task["status"] = "error"
            else:
                task["status"] = "error"
                task["error"] = "output file not found"
            with open(path, 'w') as f:
                json.dump(task, f, indent=2)

    # Read output
    output = ""
    out_path = task.get("output_path", "")
    if os.path.exists(out_path):
        with open(out_path) as f_out:
            output = f_out.read()
        # Truncate for display
        if len(output) > 10000:
            output = output[:10000] + "\n\n... (truncated, full at " + out_path + ")"

    return {
        "task_id": task_id,
        "status": task["status"],
        "pid": task.get("pid"),
        "started_at": task.get("started_at"),
        "finished_at": task.get("finished_at"),
        "exit_code": task.get("exit_code"),
        "output": output,
        "output_path": out_path,
        "elapsed": _elapsed(task)
    }

def list_tasks():
    """List all background tasks."""
    tasks = []
    for fname in sorted(os.listdir(TASKS_DIR)):
        if not fname.endswith(".json"):
            continue
        with open(os.path.join(TASKS_DIR, fname)) as f:
            task = json.load(f)
        tasks.append({
            "task_id": task["task_id"],
            "task": task["task"][:80],
            "tier": task["tier"],
            "status": task["status"],
            "started_at": task.get("started_at"),
            "finished_at": task.get("finished_at"),
            "pid": task.get("pid"),
        })
    return {"tasks": sorted(tasks, key=lambda t: t.get("started_at") or "", reverse=True)}

def _elapsed(task):
    if task.get("status") == "running":
        start = datetime.fromisoformat(task["started_at"])
        return str(datetime.now() - start).split('.')[0] + " (running)"
    if task.get("finished_at") and task.get("started_at"):
        start = datetime.fromisoformat(task["started_at"])
        end = datetime.fromisoformat(task["finished_at"])
        return str(end - start).split('.')[0]
    return "unknown"


# === CLI mode for direct testing ===
if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "help"
    if cmd == "dispatch":
        task = sys.argv[2] if len(sys.argv) > 2 else input("Task: ")
        workdir = sys.argv[3] if len(sys.argv) > 3 else os.getcwd()
        tier = sys.argv[4] if len(sys.argv) > 4 else "sonnet"
        print(json.dumps(dispatch(task, workdir, tier), indent=2))
    elif cmd == "check":
        tid = sys.argv[2] if len(sys.argv) > 2 else ""
        print(json.dumps(check(tid), indent=2))
    elif cmd == "list":
        print(json.dumps(list_tasks(), indent=2))
    else:
        print("Usage: cc-daemon-manager.py [dispatch|check|list] [args]")
