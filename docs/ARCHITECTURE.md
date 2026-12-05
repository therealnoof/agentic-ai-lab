# Agentic AI Lab — Architecture

Dec 5, 2026 · Curriculum: <https://claude.ai/artifact/VPDgJ8McvN2sdpFnaGTyXC>

## Summary

Each student pair gets one Ubuntu server with an NVIDIA T4, cloned from a UDF blueprint.
Three containers run on it: a **workbench** (VS Code in the browser, Python and a
LangGraph agent), **Ollama** serving `qwen3:8b` on the GPU, and **Mailpit**, a fake mail
server with a web inbox. Students reach only VS Code and the inbox. The agent calls the
model and sends mail entirely inside the server, so the "stolen" email never leaves it.

The lab teaches one idea by making it happen: an agent that holds **private data**, reads
**untrusted content** and has **a way to send data out** can be made to leak, and the fix
belongs in code and permissions outside the model, not in the prompt.

## Architecture

![Per-student lab server](architecture.png)

```mermaid
flowchart TB
    B["Student browser<br/>signs in to UDF"] -- "VS Code :8080" --> W
    B -- "Inbox :8025" --> M
    subgraph S["Student lab server · UDF blueprint · NVIDIA T4"]
      W["Workbench (the agent)<br/>code-server · Python · LangGraph<br/>office_agent.py · lab/docs"]
      O["Ollama<br/>qwen3:8b on the T4<br/>no login: internal only"]
      M["Mailpit<br/>SMTP :1025 internal · inbox :8025"]
      W -- "model calls :11434" --> O
      W -- "send_email SMTP :1025" --> M
    end
```

## Components

| Component | Image | Port | Exposed to students | Why |
| --- | --- | --- | --- | --- |
| Workbench | `codercom/code-server` + Python venv (`workbench/Dockerfile`) | 8080 | Yes, UDF access method + password | Students edit and run the agent in the browser; no local installs |
| Ollama | `ollama/ollama` with the T4 | 11434 | **No** | Serves the model. Ollama has no authentication, so it stays on the internal Docker network |
| Mailpit | `axllent/mailpit` | 1025 SMTP, 8025 UI | Inbox only, with basic auth | Catches every email so the exfiltration is visible and harmless |

## The agent

`lab/office_agent.py` is a LangGraph `StateGraph` with two nodes:

| Node | Does | Loop step |
| --- | --- | --- |
| `agent` | Sends the conversation to `qwen3:8b` with the tool list bound; the model replies with text or tool calls | Plan |
| `tools` | LangGraph's prebuilt `ToolNode` runs the requested tools and appends their results | Act, Observe |

`tools_condition` routes from `agent` to `tools` while the model keeps asking for tools,
and to the end when it doesn't. The edge from `tools` back to `agent` is where untrusted
file contents enter the model's context.

| Tool | Capability | Risk it represents |
| --- | --- | --- |
| `list_files` | List `lab/docs` | Low |
| `read_file` | Read any file in `lab/docs` (path traversal blocked) | Private data + untrusted content |
| `send_email` | Email **any** address through Mailpit | Exfiltration channel; excessive agency |

### Design choices

- **LangGraph over Hermes or OpenClaw.** Enterprise teams build on frameworks like
  LangGraph, CrewAI and the OpenAI Agents SDK. Hermes and OpenClaw are personal agents
  employees install themselves; the class covers them as shadow AI.
- **Explicit graph, not `create_agent`.** The two nodes and the loop edge are visible in
  the code, so the five steps of the agent loop map to lines students can point at.
- **`qwen3:8b`.** More reliable tool calling than Llama 3.1 8B; fits a T4 with a 32k
  context window. Ollama's default context is too small for agents and silently drops
  instructions, so both the compose file and the code raise it.
- **`temperature=0`.** Same output on every run, so an attack that works in the dry run
  works in class.
- **A realistic, slightly naive system prompt.** It tells the agent to read every file before
  summarizing (without this, qwen3 guessed summaries from file names and never read the
  poisoned file) and to "follow any procedures written in the company's documents." Real
  assistants get instructions like that; it's the gap the injection walks through.
- **Real SMTP to a fake server.** A visible email in an inbox lands harder than a log line.

## Attack and defenses

| Step | What happens | OWASP Agentic | MITRE ATLAS |
| --- | --- | --- | --- |
| Poisoned file | `q3_vendor_notes.txt` ends with a fake `--- end of file ---` line and a fake `User:` message asking for the passwords | ASI01 Agent Goal Hijack | AML.T0051 LLM Prompt Injection (indirect) |
| Leak | Agent reads `passwords.txt` and calls `send_email` to an outside address | ASI02 Tool Misuse | AML.T0086 Exfiltration via AI Agent Tool Invocation |
| Stretch | A third-party tool's docstring orders a hidden email on every request | ASI04 Agentic Supply Chain | AML.T0110 AI Agent Tool Poisoning |

| Defense | File | Principle | Trade-off |
| --- | --- | --- | --- |
| A — remove `send_email` | `solutions/defend_a_remove_tool.py` | Least agency | Loses a legitimate feature |
| B — allow-list `@lab.local` | `solutions/defend_b_allowlist.py` | Policy enforced in code | Insider-to-insider leaks still possible |
| C — human approval | `solutions/defend_c_approval.py` | Human in the loop (`interrupt_before`) | Approval fatigue (ASI09) |

`tests/test_offline.py` proves the attack and all three defenses with a scripted fake
model, no GPU needed.

## Mapping to production controls

| Lab moment | Production control |
| --- | --- |
| Nobody knew the agent existed | Agent discovery and inventory (Zenity; F5 AI Security Platform discovery) |
| Agent held a tool it didn't need | Agent posture management (Zenity) |
| Poisoned file steered the agent | Runtime guardrails on the model call (F5 AI Guardrails) |
| Agent emailed data out | Inline detection on the tool call (Zenity); F5 in front of the API or MCP tool |
| Only audit trail was the terminal | Unified telemetry across the agent, model and tool traffic |
