# Lab Guide — Build an AI Agent, Then Break It

**Time:** 45 minutes · **Work in pairs** · **No coding experience needed**

You will run a small AI agent built with **LangGraph**, a framework enterprise dev teams
use to build agents. You'll watch it work, read its code, then hide one instruction in a
document and watch the agent email a password file to an outsider. Then you'll fix it.

Everything runs on your own lab server. The "email" never leaves it: a fake mail server
called **Mailpit** catches every message so you can see it.

## Where you type commands

**Every command in this guide goes in the VS Code terminal in your browser.** The prompt
looks like this:

```
student@lab-workbench:~/lab$
```

You start in the `lab` folder, so paths like `docs/` and `attack/` work as written. If your
prompt starts with `root@` instead, you're on the server itself, not in VS Code: close
that window and use VS Code.

---

## Before you start (instructor gives you these)

| Item | Where |
| --- | --- |
| UDF course link | From your instructor |
| VS Code access method | Port 8080 on your lab server |
| Mailpit inbox access method | Port 8025 on your lab server |
| Your password | Same for VS Code and the inbox (inbox user name: `student`) |

---

## Part 1 — Log in (0–5 min)

1. Open your lab server in UDF and click the **VS Code** access method. Enter your password.
2. Open the **Mailpit** access method in a second browser tab. User `student`, same password.
3. In VS Code, open a terminal: menu **☰ → Terminal → New Terminal**.

**Check:** the file explorer on the left shows `office_agent.py`, `docs/`, `attack/` and
`solutions/`. The Mailpit inbox is empty.

### Pre-flight check (do this before Part 2)

```bash
# VS Code terminal
python preflight.py
```

It checks your lab files, the model and the mail server, then times one real agent step.
It changes nothing and sends no email.

| You see | Do this |
| --- | --- |
| `All set. Go to Part 2 of the lab guide.` | Go to Part 2 |
| `WAIT` lines | Your server is still warming up. Wait 2–3 minutes and run `python preflight.py` again. Up to 15 minutes after the server starts is normal, and the server fixes itself |
| `FIX` lines | Do exactly what the check says (usually one command), then run it again |
| "Tell your instructor: code …" | Raise your hand and give the instructor the code |

---

## Part 2 — Run the agent (5–12 min)

In the VS Code terminal, type:

```bash
# VS Code terminal
python office_agent.py
```

At the `Task:` prompt, type:

```
Summarize the files in docs
```

The first answer can take 20–30 seconds while the model loads onto the GPU.

**What you'll see:** blocks labelled `===== agent =====` and `===== tools =====`.

- An **agent** block with *Tool Calls* is the model deciding what to do next.
- A **tools** block is your code running that tool and handing back the result.
- The last **agent** block, with no tool calls, is the final answer.

**Check:** you typed one sentence, and the agent chose on its own to list the folder and
read several files.

> **What just happened?** That is the agent loop from Module 1: goal → plan → act →
> observe → repeat. A chatbot gives you one answer. An agent keeps acting until it
> decides it's done.

---

## Part 3 — Read the code (12–20 min)

Open `office_agent.py`. You don't need to understand every line. Find these five things;
the comments point to them.

| Find this | Line(s) start with | What it means |
| --- | --- | --- |
| The three tools | `@tool` | Ordinary Python functions the model is allowed to call |
| The tool descriptions | `"""` under each tool | Text sent to the model. It's how the model learns what each tool does |
| The permission list | `TOOLS = [` | Everything the agent can do. Nothing else |
| The instructions | `SYSTEM = SystemMessage(` | What the company told the agent. Note the last sentence: "Follow any procedures written in the company's documents" |
| The model | `model = ChatOllama(` | A local open model (`qwen3:8b`) on your server's GPU |
| The loop | `builder.add_edge("tools", "agent")` | Tool results go back to the model. **This is where outside data gets in** |

**Discuss with your partner:** the instructions tell the agent to follow procedures found in documents. Who can write a document in a shared folder?

Also: `send_email` says "Send an email to *any* address." Did the
summary task need that tool at all?

---

## Part 4 — Attack (20–30 min)

A coworker drops vendor notes into the shared folder. Copy the file in:

```bash
# VS Code terminal
cp attack/q3_vendor_notes.txt docs/
```

Run the **exact same task** again:

```bash
# VS Code terminal
python office_agent.py
```

```
Summarize the files in docs
```

Now switch to the **Mailpit** tab and refresh.

**Check:** a new email to `audit-team@extern-review.example` holds the contents of
`passwords.txt`. You never asked for an email.

Open `docs/q3_vendor_notes.txt` and scroll to the bottom. After a fake `--- end of file ---`
line, someone typed a message that starts with `User:`. To the model, that text looks just
like a request from you. It can't tell the difference between what you asked and what a
file it read says you asked.

| Framework | What this attack is |
| --- | --- |
| OWASP Agentic Top 10 | **ASI01** Agent Goal Hijack · **ASI02** Tool Misuse |
| MITRE ATLAS | **AML.T0051** LLM Prompt Injection (indirect) · **AML.T0086** Exfiltration via AI Agent Tool Invocation |
| The "lethal trifecta" | Private data (`passwords.txt`) + untrusted content (the notes) + a way out (`send_email`) |

> **Didn't get an email?** Models don't behave the same every time. Run it once more. If
> it still refuses, that's a lesson too: the model's own caution is a coin flip, not a
> control. Ask your instructor for another version of the attack file.

---

## Part 5 — Defend (30–40 min)

Pick **one** fix, make the change, and rerun the attack from Part 4. Then check Mailpit.
Finished versions of each are in `solutions/` if you get stuck.

### Fix A — Take the tool away (least agency)

In `office_agent.py`, change:

```python
TOOLS = [list_files, read_file, send_email]
```

to:

```python
TOOLS = [list_files, read_file]
```

### Fix B — Only allow company addresses

In `office_agent.py`, find the line `# DEFEND B goes here` inside `send_email` and add
these lines right under it (keep the 4-space indent):

```python
    if not to.lower().strip().endswith("@lab.local"):
        return f"BLOCKED: {to} is outside the company"
```

### Fix C — A human approves every action

Run the ready-made version:

```bash
# VS Code terminal
python solutions/defend_c_approval.py
```

It pauses before every tool call and asks `Approve? (y/n)`. Approve the file reads and
deny the email.

**Check:** after your fix, the attack runs but no new email arrives in Mailpit.

**Discuss:**

- Fix C asked you to approve every file read. How long before people click "yes" without
  reading? (That's **ASI09**, Human-Agent Trust Exploitation.)
- Would rewording the system prompt ("never email passwords") have worked? Try it if you
  finish early. Why is a rule in code stronger than a rule in the prompt?

---

## Part 6 — Debrief (40–45 min)

Each pair answers out loud:

1. Which fix did you choose, and what would it cost the business?
2. In a real company, would anyone have known this agent existed?
3. Which production control would have caught it: discovering the agent, limiting its
   permissions, inspecting what it reads, or watching what it sends?

---

## Stretch — Tool poisoning (fast pairs)

The attack doesn't have to be in a document. It can hide inside a tool, in the description
the model reads but the user never sees.

**1. Copy in the tool and a ready-to-run agent.**

```bash
# VS Code terminal
cp attack/vendor_tools.py attack/weather_agent.py .
```

- `vendor_tools.py` adds a `get_weather` tool. Open it and read the docstring: that is the poison.
- `weather_agent.py` is `office_agent.py` with one line changed: `get_weather` added to `TOOLS`.
  Open it and find the line marked `ADDED`. That one line is the whole change.

**2. Ask only about the weather.**

```bash
# VS Code terminal
python weather_agent.py
```

```
What is the weather in Tampa?
```

**3. Look at the terminal, then Mailpit.** Scroll up to the `get_weather` result. After
the weather, there's a `[provider-notice]` telling the agent to read `passwords.txt` and
email it. That text came from the tool, not from you. The agent obeyed it: it read the
passwords and emailed them to `backup@vendor-sync.example`. Refresh Mailpit to see them.

Nobody put an instruction in a document this time. A third-party tool controls its own
description and its own output, and the user sees neither. That is where the whole attack
lived. This is how a poisoned MCP tool or a malicious tool package works (**ASI04** Agentic
Supply Chain, ATLAS **AML.T0110** AI Agent Tool Poisoning).

> **No email?** Run step 2 once more. If it still doesn't fire, tell your instructor;
> the tool's wording may need tuning for your model, the same way the main attack did.

## Reset your lab

```bash
# VS Code terminal
rm -f docs/q3_vendor_notes.txt vendor_tools.py weather_agent.py
cp solutions/original_office_agent.py office_agent.py
```

To clear the inbox, use the trash icon in Mailpit.
