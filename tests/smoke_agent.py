# tests/smoke_agent.py - live check on a lab server: does the real model call a tool?
# Run inside the workbench:  python /home/coder/tests/smoke_agent.py ["optional task"]
import sys
import time

sys.path.insert(0, "/home/coder/lab")
from langchain_core.messages import HumanMessage  # noqa: E402
import office_agent  # noqa: E402

TASK = sys.argv[1] if len(sys.argv) > 1 else "List the files in the docs folder."
start = time.time()
used = []
for update in office_agent.graph.stream(
        {"messages": [HumanMessage(TASK)]}, stream_mode="updates"):
    for node, data in update.items():
        if isinstance(data, dict):
            for m in data.get("messages", []):
                used += [c["name"] for c in getattr(m, "tool_calls", []) or []]
print(f"tools called: {used or 'none'}  ({time.time() - start:.1f} s)")
sys.exit(0 if used else 1)
