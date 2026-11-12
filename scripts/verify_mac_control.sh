#!/usr/bin/env bash
set -e

WORKSPACE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="$WORKSPACE_DIR/.build/release/mac-control-mcp"

echo "================================================================"
echo "    MacControl 3-Tier Execution Verification Benchmark Suite    "
echo "================================================================"

echo "Release binary rebuild for verification..."
(cd "$WORKSPACE_DIR" && swift build -c release)

echo -e "\n>>> [Test 1/5] Benchmarking Browser UI Perception (Safari)..."
"$BIN" bench "Safari"

echo -e "\n>>> [Test 2/4] Benchmarking System Settings UI Perception..."
"$BIN" bench "System Settings"

echo -e "\n>>> [Test 3/4] Benchmarking Zero-Vision-Token Local OCR Fallback..."
"$BIN" ocr 0 0 800 600

echo -e "\n>>> [Test 4/4] Verifying MCP Stdio Protocol & Tool Dispatch..."
python3 -c '
import subprocess
import json

proc = subprocess.Popen(["'"$BIN"'"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)

def send(req):
    proc.stdin.write(json.dumps(req) + "\n")
    proc.stdin.flush()
    return json.loads(proc.stdout.readline())

# Handshake
r1 = send({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2024-11-05"}})
assert r1["result"]["serverInfo"]["name"] == "mac-control-mcp"

# List tools
r2 = send({"jsonrpc": "2.0", "id": 2, "method": "tools/list", "params": {}})
tools = [t["name"] for t in r2["result"]["tools"]]
assert "get_ui_state" in tools
assert "execute_batch" in tools
assert "scan_unindexed_region" in tools
assert "run_osa" in tools
assert "open_app" in tools
assert "clipboard" in tools
assert "trigger_menu" in tools
assert "manage_window" in tools
assert "list_windows" in tools
assert "check_permissions" in tools

# Test Tier 0 AppleScript
r3 = send({"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {"name": "run_osa", "arguments": {"script": "return 100 * 2"}}})
assert r3["result"]["content"][0]["text"] == "200"

# Test Check Permissions
r_perm = send({"jsonrpc": "2.0", "id": 4, "method": "tools/call", "params": {"name": "check_permissions", "arguments": {}}})
assert "macOS Permissions Diagnostics" in r_perm["result"]["content"][0]["text"]

# Test List Windows
r_wins = send({"jsonrpc": "2.0", "id": 5, "method": "tools/call", "params": {"name": "list_windows", "arguments": {}}})
assert len(r_wins["result"]["content"][0]["text"]) > 0

# Test Batch Clipboard
r4 = send({"jsonrpc": "2.0", "id": 6, "method": "tools/call", "params": {
    "name": "execute_batch",
    "arguments": {
        "actions": [
            {"action": "clipboard_set", "value": "Automated Benchmark Passed"},
            {"action": "clipboard_get"}
        ]
    }
}})
assert "Automated Benchmark Passed" in r4["result"]["content"][0]["text"]

proc.terminate()
print("   MCP JSON-RPC Protocol & Tool Dispatch: ALL PASS (✓)")
'

echo -e "\n================================================================"
echo "    ALL AUTOMATED BENCHMARK VERIFICATIONS PASSED SUCCESSFULLY   "
echo "================================================================"
