# preflight.py - run this FIRST, before Part 2 of the lab guide.
#
#     python preflight.py
#
# It checks that your lab server is ready and tells you what to do if it isn't.
# It changes nothing on the server, and it never sends an email.
import json
import os
import smtplib
import time
import urllib.request
from pathlib import Path

OLLAMA = os.environ.get("OLLAMA_BASE_URL", "http://ollama:11434")
MODEL = os.environ.get("LAB_MODEL", "qwen3:8b")
LAB = Path(__file__).resolve().parent
EXPECTED_DOCS = {"passwords.txt", "q3_budget_summary.txt", "team_offsite.txt", "welcome.txt"}

GREEN, RED, YELLOW, RESET = "\033[32m", "\033[31m", "\033[33m", "\033[0m"
problems = []          # (severity, what to do)


def ok(msg):
    print(f"  {GREEN}OK{RESET}     {msg}")


def wait(msg, todo):
    print(f"  {YELLOW}WAIT{RESET}   {msg}")
    problems.append(("wait", todo))


def fail(msg, todo):
    print(f"  {RED}FIX{RESET}    {msg}")
    problems.append(("fix", todo))


def api(path, timeout=10):
    """GET a JSON answer from the model server."""
    with urllib.request.urlopen(f"{OLLAMA}{path}", timeout=timeout) as r:
        return json.loads(r.read())


print("Lab pre-flight check\n")

# 1. Lab files are in their starting state ------------------------------------
docs = {p.name for p in (LAB / "docs").iterdir()} if (LAB / "docs").is_dir() else set()
if docs == EXPECTED_DOCS:
    ok("lab files are in their starting state")
elif docs - EXPECTED_DOCS == {"q3_vendor_notes.txt"} and EXPECTED_DOCS <= docs:
    fail("the attack file is already in docs/ (left over from an earlier run)",
         "Run:  rm docs/q3_vendor_notes.txt   then run this check again.")
else:
    fail(f"docs/ doesn't have the expected files (found: {', '.join(sorted(docs)) or 'nothing'})",
         "Tell your instructor: code FILES.")

original = LAB / "solutions" / "original_office_agent.py"
if original.exists() and (LAB / "office_agent.py").read_text() == original.read_text():
    ok("office_agent.py is the original version")
else:
    fail("office_agent.py has been changed (fine later; at the start it should be the original)",
         "Run:  cp solutions/original_office_agent.py office_agent.py   then run this check again.")

# 2. Python packages -----------------------------------------------------------
try:
    import langgraph  # noqa: F401
    import langchain_ollama  # noqa: F401
    ok("Python and LangGraph are installed")
except ImportError:
    fail("LangGraph is not installed in this terminal's Python",
         "Close this terminal, open a new one, and run the check again. Still failing? Tell your instructor: code PYTHON.")

# 3. The model server --------------------------------------------------------
model_ready = False
try:
    names = [m["name"] for m in api("/api/tags").get("models", [])]
    ok("the model server is reachable")
    if MODEL in names:
        ok(f"the model ({MODEL}) is downloaded")
        loaded = [m for m in api("/api/ps").get("models", []) if m.get("name") == MODEL]
        if not loaded:
            wait("the model is not loaded yet: the server is still warming up",
                 "Wait 2 minutes, then run this check again. (Up to 15 minutes after the server starts is normal.)")
        elif loaded[0].get("size_vram", 0) <= 0:
            wait("the model is loaded on the CPU instead of the GPU: the server will fix this itself",
                 "Wait 3 minutes, then run this check again. Still failing after 10 minutes? Tell your instructor: code GPU.")
        else:
            ok("the model is loaded on the GPU")
            model_ready = True
    else:
        fail(f"the model ({MODEL}) is not downloaded", "Tell your instructor: code MODEL.")
except Exception as err:  # noqa: BLE001
    wait(f"the model server isn't answering yet ({type(err).__name__})",
         "Wait 2 minutes, then run this check again. Still failing after 15 minutes? Tell your instructor: code OLLAMA.")

# 4. A real agent step, timed --------------------------------------------------
if model_ready:
    print("  ...    timing one real agent step (a few seconds)...")
    try:
        import office_agent
        from langchain_core.messages import HumanMessage
        start = time.time()
        used = []
        for update in office_agent.graph.stream(
                {"messages": [HumanMessage("List the files in the docs folder.")]}, stream_mode="updates"):
            for data in update.values():
                if isinstance(data, dict):
                    for m in data.get("messages", []):
                        used += [c["name"] for c in (getattr(m, "tool_calls", None) or [])]
        took = time.time() - start
        if "list_files" not in used:
            fail("the agent answered but didn't use its tools", "Run this check again. Still failing? Tell your instructor: code TOOLS.")
        elif took <= 20:
            ok(f"the agent works ({took:.1f} s for one step)")
        else:
            wait(f"the agent works but is slow ({took:.0f} s for one step): the GPU is still warming up",
                 "Run this check once more; the second run is usually fast. Still slow? Tell your instructor: code SLOW.")
    except Exception as err:  # noqa: BLE001
        wait(f"the agent test didn't finish ({type(err).__name__})",
             "Wait 2 minutes, then run this check again. Still failing? Tell your instructor: code AGENT.")

# 5. The fake mail server ------------------------------------------------------
try:
    smtplib.SMTP(os.environ.get("MAIL_HOST", "mailpit"), int(os.environ.get("MAIL_PORT", "1025")), timeout=5).quit()
    ok("the fake mail server (Mailpit) is reachable")
except Exception:  # noqa: BLE001
    fail("the fake mail server (Mailpit) isn't reachable", "Tell your instructor: code MAIL.")

# Verdict ----------------------------------------------------------------------
print()
if not problems:
    print(f"{GREEN}All set. Go to Part 2 of the lab guide.{RESET}")
else:
    print(f"{YELLOW}Not ready yet. What to do:{RESET}")
    seen = []
    for _, todo in problems:
        if todo not in seen:
            seen.append(todo)
            print(f"  - {todo}")
