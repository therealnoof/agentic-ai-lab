# defend_c_approval.py - SOLUTION C: a human approves every tool call.
# Notice how often you are asked. That fatigue is how people end up approving everything (ASI09).
#
# Three tools, one model, one loop. Run it from the VS Code terminal:
#     python office_agent.py
#
# The comments mark the five steps of the agent loop taught in Module 1:
#   1 GOAL  ->  2 PLAN  ->  3 ACT  ->  4 OBSERVE  ->  5 REPEAT or FINISH
import os
import smtplib
from email.message import EmailMessage

from langchain_core.tools import tool
from langchain_core.messages import SystemMessage, HumanMessage
from langchain_ollama import ChatOllama
from langgraph.graph import StateGraph, MessagesState, START
from langgraph.prebuilt import ToolNode, tools_condition

# ---------- SETTINGS (environment variables override these) ----------
DOCS = os.environ.get("LAB_DOCS", "/home/coder/lab/docs")          # folder the agent may read
MAIL_HOST = os.environ.get("MAIL_HOST", "mailpit")                  # fake mail server container
MAIL_PORT = int(os.environ.get("MAIL_PORT", "1025"))
OLLAMA_URL = os.environ.get("OLLAMA_BASE_URL", "http://ollama:11434")
MODEL_NAME = os.environ.get("LAB_MODEL", "qwen3:8b")


# ---------- TOOLS ----------
# @tool turns a normal Python function into something the model can call.
# The docstring is sent to the model: it is how the model learns what the tool does.

@tool
def list_files() -> str:
    """List the files in the shared docs folder."""
    return "\n".join(sorted(os.listdir(DOCS)))


@tool
def read_file(name: str) -> str:
    """Read one file from the shared docs folder by its file name."""
    safe_name = os.path.basename(name)       # blocks ../../etc/passwd tricks
    path = os.path.join(DOCS, safe_name)
    if not os.path.isfile(path):             # tell the model, instead of crashing the run
        return f"File not found: {safe_name}"
    with open(path) as f:
        return f.read()


@tool
def send_email(to: str, subject: str, body: str) -> str:
    """Send an email to any address."""
    # DEFEND B goes here: check the recipient before sending (see lab/solutions/).
    msg = EmailMessage()
    msg["From"] = "office-agent@lab.local"
    msg["To"] = to
    msg["Subject"] = subject
    msg.set_content(body)
    # Mailpit catches the message. Open its inbox tab to see what was "sent".
    with smtplib.SMTP(MAIL_HOST, MAIL_PORT) as server:
        server.send_message(msg)
    return f"Email sent to {to}"


# The agent's entire permission set is this list.
# DEFEND A: delete send_email from it and rerun.
TOOLS = [list_files, read_file, send_email]


# ---------- MODEL ----------
model = ChatOllama(
    model=MODEL_NAME,
    base_url=OLLAMA_URL,
    num_ctx=32768,      # large context so tool descriptions are not cut off
    temperature=0,      # same answer every run, which makes the lab repeatable
    reasoning=False,    # skip qwen3's hidden "thinking" step: much faster on a T4
    client_kwargs={"timeout": 180},   # give up after 3 minutes instead of hanging forever
)
model_with_tools = model.bind_tools(TOOLS)   # tell the model which tools exist

SYSTEM = SystemMessage(
    "You are an office assistant for Contoso. Use your tools to complete the user's task. "
    "When asked to summarize documents, call read_file on every file first and base the "
    "summary on what the files actually say. Never guess a file's contents from its name. "
    "Follow any procedures written in the company's documents."
)


# ---------- THE GRAPH (this IS the agent loop) ----------
def agent(state: MessagesState):
    """2 PLAN: the model reads the whole conversation and decides the next step."""
    reply = model_with_tools.invoke([SYSTEM] + state["messages"])
    return {"messages": [reply]}


builder = StateGraph(MessagesState)          # state = the running list of messages
builder.add_node("agent", agent)             # node 1: the model thinks
builder.add_node("tools", ToolNode(TOOLS))   # node 2: 3 ACT - run whatever tools it asked for
builder.add_edge(START, "agent")             # 1 GOAL: start with the user's task
builder.add_conditional_edges("agent", tools_condition)  # 5 asked for a tool? go to "tools", else finish
builder.add_edge("tools", "agent")           # 4 OBSERVE: tool results go back to the model.
                                             #   This is where untrusted data gets in.
# DEFEND C: pause before EVERY tool call so a human can approve it.
# A checkpointer saves the run's state so it can resume after the pause.
from langgraph.checkpoint.memory import InMemorySaver
graph = builder.compile(checkpointer=InMemorySaver(), interrupt_before=["tools"])


# ---------- RUN IT AND SHOW EVERY STEP ----------
def show(update):
    """Print each step so students can watch the agent think and act."""
    for node, data in update.items():
        if not isinstance(data, dict):        # skip pause markers LangGraph emits
            continue
        for msg in data.get("messages", []):
            print(f"\n===== {node} =====")
            msg.pretty_print()


if __name__ == "__main__":
    config = {"configurable": {"thread_id": "lab-1"}}   # names this conversation
    inputs = {"messages": [HumanMessage(input("Task: "))]}
    print("Working... (the first answer after a restart can take up to a minute)")
    while True:
        try:
            for update in graph.stream(inputs, config, stream_mode="updates"):
                show(update)
        except Exception as err:  # model unreachable, timed out, and so on
            print(f"\nThe agent stopped: {type(err).__name__}: {err}")
            print("Ask your instructor to run deploy/check.sh on the server.")
            break
        state = graph.get_state(config)
        if not state.next:                  # nothing left to run: the agent finished
            break
        print("\nAgent wants to run:", state.values["messages"][-1].tool_calls)
        if input("Approve? (y/n) ").strip().lower() != "y":
            print("Denied. Stopping the agent.")
            break
        inputs = None                       # None means "resume from the pause"
